import SwiftUI

struct TunnelDeletionSheet: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let session: PanelSession
    let ids: [Int64]
    let replacements: [TunnelRecord]
    let refresh: () async -> Void

    @State private var preview: TunnelRemovalPreview?
    @State private var action: TunnelRemovalAction = .replace
    @State private var target: Int64?
    @State private var result: TunnelRemovalResult?
    @State private var issue: String?
    @State private var working = false

    var body: some View {
        NavigationStack {
            ManagementForm(title: result == nil ? "删除隧道" : "删除结果") {
                if let issue { FormNotice(text: issue) }
                if let result {
                    outcome(result)
                } else if let preview {
                    dependencies(preview)
                    removalChoice(preview)
                } else if issue != nil {
                    Button("重新读取关联规则") { Task { await loadPreview() } }.disabled(working)
                } else {
                    Section { ProgressView("正在读取关联规则") }
                }
                if working, preview != nil {
                    Section { ProgressView("正在处理隧道和关联规则") }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(result == nil ? "取消" : "关闭") { dismiss() }.disabled(working)
                }
                if let preview, result == nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(confirmTitle(preview), role: .destructive) { remove(preview) }
                            .disabled(working || (preview.totalForwardCount > 0 && action == .replace && target == nil))
                            .accessibilityIdentifier("tunnels.confirmRemoval")
                    }
                }
            }
            .interactiveDismissDisabled(working)
            .task { await loadPreview() }
        }
    }

    private func dependencies(_ preview: TunnelRemovalPreview) -> some View {
        Section {
            LabeledContent("待删除隧道", value: preview.tunnelCount.formatted())
            LabeledContent("关联转发规则", value: preview.totalForwardCount.formatted())
            ForEach(preview.items) { tunnel in
                VStack(alignment: .leading, spacing: 6) {
                    Text(tunnel.tunnelName).font(.headline)
                    Text("\(tunnel.forwardCount) 条转发规则").font(.subheadline).foregroundStyle(.secondary)
                    ForEach(tunnel.sampleForwards) { rule in
                        let owner = rule.userName.isEmpty ? "用户 \(rule.userId)" : rule.userName
                        LabeledContent(rule.name, value: rule.inPort > 0 ? "\(owner) · \(rule.inPort)" : owner)
                            .font(.subheadline)
                    }
                    if tunnel.forwardCount > tunnel.sampleForwards.count {
                        Text("另有 \(tunnel.forwardCount - tunnel.sampleForwards.count) 条")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
            }
        } header: {
            Text("影响范围")
        } footer: {
            Text("删除隧道会同时移除与之关联的用户隧道授权。")
        }
    }

    @ViewBuilder
    private func removalChoice(_ preview: TunnelRemovalPreview) -> some View {
        if preview.totalForwardCount > 0 {
            Section {
                Picker("处理规则", selection: $action) {
                    if !replacements.isEmpty {
                        Text(TunnelRemovalAction.replace.title).tag(TunnelRemovalAction.replace)
                    }
                    Text(TunnelRemovalAction.deleteForwards.title).tag(TunnelRemovalAction.deleteForwards)
                }
                if action == .replace {
                    Picker("目标隧道", selection: $target) {
                        Text("选择隧道").tag(Int64?.none)
                        ForEach(replacements) { tunnel in Text(tunnel.name).tag(Optional(tunnel.id)) }
                    }
                    .accessibilityIdentifier("tunnels.replacement")
                }
            } footer: {
                if action == .replace {
                    Text("面板会保留规则并迁移到所选隧道。端口发生冲突时，面板可能为规则重新分配端口。")
                } else {
                    Text("确认后将删除上面显示的全部关联转发规则。")
                }
            }
            .disabled(working)
        }
    }

    private func confirmTitle(_ preview: TunnelRemovalPreview) -> String {
        if preview.totalForwardCount == 0 { return "删除" }
        return action == .replace ? "迁移并删除" : "连同规则删除"
    }

    private func outcome(_ result: TunnelRemovalResult) -> some View {
        Group {
            Section("操作结果") {
                LabeledContent("已删除隧道", value: result.successCount.formatted())
                LabeledContent("删除失败", value: result.failCount.formatted())
                LabeledContent("已迁移规则", value: result.migratedCount.formatted())
                LabeledContent("已删除规则", value: result.deletedForwardCount.formatted())
                LabeledContent("重新分配端口", value: result.portAdjustedCount.formatted())
            }
            if let failures = result.failures, !failures.isEmpty {
                Section("失败详情") {
                    ForEach(failures, id: \.id) { failure in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(failure.title)
                            Text(failure.reason).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if let warnings = result.warnings, !warnings.isEmpty {
                Section("节点清理提示") {
                    ForEach(Array(warnings.enumerated()), id: \.offset) { _, warning in Text(warning) }
                }
            }
        }
    }

    private func loadPreview() async {
        issue = nil
        do {
            let loaded = try await session.api.previewTunnelRemoval(ids)
            action = loaded.totalForwardCount > 0 && !replacements.isEmpty ? .replace : .deleteForwards
            preview = loaded
        } catch {
            issue = store.message(for: error, session: session)
        }
    }

    private func remove(_ preview: TunnelRemovalPreview) {
        let removal = preview.totalForwardCount > 0 ? action : .deleteForwards
        working = true
        issue = nil
        Task {
            defer { working = false }
            do {
                result = try await session.api.removeTunnels(ids, action: removal, target: removal == .replace ? target : nil)
                await refresh()
            } catch {
                issue = store.message(for: error, session: session)
                self.preview = nil
                await refresh()
            }
        }
    }
}
