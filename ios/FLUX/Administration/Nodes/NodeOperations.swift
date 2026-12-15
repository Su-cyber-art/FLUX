import SwiftUI
import UIKit

struct NodeRemovalSheet: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let session: PanelSession
    let nodes: [ManagedNode]
    let onUpdated: () async -> [ManagedNode]?

    @State private var force = false
    @State private var working = false
    @State private var error: String?
    @State private var output: BatchResult?
    @State private var mustForce = false

    init(
        session: PanelSession, nodes: [ManagedNode], onUpdated: @escaping () async -> [ManagedNode]?
    ) {
        self.session = session
        self.nodes = nodes
        self.onUpdated = onUpdated
        let forced = nodes.count == 1 && nodes.first?.deleteState == 3
        _force = State(initialValue: forced)
        _mustForce = State(initialValue: forced)
    }

    var body: some View {
        NavigationStack {
            ManagementForm(title: output == nil ? "删除节点" : "节点删除结果") {
                if let error { FormNotice(text: error) }
                if let output {
                    Section {
                        LabeledContent("成功", value: output.successCount.formatted())
                        LabeledContent("失败", value: output.failCount.formatted())
                    }
                    if let failures = output.failures, !failures.isEmpty {
                        Section("失败详情") {
                            ForEach(failures, id: \.id) { failure in
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(failure.title)
                                    Text(failure.reason).font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } else {
                    Section("选中的节点") {
                        ForEach(nodes) { Text($0.name) }
                    }
                    Section {
                        Toggle("仅从面板强制移除", isOn: $force).disabled(mustForce || working)
                    } footer: {
                        if force {
                            Text("面板会删除节点、监控记录和 SSH 凭据并撤销接入权限。仍有关联的隧道、规则或共享时，须先解除关联。远端 Agent 和规则需在原服务器清理。")
                        } else {
                            Text("面板会尝试通知节点清理。仍有关联的隧道、规则或共享时，须先解除关联。")
                        }
                    }
                }
                if working { Section { ProgressView("正在处理节点") } }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(output == nil ? "取消" : "关闭") { dismiss() }.disabled(working)
                }
                if output == nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(force ? "强制移除" : "删除", role: .destructive) { remove() }
                            .disabled(working)
                            .accessibilityIdentifier("nodes.confirmRemoval")
                    }
                }
            }
            .interactiveDismissDisabled(working)
        }
    }

    private func remove() {
        working = true
        error = nil
        Task {
            defer { working = false }
            do {
                if nodes.count == 1, let node = nodes.first {
                    try await session.api.removeNode(node.id, force: force)
                    output = BatchResult(successCount: 1, failCount: 0, failures: nil)
                } else {
                    output = try await session.api.removeNodes(nodes.map(\.id), force: force)
                }
                _ = await onUpdated()
            } catch {
                self.error = store.message(for: error, session: session)
                let latest = await onUpdated()
                if nodes.count == 1, let node = nodes.first,
                   let current = latest?.first(where: { $0.id == node.id }), current.deleteState == 3 {
                    force = true
                    mustForce = true
                }
            }
        }
    }
}

struct NodeInstallSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(SessionStore.self) private var store

    let session: PanelSession
    let node: ManagedNode

    @State private var channel = PanelReleaseChannel.stable
    @State private var command: String?
    @State private var copied = false
    @State private var working = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ManagementForm(title: "安装 Agent") {
                Section {
                    LabeledContent("节点", value: node.name)
                    Picker("版本频道", selection: $channel) {
                        ForEach(PanelReleaseChannel.allCases) { release in Text(release.title).tag(release) }
                    }
                    .pickerStyle(.segmented)
                }
                .disabled(working)
                Section {
                    Button(working ? "正在生成命令" : "生成安装命令", systemImage: "terminal") { generate() }
                        .disabled(working)
                }
                if let command {
                    Section {
                        Text(command)
                            .font(.system(.footnote, design: .monospaced))
                            .textSelection(.enabled).privacySensitive()
                        Button(copied ? "已复制" : "复制命令", systemImage: copied ? "checkmark" : "doc.on.doc") {
                            UIPasteboard.general.string = command
                            copied = true
                        }
                    } footer: {
                        Text("在此节点的终端中运行命令以连接面板。")
                    }
                }
                if let error { FormNotice(text: error) }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
            .onChange(of: channel) { _, _ in
                command = nil
                copied = false
                error = nil
            }
        }
    }

    private func generate() {
        working = true
        copied = false
        command = nil
        error = nil
        Task {
            defer { working = false }
            do {
                command = try await session.api.nodeInstallCommand(node.id, channel: channel)
            } catch {
                self.error = store.message(for: error, session: session)
            }
        }
    }
}

struct RemoteNodeImportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(SessionStore.self) private var store

    let session: PanelSession
    let onImported: () async -> Void

    @State private var address = ""
    @State private var token = ""
    @State private var working = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ManagementForm(title: "导入远程节点") {
                Section {
                    TextField("远程面板地址", text: $address, prompt: Text("https://panel.example.com"))
                        .keyboardType(.URL).textContentType(.URL)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("共享令牌", text: $token)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                .disabled(working)
                if let error { FormNotice(text: error) }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.disabled(working)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(working ? "导入中" : "导入") { submit() }
                        .disabled(working || address.isEmpty || token.isEmpty)
                }
            }
            .interactiveDismissDisabled(working)
        }
    }

    private func submit() {
        let host = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let authorization = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty, !authorization.isEmpty else {
            error = "请输入远程面板地址和共享令牌。"
            return
        }
        let url = host.contains("://") ? host : "https://\(host)"
        working = true
        error = nil
        Task {
            defer { working = false }
            do {
                try await session.api.importRemoteNode(address: url, token: authorization)
                await onImported()
                dismiss()
            } catch {
                self.error = store.message(for: error, session: session)
            }
        }
    }
}
