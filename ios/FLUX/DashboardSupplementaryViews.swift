import SwiftUI
import UIKit

struct DashboardAnnouncementCard: View {
    @Environment(\.native) private var palette

    let announcement: PanelAnnouncement
    let panel: URL
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            NativePanel {
                VStack(alignment: .leading, spacing: 12) {
                    NativeCardHeader(title: "公告", systemImage: "megaphone.fill", tint: palette.ember) {
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                            .foregroundStyle(palette.tertiary)
                    }
                    PanelMarkdown(source: announcement.content, panel: panel, excerpt: true)
                        .font(.subheadline).foregroundStyle(palette.secondary).lineLimit(4)
                        .padding(.leading, 40)
                }
            }
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier("dashboard.announcement")
    }
}

struct DashboardAnnouncementSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.native) private var palette

    let announcement: PanelAnnouncement
    let panel: URL
    let markSeen: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: NativeDesign.gap) {
                    HStack(spacing: 12) {
                        NativeIconBadge(systemImage: "megaphone.fill", tint: palette.ember, size: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("面板公告").font(.title3.weight(.bold)).foregroundStyle(palette.ink)
                            if let date = announcement.updateTime.flatMap(PanelExpiry.date) {
                                Text(date.formatted(date: .abbreviated, time: .shortened))
                                    .font(.footnote).foregroundStyle(palette.secondary)
                            }
                        }
                    }
                    .padding(.horizontal, 4)

                    NativePanel {
                        PanelMarkdown(source: announcement.content, panel: panel)
                            .foregroundStyle(palette.ink)
                            .textSelection(.enabled)
                    }
                }
                .padding(NativeDesign.page)
            }
            .background { NativeBackground() }
            .navigationTitle("公告")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("不再弹出") {
                        markSeen()
                        dismiss()
                    }
                    .accessibilityIdentifier("dashboard.announcement.seen")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

struct DashboardExpiryCard: View {
    @Environment(\.native) private var palette

    let messages: [String]
    let dismiss: () -> Void

    var body: some View {
        NativePanel {
            VStack(alignment: .leading, spacing: 10) {
                NativeCardHeader(title: "有效期提醒", systemImage: "clock.badge.exclamationmark.fill", tint: NativeDesign.caution) {
                    Button("关闭提醒", systemImage: "xmark", action: dismiss)
                        .labelStyle(.iconOnly)
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(palette.secondary)
                        .frame(width: 30, height: 30)
                        .background(palette.well.opacity(0.8), in: Circle())
                        .frame(minWidth: 44, minHeight: 44)
                }
                ForEach(messages.indices, id: \.self) { index in
                    Text(messages[index]).font(.subheadline).foregroundStyle(palette.secondary)
                        .padding(.leading, 40)
                }
            }
        }
    }
}

struct DashboardRenewalCard: View {
    @Environment(\.native) private var palette
    let reminders: [DashboardRenewal]
    let openNodes: () -> Void

    var body: some View {
        NativePanel {
            VStack(alignment: .leading, spacing: 12) {
                NativeCardHeader(title: "节点到期提醒", systemImage: "calendar.badge.clock", tint: NativeDesign.caution) {
                    NativeCountPill(count: reminders.count)
                }
                ForEach(reminders.prefix(6)) { item in
                    NativeDivider()
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "server.rack")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(NativeDesign.caution)
                            .frame(width: 26, height: 26)
                            .background(NativeDesign.caution.opacity(0.12), in: Circle())
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(item.name).font(.subheadline.weight(.semibold)).foregroundStyle(palette.ink)
                                Spacer(minLength: 6)
                                Text(item.status).font(.caption.weight(.semibold)).foregroundStyle(NativeDesign.caution)
                            }
                            Text("\(PanelExpiry.title(item.due)) · \(item.cycle.title)")
                                .font(.footnote).foregroundStyle(palette.secondary)
                            if let remark = item.remark, !remark.isEmpty {
                                Text(remark).font(.caption).foregroundStyle(palette.secondary)
                            }
                        }
                    }
                }
                if reminders.count > 6 {
                    Text("另有 \(reminders.count - 6) 个节点").font(.footnote).foregroundStyle(palette.secondary)
                }
                Button(action: openNodes) {
                    Label("查看节点管理", systemImage: "arrow.right")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                .controlSize(.large)
                .accessibilityIdentifier("dashboard.openNodes")
            }
        }
    }
}

struct DashboardTunnelAccessCard: View {
    @Environment(\.native) private var palette

    let tunnels: [DashboardTunnelPermission]
    let forwards: [ForwardRule]

    var body: some View {
        NativePanel {
            LazyVStack(alignment: .leading, spacing: 12) {
                NativeCardHeader(title: "隧道权限", systemImage: "point.3.connected.trianglepath.dotted", tint: NativeDesign.teal) {
                    NativeCountPill(count: tunnels.count)
                }
                if tunnels.isEmpty {
                    Text("暂无隧道权限").font(.subheadline).foregroundStyle(palette.secondary)
                } else {
                    let matching = Dictionary(grouping: forwards, by: \.tunnelId)
                    ForEach(tunnels) { tunnel in
                        NativeDivider()
                        tunnelRow(tunnel, rules: matching[tunnel.tunnelId]?.count ?? 0)
                    }
                }
            }
        }
    }

    private func tunnelRow(_ tunnel: DashboardTunnelPermission, rules: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(tunnel.tunnelName).font(.subheadline.weight(.semibold)).foregroundStyle(palette.ink)
                Text("\(tunnel.tunnelFlow == 1 ? "单向计费" : "双向计费") · \(PanelExpiry.title(tunnel.expires)) · \(tunnel.flowResetTime > 0 ? "每月 \(tunnel.flowResetTime) 日重置" : "不自动重置")")
                    .font(.caption).foregroundStyle(palette.secondary)
            }

            usage("流量", value: "\(Traffic(tunnel.used).description) / \(tunnel.allowance.title)",
                  fraction: tunnel.allowance.bytes.flatMap { $0 > 0 ? tunnel.used / $0 : nil })
                .accessibilityLabel("隧道流量配额")
            usage("规则", value: "\(rules) / \(tunnel.num == 99_999 ? "不限" : tunnel.num.formatted())",
                  fraction: tunnel.num != 99_999 && tunnel.num > 0 ? Double(rules) / Double(tunnel.num) : nil)
                .accessibilityLabel("隧道规则配额")
        }
    }

    private func usage(_ title: String, value: String, fraction: Double?) -> some View {
        VStack(spacing: 5) {
            HStack {
                Text(title).foregroundStyle(palette.secondary)
                Spacer()
                Text(value).foregroundStyle(palette.ink)
            }
            .font(.footnote.monospacedDigit())
            if let fraction { NativeMeter(value: fraction, height: 5) }
        }
        .accessibilityElement(children: .combine)
    }
}

struct DashboardAddressList: Identifiable {
    let id = UUID()
    let title: String
    let addresses: [String]
}

struct DashboardForwardCard: View {
    @Environment(\.native) private var palette

    let forwards: [ForwardRule]
    let openForwards: () -> Void
    let openAddresses: (String, [String]) -> Void

    var body: some View {
        NativePanel {
            LazyVStack(alignment: .leading, spacing: 12) {
                NativeCardHeader(title: "转发规则", systemImage: "arrow.left.arrow.right", tint: palette.ember) {
                    Button("管理", action: openForwards)
                        .font(.footnote.weight(.semibold))
                        .buttonStyle(.glass)
                        .controlSize(.small)
                }
                if forwards.isEmpty {
                    Text("还没有转发规则").font(.subheadline).foregroundStyle(palette.secondary)
                } else {
                    let groups = OrderedForwardGroups(rules: forwards, order: [:])
                    ForEach(groups.sections) { group in
                        HStack(spacing: 6) {
                            Text(group.name).font(.caption.weight(.semibold)).foregroundStyle(palette.secondary)
                            Rectangle().fill(palette.hairline).frame(height: 0.5)
                        }
                        .padding(.top, 4)
                        ForEach(group.rules) { forward in row(forward) }
                    }
                }
            }
        }
    }

    private func row(_ forward: ForwardRule) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                NativeStatusDot(color: forward.isRunning ? NativeDesign.positive : palette.tertiary, size: 7)
                Text(forward.name).font(.subheadline.weight(.semibold)).foregroundStyle(palette.ink)
                Spacer(minLength: 5)
                Text(Traffic(forward.directTraffic).description)
                    .font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(palette.secondary)
            }
            VStack(spacing: 4) {
                address("入口", forward.entries, systemImage: "arrow.down.right")
                address("目标", forward.targets, systemImage: "arrow.up.right")
            }
            .padding(.leading, 15)
        }
        .padding(.vertical, 2)
    }

    private func address(_ title: String, _ addresses: [String], systemImage: String) -> some View {
        Button {
            openAddresses("\(title)地址", addresses)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(palette.tint)
                    .frame(width: 14)
                Text(addresses.first ?? "—").lineLimit(1).monospaced().foregroundStyle(palette.ink.opacity(0.85))
                if addresses.count > 1 {
                    Text("+\(addresses.count - 1)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(palette.tint)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(palette.tint.opacity(0.12), in: Capsule())
                }
                Spacer(minLength: 0)
                if !addresses.isEmpty {
                    Image(systemName: addresses.count > 1 ? "list.bullet" : "doc.on.doc")
                        .imageScale(.small).foregroundStyle(palette.tertiary)
                }
            }
            .font(.caption)
            .padding(.horizontal, 10)
            .frame(minHeight: 32)
            .background(palette.well.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .disabled(addresses.isEmpty)
        .accessibilityLabel("\(title)地址 \(addresses.first ?? "无")")
        .accessibilityHint(addresses.count > 1 ? "查看并复制所有地址" : "复制地址")
    }
}

struct DashboardAddressSheet: View {
    @Environment(\.dismiss) private var dismiss
    let selection: DashboardAddressList

    @State private var copied: String?

    var body: some View {
        NavigationStack {
            ManagementForm(title: selection.title) {
                Section {
                    ForEach(Array(selection.addresses.enumerated()), id: \.offset) { _, address in
                        Button {
                            UIPasteboard.general.string = address
                            copied = "已复制地址。"
                        } label: {
                            Label(address, systemImage: "doc.on.doc").monospaced()
                        }
                    }
                }
                Section {
                    Button("复制全部", systemImage: "doc.on.doc") {
                        UIPasteboard.general.string = selection.addresses.joined(separator: "\n")
                        copied = "已复制所有地址。"
                    }
                    if let copied { NativeMessage(text: copied) }
                }
            }
            .sensoryFeedback(.success, trigger: copied)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
        }
    }
}
