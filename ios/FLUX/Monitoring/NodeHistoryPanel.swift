import SwiftUI

struct NodeHistoryPanel: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.native) private var palette

    let session: PanelSession
    let id: Int64

    @State private var range = MonitorHistoryRange.hour
    @State private var category = MetricCategory.cpu
    @State private var revision = 0
    @State private var state = PageLoad<[NodeMetricSample]>.loading

    private struct Request: Equatable {
        let range: MonitorHistoryRange
        let revision: Int
    }

    private enum MetricCategory: String, CaseIterable, Identifiable {
        case cpu = "CPU"
        case memory = "内存"
        case disk = "磁盘"
        case network = "网络"
        case load = "负载"
        case connections = "连接"

        var id: Self { self }

        func format(_ value: Double) -> String {
            switch self {
            case .cpu, .memory, .disk: "\(value.formatted(.number.precision(.fractionLength(0...1))))%"
            case .network: "\(Traffic(value))/s"
            case .load: value.formatted(.number.precision(.fractionLength(0...2)))
            case .connections: value.formatted(.number.precision(.fractionLength(0)))
            }
        }

        func lines(_ records: [NodeMetricSample]) -> [HistoryLine] {
            switch self {
            case .cpu: [line(rawValue, records) { $0.cpuUsage }]
            case .memory: [line(rawValue, records) { $0.memoryUsage }]
            case .disk: [line(rawValue, records) { $0.diskUsage }]
            case .network: [line("入站", records, metric: \.netInSpeed), line("出站", records, metric: \.netOutSpeed)]
            case .load: [
                line("1 分钟", records, metric: \.load1), line("5 分钟", records, metric: \.load5),
                line("15 分钟", records, metric: \.load15)
            ]
            case .connections: [
                line("TCP", records) { $0.tcpConns.map(Double.init) },
                line("UDP", records) { $0.udpConns.map(Double.init) }
            ]
            }
        }

        private func line(
            _ title: String, _ records: [NodeMetricSample], metric: (NodeMetrics) -> Double?
        ) -> HistoryLine {
            HistoryLine(label: title, samples: records.compactMap { record in
                metric(record.metrics).map { HistoryLine.Sample(id: record.id, date: record.date, value: $0) }
            })
        }
    }

    var body: some View {
        NativePanel {
            VStack(alignment: .leading, spacing: 14) {
                NativeCardHeader(title: "历史指标", systemImage: "chart.xyaxis.line", tint: NativeDesign.info) {
                    Button("刷新指标", systemImage: "arrow.clockwise") { revision += 1 }.labelStyle(.iconOnly)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.secondary)
                        .frame(minWidth: 44, minHeight: 44)
                }
                HStack(spacing: 8) {
                    Picker("指标类型", selection: $category) {
                        ForEach(MetricCategory.allCases) { metric in Text(metric.rawValue).tag(metric) }
                    }
                    .monitorMenuPicker()
                    .accessibilityIdentifier("monitor.history.metric")
                    Spacer(minLength: 4)
                    MonitorRangePicker(selection: $range)
                }
                switch state {
                case .loading:
                    NativeLoading(title: "正在读取指标", minHeight: 150)
                case .failed(let reason):
                    NativeCallout(text: reason, tone: .warning)
                case .loaded(let records):
                    HistoryChart(lines: category.lines(records), format: category.format)
                        .id(category)
                    if records.count >= 5_000 {
                        Label("面板最多返回 5,000 条记录。可缩短时间范围查看近期指标。", systemImage: "info.circle")
                            .font(.caption).foregroundStyle(palette.secondary)
                    }
                }
            }
        }
        .task(id: Request(range: range, revision: revision)) {
            let request = Request(range: range, revision: revision)
            state = .loading
            do {
                let loaded = try await session.api.nodeHistory(id, range: request.range)
                try Task.checkCancellation()
                if request == Request(range: range, revision: revision) { state = .loaded(loaded) }
            } catch {
                if request == Request(range: range, revision: revision),
                   let reason = store.message(for: error, session: session) {
                    state = .failed(reason)
                }
            }
        }
    }
}
