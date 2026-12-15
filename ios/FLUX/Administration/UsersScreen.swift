import Observation
import SwiftUI

@MainActor
@Observable
private final class UsersModel {
    var records: [ManagedUser]?
    var notice: String?
    var working = false
    private var revision = 0

    @discardableResult
    func load(session: PanelSession, store: SessionStore) async -> Bool {
        revision += 1
        let request = revision
        do {
            let fresh = try await session.api.managedUsers()
            try Task.checkCancellation()
            guard request == revision, store.session == session else { return false }
            records = fresh
            return true
        } catch {
            if request == revision, let message = store.message(for: error, session: session) {
                notice = message
            }
            return false
        }
    }
}

struct UsersScreen: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.native) private var palette
    @AppStorage("flux.users.cards") private var showCards = false

    let session: PanelSession

    @State private var model = UsersModel()
    @State private var query = ""
    @State private var page = 1
    @State private var creating = false

    private let pageSize = 24

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: NativeDesign.gap) {
                    if let users = model.records {
                        if let notice = model.notice { NativeCallout(text: notice) }
                        contents(users)
                    } else if let notice = model.notice {
                        RetryPanel(message: notice) { Task { await load() } }
                    } else {
                        NativeLoading(title: "正在读取用户", minHeight: 150)
                    }
                }
                .id("users-list-start")
                .padding(NativeDesign.page)
            }
            .onChange(of: page) { _, _ in reader.scrollTo("users-list-start", anchor: .top) }
            .onChange(of: query) { _, _ in
                page = 1
                reader.scrollTo("users-list-start", anchor: .top)
            }
            .sheet(isPresented: $creating) {
                UserEditor(session: session, user: nil) { warnings in
                    page = 1
                    query = ""
                    model.notice = warnings.isEmpty ? "用户已创建。" : warnings.joined(separator: "\n")
                    await load()
                    reader.scrollTo("users-list-start", anchor: .top)
                } onFailed: {
                    await load()
                }
            }
        }
        .background { NativeBackground() }
        .navigationTitle("用户管理")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索用户名")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Toggle("卡片视图", systemImage: "rectangle.grid.1x2", isOn: $showCards)
                } label: {
                    Label("显示方式", systemImage: "ellipsis")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("新增用户", systemImage: "plus") { creating = true }
                    .accessibilityIdentifier("users.add")
            }
        }
        .task { await load() }
        .refreshable {
            model.notice = nil
            await load()
        }
    }

    @ViewBuilder
    private func contents(_ records: [ManagedUser]) -> some View {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matching = records.filter { user in
            keyword.isEmpty || user.user.localizedCaseInsensitiveContains(keyword)
                || user.title.localizedCaseInsensitiveContains(keyword)
        }
        if matching.isEmpty {
            NativeEmptyState(
                title: records.isEmpty ? "暂无用户" : "未找到用户",
                systemImage: records.isEmpty ? "person.2" : "magnifyingglass",
                message: records.isEmpty ? "创建用户后可为其配置配额和隧道权限。" : "试试其他用户名。"
            )
        } else {
            let pageCount = (matching.count - 1) / pageSize + 1
            let index = min(page, pageCount)
            let visible = Array(matching.dropFirst((index - 1) * pageSize).prefix(pageSize))
            summary(matching)
            if showCards {
                LazyVStack(spacing: NativeDesign.gap) {
                    ForEach(visible) { user in
                        NativePanel(radius: NativeDesign.tileRadius, padding: 0) { userLink(user, card: true) }
                    }
                }
            } else {
                NativePanel(padding: 0) {
                    LazyVStack(spacing: 0) {
                        ForEach(visible) { user in
                            userLink(user, card: false)
                            if user.id != visible.last?.id { NativeDivider(inset: 66) }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            if pageCount > 1 {
                HStack {
                    Button("上一页", systemImage: "chevron.left") { page = index - 1 }
                        .buttonStyle(.glass)
                        .disabled(index <= 1)
                    Spacer(minLength: 8)
                    Text("\(index) / \(pageCount)")
                        .font(.system(.subheadline, design: .rounded).weight(.semibold).monospacedDigit())
                        .foregroundStyle(palette.secondary)
                        .contentTransition(.numericText())
                        .accessibilityLabel("第 \(index) 页，共 \(pageCount) 页")
                    Spacer(minLength: 8)
                    Button("下一页", systemImage: "chevron.right") { page = index + 1 }
                        .buttonStyle(.glass)
                        .disabled(index >= pageCount)
                }
                .font(.subheadline)
                .frame(minHeight: 44)
                .padding(.horizontal, 4)
            }
        }
    }

    private func summary(_ users: [ManagedUser]) -> some View {
        let enabled = users.count(where: \.isEnabled)
        let quota = users.count(where: \.isQuotaBlocked)
        let expiring = users.count(where: \.isExpiring)

        return NativePanel(radius: NativeDesign.tileRadius, padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 8) {
                    summaryStat("用户", users.count, tint: palette.ink)
                    summaryStat("启用", enabled, tint: NativeDesign.positive)
                    summaryStat("禁用", users.count - enabled, tint: NativeDesign.slate)
                }
                if quota > 0 || expiring > 0 {
                    NativeDivider()
                    HStack(alignment: .top, spacing: 8) {
                        summaryStat("配额超额", quota, tint: NativeDesign.critical)
                        summaryStat("即将或已经到期", expiring, tint: NativeDesign.caution)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "共 \(users.count) 人，启用 \(enabled) 人，禁用 \(users.count - enabled) 人"
                + (quota > 0 || expiring > 0 ? "，配额超额 \(quota) 人，即将或已经到期 \(expiring) 人" : "")
        )
    }

    private func summaryStat(_ title: String, _ value: Int, tint: Color) -> some View {
        NativeStatTile(title: title, value: value.formatted(), tint: tint)
    }

    private func userLink(_ user: ManagedUser, card: Bool) -> some View {
        let state = statusSummary(user)
        let color = statusColor(user)
        let limit = TrafficAllowance(flow: user.flow, flowMiB: user.flowMiB ?? 0).bytes

        return NavigationLink {
            UserDetailScreen(session: session, id: user.id, model: model)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 13) {
                    NativeIconBadge(
                        systemImage: "person.fill",
                        tint: state == "正常" ? NativeDesign.info : color,
                        size: 34, style: .soft
                    )
                        .saturation((user.isEnabled && !user.isQuotaBlocked) ? 1 : 0.15)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(user.title).font(.body.weight(.medium)).foregroundStyle(palette.ink).lineLimit(1)
                        Label(PanelExpiry.title(user.expires), systemImage: "calendar")
                            .labelStyle(.titleAndIcon)
                            .font(.caption).foregroundStyle(palette.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 5) {
                        if !card {
                            Text(Traffic(user.traffic).description)
                                .font(.system(.subheadline, design: .rounded).weight(.semibold).monospacedDigit())
                                .foregroundStyle(palette.ink)
                        }
                        NativeStatusBadge(title: state, color: color)
                    }
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                        .foregroundStyle(palette.tertiary).accessibilityHidden(true)
                }
                if card {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text("已用")
                                .font(.caption).foregroundStyle(palette.secondary)
                            Spacer(minLength: 4)
                            Text(Traffic(user.traffic).description)
                                .font(.system(.subheadline, design: .rounded).weight(.semibold).monospacedDigit())
                                .foregroundStyle(palette.ink)
                            Text("/ \(user.trafficLimit)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(palette.secondary)
                        }
                        if let limit, limit > 0 {
                            NativeMeter(value: user.traffic / limit, height: 5)
                        }
                    }
                    .padding(.leading, 47)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, card ? 15 : 9)
            .frame(minHeight: NativeDesign.detailRowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier("users.record.\(user.id)")
    }

    private func statusSummary(_ user: ManagedUser) -> String {
        if user.isQuotaBlocked { return "配额超额" }
        if !user.isEnabled { return "禁用" }
        if let expiry = user.expires, expiry <= Date.now { return "已过期" }
        if user.isExpiring { return "即将过期" }
        return "正常"
    }

    private func statusColor(_ user: ManagedUser) -> Color {
        if user.isQuotaBlocked { return NativeDesign.critical }
        if !user.isEnabled { return NativeDesign.slate }
        if let expiry = user.expires, expiry <= Date.now { return NativeDesign.critical }
        if user.isExpiring { return NativeDesign.caution }
        return NativeDesign.positive
    }

    private func load() async {
        await model.load(session: session, store: store)
    }
}

private struct UserDetailScreen: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.native) private var palette

    let session: PanelSession
    let id: Int64
    let model: UsersModel

    @State private var editing: ManagedUser?
    @State private var pending: Action?
    @State private var notice: String?

    private enum Action {
        case resetTraffic
        case resetQuota(UserQuotaReset)
        case remove

        var title: String {
            switch self {
            case .resetTraffic: "重置账号流量"
            case .resetQuota(let scope): scope.title
            case .remove: "删除用户"
            }
        }

        var explanation: String {
            switch self {
            case .resetTraffic: "将清空该账号及其隧道权限的累计流量。"
            case .resetQuota(.daily): "将清空该用户今天的配额用量。"
            case .resetQuota(.monthly): "将清空该用户本月的配额用量。"
            case .resetQuota(.all): "将清空该用户今天及本月的配额用量。"
            case .remove: "删除用户会同时移除其隧道权限和转发规则。"
            }
        }
    }

    private var user: ManagedUser? { model.records?.first { $0.id == id } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NativeDesign.gap) {
                if let notice { NativeCallout(text: notice) }
                if let user {
                    header(user)
                    NativePanel(padding: 0) {
                        NavigationLink {
                            UserAccessScreen(session: session, user: user)
                        } label: {
                            NativeRowLabel(
                                title: "隧道与监控权限", systemImage: "person.badge.key.fill", tint: NativeDesign.violet
                            )
                        }
                        .buttonStyle(.pressable)
                        .accessibilityIdentifier("user.access")
                    }
                    accountPanel(user)
                    quotaPanel(user)
                    Button("删除用户", systemImage: "trash", role: .destructive) { pending = .remove }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .disabled(model.working)
                } else {
                    NativeEmptyState(
                        title: "用户不可用", systemImage: "person.crop.circle.badge.xmark",
                        message: "返回用户列表查看当前账号。"
                    )
                }
            }
            .padding(NativeDesign.page)
        }
        .background { NativeBackground() }
        .navigationTitle(user?.title ?? "用户资料")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("编辑用户", systemImage: "pencil") { editing = user }
                    .disabled(user == nil || model.working)
                    .accessibilityIdentifier("user.edit")
            }
        }
        .sheet(item: $editing) { selected in
            UserEditor(session: session, user: selected) { warnings in
                let refreshed = await model.load(session: session, store: store)
                var messages = warnings
                if !refreshed { messages.append("面板已保存用户，资料暂未刷新。") }
                notice = messages.isEmpty ? "用户已保存。" : messages.joined(separator: "\n")
            } onFailed: {
                await model.load(session: session, store: store)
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
            Text(action.explanation)
        }
    }

    private func header(_ user: ManagedUser) -> some View {
        let blocked = user.isQuotaBlocked
        let expired = user.expires.map { $0 <= Date.now } ?? false
        let state = blocked ? "配额超额" : !user.isEnabled ? "禁用" : expired ? "已过期" : user.isExpiring ? "即将过期" : "正常"
        let color = blocked || expired ? NativeDesign.critical
            : !user.isEnabled ? NativeDesign.slate
            : user.isExpiring ? NativeDesign.caution : NativeDesign.positive

        return NativePanel(radius: NativeDesign.heroRadius) {
            HStack(spacing: 14) {
                NativeIconBadge(
                    systemImage: "person.fill",
                    tint: state == "正常" ? NativeDesign.info : color,
                    size: 50
                )
                VStack(alignment: .leading, spacing: 5) {
                    Text(user.title).font(.title3.bold()).foregroundStyle(palette.ink).lineLimit(2)
                    HStack(spacing: 8) {
                        NativeStatusBadge(title: state, color: color, pulsing: state == "正常")
                        if user.title != user.user {
                            Text(user.user)
                                .font(.caption.weight(.semibold).monospaced())
                                .foregroundStyle(palette.secondary)
                                .lineLimit(1)
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(palette.well.opacity(0.8), in: Capsule())
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func accountPanel(_ user: ManagedUser) -> some View {
        let limit = TrafficAllowance(flow: user.flow, flowMiB: user.flowMiB ?? 0).bytes

        return VStack(alignment: .leading, spacing: NativeDesign.gap) {
            NativePanel {
                VStack(alignment: .leading, spacing: 10) {
                    NativeCardHeader(title: "账号资料", systemImage: "person.text.rectangle.fill", tint: NativeDesign.info)
                    LabeledContent("用户名") { Text(user.user).monospaced() }
                    LabeledContent("状态") {
                        NativeStatusBadge(
                            title: user.isEnabled ? "启用" : "禁用",
                            color: user.isEnabled ? NativeDesign.positive : NativeDesign.slate
                        )
                    }
                    LabeledContent("到期时间", value: PanelExpiry.title(user.expires))
                    LabeledContent("流量重置日期", value: user.flowResetTime == 0 ? "不自动重置" : "每月 \(user.flowResetTime) 日")
                    LabeledContent("规则数量上限", value: user.num == 99_999 ? "不限" : "\(user.num)")
                    LabeledContent("最大连接数", value: user.maxConn == 0 ? "不限" : "\(user.maxConn)")
                    if let created = user.createdTime.flatMap(PanelExpiry.date) {
                        LabeledContent("创建时间", value: created.formatted(date: .abbreviated, time: .shortened))
                    }
                }
                .font(.subheadline)
            }
            NativePanel {
                VStack(alignment: .leading, spacing: 10) {
                    NativeCardHeader(title: "流量用量", systemImage: "chart.bar.fill", tint: palette.ember)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(Traffic(user.traffic).description)
                                .font(.display(28))
                                .foregroundStyle(palette.ink)
                                .contentTransition(.numericText())
                            Text("/ \(user.trafficLimit)")
                                .font(.display(15, weight: .medium))
                                .foregroundStyle(palette.secondary)
                        }
                        .monospacedDigit()
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("流量用量 \(Traffic(user.traffic).description) / \(user.trafficLimit)")
                        if let limit, limit > 0 {
                            NativeMeter(value: user.traffic / limit)
                        }
                    }
                    HStack(spacing: 8) {
                        flowFigure("上传", Double(user.inFlow), systemImage: "arrow.up", tint: palette.ember)
                        flowFigure("下载", Double(user.outFlow), systemImage: "arrow.down", tint: NativeDesign.info)
                    }
                    Button("重置账号流量", systemImage: "arrow.counterclockwise") { pending = .resetTraffic }
                        .buttonStyle(.glass)
                        .disabled(model.working)
                }
                .font(.subheadline)
            }
        }
    }

    private func flowFigure(_ title: String, _ bytes: Double, systemImage: String, tint: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(tint.gradient, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption2.weight(.medium)).foregroundStyle(palette.secondary)
                Text(Traffic(bytes).description)
                    .font(.system(.subheadline, design: .rounded).weight(.semibold).monospacedDigit())
                    .foregroundStyle(palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(palette.well.opacity(0.55), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func quotaPanel(_ user: ManagedUser) -> some View {
        NativePanel {
            VStack(alignment: .leading, spacing: 12) {
                NativeCardHeader(
                    title: "额外流量配额", systemImage: "gauge.with.dots.needle.67percent", tint: NativeDesign.caution
                )
                if user.isQuotaBlocked { NativeCallout(text: "该用户因配额超额被暂停转发。", tone: .critical) }
                quotaRow("每日", used: user.dailyUsedBytes, limit: user.dailyQuotaGB)
                quotaRow("每月", used: user.monthlyUsedBytes, limit: user.monthlyQuotaGB)
                Menu {
                    ForEach(UserQuotaReset.allCases) { scope in
                        Button(scope.title) { pending = .resetQuota(scope) }
                    }
                } label: {
                    Label("重置配额", systemImage: "gauge.with.dots.needle.0percent")
                }
                .buttonStyle(.glass)
                .disabled(model.working)
            }
            .font(.subheadline)
        }
    }

    private func quotaRow(_ title: String, used: Int64?, limit: Int64?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            LabeledContent(title, value: quotaUsage(used, limit: limit))
                .monospacedDigit()
            if let limit, limit > 0 {
                NativeMeter(
                    value: Double(used ?? 0) / (Double(limit) * Double(TrafficAllowance.bytesPerGiB)),
                    height: 5
                )
                .accessibilityHidden(true)
            }
        }
    }

    private func quotaUsage(_ bytes: Int64?, limit: Int64?) -> String {
        let used = Traffic(Double(bytes ?? 0)).description
        guard let limit, limit > 0 else { return "\(used) / 不限" }
        return "\(used) / \(Traffic(Double(limit) * Double(TrafficAllowance.bytesPerGiB)).description)"
    }

    private func perform(_ action: Action) {
        guard !model.working, user != nil else { return }
        model.working = true
        notice = nil
        Task {
            defer { model.working = false }
            do {
                switch action {
                case .resetTraffic: try await session.api.resetUserTraffic(id, scope: .account)
                case .resetQuota(let scope): try await session.api.resetUserQuota(id, scope: scope)
                case .remove:
                    try await session.api.deleteUser(id)
                    model.records?.removeAll { $0.id == id }
                }
                let refreshed = await model.load(session: session, store: store)
                if case .remove = action {
                    if refreshed { model.notice = "用户已删除。" }
                    dismiss()
                } else {
                    notice = refreshed ? "面板已完成重置。" : "面板已提交重置，用量暂未刷新。"
                }
            } catch {
                notice = store.message(for: error, session: session)
                if notice != nil { await model.load(session: session, store: store) }
            }
        }
    }
}
