import Foundation

enum PanelError: LocalizedError {
    case invalidAddress
    case invalidResponse
    case http(Int)
    case api(Int, String)
    case captchaRequired
    case invalidInput(String)
    case credentialStorage(Int32)

    var unauthorized: Bool {
        switch self {
        case .http(401), .api(401, _): true
        default: false
        }
    }

    var errorDescription: String? {
        switch self {
        case .invalidAddress:
            "请输入面板的 HTTPS 地址。"
        case .invalidResponse:
            "面板返回的数据格式无法读取。"
        case .http(let status):
            "面板请求失败（HTTP \(status)）。"
        case .api(_, let message):
            message.isEmpty ? "面板请求失败。" : message
        case .captchaRequired:
            "此面板要求完成安全验证。"
        case .invalidInput(let message):
            message
        case .credentialStorage(let status):
            "无法访问设备钥匙串（\(status)）。"
        }
    }
}

struct PanelAPI: Sendable {
    let panel: URL
    var token: String? = nil

    static func address(from input: String) throws -> URL {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let components = URLComponents(string: candidate),
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil,
              let url = components.url
        else {
            throw PanelError.invalidAddress
        }

        #if targetEnvironment(simulator)
        if components.scheme?.lowercased() == "http",
           ["localhost", "127.0.0.1", "[::1]"].contains(host.lowercased()) {
            return url
        }
        #endif
        guard components.scheme?.lowercased() == "https" else { throw PanelError.invalidAddress }
        return url
    }

    func configurationValue(_ name: String, publicly: Bool = false) async throws -> String? {
        struct Item: Decodable { let value: String }
        do {
            let path = publicly ? "public/config/get" : "config/get"
            let item: Item = try require(await post(path, body: ["name": name]))
            return item.value
        } catch PanelError.api(_, let message) where message == "配置不存在" {
            return nil
        }
    }

    func captchaSiteKey() async throws -> String? {
        let enabled: Int = try require(await post("captcha/check"))
        guard enabled != 0 else { return nil }
        let siteKey = try await configurationValue("cloudflare_site_key", publicly: true)
        guard let siteKey, !siteKey.isEmpty,
              siteKey.utf8.allSatisfy({ byte in
                  (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte) || byte == 45 || byte == 95
              })
        else {
            throw PanelError.invalidInput("面板已启用验证码，请管理员配置有效的 Cloudflare Site Key。")
        }
        return siteKey
    }

    func signIn(username: String, password: String, captchaID: String? = nil) async throws -> LoginResult {
        if captchaID == nil, try await captchaSiteKey() != nil { throw PanelError.captchaRequired }
        return try require(await post("user/login", body: [
            "username": username,
            "password": password,
            "captchaId": captchaID ?? "",
        ]))
    }

    func changeCredentials(username: String, currentPassword: String, newPassword: String) async throws {
        let _: EmptyResponse? = try await post("user/updatePassword", body: [
            "newUsername": username,
            "currentPassword": currentPassword,
            "newPassword": newPassword,
            "confirmPassword": newPassword,
        ])
    }

    func dashboard() async throws -> DashboardData { try require(await post("user/package")) }

    func forwards() async throws -> [ForwardRule] {
        let rules: [ForwardRule]? = try await post("forward/list")
        return rules ?? []
    }

    func monitorAccess() async throws -> MonitorAccess { try require(await get("monitor/access")) }

    func nodes() async throws -> [MonitorNode] {
        let nodes: [MonitorNode]? = try await get("monitor/nodes")
        return nodes ?? []
    }

    func nodeMetrics(_ node: Int64) async throws -> NodeMetrics? {
        try await get("monitor/nodes/\(node)/metrics/latest")
    }

    func watchMonitor(
        opened onOpen: @MainActor @Sendable () -> Void,
        receive: @MainActor @Sendable (MonitorEvent) -> Void
    ) async throws {
        let (socket, opened) = try monitorSocket()
        socket.resume()
        defer { socket.cancel(with: .normalClosure, reason: nil) }

        try await withTaskCancellationHandler {
            async let handshake: Void = {
                for await _ in opened where !Task.isCancelled { await onOpen() }
            }()
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            while !Task.isCancelled {
                let message = try await socket.receive()
                try Task.checkCancellation()
                let data: Data
                switch message {
                case .string(let text): data = Data(text.utf8)
                case .data(let bytes): data = bytes
                @unknown default: continue
                }
                await receive(try decoder.decode(MonitorEvent.self, from: data))
            }
            await handshake
        } onCancel: {
            socket.cancel(with: .goingAway, reason: nil)
        }
    }

    private func monitorSocket() throws -> (socket: URLSessionWebSocketTask, opened: AsyncStream<Void>) {
        guard let token, var url = URLComponents(url: panel.appending(path: "system-info"), resolvingAgainstBaseURL: false) else {
            throw PanelError.invalidAddress
        }

        url.scheme = panel.scheme?.lowercased() == "https" ? "wss" : "ws"
        url.queryItems = [URLQueryItem(name: "type", value: "0"), URLQueryItem(name: "secret", value: token)]
        guard let socketURL = url.url else { throw PanelError.invalidAddress }
        let socket = Self.transport.webSocketTask(with: socketURL)
        let handshake = AsyncStream<Void>.makeStream()
        socket.delegate = PanelTransportDelegate(opened: handshake.continuation)
        return (socket, handshake.stream)
    }

    private struct EmptyResponse: Decodable {}

    private struct Envelope<Value: Decodable>: Decodable {
        let code: Int
        let message: String
        let data: Value?

        private enum CodingKeys: String, CodingKey { case code, msg, data }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            code = try container.decode(Int.self, forKey: .code)
            message = try container.decode(String.self, forKey: .msg)
            data = code == 0 ? try container.decodeIfPresent(Value.self, forKey: .data) : nil
        }
    }

    static let transport = URLSession(
        configuration: .ephemeral,
        delegate: PanelTransportDelegate(),
        delegateQueue: nil
    )

    func require<Value>(_ value: Value?) throws -> Value {
        guard let value else { throw PanelError.invalidResponse }
        return value
    }

    func get<Value: Decodable>(
        _ path: String, query: [URLQueryItem] = [], timeout: TimeInterval = 18
    ) async throws -> Value? {
        try await request(path, method: "GET", body: nil, timeout: timeout, query: query)
    }

    func post<Value: Decodable>(_ path: String, timeout: TimeInterval = 18) async throws -> Value? {
        try await post(path, body: [String: String](), timeout: timeout)
    }

    func post<Value: Decodable>(
        _ path: String, body: some Encodable, timeout: TimeInterval = 18
    ) async throws -> Value? {
        try await request(path, method: "POST", body: JSONEncoder().encode(body), timeout: timeout)
    }

    func mutate(_ path: String, body: some Encodable, timeout: TimeInterval = 18) async throws {
        let _: EmptyResponse? = try await post(path, body: body, timeout: timeout)
    }

    func makeRequest(
        _ path: String, method: String, body: Data?, accept: String = "application/json", timeout: TimeInterval,
        query: [URLQueryItem] = []
    ) -> URLRequest {
        let endpoint = panel.appending(path: "api/v1/\(path)")
        let url = query.isEmpty ? endpoint : endpoint.appending(queryItems: query)
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue(accept, forHTTPHeaderField: "Accept")
        request.setValue(token, forHTTPHeaderField: "Authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        return request
    }

    private func request<Value: Decodable>(
        _ path: String, method: String, body: Data?, timeout: TimeInterval = 18, query: [URLQueryItem] = []
    ) async throws -> Value? {
        let request = makeRequest(path, method: method, body: body, timeout: timeout, query: query)
        let (data, response) = try await Self.transport.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw PanelError.invalidResponse }
        return try decodeEnvelope(data, status: response.statusCode)
    }

    func decodeEnvelope<Value: Decodable>(_ data: Data, status: Int) throws -> Value? {
        if status == 401 { throw PanelError.http(401) }

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let envelope: Envelope<Value>
        do {
            envelope = try decoder.decode(Envelope<Value>.self, from: data)
        } catch {
            guard (200..<300).contains(status) else { throw PanelError.http(status) }
            throw PanelError.invalidResponse
        }
        guard envelope.code == 0 else { throw PanelError.api(envelope.code, envelope.message) }
        guard (200..<300).contains(status) else { throw PanelError.http(status) }
        return envelope.data
    }
}

private final class PanelTransportDelegate: NSObject, URLSessionWebSocketDelegate {
    private let opened: AsyncStream<Void>.Continuation?

    init(opened: AsyncStream<Void>.Continuation? = nil) {
        self.opened = opened
    }

    func urlSession(
        _ session: URLSession,
        webSocketTask: URLSessionWebSocketTask,
        didOpenWithProtocol subprotocol: String?
    ) {
        opened?.yield(())
        opened?.finish()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        opened?.finish()
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        let origin = task.originalRequest?.url
        let target = request.url
        let sameOrigin = origin?.scheme == target?.scheme && origin?.host == target?.host && origin?.port == target?.port
        completionHandler(sameOrigin ? request : nil)
    }
}
