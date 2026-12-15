import SwiftUI

struct RemoteNodeUsageSection: View {
    let usage: RemoteNodeUsage?

    var body: some View {
        Section("共享用量") {
            if let usage {
                LabeledContent("共享 ID", value: String(usage.shareId))
                LabeledContent("累计流量", value: Traffic(Double(usage.currentFlow)).description)
                LabeledContent(
                    "流量上限", value: usage.maxBandwidth > 0 ? Traffic(Double(usage.maxBandwidth)).description : "不限"
                )
                LabeledContent("端口范围", value: "\(usage.portRangeStart)–\(usage.portRangeEnd)")
                LabeledContent("已用端口", value: "\(usage.usedPorts.count) / \(usage.portCount)")
                if let expires = PanelExpiry.date(usage.expiryTime) {
                    LabeledContent("共享有效期", value: expires.formatted(date: .abbreviated, time: .shortened))
                }
                if !usage.usedPorts.isEmpty {
                    Text(usage.usedPorts.map(String.init).joined(separator: "、"))
                        .font(.footnote.monospaced()).textSelection(.enabled)
                }
                if let error = usage.syncError { NativeMessage(text: error) }
                if usage.activeBindingNum > 0 {
                    Text("\(usage.activeBindingNum) 个绑定").font(.subheadline.weight(.semibold))
                }
                ForEach(usage.bindings) { binding in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(binding.tunnelName.isEmpty ? "隧道 \(binding.tunnelId)" : binding.tunnelName)
                            .font(.subheadline.weight(.semibold))
                        Text("\(binding.role) · 端口 \(binding.allocatedPort)").font(.caption)
                        if let updated = PanelExpiry.date(binding.updatedTime) {
                            Text(updated.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                Text("暂未获取到远程占用数据。").foregroundStyle(.secondary)
            }
        }
    }
}
