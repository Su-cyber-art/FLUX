import Observation
import SwiftUI

enum NodeRenewalFilter: String, CaseIterable, Identifiable, Hashable {
    case all, dueSoon, overdue, scheduled

    var id: Self { self }
    var title: String {
        switch self {
        case .all: "全部节点"
        case .dueSoon: "7 天内续费"
        case .overdue: "今天到期"
        case .scheduled: "已设置续费"
        }
    }

    func includes(_ node: ManagedNode, now: Date) -> Bool {
        if self == .all { return true }
        guard let date = node.nextRenewal(at: now) else { return false }
        let remaining = date.timeIntervalSince(now)
        switch self {
        case .all: return true
        case .dueSoon: return remaining > 0 && remaining <= 7 * 86_400
        case .overdue: return remaining <= 0
        case .scheduled: return true
        }
    }
}

@MainActor
@Observable
final class ManagedNodesModel {
    private(set) var nodes: [ManagedNode]?
    private(set) var metrics: [Int64: NodeMetrics] = [:]
    private(set) var progress: [Int64: NodeUpgradeProgress] = [:]
    private(set) var usage: [Int64: RemoteNodeUsage] = [:]
    private(set) var issue: String?
    private(set) var usageIssue: String?
    private(set) var realtime = false
    var notice: String?
    private var revision = 0
    private var usageRevision = 0

    @discardableResult
    func load(session: PanelSession, store: SessionStore) async -> [ManagedNode]? {
        revision += 1
        let request = revision
        do {
            let fresh = try await session.api.managedNodes()
            try Task.checkCancellation()
            guard revision == request, store.session == session else { return nil }
            nodes = fresh
            let ids = Set(fresh.map(\.id))
            metrics = metrics.filter { ids.contains($0.key) }
            progress = progress.filter { ids.contains($0.key) }
            issue = nil
            return fresh
        } catch {
            if revision == request { issue = store.message(for: error, session: session) }
            return nil
        }
    }

    func loadUsage(session: PanelSession, store: SessionStore) async {
        usageRevision += 1
        let request = usageRevision
        do {
            let fresh = try await session.api.remoteNodeUsage()
            try Task.checkCancellation()
            guard usageRevision == request, store.session == session else { return }
            usage = Dictionary(uniqueKeysWithValues: fresh.map { ($0.id, $0) })
            usageIssue = nil
        } catch {
            if usageRevision == request { usageIssue = store.message(for: error, session: session) }
        }
    }

    func listen(session: PanelSession, store: SessionStore) async {
        defer { realtime = false }
        while !Task.isCancelled, store.session == session {
            do {
                try await session.api.watchMonitor(opened: { self.realtime = true }, receive: accept)
            } catch {
                realtime = false
                if Task.isCancelled { return }
                if (error as? PanelError)?.unauthorized == true {
                    _ = store.message(for: error, session: session)
                    return
                }
                do { try await Task.sleep(for: .seconds(4)) }
                catch { return }
            }
        }
    }

    func clearProgress(_ ids: [Int64]) {
        for id in ids { progress[id] = nil }
    }

    private func accept(_ event: MonitorEvent) {
        switch event {
        case .status(let id, let value):
            updateStatus(id, value)
        case .metric(let id, let data):
            updateStatus(id, 1)
            metrics[id] = data
        case .upgradeProgress(let id, let update):
            progress[id] = update
        case .deleted(let id):
            nodes?.removeAll { $0.id == id }
            metrics[id] = nil
            progress[id] = nil
            usage[id] = nil
        case .ignored:
            break
        }
    }

    private func updateStatus(_ id: Int64, _ status: Int) {
        if let index = nodes?.firstIndex(where: { $0.id == id }) { nodes?[index].status = status }
    }
}

struct ManagedNodesScreen: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.native) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("flux.nodes.cards") private var showCards = true

    let session: PanelSession

    @State private var model = ManagedNodesModel()
    @State private var filter: NodeRenewalFilter
    @State private var location = Location.local
    @State private var query = ""
    @State private var choosing = false
    @State private var selected: Set<Int64> = []
    @State private var sheet: Sheet?

    private enum Location: String, CaseIterable, Identifiable {
        case local, remote
        var id: Self { self }
        var title: String { self == .local ? "本地节点" : "远程节点" }
    }

    private enum Sheet: Identifiable {
        case create, importRemote, order
        case detail(Int64)
        case upgrade([ManagedNode])
        case remove([ManagedNode])

        var id: String {
            switch self {
            case .create: "create"
            case .importRemote: "import"
            case .order: "order"
            case .detail(let id): "detail-\(id)"
            case .upgrade: "upgrade"
            case .remove: "remove"
            }
        }
    }

    init(session: PanelSession, filter: NodeRenewalFilter = .all) {
        self.session = session
        _filter = State(initialValue: filter)
    }

    private var selectedNodes: [ManagedNode] {
        (model.nodes ?? []).filter { selected.contains($0.id) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NativeDesign.gap) {
                Picker("节点来源", selection: $location) {
                    ForEach(Location.allCases) { item in Text(item.title).tag(item) }
                }
                .pickerStyle(.segmented)
                if let notice = model.notice { NativeCallout(text: notice) }
                if let records = model.nodes {
                    if let issue = model.issue { NativeCallout(text: "节点列表暂未更新。\n\(issue)", tone: .warning) }
                    if location == .remote, let issue = model.usageIssue {
                        NativeCallout(text: "远程使用量暂未更新。\n\(issue)", tone: .warning)
                    }
                    list(records)
                } else if let issue = model.issue {
                    RetryPanel(message: issue) { Task { await reload() } }
                } else {
                    NativeLoading(title: "正在读取节点", minHeight: 150)
                }
            }
            .padding(NativeDesign.page)
        }
        .background { NativeBackground() }
        .navigationTitle("节点管理")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索节点名称、地址或备注")
        .toolbar { actions }
        .onChange(of: location) { _, _ in selected.removeAll() }
        .task(id: location) {
            if location == .remote { await model.loadUsage(session: session, store: store) }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            async let live: Void = model.listen(session: session, store: store)
            await poll()
            await live
        }
        .refreshable { await reload() }
        .sheet(item: $sheet) { sheet in
            sheetContent(sheet)
        }
    }

    @ToolbarContentBuilder
    private var actions: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Picker("按续费状态筛选", selection: $filter) {
                    ForEach(NodeRenewalFilter.allCases) { option in Text(option.title).tag(option) }
                }
                Button(choosing ? "结束批量操作" : "批量选择", systemImage: "checkmark.circle") {
                    choosing.toggle()
                    selected.removeAll()
                }
                Button("调整顺序", systemImage: "arrow.up.arrow.down") { sheet = .order }
                    .disabled((model.nodes?.count ?? 0) < 2)
                Toggle("卡片视图", systemImage: "rectangle.grid.1x2", isOn: $showCards)
            } label: {
                Label("节点操作", systemImage: "ellipsis")
            }
            .accessibilityIdentifier("nodes.actions")
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button(location == .local ? "新增节点" : "导入远程节点", systemImage: "plus") {
                sheet = location == .local ? .create : .importRemote
            }
            .accessibilityIdentifier("nodes.add")
        }
    }

    @ViewBuilder
    private func list(_ records: [ManagedNode]) -> some View {
        let now = Date.now
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let visible = records.filter { node in
            node.remote == (location == .remote) && filter.includes(node, now: now)
                && (keyword.isEmpty || [node.name, node.serverIp, node.serverIpV4, node.serverIpV6, node.remark]
                    .compactMap { $0 }.contains { $0.localizedCaseInsensitiveContains(keyword) })
        }
        if choosing { selectionControls(visible) }
        if visible.isEmpty {
            NativeEmptyState(
                title: "暂无匹配节点", systemImage: "server.rack",
                message: records.isEmpty ? "使用右上角的按钮新增或导入节点。" : "可调整筛选条件或搜索词。"
            )
        } else {
            let online = visible.count(where: \.online)
            summary(total: visible.count, online: online)
            if showCards {
                LazyVStack(spacing: NativeDesign.gap) {
                    ForEach(visible) { node in
                        NativePanel(radius: NativeDesign.tileRadius, padding: 0) { row(node, now: now) }
                    }
                }
            } else {
                NativePanel(padding: 0) {
                    LazyVStack(spacing: 0) {
                        ForEach(visible) { node in
                            row(node, now: now)
                            if node.id != visible.last?.id { NativeDivider(inset: 66) }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private func summary(total: Int, online: Int) -> some View {
        NativePanel(radius: NativeDesign.tileRadius, padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("节点概况").font(.subheadline.weight(.semibold)).foregroundStyle(palette.secondary)
                    Spacer(minLength: 8)
                    NativeStatusBadge(
                        title: model.realtime ? "实时连接" : "定时刷新",
                        color: model.realtime ? NativeDesign.positive : NativeDesign.slate,
                        pulsing: model.realtime
                    )
                }
                HStack(alignment: .center, spacing: 8) {
                    summaryStat("节点", total, tint: palette.ink)
                    summaryStat("在线", online, tint: NativeDesign.positive)
                    summaryStat("离线", total - online, tint: NativeDesign.slate)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("共 \(total) 个，在线 \(online) 个，" + (model.realtime ? "实时连接" : "定时刷新"))
    }

    private func summaryStat(_ title: String, _ value: Int, tint: Color) -> some View {
        NativeStatTile(title: title, value: value.formatted(), tint: tint)
    }

    private func selectionControls(_ visible: [ManagedNode]) -> some View {
        let upgradeable = selectedNodes.filter(\.canUpgrade)
        return NativePanel(radius: NativeDesign.tileRadius) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(palette.tint)
                        .accessibilityHidden(true)
                    Text("已选 \(selectedNodes.count) 个").font(.subheadline.weight(.semibold))
                        .contentTransition(.numericText())
                    Spacer(minLength: 6)
                    Button("全选当前结果") { selected.formUnion(visible.map(\.id)) }.disabled(visible.isEmpty)
                        .buttonStyle(.glass)
                    Button("清空") { selected.removeAll() }.disabled(selected.isEmpty)
                        .buttonStyle(.glass)
                }
                .font(.footnote)
                HStack {
                    if location == .local {
                        Button("升级在线 Agent", systemImage: "arrow.up.circle") { sheet = .upgrade(upgradeable) }
                            .buttonStyle(.glassProminent)
                            .disabled(upgradeable.isEmpty)
                    }
                    Spacer(minLength: 4)
                    Button("删除", systemImage: "trash", role: .destructive) { sheet = .remove(selectedNodes) }
                        .buttonStyle(.glass)
                        .disabled(selectedNodes.isEmpty)
                }
                .font(.subheadline)
            }
        }
        .sensoryFeedback(.selection, trigger: selected)
    }

    private func row(_ node: ManagedNode, now: Date) -> some View {
        let isSelected = selected.contains(node.id)
        let renewal = node.nextRenewal(at: now)
        let cleaning = node.deleteState > 0
        let status = cleaning ? "待清理" : node.online ? "在线" : "离线"
        let color = cleaning ? NativeDesign.caution : node.online ? NativeDesign.positive : NativeDesign.slate
        let dueSoon = renewal.map { $0.timeIntervalSince(now) <= 7 * 86_400 } ?? false
        return Button {
            if choosing {
                if isSelected { selected.remove(node.id) } else { selected.insert(node.id) }
            } else {
                sheet = .detail(node.id)
            }
        } label: {
            HStack(alignment: .center, spacing: 13) {
                if choosing {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isSelected ? palette.tint : palette.tertiary)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 34, height: 34)
                        .accessibilityHidden(true)
                } else {
                    NativeIconBadge(
                        systemImage: "server.rack",
                        tint: color,
                        size: 34, style: .soft
                    )
                        .saturation((node.online && !cleaning) ? 1 : 0.15)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(node.name).font(.body.weight(.medium)).foregroundStyle(palette.ink).lineLimit(1)
                    Text(node.serverIp).font(.caption.monospaced()).foregroundStyle(palette.secondary).lineLimit(1)
                    if showCards {
                        HStack(spacing: 6) {
                            Text(node.remote ? "远程共享" : node.forwardMode.title)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(palette.secondary)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(palette.well.opacity(0.8), in: Capsule())
                            if let renewal {
                                Label(renewal.formatted(.dateTime.month(.defaultDigits).day()), systemImage: "calendar")
                                    .labelStyle(.titleAndIcon)
                                    .fixedSize()
                                    .accessibilityLabel("续费 \(renewal.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.caption.weight(.medium).monospacedDigit())
                                    .foregroundStyle(dueSoon ? NativeDesign.caution : palette.secondary)
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(
                                        (dueSoon ? NativeDesign.caution.opacity(0.13) : palette.well.opacity(0.8)),
                                        in: Capsule()
                                    )
                            }
                        }
                        .lineLimit(1)
                        .padding(.top, 2)
                    }
                }
                Spacer(minLength: 8)
                NativeStatusBadge(title: status, color: color)
                if !choosing {
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                        .foregroundStyle(palette.tertiary).accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, showCards ? 14 : 9)
            .frame(minHeight: NativeDesign.detailRowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("nodes.record.\(node.id)")
    }

    @ViewBuilder
    private func sheetContent(_ sheet: Sheet) -> some View {
        switch sheet {
        case .create:
            NodeEditor(session: session, node: nil) {
                model.notice = "节点已创建。"
                await reload()
            } onFailed: { await reload() }
        case .importRemote:
            RemoteNodeImportSheet(session: session) {
                model.notice = "远程节点已导入。"
                await reload()
            }
        case .order:
            if let records = model.nodes {
                RecordOrderSheet(
                    title: "调整节点顺序", session: session,
                    records: records.map { .init(id: $0.id, name: $0.name) }, persist: session.api.reorderNodes
                ) {
                    model.notice = "节点顺序已保存。"
                    await reload()
                }
            }
        case .detail(let id):
            ManagedNodeDetail(session: session, id: id, model: model)
        case .upgrade(let nodes):
            NodeUpgradeSheet(
                session: session, nodes: nodes, progress: { model.progress[$0] },
                clearProgress: { model.clearProgress(nodes.map(\.id)) }
            ) {
                await reload()
                choosing = false
                selected.removeAll()
            }
        case .remove(let nodes):
            NodeRemovalSheet(session: session, nodes: nodes) {
                await reload()
                choosing = false
                selected.removeAll()
                return model.nodes
            }
        }
    }

    private func reload() async {
        async let update = model.load(session: session, store: store)
        if location == .remote { await model.loadUsage(session: session, store: store) }
        _ = await update
    }

    private func poll() async {
        while !Task.isCancelled, store.session == session {
            await reload()
            do { try await Task.sleep(for: .seconds(15)) }
            catch { return }
        }
    }
}
