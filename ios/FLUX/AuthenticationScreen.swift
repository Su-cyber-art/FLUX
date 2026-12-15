import AuthenticationServices
import SwiftUI

struct SignInScreen: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.native) private var palette
    @Environment(\.panelBranding) private var branding
    @Environment(\.authorizationController) private var authorizationController
    @FocusState private var focus: Field?

    @State private var address: String
    @State private var username = ""
    @State private var password = ""
    @State private var showPassword = false
    @State private var working = false
    @State private var error: String?
    @State private var challenge: LoginChallenge?
    @State private var passkeyPanel: URL?

    private enum Field { case address, username, password }

    init(address: String) {
        _address = State(initialValue: address)
    }

    var body: some View {
        AuthenticationLayout(title: "欢迎回来", subtitle: "登录到 \(branding.name)") {
            NativePanel(radius: NativeDesign.heroRadius, clear: true) {
                VStack(alignment: .leading, spacing: 0) {
                    AuthField("面板地址", systemImage: "globe") {
                        TextField("https://panel.example.com", text: $address)
                            .accessibilityLabel("面板地址")
                            .accessibilityIdentifier("login.address")
                            .keyboardType(.URL)
                            .textContentType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($focus, equals: .address)
                            .submitLabel(.next)
                            .onSubmit { focus = .username }
                    }
                    NativeDivider(inset: 36)
                    AuthField("用户名", systemImage: "person") {
                        TextField("输入用户名", text: $username)
                            .accessibilityLabel("用户名")
                            .accessibilityIdentifier("login.username")
                            .textContentType(.username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($focus, equals: .username)
                            .submitLabel(.next)
                            .onSubmit { focus = .password }
                    }
                    NativeDivider(inset: 36)
                    AuthField("密码", systemImage: "lock") {
                        HStack {
                            Group {
                                if showPassword {
                                    TextField("输入密码", text: $password)
                                } else {
                                    SecureField("输入密码", text: $password)
                                }
                            }
                            .accessibilityLabel("密码")
                            .accessibilityIdentifier("login.password")
                            .textContentType(.password)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($focus, equals: .password)
                            .submitLabel(.go)
                            .onSubmit { if canSignIn { submit() } }

                            Button {
                                showPassword.toggle()
                            } label: {
                                Image(systemName: showPassword ? "eye.slash" : "eye")
                                    .foregroundStyle(palette.secondary)
                                    .frame(width: 44, height: 44)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(showPassword ? "隐藏密码" : "显示密码")
                        }
                    }
                }
                .disabled(working)
            }

            if let error {
                NativeCallout(text: error, tone: .critical)
            } else if let notice = store.notice {
                NativeCallout(text: notice)
            }

            Button(action: submit) {
                if working {
                    ProgressView()
                        .tint(NativeDesign.actionInk)
                        .accessibilityLabel("正在登录")
                } else {
                    Text("登录")
                }
            }
            .buttonStyle(NativePrimaryButton())
            .disabled(!canSignIn)
            .accessibilityIdentifier("login.submit")
            if let panel = passkeyPanel {
                Button { signInWithPasskey(panel) } label: {
                    Label("使用通行证密钥登录", systemImage: "person.badge.key.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 36)
                }
                    .buttonStyle(.glass)
                    .controlSize(.large)
                    .disabled(working)
                    .accessibilityIdentifier("login.passkey")
            }
            if !branding.hidesCredit {
                Text("Powered by FLVX").font(.caption2.weight(.medium)).foregroundStyle(palette.secondary.opacity(0.75))
                    .frame(maxWidth: .infinity)
                    .padding(.top, 12)
            }
        }
        .sheet(item: $challenge) { challenge in
            TurnstileChallenge(challenge: challenge) { token in
                self.challenge = nil
                finishChallenge(challenge, token: token)
            }
        }
        .task(id: address) {
            passkeyPanel = nil
            guard let panel = try? PanelAPI.address(from: address), NativePasskeys.supports(panel) else { return }
            if (try? await PanelAPI(panel: panel).passkeysEnabled()) == true, !Task.isCancelled {
                passkeyPanel = panel
            }
        }
    }

    private var canSignIn: Bool {
        !working && !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
    }

    private func submit() {
        guard canSignIn else { return }
        working = true
        error = nil
        focus = nil
        Task {
            defer { working = false }
            do {
                let panel = try PanelAPI.address(from: address)
                let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
                if let key = try await PanelAPI(panel: panel).captchaSiteKey() {
                    challenge = LoginChallenge(panel: panel, siteKey: key, username: user)
                } else {
                    try await store.signIn(panel: panel, username: user, password: password, captchaID: "")
                    password = ""
                }
            } catch {
                self.error = SessionStore.message(for: error)
            }
        }
    }

    private func finishChallenge(_ challenge: LoginChallenge, token: String) {
        working = true
        error = nil
        Task {
            defer { working = false }
            do {
                try await store.signIn(panel: challenge.panel, username: challenge.username, password: password, captchaID: token)
                password = ""
            } catch {
                self.error = SessionStore.message(for: error)
            }
        }
    }

    private func signInWithPasskey(_ panel: URL) {
        guard (try? PanelAPI.address(from: address)) == panel else { return }
        working = true
        error = nil
        focus = nil
        Task {
            defer { working = false }
            do {
                let account = try await NativePasskeys.signIn(panel: panel, with: authorizationController)
                try store.activate(account, panel: panel)
                password = ""
            } catch let error as ASAuthorizationError where error.code == .canceled {
                self.error = "已取消通行证密钥登录。"
            } catch {
                self.error = SessionStore.message(for: error)
            }
        }
    }
}

struct ChangePasswordScreen: View {
    @Environment(SessionStore.self) private var store

    let session: PanelSession
    let panelName: String

    @State private var username: String
    @State private var currentPassword = ""
    @State private var newPassword = ""
    @State private var confirmation = ""
    @State private var working = false
    @State private var error: String?

    private var required: Bool { session.account.requirePasswordChange == true }

    init(session: PanelSession, panelName: String = "FLUX") {
        self.session = session
        self.panelName = panelName
        _username = State(initialValue: session.account.requirePasswordChange == true ? "" : session.account.name)
    }

    var body: some View {
        AuthenticationLayout(title: required ? "完成账号安全设置" : "修改账号与密码", subtitle: panelName) {
            if required { NativeCallout(text: "面板要求先更换默认登录信息。", tone: .warning) }

            NativePanel(radius: NativeDesign.heroRadius, clear: true) {
                VStack(alignment: .leading, spacing: 0) {
                    AuthField("新用户名", systemImage: "person.text.rectangle") {
                        TextField(required ? "3–20 位" : "至少 3 位", text: $username)
                            .textContentType(.username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .accessibilityIdentifier("credentials.username")
                    }
                    NativeDivider(inset: 36)
                    AuthField("当前密码", systemImage: "lock") {
                        SecureField("用于验证身份", text: $currentPassword)
                            .textContentType(.password)
                            .accessibilityIdentifier("credentials.currentPassword")
                    }
                    NativeDivider(inset: 36)
                    AuthField("新密码", systemImage: "key") {
                        SecureField(required ? "6–20 位" : "至少 6 位", text: $newPassword)
                            .textContentType(.newPassword)
                            .accessibilityIdentifier("credentials.newPassword")
                    }
                    NativeDivider(inset: 36)
                    AuthField("确认新密码", systemImage: "checkmark.shield") {
                        SecureField("再次输入新密码", text: $confirmation)
                            .textContentType(.newPassword)
                            .accessibilityIdentifier("credentials.confirmation")
                    }
                }
                .disabled(working)
            }

            if let error { NativeCallout(text: error, tone: .critical) }

            Button(action: submit) {
                if working {
                    ProgressView().tint(NativeDesign.actionInk)
                } else {
                    Text("保存并重新登录")
                }
            }
            .buttonStyle(NativePrimaryButton())
            .disabled(working || fieldsIncomplete)
            .accessibilityIdentifier("credentials.save")

            if required {
                Button("退出登录") {
                    do { try store.signOut() }
                    catch { self.error = SessionStore.message(for: error) }
                }
                .buttonStyle(.plain)
                .font(.subheadline.weight(.medium))
                .frame(maxWidth: .infinity, minHeight: 44)
                .disabled(working)
            }
        }
    }

    private var fieldsIncomplete: Bool {
        username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || currentPassword.isEmpty
            || newPassword.isEmpty || confirmation.isEmpty
    }

    private func submit() {
        let name = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let nameLength = name.utf16.count
        let passwordLength = newPassword.utf16.count
        guard nameLength >= 3, !required || nameLength <= 20 else {
            error = required ? "用户名长度应为 3–20 位。" : "用户名至少为 3 位。"
            return
        }
        guard passwordLength >= 6, !required || passwordLength <= 20 else {
            error = required ? "请设置 6–20 位的新密码。" : "新密码至少为 6 位。"
            return
        }
        guard newPassword != "admin_user" else {
            error = "新密码不能使用默认密码。"
            return
        }
        guard newPassword == confirmation else {
            error = "两次输入的新密码不一致。"
            return
        }

        working = true
        error = nil
        Task {
            defer { working = false }
            do {
                try await session.api.changeCredentials(
                    username: name,
                    currentPassword: currentPassword,
                    newPassword: newPassword
                )
                try store.signOut(notice: "登录信息已更新，请使用新账号信息登录。")
            } catch {
                self.error = store.message(for: error, session: session)
            }
        }
    }
}

private struct AuthenticationLayout<Content: View>: View {
    @Environment(\.native) private var palette

    let title: String
    let subtitle: String
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: NativeDesign.gap) {
                VStack(spacing: 18) {
                    AuthenticationBrandMark()
                        .accessibilityIdentifier("panel.brand")

                    VStack(spacing: 6) {
                        Text(title)
                            .font(.largeTitle.bold())
                            .fontDesign(.rounded)
                            .foregroundStyle(palette.ink)
                            .multilineTextAlignment(.center)
                            .accessibilityAddTraits(.isHeader)
                        Text(subtitle)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(palette.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 20)
                .padding(.bottom, 18)

                content
            }
            .padding(.horizontal, NativeDesign.heroPage)
            .padding(.vertical, 20)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
            .frame(minHeight: max(0, proxy.size.height - 40) * 0.92)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollBounceBehavior(.basedOnSize)
        }
        .background { NativeBackground(scenic: true) }
    }
}

private struct AuthenticationBrandMark: View {
    @Environment(\.native) private var palette
    @Environment(\.panelBranding) private var branding
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)

        ZStack {
            Circle()
                .fill(RadialGradient(
                    colors: [palette.glow.opacity(scheme == .dark ? 0.22 : 0.6), palette.glow.opacity(0)],
                    center: .center, startRadius: 4, endRadius: 80
                ))
                .frame(width: 170, height: 170)

            Color.clear
                .frame(width: 88, height: 88)
                .glassEffect(.regular.tint(palette.glow.opacity(scheme == .dark ? 0.06 : 0.18)), in: shape)
                .overlay {
                    PanelBrandIcon(size: 44)
                }
                .shadow(color: palette.ember.opacity(scheme == .dark ? 0.12 : 0.22), radius: 18, x: 0, y: 10)
        }
        .frame(height: 112)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(branding.name)
    }
}

private struct AuthField<Content: View>: View {
    @Environment(\.native) private var palette
    var title: String
    var systemImage: String
    var content: Content

    init(_ title: String, systemImage: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.systemImage = systemImage
        self.content = content()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: systemImage)
                .font(.body.weight(.medium))
                .foregroundStyle(palette.tint)
                .frame(width: 22)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.caption.weight(.semibold))
                    .foregroundStyle(palette.secondary)
                    .accessibilityHidden(true)

                content
                    .font(.body)
                    .foregroundStyle(palette.ink)
                    .frame(minHeight: 36)
            }
        }
        .padding(.vertical, 6)
    }
}
