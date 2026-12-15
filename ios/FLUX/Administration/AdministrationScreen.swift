import SwiftUI

struct AdministrationScreen: View {
    @Environment(\.native) private var palette
    let session: PanelSession

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                NativeSectionTitle(title: "访问与权限")
                NativePanel(padding: 0) {
                    VStack(spacing: 0) {
                        link("用户管理", subtitle: "账户、配额与有效期", systemImage: "person.2.fill", tint: NativeDesign.info) {
                            UsersScreen(session: session)
                        }
                        NativeDivider(inset: 63)
                        link("分组权限", subtitle: "按分组授权隧道与用户", systemImage: "person.2.badge.gearshape.fill", tint: NativeDesign.violet) {
                            GroupsScreen(session: session)
                        }
                        NativeDivider(inset: 63)
                        link("限速策略", subtitle: "带宽与连接数限制", systemImage: "speedometer", tint: NativeDesign.teal) {
                            SpeedLimitsScreen(session: session)
                        }
                    }
                }

                NativeSectionTitle(title: "网络资源").padding(.top, 10)
                NativePanel(padding: 0) {
                    VStack(spacing: 0) {
                        link("节点管理", subtitle: "节点状态、续费与升级", systemImage: "server.rack", tint: NativeDesign.positive) {
                            ManagedNodesScreen(session: session)
                        }
                        NativeDivider(inset: 63)
                        link("隧道管理", subtitle: "入口、出口与转发链", systemImage: "point.3.connected.trianglepath.dotted", tint: palette.ember) {
                            TunnelsScreen(session: session)
                        }
                        NativeDivider(inset: 63)
                        link("面板共享", subtitle: "与其他面板共享资源", systemImage: "arrow.left.arrow.right.circle.fill", tint: NativeDesign.rose) {
                            PanelSharingScreen(session: session)
                        }
                    }
                }

                NativeSectionTitle(title: "系统").padding(.top, 10)
                NativePanel(padding: 0) {
                    link("面板设置", subtitle: "品牌、安全、备份与升级", systemImage: "gearshape.fill", tint: NativeDesign.slate) {
                        PanelSettingsScreen(session: session)
                    }
                }
            }
            .padding(NativeDesign.page)
            .frame(maxWidth: 580)
            .frame(maxWidth: .infinity)
        }
        .background { NativeBackground() }
        .navigationTitle("管理")
    }

    private func link<Destination: View>(
        _ title: String, subtitle: String, systemImage: String, tint: Color,
        @ViewBuilder destination: () -> Destination
    ) -> some View {
        NavigationLink(destination: destination) {
            NativeRowLabel(title: title, subtitle: subtitle, systemImage: systemImage, tint: tint)
        }
        .buttonStyle(.plain)
    }
}
