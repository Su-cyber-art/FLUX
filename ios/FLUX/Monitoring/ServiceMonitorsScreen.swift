import Observation
import SwiftUI

@MainActor
@Observable
final class ServiceMonitorsModel {
    private(set) var records: [ServiceMonitorRecord]?
    private(set) var limits: ServiceMonitorLimits?
    private(set) var latest: [Int64: ServiceProbeResult] = [:]
    private(set) var recordsError: String?
    private(set) var limitsError: String?
    private(set) var resultsError: String?
    var notice: String?
    private var recordsRevision = 0
    private var resultsRevision = 0

    func refresh(session: PanelSession, store: SessionStore) async {
        async let list: Void = loadRecords(session: session, store: store)
        async let results: Void = loadLatest(session: session, store: store)
        await loadLimits(session: session, store: store)
        _ = await (list, results)
    }

    func loadRecords(session: PanelSession, store: SessionStore) async {
        recordsRevision += 1
        let request = recordsRevision
        do {
            let fresh = try await session.api.serviceMonitors()
            try Task.checkCancellation()
            if recordsRevision == request, store.session == session {
                records = fresh
                recordsError = nil
            }
        } catch {
            if recordsRevision == request { recordsError = store.message(for: error, session: session) }
        }
    }

    func loadLatest(session: PanelSession, store: SessionStore) async {
        resultsRevision += 1
        let request = resultsRevision
        do {
            let results = try await session.api.latestServiceResults()
            try Task.checkCancellation()
            guard resultsRevision == request, store.session == session else { return }
            for result in results { register(result) }
            resultsError = nil
        } catch {
            if resultsRevision == request { resultsError = store.message(for: error, session: session) }
        }
    }

    func register(_ result: ServiceProbeResult) {
        if let existing = latest[result.monitorId], existing.timestamp > result.timestamp { return }
        latest[result.monitorId] = result
    }

    private func loadLimits(session: PanelSession, store: SessionStore) async {
        do {
            let fresh = try await session.api.serviceLimits()
            try Task.checkCancellation()
            if store.session == session {
                limits = fresh
                limitsError = nil
            }
        } catch {
            limitsError = store.message(for: error, session: session)
        }
    }
}

struct ServiceMonitorsScreen: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.native) private var palette
    @Environment(\.scenePhase) private var scenePhase

    let session: PanelSession
    let nodes: [MonitorNode]
    var nodeID: Int64?

    @State private var model = ServiceMonitorsModel()
    @State private var adding = false
    @State private var query = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NativeDesign.gap) {
                if let notice = model.notice { NativeCallout(text: notice, tone: .success) }
                if let issue = model.limitsError {
                    NativeCallout(text: "监控参数暂未更新。\n\(issue)", tone: .warning)
                }
                if let issue = model.resultsError {
                    NativeCallout(text: "探测结果暂未更新。\n\(issue)", tone: .warning)
                }
                if let records = model.records {
                    if let issue = model.recordsError { NativeCallout(text: issue, tone: .warning) }
                    list(records)
                } else if let issue = model.recordsError {
                    RetryPanel(message: issue) { Task { await reload() } }
                } else {
                    NativeLoading(title: "正在读取服务监控", minHeight: 150)
                }
            }
            .padding(NativeDesign.page)
        }
        .background { NativeBackground() }
        .navigationTitle("服务监控")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索监控名称或目标")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("新增监控", systemImage: "plus") { adding = true }.disabled(model.limits == nil)
                    .accessibilityIdentifier("serviceMonitor.add")
            }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await reload()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(6)) }
                catch { return }
                await model.loadLatest(session: session, store: store)
            }
        }
        .refreshable { await reload() }
        .sheet(isPresented: $adding) {
            if let limits = model.limits {
                ServiceMonitorEditor(session: session, monitor: nil, limits: limits, nodes: nodes, defaultNode: nodeID) {
                    model.notice = "服务监控已创建。"
                    await reload()
                }
            }
        }
    }

    @ViewBuilder
    private func list(_ records: [ServiceMonitorRecord]) -> some View {
        let applicable = records.filter { item in
            item.probe != nil && (nodeID == nil || item.nodeId == 0 || item.nodeId == nodeID)
        }
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let visible = applicable.filter {
            keyword.isEmpty || $0.name.localizedCaseInsensitiveContains(keyword) || $0.target.localizedCaseInsensitiveContains(keyword)
        }
        if !visible.isEmpty {
            let enabled = visible.count(where: \.isEnabled)
            let healthy = visible.count { $0.isEnabled && model.latest[$0.id]?.passed == true }
            let failed = visible.count { $0.isEnabled && model.latest[$0.id]?.passed == false }
            NativePanel(padding: 10) {
                HStack(spacing: 8) {
                    MonitorSummaryChip(title: "正常", value: healthy, tint: NativeDesign.positive)
                    MonitorSummaryChip(title: "失败", value: failed, tint: NativeDesign.critical)
                    MonitorSummaryChip(title: "等待", value: enabled - healthy - failed, tint: NativeDesign.info)
                    MonitorSummaryChip(title: "停用", value: visible.count - enabled, tint: NativeDesign.slate)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("正常 \(healthy) · 失败 \(failed) · 等待 \(enabled - healthy - failed) · 停用 \(visible.count - enabled)")
            NativePanel(padding: 0) {
                LazyVStack(spacing: 0) {
                    ForEach(visible) { monitor in
                        row(monitor)
                        if monitor.id != visible.last?.id { NativeDivider(inset: 66) }
                    }
                }
                .padding(.vertical, 4)
            }
        } else {
            NativeEmptyState(
                title: applicable.isEmpty ? "暂无服务监控" : "未找到服务监控",
                systemImage: applicable.isEmpty ? "heart.text.square" : "magnifyingglass",
                message: applicable.isEmpty ? "可添加 TCP 或 ICMP 探测任务。" : "试试其他名称或目标地址。"
            )
        }
    }

    private func row(_ monitor: ServiceMonitorRecord) -> some View {
        let result = model.latest[monitor.id]
        return NavigationLink {
            ServiceMonitorDetail(session: session, id: monitor.id, nodes: nodes, model: model)
        } label: {
            let state = status(monitor, latest: result)
            HStack(spacing: 13) {
                NativeIconBadge(
                    systemImage: serviceProbeSymbol(monitor),
                    tint: state.color,
                    size: 34, style: .soft
                )
                        .saturation((monitor.isEnabled) ? 1 : 0.15)
                VStack(alignment: .leading, spacing: 4) {
                    Text(monitor.name).font(.body.weight(.medium)).foregroundStyle(palette.ink).lineLimit(1)
                    Text("\(monitor.type.uppercased()) · \(monitor.target)")
                        .font(.caption.monospaced()).foregroundStyle(palette.secondary).lineLimit(2)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 5) {
                    NativeStatusBadge(title: state.title, color: state.color)
                    if monitor.isEnabled, let result, result.passed {
                        Text(result.latency)
                            .font(.system(.subheadline, design: .rounded).weight(.semibold).monospacedDigit())
                            .foregroundStyle(palette.ink)
                            .contentTransition(.numericText())
                    }
                }
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                    .foregroundStyle(palette.tertiary).accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: NativeDesign.detailRowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier("serviceMonitor.record.\(monitor.id)")
    }

    private func status(_ monitor: ServiceMonitorRecord, latest: ServiceProbeResult?) -> (title: String, color: Color) {
        serviceMonitorStatus(monitor, latest: latest, limits: model.limits)
    }

    private func reload() async {
        await model.refresh(session: session, store: store)
    }
}

/// Status title and tone shared by the service monitor list and detail.
func serviceMonitorStatus(
    _ monitor: ServiceMonitorRecord, latest: ServiceProbeResult?, limits: ServiceMonitorLimits?
) -> (title: String, color: Color) {
    if !monitor.isEnabled { return ("停用", NativeDesign.slate) }
    guard let latest else { return ("等待探测", NativeDesign.info) }
    if limits?.isStale(latest, monitor: monitor, now: .now) == true { return ("报告超时", NativeDesign.caution) }
    return latest.passed ? ("正常", NativeDesign.positive) : ("失败", NativeDesign.critical)
}

func serviceProbeSymbol(_ monitor: ServiceMonitorRecord) -> String {
    monitor.probe == .icmp ? "dot.radiowaves.left.and.right" : "network"
}

struct ServiceMonitorEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(SessionStore.self) private var store

    let session: PanelSession
    let monitor: ServiceMonitorRecord?
    let limits: ServiceMonitorLimits
    let nodes: [MonitorNode]
    let onSaved: () async -> Void

    @State private var name: String
    @State private var type: ServiceProbeProtocol
    @State private var target: String
    @State private var interval: String
    @State private var timeout: String
    @State private var nodeID: Int64
    @State private var enabled: Bool
    @State private var working = false
    @State private var error: String?

    init(
        session: PanelSession, monitor: ServiceMonitorRecord?, limits: ServiceMonitorLimits,
        nodes: [MonitorNode], defaultNode: Int64?, onSaved: @escaping () async -> Void
    ) {
        self.session = session
        self.monitor = monitor
        self.limits = limits
        self.nodes = nodes
        self.onSaved = onSaved
        _name = State(initialValue: monitor?.name ?? "")
        _type = State(initialValue: monitor?.probe ?? .tcp)
        _target = State(initialValue: monitor?.target ?? "")
        _interval = State(initialValue: String(monitor?.intervalSec ?? limits.defaultIntervalSec))
        _timeout = State(initialValue: String(monitor?.timeoutSec ?? limits.defaultTimeoutSec))
        _nodeID = State(initialValue: monitor?.nodeId ?? defaultNode ?? 0)
        _enabled = State(initialValue: monitor?.isEnabled ?? true)
    }

    var body: some View {
        NavigationStack {
            ManagementForm(title: monitor == nil ? "新增服务监控" : "编辑服务监控") {
                Section("探测目标") {
                    TextField("名称", text: $name).accessibilityIdentifier("serviceMonitor.name")
                    Picker("协议", selection: $type) {
                        ForEach(ServiceProbeProtocol.allCases) { protocolType in Text(protocolType.title).tag(protocolType) }
                    }
                    TextField(type == .tcp ? "主机:端口" : "主机或 IP", text: $target)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("serviceMonitor.target")
                    Picker("执行位置", selection: $nodeID) {
                        if type == .tcp {
                            Text("面板执行").tag(Int64(0))
                        } else if nodeID == 0 {
                            Text("选择在线节点").tag(Int64(0))
                        }
                        ForEach(nodes.filter { $0.isOnline || $0.id == nodeID }) { node in
                            Text(node.name + (node.isOnline ? "" : "（离线）")).tag(node.id)
                        }
                        if nodeID > 0, !nodes.contains(where: { $0.id == nodeID }) {
                            Text("节点 \(nodeID)").tag(nodeID)
                        }
                    }
                }
                Section {
                    TextField("检查间隔（秒）", text: $interval).keyboardType(.numberPad)
                    TextField("超时（秒）", text: $timeout).keyboardType(.numberPad)
                    Toggle("启用监控", isOn: $enabled)
                } header: {
                    Text("调度")
                } footer: {
                    Text("检查间隔至少 \(limits.minIntervalSec) 秒。超时可设为 \(limits.minTimeoutSec) 至 \(limits.maxTimeoutSec) 秒。")
                }
            }
            .disabled(working)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.disabled(working)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(working ? "保存中" : "保存") { save() }.disabled(working)
                        .accessibilityIdentifier("serviceMonitor.save")
                }
            }
            .interactiveDismissDisabled(working)
            .alert("无法保存监控", isPresented: Binding(
                get: { error != nil }, set: { if !$0 { error = nil } }
            )) {
                Button("好", role: .cancel) {}
            } message: {
                Text(error ?? "")
            }
        }
    }

    private func save() {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let address = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !address.isEmpty else {
            error = "请输入名称和探测目标。"
            return
        }
        if type == .icmp, nodeID == 0 {
            error = "请选择执行 ICMP 探测的节点。"
            return
        }
        guard let delay = Int(interval), delay >= limits.minIntervalSec else {
            error = "检查间隔须至少为 \(limits.minIntervalSec) 秒。"
            return
        }
        guard let deadline = Int(timeout), (limits.minTimeoutSec...limits.maxTimeoutSec).contains(deadline) else {
            error = "超时须为 \(limits.minTimeoutSec) 至 \(limits.maxTimeoutSec) 秒。"
            return
        }
        let input = ServiceMonitorInput(
            id: monitor?.id, name: title, type: type, target: address, intervalSec: delay,
            timeoutSec: deadline, nodeId: nodeID, enabled: enabled ? 1 : 0
        )
        working = true
        error = nil
        Task {
            defer { working = false }
            do {
                try await session.api.saveServiceMonitor(input)
                await onSaved()
                dismiss()
            } catch {
                self.error = store.message(for: error, session: session)
            }
        }
    }
}
