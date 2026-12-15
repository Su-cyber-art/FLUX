import Network
import SwiftUI

struct NodeEditor: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let session: PanelSession
    let node: ManagedNode?
    let onSaved: () async -> Void
    let onFailed: () async -> Void

    @State private var draft: NodeDraft
    @State private var error: String?
    @State private var working = false

    init(
        session: PanelSession, node: ManagedNode?, onSaved: @escaping () async -> Void, onFailed: @escaping () async -> Void
    ) {
        self.session = session
        self.node = node
        self.onSaved = onSaved
        self.onFailed = onFailed
        _draft = State(initialValue: NodeDraft(node))
    }

    var body: some View {
        NavigationStack {
            ManagementForm(title: node == nil ? "新增节点" : "编辑节点") {
                Section("基本资料") {
                    TextField("节点名称", text: $draft.name).accessibilityIdentifier("node.name")
                    TextField("备注", text: $draft.remark, axis: .vertical)
                    Picker("转发模式", selection: $draft.mode) {
                        ForEach(NodeForwardingMode.allCases) { mode in Text(mode.title).tag(mode) }
                    }
                }
                addressFields
                renewalFields
                if draft.mode == .nftables {
                    sshFields
                } else {
                    Section {
                        Toggle("HTTP", isOn: $draft.http)
                        Toggle("TLS", isOn: $draft.tls)
                        Toggle("SOCKS", isOn: $draft.socks)
                    } header: {
                        Text("Agent 协议")
                    } footer: {
                        if node?.online != true { Text("节点连接面板后可调整协议。") }
                    }
                    .disabled(node?.online != true)
                }
            }
            .disabled(working)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.disabled(working)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(working ? "保存中" : "保存") { save() }
                        .disabled(working).accessibilityIdentifier("node.save")
                }
            }
            .interactiveDismissDisabled(working)
            .alert("无法保存节点", isPresented: Binding(
                get: { error != nil }, set: { if !$0 { error = nil } }
            )) {
                Button("好", role: .cancel) {}
            } message: {
                Text(error ?? "")
            }
        }
    }

    private var addressFields: some View {
        Section {
            hostField("IPv4", text: $draft.ipv4).accessibilityIdentifier("node.ipv4")
            hostField("IPv6", text: $draft.ipv6).accessibilityIdentifier("node.ipv6")
            hostField("主域名", text: $draft.hostname).accessibilityIdentifier("node.hostname")
            TextField("附加地址", text: $draft.extraAddresses, axis: .vertical)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            TextField("可用端口", text: $draft.ports).keyboardType(.numbersAndPunctuation)
                .accessibilityIdentifier("node.ports")
            hostField("TCP 监听地址", text: $draft.tcpAddress)
            hostField("UDP 监听地址", text: $draft.udpAddress)
            TextField("网络接口", text: $draft.interface)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
        } header: {
            Text("地址与端口")
        } footer: {
            Text("至少填写一个 IPv4、IPv6 或域名。端口支持单个和范围，多个用逗号分隔。")
        }
    }

    private var renewalFields: some View {
        Section("续费") {
            Picker("续费周期", selection: $draft.cycle) {
                Text("未设置").tag(RenewalCycle?.none)
                ForEach(RenewalCycle.allCases) { cycle in Text(cycle.title).tag(Optional(cycle)) }
            }
            if draft.cycle != nil {
                DatePicker("续费基准时间", selection: $draft.renewalDate)
            }
        }
    }

    private var sshFields: some View {
        Section {
            hostField("SSH 主机（可留空）", text: $draft.sshHost)
            TextField("SSH 端口", text: $draft.sshPort).keyboardType(.numberPad)
            TextField("SSH 用户名", text: $draft.sshUser)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            Picker("认证方式", selection: $draft.sshAuthentication) {
                ForEach(NodeSSHAuthentication.allCases) { mode in Text(mode.title).tag(mode) }
            }
            if draft.sshAuthentication == .password {
                SecureField("SSH 密码", text: $draft.sshPassword)
            } else {
                TextField("SSH 私钥", text: $draft.sshPrivateKey, axis: .vertical)
                    .lineLimit(3...8)
                    .font(.system(.footnote, design: .monospaced))
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("私钥口令", text: $draft.sshPassphrase)
            }
            Picker("提权方式", selection: $draft.elevation) {
                ForEach(NodeSSHElevation.allCases) { mode in Text(mode.title).tag(mode) }
            }
        } header: {
            Text("nftables SSH 配置")
        } footer: {
            if node?.sshConfig?.authType == draft.sshAuthentication {
                Text("密钥、密码和口令留空时保留已保存的认证信息。")
            } else {
                Text("SSH 主机留空时使用节点的主地址。")
            }
        }
    }

    private func hostField(_ title: String, text: Binding<String>) -> some View {
        TextField(title, text: text)
            .keyboardType(.URL)
            .textInputAutocapitalization(.never).autocorrectionDisabled()
    }

    private func save() {
        let input: NodeInput
        do {
            input = try draft.input()
        } catch {
            self.error = SessionStore.message(for: error)
            return
        }
        working = true
        error = nil
        Task {
            defer { working = false }
            do {
                try await session.api.saveManagedNode(input)
                await onSaved()
                dismiss()
            } catch {
                self.error = store.message(for: error, session: session)
                if self.error != nil { await onFailed() }
            }
        }
    }
}

struct NodeDraft {
    private let original: ManagedNode?
    var name: String
    var remark: String
    var cycle: RenewalCycle?
    var renewalDate: Date
    var mode: NodeForwardingMode
    var hostname: String
    var ipv4: String
    var ipv6: String
    var extraAddresses: String
    var ports: String
    var tcpAddress: String
    var udpAddress: String
    var interface: String
    var http: Bool
    var tls: Bool
    var socks: Bool
    var sshHost: String
    var sshPort: String
    var sshUser: String
    var sshAuthentication: NodeSSHAuthentication
    var sshPassword = ""
    var sshPrivateKey = ""
    var sshPassphrase = ""
    var elevation: NodeSSHElevation

    init(_ node: ManagedNode?) {
        original = node
        name = node?.name ?? ""
        remark = node?.remark ?? ""
        cycle = node?.cycle
        renewalDate = node?.renewalAnchor ?? .now
        mode = node?.forwardMode ?? .agent
        let current = node?.serverIp ?? ""
        let currentV4 = IPv4Address(current) != nil
        let currentV6 = IPv6Address(Self.stripIPv6Brackets(current)) != nil
        hostname = currentV4 || currentV6 ? "" : current
        ipv4 = node?.serverIpV4 ?? (currentV4 ? current : "")
        ipv6 = node?.serverIpV6 ?? (currentV6 ? Self.stripIPv6Brackets(current) : "")
        extraAddresses = node?.extraIPs ?? ""
        ports = node?.port ?? "10000-65535"
        tcpAddress = node?.tcpListenAddr ?? "[::]"
        udpAddress = node?.udpListenAddr ?? "[::]"
        interface = node?.interfaceName ?? ""
        http = node?.http == 1
        tls = node?.tls == 1
        socks = node?.socks == 1
        let ssh = node?.sshConfig
        sshHost = ssh?.host ?? ""
        sshPort = String(ssh?.port ?? 22)
        sshUser = ssh?.username ?? ""
        sshAuthentication = ssh?.authType ?? .password
        elevation = ssh?.sudoMode ?? .none
    }

    func input() throws -> NodeInput {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (2...50).contains(title.utf16.count) else {
            throw PanelError.invalidInput("节点名称须为 2 至 50 个字符。")
        }
        let host = hostname.trimmingCharacters(in: .whitespacesAndNewlines)
        let v4 = ipv4.trimmingCharacters(in: .whitespacesAndNewlines)
        let v6 = Self.stripIPv6Brackets(ipv6.trimmingCharacters(in: .whitespacesAndNewlines))
        guard let primary = [host, v4, v6].first(where: { !$0.isEmpty }) else {
            throw PanelError.invalidInput("请填写节点的 IPv4、IPv6 或域名。")
        }
        if !v4.isEmpty, IPv4Address(v4) == nil { throw PanelError.invalidInput("IPv4 地址格式无效。") }
        if !v6.isEmpty, IPv6Address(v6) == nil { throw PanelError.invalidInput("IPv6 地址格式无效。") }
        if !host.isEmpty, !Self.validHostname(host) { throw PanelError.invalidInput("节点域名格式无效。") }
        let portText = try validatedPorts()
        let renewalMilliseconds: Int64
        if cycle == nil {
            renewalMilliseconds = 0
        } else if let originalTime = original?.expiryTime, renewalDate == original?.renewalAnchor {
            renewalMilliseconds = originalTime
        } else {
            renewalMilliseconds = Int64((renewalDate.timeIntervalSince1970 * 1_000).rounded())
        }
        return NodeInput(
            id: original?.id, name: title, remark: remark.trimmingCharacters(in: .whitespacesAndNewlines),
            expiryTime: renewalMilliseconds, renewalCycle: cycle?.rawValue ?? "",
            serverIp: primary, serverIpV4: v4, serverIpV6: v6,
            extraIPs: extraAddresses.split(whereSeparator: { $0.isNewline || $0 == "," })
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: ","),
            port: portText, tcpListenAddr: tcpAddress.trimmingCharacters(in: .whitespacesAndNewlines),
            udpListenAddr: udpAddress.trimmingCharacters(in: .whitespacesAndNewlines),
            interfaceName: interface.trimmingCharacters(in: .whitespacesAndNewlines),
            forwardMode: mode, sshConfig: mode == .nftables ? try sshInput() : nil,
            http: http ? 1 : 0, tls: tls ? 1 : 0, socks: socks ? 1 : 0
        )
    }

    private func sshInput() throws -> NodeSSHInput {
        let user = sshUser.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !user.isEmpty else { throw PanelError.invalidInput("请输入 SSH 用户名。") }
        guard let port = Int(sshPort.trimmingCharacters(in: .whitespacesAndNewlines)),
              (1...65_535).contains(port) else {
            throw PanelError.invalidInput("SSH 端口须为 1 至 65535。")
        }
        let preservesSecret = original?.sshConfig?.authType == sshAuthentication
        let secret = sshAuthentication == .password ? sshPassword : sshPrivateKey
        if !preservesSecret, secret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw PanelError.invalidInput("请输入 SSH \(sshAuthentication.title)。")
        }
        return NodeSSHInput(
            host: sshHost.trimmingCharacters(in: .whitespacesAndNewlines), port: port, username: user,
            authType: sshAuthentication, password: sshAuthentication == .password ? sshPassword : nil,
            privateKey: sshAuthentication == .privateKey ? sshPrivateKey : nil,
            passphrase: sshAuthentication == .privateKey ? sshPassphrase : nil, sudoMode: elevation
        )
    }

    private func validatedPorts() throws -> String {
        let parts = ports.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !parts.isEmpty else { throw PanelError.invalidInput("请输入节点的可用端口。") }
        for part in parts {
            let range = part.split(separator: "-", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            let values = range.compactMap(Int.init)
            guard range.count == values.count, (1...2).contains(values.count),
                  values.allSatisfy((1...65_535).contains), values.count == 1 || values[0] < values[1] else {
                throw PanelError.invalidInput("端口或范围无效（\(part)）。")
            }
        }
        return parts.joined(separator: ",")
    }

    private static func stripIPv6Brackets(_ address: String) -> String {
        if address.hasPrefix("["), address.hasSuffix("]") { return String(address.dropFirst().dropLast()) }
        return address
    }

    private static func validHostname(_ value: String) -> Bool {
        value.utf8.count <= 253 && value.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { part in
            (1...63).contains(part.utf8.count) && part.first != "-" && part.last != "-" &&
                part.utf8.allSatisfy { code in
                    code == 45 || (48...57).contains(code) || (65...90).contains(code) || (97...122).contains(code)
                }
        }
    }
}
