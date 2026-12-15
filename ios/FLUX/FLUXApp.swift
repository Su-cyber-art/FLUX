import SwiftUI

@main
struct FLUXApp: App {
    @State private var store = SessionStore()
    @AppStorage("flux.appearance") private var appearance = NativeAppearance.system

    var body: some Scene {
        WindowGroup {
            PanelRoot()
                .environment(store)
                .environment(\.panelBranding, store.branding)
                .environment(\.locale, Locale(identifier: "zh_CN"))
                .preferredColorScheme(appearance.colorScheme)
                .task(id: store.address) {
                    if let panel = try? PanelAPI.address(from: store.address) {
                        await store.loadBranding(panel: panel)
                    }
                }
        }
    }
}

private struct PanelRoot: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.native) private var palette

    var body: some View {
        Group {
            if let session = store.session {
                if session.account.requirePasswordChange == true {
                    ChangePasswordScreen(session: session, panelName: store.branding.name)
                } else {
                    PanelTabs(session: session)
                }
            } else {
                SignInScreen(address: store.address)
            }
        }
        .tint(palette.tint)
    }
}

private struct PanelTabs: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.panelBranding) private var branding

    let session: PanelSession

    @State private var selection: Page = .dashboard
    @State private var showingAccount = false
    @State private var administrationPath: [NodeRenewalFilter] = []

    private enum Page { case dashboard, forwards, monitor, administration }

    var body: some View {
        TabView(selection: $selection) {
            Tab("概览", systemImage: "gauge.with.dots.needle.67percent", value: .dashboard) {
                NavigationStack {
                    DashboardScreen(session: session, active: selection == .dashboard && scenePhase == .active) {
                        selection = .forwards
                    } openNodes: {
                        administrationPath = [.dueSoon]
                        selection = .administration
                    }
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button {
                                showingAccount = true
                            } label: {
                                HStack(spacing: 7) {
                                    PanelBrandIcon(size: 20)
                                    Text(branding.name).font(.headline).lineLimit(1)
                                }
                                .padding(.horizontal, 4)
                            }
                            .accessibilityLabel("面板与账号")
                        }
                    }
                }
            }
            Tab("转发", systemImage: "arrow.triangle.swap", value: .forwards) {
                ForwardsScreen(session: session)
            }
            Tab("监控", systemImage: "waveform.path.ecg", value: .monitor) {
                MonitorTab(session: session, active: selection == .monitor && scenePhase == .active)
            }
            if session.account.roleId == 0 {
                Tab("管理", systemImage: "square.grid.2x2", value: .administration) {
                    NavigationStack(path: $administrationPath) {
                        AdministrationScreen(session: session)
                            .navigationDestination(for: NodeRenewalFilter.self) { filter in
                                ManagedNodesScreen(session: session, filter: filter)
                            }
                    }
                }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .sheet(isPresented: $showingAccount) {
            AccountSheet(session: session, panelName: branding.name)
        }
    }
}

private struct AccountSheet: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.native) private var palette
    @Environment(\.panelBranding) private var branding

    let session: PanelSession
    let panelName: String

    @State private var error: String?

    private var isAdmin: Bool { session.account.roleId == 0 }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: NativeDesign.gap) {
                    profile

                    if let error { NativeCallout(text: error, tone: .critical) }

                    NativePanel(padding: 0) {
                        VStack(spacing: 0) {
                            infoRow("面板", value: panelName, systemImage: "rectangle.stack.fill", tint: palette.ember)
                            NativeDivider(inset: 63)
                            infoRow("地址", value: session.panel.absoluteString, systemImage: "link", tint: NativeDesign.info)
                        }
                    }

                    NativePanel(padding: 0) {
                        HStack(spacing: 13) {
                            NativeIconBadge(systemImage: "circle.lefthalf.filled", tint: NativeDesign.slate, size: 32, style: .soft)
                            Text("外观").foregroundStyle(palette.ink)
                            Spacer(minLength: 8)
                            NativeAppearancePicker()
                                .labelsHidden()
                                .pickerStyle(.menu)
                        }
                        .padding(.horizontal, NativeDesign.panelPadding)
                        .frame(minHeight: NativeDesign.rowHeight)
                    }

                    NativePanel(padding: 0) {
                        VStack(spacing: 0) {
                            NavigationLink {
                                ChangePasswordScreen(session: session, panelName: panelName)
                            } label: {
                                NativeRowLabel(title: "修改账号与密码", systemImage: "key.fill", tint: NativeDesign.caution)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("account.changeCredentials")
                            NativeDivider(inset: 63)
                            NavigationLink {
                                PasskeysScreen(session: session)
                            } label: {
                                NativeRowLabel(title: "通行证密钥", systemImage: "person.badge.key.fill", tint: NativeDesign.info)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Button(role: .destructive) {
                        do {
                            try store.signOut()
                            dismiss()
                        } catch {
                            self.error = SessionStore.message(for: error)
                        }
                    } label: {
                        Label("退出登录", systemImage: "rectangle.portrait.and.arrow.right")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.large)
                    .tint(NativeDesign.critical)
                    .padding(.top, 6)
                    .accessibilityIdentifier("account.signOut")

                    if !branding.hidesCredit {
                        Text("Powered by FLVX").font(.caption2.weight(.medium)).foregroundStyle(palette.tertiary)
                            .padding(.top, 4)
                    }
                }
                .padding(NativeDesign.page)
            }
            .background { NativeBackground() }
            .navigationTitle("面板与账号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private var profile: some View {
        VStack(spacing: 10) {
            Text(String(session.account.name.prefix(1)).uppercased())
                .font(.display(34, weight: .bold))
                .foregroundStyle(NativeDesign.actionInk)
                .frame(width: 80, height: 80)
                .background {
                    Circle().fill(LinearGradient(
                        colors: [palette.glow, palette.ember],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ))
                }
                .overlay { Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1) }
                .shadow(color: palette.ember.opacity(0.35), radius: 16, x: 0, y: 8)
                .accessibilityHidden(true)

            Text(session.account.name)
                .font(.title2.bold())
                .fontDesign(.rounded)
                .foregroundStyle(palette.ink)

            NativeStatusBadge(
                title: isAdmin ? "管理员" : "成员",
                color: isAdmin ? palette.tint : NativeDesign.info
            )
            .accessibilityLabel("角色 \(isAdmin ? "管理员" : "成员")")
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
        .padding(.bottom, 6)
    }

    private func infoRow(_ title: String, value: String, systemImage: String, tint: Color) -> some View {
        HStack(spacing: 13) {
            NativeIconBadge(systemImage: systemImage, tint: tint, size: 32, style: .soft)
            Text(title).foregroundStyle(palette.ink)
            Spacer(minLength: 12)
            Text(value)
                .font(.subheadline)
                .foregroundStyle(palette.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
        }
        .padding(.horizontal, NativeDesign.panelPadding)
        .frame(minHeight: NativeDesign.rowHeight)
        .accessibilityElement(children: .combine)
    }
}

enum PageLoad<Value> {
    case loading
    case loaded(Value)
    case failed(String)
}

struct RetryPanel: View {
    @Environment(\.native) private var palette
    let message: String
    let retry: () -> Void

    var body: some View {
        NativePanel {
            VStack(alignment: .leading, spacing: 14) {
                NativeCardHeader(title: "读取失败", systemImage: "exclamationmark.triangle.fill", tint: NativeDesign.caution)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(palette.secondary)
                    .accessibilityIdentifier("panel.message")
                Button(action: retry) {
                    Label("重试", systemImage: "arrow.clockwise")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
            }
        }
    }
}
