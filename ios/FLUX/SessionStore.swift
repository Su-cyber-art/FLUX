import Foundation
import Observation
import Security

@MainActor
@Observable
final class SessionStore {
    private(set) var session: PanelSession?
    private(set) var address = UserDefaults.standard.string(forKey: "panelAddress") ?? ""
    private(set) var notice: String?
    private(set) var branding = PanelBranding()
    private var brandingPanel: URL?
    private var brandingRevision = 0

    init() {
        do {
            session = try SessionKeychain.load()
            if let session {
                address = session.panel.absoluteString
            }
        } catch {
            notice = Self.message(for: error)
        }
    }

    func signIn(panel: URL, username: String, password: String, captchaID: String) async throws {
        let account = try await PanelAPI(panel: panel).signIn(
            username: username, password: password, captchaID: captchaID
        )
        try activate(account, panel: panel)
    }

    func activate(_ account: LoginResult, panel: URL) throws {
        try Task.checkCancellation()
        let credentials = PanelSession(panel: panel, account: account)
        try SessionKeychain.save(credentials)
        self.address = panel.absoluteString
        UserDefaults.standard.set(self.address, forKey: "panelAddress")
        notice = nil
        session = credentials
    }

    func signOut(notice: String? = nil) throws {
        try SessionKeychain.clear()
        self.notice = notice
        session = nil
    }

    func loadBranding(panel: URL) async {
        brandingRevision += 1
        let request = brandingRevision
        if brandingPanel != panel {
            branding = PanelBranding()
            brandingPanel = panel
        }
        let api = PanelAPI(panel: panel)
        async let name = try? api.configurationValue("app_name", publicly: true)
        async let logo = try? api.configurationValue("app_logo", publicly: true)
        async let wallpaper = try? api.configurationValue("app_bg_image", publicly: true)
        async let light = try? api.configurationValue("app_bg_image_light", publicly: true)
        async let dark = try? api.configurationValue("app_bg_image_dark", publicly: true)
        async let hide = try? api.configurationValue("hide_footer_brand", publicly: true)
        let values = await (name, logo, wallpaper, light, dark, hide)
        guard !Task.isCancelled, request == brandingRevision, brandingPanel == panel else { return }
        branding = PanelBranding(
            name: values.0.flatMap { $0.isEmpty ? nil : $0 } ?? "FLUX",
            logo: values.1.flatMap(SettingsArtwork.image),
            standard: values.2.flatMap(SettingsArtwork.image),
            light: values.3.flatMap(SettingsArtwork.image),
            dark: values.4.flatMap(SettingsArtwork.image),
            hidesCredit: values.5 == "true"
        )
    }

    func message(for error: Error, session: PanelSession) -> String? {
        guard !Task.isCancelled, self.session == session else { return nil }

        if (error as? PanelError)?.unauthorized == true {
            do {
                try signOut(notice: "登录已过期，请重新登录。")
                return nil
            } catch {
                return Self.message(for: error)
            }
        }
        return Self.message(for: error)
    }

    static func message(for error: Error) -> String {
        switch (error as? URLError)?.code {
        case .timedOut:
            "连接面板超时，请稍后重试。"
        case .notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost, .cannotFindHost:
            "无法连接面板，请检查面板地址和网络。"
        default:
            error.localizedDescription
        }
    }
}

private enum SessionKeychain {
    private static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "app.flux.panel.session",
            kSecAttrAccount as String: "active-panel",
        ]
    }

    static func load() throws -> PanelSession? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)

        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw PanelError.credentialStorage(status)
        }

        return try JSONDecoder().decode(PanelSession.self, from: data)
    }

    static func save(_ session: PanelSession) throws {
        let data = try JSONEncoder().encode(session)
        let update = [kSecValueData as String: data]
        var status = SecItemUpdate(query as CFDictionary, update as CFDictionary)

        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw PanelError.credentialStorage(status) }
    }

    static func clear() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw PanelError.credentialStorage(status)
        }
    }
}
