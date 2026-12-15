import Observation
import SwiftUI
import UIKit

@MainActor
@Observable
private final class PanelSharingModel {
    var shares: [PanelShare]?
    var nodes: [ManagedNode]?
    var remote: [RemoteNodeUsage]?
    var shareError: String?
    var nodesError: String?
    var remoteError: String?
    var notice: String?
    private var sharesRevision = 0
    private var remoteRevision = 0

    func loadShares(session: PanelSession, store: SessionStore) async {
        sharesRevision += 1
        let request = sharesRevision
        do {
            let records = try await session.api.panelShares()
            try Task.checkCancellation()
            guard request == sharesRevision, store.session == session else { return }
            shares = records
            shareError = nil
        } catch {
            if request == sharesRevision { shareError = store.message(for: error, session: session) }
        }
    }

    func loadNodes(session: PanelSession, store: SessionStore) async {
        do {
            let records = try await session.api.managedNodes()
            try Task.checkCancellation()
            guard store.session == session else { return }
            nodes = records.filter { !$0.remote }
            nodesError = nil
        } catch {
            nodesError = store.message(for: error, session: session)
        }
    }

    func loadRemote(session: PanelSession, store: SessionStore) async {
        remoteRevision += 1
        let request = remoteRevision
        do {
            let records = try await session.api.remoteNodeUsage()
            try Task.checkCancellation()
            guard request == remoteRevision, store.session == session else { return }
            remote = records
            remoteError = nil
        } catch {
            if request == remoteRevision { remoteError = store.message(for: error, session: session) }
        }
    }
}

struct PanelSharingScreen: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.native) private var palette

    let session: PanelSession

    @State private var model = PanelSharingModel()
    @State private var view = Display.shared
    @State private var presenting = false

    private enum Display: String, CaseIterable, Identifiable {
        case shared = "本地共享"
        case remote = "远程节点"

        var id: Self { self }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NativeDesign.gap) {
                Picker("面板共享", selection: $view) {
                    ForEach(Display.allCases) { mode in Text(mode.rawValue).tag(mode) }
                }
                .pickerStyle(.segmented)
                if let notice = model.notice { NativeCallout(text: notice) }
                switch view {
                case .shared: shares
                case .remote: remote
                }
            }
            .padding(NativeDesign.page)
        }
        .background { NativeBackground() }
        .navigationTitle("面板共享")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(view == .shared ? "新增共享" : "导入远程节点", systemImage: "plus") { presenting = true }
                    .disabled(view == .shared && (model.nodes?.isEmpty != false))
                    .accessibilityIdentifier("panelSharing.add")
            }
        }
        .task(id: view) { await refresh(view) }
        .refreshable { await refresh(view) }
        .sheet(isPresented: $presenting) {
            switch view {
            case .shared:
                if let nodes = model.nodes {
                    PanelShareEditor(session: session, share: nil, nodes: nodes) {
                        model.notice = "共享已创建。"
                        await model.loadShares(session: session, store: store)
                    }
                }
            case .remote:
                RemoteNodeImportSheet(session: session) {
                    model.notice = "远程节点已导入。"
                    await model.loadRemote(session: session, store: store)
                }
            }
        }
    }

    @ViewBuilder
    private var shares: some View {
        if let issue = model.nodesError {
            NativeCallout(text: "本地节点暂未更新。\n\(issue)", tone: .warning)
        }
        if let shares = model.shares {
            if let issue = model.shareError { NativeCallout(text: issue, tone: .warning) }
            if shares.isEmpty {
                NativeEmptyState(
                    title: "暂无共享", systemImage: "point.3.connected.trianglepath.dotted",
                    message: model.nodes?.isEmpty == true ? "先在节点管理添加本地节点。" : "新增共享后可复制令牌给其他面板。"
                )
            } else {
                NativePanel(padding: 0) {
                    LazyVStack(spacing: 0) {
                        ForEach(shares) { share in
                            NavigationLink {
                                PanelShareDetail(session: session, id: share.id, model: model)
                            } label: {
                                row(
                                    share.name,
                                    detail: "\(Traffic(Double(share.currentFlow))) / \(share.limitText)",
                                    status: share.status,
                                    statusColor: shareColor(share.status),
                                    systemImage: "point.3.connected.trianglepath.dotted",
                                    tint: NativeDesign.teal,
                                    active: share.status == "可用",
                                    usage: share.maxBandwidth > 0
                                        ? Double(share.currentFlow) / Double(share.maxBandwidth) : nil
                                )
                            }
                            .buttonStyle(.pressable)
                            .accessibilityIdentifier("panelSharing.record.\(share.id)")
                            if share.id != shares.last?.id { NativeDivider(inset: 66) }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        } else if let issue = model.shareError {
            RetryPanel(message: issue) { Task { await refresh(.shared) } }
        } else {
            NativeLoading(title: "正在读取共享", minHeight: 150)
        }
    }

    @ViewBuilder
    private var remote: some View {
        if let items = model.remote {
            if let issue = model.remoteError { NativeCallout(text: issue, tone: .warning) }
            if items.isEmpty {
                NativeEmptyState(
                    title: "暂无远程节点", systemImage: "server.rack",
                    message: "使用其他面板的地址和共享令牌导入节点。"
                )
            } else {
                NativePanel(padding: 0) {
                    LazyVStack(spacing: 0) {
                        ForEach(items) { usage in
                            NavigationLink {
                                ManagementForm(title: usage.nodeName) {
                                    if !usage.remoteUrl.isEmpty {
                                        Section("远程面板") { Text(usage.remoteUrl).textSelection(.enabled) }
                                    }
                                    RemoteNodeUsageSection(usage: usage)
                                }
                            } label: {
                                row(usage.nodeName, detail: "端口 \(usage.usedPorts.count) / \(usage.portCount)",
                                    status: usage.syncError == nil ? nil : "同步失败",
                                    statusColor: NativeDesign.critical,
                                    systemImage: "server.rack",
                                    tint: usage.syncError == nil ? NativeDesign.info : NativeDesign.critical,
                                    active: usage.syncError == nil,
                                    usage: usage.portCount > 0
                                        ? Double(usage.usedPorts.count) / Double(usage.portCount) : nil)
                            }
                            .buttonStyle(.pressable)
                            if usage.id != items.last?.id { NativeDivider(inset: 66) }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        } else if let issue = model.remoteError {
            RetryPanel(message: issue) { Task { await refresh(.remote) } }
        } else {
            NativeLoading(title: "正在读取远程用量", minHeight: 150)
        }
    }

    private func shareColor(_ status: String) -> Color {
        switch status {
        case "可用": NativeDesign.positive
        case "已过期": NativeDesign.critical
        case "已达流量上限": NativeDesign.caution
        default: NativeDesign.slate
        }
    }

    private func row(
        _ title: String, detail: String, status: String?, statusColor: Color,
        systemImage: String, tint: Color, active: Bool, usage: Double?
    ) -> some View {
        HStack(spacing: 13) {
            NativeIconBadge(systemImage: systemImage, tint: active ? tint : NativeDesign.slate, size: 34, style: .soft)
                        .saturation((active) ? 1 : 0.15)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.body.weight(.medium)).foregroundStyle(palette.ink).lineLimit(1)
                Text(detail).font(.caption.monospacedDigit()).foregroundStyle(palette.secondary)
                if let usage {
                    NativeMeter(value: usage, height: 4)
                        .frame(maxWidth: 180)
                        .accessibilityHidden(true)
                }
            }
            Spacer(minLength: 8)
            if let status { NativeStatusBadge(title: status, color: statusColor) }
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                .foregroundStyle(palette.tertiary).accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: NativeDesign.detailRowHeight)
        .contentShape(Rectangle())
    }

    private func refresh(_ view: Display) async {
        switch view {
        case .shared:
            async let nodes: Void = model.loadNodes(session: session, store: store)
            await model.loadShares(session: session, store: store)
            await nodes
        case .remote:
            await model.loadRemote(session: session, store: store)
        }
    }
}

private struct PanelShareDetail: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let session: PanelSession
    let id: Int64
    let model: PanelSharingModel

    @State private var editing: PanelShare?
    @State private var showingToken = false
    @State private var working = false
    @State private var issue: String?
    @State private var actionMessage: String?
    @State private var pending: Action?
    @State private var copies = 0

    private enum Action {
        case reset, remove
        var title: String { self == .reset ? "重置共享流量" : "删除共享" }
        var message: String {
            switch self {
            case .reset: "确认后，共享的累计流量将从零开始计算。"
            case .remove: "删除会撤销令牌，并清理使用该共享的远程转发资源。"
            }
        }
    }

    private var share: PanelShare? { model.shares?.first { $0.id == id } }

    var body: some View {
        ManagementForm(title: share?.name ?? "共享详情") {
            if let issue { FormNotice(text: issue) }
            if let share {
                Section("令牌") {
                    Button(showingToken ? "隐藏令牌" : "显示令牌",
                           systemImage: showingToken ? "eye.slash" : "eye") { showingToken.toggle() }
                    if showingToken {
                        Text(share.token).font(.footnote.monospaced()).textSelection(.enabled).privacySensitive()
                    }
                    Button("复制令牌", systemImage: "doc.on.doc") {
                        UIPasteboard.general.string = share.token
                        issue = "共享令牌已复制。"
                        copies += 1
                    }
                    .sensoryFeedback(.success, trigger: copies)
                }
                data(share)
                ports(share)
                Section {
                    Button("重置共享流量", systemImage: "arrow.counterclockwise") { pending = .reset }
                    Button("删除共享", systemImage: "trash", role: .destructive) { pending = .remove }
                    if let actionMessage { NativeMessage(text: actionMessage) }
                }
                .disabled(working)
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("编辑共享", systemImage: "pencil") { editing = share }.disabled(working || share == nil)
                    .accessibilityIdentifier("panelSharing.edit")
            }
        }
        .sheet(item: $editing) { share in
            PanelShareEditor(session: session, share: share, nodes: model.nodes ?? []) {
                issue = "共享已保存。"
                await model.loadShares(session: session, store: store)
                if let error = model.shareError { issue = "面板已保存共享。\n\(error)" }
            }
        }
        .confirmationDialog(
            pending?.title ?? "确认操作",
            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
            titleVisibility: .visible, presenting: pending
        ) { action in
            Button("确认", role: .destructive) { perform(action) }
            Button("取消", role: .cancel) {}
        } message: { action in
            Text(action.message)
        }
    }

    private func data(_ share: PanelShare) -> some View {
        Section("共享配置") {
            let owner = model.nodes?.first { $0.id == share.nodeId }?.name ?? "节点 \(share.nodeId)"
            LabeledContent("本地节点", value: owner)
            LabeledContent("状态") {
                NativeStatusBadge(title: share.status, color: statusColor(share.status))
            }
            LabeledContent("累计流量") { Text(Traffic(Double(share.currentFlow)).description).monospacedDigit() }
            LabeledContent("流量上限") { Text(share.limitText).monospacedDigit() }
            if share.maxBandwidth > 0 {
                NativeMeter(value: Double(share.currentFlow) / Double(share.maxBandwidth), height: 5)
                    .padding(.vertical, 4)
                    .accessibilityHidden(true)
            }
            LabeledContent("端口范围") { Text("\(share.portRangeStart)–\(share.portRangeEnd)").monospacedDigit() }
            LabeledContent("有效期", value: share.expires?.formatted(date: .abbreviated, time: .shortened) ?? "永久")
            LabeledContent("允许来源域名", value: share.allowedDomains.isEmpty ? "不限" : share.allowedDomains)
            LabeledContent("允许来源 IP", value: share.allowedIps.isEmpty ? "不限" : share.allowedIps)
        }
    }

    private func ports(_ share: PanelShare) -> some View {
        Section("使用中的端口") {
            LabeledContent("端口 / 转发资源", value: "\(share.usedPorts.count) / \(share.activeRuntimeNum)")
            if !share.usedPorts.isEmpty {
                Text(share.usedPorts.map(String.init).joined(separator: "、")).font(.footnote.monospaced())
                    .textSelection(.enabled)
            }
            ForEach(share.usedPortDetails) { record in
                VStack(alignment: .leading, spacing: 5) {
                    let applied = record.applied == 1
                    LabeledContent {
                        NativeStatusBadge(
                            title: applied ? "已生效" : "待下发",
                            color: applied ? NativeDesign.positive : NativeDesign.caution
                        )
                    } label: {
                        Text("\(record.port) · \(record.protocol.uppercased())").monospacedDigit()
                    }
                    Text("\(record.role) · \(record.resourceKey)").font(.caption).foregroundStyle(.secondary)
                    if let date = PanelExpiry.date(record.updatedTime) {
                        Text(date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func statusColor(_ status: String) -> Color {
        switch status {
        case "可用": NativeDesign.positive
        case "已过期": NativeDesign.critical
        case "已达流量上限": NativeDesign.caution
        default: NativeDesign.slate
        }
    }

    private func perform(_ action: Action) {
        working = true
        actionMessage = nil
        Task {
            defer { working = false }
            do {
                switch action {
                case .reset:
                    try await session.api.resetPanelShareTraffic(id)
                    actionMessage = "共享流量已重置。"
                case .remove:
                    try await session.api.deletePanelShare(id)
                    model.notice = "共享已删除。"
                }
                await model.loadShares(session: session, store: store)
                if let error = model.shareError { actionMessage = "面板已处理操作。\n\(error)" }
                if action == .remove { dismiss() }
            } catch {
                actionMessage = store.message(for: error, session: session)
                await model.loadShares(session: session, store: store)
            }
        }
    }
}
