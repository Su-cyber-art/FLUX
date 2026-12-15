import SwiftUI

struct TunnelMonitorDetail: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.native) private var palette
    @Environment(\.scenePhase) private var scenePhase

    let session: PanelSession
    let tunnel: MonitoredTunnel
    let model: TunnelMonitorsModel

    @State private var qualityRange = MonitorHistoryRange.hour
    @State private var trafficRange = MonitorHistoryRange.hour
    @State private var display = QualityMetric.latency
    @State private var quality = PageLoad<[TunnelQualityReading]>.loading
    @State private var traffic = PageLoad<[TunnelMeasurement]>.loading
    @State private var qualityWarning: String?
    @State private var trafficWarning: String?
    @State private var reload = 0

    private struct Selection: Equatable {
        let range: MonitorHistoryRange
        let reload: Int
        let active: Bool
    }

    private enum QualityMetric: String, CaseIterable, Identifiable {
        case latency = "延迟"
        case loss = "丢包率"

        var id: Self { self }

        func format(_ value: Double) -> String {
            switch self {
            case .latency: tunnelLatency(value)
            case .loss: "\(value.formatted(.number.precision(.fractionLength(0...1))))%"
            }
        }

        func lines(_ records: [TunnelQualityReading]) -> [HistoryLine] {
            let first: (TunnelQualityReading) -> Double
            let second: (TunnelQualityReading) -> Double
            switch self {
            case .latency:
                first = { $0.entryToExitLatency }
                second = { $0.exitToBingLatency }
            case .loss:
                first = { $0.entryToExitLoss }
                second = { $0.exitToBingLoss }
            }
            return [line("入口至出口", records, first), line("出口至目标", records, second)]
        }

        private func line(
            _ label: String, _ records: [TunnelQualityReading], _ value: (TunnelQualityReading) -> Double
        ) -> HistoryLine {
            HistoryLine(label: label, samples: records.compactMap { reading in
                let sample = value(reading)
                guard sample >= 0 else { return nil }
                return HistoryLine.Sample(id: reading.id, date: reading.date, value: sample)
            })
        }
    }

    private var qualityEnabled: Bool { model.settings?.enabled != false }
    private var latest: TunnelQualityReading? {
        let inMemory = model.current[tunnel.id]
        if case .loaded(let records) = quality, let last = records.last,
           inMemory == nil || last.timestamp > (inMemory?.timestamp ?? 0) { return last }
        return inMemory
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NativeDesign.gap) {
                header
                if qualityEnabled {
                    if let latest, latest.chainDetails?.isEmpty == false { route(latest) }
                    qualityChart
                } else {
                    NativeCallout(text: "面板已关闭隧道质量探测。")
                }
                trafficChart
            }
            .padding(NativeDesign.page)
        }
        .background { NativeBackground() }
        .navigationTitle(tunnel.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("刷新监控", systemImage: "arrow.clockwise") { reload += 1 }
                    .accessibilityIdentifier("monitor.tunnel.refresh")
            }
        }
        .task(id: Selection(range: qualityRange, reload: reload, active: scenePhase == .active && qualityEnabled)) {
            guard scenePhase == .active, qualityEnabled else { return }
            let range = qualityRange
            quality = .loading
            while !Task.isCancelled {
                await loadQuality(range)
                do { try await Task.sleep(for: .seconds(30)) }
                catch { return }
            }
        }
        .task(id: Selection(range: trafficRange, reload: reload, active: scenePhase == .active)) {
            guard scenePhase == .active else { return }
            let range = trafficRange
            traffic = .loading
            while !Task.isCancelled {
                await loadTraffic(range)
                do { try await Task.sleep(for: .seconds(30)) }
                catch { return }
            }
        }
        .refreshable { reload += 1 }
    }

    private var header: some View {
        let reading = qualityEnabled ? latest : nil
        let status = tunnelStatus(enabled: tunnel.isEnabled, quality: reading)

        return NativePanel(radius: NativeDesign.heroRadius) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    NativeIconBadge(systemImage: "point.3.connected.trianglepath.dotted", tint: status.color, size: 50)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(tunnel.name).font(.title3.bold()).foregroundStyle(palette.ink).lineLimit(2)
                        NativeStatusBadge(title: status.title, color: status.color, pulsing: reading?.success == true)
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
                if let reading { summary(reading) }
            }
        }
    }

    private func summary(_ reading: TunnelQualityReading) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                if reading.entryToExitLatency >= 0 {
                    MonitorFigureTile(
                        title: "入口至出口", value: tunnelLatency(reading.entryToExitLatency),
                        systemImage: "arrow.right", tint: NativeDesign.info
                    )
                }
                MonitorFigureTile(
                    title: "出口至目标", value: tunnelLatency(reading.exitToBingLatency),
                    systemImage: "scope", tint: palette.ember
                )
            }
            LabeledContent("最近探测") {
                Text(reading.success ? "成功" : "失败").fontWeight(.semibold)
                    .foregroundStyle(reading.success ? NativeDesign.positive : NativeDesign.critical)
            }
            if let endpoint = model.current[tunnel.id]?.endpoint ?? reading.endpoint {
                LabeledContent("检测目标") { Text(endpoint).monospaced().textSelection(.enabled) }
            }
            if let reason = reading.errorMessage, !reason.isEmpty { NativeCallout(text: reason, tone: .critical) }
            Label(reading.date.formatted(date: .abbreviated, time: .standard), systemImage: "clock")
                .font(.caption.monospacedDigit()).foregroundStyle(palette.secondary)
        }
        .font(.subheadline)
        .foregroundStyle(palette.ink)
    }

    @ViewBuilder
    private func route(_ reading: TunnelQualityReading) -> some View {
        if let path = try? reading.routeDetails() {
            NativePanel {
                VStack(alignment: .leading, spacing: 12) {
                    NativeCardHeader(title: "链路", systemImage: "arrow.triangle.branch", tint: NativeDesign.violet)
                    if let primary = path.primaryPath {
                        ForEach(Array(primary.enumerated()), id: \.offset) { index, hop in
                            if index > 0 { NativeDivider(inset: 18) }
                            hopRow(hop)
                        }
                    }
                    if let alternatives = path.candidateHops, !alternatives.isEmpty {
                        DisclosureGroup("候选路径（\(alternatives.count) 段）") {
                            VStack(alignment: .leading, spacing: 12) {
                                ForEach(Array(alternatives.enumerated()), id: \.offset) { _, hop in
                                    NativeDivider()
                                    hopRow(hop)
                                }
                            }
                            .padding(.top, 10)
                        }
                        .font(.subheadline.weight(.medium))
                        .tint(palette.tint)
                    }
                }
            }
        } else {
            NativeCallout(text: "面板返回的链路明细暂时无法读取。", tone: .warning)
        }
    }

    private func hopRow(_ hop: TunnelQualityRoute.Hop) -> some View {
        let failed = hop.errorMessage?.isEmpty == false
        let dot = failed ? NativeDesign.critical : (hop.selected == true ? NativeDesign.positive : NativeDesign.slate)

        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            NativeStatusDot(color: dot)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text("\(hop.from) → \(hop.to)").font(.subheadline.weight(.semibold)).foregroundStyle(palette.ink)
                    Spacer(minLength: 4)
                    if hop.selected == true { NativeStatusBadge(title: "当前路径", color: NativeDesign.positive) }
                }
                let latency = tunnelLatency(hop.latency)
                let loss = hop.loss < 0 ? "—" : "\(hop.loss.formatted(.number.precision(.fractionLength(0...1))))%"
                Text("\(latency) · 丢包 \(loss)").font(.caption.monospacedDigit()).foregroundStyle(palette.secondary)
                if let address = hop.targetIp, let port = hop.targetPort, port > 0 {
                    let endpoint = address.contains(":") ? "[\(address)]:\(port)" : "\(address):\(port)"
                    Text(endpoint).font(.caption.monospaced()).foregroundStyle(palette.secondary).textSelection(.enabled)
                }
                if let reason = hop.errorMessage, !reason.isEmpty {
                    Text(reason).font(.caption).foregroundStyle(NativeDesign.critical)
                }
            }
        }
    }

    private var qualityChart: some View {
        NativePanel {
            VStack(alignment: .leading, spacing: 14) {
                NativeCardHeader(title: "质量历史", systemImage: "waveform.path.ecg", tint: NativeDesign.positive) {
                    MonitorRangePicker(selection: $qualityRange)
                        .accessibilityIdentifier("monitor.tunnel.qualityRange")
                }
                Picker("质量指标", selection: $display) {
                    ForEach(QualityMetric.allCases) { metric in Text(metric.rawValue).tag(metric) }
                }
                .pickerStyle(.segmented)
                if let qualityWarning { NativeCallout(text: qualityWarning, tone: .warning) }
                switch quality {
                case .loading:
                    NativeLoading(title: "正在读取质量历史", minHeight: 150)
                case .failed(let error):
                    NativeCallout(text: error, tone: .warning)
                case .loaded(let readings):
                    if !readings.isEmpty { TunnelQualityStrip(readings: readings) }
                    HistoryChart(lines: display.lines(readings), format: display.format).id(display)
                }
            }
        }
    }

    private var trafficChart: some View {
        NativePanel {
            VStack(alignment: .leading, spacing: 14) {
                NativeCardHeader(title: "流量历史", systemImage: "arrow.up.arrow.down", tint: NativeDesign.info) {
                    MonitorRangePicker(selection: $trafficRange)
                        .accessibilityIdentifier("monitor.tunnel.trafficRange")
                }
                if let trafficWarning { NativeCallout(text: trafficWarning, tone: .warning) }
                switch traffic {
                case .loading:
                    NativeLoading(title: "正在读取流量历史", minHeight: 150)
                case .failed(let error):
                    NativeCallout(text: error, tone: .warning)
                case .loaded(let records):
                    HistoryChart(lines: [
                        trafficLine("入站流量", records, \.bytesIn), trafficLine("出站流量", records, \.bytesOut)
                    ]) { Traffic($0).description }
                    if let sample = records.last {
                        HStack(spacing: 8) {
                            MonitorFigureTile(
                                title: "连接", value: sample.connections.formatted(),
                                systemImage: "link", tint: NativeDesign.violet
                            )
                            MonitorFigureTile(
                                title: "错误", value: sample.errors.formatted(),
                                systemImage: "exclamationmark.triangle",
                                tint: sample.errors > 0 ? NativeDesign.critical : NativeDesign.slate
                            )
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("连接／错误 \(sample.connections)／\(sample.errors)")
                    }
                }
            }
        }
    }

    private func trafficLine(
        _ label: String, _ records: [TunnelMeasurement], _ value: (TunnelMeasurement) -> Int64
    ) -> HistoryLine {
        HistoryLine(label: label, samples: records.map { record in
            HistoryLine.Sample(id: record.id, date: record.date, value: Double(value(record)))
        })
    }

    private func loadQuality(_ range: MonitorHistoryRange) async {
        do {
            let readings = try await session.api.tunnelQualityHistory(tunnel.id, range: range)
            try Task.checkCancellation()
            guard range == qualityRange, qualityEnabled else { return }
            quality = .loaded(readings.sorted { $0.timestamp < $1.timestamp })
            qualityWarning = nil
        } catch {
            guard range == qualityRange, let error = store.message(for: error, session: session) else { return }
            if case .loaded = quality { qualityWarning = error }
            else { quality = .failed(error) }
        }
    }

    private func loadTraffic(_ range: MonitorHistoryRange) async {
        do {
            let records = try await session.api.tunnelMeasurements(tunnel.id, range: range)
            try Task.checkCancellation()
            guard range == trafficRange else { return }
            traffic = .loaded(records.sorted { $0.timestamp < $1.timestamp })
            trafficWarning = nil
        } catch {
            guard range == trafficRange, let error = store.message(for: error, session: session) else { return }
            if case .loaded = traffic { trafficWarning = error }
            else { traffic = .failed(error) }
        }
    }
}
