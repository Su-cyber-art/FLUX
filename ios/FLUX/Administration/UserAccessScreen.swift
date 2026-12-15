import SwiftUI

struct UserAccessScreen: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.native) private var palette

    let session: PanelSession
    let user: ManagedUser

    @State private var grants: [UserTunnelGrant]?
    @State private var monitoring: Bool?
    @State private var grantError: String?
    @State private var monitorError: String?
    @State private var notice: String?
    @State private var workingOnGrant = false
    @State private var workingOnMonitoring = false
    @State private var assigning = false
    @State private var editing: UserTunnelGrant?
    @State private var pending: GrantAction?
    @State private var grantRevision = 0
    @State private var monitorRevision = 0

    private enum GrantAction {
        case resetTraffic(UserTunnelGrant)
        case remove(UserTunnelGrant)

        var title: String {
            switch self {
            case .resetTraffic(let grant): "重置「\(grant.tunnelName)」流量"
            case .remove(let grant): "移除「\(grant.tunnelName)」权限"
            }
        }

        var message: String {
            switch self {
            case .resetTraffic: "将清空这条隧道权限的累计流量。"
            case .remove: "移除权限时，面板会同时清理该用户在此隧道上的转发规则。"
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NativeDesign.gap) {
                if let notice { NativeCallout(text: notice) }
                monitorPanel
                HStack(spacing: 8) {
                    NativeSectionTitle(title: "已分配的隧道")
                    if let grants, !grants.isEmpty {
                        NativeCountPill(count: grants.count).padding(.top, 4)
                    }
                }
                grantList
            }
            .padding(NativeDesign.page)
        }
        .background { NativeBackground() }
        .navigationTitle("\(user.user) · 权限")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("分配隧道", systemImage: "plus") { assigning = true }
                    .disabled(grants == nil || workingOnGrant)
                    .accessibilityIdentifier("userAccess.assign")
            }
        }
        .task { await reload() }
        .refreshable {
            notice = nil
            await reload()
        }
        .sheet(isPresented: $assigning) {
            UserTunnelAssignmentSheet(
                session: session, user: user, assigned: Set((grants ?? []).map(\.tunnelId))
            ) { success in
                let latest = await loadGrants()
                if success {
                    notice = latest != nil ? "隧道权限已分配。" : "面板已提交分配，权限列表暂未刷新。"
                }
                return latest.map { Set($0.map(\.tunnelId)) }
            }
        }
        .sheet(item: $editing) { grant in
            UserTunnelGrantEditor(session: session, grant: grant) {
                notice = await loadGrants() != nil ? "隧道权限已保存。" : "面板已保存权限，列表暂未刷新。"
            } onFailed: {
                await loadGrants()
            }
        }
        .confirmationDialog(
            pending?.title ?? "确认操作",
            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
            titleVisibility: .visible,
            presenting: pending
        ) { action in
            Button("确认", role: .destructive) { perform(action) }
            Button("取消", role: .cancel) {}
        } message: { action in
            Text(action.message)
        }
    }

    private var monitorPanel: some View {
        NativePanel {
            VStack(alignment: .leading, spacing: 10) {
                NativeCardHeader(title: "监控权限", systemImage: "waveform.path.ecg", tint: NativeDesign.rose) {
                    if let monitoring {
                        NativeStatusBadge(
                            title: monitoring ? "已开通" : "未开通",
                            color: monitoring ? NativeDesign.positive : NativeDesign.slate
                        )
                    }
                }
                if let monitoring {
                    Toggle("允许访问监控", isOn: Binding(
                        get: { self.monitoring ?? monitoring },
                        set: updateMonitoring
                    ))
                    .tint(NativeDesign.positive)
                    .disabled(workingOnMonitoring)
                    .accessibilityIdentifier("userAccess.monitor")
                } else if monitorError == nil {
                    NativeLoading(title: "正在读取监控权限", minHeight: 60)
                }
                Text("权限包括查看监控和管理 TCP／ICMP 服务监控。")
                    .font(.footnote).foregroundStyle(palette.secondary)
                if let monitorError {
                    NativeCallout(text: monitorError, tone: .critical)
                    Button("重试读取监控权限") { Task { await loadMonitoring() } }
                        .buttonStyle(.glass)
                        .disabled(workingOnMonitoring)
                }
            }
        }
    }

    @ViewBuilder
    private var grantList: some View {
        if let grantError {
            NativeCallout(text: grantError, tone: .critical)
            Button("重试读取隧道权限") { Task { await loadGrants() } }
                .buttonStyle(.glass)
                .disabled(workingOnGrant)
        }
        if let grants {
            if grants.isEmpty {
                NativeEmptyState(
                    title: "暂无隧道权限", systemImage: "point.3.connected.trianglepath.dotted",
                    message: "使用右上角的分配按钮选择隧道。"
                )
            } else {
                LazyVStack(spacing: NativeDesign.gap) {
                    ForEach(grants) { grant in grantCard(grant) }
                }
            }
        } else if grantError == nil {
            NativeLoading(title: "正在读取隧道权限", minHeight: 140)
        }
    }

    private func grantCard(_ grant: UserTunnelGrant) -> some View {
        let limit = TrafficAllowance(flow: grant.flow, flowMiB: grant.flowMiB ?? 0).bytes

        return NativePanel(radius: NativeDesign.tileRadius) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 13) {
                    NativeIconBadge(
                        systemImage: "point.3.connected.trianglepath.dotted",
                        tint: grant.isEnabled ? NativeDesign.violet : NativeDesign.slate,
                        size: 34, style: .soft
                    )
                        .saturation((grant.isEnabled) ? 1 : 0.15)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(grant.tunnelName).font(.body.weight(.semibold)).foregroundStyle(palette.ink).lineLimit(1)
                        NativeStatusBadge(
                            title: grant.isEnabled ? "启用" : "禁用",
                            color: grant.isEnabled ? NativeDesign.positive : NativeDesign.slate
                        )
                    }
                    Spacer(minLength: 12)
                    Menu {
                        Button("编辑权限", systemImage: "pencil") { editing = grant }
                        Button("重置流量", systemImage: "arrow.counterclockwise") { pending = .resetTraffic(grant) }
                        Button("移除权限", systemImage: "trash", role: .destructive) { pending = .remove(grant) }
                    } label: {
                        Label("隧道权限操作", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
                            .font(.title3)
                            .foregroundStyle(palette.secondary)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityIdentifier("userAccess.grantActions.\(grant.id)")
                    .disabled(workingOnGrant)
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("流量用量").font(.caption).foregroundStyle(palette.secondary)
                        Spacer(minLength: 4)
                        Text(Traffic(grant.traffic).description)
                            .font(.system(.subheadline, design: .rounded).weight(.semibold).monospacedDigit())
                            .foregroundStyle(palette.ink)
                        Text("/ \(grant.trafficLimit)")
                            .font(.caption.monospacedDigit()).foregroundStyle(palette.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    if let limit, limit > 0 {
                        NativeMeter(value: grant.traffic / limit, height: 5)
                            .accessibilityHidden(true)
                    }
                }
                .padding(10)
                .background(palette.well.opacity(0.55), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                LabeledContent("规则数量上限", value: grant.num == 99_999 ? "不限" : "\(grant.num)")
                LabeledContent("限速", value: grant.speedLimitName ?? "不限速")
                LabeledContent("到期时间", value: PanelExpiry.title(grant.expires))
                LabeledContent("重置日期", value: grant.flowResetTime == 0 ? "不自动重置" : "每月 \(grant.flowResetTime) 日")
            }
            .font(.subheadline)
        }
    }

    private func reload() async {
        async let currentGrants = loadGrants()
        if !workingOnMonitoring { await loadMonitoring() }
        _ = await currentGrants
    }

    @discardableResult
    private func loadGrants() async -> [UserTunnelGrant]? {
        grantRevision += 1
        let request = grantRevision
        grantError = nil
        do {
            let fresh = try await session.api.userTunnelGrants(user.id)
            try Task.checkCancellation()
            guard request == grantRevision, store.session == session else { return nil }
            grants = fresh
            return fresh
        } catch {
            if request == grantRevision {
                grantError = store.message(for: error, session: session)
            }
            return nil
        }
    }

    private func loadMonitoring() async {
        monitorRevision += 1
        let request = monitorRevision
        monitorError = nil
        do {
            let permitted = try await session.api.monitoringUsers()
            try Task.checkCancellation()
            if request == monitorRevision, store.session == session {
                monitoring = permitted.contains(user.id)
            }
        } catch {
            if request == monitorRevision {
                monitorError = store.message(for: error, session: session)
            }
        }
    }

    private func updateMonitoring(_ enabled: Bool) {
        guard !workingOnMonitoring, let current = monitoring, current != enabled else { return }
        workingOnMonitoring = true
        monitoring = enabled
        monitorError = nil
        monitorRevision += 1
        Task {
            defer { workingOnMonitoring = false }
            do {
                try await session.api.setUserMonitoring(user.id, enabled: enabled)
                await loadMonitoring()
                if monitorError == nil { notice = enabled ? "监控权限已开通。" : "监控权限已撤销。" }
            } catch {
                let message = store.message(for: error, session: session)
                monitoring = current
                if let message {
                    await loadMonitoring()
                    monitorError = message
                }
            }
        }
    }

    private func perform(_ action: GrantAction) {
        guard !workingOnGrant else { return }
        workingOnGrant = true
        notice = nil
        Task {
            defer { workingOnGrant = false }
            do {
                switch action {
                case .resetTraffic(let grant):
                    try await session.api.resetUserTraffic(grant.id, scope: .tunnel)
                case .remove(let grant):
                    try await session.api.removeUserTunnel(grant.id)
                    grants?.removeAll { $0.id == grant.id }
                }
                notice = await loadGrants() != nil ? "操作已完成。" : "面板已提交操作，权限列表暂未刷新。"
            } catch {
                if let message = store.message(for: error, session: session) {
                    await loadGrants()
                    notice = message
                }
            }
        }
    }
}

private struct UserTunnelAssignmentSheet: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let session: PanelSession
    let user: ManagedUser
    let onFinished: (Bool) async -> Set<Int64>?

    @State private var assigned: Set<Int64>
    @State private var options: PageLoad<Options> = .loading
    @State private var selected: [Int64: UserTunnelAssignment] = [:]
    @State private var query = ""
    @State private var revision = 0
    @State private var working = false
    @State private var error: String?

    private struct Options {
        let tunnels: [TunnelChoice]
        let speeds: [SpeedLimit]
    }

    init(session: PanelSession, user: ManagedUser, assigned: Set<Int64>, onFinished: @escaping (Bool) async -> Set<Int64>?) {
        self.session = session
        self.user = user
        self.onFinished = onFinished
        _assigned = State(initialValue: assigned)
    }

    var body: some View {
        NavigationStack {
            ManagementForm(title: "分配隧道") {
                if let error { FormNotice(text: error) }
                switch options {
                case .loading:
                    Section { ProgressView("正在读取隧道与限速策略") }
                case .failed(let error):
                    Section {
                        NativeMessage(text: error)
                        Button("重试") { revision += 1 }
                    }
                case .loaded(let choices):
                    selection(choices)
                }
            }
            .searchable(text: $query, prompt: "搜索隧道")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.disabled(working) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("分配", action: assign).disabled(selected.isEmpty || working)
                        .accessibilityIdentifier("userAccess.confirmAssign")
                }
            }
            .interactiveDismissDisabled(working)
            .task(id: revision) { await load() }
        }
    }

    private func selection(_ choices: Options) -> some View {
        let available = choices.tunnels.filter {
            !assigned.contains($0.id) && (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query))
        }

        return Section {
            if available.isEmpty {
                Text("暂无可分配的隧道").foregroundStyle(.secondary)
            } else {
                ForEach(available) { tunnel in
                    Toggle(tunnel.name, isOn: selectedBinding(tunnel.id))
                        .accessibilityIdentifier("userAccess.tunnel.\(tunnel.id)")
                    if selected[tunnel.id] != nil {
                        UserSpeedPicker(title: "此隧道限速", choices: choices.speeds, selection: speedBinding(tunnel.id))
                    }
                }
            }
        } header: {
            Text("已选 \(selected.count) 条隧道")
        } footer: {
            Text("流量额度、规则数量、到期时间和重置日继承该用户的设置。")
        }
        .disabled(working)
    }

    private func selectedBinding(_ id: Int64) -> Binding<Bool> {
        Binding(get: { selected[id] != nil }, set: { value in
            if value {
                selected[id] = UserTunnelAssignment(tunnelId: id, speedId: nil)
            } else {
                selected.removeValue(forKey: id)
            }
        })
    }

    private func speedBinding(_ id: Int64) -> Binding<Int64?> {
        Binding(get: { selected[id]?.speedId }, set: { value in
            if selected[id] != nil {
                selected[id] = UserTunnelAssignment(tunnelId: id, speedId: value)
            }
        })
    }

    private func load() async {
        options = .loading
        do {
            async let tunnels: [TunnelChoice] = session.api.require(await session.api.post("tunnel/list"))
            async let speeds = session.api.speedLimits()
            let (available, limits) = try await (tunnels, speeds)
            try Task.checkCancellation()
            options = .loaded(Options(tunnels: available, speeds: limits.filter { !$0.representsUnlimited }))
        } catch {
            if let message = store.message(for: error, session: session) { options = .failed(message) }
        }
    }

    private func assign() {
        guard !working, !selected.isEmpty else { return }
        working = true
        error = nil
        let items = selected.values.sorted { $0.tunnelId < $1.tunnelId }
        Task {
            defer { working = false }
            do {
                try await session.api.assignUserTunnels(user.id, tunnels: items)
                _ = await onFinished(true)
                dismiss()
            } catch {
                self.error = store.message(for: error, session: session)
                // The batch endpoint may have assigned some entries before returning the error.
                if self.error != nil, let actual = await onFinished(false) {
                    assigned = actual
                    selected = selected.filter { !actual.contains($0.key) }
                }
            }
        }
    }
}
