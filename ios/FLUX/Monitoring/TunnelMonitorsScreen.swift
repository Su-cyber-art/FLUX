import Observation
import SwiftUI

@MainActor
@Observable
final class TunnelMonitorsModel {
    private(set) var records: [MonitoredTunnel]?
    private(set) var settings: TunnelQualitySettings?
    private(set) var current: [Int64: TunnelQualityReading] = [:]
    private(set) var recent: [Int64: [TunnelQualityReading]] = [:]
    private(set) var listError: String?
    private(set) var settingsError: String?
    private(set) var qualityError: String?

    private var listRequest = 0
    private var qualityRequest = 0

    func refresh(session: PanelSession, store: SessionStore) async {
        listRequest += 1
        let request = listRequest
        async let configuration: Void = loadSettings(session: session, store: store, revision: request)
        do {
            let tunnels = try await session.api.monitoredTunnels()
            try Task.checkCancellation()
            if listRequest == request, store.session == session {
                records = tunnels
                listError = nil
                let ids = Set(tunnels.map(\.id))
                current = current.filter { ids.contains($0.key) }
                recent = recent.filter { ids.contains($0.key) }
            }
        } catch {
            if listRequest == request { listError = store.message(for: error, session: session) }
        }
        await configuration
    }

    func loadQuality(session: PanelSession, store: SessionStore) async {
        guard settings?.enabled != false else { return }
        qualityRequest += 1
        let request = qualityRequest
        do {
            let readings = try await session.api.currentTunnelQuality()
            try Task.checkCancellation()
            guard qualityRequest == request, store.session == session else { return }
            for reading in readings {
                let id = reading.tunnelId
                if let previous = current[id], previous.timestamp >= reading.timestamp { continue }
                current[id] = reading
                recent[id] = Array(((recent[id] ?? []) + [reading]).suffix(30))
            }
            qualityError = nil
        } catch {
            if qualityRequest == request { qualityError = store.message(for: error, session: session) }
        }
    }

    private func loadSettings(session: PanelSession, store: SessionStore, revision: Int) async {
        do {
            let fresh = try await session.api.tunnelQualitySettings()
            try Task.checkCancellation()
            if listRequest == revision, store.session == session {
                settings = fresh
                settingsError = nil
            }
        } catch {
            if listRequest == revision { settingsError = store.message(for: error, session: session) }
        }
    }
}

struct TunnelMonitorsScreen: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.native) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("flux.monitor.tunnelCards") private var cards = false

    let session: PanelSession
    @State private var model = TunnelMonitorsModel()
    @State private var query = ""

    private struct QualitySubscription: Equatable {
        let active: Bool
        let settings: TunnelQualitySettings?
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NativeDesign.gap) {
                if let issue = model.settingsError { NativeCallout(text: "探测设置暂未更新。\n\(issue)", tone: .warning) }
                if model.settings?.enabled == false {
                    NativeCallout(text: "面板已关闭隧道质量探测。")
                } else if let issue = model.qualityError {
                    NativeCallout(text: "质量数据暂未更新。\n\(issue)", tone: .warning)
                }
                if let records = model.records {
                    if let issue = model.listError { NativeCallout(text: issue, tone: .warning) }
                    list(records)
                } else if let issue = model.listError {
                    RetryPanel(message: issue) { Task { await reload() } }
                } else {
                    NativeLoading(title: "正在读取隧道", minHeight: 150)
                }
            }
            .padding(NativeDesign.page)
        }
        .background { NativeBackground() }
        .navigationTitle("隧道监控")
        .searchable(text: $query, prompt: "搜索隧道名称")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(cards ? "列表视图" : "卡片视图", systemImage: cards ? "list.bullet" : "rectangle.grid.1x2") {
                    cards.toggle()
                }
            }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                await model.refresh(session: session, store: store)
                do { try await Task.sleep(for: .seconds(60)) }
                catch { return }
            }
        }
        .task(id: QualitySubscription(active: scenePhase == .active, settings: model.settings)) {
            guard scenePhase == .active, let settings = model.settings, settings.enabled else { return }
            while !Task.isCancelled {
                await model.loadQuality(session: session, store: store)
                do { try await Task.sleep(for: .seconds(settings.interval)) }
                catch { return }
            }
        }
        .refreshable { await reload() }
    }

    @ViewBuilder
    private func list(_ records: [MonitoredTunnel]) -> some View {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = records.filter { keyword.isEmpty || $0.name.localizedCaseInsensitiveContains(keyword) }
        if matches.isEmpty {
            NativeEmptyState(
                title: records.isEmpty ? "暂无隧道监控" : "未找到隧道",
                systemImage: "point.3.connected.trianglepath.dotted",
                message: records.isEmpty ? "面板中的隧道将在此显示。" : "试试其他隧道名称。"
            )
        } else {
            let enabled = matches.count(where: \.isEnabled)
            NativePanel(padding: 10) {
                HStack(spacing: 8) {
                    MonitorSummaryChip(title: "启用", value: enabled, tint: NativeDesign.positive)
                    MonitorSummaryChip(title: "停用", value: matches.count - enabled, tint: NativeDesign.slate)
                    MonitorSummaryChip(title: "共计", value: matches.count, tint: NativeDesign.info)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("启用 \(enabled) 个 · 共 \(matches.count) 个")
            if cards {
                LazyVStack(spacing: NativeDesign.gap) {
                    ForEach(matches) { tunnel in
                        NativePanel(radius: NativeDesign.tileRadius, padding: 0) { row(tunnel) }
                    }
                }
            } else {
                NativePanel(padding: 0) {
                    LazyVStack(spacing: 0) {
                        ForEach(matches) { tunnel in
                            row(tunnel)
                            if tunnel.id != matches.last?.id { NativeDivider(inset: 66) }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private func row(_ tunnel: MonitoredTunnel) -> some View {
        let quality = model.settings?.enabled == false ? nil : model.current[tunnel.id]
        return NavigationLink {
            TunnelMonitorDetail(session: session, tunnel: tunnel, model: model)
        } label: {
            let status = tunnelStatus(enabled: tunnel.isEnabled, quality: quality)
            HStack(spacing: 13) {
                NativeIconBadge(
                    systemImage: "point.3.connected.trianglepath.dotted",
                    tint: status.color,
                    size: 34, style: .soft
                )
                        .saturation((tunnel.isEnabled) ? 1 : 0.15)
                VStack(alignment: .leading, spacing: 5) {
                    Text(tunnel.name).font(.body.weight(.medium)).foregroundStyle(palette.ink).lineLimit(1)
                    if let quality {
                        Text(quality.endpoint ?? "出口目标")
                            .font(.caption.monospaced()).foregroundStyle(palette.secondary).lineLimit(1)
                        if let recent = model.recent[tunnel.id] { TunnelQualityStrip(readings: recent) }
                    }
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 5) {
                    NativeStatusBadge(title: status.title, color: status.color)
                    if let quality {
                        Text(tunnelLatency(quality.exitToBingLatency))
                            .font(.system(.subheadline, design: .rounded).weight(.semibold).monospacedDigit())
                            .foregroundStyle(palette.ink)
                            .contentTransition(.numericText())
                    }
                }
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                    .foregroundStyle(palette.tertiary).accessibilityHidden(true)
            }
            .padding(.horizontal, 16).padding(.vertical, cards ? 14 : 10)
            .frame(minHeight: NativeDesign.detailRowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier("monitor.tunnel.\(tunnel.id)")
    }

    private func reload() async {
        await model.refresh(session: session, store: store)
        await model.loadQuality(session: session, store: store)
    }
}

struct TunnelQualityStrip: View {
    @Environment(\.native) private var palette
    let readings: [TunnelQualityReading]

    var body: some View {
        let samples = readings.suffix(30)
        let successes = samples.count(where: \.success)
        HStack(spacing: 3) {
            ForEach(Array(samples.enumerated()), id: \.offset) { _, point in
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(point.success ? NativeDesign.positive.opacity(0.85) : NativeDesign.critical.opacity(0.75))
                    .frame(width: 4, height: 12)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("最近 \(samples.count) 次探测成功 \(successes) 次")
    }
}

/// Status title and tone shared by the tunnel monitor list and detail.
func tunnelStatus(enabled: Bool, quality: TunnelQualityReading?) -> (title: String, color: Color) {
    guard enabled else { return ("停用", NativeDesign.slate) }
    guard let quality else { return ("启用", NativeDesign.slate) }
    return quality.success ? ("正常", NativeDesign.positive) : ("探测失败", NativeDesign.critical)
}

/// Compact counter used in monitor summary panels.
struct MonitorSummaryChip: View {
    @Environment(\.native) private var palette
    let title: String
    let value: Int
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                NativeStatusDot(color: tint, size: 6)
                Text(title).font(.caption2.weight(.medium)).foregroundStyle(palette.secondary).lineLimit(1)
            }
            Text(value.formatted())
                .font(.display(20))
                .monospacedDigit()
                .foregroundStyle(value > 0 ? palette.ink : palette.secondary)
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Figure tile with a tinted symbol, for headline metrics inside cards.
struct MonitorFigureTile: View {
    @Environment(\.native) private var palette
    let title: String
    let value: String
    let systemImage: String
    let tint: Color

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(tint.gradient, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption2.weight(.medium)).foregroundStyle(palette.secondary).lineLimit(1)
                Text(value)
                    .font(.system(.subheadline, design: .rounded).weight(.semibold).monospacedDigit())
                    .foregroundStyle(palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(palette.well.opacity(0.55), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

func tunnelLatency(_ value: Double) -> String {
    value >= 0 ? "\(value.formatted(.number.precision(.fractionLength(0...1)))) ms" : "—"
}
