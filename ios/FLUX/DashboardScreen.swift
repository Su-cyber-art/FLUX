import Charts
import SwiftUI
import UIKit

struct DashboardScreen: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.native) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize

    let session: PanelSession
    let active: Bool
    let openForwards: () -> Void
    let openNodes: () -> Void

    @State private var state = PageLoad<DashboardData>.loading
    @State private var reload = 0
    @State private var usageRevision = 0
    @State private var renewalRevision = 0
    @State private var refreshError: String?
    @State private var announcement: PanelAnnouncement?
    @State private var announcementError: String?
    @State private var automaticAnnouncement: Int64?
    @State private var renewals: [DashboardRenewal] = []
    @State private var renewalError: String?
    @State private var expiryWarning: DashboardExpiryWarnings?
    @State private var copied: String?
    @State private var overlay: Overlay?

    private struct RefreshKey: Equatable {
        let active: Bool
        let revision: Int
    }

    private enum Overlay: Identifiable {
        case announcement(PanelAnnouncement)
        case addresses(DashboardAddressList)

        var id: String {
            switch self {
            case .announcement(let item): "announcement-\(item.id)"
            case .addresses(let item): item.id.uuidString
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NativeDesign.gap) {
                switch state {
                case .loading:
                    NativeLoading(title: "正在读取用量", minHeight: 320)
                case .failed(let message):
                    RetryPanel(message: message) { reload += 1 }
                case .loaded(let data):
                    hero(data.userInfo)
                    TrafficChart(samples: Traffic.samples(from: data.statisticsFlows))
                    summary(data)
                    supplementary(data)
                }
            }
            .padding(.horizontal, NativeDesign.heroPage)
            .padding(.top, 16)
            .padding(.bottom, 22)
            .frame(maxWidth: 580)
            .frame(maxWidth: .infinity)
        }
        .background { NativeBackground(scenic: true) }
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("dashboard")
        .task(id: RefreshKey(active: active, revision: reload)) {
            guard active else { return }
            await refreshWithAnnouncement()
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(5))
                    await refreshUsageAndRenewals()
                } catch {
                    return
                }
            }
        }
        .refreshable { await refreshWithAnnouncement() }
        .sheet(item: $overlay) { item in
            switch item {
            case .announcement(let announcement):
                DashboardAnnouncementSheet(announcement: announcement, panel: session.panel) {
                    UserDefaults.standard.set(announcement.id, forKey: preferenceKey("announcement"))
                }
            case .addresses(let selection):
                DashboardAddressSheet(selection: selection)
            }
        }
    }

    @ViewBuilder
    private func supplementary(_ data: DashboardData) -> some View {
        if let refreshError { NativeMessage(text: refreshError) }
        if let expiryWarning {
            DashboardExpiryCard(messages: expiryWarning.messages) { self.expiryWarning = nil }
        }
        if let announcement {
            DashboardAnnouncementCard(announcement: announcement, panel: session.panel) {
                overlay = .announcement(announcement)
            }
        }
        if let announcementError { NativeMessage(text: announcementError) }
        if session.account.roleId == 0 {
            if !renewals.isEmpty { DashboardRenewalCard(reminders: renewals, openNodes: openNodes) }
            if let renewalError { NativeMessage(text: renewalError) }
        } else {
            DashboardTunnelAccessCard(tunnels: data.tunnelPermissions, forwards: data.forwards)
        }
        if let copied { NativeMessage(text: copied) }
        DashboardForwardCard(forwards: data.forwards, openForwards: openForwards, openAddresses: openAddresses)
    }

    private func refreshWithAnnouncement() async {
        async let usage: Void = refreshUsageAndRenewals()
        async let bulletin: Void = loadAnnouncement()
        _ = await (usage, bulletin)
    }

    private func refreshUsageAndRenewals() async {
        async let usage: Void = loadUsage()
        if session.account.roleId == 0 { await loadRenewals() }
        await usage
    }

    private func loadUsage() async {
        usageRevision += 1
        let request = usageRevision
        do {
            let data = try await session.api.dashboard()
            try Task.checkCancellation()
            guard request == usageRevision, store.session == session else { return }
            state = .loaded(data)
            refreshError = nil
            updateExpiryWarning(data)
        } catch {
            if request == usageRevision, let message = store.message(for: error, session: session) {
                if case .loaded = state {
                    refreshError = "概览暂未更新。\n\(message)"
                } else {
                    state = .failed(message)
                }
            }
        }
    }

    private func loadAnnouncement() async {
        do {
            let fresh = try await session.api.announcement()
            try Task.checkCancellation()
            guard store.session == session else { return }
            announcementError = nil
            announcement = fresh.isVisible ? fresh : nil
            if fresh.isVisible, overlay == nil, fresh.id != automaticAnnouncement,
               fresh.id > (UserDefaults.standard.object(forKey: preferenceKey("announcement")) as? Int64 ?? 0) {
                automaticAnnouncement = fresh.id
                overlay = .announcement(fresh)
            }
        } catch {
            if let message = store.message(for: error, session: session) {
                announcementError = "公告暂未更新。\n\(message)"
            }
        }
    }

    private func loadRenewals() async {
        renewalRevision += 1
        let request = renewalRevision
        do {
            let fresh = try await session.api.dashboardRenewals()
            try Task.checkCancellation()
            guard request == renewalRevision, store.session == session else { return }
            renewals = fresh
            renewalError = nil
        } catch {
            if request == renewalRevision, let message = store.message(for: error, session: session) {
                renewalError = "节点到期提醒暂未更新。\n\(message)"
            }
        }
    }

    private func updateExpiryWarning(_ data: DashboardData) {
        let warning = DashboardExpiryWarnings(data: data)
        if warning.messages.isEmpty {
            expiryWarning = nil
        } else if expiryWarning?.fingerprint == warning.fingerprint {
            expiryWarning = warning
        } else {
            let key = preferenceKey("expiry")
            if UserDefaults.standard.string(forKey: key) != warning.fingerprint {
                expiryWarning = warning
                UserDefaults.standard.set(warning.fingerprint, forKey: key)
            } else {
                expiryWarning = nil
            }
        }
    }

    private func preferenceKey(_ name: String) -> String {
        "dashboard.\(name)|\(session.panel.absoluteString)|\(session.account.name)"
    }

    private func openAddresses(_ title: String, _ addresses: [String]) {
        if addresses.count > 1 {
            overlay = .addresses(DashboardAddressList(title: title, addresses: addresses))
        } else if let address = addresses.first {
            UIPasteboard.general.string = address
            copied = "已复制\(title)。"
        }
    }

    private func hero(_ quota: UserQuota) -> some View {
        let traffic = Traffic(quota.used)
        let limit = quota.trafficLimit
        let percent = limit.map { $0 > 0 ? quota.used / $0 : 0 }

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("本周期已用流量")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.secondary)

                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(traffic.number)
                            .font(.display(76, weight: .semibold))
                            .tracking(-1.6)
                            .minimumScaleFactor(0.45)
                            .foregroundStyle(LinearGradient(
                                colors: [palette.ink, palette.ink.opacity(0.72)],
                                startPoint: .top,
                                endPoint: .bottom
                            ))
                            .contentTransition(.numericText())
                        Text(traffic.unit)
                            .font(.display(28, weight: .semibold))
                            .minimumScaleFactor(0.65)
                            .foregroundStyle(palette.tint)
                            .layoutPriority(1)
                    }
                    .lineLimit(1)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(traffic.description)
                    .accessibilityIdentifier("dashboard.traffic")

                    if let limit {
                        Text("已使用 \((percent ?? 0).formatted(.percent.precision(.fractionLength(1)))) 的配额")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.ink)
                        Text("共 \(Traffic(limit).description)")
                            .font(.footnote)
                            .foregroundStyle(palette.secondary)
                    } else {
                        Text("流量配额无限制")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.ink)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                NativeRing(progress: percent, lineWidth: 11) {
                    VStack(spacing: 0) {
                        if let percent {
                            Text(percent.formatted(.percent.precision(.fractionLength(0))))
                                .font(.display(22, weight: .bold))
                                .foregroundStyle(palette.ink)
                                .minimumScaleFactor(0.6)
                                .contentTransition(.numericText())
                            Text("配额")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(palette.secondary)
                        } else {
                            Image(systemName: "infinity")
                                .font(.system(size: 26, weight: .semibold))
                                .foregroundStyle(palette.tint)
                            Text("不限")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(palette.secondary)
                        }
                    }
                    .padding(8)
                }
                .frame(width: 104, height: 104)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("流量配额")
                .accessibilityValue(percent.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "无限制")
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { chips(quota) }
                VStack(alignment: .leading, spacing: 8) { chips(quota) }
            }
        }
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    @ViewBuilder
    private func chips(_ quota: UserQuota) -> some View {
        NativeChip(title: resetLabel(quota.flowResetTime), systemImage: "arrow.clockwise")
        HStack(spacing: 10) {
            Label(Traffic(quota.inFlow).description, systemImage: "arrow.up")
                .accessibilityLabel("上传 \(Traffic(quota.inFlow).description)")
            Label(Traffic(quota.outFlow).description, systemImage: "arrow.down")
                .accessibilityLabel("下载 \(Traffic(quota.outFlow).description)")
        }
        .labelStyle(DashboardFlowLabelStyle(tint: palette.tint))
        .font(.footnote.weight(.medium).monospacedDigit())
        .foregroundStyle(palette.ink.opacity(0.85))
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .glassEffect(.regular, in: .capsule)
        .fixedSize()
    }

    private func resetLabel(_ day: Int?) -> String {
        guard let day, day > 0 else { return "流量不自动重置" }
        return "每月 \(day) 日重置"
    }

    private func summary(_ data: DashboardData) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: NativeDesign.gap),
                            count: typeSize.isAccessibilitySize ? 1 : 2)
        let expiry = data.userInfo.expiry
        let remaining = expiry.map { Calendar.current.dateComponents([.day], from: .now, to: $0).day ?? 0 }

        return LazyVGrid(columns: columns, alignment: .leading, spacing: NativeDesign.gap) {
            Button(action: openForwards) {
                tile(
                    title: "转发规则",
                    systemImage: "arrow.left.arrow.right",
                    tint: palette.ember,
                    value: data.forwards.count.formatted(),
                    footnote: data.userInfo.ruleLimit.map { "规则额度 \($0)" } ?? "规则额度不限",
                    tappable: true
                )
            }
            .buttonStyle(.pressable)
            .accessibilityIdentifier("dashboard.forwards")

            tile(
                title: "账户有效期",
                systemImage: "calendar",
                tint: NativeDesign.violet,
                value: expiry?.formatted(.dateTime.year().month(.defaultDigits).day()) ?? "永久有效",
                footnote: remaining.map { $0 >= 0 ? "剩余 \($0.formatted()) 天" : "已过期" }
                    ?? (session.account.roleId == 0 ? "管理员账户" : "成员账户"),
                tappable: false
            )
        }
    }

    private func tile(
        title: String, systemImage: String, tint: Color, value: String, footnote: String, tappable: Bool
    ) -> some View {
        NativePanel(radius: NativeDesign.tileRadius, padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    NativeIconBadge(systemImage: systemImage, tint: tint, size: 32, style: .soft)
                    Spacer(minLength: 0)
                    if tappable {
                        Image(systemName: "arrow.up.right")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(palette.secondary)
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(palette.secondary)
                    Text(value)
                        .font(.display(26, weight: .semibold))
                        .foregroundStyle(palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .contentTransition(.numericText())
                    Text(footnote)
                        .font(.caption)
                        .foregroundStyle(palette.secondary)
                        .lineLimit(1)
                }
            }
            .frame(minHeight: 108, alignment: .topLeading)
        }
    }
}

private struct DashboardFlowLabelStyle: LabelStyle {
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.foregroundStyle(tint).imageScale(.small).fontWeight(.bold)
            configuration.title
        }
    }
}

private struct TrafficChart: View {
    @Environment(\.native) private var palette
    let samples: [TrafficSample]

    @State private var selection: Int?

    private var labeledHours: [Int] {
        let step = max(1, (samples.count + 2) / 4)
        let last = samples.count - 1
        return samples.indices.filter { ($0 % step == 0 && $0 <= last - step / 2) || $0 == last }
    }

    var body: some View {
        NativePanel(radius: NativeDesign.heroRadius, clear: true) {
            VStack(alignment: .leading, spacing: 16) {
                NativeCardHeader(title: "近 24 小时流量", systemImage: "chart.xyaxis.line", tint: NativeDesign.info) {
                    if let active = selection.flatMap({ samples.indices.contains($0) ? samples[$0] : nil }) {
                        Text("\(active.hour) · \(Traffic(active.bytes).description)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(palette.tint)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(palette.tint.opacity(0.12), in: Capsule())
                            .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    }
                }

                if let latest = samples.last {
                    chart(latest: latest)

                    let peak = samples.max(by: { $0.bytes < $1.bytes })?.bytes ?? 0
                    HStack(spacing: 8) {
                        stamp("合计", samples.reduce(0) { $0 + $1.bytes }, systemImage: "sum")
                        stamp("峰值", peak, systemImage: "arrow.up.to.line")
                        stamp("最新 \(latest.hour)", latest.bytes, systemImage: "clock")
                    }
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "chart.line.flattrend.xyaxis")
                            .font(.title2)
                            .foregroundStyle(palette.tertiary)
                        Text("暂无流量统计数据")
                            .font(.subheadline)
                            .foregroundStyle(palette.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 120)
                }
            }
        }
        .animation(.snappy(duration: 0.2), value: selection)
    }

    private func chart(latest: TrafficSample) -> some View {
        let average = samples.reduce(0) { $0 + $1.bytes } / Double(max(samples.count, 1))

        return Chart {
            ForEach(samples) { sample in
                AreaMark(x: .value("时间", sample.id), y: .value("流量", sample.bytes))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(LinearGradient(
                        colors: [palette.glow.opacity(0.55), palette.glow.opacity(0.0)],
                        startPoint: .top,
                        endPoint: .bottom
                    ))
                LineMark(x: .value("时间", sample.id), y: .value("流量", sample.bytes))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(LinearGradient(
                        colors: [palette.glow, palette.ember, palette.tint],
                        startPoint: .leading,
                        endPoint: .trailing
                    ))
                    .lineStyle(StrokeStyle(lineWidth: 2.75, lineCap: .round, lineJoin: .round))
            }

            if samples.count > 1, average > 0 {
                RuleMark(y: .value("平均", average))
                    .foregroundStyle(palette.secondary.opacity(0.45))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
                    .accessibilityLabel("平均流量")
                    .accessibilityValue(Traffic(average).description)
            }

            if let selection, samples.indices.contains(selection) {
                let sample = samples[selection]
                RuleMark(x: .value("时间", sample.id))
                    .foregroundStyle(palette.tint.opacity(0.35))
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
                PointMark(x: .value("时间", sample.id), y: .value("流量", sample.bytes))
                    .symbol { marker(size: 12) }
            } else {
                PointMark(x: .value("时间", latest.id), y: .value("流量", latest.bytes))
                    .symbol { marker(size: 14) }
            }
        }
        .chartXSelection(value: $selection)
        .chartXAxis {
            AxisMarks(values: labeledHours) { tick in
                AxisValueLabel {
                    if let index = tick.as(Int.self), samples.indices.contains(index) {
                        Text(samples[index].hour)
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(palette.secondary)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { tick in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
                    .foregroundStyle(palette.hairline)
                AxisValueLabel(anchor: .trailing) {
                    if let bytes = tick.as(Double.self) {
                        Text(Traffic(bytes).description)
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(palette.secondary)
                    }
                }
            }
        }
        .frame(height: 176)
        .padding(.trailing, 8)
        .sensoryFeedback(.selection, trigger: selection)
        .accessibilityIdentifier("dashboard.chart")
    }

    private func marker(size: CGFloat) -> some View {
        Circle()
            .fill(palette.tint)
            .overlay { Circle().strokeBorder(.white, lineWidth: 2.5) }
            .frame(width: size, height: size)
            .shadow(color: palette.ember.opacity(0.8), radius: 6)
    }

    private func stamp(_ title: String, _ bytes: Double, systemImage: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: systemImage)
                .font(.caption2.weight(.medium))
                .foregroundStyle(palette.secondary)
                .labelStyle(.titleAndIcon)
                .lineLimit(1)
            Text(Traffic(bytes).description)
                .font(.system(.subheadline, design: .rounded).weight(.semibold).monospacedDigit())
                .foregroundStyle(palette.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(palette.well.opacity(0.55), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
