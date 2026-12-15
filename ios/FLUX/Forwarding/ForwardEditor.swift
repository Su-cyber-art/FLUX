import Foundation
import SwiftUI

struct ForwardDraft {
    var name = ""
    var tunnelId: Int64?
    var port = ""
    var listener = ""
    var listenerChanged = false
    var targetText = ""
    var strategy = ForwardStrategy.fifo
    var maxConn = ""
    var ipMaxConn = ""
    var proxyReceive = 0
    var proxySend = 0
    var speedId: Int64?
    var ipSpeedId: Int64?

    init(rule: ForwardRule?) {
        guard let rule else { return }
        name = rule.name
        tunnelId = rule.tunnelId
        if let value = rule.inPort, value > 0 { port = String(value) }
        listener = rule.bindIp ?? ""
        targetText = rule.targets.joined(separator: "\n")
        if let value = rule.strategy.flatMap(ForwardStrategy.init(rawValue:)) { strategy = value }
        if let value = rule.maxConn, value > 0 { maxConn = String(value) }
        if let value = rule.ipMaxConn, value > 0 { ipMaxConn = String(value) }
        proxyReceive = rule.proxyProtocolReceive ?? 0
        proxySend = rule.proxyProtocolSend ?? rule.proxyProtocol ?? 0
        speedId = rule.speedId
        ipSpeedId = rule.ipSpeedId
    }

    var targets: [String] { ForwardText.targets(targetText) }

    func input(id: Int64?, options: ForwardOptions, isAdmin: Bool) throws -> ForwardInput {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (2...50).contains(trimmed.count) else {
            throw PanelError.invalidInput("规则名称应为 2–50 个字符。")
        }
        guard let tunnelId, let tunnel = options.tunnels.first(where: { $0.id == tunnelId }) else {
            throw PanelError.invalidInput("请选择关联隧道。")
        }
        let inPort = try ForwardText.port(port)
        if let inPort, let range = tunnel.portRange, !range.contains(inPort) {
            throw PanelError.invalidInput("入口端口需在 \(range.lowerBound)–\(range.upperBound) 范围内。")
        }

        let destinations = try ForwardText.validateTargets(targetText)
        let includeListener = listenerChanged || (id == nil && !listener.isEmpty)
        return ForwardInput(
            id: id,
            name: trimmed,
            tunnelId: tunnelId,
            inPort: inPort,
            inIp: includeListener ? listener : nil,
            remoteAddr: destinations.joined(separator: ","),
            strategy: destinations.count > 1 ? strategy : .fifo,
            maxConn: try nonnegative(maxConn, label: "最大连接数"),
            ipMaxConn: try nonnegative(ipMaxConn, label: "每 IP 最大连接数"),
            proxyProtocolReceive: proxyReceive,
            proxyProtocolSend: proxySend,
            includeLimits: isAdmin,
            speedId: speedId,
            ipSpeedId: ipSpeedId
        )
    }

    private func nonnegative(_ value: String, label: String) throws -> Int {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return 0 }
        guard let number = Int(text), number >= 0 else {
            throw PanelError.invalidInput("\(label)应为非负整数。")
        }
        return number
    }
}

enum ForwardText {
    static func targets(_ input: String) -> [String] {
        input.split(whereSeparator: { $0 == "," || $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    static func validateTargets(_ input: String) throws -> [String] {
        let addresses = targets(input)
        guard !addresses.isEmpty else { throw PanelError.invalidInput("请输入目标地址。") }
        for address in addresses {
            guard let components = URLComponents(string: "tcp://\(address)"),
                  let host = components.host, !host.isEmpty,
                  let port = components.port, (1...65_535).contains(port),
                  components.user == nil, components.password == nil, components.query == nil,
                  components.fragment == nil, components.path.isEmpty,
                  !address.contains(where: \.isWhitespace)
            else {
                throw PanelError.invalidInput("目标地址格式错误：\(address)。")
            }
        }
        return addresses
    }

    static func port(_ raw: String) throws -> Int? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return nil }
        guard let value = Int(text), (1...65_535).contains(value) else {
            throw PanelError.invalidInput("入口端口应为 1–65535 之间的整数。")
        }
        return value
    }
}

struct ForwardEditor: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let session: PanelSession
    let rule: ForwardRule?
    let onSaved: ([String]) async -> Void

    @State private var draft: ForwardDraft
    @State private var options: ForwardOptions?
    @State private var loading = true
    @State private var saving = false
    @State private var advanced = false
    @State private var error: String?
    @State private var loadRevision = 0

    init(session: PanelSession, rule: ForwardRule?, onSaved: @escaping ([String]) async -> Void) {
        self.session = session
        self.rule = rule
        self.onSaved = onSaved
        _draft = State(initialValue: ForwardDraft(rule: rule))
    }

    private var isAdmin: Bool { session.account.roleId == 0 }

    var body: some View {
        NavigationStack {
            ManagementForm(title: rule == nil ? "新增规则" : "编辑规则") {
                if let options {
                    fields(options)
                        .disabled(saving)
                } else if loading {
                    Section {
                        ProgressView("正在读取隧道和限速选项")
                    }
                } else {
                    Section {
                        Button("重试", systemImage: "arrow.clockwise") { loadRevision += 1 }
                    }
                }
                if let error { FormNotice(text: error) }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "正在保存" : "保存", action: save)
                        .disabled(saving || options == nil || draft.tunnelId == nil)
                        .accessibilityIdentifier("forward.save")
                }
            }
            .interactiveDismissDisabled(saving)
            .task(id: loadRevision) { await loadOptions() }
        }
    }

    @ViewBuilder
    private func fields(_ options: ForwardOptions) -> some View {
        let tunnel = options.tunnels.first(where: { $0.id == draft.tunnelId })
        let entry = draft.tunnelId.flatMap { options.entries[$0] }
        let addresses = entry?.addresses ?? []

        Section("基本信息") {
            TextField("规则名称", text: $draft.name)
                .accessibilityIdentifier("forward.name")
            Picker("隧道", selection: $draft.tunnelId) {
                Text("选择隧道").tag(nil as Int64?)
                ForEach(options.tunnels) { tunnel in Text(tunnel.name).tag(Optional(tunnel.id)) }
            }
            .accessibilityIdentifier("forward.tunnel")
            .onChange(of: draft.tunnelId) { _, _ in
                if rule == nil { draft.listener = "" }
            }
        }

        Section {
            TextField("入口端口", text: $draft.port)
                .keyboardType(.numberPad)
                .accessibilityIdentifier("forward.port")

            if !draft.listener.isEmpty || !addresses.isEmpty {
                Picker("监听 IP", selection: Binding(
                    get: { draft.listener },
                    set: { draft.listener = $0; draft.listenerChanged = true }
                )) {
                    Text("默认入口 IP").tag("")
                    if !draft.listener.isEmpty, !addresses.contains(draft.listener) {
                        Text(draft.listener).tag(draft.listener)
                    }
                    ForEach(addresses, id: \.self) { address in Text(address).tag(address) }
                }
            }
            if entry?.defaultBindOnly == true {
                Text("此隧道仅支持默认入口 IP。").foregroundStyle(.secondary)
            }
        } header: {
            Text("入口")
        } footer: {
            if let range = tunnel?.portRange {
                Text("允许的端口范围 \(range.lowerBound)–\(range.upperBound)。\(portHelp)")
            } else {
                Text(portHelp)
            }
        }

        Section {
            TextField("例如 gateway.example.com:443", text: $draft.targetText, axis: .vertical)
                .lineLimit(2...6)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityLabel("目标地址")
                .accessibilityIdentifier("forward.targets")
            if draft.targets.count > 1 {
                Picker("负载策略", selection: $draft.strategy) {
                    ForEach(ForwardStrategy.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            }
        } header: {
            Text("目标地址")
        } footer: {
            Text("多个地址可用换行或逗号分隔。IPv6 地址请加方括号。")
        }

        Section {
            DisclosureGroup("高级设置", isExpanded: $advanced) {
                TextField("最大连接数", text: $draft.maxConn)
                    .keyboardType(.numberPad)
                TextField("每 IP 最大连接数", text: $draft.ipMaxConn)
                    .keyboardType(.numberPad)
                proxyPicker("Proxy Protocol 接收", selection: $draft.proxyReceive)
                proxyPicker("Proxy Protocol 发送", selection: $draft.proxySend)

                if isAdmin {
                    limitPicker("规则限速", limits: options.speedLimits, selection: $draft.speedId)
                    limitPicker("每 IP 限速", limits: options.speedLimits, selection: $draft.ipSpeedId)
                }
            }
        } footer: {
            if advanced { Text("最大连接数留空时使用用户全局限制。每 IP 最大连接数留空时不限。") }
        }
    }

    private var portHelp: String {
        rule == nil ? "留空时自动分配入口端口。" : "留空时保留当前入口端口。"
    }

    private func proxyPicker(_ title: String, selection: Binding<Int>) -> some View {
        Picker(title, selection: selection) {
            Text("禁用").tag(0)
            Text("Version 1").tag(1)
            Text("Version 2").tag(2)
        }
    }

    private func limitPicker(_ title: String, limits: [SpeedLimit], selection: Binding<Int64?>) -> some View {
        Picker(title, selection: selection) {
            Text("不限速").tag(nil as Int64?)
            ForEach(limits) { limit in Text("\(limit.name) · \(limit.displayRate)").tag(Optional(limit.id)) }
        }
    }

    private func loadOptions() async {
        loading = true
        error = nil
        defer { loading = false }
        do {
            let choices = try await session.api.forwardOptions(admin: isAdmin)
            try Task.checkCancellation()
            options = choices
            if isAdmin {
                let ids = Set(choices.speedLimits.map(\.id))
                if let speedId = draft.speedId, !ids.contains(speedId) {
                    draft.speedId = nil
                    error = "原规则限速已失效，保存时将改为不限速。"
                }
                if let ipSpeedId = draft.ipSpeedId, !ids.contains(ipSpeedId) {
                    draft.ipSpeedId = nil
                    error = "原每 IP 限速已失效，保存时将改为不限速。"
                }
            }
        } catch {
            self.error = store.message(for: error, session: session)
        }
    }

    private func save() {
        guard let options, !saving else { return }
        let input: ForwardInput
        do {
            input = try draft.input(id: rule?.id, options: options, isAdmin: isAdmin)
        } catch {
            self.error = SessionStore.message(for: error)
            return
        }

        saving = true
        error = nil
        Task {
            defer { saving = false }
            do {
                let warnings = try await session.api.saveForward(input)
                await onSaved(warnings)
                dismiss()
            } catch {
                self.error = store.message(for: error, session: session)
            }
        }
    }
}
