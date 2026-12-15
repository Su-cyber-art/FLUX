import SwiftUI

struct ForwardFilter {
    var name = ""
    var owner: Int64?
    var tunnel: Int64?
    var port = ""
    var target = ""

    func count(defaultOwner: Int64?) -> Int {
        [!name.isEmpty, owner != defaultOwner, tunnel != nil, !port.isEmpty, !target.isEmpty].count { $0 }
    }

    func includes(_ rule: ForwardRule) -> Bool {
        (name.isEmpty || rule.name.localizedCaseInsensitiveContains(name))
            && (owner == nil || rule.userId == owner)
            && (tunnel == nil || rule.tunnelId == tunnel)
            && (port.isEmpty || rule.inPort.map(String.init) == port)
            && (target.isEmpty || rule.targets.contains { $0.localizedCaseInsensitiveContains(target) })
    }
}

struct ForwardFilterEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var filter: ForwardFilter
    let rules: [ForwardRule]
    let admin: Bool
    let defaultOwner: Int64?

    @State private var draft = ForwardFilter()

    var body: some View {
        NavigationStack {
            ManagementForm(title: "筛选规则") {
                Section {
                    TextField("规则名称", text: $draft.name)
                    if admin {
                        Picker("所属用户", selection: $draft.owner) {
                            Text("全部用户").tag(nil as Int64?)
                            ForEach(ownerOptions, id: \.id) { user in
                                Text(user.name).tag(Optional(user.id))
                            }
                        }
                    }
                    Picker("所属隧道", selection: $draft.tunnel) {
                        Text("全部隧道").tag(nil as Int64?)
                        ForEach(tunnelOptions, id: \.id) { tunnel in
                            Text(tunnel.name).tag(Optional(tunnel.id))
                        }
                    }
                    TextField("入口端口（精确匹配）", text: $draft.port)
                        .keyboardType(.numberPad)
                    TextField("目标地址或端口", text: $draft.target)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                Section {
                    Button("清除条件") { draft = ForwardFilter(owner: defaultOwner) }
                        .disabled(draft.count(defaultOwner: defaultOwner) == 0)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("应用") {
                        draft.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        draft.target = draft.target.trimmingCharacters(in: .whitespacesAndNewlines)
                        draft.port = draft.port.trimmingCharacters(in: .whitespacesAndNewlines)
                        filter = draft
                        dismiss()
                    }
                }
            }
            .onAppear { draft = filter }
        }
    }

    private var ownerOptions: [(id: Int64, name: String)] {
        var seen: Set<Int64> = []
        return rules.compactMap { rule in
            guard let id = rule.userId, seen.insert(id).inserted else { return nil }
            return (id, rule.userName ?? "用户 \(id)")
        }
    }

    private var tunnelOptions: [(id: Int64, name: String)] {
        var seen: Set<Int64> = []
        return rules.compactMap { rule in
            guard let id = rule.tunnelId, seen.insert(id).inserted else { return nil }
            return (id, rule.tunnel)
        }
    }
}

struct ForwardOrderEditor: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let session: PanelSession
    let onSaved: () async -> Void

    @State private var rules: [ForwardRule]
    @State private var saving = false
    @State private var error: String?

    init(session: PanelSession, rules: [ForwardRule], onSaved: @escaping () async -> Void) {
        self.session = session
        self.onSaved = onSaved
        _rules = State(initialValue: rules)
    }

    var body: some View {
        NavigationStack {
            List {
                if let error { NativeMessage(text: error) }
                ForEach(rules) { rule in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(rule.name)
                        Text(rule.tunnel).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .onMove { rules.move(fromOffsets: $0, toOffset: $1) }
            }
            .environment(\.editMode, .constant(.active))
            .scrollContentBackground(.hidden)
            .background { NativeBackground() }
            .navigationTitle("调整规则顺序")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存顺序", action: save).disabled(saving)
                }
            }
            .interactiveDismissDisabled(saving)
        }
    }

    private func save() {
        guard !saving else { return }
        saving = true
        error = nil
        Task {
            defer { saving = false }
            do {
                try await session.api.orderForwards(rules.map(\.id))
                await onSaved()
                dismiss()
            } catch {
                self.error = store.message(for: error, session: session)
            }
        }
    }
}

struct ForwardMoveEditor: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let session: PanelSession
    let count: Int
    let onSubmit: (Int64) async throws -> Void

    @State private var choices: [TunnelChoice]?
    @State private var tunnelId: Int64?
    @State private var error: String?
    @State private var saving = false
    @State private var reload = 0

    var body: some View {
        NavigationStack {
            ManagementForm(title: "更换隧道") {
                Section {
                    if let choices {
                        Picker("目标隧道", selection: $tunnelId) {
                            Text("选择隧道").tag(nil as Int64?)
                            ForEach(choices) { Text($0.name).tag(Optional($0.id)) }
                        }
                    } else if error == nil {
                        ProgressView("正在读取可用隧道")
                    } else {
                        Button("重试") { reload += 1 }
                    }
                } footer: {
                    Text("将所选 \(count) 项规则迁至目标隧道，入口端口会按目标隧道重新分配。")
                }
                if let error { FormNotice(text: error) }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("更换", action: move).disabled(saving || tunnelId == nil)
                }
            }
            .interactiveDismissDisabled(saving)
            .task(id: reload) {
                error = nil
                do {
                    choices = try await session.api.forwardTunnels()
                } catch {
                    self.error = store.message(for: error, session: session)
                }
            }
        }
    }

    private func move() {
        guard !saving, let tunnelId else { return }
        saving = true
        error = nil
        Task {
            defer { saving = false }
            do {
                try await onSubmit(tunnelId)
            } catch {
                self.error = store.message(for: error, session: session)
            }
        }
    }
}
