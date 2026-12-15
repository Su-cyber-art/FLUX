import AuthenticationServices
import SwiftUI

struct PasskeysScreen: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.native) private var palette

    let session: PanelSession
    @State private var keys: [PasskeyRecord]?
    @State private var enabled: Bool?
    @State private var issue: String?
    @State private var notice: String?
    @State private var action: Action?

    fileprivate enum Action: Identifiable {
        case register
        case remove(PasskeyRecord)

        var id: String {
            switch self {
            case .register: "register"
            case .remove(let key): key.id
            }
        }

        var title: String {
            switch self {
            case .register: "创建通行证密钥"
            case .remove: "移除通行证密钥"
            }
        }
    }

    var body: some View {
        ManagementForm(title: "通行证密钥") {
            if let notice { FormNotice(text: notice) }
            if let issue {
                FormNotice(text: issue)
                Button("重新读取") { Task { await load() } }
            }
            if let keys {
                Section {
                    if keys.isEmpty {
                        HStack(spacing: 13) {
                            NativeIconBadge(systemImage: "key", tint: NativeDesign.slate, size: 34, style: .soft)
                            Text("暂无通行证密钥。").foregroundStyle(palette.secondary)
                        }
                    }
                    ForEach(keys) { key in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .top, spacing: 13) {
                                NativeIconBadge(systemImage: "key.fill", tint: palette.tint, size: 34, style: .soft)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(key.name).font(.body.weight(.medium)).foregroundStyle(palette.ink)
                                    if let date = PanelExpiry.date(key.createdAt) {
                                        Label("创建于 \(date.formatted(date: .abbreviated, time: .shortened))", systemImage: "calendar")
                                            .font(.caption.monospacedDigit()).foregroundStyle(palette.secondary)
                                    }
                                    if let date = PanelExpiry.date(key.lastUsedAt) {
                                        Label("最近使用 \(date.formatted(date: .abbreviated, time: .shortened))", systemImage: "clock")
                                            .font(.caption.monospacedDigit()).foregroundStyle(palette.secondary)
                                    }
                                }
                            }
                            .accessibilityElement(children: .combine)
                            Button("移除此密钥", systemImage: "trash", role: .destructive) { action = .remove(key) }
                                .font(.subheadline.weight(.medium)).buttonStyle(.borderless)
                                .padding(.leading, 47)
                        }
                        .padding(.vertical, 4)
                    }
                }
            } else if issue == nil {
                NativeLoading(title: "正在读取通行证密钥", minHeight: 120)
            }
            if enabled == true {
                Section {
                    if NativePasskeys.supports(session.panel) {
                        Button("创建通行证密钥", systemImage: "plus.circle.fill") { action = .register }
                            .font(.body.weight(.medium))
                            .tint(palette.tint)
                            .accessibilityIdentifier("passkey.register")
                    } else {
                        Text("在 iPhone 上创建密钥需要在 App 签名中关联此面板的 HTTPS 域名。")
                            .font(.subheadline).foregroundStyle(palette.secondary)
                    }
                }
            } else if enabled == false {
                FormNotice(text: "面板尚未启用通行证密钥。")
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .sheet(item: $action) { action in
            PasskeyConfirmationSheet(session: session, action: action) {
                switch action {
                case .register: notice = "通行证密钥已创建。"
                case .remove: notice = "通行证密钥已移除。"
                }
                await load()
            }
        }
    }

    private func load() async {
        do {
            async let status = session.api.passkeysEnabled()
            async let records = session.api.accountPasskeys()
            let values = try await (status, records)
            try Task.checkCancellation()
            (enabled, keys) = values
            issue = nil
        } catch {
            issue = store.message(for: error, session: session)
        }
    }
}

private struct PasskeyConfirmationSheet: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.authorizationController) private var controller

    let session: PanelSession
    let action: PasskeysScreen.Action
    let onSaved: () async -> Void

    @State private var name = ""
    @State private var password = ""
    @State private var working = false
    @State private var issue: String?

    var body: some View {
        NavigationStack {
            ManagementForm(title: action.title) {
                Section {
                    switch action {
                    case .register:
                        TextField("密钥名称（可选）", text: $name)
                    case .remove(let key):
                        LabeledContent("密钥", value: key.name)
                    }
                    SecureField("当前密码", text: $password)
                        .textContentType(.password)
                }
                if let issue { FormNotice(text: issue) }
                if working { NativeLoading(title: "正在处理通行证密钥", minHeight: 100) }
            }
            .disabled(working)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.disabled(working)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确认") { save() }.disabled(working || password.isEmpty)
                }
            }
            .interactiveDismissDisabled(working)
        }
    }

    private func save() {
        working = true
        issue = nil
        Task {
            defer { working = false }
            do {
                switch action {
                case .register:
                    try await NativePasskeys.register(
                        session: session, name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                        password: password, with: controller
                    )
                case .remove(let key):
                    try await session.api.removePasskey(id: key.id, password: password)
                }
                password = ""
                await onSaved()
                dismiss()
            } catch let error as ASAuthorizationError where error.code == .canceled {
                issue = "已取消系统验证。"
            } catch {
                issue = store.message(for: error, session: session)
            }
        }
    }
}
