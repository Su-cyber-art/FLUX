import Observation
import SwiftUI

@MainActor
@Observable
private final class TunnelsModel {
    var records: [TunnelRecord]?
    var nodes: [Int64: TunnelNodeOption] = [:]
    var notice: String?
    var listError: String?
    var nodesError: String?
    private var recordRevision = 0
    private var nodeRevision = 0

    func load(session: PanelSession, store: SessionStore) async {
        async let nodes: Void = loadNodes(session: session, store: store)
        await loadRecords(session: session, store: store)
        await nodes
    }

    func loadRecords(session: PanelSession, store: SessionStore) async {
        recordRevision += 1
        let request = recordRevision
        do {
            let data = try await session.api.managedTunnels()
            try Task.checkCancellation()
            guard recordRevision == request, store.session == session else { return }
            records = data
            listError = nil
        } catch {
            if recordRevision == request {
                listError = store.message(for: error, session: session)
            }
        }
    }

    private func loadNodes(session: PanelSession, store: SessionStore) async {
        nodeRevision += 1
        let request = nodeRevision
        do {
            let data = try await session.api.tunnelNodes()
            try Task.checkCancellation()
            guard nodeRevision == request, store.session == session else { return }
            nodes = Dictionary(uniqueKeysWithValues: data.map { ($0.id, $0) })
            nodesError = nil
        } catch {
            if nodeRevision == request {
                nodesError = store.message(for: error, session: session)
            }
        }
    }
}

struct TunnelsScreen: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.native) private var palette
    @AppStorage("flux.tunnels.cards") private var showCards = false

    let session: PanelSession

    @State private var model = TunnelsModel()
    @State private var query = ""
    @State private var selecting = false
    @State private var selection: Set<Int64> = []
    @State private var showingRedeployment = false
    @State private var working = false
    @State private var sheet: Sheet?

    private enum Sheet: Identifiable {
        case create
        case details(Int64)
        case order
        case removal([Int64])
        case redeployment(BatchResult)

        var id: String {
            switch self {
            case .create: "create"
            case .details(let id): "details-\(id)"
            case .order: "order"
            case .removal: "remove"
            case .redeployment: "redeploy"
            }
        }
    }

    private var selectedIDs: [Int64] {
        (model.records ?? []).map(\.id).filter { selection.contains($0) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NativeDesign.gap) {
                if let notice = model.notice { NativeCallout(text: notice) }
                if working { NativeLoading(title: "正在重新下发隧道", minHeight: 80) }
                if let records = model.records {
                    if let message = model.listError { NativeCallout(text: "列表暂未更新。\n\(message)", tone: .warning) }
                    if let message = model.nodesError { NativeCallout(text: "节点资料暂未更新。\n\(message)", tone: .warning) }
                    content(records)
                } else if let message = model.listError {
                    RetryPanel(message: message) { Task { await load() } }
                } else {
                    NativeLoading(title: "正在读取隧道", minHeight: 150)
                }
            }
            .padding(NativeDesign.page)
        }
        .background { NativeBackground() }
        .navigationTitle("隧道管理")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索隧道名称或入口地址")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button(selecting ? "结束批量操作" : "批量选择", systemImage: "checkmark.circle") {
                        selecting.toggle()
                        selection.removeAll()
                    }
                    Button("调整顺序", systemImage: "arrow.up.arrow.down") { sheet = .order }
                        .disabled((model.records?.count ?? 0) < 2)
                    Toggle("卡片视图", systemImage: "rectangle.grid.1x2", isOn: $showCards)
                } label: {
                    Label("隧道操作", systemImage: "ellipsis")
                }
                .disabled(working)
                .accessibilityIdentifier("tunnels.actions")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("新增隧道", systemImage: "plus") { sheet = .create }
                    .disabled(working)
                    .accessibilityIdentifier("tunnels.add")
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .sheet(item: $sheet) { selection in
            switch selection {
            case .create:
                TunnelEditor(session: session, record: nil) { result in
                    model.notice = tunnelSaveMessage(result, created: true)
                    await load()
                } onFailed: {
                    await load()
                }
            case .details(let id):
                TunnelDetailSheet(session: session, id: id, model: model)
            case .order:
                if let records = model.records {
                    RecordOrderSheet(
                        title: "调整隧道顺序", session: session,
                        records: records.map { .init(id: $0.id, name: $0.name) },
                        persist: session.api.reorderTunnels
                    ) {
                        model.notice = "隧道顺序已保存。"
                        await model.loadRecords(session: session, store: store)
                    }
                }
            case .removal(let ids):
                TunnelDeletionSheet(session: session, ids: ids, replacements: replacements(excluding: ids)) {
                    self.selection.removeAll()
                    selecting = false
                    await load()
                }
            case .redeployment(let result):
                BatchResultView(title: "隧道下发结果", result: result)
            }
        }
        .confirmationDialog("重新下发隧道", isPresented: $showingRedeployment, titleVisibility: .visible) {
            Button("确认下发") { redeploy() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将重新下发所选 \(selectedIDs.count) 个隧道的配置，部分连接可能短暂中断。")
        }
    }

    @ViewBuilder
    private func content(_ records: [TunnelRecord]) -> some View {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = records.filter { tunnel in
            keyword.isEmpty || tunnel.name.localizedCaseInsensitiveContains(keyword)
                || tunnel.inIp?.localizedCaseInsensitiveContains(keyword) == true
        }
        if selecting { selectionControls(filtered) }
        if filtered.isEmpty {
            NativeEmptyState(
                title: records.isEmpty ? "暂无隧道" : "未找到隧道",
                systemImage: records.isEmpty ? "point.3.connected.trianglepath.dotted" : "magnifyingglass",
                message: records.isEmpty ? "新增隧道后即可用它创建转发规则。" : "试试其他隧道名称或入口地址。"
            )
        } else {
            let relay = filtered.count(where: \.isRelay)
            let disabled = filtered.count { !$0.isEnabled }
            NativePanel(radius: NativeDesign.tileRadius, padding: 14) {
                HStack(alignment: .top, spacing: 8) {
                    summaryStat("隧道", filtered.count, tint: palette.ink)
                    summaryStat("隧道转发", relay, tint: NativeDesign.violet)
                    summaryStat("端口转发", filtered.count - relay, tint: NativeDesign.info)
                    if disabled > 0 { summaryStat("停用", disabled, tint: NativeDesign.slate) }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("共 \(filtered.count) 条，隧道转发 \(relay)，端口转发 \(filtered.count - relay)"
                                + (disabled > 0 ? "，停用 \(disabled)" : ""))
            if showCards {
                LazyVStack(spacing: NativeDesign.gap) {
                    ForEach(filtered) { record in
                        NativePanel(radius: NativeDesign.tileRadius, padding: 0) { row(record) }
                    }
                }
            } else {
                NativePanel(padding: 0) {
                    LazyVStack(spacing: 0) {
                        ForEach(filtered) { record in
                            row(record)
                            if record.id != filtered.last?.id { NativeDivider(inset: 66) }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private func summaryStat(_ title: String, _ value: Int, tint: Color) -> some View {
        NativeStatTile(title: title, value: value.formatted(), tint: tint)
    }

    private func selectionControls(_ visible: [TunnelRecord]) -> some View {
        NativePanel(radius: NativeDesign.tileRadius) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(palette.tint)
                        .accessibilityHidden(true)
                    Text("已选 \(selectedIDs.count) 项").font(.subheadline.weight(.semibold))
                        .contentTransition(.numericText())
                    Spacer(minLength: 4)
                    Button("全选当前结果") { selection.formUnion(visible.map(\.id)) }.disabled(visible.isEmpty)
                        .buttonStyle(.glass)
                    Button("清空") { selection.removeAll() }.disabled(selection.isEmpty)
                        .buttonStyle(.glass)
                }.font(.footnote)
                HStack {
                    Button("重新下发", systemImage: "arrow.clockwise") { showingRedeployment = true }
                        .buttonStyle(.glassProminent)
                    Spacer(minLength: 4)
                    Button("删除", systemImage: "trash", role: .destructive) { sheet = .removal(selectedIDs) }
                        .buttonStyle(.glass)
                }
                .font(.subheadline)
                .disabled(selectedIDs.isEmpty)
            }
            .disabled(working)
        }
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func row(_ tunnel: TunnelRecord) -> some View {
        let selected = selection.contains(tunnel.id)
        let stages = tunnelStages(tunnel).map { stage in
            stage.nodes.first.map { model.nodes[$0.nodeId]?.name ?? "节点 \($0.nodeId)" } ?? "未配置"
        }
        return Button {
            if selecting {
                if selected { selection.remove(tunnel.id) } else { selection.insert(tunnel.id) }
            } else {
                sheet = .details(tunnel.id)
            }
        } label: {
            HStack(alignment: .center, spacing: 13) {
                if selecting {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(selected ? palette.tint : palette.tertiary)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 34, height: 34)
                        .accessibilityHidden(true)
                } else {
                    NativeIconBadge(
                        systemImage: tunnel.isRelay ? "point.3.connected.trianglepath.dotted" : "arrow.left.arrow.right",
                        tint: tunnel.isRelay ? NativeDesign.violet : NativeDesign.info,
                        size: 34, style: .soft
                    )
                        .saturation((tunnel.isEnabled) ? 1 : 0.15)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(tunnel.name).font(.body.weight(.medium)).foregroundStyle(palette.ink).lineLimit(1)
                    if showCards {
                        TunnelStageFlow(spacing: 4) {
                            ForEach(Array(stages.enumerated()), id: \.offset) { item in
                                if item.offset > 0 {
                                    Image(systemName: "arrow.right")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(palette.tertiary)
                                        .frame(minHeight: 22)
                                }
                                Text(item.element)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(palette.ink.opacity(0.85))
                                    .lineLimit(1)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(palette.well.opacity(0.8), in: Capsule())
                            }
                        }
                        .padding(.vertical, 2)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(stages.joined(separator: " → "))
                    }
                    Text("\(tunnel.typeTitle) · \(tunnel.flowTitle) · \(tunnel.trafficRatio.formatted())×")
                        .font(.caption).foregroundStyle(palette.secondary)
                    if let address = tunnel.inIp, !address.isEmpty {
                        Text(address).font(.caption.monospaced()).foregroundStyle(palette.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if !tunnel.isEnabled {
                    NativeStatusBadge(title: "停用", color: NativeDesign.slate)
                }
                if !selecting {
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
        .disabled(working)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("tunnels.record.\(tunnel.id)")
    }

    private func replacements(excluding ids: [Int64]) -> [TunnelRecord] {
        (model.records ?? []).filter { $0.isEnabled && !ids.contains($0.id) }
    }

    private func load() async {
        await model.load(session: session, store: store)
    }

    private func redeploy() {
        let ids = selectedIDs
        guard !ids.isEmpty else { return }
        working = true
        model.notice = nil
        Task {
            defer { working = false }
            do {
                let result = try await session.api.redeployTunnels(ids)
                await load()
                sheet = .redeployment(result)
                selection.removeAll()
                selecting = false
            } catch {
                model.notice = store.message(for: error, session: session)
                await load()
            }
        }
    }
}

private struct TunnelDetailSheet: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.native) private var palette

    let session: PanelSession
    let id: Int64
    let model: TunnelsModel

    @State private var notice: String?
    @State private var sheet: Action?

    private enum Action: Identifiable {
        case edit(TunnelRecord)
        case diagnose(String)
        case remove

        var id: String {
            switch self {
            case .edit: "edit"
            case .diagnose: "diagnose"
            case .remove: "remove"
            }
        }
    }

    private var record: TunnelRecord? { model.records?.first { $0.id == id } }

    var body: some View {
        NavigationStack {
            ManagementForm(title: record?.name ?? "隧道详情") {
                if let notice { FormNotice(text: notice) }
                if let record {
                    Section { header(record) }
                    Section {
                        Button("诊断隧道", systemImage: "stethoscope") { sheet = .diagnose(record.name) }
                        Button("编辑隧道", systemImage: "pencil") { sheet = .edit(record) }
                    }
                    information(record)
                    route(record)
                    if let best = record.bestExitState, best.enabled { bestExit(best) }
                    Section {
                        Button("删除隧道", systemImage: "trash", role: .destructive) { sheet = .remove }
                    }
                } else {
                    Text("该隧道已从当前列表移除。").foregroundStyle(.secondary)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .sheet(item: $sheet, onDismiss: {
            if record == nil { dismiss() }
        }) { action in
            switch action {
            case .edit(let record):
                TunnelEditor(session: session, record: record) { result in
                    notice = tunnelSaveMessage(result, created: false)
                    await refresh()
                } onFailed: { await refresh() }
            case .diagnose(let title):
                DiagnosisScreen(session: session, subject: .tunnel(id), title: title)
            case .remove:
                let replacements = (model.records ?? []).filter { $0.isEnabled && $0.id != id }
                TunnelDeletionSheet(session: session, ids: [id], replacements: replacements) { await refresh() }
            }
        }
    }

    private func header(_ record: TunnelRecord) -> some View {
        HStack(spacing: 14) {
            NativeIconBadge(
                systemImage: record.isRelay ? "point.3.connected.trianglepath.dotted" : "arrow.left.arrow.right",
                tint: record.isRelay ? NativeDesign.violet : NativeDesign.info,
                size: 50,
                style: record.isEnabled ? .solid : .soft
            )
            VStack(alignment: .leading, spacing: 5) {
                Text(record.name).font(.title3.bold()).foregroundStyle(palette.ink).lineLimit(2)
                HStack(spacing: 8) {
                    NativeStatusBadge(
                        title: record.isEnabled ? "启用" : "停用",
                        color: record.isEnabled ? NativeDesign.positive : NativeDesign.slate,
                        pulsing: record.isEnabled
                    )
                    Text(record.typeTitle)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.secondary)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(palette.well.opacity(0.8), in: Capsule())
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private func information(_ record: TunnelRecord) -> some View {
        Section("隧道配置") {
            LabeledContent("类型", value: record.typeTitle)
            LabeledContent("状态") {
                NativeStatusBadge(
                    title: record.isEnabled ? "启用" : "停用",
                    color: record.isEnabled ? NativeDesign.positive : NativeDesign.slate
                )
            }
            LabeledContent("流量计算", value: record.flowTitle)
            LabeledContent("流量倍率", value: "\(record.trafficRatio.formatted())×")
            if let inIp = record.inIp, !inIp.isEmpty {
                LabeledContent("入口地址") {
                    Text(inIp.replacingOccurrences(of: ",", with: "\n")).monospaced().textSelection(.enabled)
                }
            }
            if record.isRelay {
                let preference = record.ipPreference == "v4" ? "优先 IPv4" :
                    record.ipPreference == "v6" ? "优先 IPv6" : "自动选择"
                LabeledContent("连接地址偏好", value: preference)
            }
            LabeledContent("质量检测目标", value: record.probeEndpoint)
            if let date = PanelExpiry.date(record.createdTime) {
                LabeledContent("创建时间", value: date.formatted(date: .abbreviated, time: .shortened))
            }
        }
    }

    private func route(_ record: TunnelRecord) -> some View {
        Section("节点路由") {
            ForEach(tunnelStages(record), id: \.title) { stage in
                VStack(alignment: .leading, spacing: 6) {
                    Text(stage.title).font(.subheadline.weight(.semibold))
                    ForEach(stage.nodes, id: \.nodeId) { item in
                        let node = model.nodes[item.nodeId]
                        let name = node?.name ?? "节点 \(item.nodeId)"
                        let state = node.map { $0.isOnline ? "在线" : "离线" } ?? "状态未知"
                        let protocolName = item.protocol.map { " · \($0.uppercased())" } ?? ""
                        HStack(spacing: 7) {
                            NativeStatusDot(
                                color: node.map { $0.isOnline ? NativeDesign.positive : NativeDesign.slate } ?? palette.tertiary,
                                size: 7
                            )
                            Text("\(name) · \(state)\(protocolName)").font(.subheadline).foregroundStyle(.secondary)
                        }
                        if let ip = item.connectIp, !ip.isEmpty {
                            Text(ip).font(.caption.monospaced()).foregroundStyle(.secondary)
                                .padding(.leading, 14)
                        }
                    }
                    if stage.nodes.isEmpty {
                        Text("未配置").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 3)
            }
        }
    }

    private func bestExit(_ best: TunnelBestExit) -> some View {
        Section("最优出口") {
            let summary = best.summary.isEmpty ? "等待探测" : best.summary
            Text(summary).font(.subheadline.weight(.semibold))
            if best.status == "waiting", !summary.contains("等待") {
                Text("等待探测").font(.subheadline).foregroundStyle(.secondary)
            }
            if let reason = best.reason, !reason.isEmpty {
                Text(reason).font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(best.items) { item in
                LabeledContent(item.ownerTitle, value: item.exitNodeName.flatMap { $0.isEmpty ? nil : $0 } ?? "等待探测")
                if let reason = item.reason, !reason.isEmpty {
                    Text(reason).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func refresh() async {
        await model.load(session: session, store: store)
        if let message = model.listError {
            notice = [notice, "列表暂未更新。\n\(message)"].compactMap { $0 }.joined(separator: "\n")
        }
    }
}

private func tunnelStages(_ record: TunnelRecord) -> [(title: String, nodes: [TunnelRouteNode])] {
    var stages = [(title: "入口", nodes: record.inNodeId)]
    if record.isRelay {
        stages += record.chainNodes.enumerated().map { ("第 \($0.offset + 1) 跳", $0.element) }
        stages.append(("出口", record.outNodeId))
    }
    return stages
}

private func tunnelSaveMessage(_ result: TunnelSaveResult?, created: Bool) -> String {
    guard let result else { return created ? "隧道已创建。" : "隧道已保存。" }
    let failures = (result.failures ?? []).map { "\($0.title)  \($0.reason)" }
    return ([result.message] + failures).joined(separator: "\n")
}

/// Wraps route stage chips onto additional lines when they do not fit.
private struct TunnelStageFlow: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                let fitted = min(size.width, bounds.width)
                subviews[index].place(
                    at: CGPoint(x: x, y: y + row.height / 2),
                    anchor: .leading,
                    proposal: ProposedViewSize(width: fitted, height: size.height)
                )
                x += fitted + spacing
            }
            y += row.height + spacing
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [(indices: [Int], width: CGFloat, height: CGFloat)] {
        var rows: [(indices: [Int], width: CGFloat, height: CGFloat)] = []
        var current: (indices: [Int], width: CGFloat, height: CGFloat) = ([], 0, 0)
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let fitted = min(size.width, width)
            let needed = current.indices.isEmpty ? fitted : current.width + spacing + fitted
            if needed > width, !current.indices.isEmpty {
                rows.append(current)
                current = ([index], fitted, size.height)
            } else {
                current = (current.indices + [index], needed, max(current.height, size.height))
            }
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}
