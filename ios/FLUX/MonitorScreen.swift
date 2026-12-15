import Observation
import SwiftUI

struct MonitorTab: View {
    @Environment(SessionStore.self) private var store
    let session: PanelSession
    let active: Bool

    @State private var model = MonitorModel()
    @State private var revision = 0
    @State private var section = Section.nodes

    private enum Section: String, CaseIterable, Identifiable {
        case nodes = "节点"
        case tunnels = "隧道"
        case services = "服务"

        var id: Self { self }
    }

    private struct Subscription: Equatable {
        let active: Bool
        let revision: Int
    }

    var body: some View {
        NavigationStack {
            Group {
                switch model.hasAccess ? section : .nodes {
                case .nodes:
                    MonitorScreen(session: session, model: model) { revision += 1 }
                case .tunnels:
                    TunnelMonitorsScreen(session: session)
                case .services:
                    ServiceMonitorsScreen(session: session, nodes: model.nodes ?? [])
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if model.hasAccess {
                    ToolbarItem(placement: .principal) {
                        Picker("监控类型", selection: $section) {
                            ForEach(Section.allCases) { item in Text(item.rawValue).tag(item) }
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 240)
                        .accessibilityIdentifier("monitor.section")
                    }
                }
            }
        }
        .task(id: Subscription(active: active, revision: revision)) {
            if active { await model.run(session: session, store: store) }
        }
    }
}

@MainActor
@Observable
private final class MonitorModel {
    enum Phase {
        case connecting, live, reconnecting, denied(String), failed(String)
    }

    var phase = Phase.connecting
    private(set) var hasAccess = false
    private(set) var nodes: [MonitorNode]?
    private(set) var metrics: [Int64: NodeMetrics] = [:]
    private(set) var lastReported: [Int64: Date] = [:]

    func run(session: PanelSession, store: SessionStore) async {
        while !Task.isCancelled {
            phase = .connecting

            do {
                let access = try await session.api.monitorAccess()
                try Task.checkCancellation()

                guard access.allowed else {
                    hasAccess = false
                    nodes = nil
                    metrics = [:]
                    lastReported = [:]
                    phase = .denied(access.reason ?? "请联系面板管理员开通监控权限。")
                    return
                }

                hasAccess = true
                let current = try await session.api.nodes()
                try Task.checkCancellation()
                nodes = current
                let known = Set(current.map(\.id))
                metrics = metrics.filter { known.contains($0.key) }
                lastReported = lastReported.filter { known.contains($0.key) }

                try await session.api.watchMonitor(opened: { self.phase = .live }, receive: apply)
            } catch {
                guard let message = store.message(for: error, session: session) else { return }

                if nodes == nil {
                    phase = .failed(message)
                    return
                }

                phase = .reconnecting
                do { try await Task.sleep(for: .seconds(4)) }
                catch { return }
            }
        }
    }

    private func apply(_ event: MonitorEvent) {
        switch event {
        case .status(let id, let status):
            updateStatus(id, status)
        case .metric(let id, let value):
            guard updateStatus(id, 1) else { return }
            metrics[id] = value
            lastReported[id] = .now
        case .deleted(let id):
            nodes?.removeAll { $0.id == id }
            metrics[id] = nil
            lastReported[id] = nil
        case .upgradeProgress, .ignored:
            break
        }
    }

    @discardableResult
    private func updateStatus(_ id: Int64, _ status: Int) -> Bool {
        guard let index = nodes?.firstIndex(where: { $0.id == id }) else { return false }
        nodes?[index].status = status
        return true
    }
}

private struct MonitorScreen: View {
    @Environment(\.native) private var palette
    @AppStorage("flux.monitor.nodeCards") private var cards = false
    let session: PanelSession
    let model: MonitorModel
    let reload: () -> Void

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: NativeDesign.gap) {
                switch model.phase {
                case .denied(let reason):
                    NativeEmptyState(title: "暂无监控权限", systemImage: "lock", message: reason)
                case .failed(let message):
                    RetryPanel(message: message, retry: reload)
                default:
                    if let nodes = model.nodes {
                        summary(nodes)

                        if nodes.isEmpty {
                            NativeEmptyState(
                                title: "暂无节点",
                                systemImage: "server.rack",
                                message: "面板中的节点会显示在这里。"
                            )
                        } else {
                            nodeList(nodes)
                        }
                    } else {
                        NativeLoading(title: "正在读取节点", minHeight: 260)
                    }
                }
            }
            .padding(NativeDesign.page)
            .frame(maxWidth: 580)
            .frame(maxWidth: .infinity)
        }
        .background { NativeBackground() }
        .navigationTitle("运行监控")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("刷新节点", systemImage: "arrow.clockwise", action: reload)
                    Toggle("卡片视图", systemImage: "rectangle.grid.1x2", isOn: $cards)
                } label: {
                    Label("节点监控操作", systemImage: "ellipsis")
                }
            }
        }
        .navigationDestination(for: Int64.self) { id in
            NodeDetail(id: id, session: session, model: model)
        }
        .accessibilityIdentifier("monitor")
    }

    private var connection: (title: String, color: Color, live: Bool) {
        switch model.phase {
        case .live: ("实时连接", NativeDesign.positive, true)
        case .reconnecting: ("正在重连", NativeDesign.caution, false)
        default: ("正在连接", NativeDesign.slate, false)
        }
    }

    private func summary(_ nodes: [MonitorNode]) -> some View {
        let online = nodes.count(where: \.isOnline)
        let metrics = nodes.filter(\.isOnline).compactMap { model.metrics[$0.id] }
        let down = metrics.reduce(0) { $0 + ($1.netInSpeed ?? 0) }
        let up = metrics.reduce(0) { $0 + ($1.netOutSpeed ?? 0) }

        return NativePanel(radius: NativeDesign.heroRadius) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("在线节点")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.secondary)

                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(online.formatted())
                                .font(.display(48, weight: .semibold))
                                .foregroundStyle(palette.ink)
                                .contentTransition(.numericText())
                            Text("/ \(nodes.count)")
                                .font(.display(22, weight: .medium))
                                .foregroundStyle(palette.secondary)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(online) 台在线，共 \(nodes.count) 台")

                        NativeStatusBadge(title: connection.title, color: connection.color, pulsing: connection.live)
                            .accessibilityIdentifier("monitor.connection")
                    }
                    Spacer(minLength: 0)
                    NativeRing(
                        progress: nodes.isEmpty ? 0 : Double(online) / Double(nodes.count),
                        lineWidth: 10,
                        colors: [NativeDesign.teal, NativeDesign.positive, NativeDesign.positive]
                    ) {
                        Image(systemName: "server.rack")
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(NativeDesign.positive)
                    }
                    .frame(width: 92, height: 92)
                    .accessibilityHidden(true)
                }

                if !metrics.isEmpty {
                    HStack(spacing: 8) {
                        rate("下行", down, systemImage: "arrow.down", tint: NativeDesign.info)
                        rate("上行", up, systemImage: "arrow.up", tint: palette.ember)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("总带宽 \(Traffic(down + up))/s")
                }
            }
        }
    }

    private func rate(_ title: String, _ bytes: Double, systemImage: String, tint: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(tint.gradient, in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption2.weight(.medium)).foregroundStyle(palette.secondary)
                Text("\(Traffic(bytes).description)/s")
                    .font(.system(.subheadline, design: .rounded).weight(.semibold).monospacedDigit())
                    .foregroundStyle(palette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .contentTransition(.numericText())
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(palette.well.opacity(0.55), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder
    private func nodeList(_ nodes: [MonitorNode]) -> some View {
        if cards {
            LazyVStack(spacing: NativeDesign.gap) {
                ForEach(nodes) { node in
                    NativePanel(radius: NativeDesign.tileRadius, padding: 0) { nodeLink(node) }
                }
            }
        } else {
            NativePanel(padding: 0) {
                LazyVStack(spacing: 0) {
                    ForEach(nodes) { node in
                        nodeLink(node)
                        if node.id != nodes.last?.id { NativeDivider(inset: 66) }
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func nodeLink(_ node: MonitorNode) -> some View {
        let metric = node.isOnline ? model.metrics[node.id] : nil

        return NavigationLink(value: node.id) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 13) {
                    NativeIconBadge(
                        systemImage: "server.rack",
                        tint: node.isOnline ? NativeDesign.positive : NativeDesign.slate,
                        size: 34,
                        style: .soft
                    )
                    VStack(alignment: .leading, spacing: 3) {
                        Text(node.name).font(.body.weight(.medium)).foregroundStyle(palette.ink).lineLimit(1)
                        if let metric {
                            let cpu = metric.cpuUsage.formatted(.number.precision(.fractionLength(0)))
                            let memory = metric.memoryUsage.formatted(.number.precision(.fractionLength(0)))
                            Text("CPU \(cpu)% · 内存 \(memory)%")
                                .font(.caption.monospacedDigit()).foregroundStyle(palette.secondary)
                        } else if !node.isOnline {
                            Text("节点离线").font(.caption).foregroundStyle(palette.secondary)
                        }
                    }
                    Spacer(minLength: 8)
                    NativeStatusBadge(
                        title: node.isOnline ? "在线" : "离线",
                        color: node.isOnline ? NativeDesign.positive : NativeDesign.slate
                    )
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                        .foregroundStyle(palette.tertiary).accessibilityHidden(true)
                }
                if cards, let metric {
                    HStack(spacing: 12) {
                        miniMeter("CPU", metric.cpuUsage)
                        miniMeter("内存", metric.memoryUsage)
                        miniMeter("磁盘", metric.diskUsage)
                    }
                    .padding(.leading, 47)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, cards ? 14 : 9)
            .frame(minHeight: NativeDesign.detailRowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier("node.\(node.id)")
    }

    private func miniMeter(_ title: String, _ percent: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer(minLength: 2)
                Text("\(percent.formatted(.number.precision(.fractionLength(0))))%").monospacedDigit()
            }
            .font(.caption2.weight(.medium))
            .foregroundStyle(palette.secondary)
            NativeMeter(value: percent / 100, height: 4)
        }
    }
}

private struct NodeDetail: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.native) private var palette
    let id: Int64
    let session: PanelSession
    let model: MonitorModel

    @State private var history: NodeMetrics?
    @State private var error: String?

    var body: some View {
        let node = model.nodes?.first(where: { $0.id == id })

        ScrollView {
            VStack(alignment: .leading, spacing: NativeDesign.gap) {
                if let node {
                    NativePanel(radius: NativeDesign.heroRadius) {
                        HStack(spacing: 14) {
                            NativeIconBadge(
                                systemImage: "server.rack",
                                tint: node.isOnline ? NativeDesign.positive : NativeDesign.slate,
                                size: 50
                            )
                            VStack(alignment: .leading, spacing: 5) {
                                Text(node.name).font(.title3.bold()).foregroundStyle(palette.ink).lineLimit(2)
                                HStack(spacing: 8) {
                                    NativeStatusBadge(
                                        title: node.isOnline ? "在线" : "离线",
                                        color: node.isOnline ? NativeDesign.positive : NativeDesign.slate,
                                        pulsing: node.isOnline
                                    )
                                    if let version = node.version, !version.isEmpty {
                                        Text("v\(version)")
                                            .font(.caption.weight(.semibold).monospacedDigit())
                                            .foregroundStyle(palette.secondary)
                                            .padding(.horizontal, 8).padding(.vertical, 4)
                                            .background(palette.well.opacity(0.8), in: Capsule())
                                            .accessibilityLabel("代理版本 \(version)")
                                    }
                                }
                            }
                            Spacer(minLength: 0)
                        }
                    }

                    if let metrics = model.metrics[id] ?? history {
                        resources(metrics)
                    } else if let error {
                        NativeMessage(text: error)
                    } else {
                        NativeEmptyState(
                            title: "暂无节点指标",
                            systemImage: "waveform.path",
                            message: node.isOnline ? "等待节点上报 CPU、内存和网络数据。" : "节点上线后会继续接收指标。"
                        )
                    }
                    NodeHistoryPanel(session: session, id: id)
                    NativePanel(padding: 0) {
                        NavigationLink {
                            ServiceMonitorsScreen(session: session, nodes: model.nodes ?? [], nodeID: id)
                        } label: {
                            NativeRowLabel(title: "此节点的服务监控", systemImage: "heart.text.square.fill", tint: NativeDesign.rose)
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    NativeEmptyState(title: "节点不可用", systemImage: "server.rack", message: "请返回监控列表查看当前节点。")
                }
            }
            .padding(NativeDesign.page)
        }
        .background { NativeBackground() }
        .navigationTitle(node?.name ?? "节点")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: id) {
            guard model.metrics[id] == nil else { return }
            do {
                let latest = try await session.api.nodeMetrics(id)
                try Task.checkCancellation()
                history = latest
            } catch {
                self.error = store.message(for: error, session: session)
            }
        }
    }

    private func resources(_ metrics: NodeMetrics) -> some View {
        NativePanel {
            VStack(alignment: .leading, spacing: 16) {
                NativeCardHeader(title: "资源用量", systemImage: "cpu", tint: NativeDesign.info) {
                    Group {
                        if let date = model.lastReported[id] {
                            Text("上报于 \(date.formatted(.dateTime.hour().minute().second()))")
                        } else {
                            Text("最近一次记录")
                        }
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(palette.secondary)
                }

                meter("CPU", value: metrics.cpuUsage)
                meter("内存", value: metrics.memoryUsage)
                meter("磁盘", value: metrics.diskUsage)

                if let down = metrics.netInSpeed, let up = metrics.netOutSpeed {
                    HStack(spacing: 8) {
                        stat("下行速率", "\(Traffic(down).description)/s", systemImage: "arrow.down", tint: NativeDesign.info)
                        stat("上行速率", "\(Traffic(up).description)/s", systemImage: "arrow.up", tint: palette.ember)
                    }
                }

                if let tcp = metrics.tcpConns, let udp = metrics.udpConns {
                    HStack(spacing: 8) {
                        stat("活跃连接", "\(tcp + udp)", systemImage: "link", tint: NativeDesign.violet)
                        stat("TCP / UDP", "\(tcp) / \(udp)", systemImage: "network", tint: NativeDesign.teal)
                    }
                }
            }
            .foregroundStyle(palette.ink)
        }
    }

    private func stat(_ title: String, _ value: String, systemImage: String, tint: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(tint.gradient, in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption2.weight(.medium)).foregroundStyle(palette.secondary)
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

    private func meter(_ label: String, value: Double) -> some View {
        let display = "\(value.formatted(.number.precision(.fractionLength(1))))%"

        return VStack(spacing: 7) {
            HStack {
                Text(label).font(.subheadline.weight(.medium))
                Spacer()
                Text(display)
                    .font(.system(.subheadline, design: .rounded).weight(.semibold).monospacedDigit())
                    .foregroundStyle(NativeDesign.level(value / 100))
                    .contentTransition(.numericText())
            }
            NativeMeter(value: value / 100, height: 8)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(display)
        .accessibilityIdentifier("node.metric.\(label)")
    }
}
