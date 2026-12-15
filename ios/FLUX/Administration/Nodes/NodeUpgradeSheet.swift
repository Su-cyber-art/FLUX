import SwiftUI

struct NodeUpgradeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(SessionStore.self) private var store

    let session: PanelSession
    let nodes: [ManagedNode]
    let progress: (Int64) -> NodeUpgradeProgress?
    let clearProgress: () -> Void
    let onFinished: () async -> Void

    @State private var channel = PanelReleaseChannel.stable
    @State private var version = ""
    @State private var releases: [PanelRelease]?
    @State private var releaseError: String?
    @State private var error: String?
    @State private var result: NodeUpgradeResult?
    @State private var working = false
    @State private var confirming = false

    var body: some View {
        NavigationStack {
            ManagementForm(title: result == nil ? "升级 Agent" : "节点升级结果") {
                if let error { FormNotice(text: error) }
                if let result {
                    outcome(result)
                } else {
                    targets
                    if working { liveProgress }
                    else { choices }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(result == nil ? "取消" : "关闭") { dismiss() }.disabled(working)
                }
                if result == nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("升级") { confirming = true }.disabled(working || nodes.isEmpty)
                    }
                }
            }
            .interactiveDismissDisabled(working)
            .task(id: channel) { await loadReleases() }
            .confirmationDialog("确认升级 Agent", isPresented: $confirming, titleVisibility: .visible) {
                Button("确认升级") { startUpgrade() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("将升级 \(nodes.count) 个节点到\(version.isEmpty ? "最新\(channel.title)" : version)。升级期间 Agent 会重启。")
            }
        }
    }

    private var targets: some View {
        Section("选中的节点") {
            ForEach(nodes) { node in
                LabeledContent(node.name, value: node.version ?? "版本未知")
            }
        }
    }

    private var choices: some View {
        Section("目标版本") {
            Picker("版本频道", selection: $channel) {
                ForEach(PanelReleaseChannel.allCases) { release in Text(release.title).tag(release) }
            }
            .pickerStyle(.segmented)
            Picker("版本", selection: $version) {
                Text("最新\(channel.title)").tag("")
                ForEach(releases ?? []) { release in
                    Text(release.name.isEmpty || release.name == release.version
                         ? release.version : "\(release.version) · \(release.name)").tag(release.version)
                }
            }
            if let releaseError {
                NativeMessage(text: releaseError)
                Button("重试读取版本") { Task { await loadReleases() } }
            } else if releases == nil {
                ProgressView("正在读取版本")
            }
        }
    }

    private var liveProgress: some View {
        Section("升级进度") {
            ForEach(nodes) { node in
                if let update = progress(node.id) {
                    VStack(alignment: .leading, spacing: 8) {
                        let percent = min(100, max(0, update.data.percent))
                        ProgressView(
                            "\(node.name) · \(update.stageTitle) \(percent)%",
                            value: Double(percent), total: 100
                        )
                        if !update.message.isEmpty {
                            Text(update.message).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } else {
                    ProgressView("\(node.name) · 等待节点响应")
                }
            }
        }
    }

    private func outcome(_ result: NodeUpgradeResult) -> some View {
        Group {
            Section {
                LabeledContent("目标版本", value: result.version)
                LabeledContent("成功", value: result.results.count(where: \.success).formatted())
                LabeledContent("失败", value: result.results.count { !$0.success }.formatted())
            }
            Section("节点回执") {
                ForEach(result.results) { item in
                    VStack(alignment: .leading, spacing: 5) {
                        let name = nodes.first(where: { $0.id == item.id })?.name ?? "节点 \(item.id)"
                        Label(name, systemImage: item.success ? "checkmark.circle" : "xmark.circle")
                            .font(.subheadline.weight(.semibold))
                        Text(item.message).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func loadReleases() async {
        let requested = channel
        version = ""
        releases = nil
        releaseError = nil
        do {
            let loaded = try await session.api.nodeReleases(requested)
            try Task.checkCancellation()
            if channel == requested { releases = loaded }
        } catch {
            if channel == requested { releaseError = store.message(for: error, session: session) }
        }
    }

    private func startUpgrade() {
        working = true
        error = nil
        clearProgress()
        Task {
            defer { working = false }
            do {
                if nodes.count == 1, let node = nodes.first {
                    result = try await session.api.upgradeNode(node.id, channel: channel, version: version)
                } else {
                    result = try await session.api.upgradeNodes(nodes.map(\.id), channel: channel, version: version)
                }
                await onFinished()
            } catch {
                self.error = store.message(for: error, session: session)
                await onFinished()
            }
        }
    }
}
