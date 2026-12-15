import Observation
import SwiftUI
import UIKit

@MainActor
@Observable
private final class ForwardListModel {
    private(set) var rules: [ForwardRule]?
    var notice: String?
    var working = false
    private var revision = 0

    func load(_ session: PanelSession, store: SessionStore) async {
        revision += 1
        let request = revision
        do {
            let latest = try await session.api.forwards()
            try Task.checkCancellation()
            guard request == revision else { return }
            rules = latest
            if session.account.roleId == 0, latest.contains(where: { $0.directTraffic <= 0 }) {
                do {
                    let shares = try await session.api.forwardShareFlow(for: latest)
                    if request == revision, !Task.isCancelled, store.session == session { rules = shares }
                } catch {
                    if request == revision, let message = store.message(for: error, session: session) {
                        notice = "共享流量读取失败。\n\(message)"
                    }
                }
            }
        } catch {
            if request == revision, let message = store.message(for: error, session: session) {
                notice = message
            }
        }
    }
}

struct ForwardsScreen: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.native) private var palette
    @AppStorage("forwardCardView") private var cards = false

    let session: PanelSession

    @State private var model = ForwardListModel()
    @State private var query = ""
    @State private var filter = ForwardFilter()
    @State private var preferences = ForwardDisplayPreferences()
    @State private var preferencesReady = false
    @State private var syncingPreferences = false
    @State private var activeSheet: Sheet?
    @State private var confirmation: Operation?
    @State private var selecting = false
    @State private var selected: Set<Int64> = []
    @State private var path: [Int64] = []

    private struct Operation {
        let action: ForwardAction
        let ids: [Int64]
        let failure: String?

        var title: String {
            "\(action.title)\(ids.count == 1 ? "规则" : " \(ids.count) 项规则")"
        }
    }

    private enum Sheet: Identifiable {
        case editor(ForwardRule?)
        case filters, order, groupOrder, importRules
        case exportRules([ForwardRule])
        case diagnose(ForwardRule)
        case move([Int64])
        case result(ForwardAction, BatchResult)

        var id: String {
            switch self {
            case .editor(let rule): "editor-\(rule?.id ?? 0)"
            case .filters: "filters"
            case .order: "order"
            case .groupOrder: "group-order"
            case .importRules: "import"
            case .exportRules: "export"
            case .diagnose(let rule): "diagnose-\(rule.id)"
            case .move: "move"
            case .result(let action, _): "result-\(action.rawValue)"
            }
        }
    }

    private var isAdmin: Bool { session.account.roleId == 0 }
    private var defaultOwner: Int64? {
        guard preferences.compact, isAdmin, let id = session.forwardPreferenceUserId else { return nil }
        return Int64(id)
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: NativeDesign.gap) {
                    if let notice = model.notice {
                        if model.rules != nil { NativePanel { NativeMessage(text: notice) } }
                    }
                    if model.working { NativeLoading(title: "正在更新规则", minHeight: 60) }
                    if let rules = model.rules {
                        let visible = visibleRules(rules)
                        if selecting { selectionTools(visible) }
                        contents(visible, hasRules: !rules.isEmpty)
                    } else if let notice = model.notice {
                        RetryPanel(message: notice) { Task { await model.load(session, store: store) } }
                    } else {
                        NativeLoading(title: "正在读取转发规则", minHeight: 260)
                    }
                }
                .padding(NativeDesign.page)
                .frame(maxWidth: 580)
                .frame(maxWidth: .infinity)
            }
            .background { NativeBackground() }
            .navigationTitle("转发规则")
            .searchable(text: $query, prompt: "搜索规则、隧道或地址")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    listMenu
                    Button("新增规则", systemImage: "plus") { activeSheet = .editor(nil) }
                        .accessibilityIdentifier("forward.add")
                        .disabled(model.working)
                }
            }
            .navigationDestination(for: Int64.self) { id in
                if let rule = model.rules?.first(where: { $0.id == id }) {
                    ForwardDetail(
                        rule: rule,
                        working: model.working,
                        notice: model.notice,
                        onEdit: { activeSheet = .editor(rule) },
                        onDiagnose: { activeSheet = .diagnose(rule) },
                        onAction: { ask($0, ids: [id]) }
                    )
                } else {
                    NativeEmptyState(
                        title: "规则不可用",
                        systemImage: "arrow.left.arrow.right",
                        message: "请返回列表查看当前规则。"
                    )
                    .padding(NativeDesign.page)
                }
            }
            .task {
                async let grouping: Void = loadPreferences()
                await model.load(session, store: store)
                await grouping
            }
            .refreshable {
                async let grouping: Void = loadPreferences()
                await model.load(session, store: store)
                await grouping
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .editor(let rule):
                ForwardEditor(session: session, rule: rule) { warnings in
                    model.notice = (warnings.isEmpty ? [rule == nil ? "规则已创建。" : "规则已保存。"] : warnings)
                        .joined(separator: "\n")
                    await model.load(session, store: store)
                }
            case .filters:
                ForwardFilterEditor(filter: $filter, rules: model.rules ?? [], admin: isAdmin, defaultOwner: defaultOwner)
            case .order:
                ForwardOrderEditor(session: session, rules: model.rules ?? []) {
                    model.notice = "规则顺序已保存。"
                    await model.load(session, store: store)
                }
            case .groupOrder:
                ForwardGroupOrderEditor(groups: orderedGroups(model.rules ?? []).sections) { order in
                    preferences.order.merge(order) { _, new in new }
                    await savePreferences(.order)
                }
            case .importRules:
                ForwardImportEditor(session: session) {
                    await model.load(session, store: store)
                }
            case .exportRules(let rules):
                ForwardExportView(rules: rules)
            case .diagnose(let rule):
                DiagnosisScreen(session: session, subject: .forward(rule.id), title: rule.name)
            case .move(let ids):
                ForwardMoveEditor(session: session, count: ids.count) { tunnelId in
                    let result = try await session.api.moveForwards(ids, to: tunnelId)
                    selected.removeAll()
                    await model.load(session, store: store)
                    activeSheet = .result(.changeTunnel, result)
                }
            case .result(let action, let result):
                BatchResultView(title: "\(action.title)结果", result: result)
            }
        }
        .confirmationDialog(
            confirmation?.title ?? "确认操作",
            isPresented: Binding(
                get: { confirmation != nil },
                set: { if !$0 { confirmation = nil } }
            ),
            titleVisibility: .visible,
            presenting: confirmation
        ) { operation in
            Button(operation.action.title, role: .destructive) { perform(operation) }
            Button("取消", role: .cancel) {}
        } message: { operation in
            if operation.action == .forceDelete {
                Text("\(operation.failure ?? "常规删除失败。")\n强制删除后，节点上的监听可能仍需清理。")
            } else if operation.action == .resetFlow {
                Text("将清零此规则的累计流量。")
            } else {
                Text("将删除所选的 \(operation.ids.count) 项规则。")
            }
        }
    }

    private var listMenu: some View {
        Menu {
            let filterCount = filter.count(defaultOwner: defaultOwner)
            Button(filterCount == 0 ? "筛选" : "筛选（\(filterCount) 项）", systemImage: "line.3.horizontal.decrease") {
                activeSheet = .filters
            }
            Toggle("卡片视图", systemImage: "rectangle.grid.1x2", isOn: $cards)
            Button(selecting ? "结束选择" : "批量选择", systemImage: "checkmark.circle") {
                selecting.toggle()
                selected.removeAll()
            }
            Section {
                Button("调整顺序", systemImage: "line.3.horizontal") { activeSheet = .order }
                    .disabled((model.rules?.count ?? 0) < 2)
                if !preferences.compact {
                    Button("调整分组顺序", systemImage: "rectangle.stack") { activeSheet = .groupOrder }
                        .disabled(!preferencesReady || syncingPreferences || orderedGroups(model.rules ?? []).sections.count < 2)
                }
                Button("导入规则", systemImage: "square.and.arrow.down") { activeSheet = .importRules }
                Button("导出规则", systemImage: "square.and.arrow.up") {
                    activeSheet = .exportRules(visibleRules(model.rules ?? []))
                }
                .disabled(visibleRules(model.rules ?? []).isEmpty)
            }
        } label: {
            Label("转发操作", systemImage: "ellipsis")
        }
        .disabled(model.working)
    }

    private func visibleRules(_ rules: [ForwardRule]) -> [ForwardRule] {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return rules.filter { rule in
            filter.includes(rule) && (keyword.isEmpty ||
                ([rule.name, rule.tunnel] + rule.entries + rule.targets).contains { $0.localizedCaseInsensitiveContains(keyword) })
        }
    }

    @ViewBuilder
    private func contents(_ visible: [ForwardRule], hasRules: Bool) -> some View {
        if visible.isEmpty {
            NativeEmptyState(
                title: hasRules ? "未找到规则" : "暂无转发规则",
                systemImage: hasRules ? "magnifyingglass" : "arrow.left.arrow.right",
                message: hasRules ? "调整搜索或筛选条件后重试。" : "使用右上角的新增按钮创建规则。"
            )
        } else if cards {
            ForEach(visible) { rule in
                ruleButton(rule, card: true)
            }
        } else if preferences.compact {
            ruleList(visible)
        } else {
            ForEach(orderedGroups(visible).sections) { section in
                VStack(alignment: .leading, spacing: 8) {
                    let collapsed = preferences.collapsed[section.collapseKey] == true
                    Button {
                        toggleGroup(section.collapseKey)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "folder.fill")
                                .font(.caption)
                                .foregroundStyle(palette.tint)
                            Text(isAdmin ? "\(section.owner) · \(section.name)" : section.name)
                                .foregroundStyle(palette.ink.opacity(0.8))
                                .lineLimit(1)
                            NativeCountPill(count: section.rules.count)
                            Spacer(minLength: 10)
                            Image(systemName: "chevron.down")
                                .imageScale(.small)
                                .foregroundStyle(palette.secondary)
                                .rotationEffect(.degrees(collapsed ? -90 : 0))
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 40)
                        .padding(.horizontal, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!preferencesReady || syncingPreferences)
                    .accessibilityHint(collapsed ? "展开此分组" : "折叠此分组")

                    if !collapsed {
                        ruleList(section.rules)
                    }
                }
            }
        }
    }

    private func ruleList(_ rules: [ForwardRule]) -> some View {
        NativePanel(padding: 0) {
            LazyVStack(spacing: 0) {
                ForEach(rules) { rule in
                    ruleButton(rule, card: false)
                    if rule.id != rules.last?.id { NativeDivider(inset: 66) }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func ruleButton(_ rule: ForwardRule, card: Bool) -> some View {
        Button {
            if selecting {
                if selected.contains(rule.id) { selected.remove(rule.id) }
                else { selected.insert(rule.id) }
            } else {
                model.notice = nil
                path.append(rule.id)
            }
        } label: {
            if card {
                NativePanel(radius: NativeDesign.tileRadius, padding: 0) { row(rule, card: true) }
            } else {
                row(rule, card: false)
            }
        }
        .buttonStyle(.pressable)
        .disabled(model.working)
        .accessibilityIdentifier("forward.\(rule.id)")
        .accessibilityAddTraits(selecting && selected.contains(rule.id) ? .isSelected : [])
    }

    private func row(_ rule: ForwardRule, card: Bool) -> some View {
        let isSelected = selected.contains(rule.id)

        return HStack(spacing: 13) {
            if selecting {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? palette.tint : palette.tertiary)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 34, height: 34)
                    .accessibilityHidden(true)
            } else {
                NativeIconBadge(
                    systemImage: "arrow.left.arrow.right",
                    tint: rule.isRunning ? palette.ember : NativeDesign.slate,
                    size: 34, style: .soft
                )
                        .saturation((rule.isRunning) ? 1 : 0.15)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(rule.name).font(.body.weight(.medium)).foregroundStyle(palette.ink).lineLimit(1)
                Text(rule.entries.first ?? rule.tunnel)
                    .font(.footnote.monospaced())
                    .foregroundStyle(palette.secondary)
                    .lineLimit(1)
                if card || (preferences.compact && isAdmin && filter.owner == nil) {
                    Label(card ? rule.tunnel : (rule.userName ?? "未知用户"),
                          systemImage: card ? "point.3.connected.trianglepath.dotted" : "person")
                        .font(.caption).foregroundStyle(palette.secondary)
                        .labelStyle(.titleAndIcon)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 5) {
                Text(Traffic(rule.traffic).description)
                    .font(.system(.subheadline, design: .rounded).weight(.semibold).monospacedDigit())
                    .foregroundStyle(palette.ink)
                NativeStatusBadge(
                    title: rule.isRunning ? "运行中" : "未运行",
                    color: rule.isRunning ? NativeDesign.positive : NativeDesign.slate
                )
            }

            if !selecting {
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                    .foregroundStyle(palette.tertiary).accessibilityHidden(true)
            }
        }
        .padding(.horizontal, card ? 16 : 16)
        .padding(.vertical, card ? 15 : 9)
        .frame(minHeight: NativeDesign.detailRowHeight)
        .contentShape(Rectangle())
    }

    private func selectionTools(_ visible: [ForwardRule]) -> some View {
        NativePanel(radius: NativeDesign.tileRadius) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(palette.tint)
                Text("已选 \(selected.count) 项").font(.subheadline.weight(.semibold))
                    .contentTransition(.numericText())
                Spacer(minLength: 6)
                Button("全选当前") { selected.formUnion(visible.map(\.id)) }
                    .font(.subheadline)
                    .buttonStyle(.glass)
                    .disabled(visible.isEmpty || model.working)
                Menu("操作") {
                    let ids = selected.sorted()
                    Button("启用") { ask(.resume, ids: ids) }
                    Button("暂停") { ask(.pause, ids: ids) }
                    Button("重新下发") { ask(.redeploy, ids: ids) }
                    Button("更换隧道") { activeSheet = .move(ids) }
                    Button("取消选择") { selected.removeAll() }
                    Button("删除", role: .destructive) { ask(.delete, ids: ids) }
                }
                .buttonStyle(.glassProminent)
                .disabled(selected.isEmpty || model.working)
            }
        }
        .sensoryFeedback(.selection, trigger: selected)
    }

    private func orderedGroups(_ rules: [ForwardRule]) -> OrderedForwardGroups {
        OrderedForwardGroups(rules: rules, order: preferences.order)
    }

    private func loadPreferences() async {
        guard !syncingPreferences else { return }
        let oldDefault = defaultOwner
        if !preferencesReady {
            preferences = ForwardDisplayPreferences.local(for: session)
        }
        let baseline = preferences
        do {
            let remote = try await baseline.refreshed(for: session)
            try Task.checkCancellation()
            if !syncingPreferences, preferences == baseline {
                try remote.storeLocally(for: session)
                preferences = remote
            }
        } catch {
            if let message = store.message(for: error, session: session) { model.notice = message }
        }
        if filter.owner == oldDefault { filter.owner = defaultOwner }
        preferencesReady = true
    }

    private func toggleGroup(_ key: String) {
        guard !syncingPreferences else { return }
        if preferences.collapsed[key] == true { preferences.collapsed.removeValue(forKey: key) }
        else { preferences.collapsed[key] = true }
        syncingPreferences = true
        Task { await savePreferences(.collapsed) }
    }

    private func savePreferences(_ field: ForwardDisplayPreferences.Field) async {
        syncingPreferences = true
        defer { syncingPreferences = false }
        do {
            try preferences.storeLocally(for: session)
            try await preferences.sync(field, for: session)
        } catch {
            model.notice = store.message(for: error, session: session)
        }
    }

    private func ask(_ action: ForwardAction, ids: [Int64]) {
        guard !model.working, !ids.isEmpty else { return }
        let operation = Operation(action: action, ids: ids, failure: nil)
        if action.requiresConfirmation { confirmation = operation }
        else { perform(operation) }
    }

    private func perform(_ operation: Operation) {
        guard !model.working, let firstId = operation.ids.first else { return }
        model.working = true
        model.notice = nil
        Task {
            defer { model.working = false }
            do {
                if operation.ids.count == 1, !selecting, operation.action != .redeploy {
                    try await session.api.forwardAction(operation.action, id: firstId)
                    model.notice = "\(operation.action.title)成功。"
                } else {
                    let result = try await session.api.forwardBatch(operation.action, ids: operation.ids)
                    activeSheet = .result(operation.action, result)
                    selected.removeAll()
                }

                if (operation.action == .delete || operation.action == .forceDelete), path.last == firstId {
                    path.removeLast()
                }
                await model.load(session, store: store)
            } catch {
                guard let message = store.message(for: error, session: session) else { return }
                await model.load(session, store: store)
                if operation.action == .delete, operation.ids.count == 1, !selecting,
                   case .api = error as? PanelError {
                    confirmation = Operation(action: .forceDelete, ids: operation.ids, failure: message)
                } else {
                    model.notice = message
                }
            }
        }
    }
}

private struct ForwardDetail: View {
    @Environment(\.native) private var palette
    let rule: ForwardRule
    let working: Bool
    let notice: String?
    let onEdit: () -> Void
    let onDiagnose: () -> Void
    let onAction: (ForwardAction) -> Void

    @State private var copied: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NativeDesign.gap) {
                if let notice { NativeCallout(text: notice) }
                if working { NativeLoading(title: "正在更新规则", minHeight: 60) }
                header
                NativePanel(padding: 0) {
                    VStack(spacing: 0) {
                        if let user = rule.userName {
                            detailRow("所属用户", value: user, systemImage: "person.fill", tint: NativeDesign.info)
                            NativeDivider(inset: 63)
                        }
                        detailRow("隧道", value: rule.tunnel, systemImage: "point.3.connected.trianglepath.dotted", tint: NativeDesign.teal)
                        if let ratio = rule.tunnelTrafficRatio, ratio != 1, ratio > 0 {
                            NativeDivider(inset: 63)
                            detailRow("隧道倍率", value: "×\(ratio.formatted())", systemImage: "multiply", tint: NativeDesign.violet)
                        }
                        if let strategy = rule.strategy.flatMap(ForwardStrategy.init(rawValue:)), rule.targets.count > 1 {
                            NativeDivider(inset: 63)
                            detailRow("负载策略", value: strategy.title, systemImage: "arrow.triangle.branch", tint: palette.ember)
                        }
                    }
                }
                addressPanel("入口地址", addresses: rule.entries, systemImage: "arrow.down.right.circle.fill", tint: palette.ember)
                addressPanel("目标地址", addresses: rule.targets, systemImage: "scope", tint: NativeDesign.info)
                if let copied { NativeCallout(text: "已复制 \(copied)", tone: .success) }
            }
            .padding(NativeDesign.page)
            .frame(maxWidth: 580)
            .frame(maxWidth: .infinity)
        }
        .sensoryFeedback(.success, trigger: copied)
        .background { NativeBackground() }
        .navigationTitle(rule.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("编辑", systemImage: "pencil", action: onEdit)
                    Button("诊断", systemImage: "waveform.path", action: onDiagnose)
                    Button("复制规则名称", systemImage: "doc.on.doc") { copy(rule.name, title: "规则名称") }
                    Button(rule.isRunning ? "暂停" : "启用") {
                        onAction(rule.isRunning ? .pause : .resume)
                    }
                    .disabled(rule.status != 0 && rule.status != 1)
                    Button("重新下发") { onAction(.redeploy) }
                    Button("重置流量", role: .destructive) { onAction(.resetFlow) }
                    Button("删除", role: .destructive) { onAction(.delete) }
                } label: {
                    Label("规则操作", systemImage: "ellipsis")
                }
                .disabled(working)
            }
        }
    }

    private var header: some View {
        let inbound = rule.inFlow ?? 0
        let outbound = rule.outFlow ?? 0
        let shared = rule.directTraffic <= 0 && rule.federationShareFlow != nil
        let total = max(inbound + outbound, 1)

        return NativePanel(radius: NativeDesign.heroRadius) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center, spacing: 14) {
                    NativeIconBadge(
                        systemImage: "arrow.left.arrow.right",
                        tint: rule.isRunning ? palette.ember : NativeDesign.slate,
                        size: 50
                    )
                    VStack(alignment: .leading, spacing: 5) {
                        Text(rule.name).font(.title3.bold()).foregroundStyle(palette.ink).lineLimit(2)
                        NativeStatusBadge(
                            title: rule.isRunning ? "运行中" : "未运行",
                            color: rule.isRunning ? NativeDesign.positive : NativeDesign.slate,
                            pulsing: rule.isRunning
                        )
                    }
                    Spacer(minLength: 0)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(shared ? "累计流量 · 面板共享（估算）" : "累计流量")
                        .font(.footnote.weight(.semibold)).foregroundStyle(palette.secondary)
                    let traffic = Traffic(rule.traffic)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(traffic.number).font(.display(40, weight: .semibold)).foregroundStyle(palette.ink)
                        Text(traffic.unit).font(.display(18, weight: .semibold)).foregroundStyle(palette.tint)
                    }
                    .monospacedDigit()
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("累计流量 \(traffic.description)")
                }

                if !shared {
                    VStack(spacing: 8) {
                        GeometryReader { bounds in
                            HStack(spacing: 3) {
                                Capsule().fill(NativeDesign.info.gradient)
                                    .frame(width: max(4, (bounds.size.width - 3) * inbound / total))
                                Capsule().fill(palette.ember.gradient)
                            }
                        }
                        .frame(height: 8)
                        .accessibilityHidden(true)
                        HStack {
                            flowLegend("上传", inbound, color: NativeDesign.info, systemImage: "arrow.up")
                            Spacer()
                            flowLegend("下载", outbound, color: palette.ember, systemImage: "arrow.down")
                        }
                    }
                }
            }
        }
    }

    private func flowLegend(_ title: String, _ bytes: Double, color: Color, systemImage: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .background(color.gradient, in: Circle())
            Text(title).font(.caption).foregroundStyle(palette.secondary)
            Text(Traffic(bytes).description)
                .font(.system(.footnote, design: .rounded).weight(.semibold).monospacedDigit())
                .foregroundStyle(palette.ink)
        }
        .accessibilityElement(children: .combine)
    }

    private func detailRow(_ title: String, value: String, systemImage: String, tint: Color) -> some View {
        HStack(spacing: 13) {
            NativeIconBadge(systemImage: systemImage, tint: tint, size: 32, style: .soft)
            Text(title).foregroundStyle(palette.ink)
            Spacer(minLength: 12)
            Text(value).font(.subheadline).foregroundStyle(palette.secondary)
                .lineLimit(1).truncationMode(.middle)
        }
        .padding(.horizontal, NativeDesign.panelPadding)
        .frame(minHeight: NativeDesign.rowHeight)
        .accessibilityElement(children: .combine)
    }

    private func addressPanel(_ title: String, addresses: [String], systemImage: String, tint: Color) -> some View {
        NativePanel {
            VStack(alignment: .leading, spacing: 10) {
                NativeCardHeader(title: title, systemImage: systemImage, tint: tint) {
                    if addresses.count > 1 {
                        Button("复制全部") { copy(addresses.joined(separator: "\n"), title: title) }
                            .font(.footnote.weight(.semibold))
                            .buttonStyle(.glass)
                            .controlSize(.small)
                    }
                }
                if addresses.isEmpty {
                    Text("暂无地址").font(.subheadline).foregroundStyle(palette.secondary)
                } else {
                    VStack(spacing: 6) {
                        ForEach(addresses.indices, id: \.self) { index in
                            let address = addresses[index]
                            HStack(spacing: 8) {
                                Text(address)
                                    .font(.subheadline.monospaced())
                                    .foregroundStyle(palette.ink)
                                    .textSelection(.enabled)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 4)
                                Button {
                                    copy(address, title: title)
                                } label: {
                                    Image(systemName: "doc.on.doc")
                                        .font(.footnote.weight(.semibold))
                                        .frame(width: 32, height: 32)
                                        .background(palette.well.opacity(0.9), in: Circle())
                                        .frame(width: 44, height: 44)
                                        .contentShape(Rectangle())
                                }
                                .accessibilityLabel("复制 \(address)")
                                .buttonStyle(.pressable)
                                .foregroundStyle(palette.secondary)
                            }
                            .padding(.leading, 12)
                            .padding(.trailing, 2)
                            .background(palette.well.opacity(0.45), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }
                }
            }
        }
    }

    private func copy(_ address: String, title: String) {
        UIPasteboard.general.string = address
        copied = title
    }
}
