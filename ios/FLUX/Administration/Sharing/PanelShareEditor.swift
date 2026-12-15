import SwiftUI

struct PanelShareEditor: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let session: PanelSession
    let share: PanelShare?
    let nodes: [ManagedNode]
    let onSaved: () async -> Void
    private let initialTraffic: TrafficAllowanceDraft

    @State private var name: String
    @State private var nodeID: Int64?
    @State private var traffic: TrafficAllowanceDraft
    @State private var from: String
    @State private var to: String
    @State private var domains: String
    @State private var ips: String
    @State private var expiryDays = "30"
    @State private var permanent: Bool
    @State private var expiry: Date
    @State private var working = false
    @State private var error: String?

    init(
        session: PanelSession, share: PanelShare?, nodes: [ManagedNode], onSaved: @escaping () async -> Void
    ) {
        self.session = session
        self.share = share
        self.nodes = nodes
        self.onSaved = onSaved
        let bytes = share?.maxBandwidth ?? 0
        let mib = bytes / TrafficAllowance.bytesPerMiB
        var allowance = TrafficAllowanceDraft(
            flow: bytes == 0 ? TrafficAllowance.unlimited : 0, flowMiB: mib
        )
        if bytes % TrafficAllowance.bytesPerMiB != 0 {
            allowance.unit = .megabytes
            allowance.amount = String(Double(bytes) / Double(TrafficAllowance.bytesPerMiB))
        }
        initialTraffic = allowance
        _traffic = State(initialValue: allowance)
        _name = State(initialValue: share?.name ?? "")
        _nodeID = State(initialValue: share?.nodeId)
        _from = State(initialValue: String(share?.portRangeStart ?? 10_000))
        _to = State(initialValue: String(share?.portRangeEnd ?? 20_000))
        _domains = State(initialValue: share?.allowedDomains ?? "")
        _ips = State(initialValue: share?.allowedIps ?? "")
        _permanent = State(initialValue: share?.expires == nil)
        _expiry = State(initialValue: share?.expires ?? .now.addingTimeInterval(30 * 86_400))
    }

    var body: some View {
        NavigationStack {
            ManagementForm(title: share == nil ? "新增共享" : "编辑共享") {
                Section("共享资料") {
                    TextField("共享名称", text: $name).accessibilityIdentifier("panelSharing.name")
                    if let share {
                        LabeledContent("本地节点", value: nodes.first { $0.id == share.nodeId }?.name ?? "节点 \(share.nodeId)")
                    } else {
                        Picker("本地节点", selection: $nodeID) {
                            Text("选择节点").tag(Int64?.none)
                            ForEach(nodes) { node in Text(node.name).tag(Optional(node.id)) }
                        }
                        .accessibilityIdentifier("panelSharing.node")
                    }
                }
                Section("端口和用量") {
                    TextField("起始端口", text: $from).keyboardType(.numberPad)
                    TextField("结束端口", text: $to).keyboardType(.numberPad)
                    TrafficAllowanceFields(draft: $traffic)
                }
                Section {
                    if share == nil {
                        TextField("有效期（天）", text: $expiryDays).keyboardType(.numberPad)
                    } else {
                        Toggle("永久有效", isOn: $permanent)
                        if !permanent { DatePicker("到期时间", selection: $expiry) }
                    }
                } header: {
                    Text("有效期")
                } footer: {
                    if share == nil { Text("填写 0 表示永久有效。") }
                }
                Section {
                    TextField("允许的域名", text: $domains, axis: .vertical)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("允许的 IP 或 CIDR", text: $ips, axis: .vertical)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                } header: {
                    Text("来源限制")
                } footer: {
                    Text("多个来源用逗号或换行分隔。留空表示不限该项。")
                }
            }
            .disabled(working)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.disabled(working)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(working ? "保存中" : "保存") { save() }.disabled(working)
                        .accessibilityIdentifier("panelSharing.save")
                }
            }
            .interactiveDismissDisabled(working)
            .alert("无法保存共享", isPresented: Binding(
                get: { error != nil }, set: { if !$0 { error = nil } }
            )) {
                Button("好", role: .cancel) {}
            } message: {
                Text(error ?? "")
            }
        }
    }

    private func input() throws -> PanelShareInput {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw PanelError.invalidInput("请输入共享名称。") }
        if share == nil, nodeID == nil { throw PanelError.invalidInput("请选择要共享的本地节点。") }
        guard let start = Int(from), let end = Int(to), (0...65_535).contains(start),
              (start...65_535).contains(end) else {
            throw PanelError.invalidInput("端口须在 0 至 65535 之间，且起始端口不能大于结束端口。")
        }
        let limit: Int64
        if let share, traffic == initialTraffic {
            limit = share.maxBandwidth
        } else {
            let amount = try traffic.validated()
            limit = amount.flowMiB * TrafficAllowance.bytesPerMiB
        }
        return PanelShareInput(
            id: share?.id, nodeId: share == nil ? nodeID : nil, name: title, maxBandwidth: limit,
            expiryTime: try expiryTimestamp(), portRangeStart: start, portRangeEnd: end,
            allowedDomains: sourceList(domains), allowedIps: sourceList(ips)
        )
    }

    private func expiryTimestamp() throws -> Int64 {
        if let share {
            if permanent { return 0 }
            if expiry == share.expires { return share.expiryTime }
            return Int64((expiry.timeIntervalSince1970 * 1_000).rounded())
        }
        let now = Int64(Date.now.timeIntervalSince1970 * 1_000)
        guard let days = Int64(expiryDays), days >= 0, days <= (Int64.max - now) / 86_400_000 else {
            throw PanelError.invalidInput("有效期须为有效的天数。")
        }
        return days == 0 ? 0 : now + days * 86_400_000
    }

    private func sourceList(_ text: String) -> String {
        text.split(whereSeparator: { $0 == "," || $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: ",")
    }

    private func save() {
        let payload: PanelShareInput
        do {
            payload = try input()
        } catch {
            self.error = SessionStore.message(for: error)
            return
        }
        working = true
        error = nil
        Task {
            defer { working = false }
            do {
                try await session.api.savePanelShare(payload)
                await onSaved()
                dismiss()
            } catch {
                self.error = store.message(for: error, session: session)
            }
        }
    }
}
