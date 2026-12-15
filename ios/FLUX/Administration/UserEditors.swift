import SwiftUI

struct TrafficAllowanceFields: View {
    @Binding var draft: TrafficAllowanceDraft

    var body: some View {
        Toggle("流量不限", isOn: $draft.unlimited)
        if !draft.unlimited {
            TextField("流量额度", text: $draft.amount)
                .keyboardType(.decimalPad)
                .accessibilityIdentifier("user.flow")
            Picker("流量单位", selection: $draft.unit) {
                ForEach(TrafficAllocationUnit.allCases) { unit in
                    Text(unit.rawValue).tag(unit)
                }
            }
        }
    }
}

struct ExpiryFields: View {
    @Binding var draft: ExpiryDraft

    var body: some View {
        Toggle("永久有效", isOn: $draft.unlimited)
        if !draft.unlimited {
            DatePicker("到期时间", selection: $draft.date, displayedComponents: .date)
                .accessibilityIdentifier("user.expiration")
        }
    }
}

struct ResetDayPicker: View {
    @Binding var day: Int

    var body: some View {
        Picker("流量重置日期", selection: $day) {
            Text("不自动重置").tag(0)
            ForEach(1...31, id: \.self) { value in
                Text("每月 \(value) 日").tag(value)
            }
            if !(0...31).contains(day) {
                Text("当前设置：\(day)").tag(day)
            }
        }
    }
}

private enum AllocationValidation {
    static func ruleCount(_ value: String) throws -> Int {
        guard let number = Int(value.trimmingCharacters(in: .whitespacesAndNewlines)),
              (1...99_999).contains(number) else {
            throw PanelError.invalidInput("规则数量须为 1–99999，99999 表示不限。")
        }
        return number
    }

    static func nonnegative(_ value: String, name: String) throws -> Int64 {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return 0 }
        guard let number = Int64(text), number >= 0 else {
            throw PanelError.invalidInput("\(name)须为非负整数。")
        }
        return number
    }
}

struct UserEditor: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let session: PanelSession
    let user: ManagedUser?
    let onSaved: ([String]) async -> Void
    let onFailed: () async -> Void

    @State private var name: String
    @State private var password = ""
    @State private var enabled: Bool
    @State private var traffic: TrafficAllowanceDraft
    @State private var expires: ExpiryDraft
    @State private var rules: String
    @State private var resetDay: Int
    @State private var connections: String
    @State private var daily: String
    @State private var monthly: String
    @State private var groups: [PanelGroup]?
    @State private var groupIDs: Set<Int64> = []
    @State private var groupError: String?
    @State private var groupRevision = 0
    @State private var working = false
    @State private var error: String?

    init(
        session: PanelSession, user: ManagedUser?,
        onSaved: @escaping ([String]) async -> Void, onFailed: @escaping () async -> Void
    ) {
        self.session = session
        self.user = user
        self.onSaved = onSaved
        self.onFailed = onFailed
        _name = State(initialValue: user?.user ?? "")
        _enabled = State(initialValue: user?.isEnabled ?? true)
        _traffic = State(initialValue: TrafficAllowanceDraft(flow: user?.flow ?? 1_000, flowMiB: user?.flowMiB))
        _expires = State(initialValue: ExpiryDraft(user?.expTime))
        _rules = State(initialValue: String(user?.num ?? 10))
        _resetDay = State(initialValue: user?.flowResetTime ?? 0)
        _connections = State(initialValue: Self.fieldValue(Int64(user?.maxConn ?? 0)))
        _daily = State(initialValue: Self.fieldValue(user?.dailyQuotaGB ?? 0))
        _monthly = State(initialValue: Self.fieldValue(user?.monthlyQuotaGB ?? 0))
    }

    var body: some View {
        NavigationStack {
            ManagementForm(title: user == nil ? "新增用户" : "编辑用户") {
                Section("账号") {
                    TextField("用户名", text: $name)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("user.name")
                    SecureField(user == nil ? "密码" : "新密码（留空保留原密码）", text: $password)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("user.password")
                    Toggle("启用账号", isOn: $enabled)
                        .accessibilityIdentifier("user.enabled")
                }
                .disabled(working)

                Section("额度与期限") {
                    TrafficAllowanceFields(draft: $traffic)
                    TextField("规则数量（99999 为不限）", text: $rules)
                        .keyboardType(.numberPad)
                        .accessibilityIdentifier("user.ruleLimit")
                    ResetDayPicker(day: $resetDay)
                    TextField("最大连接数（0 为不限）", text: $connections)
                        .keyboardType(.numberPad)
                        .accessibilityIdentifier("user.connections")
                    ExpiryFields(draft: $expires)
                }
                .disabled(working)

                Section {
                    TextField("每日上限（GB）", text: $daily)
                        .keyboardType(.numberPad)
                        .accessibilityIdentifier("user.dailyQuota")
                    TextField("每月上限（GB）", text: $monthly)
                        .keyboardType(.numberPad)
                        .accessibilityIdentifier("user.monthlyQuota")
                } header: {
                    Text("额外流量配额")
                } footer: {
                    Text("留空或填 0 表示不限。达到配额时，面板会暂停该用户的转发。")
                }
                .disabled(working)

                Section("用户分组") {
                    if let groups {
                        if groups.isEmpty {
                            Text("暂无用户分组").foregroundStyle(.secondary)
                        } else {
                            ForEach(groups) { group in
                                Toggle(isOn: selection(group.id)) {
                                    if group.active {
                                        Text(group.name)
                                    } else {
                                        Text("\(group.name)（停用）")
                                    }
                                }
                            }
                        }
                    } else if let groupError {
                        NativeMessage(text: groupError)
                        Button("重试读取分组") { groupRevision += 1 }
                    } else {
                        ProgressView("正在读取分组")
                    }
                }
                .disabled(working)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.disabled(working)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save).disabled(working)
                        .accessibilityIdentifier("user.save")
                }
            }
            .interactiveDismissDisabled(working)
            .task(id: groupRevision) { await loadGroups() }
            .alert("保存用户失败", isPresented: Binding(
                get: { error != nil }, set: { if !$0 { error = nil } }
            ), presenting: error) { _ in
                Button("好") { error = nil }
            } message: { message in
                Text(message)
            }
        }
    }

    private static func fieldValue(_ value: Int64) -> String {
        value == 0 ? "" : String(value)
    }

    private func selection(_ id: Int64) -> Binding<Bool> {
        Binding(get: { groupIDs.contains(id) }, set: { selected in
            if selected { groupIDs.insert(id) } else { groupIDs.remove(id) }
        })
    }

    private func loadGroups() async {
        groupError = nil
        do {
            async let options = session.api.userGroupOptions()
            let selected: [Int64]
            if let id = user?.id {
                selected = try await session.api.userGroupIDs(id)
            } else {
                selected = []
            }
            let choices = try await options
            try Task.checkCancellation()
            groupIDs = Set(selected)
            groups = choices
        } catch {
            groupError = store.message(for: error, session: session)
        }
    }

    private func draft() throws -> UserInput {
        let username = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !username.isEmpty else { throw PanelError.invalidInput("请输入用户名。") }
        if user == nil, password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw PanelError.invalidInput("请输入密码。")
        }

        let quota = try traffic.validated()
        let maximum = try AllocationValidation.nonnegative(connections, name: "最大连接数")
        guard let maxConn = Int(exactly: maximum) else {
            throw PanelError.invalidInput("最大连接数超出范围。")
        }
        return try UserInput(
            id: user?.id, user: username, pwd: password.isEmpty ? nil : password,
            status: enabled ? 1 : 0, flow: quota.flow, flowMiB: quota.flowMiB,
            num: AllocationValidation.ruleCount(rules), expTime: expires.milliseconds(), flowResetTime: resetDay,
            maxConn: maxConn, dailyQuotaGB: AllocationValidation.nonnegative(daily, name: "每日配额"),
            monthlyQuotaGB: AllocationValidation.nonnegative(monthly, name: "每月配额"),
            groupIds: groups == nil ? nil : groupIDs.sorted()
        )
    }

    private func save() {
        guard !working else { return }
        let input: UserInput
        do {
            input = try draft()
        } catch {
            self.error = SessionStore.message(for: error)
            return
        }

        working = true
        error = nil
        Task {
            defer { working = false }
            do {
                let warnings = try await session.api.saveUser(input)
                await onSaved(warnings)
                dismiss()
            } catch {
                self.error = store.message(for: error, session: session)
                // User updates can save the account before reporting a deployment failure.
                if self.error != nil { await onFailed() }
            }
        }
    }
}

struct UserTunnelGrantEditor: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let session: PanelSession
    let grant: UserTunnelGrant
    let onSaved: () async -> Void
    let onFailed: () async -> Void

    @State private var traffic: TrafficAllowanceDraft
    @State private var expires: ExpiryDraft
    @State private var ruleCount: String
    @State private var resetDay: Int
    @State private var enabled: Bool
    @State private var speedID: Int64?
    @State private var lookup: PageLoad<[SpeedLimit]> = .loading
    @State private var unsupportedSpeed = false
    @State private var revision = 0
    @State private var working = false
    @State private var error: String?

    init(
        session: PanelSession, grant: UserTunnelGrant,
        onSaved: @escaping () async -> Void,
        onFailed: @escaping () async -> Void
    ) {
        self.session = session
        self.grant = grant
        self.onSaved = onSaved
        self.onFailed = onFailed
        _traffic = State(initialValue: TrafficAllowanceDraft(flow: grant.flow, flowMiB: grant.flowMiB))
        _expires = State(initialValue: ExpiryDraft(grant.expTime))
        _ruleCount = State(initialValue: String(grant.num))
        _resetDay = State(initialValue: grant.flowResetTime)
        _enabled = State(initialValue: grant.isEnabled)
        _speedID = State(initialValue: grant.speedId)
    }

    var body: some View {
        NavigationStack {
            ManagementForm(title: "编辑隧道权限") {
                Section(grant.tunnelName) {
                    Toggle("启用权限", isOn: $enabled)
                    TrafficAllowanceFields(draft: $traffic)
                    TextField("规则数量（99999 为不限）", text: $ruleCount)
                        .keyboardType(.numberPad)
                    ResetDayPicker(day: $resetDay)
                    ExpiryFields(draft: $expires)
                }
                .disabled(working)
                Section("限速策略") {
                    switch lookup {
                    case .loading: ProgressView("正在读取限速策略")
                    case .failed(let error):
                        NativeMessage(text: error)
                        Button("重试") { revision += 1 }
                    case .loaded(let speeds):
                        UserSpeedPicker(title: "限速", choices: speeds, selection: $speedID)
                        if unsupportedSpeed && speedID == nil {
                            Text("原限速策略已失效。保存后将按不限速处理。")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                .disabled(working)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.disabled(working) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save).disabled(working || !speedChoicesReady)
                }
            }
            .interactiveDismissDisabled(working)
            .task(id: revision) { await loadSpeeds() }
            .alert("保存权限失败", isPresented: Binding(
                get: { error != nil }, set: { if !$0 { error = nil } }
            ), presenting: error) { _ in
                Button("好") { error = nil }
            } message: { message in
                Text(message)
            }
        }
    }

    private var speedChoicesReady: Bool {
        if case .loaded = lookup { return true }
        return false
    }

    private func loadSpeeds() async {
        lookup = .loading
        do {
            let choices = try await session.api.speedLimits().filter { !$0.representsUnlimited }
            try Task.checkCancellation()
            if let current = speedID, !choices.contains(where: { $0.id == current }) {
                unsupportedSpeed = true
                speedID = nil
            }
            lookup = .loaded(choices)
        } catch {
            if let message = store.message(for: error, session: session) { lookup = .failed(message) }
        }
    }

    private func save() {
        guard !working, speedChoicesReady else { return }
        let input: UserTunnelGrantInput
        do {
            let quota = try traffic.validated()
            input = try UserTunnelGrantInput(
                id: grant.id, flow: quota.flow, flowMiB: quota.flowMiB, num: AllocationValidation.ruleCount(ruleCount),
                expTime: expires.milliseconds(), flowResetTime: resetDay,
                speedId: speedID, status: enabled ? 1 : 0
            )
        } catch {
            self.error = SessionStore.message(for: error)
            return
        }

        working = true
        error = nil
        Task {
            defer { working = false }
            do {
                try await session.api.updateUserTunnel(input)
                await onSaved()
                dismiss()
            } catch {
                self.error = store.message(for: error, session: session)
                if self.error != nil { await onFailed() }
            }
        }
    }
}

struct UserSpeedPicker: View {
    let title: String
    let choices: [SpeedLimit]
    @Binding var selection: Int64?

    var body: some View {
        Picker(title, selection: $selection) {
            Text("不限速").tag(nil as Int64?)
            ForEach(choices) { limit in
                Text("\(limit.name) · \(limit.displayRate)").tag(Optional(limit.id))
            }
        }
    }
}
