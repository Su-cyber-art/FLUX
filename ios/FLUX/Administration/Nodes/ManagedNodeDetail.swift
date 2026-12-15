import SwiftUI

struct ManagedNodeDetail: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.native) private var palette

    let session: PanelSession
    let id: Int64
    let model: ManagedNodesModel

    @State private var notice: String?
    @State private var working = false
    @State private var sheet: Sheet?
    @State private var pending: Confirmation?

    private enum Sheet: Identifiable {
        case edit(ManagedNode)
        case install(ManagedNode)
        case upgrade(ManagedNode)
        case remove(ManagedNode)

        var id: String {
            switch self {
            case .edit: "edit"
            case .install: "install"
            case .upgrade: "upgrade"
            case .remove: "remove"
            }
        }
    }

    private enum Confirmation {
        case rollback, clearNftables

        var title: String { self == .rollback ? "回退 Agent" : "清除 nftables 转发" }
        var message: String {
            switch self {
            case .rollback: "节点将切换到之前保存的 Agent 版本，并重新启动。"
            case .clearNftables: "此操作会清理面板在节点上下发的 nftables 转发规则。需要恢复时可重新下发。"
            }
        }
    }

    private var node: ManagedNode? { model.nodes?.first { $0.id == id } }

    var body: some View {
        NavigationStack {
            ManagementForm(title: node?.name ?? "节点详情") {
                if let notice { FormNotice(text: notice) }
                if working { Section { NativeLoading(title: "正在处理节点", minHeight: 72) } }
                if let node {
                    Section { header(node) }
                    if node.deleteState != 0 { FormNotice(text: removalStatus(node.deleteState)) }
                    if !node.remote { localActions(node) }
                    information(node)
                    renewal(node)
                    if node.remote {
                        RemoteNodeUsageSection(usage: model.usage[id])
                    } else if let metrics = model.metrics[id] {
                        liveMetrics(metrics)
                    }
                    Section {
                        Button("删除节点", systemImage: "trash", role: .destructive) { sheet = .remove(node) }
                            .disabled(working)
                    }
                } else {
                    Text("该节点已从当前列表移除。").foregroundStyle(.secondary)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }.disabled(working)
                }
            }
        }
        .interactiveDismissDisabled(working)
        .sheet(item: $sheet, onDismiss: {
            if node == nil { dismiss() }
        }) { sheet in
            sheetContent(sheet)
        }
        .confirmationDialog(
            pending?.title ?? "确认操作",
            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
            titleVisibility: .visible, presenting: pending
        ) { action in
            Button("确认", role: .destructive) {
                switch action {
                case .rollback:
                    perform {
                        let message = try await session.api.rollbackNode(id)
                        return message.isEmpty ? "节点已接受回退请求。" : message
                    }
                case .clearNftables:
                    doNftables(.clear)
                }
            }
            Button("取消", role: .cancel) {}
        } message: { action in
            Text(action.message)
        }
    }

    private func localActions(_ node: ManagedNode) -> some View {
        Section("节点操作") {
            Button("编辑节点", systemImage: "pencil") { sheet = .edit(node) }
                .accessibilityIdentifier("node.edit")
            if node.forwardMode == .nftables {
                Button(NodeNftablesAction.test.title, systemImage: "point.2.filled.connected.trianglepath") {
                    doNftables(.test)
                }
                Button(NodeNftablesAction.reconcile.title, systemImage: "arrow.clockwise") { doNftables(.reconcile) }
                    .disabled(node.deleteState != 0)
                Button(NodeNftablesAction.clear.title, systemImage: "trash", role: .destructive) { pending = .clearNftables }
            } else {
                Button("安装命令", systemImage: "terminal") { sheet = .install(node) }
                Button("升级 Agent", systemImage: "arrow.up.circle") { sheet = .upgrade(node) }
                    .disabled(!node.canUpgrade)
                Button("回退 Agent", systemImage: "arrow.uturn.backward.circle") { pending = .rollback }
                    .disabled(!node.canUpgrade)
            }
        }
        .disabled(working)
    }

    private func status(_ node: ManagedNode) -> (title: String, color: Color) {
        if node.deleteState > 0 { return ("待清理", NativeDesign.caution) }
        return node.online ? ("在线", NativeDesign.positive) : ("离线", NativeDesign.slate)
    }

    private func header(_ node: ManagedNode) -> some View {
        let state = status(node)

        return HStack(spacing: 14) {
            NativeIconBadge(
                systemImage: "server.rack",
                tint: state.color,
                size: 50,
                style: node.online && node.deleteState == 0 ? .solid : .soft
            )
            VStack(alignment: .leading, spacing: 5) {
                Text(node.name).font(.title3.bold()).foregroundStyle(palette.ink).lineLimit(2)
                HStack(spacing: 8) {
                    NativeStatusBadge(title: state.title, color: state.color, pulsing: node.online && node.deleteState == 0)
                    if let version = node.version, !version.isEmpty {
                        Text("v\(version)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(palette.secondary)
                            .lineLimit(1)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(palette.well.opacity(0.8), in: Capsule())
                            .accessibilityLabel("版本 \(version)")
                    }
                }
                Text(node.serverIp).font(.caption.monospaced()).foregroundStyle(palette.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private func information(_ node: ManagedNode) -> some View {
        Section("节点资料") {
            LabeledContent("连接状态") {
                NativeStatusBadge(
                    title: node.online ? "在线" : "离线",
                    color: node.online ? NativeDesign.positive : NativeDesign.slate
                )
            }
            LabeledContent("节点来源", value: node.remote ? "远程共享" : node.forwardMode.title)
            if let version = node.version, !version.isEmpty {
                LabeledContent("版本") { Text(version).monospacedDigit() }
            }
            LabeledContent("主地址") { Text(node.serverIp).monospaced().textSelection(.enabled) }
            if let ipv4 = node.serverIpV4, !ipv4.isEmpty, ipv4 != node.serverIp {
                LabeledContent("IPv4") { Text(ipv4).monospaced().textSelection(.enabled) }
            }
            if let ipv6 = node.serverIpV6, !ipv6.isEmpty, ipv6 != node.serverIp {
                LabeledContent("IPv6") { Text(ipv6).monospaced().textSelection(.enabled) }
            }
            if let extra = node.extraIPs, !extra.isEmpty {
                LabeledContent("附加地址") {
                    Text(extra.replacingOccurrences(of: ",", with: "\n")).monospaced().textSelection(.enabled)
                }
            }
            LabeledContent("可用端口") { Text(node.port).monospacedDigit() }
            if node.remote {
                if let peer = node.remoteUrl, !peer.isEmpty {
                    LabeledContent("远程面板") { Text(peer).textSelection(.enabled) }
                }
                if let error = node.syncError { NativeMessage(text: error) }
            } else {
                LabeledContent("TCP 监听", value: node.tcpListenAddr)
                LabeledContent("UDP 监听", value: node.udpListenAddr)
                if let interface = node.interfaceName, !interface.isEmpty {
                    LabeledContent("网络接口", value: interface)
                }
                if let ssh = node.sshConfig {
                    LabeledContent("SSH", value: "\(ssh.username) · \(ssh.host):\(ssh.port)")
                    LabeledContent("认证", value: ssh.authType.title)
                    LabeledContent("提权", value: ssh.sudoMode.title)
                } else if node.forwardMode == .agent {
                    let protocols = [(node.http, "HTTP"), (node.tls, "TLS"), (node.socks, "SOCKS")].filter { $0.0 == 1 }
                    LabeledContent("已启用的协议", value: protocols.isEmpty ? "无" : protocols.map(\.1).joined(separator: "、"))
                }
            }
            if let remark = node.remark, !remark.isEmpty {
                LabeledContent("备注") { Text(remark).textSelection(.enabled) }
            }
        }
    }

    @ViewBuilder
    private func renewal(_ node: ManagedNode) -> some View {
        if let cycle = node.cycle, let anchor = node.renewalAnchor, let due = node.nextRenewal(at: .now) {
            Section("续费") {
                LabeledContent("周期", value: cycle.title)
                LabeledContent("基准时间", value: anchor.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("下次续费", value: due.formatted(date: .abbreviated, time: .shortened))
                if node.expiryReminderDismissed == 0, due.timeIntervalSinceNow <= 7 * 86_400 {
                    Button("隐藏续费提醒", systemImage: "bell.slash") {
                        perform {
                            try await session.api.dismissNodeRenewal(id)
                            return "续费提醒已隐藏。"
                        }
                    }
                    .disabled(working)
                }
            }
        }
    }

    private func liveMetrics(_ metrics: NodeMetrics) -> some View {
        Section("实时用量") {
            meterRow("CPU", metrics.cpuUsage)
            meterRow("内存", metrics.memoryUsage)
            meterRow("磁盘", metrics.diskUsage)
            if let input = metrics.netInSpeed { LabeledContent("下载", value: "\(Traffic(input))/s") }
            if let output = metrics.netOutSpeed { LabeledContent("上传", value: "\(Traffic(output))/s") }
            if let input = metrics.downloadBytes { LabeledContent("累计下载", value: Traffic(Double(input)).description) }
            if let output = metrics.uploadBytes { LabeledContent("累计上传", value: Traffic(Double(output)).description) }
            if let tcp = metrics.tcpConns { LabeledContent("TCP 连接", value: tcp.formatted()) }
            if let udp = metrics.udpConns { LabeledContent("UDP 连接", value: udp.formatted()) }
            if let load = metrics.load1 { LabeledContent("1 分钟负载", value: load.formatted()) }
            if let uptime = metrics.uptime {
                LabeledContent("运行时长", value: Duration.seconds(uptime).formatted(
                    .units(allowed: [.days, .hours, .minutes], width: .abbreviated)
                ))
            }
        }
    }

    @ViewBuilder
    private func sheetContent(_ sheet: Sheet) -> some View {
        switch sheet {
        case .edit(let node):
            NodeEditor(session: session, node: node) {
                notice = "节点已保存。"
                await refresh()
            } onFailed: { await refresh() }
        case .install(let node):
            NodeInstallSheet(session: session, node: node)
        case .upgrade(let node):
            NodeUpgradeSheet(
                session: session, nodes: [node], progress: { model.progress[$0] },
                clearProgress: { model.clearProgress([id]) }
            ) { await refresh() }
        case .remove(let node):
            NodeRemovalSheet(session: session, nodes: [node]) {
                await refresh()
                return model.nodes
            }
        }
    }

    private func doNftables(_ action: NodeNftablesAction) {
        perform {
            try await session.api.nftables(action, node: id)
            switch action {
            case .test: return "SSH 连接测试通过。"
            case .reconcile: return "nftables 转发已重新下发。"
            case .clear: return "面板下发的 nftables 转发已清理。"
            }
        }
    }

    private func perform(_ operation: @escaping () async throws -> String) {
        guard !working else { return }
        working = true
        notice = nil
        Task {
            defer { working = false }
            do {
                notice = try await operation()
                await refresh()
            } catch {
                notice = store.message(for: error, session: session)
                await refresh()
            }
        }
    }

    private func refresh() async {
        await model.load(session: session, store: store)
        if let error = model.issue {
            notice = [notice, "节点暂未刷新。\n\(error)"].compactMap { $0 }.joined(separator: "\n")
        }
    }

    private func percent(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(1))))%"
    }

    private func meterRow(_ title: String, _ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            LabeledContent(title) {
                Text(percent(value))
                    .font(.system(.body, design: .rounded).weight(.semibold).monospacedDigit())
                    .foregroundStyle(NativeDesign.level(value / 100))
                    .contentTransition(.numericText())
            }
            NativeMeter(value: value / 100, height: 5)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 4)
    }

    private func removalStatus(_ state: Int) -> String {
        switch state {
        case 1: "等待节点确认清理。"
        case 2: "节点已确认清理，可重试删除。"
        case 3: "已请求强制移除，可继续清理面板记录。"
        default: "节点正在清理。"
        }
    }
}
