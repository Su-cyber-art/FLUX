import Foundation

struct PasskeyRecord: Decodable, Identifiable, Sendable {
    let id: String
    let name: String
    let createdAt: Int64
    let lastUsedAt: Int64
}

struct PasskeyBytes: Codable, Sendable {
    let data: Data

    init(_ data: Data) { self.data = data }

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let encoded = try container.decode(String.self)
        let base64 = encoded.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let padding = (4 - base64.utf8.count % 4) % 4
        guard let bytes = Data(base64Encoded: base64 + String(repeating: "=", count: padding)), !bytes.isEmpty else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid WebAuthn base64url data")
        }
        data = bytes
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(string)
    }

    var string: String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

struct PasskeyCeremony<PublicKey: Decodable & Sendable>: Decodable, Sendable {
    struct Options: Decodable, Sendable { let publicKey: PublicKey }

    let sessionId: String
    let options: Options
}

struct PasskeyDescriptor: Decodable, Sendable {
    let id: PasskeyBytes
}

struct PasskeyRegistrationOptions: Decodable, Sendable {
    struct RelyingParty: Decodable, Sendable { let id: String }
    struct User: Decodable, Sendable {
        let id: PasskeyBytes
        let name: String
    }

    let challenge: PasskeyBytes
    let rp: RelyingParty
    let user: User
    let excludeCredentials: [PasskeyDescriptor]?
}

struct PasskeyLoginOptions: Decodable, Sendable {
    let challenge: PasskeyBytes
    let rpId: String
    let allowCredentials: [PasskeyDescriptor]?
}

struct PasskeyRegistrationResponse: Encodable, Sendable {
    let attestationObject: PasskeyBytes
    let clientDataJSON: PasskeyBytes
    let transports = ["internal"]
}

struct PasskeyAssertionResponse: Encodable, Sendable {
    let authenticatorData: PasskeyBytes
    let clientDataJSON: PasskeyBytes
    let signature: PasskeyBytes
    let userHandle: PasskeyBytes
}

struct EncodedPasskey<Response: Encodable & Sendable>: Encodable, Sendable {
    let id: String
    let rawId: PasskeyBytes
    let type = "public-key"
    let response: Response

    init(id: Data, response: Response) {
        rawId = PasskeyBytes(id)
        self.id = rawId.string
        self.response = response
    }
}

extension PanelAPI {
    func passkeysEnabled() async throws -> Bool {
        struct Status: Decodable { let enabled: Bool }
        let status: Status = try require(await post("user/passkey/status"))
        return status.enabled
    }

    func beginPasskeyRegistration(password: String) async throws -> PasskeyCeremony<PasskeyRegistrationOptions> {
        try require(await post("user/passkey/register/begin", body: ["password": password]))
    }

    func finishPasskeyRegistration(
        sessionId: String, name: String, credential: EncodedPasskey<PasskeyRegistrationResponse>
    ) async throws {
        struct Finish: Encodable {
            let sessionId: String
            let name: String
            let credential: EncodedPasskey<PasskeyRegistrationResponse>
        }
        try await mutate("user/passkey/register/finish", body: Finish(sessionId: sessionId, name: name, credential: credential))
    }

    func beginPasskeyLogin() async throws -> PasskeyCeremony<PasskeyLoginOptions> {
        try require(await post("user/passkey/login/begin"))
    }

    func finishPasskeyLogin(
        sessionId: String, credential: EncodedPasskey<PasskeyAssertionResponse>
    ) async throws -> LoginResult {
        struct Finish: Encodable {
            let sessionId: String
            let credential: EncodedPasskey<PasskeyAssertionResponse>
        }
        return try require(await post("user/passkey/login/finish", body: Finish(sessionId: sessionId, credential: credential)))
    }

    func accountPasskeys() async throws -> [PasskeyRecord] {
        try require(await post("user/passkey/list"))
    }

    func removePasskey(id: String, password: String) async throws {
        try await mutate("user/passkey/delete", body: ["id": id, "password": password])
    }
}
