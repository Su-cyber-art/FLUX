import SwiftUI
import UniformTypeIdentifiers

struct PanelSettingsScreen: View {
    let session: PanelSession

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                NativeSectionTitle(title: "配置")
                NativePanel(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(PanelConfigGroup.allCases) { category in
                            if category != PanelConfigGroup.allCases.first { NativeDivider(inset: 63) }
                            link(category.title, systemImage: category.symbol, tint: category.tint) {
                                PanelConfigEditor(session: session, group: category)
                            }
                        }
                    }
                }

                NativeSectionTitle(title: "维护").padding(.top, 10)
                NativePanel(padding: 0) {
                    VStack(spacing: 0) {
                        link("公告", systemImage: "megaphone.fill", tint: NativeDesign.rose) {
                            AnnouncementSettingsScreen(session: session)
                        }
                        NativeDivider(inset: 63)
                        link("备份与恢复", systemImage: "externaldrive.fill", tint: NativeDesign.teal) {
                            BackupScreen(session: session)
                        }
                        NativeDivider(inset: 63)
                        link("面板更新", systemImage: "arrow.up.circle.fill", tint: NativeDesign.positive) {
                            SystemUpgradeScreen(session: session)
                        }
                    }
                }
            }
            .padding(NativeDesign.page)
            .frame(maxWidth: 580)
            .frame(maxWidth: .infinity)
        }
        .background { NativeBackground() }
        .navigationTitle("面板设置")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func link<Destination: View>(
        _ title: String, systemImage: String, tint: Color,
        @ViewBuilder destination: () -> Destination
    ) -> some View {
        NavigationLink(destination: destination) {
            NativeRowLabel(title: title, systemImage: systemImage, tint: tint)
        }
        .buttonStyle(.pressable)
    }
}

enum NativeAppearance: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: Self { self }
    var title: String {
        switch self {
        case .system: "跟随系统"
        case .light: "浅色"
        case .dark: "深色"
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

struct NativeAppearancePicker: View {
    @AppStorage("flux.appearance") private var appearance = NativeAppearance.system

    var body: some View {
        Picker("iPhone 外观", selection: $appearance) {
            ForEach(NativeAppearance.allCases) { appearance in Text(appearance.title).tag(appearance) }
        }
    }
}

private enum PanelConfigGroup: String, CaseIterable, Identifiable {
    case access, appearance, monitor, download

    var id: Self { self }
    var title: String {
        switch self {
        case .access: "访问与安全"
        case .appearance: "外观与品牌"
        case .monitor: "监控设置"
        case .download: "下载加速"
        }
    }
    var symbol: String {
        switch self {
        case .access: "lock.shield.fill"
        case .appearance: "paintbrush.fill"
        case .monitor: "waveform.path"
        case .download: "arrow.down.to.line"
        }
    }
    var tint: Color {
        switch self {
        case .access: NativeDesign.info
        case .appearance: NativeDesign.violet
        case .monitor: NativeDesign.positive
        case .download: NativeDesign.caution
        }
    }

    var fields: [SettingField] {
        switch self {
        case .access:
            [
                .init("ip", "面板后端地址", hint: "用于生成 Agent 安装命令并让节点连接面板。"),
                .init("panel_domain", "面板域名", hint: "与其他面板共享节点时使用。"),
                .init("captcha_enabled", "登录验证码", .toggle),
                .init("cloudflare_site_key", "Cloudflare Site Key", dependsOn: "captcha_enabled"),
                .init("cloudflare_secret_key", "Cloudflare Secret Key", .secret, dependsOn: "captcha_enabled"),
                .init("allow_local_remote_addr", "允许转发到内网地址", .toggle, hint: "控制成员规则可用的目标地址。"),
                .init("sequential_port_enabled", "顺次分配入口端口", .toggle, hint: "规则未指定端口时，从最小的空闲端口开始分配。")
            ]
        case .appearance:
            [
                .init("app_name", "应用名称", fallback: "FLUX"),
                .init("app_logo", "面板标志", .artwork(.logo)),
                .init("app_favicon", "浏览器图标", .artwork(.icon)),
                .init("app_bg_image", "默认壁纸", .artwork(.wallpaper)),
                .init("app_bg_image_light", "浅色壁纸", .artwork(.lightWallpaper)),
                .init("app_bg_image_dark", "深色壁纸", .artwork(.darkWallpaper)),
                .init("hide_footer_brand", "隐藏页脚品牌", .toggle),
                .init("forward_compact_mode", "转发规则精简模式", .toggle)
            ]
        case .monitor:
            [
                .init("monitor_tunnel_quality_enabled", "实时隧道质量探测", .toggle, fallback: "true"),
                .init("monitor_tunnel_quality_interval_sec", "探测间隔（秒）", .number(1...3_600),
                      fallback: "1", dependsOn: "monitor_tunnel_quality_enabled"),
                .init("monitor_retention_days", "历史记录保留天数", .number(1...3_650),
                      fallback: "7", hint: "适用于节点指标、隧道流量、链路质量和服务监控。")
            ]
        case .download:
            [
                .init("github_proxy_enabled", "启用 GitHub 加速", .toggle),
                .init("github_proxy_url", "加速代理地址", dependsOn: "github_proxy_enabled",
                      hint: "用于 Agent 安装和下载更新。")
            ]
        }
    }
}

private struct SettingField: Identifiable {
    enum Kind {
        case text, secret, toggle
        case number(ClosedRange<Int>)
        case artwork(SettingsArtwork)
    }

    let id: String
    let title: String
    let kind: Kind
    let fallback: String
    let dependsOn: String?
    let hint: String?

    init(
        _ id: String, _ title: String, _ kind: Kind = .text, fallback: String = "",
        dependsOn: String? = nil, hint: String? = nil
    ) {
        self.id = id
        self.title = title
        self.kind = kind
        self.fallback = fallback
        self.dependsOn = dependsOn
        self.hint = hint
    }
}

private struct PanelConfigEditor: View {
    @Environment(SessionStore.self) private var store

    let session: PanelSession
    let group: PanelConfigGroup

    @State private var current: [String: String]?
    @State private var draft: [String: String] = [:]
    @State private var notice: String?
    @State private var working = false
    @State private var choosingArtwork = false
    @State private var artwork: SettingsArtwork?

    private var changes: [String: String] {
        guard let current else { return [:] }
        return draft.filter { current[$0.key] != $0.value }
    }

    var body: some View {
        ManagementForm(title: group.title) {
            if let notice { FormNotice(text: notice) }
            if group == .appearance { Section { NativeAppearancePicker() } }
            if current != nil {
                Section {
                    ForEach(group.fields) { spec in
                        if spec.dependsOn.map({ draft[$0] == "true" }) ?? true {
                            VStack(alignment: .leading, spacing: 5) {
                                control(spec)
                                if let hint = spec.hint {
                                    Text(hint).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                .disabled(working)
            } else if notice != nil {
                Button("重新读取配置") { Task { await load() } }
            } else {
                NativeLoading(title: "正在读取设置", minHeight: 120)
            }
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(working ? "处理中" : "保存") { save() }.disabled(working || changes.isEmpty)
                    .accessibilityIdentifier("panelSettings.save")
            }
        }
        .task { await load() }
        .fileImporter(isPresented: $choosingArtwork, allowedContentTypes: [.image, .svg]) { selection in
            guard let artwork else { return }
            switch selection {
            case .success(let url): importArtwork(artwork, from: url)
            case .failure(let error): notice = SessionStore.message(for: error)
            }
        }
    }

    @ViewBuilder
    private func control(_ field: SettingField) -> some View {
        let value = Binding(get: { draft[field.id] ?? field.fallback }, set: { draft[field.id] = $0 })
        switch field.kind {
        case .toggle:
            Toggle(field.title, isOn: Binding(
                get: { value.wrappedValue == "true" }, set: { value.wrappedValue = $0 ? "true" : "false" }
            ))
            .accessibilityIdentifier("panelSettings.\(field.id)")
        case .text:
            LabeledContent(field.title) {
                TextField(field.title, text: value, prompt: Text("未设置"))
                    .multilineTextAlignment(.trailing)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .accessibilityIdentifier("panelSettings.\(field.id)")
            }
        case .secret:
            LabeledContent(field.title) {
                SecureField(field.title, text: value, prompt: Text("未设置"))
                    .multilineTextAlignment(.trailing)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            }
        case .number:
            LabeledContent(field.title) {
                TextField(field.title, text: value).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    .accessibilityIdentifier("panelSettings.\(field.id)")
            }
        case .artwork(let asset):
            artworkControl(field.title, asset: asset, value: value)
        }
    }

    private func artworkControl(_ title: String, asset: SettingsArtwork, value: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.medium))
            if let image = SettingsArtwork.image(from: value.wrappedValue) {
                Image(uiImage: image).resizable().scaledToFit()
                    .frame(maxWidth: asset.isWallpaper ? .infinity : 72, maxHeight: asset.isWallpaper ? 110 : 56)
                    .clipShape(.rect(cornerRadius: 8))
                    .accessibilityLabel(title)
            }
            HStack {
                Button("选择图片", systemImage: "photo") {
                    artwork = asset
                    choosingArtwork = true
                }
                .buttonStyle(.borderless)
                if !value.wrappedValue.isEmpty {
                    Button("移除", role: .destructive) { value.wrappedValue = "" }.buttonStyle(.borderless)
                }
            }
            .font(.subheadline)
        }
        .padding(.vertical, 4)
    }

    private func load() async {
        notice = nil
        do {
            let saved = try await session.api.settings()
            try Task.checkCancellation()
            let fields = Dictionary(uniqueKeysWithValues: group.fields.map { ($0.id, saved[$0.id] ?? $0.fallback) })
            current = fields
            draft = fields
        } catch {
            notice = store.message(for: error, session: session)
        }
    }

    private func save() {
        let changed = changes
        guard !changed.isEmpty else { return }
        let captchaFields = ["captcha_enabled", "cloudflare_site_key", "cloudflare_secret_key"]
        if draft["captcha_enabled"] == "true", captchaFields.contains(where: { changed[$0] != nil }),
           ["cloudflare_site_key", "cloudflare_secret_key"].contains(where: {
               draft[$0]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false
           }) {
            notice = "启用登录验证码需要 Cloudflare 站点密钥和服务器密钥。"
            return
        }
        for field in group.fields {
            if case .number(let allowed) = field.kind, let value = changed[field.id],
               Int(value.trimmingCharacters(in: .whitespacesAndNewlines)).map(allowed.contains) != true {
                notice = "\(field.title)须在 \(allowed.lowerBound) 至 \(allowed.upperBound) 之间。"
                return
            }
        }
        working = true
        notice = nil
        Task {
            defer { working = false }
            do {
                try await session.api.saveSettings(changed)
                if group == .appearance { await store.loadBranding(panel: session.panel) }
                await load()
                if notice == nil { notice = "设置已保存。" }
            } catch {
                if let message = store.message(for: error, session: session) {
                    notice = message
                    if let stored = try? await session.api.settings() {
                        current = Dictionary(uniqueKeysWithValues: group.fields.map { ($0.id, stored[$0.id] ?? $0.fallback) })
                    }
                }
            }
        }
    }

    private func importArtwork(_ asset: SettingsArtwork, from url: URL) {
        working = true
        notice = nil
        Task {
            defer { working = false }
            do {
                draft[asset.rawValue] = try await asset.load(from: url)
            } catch {
                notice = SessionStore.message(for: error)
            }
        }
    }
}

private struct AnnouncementSettingsScreen: View {
    @Environment(SessionStore.self) private var store

    let session: PanelSession

    @State private var original: PanelAnnouncement?
    @State private var content = ""
    @State private var enabled = false
    @State private var preview = false
    @State private var working = false
    @State private var notice: String?

    var body: some View {
        ManagementForm(title: "公告") {
            if let notice { FormNotice(text: notice) }
            if let original {
                Section {
                    Toggle("发布公告", isOn: $enabled)
                    TextEditor(text: $content)
                        .frame(minHeight: 165)
                        .accessibilityLabel("公告内容")
                        .accessibilityIdentifier("announcement.content")
                    Button("预览公告", systemImage: "doc.text.magnifyingglass") { preview = true }
                        .disabled(content.isEmpty)
                } footer: {
                    if let date = original.updateTime.flatMap(PanelExpiry.date) {
                        Text("上次保存于 \(date.formatted(date: .abbreviated, time: .shortened))")
                    }
                }
                .disabled(working)
            } else if notice != nil {
                Button("重新读取公告") { Task { await load() } }
            } else {
                NativeLoading(title: "正在读取公告", minHeight: 120)
            }
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(working ? "保存中" : "保存") { save() }
                    .disabled(working || (original.map { $0.content == content && ($0.enabled == 1) == enabled } ?? true))
                    .accessibilityIdentifier("announcement.save")
            }
        }
        .task { await load() }
        .sheet(isPresented: $preview) {
            NavigationStack {
                ScrollView {
                    NativePanel { PanelMarkdown(source: content, panel: session.panel).textSelection(.enabled) }
                        .padding(NativeDesign.page)
                }
                .background { NativeBackground() }
                .navigationTitle("公告预览")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("关闭") { preview = false } }
                }
            }
        }
    }

    private func load() async {
        notice = nil
        do {
            let announcement = try await session.api.announcement()
            try Task.checkCancellation()
            original = announcement
            content = announcement.content
            enabled = announcement.enabled == 1
        } catch {
            notice = store.message(for: error, session: session)
        }
    }

    private func save() {
        working = true
        notice = nil
        Task {
            defer { working = false }
            do {
                try await session.api.saveAnnouncement(content: content, enabled: enabled)
                await load()
                if notice == nil { notice = enabled ? "公告已发布。" : "公告已保存。" }
            } catch {
                notice = store.message(for: error, session: session)
            }
        }
    }
}
