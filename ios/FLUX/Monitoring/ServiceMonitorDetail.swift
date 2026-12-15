import SwiftUI

struct ServiceMonitorDetail: View {
    @Environment(\.native) private var palette
    @Environment(\.dismiss) private var dismiss
    @Environment(SessionStore.self) private var store

    let session: PanelSession
    let id: Int64
    let nodes: [MonitorNode]
    let model: ServiceMonitorsModel

    @State private var range = MonitorHistoryRange.hour
    @State private var revision = 0
    @State private var history = PageLoad<[ServiceProbeResult]>.loading
    @State private var editing: ServiceMonitorRecord?
    @State private var deleting = false
    @State private var working = false
    @State private var notice: String?

    private struct Request: Equatable {
        let range: MonitorHistoryRange
        let revision: Int
    }

    private var monitor: ServiceMonitorRecord? { model.records?.first { $0.id == id } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NativeDesign.gap) {
                if let notice { NativeCallout(text: notice) }
                if let monitor {
                    configuration(monitor)
                    chart
                    Button("删除监控", systemImage: "trash", role: .destructive) { deleting = true }
                        .font(.body.weight(.medium))
                        .frame(maxWidth: .infinity, minHeight: 44).disabled(working)
                } else {
                    NativeEmptyState(
                        title: "监控不可用", systemImage: "heart.text.square",
                        message: "可在服务监控列表查看当前任务。"
                    )
                }
            }
            .padding(NativeDesign.page)
        }
        .background { NativeBackground() }
        .navigationTitle(monitor?.name ?? "服务监控")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("编辑监控", systemImage: "pencil") { editing = monitor }
                    .disabled(working || model.limits == nil || monitor == nil)
                    .accessibilityIdentifier("serviceMonitor.edit")
            }
        }
        .sheet(item: $editing) { monitor in
            if let limits = model.limits {
                ServiceMonitorEditor(session: session, monitor: monitor, limits: limits, nodes: nodes, defaultNode: nil) {
                    notice = "服务监控已保存。"
                    await model.loadRecords(session: session, store: store)
                    if let error = model.recordsError { notice = "面板已保存监控。\n\(error)" }
                }
            }
        }
        .confirmationDialog("删除监控", isPresented: $deleting, titleVisibility: .visible) {
            Button("删除", role: .destructive) { remove() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("面板会移除探测任务及其历史记录。")
        }
        .task(id: Request(range: range, revision: revision)) {
            await loadHistory(request: Request(range: range, revision: revision))
        }
        .refreshable {
            async let latest: Void = model.loadLatest(session: session, store: store)
            await loadHistory(request: Request(range: range, revision: revision))
            await latest
        }
    }

    private func configuration(_ monitor: ServiceMonitorRecord) -> some View {
        let state = serviceMonitorStatus(monitor, latest: model.latest[id], limits: model.limits)

        return NativePanel(radius: NativeDesign.heroRadius) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    NativeIconBadge(systemImage: serviceProbeSymbol(monitor), tint: state.color, size: 50)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(monitor.name).font(.title3.bold()).foregroundStyle(palette.ink).lineLimit(2)
                        HStack(spacing: 8) {
                            NativeStatusBadge(title: state.title, color: state.color, pulsing: state.title == "正常")
                            Text(monitor.type.uppercased())
                                .font(.caption.weight(.semibold).monospaced())
                                .foregroundStyle(palette.secondary)
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(palette.well.opacity(0.8), in: Capsule())
                        }
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
                .padding(.bottom, 4)
                LabeledContent("状态") {
                    Text(monitor.isEnabled ? "启用" : "停用").fontWeight(.medium)
                        .foregroundStyle(monitor.isEnabled ? NativeDesign.positive : NativeDesign.slate)
                }
                LabeledContent(monitor.type.uppercased()) { Text(monitor.target).monospaced().textSelection(.enabled) }
                let executor = monitor.nodeId == 0 ? "面板" : nodes.first { $0.id == monitor.nodeId }?.name ?? "节点 \(monitor.nodeId)"
                LabeledContent("执行位置", value: executor)
                LabeledContent("间隔／超时") {
                    Text("\(monitor.intervalSec) 秒／\(monitor.timeoutSec) 秒").monospacedDigit()
                }
                if let latest = model.latest[id] {
                    NativeDivider()
                    resultRow(latest)
                    if model.limits?.isStale(latest, monitor: monitor, now: .now) == true {
                        Label("最近的探测报告已超时。", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption).foregroundStyle(NativeDesign.caution)
                    }
                }
                Button(working ? "正在处理" : "立即探测", systemImage: "play.circle.fill") { run() }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .buttonStyle(.glass)
                    .tint(palette.tint)
                    .disabled(working)
                    .accessibilityIdentifier("serviceMonitor.run")
            }
            .font(.subheadline)
            .foregroundStyle(palette.ink)
        }
    }

    private var chart: some View {
        NativePanel {
            VStack(alignment: .leading, spacing: 12) {
                NativeCardHeader(title: "延迟记录", systemImage: "waveform.path.ecg", tint: NativeDesign.rose) {
                    HStack(spacing: 2) {
                        MonitorRangePicker(selection: $range, includesFifteenMinutes: false)
                        Button("刷新记录", systemImage: "arrow.clockwise") { revision += 1 }.labelStyle(.iconOnly)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.secondary)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                }
                switch history {
                case .loading:
                    NativeLoading(title: "正在读取探测记录", minHeight: 150)
                case .failed(let error):
                    NativeCallout(text: error, tone: .warning)
                case .loaded(let results):
                    let passed = results.count(where: \.passed)
                    let series = HistoryLine(label: "延迟", samples: results.filter(\.passed).map { result in
                        HistoryLine.Sample(id: result.id, date: result.date, value: result.latencyMs)
                    })
                    HistoryChart(lines: [series]) { "\($0.formatted(.number.precision(.fractionLength(0...1)))) ms" }
                    HStack(spacing: 8) {
                        MonitorFigureTile(
                            title: "成功", value: passed.formatted(),
                            systemImage: "checkmark", tint: NativeDesign.positive
                        )
                        MonitorFigureTile(
                            title: "失败", value: (results.count - passed).formatted(),
                            systemImage: "xmark", tint: results.count > passed ? NativeDesign.critical : NativeDesign.slate
                        )
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("探测结果 成功 \(passed) · 失败 \(results.count - passed)")
                    if !results.isEmpty {
                        NavigationLink {
                            ManagementForm(title: "探测记录") {
                                Section {
                                    ForEach(results.reversed()) { result in resultRow(result) }
                                }
                            }
                        } label: {
                            HStack {
                                Label("查看探测记录", systemImage: "list.bullet")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(palette.tint)
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                                    .foregroundStyle(palette.tertiary).accessibilityHidden(true)
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.pressable)
                    }
                }
            }
        }
    }

    private func resultRow(_ result: ServiceProbeResult) -> some View {
        let tone = result.passed ? NativeDesign.positive : NativeDesign.critical

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                NativeIconBadge(systemImage: result.passed ? "checkmark" : "xmark", tint: tone, size: 30, style: .soft)
                VStack(alignment: .leading, spacing: 2) {
                    Text(result.passed ? "探测成功" : "探测失败").font(.subheadline.weight(.medium)).foregroundStyle(palette.ink)
                    Text(result.date.formatted(date: .abbreviated, time: .standard))
                        .font(.caption.monospacedDigit()).foregroundStyle(palette.secondary)
                }
                Spacer(minLength: 8)
                Text(result.passed ? result.latency : "失败")
                    .font(.system(.subheadline, design: .rounded).weight(.semibold).monospacedDigit())
                    .foregroundStyle(result.passed ? palette.ink : tone)
            }
            .accessibilityElement(children: .combine)
            if !result.errorMessage.isEmpty {
                Text(result.errorMessage).font(.caption).foregroundStyle(palette.secondary)
                    .padding(.leading, 42)
            }
        }
    }

    private func run() {
        working = true
        notice = nil
        Task {
            defer { working = false }
            do {
                let result = try await session.api.runServiceMonitor(id)
                model.register(result)
                notice = result.passed ? "本次探测成功。" : "本次探测失败。"
                revision += 1
            } catch {
                notice = store.message(for: error, session: session)
            }
        }
    }

    private func remove() {
        working = true
        notice = nil
        Task {
            defer { working = false }
            do {
                try await session.api.deleteServiceMonitor(id)
                model.notice = "服务监控已删除。"
                await model.loadRecords(session: session, store: store)
                dismiss()
            } catch {
                notice = store.message(for: error, session: session)
            }
        }
    }

    private func loadHistory(request: Request) async {
        history = .loading
        do {
            let records = try await session.api.serviceHistory(id, range: request.range)
            try Task.checkCancellation()
            guard request == Request(range: range, revision: revision) else { return }
            history = .loaded(records.sorted { $0.timestamp < $1.timestamp })
        } catch {
            if request == Request(range: range, revision: revision), let error = store.message(for: error, session: session) {
                history = .failed(error)
            }
        }
    }
}
