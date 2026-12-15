import Foundation
import SwiftUI

enum DiagnosisSubject: Sendable {
    case forward(Int64), tunnel(Int64)

    var path: String {
        switch self {
        case .forward: "forward/diagnose"
        case .tunnel: "tunnel/diagnose"
        }
    }

    var body: [String: Int64] {
        switch self {
        case .forward(let id): ["forwardId": id]
        case .tunnel(let id): ["tunnelId": id]
        }
    }
}

struct DiagnosticProbe: Decodable, Sendable {
    let success: Bool
    let diagnosing: Bool?
    let description: String
    let nodeName: String
    let targetIp: String
    let targetPort: Int?
    let message: String?
    let averageTime: Double?
    let packetLoss: Double?

    var endpoint: String {
        guard let targetPort, targetPort > 0 else { return targetIp }
        return targetIp.contains(":") && !targetIp.hasPrefix("[")
            ? "[\(targetIp)]:\(targetPort)" : "\(targetIp):\(targetPort)"
    }

    var quality: String? {
        guard success, let averageTime, let packetLoss else { return nil }
        if averageTime < 30, packetLoss == 0 { return "优秀" }
        if averageTime < 50, packetLoss == 0 { return "很好" }
        if averageTime < 100, packetLoss < 1 { return "良好" }
        if averageTime < 150, packetLoss < 2 { return "一般" }
        if averageTime < 200, packetLoss < 5 { return "较差" }
        return "很差"
    }
}

struct DiagnosticProgress: Decodable, Sendable {
    let total: Int
    let completed: Int
    let success: Int
    let failed: Int
}

enum DiagnosticEvent: Decodable, Sendable {
    case start(Int, [DiagnosticProbe])
    case probe(Int, DiagnosticProbe, DiagnosticProgress)
    case done(DiagnosticProgress, timedOut: Bool)
    case issue(String)
    case ignored

    private enum Keys: String, CodingKey { case type, data }

    init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: Keys.self)
        switch try fields.decode(String.self, forKey: .type) {
        case "start":
            struct Start: Decodable {
                let total: Int
                let items: [DiagnosticProbe]?
            }
            let event = try fields.decode(Start.self, forKey: .data)
            self = .start(event.total, event.items ?? [])
        case "item":
            struct Item: Decodable {
                let index: Int
                let result: DiagnosticProbe
                let progress: DiagnosticProgress
            }
            let event = try fields.decode(Item.self, forKey: .data)
            self = .probe(event.index, event.result, event.progress)
        case "done":
            struct Done: Decodable {
                let progress: DiagnosticProgress
                let timedOut: Bool
            }
            let event = try fields.decode(Done.self, forKey: .data)
            self = .done(event.progress, timedOut: event.timedOut)
        case "error":
            struct Issue: Decodable { let message: String }
            let event = try fields.decode(Issue.self, forKey: .data)
            self = .issue(event.message)
        default:
            self = .ignored
        }
    }
}

extension PanelAPI {
    private struct CompletedDiagnosis: Decodable {
        let results: [DiagnosticProbe]
    }

    func diagnose(
        _ subject: DiagnosisSubject, receive: @MainActor @Sendable (DiagnosticEvent) -> Void
    ) async throws {
        let request = try makeRequest(
            "\(subject.path)/stream", method: "POST", body: JSONEncoder().encode(subject.body),
            accept: "application/x-ndjson, application/json", timeout: 120
        )
        let (bytes, rawResponse) = try await Self.transport.bytes(for: request)
        guard let response = rawResponse as? HTTPURLResponse else { throw PanelError.invalidResponse }
        if response.statusCode == 401 { throw PanelError.http(401) }

        if response.statusCode == 404 || response.statusCode == 405 {
            try await completeDiagnosis(subject, receive: receive)
            return
        }

        guard response.mimeType == "application/x-ndjson" else {
            var data = Data()
            for try await byte in bytes { data.append(byte) }
            do {
                let result: CompletedDiagnosis = try require(decodeEnvelope(data, status: response.statusCode))
                await report(result, receive: receive)
            } catch PanelError.api(_, let message) where message.contains("不支持流式响应") {
                try await completeDiagnosis(subject, receive: receive)
            }
            return
        }

        guard (200..<300).contains(response.statusCode) else { throw PanelError.http(response.statusCode) }
        let decoder = JSONDecoder()
        for try await line in bytes.lines where !line.isEmpty {
            try Task.checkCancellation()
            let event = try decoder.decode(DiagnosticEvent.self, from: Data(line.utf8))
            if case .issue(let message) = event { throw PanelError.api(-1, message) }
            await receive(event)
            if case .done = event { return }
        }
        throw PanelError.invalidInput("诊断连接已结束，已收到的结果仍可查看。")
    }

    private func completeDiagnosis(
        _ subject: DiagnosisSubject, receive: @MainActor @Sendable (DiagnosticEvent) -> Void
    ) async throws {
        let result: CompletedDiagnosis = try require(await post(subject.path, body: subject.body, timeout: 120))
        await report(result, receive: receive)
    }

    @MainActor
    private func report(_ completed: CompletedDiagnosis, receive: @MainActor @Sendable (DiagnosticEvent) -> Void) {
        let total = completed.results.count
        receive(.start(total, []))
        var successful = 0
        for (index, probe) in completed.results.enumerated() {
            successful += probe.success ? 1 : 0
            receive(.probe(index, probe, DiagnosticProgress(
                total: total, completed: index + 1, success: successful, failed: index + 1 - successful
            )))
        }
        receive(.done(
            DiagnosticProgress(total: total, completed: total, success: successful, failed: total - successful),
            timedOut: false
        ))
    }
}

struct DiagnosisScreen: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.native) private var palette

    let session: PanelSession
    let subject: DiagnosisSubject
    let title: String

    @State private var probes: [Int: DiagnosticProbe] = [:]
    @State private var progress: DiagnosticProgress?
    @State private var waiting = true
    @State private var error: String?
    @State private var revision = 0

    var body: some View {
        NavigationStack {
            ManagementForm(title: "诊断 · \(title)") {
                Section {
                    if waiting {
                        if let progress, progress.total > 0 {
                            let fraction = Double(progress.completed) / Double(progress.total)
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("已完成 \(progress.completed) / \(progress.total)")
                                        .font(.subheadline.weight(.medium).monospacedDigit())
                                        .foregroundStyle(palette.ink)
                                    Spacer(minLength: 8)
                                    Text(fraction.formatted(.percent.precision(.fractionLength(0))))
                                        .font(.system(.subheadline, design: .rounded).weight(.semibold).monospacedDigit())
                                        .foregroundStyle(palette.tint)
                                        .contentTransition(.numericText())
                                }
                                NativeMeter(value: fraction, tint: palette.tint)
                            }
                            .padding(.vertical, 4)
                            .accessibilityElement(children: .combine)
                        } else {
                            NativeLoading(title: "正在准备诊断", minHeight: 90)
                        }
                    }
                    if let progress {
                        HStack(spacing: 8) {
                            MonitorFigureTile(
                                title: "成功", value: progress.success.formatted(),
                                systemImage: "checkmark", tint: NativeDesign.positive
                            )
                            MonitorFigureTile(
                                title: "失败", value: progress.failed.formatted(),
                                systemImage: "xmark", tint: progress.failed > 0 ? NativeDesign.critical : NativeDesign.slate
                            )
                        }
                        .padding(.vertical, 4)
                    }
                    if probes.isEmpty && !waiting && error == nil {
                        Text("暂无诊断项目").foregroundStyle(palette.secondary)
                    }
                    if let error { NativeMessage(text: error) }
                }
                if !probes.isEmpty {
                    Section("诊断结果") {
                        ForEach(probes.keys.sorted(), id: \.self) { index in
                            if let probe = probes[index] { probeRow(probe) }
                        }
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("重新诊断", systemImage: "arrow.clockwise") { revision += 1 }.disabled(waiting)
                }
            }
            .task(id: revision) { await run() }
        }
    }

    private func probeRow(_ probe: DiagnosticProbe) -> some View {
        let pending = probe.diagnosing == true
        let icon = pending ? "clock" : (probe.success ? "checkmark" : "xmark")
        let tone = pending ? NativeDesign.caution : (probe.success ? NativeDesign.positive : NativeDesign.critical)

        return HStack(alignment: .top, spacing: 13) {
            NativeIconBadge(systemImage: icon, tint: tone, size: 34, style: .soft)
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(probe.description).font(.body.weight(.medium)).foregroundStyle(palette.ink)
                    Spacer(minLength: 4)
                    if !pending {
                        NativeStatusBadge(title: probe.success ? "成功" : "失败", color: tone)
                    }
                }
                Text("\(probe.nodeName) → \(probe.endpoint)")
                    .font(.caption.monospaced())
                    .foregroundStyle(palette.secondary)
                    .textSelection(.enabled)
                if let average = probe.averageTime, let loss = probe.packetLoss {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("\(average.formatted(.number.precision(.fractionLength(1)))) ms")
                            .font(.system(.subheadline, design: .rounded).weight(.semibold).monospacedDigit())
                            .foregroundStyle(palette.ink)
                        Text("丢包 \(loss.formatted())%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(palette.secondary)
                        if let quality = probe.quality {
                            Text(quality)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(qualityColor(quality))
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .background(qualityColor(quality).opacity(0.13), in: Capsule())
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("平均 \(average.formatted(.number.precision(.fractionLength(1)))) ms · 丢包 \(loss.formatted())%" + (probe.quality.map { " · \($0)" } ?? ""))
                }
                if pending && !waiting {
                    Text("未返回结果").font(.caption).foregroundStyle(palette.secondary)
                } else if let message = probe.message, !message.isEmpty {
                    Text(message).font(.caption).foregroundStyle(probe.success ? palette.secondary : NativeDesign.critical)
                }
            }
        }
        .font(.subheadline)
        .padding(.vertical, 6)
    }

    private func qualityColor(_ quality: String) -> Color {
        switch quality {
        case "优秀", "很好": NativeDesign.positive
        case "良好": NativeDesign.teal
        case "一般": NativeDesign.caution
        default: NativeDesign.critical
        }
    }

    private func run() async {
        waiting = true
        progress = nil
        probes = [:]
        error = nil
        defer { waiting = false }
        do {
            try await session.api.diagnose(subject) { event in
                switch event {
                case .start(let total, let items):
                    progress = DiagnosticProgress(total: total, completed: 0, success: 0, failed: 0)
                    probes = Dictionary(uniqueKeysWithValues: items.enumerated().map { ($0.offset, $0.element) })
                case .probe(let index, let result, let summary):
                    probes[index] = result
                    progress = summary
                case .done(let summary, let timedOut):
                    progress = summary
                    if timedOut { error = "部分诊断超时，请查看已返回的结果。" }
                case .issue, .ignored: break
                }
            }
        } catch {
            self.error = store.message(for: error, session: session)
        }
    }
}
