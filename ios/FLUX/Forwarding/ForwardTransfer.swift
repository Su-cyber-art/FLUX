import CoreFoundation
import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum ForwardImportFormat: String, CaseIterable, Identifiable {
    case flux = "FLVX"
    case ny = "NY JSON"
    var id: Self { self }
}

struct ForwardImportEntry {
    let name: String
    let targets: [String]
    let port: Int?

    func payload(for tunnel: TunnelChoice) throws -> ForwardInput {
        if let port, let range = tunnel.portRange, !range.contains(port) {
            throw PanelError.invalidInput("端口 \(port) 超出 \(range.lowerBound)–\(range.upperBound) 的范围。")
        }
        return ForwardInput(
            id: nil, name: name, tunnelId: tunnel.id, inPort: port, inIp: nil,
            remoteAddr: targets.joined(separator: ","), strategy: .fifo
        )
    }
}

enum ForwardTransfer {
    struct Row {
        let text: String
        let result: Result<ForwardImportEntry, any Error>
    }

    static func rows(_ input: String, format: ForwardImportFormat) -> [Row] {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        if format == .flux {
            return trimmed.split(whereSeparator: \.isNewline).map(String.init).map { line in
                Row(text: line, result: Result {
                    let columns = line.split(separator: "|", omittingEmptySubsequences: false)
                    guard columns.count >= 2 else {
                        throw PanelError.invalidInput("格式为目标地址|规则名称|入口端口。")
                    }
                    return try entry(
                        name: String(columns[1]), targetText: String(columns[0]),
                        portText: columns.count > 2 ? String(columns[2]) : ""
                    )
                })
            }
        }

        // NY exports can be a JSON array, a JSON object, or objects concatenated in a text file.
        if let list = try? JSONSerialization.jsonObject(with: Data(trimmed.utf8)) as? [Any] {
            return list.enumerated().map { index, object in
                Row(text: "第 \(index + 1) 项", result: Result { try nyItem(object) })
            }
        }
        return jsonRecords(trimmed).map { piece in
            Row(text: piece, result: Result {
                let object: Any
                do {
                    object = try JSONSerialization.jsonObject(with: Data(piece.utf8))
                } catch {
                    throw PanelError.invalidInput("无法读取此项 JSON。")
                }
                return try nyItem(object)
            })
        }
    }

    static func export(_ rules: [ForwardRule]) -> String {
        rules.map {
            "\($0.targets.joined(separator: ","))|\($0.name)|\($0.inPort.map(String.init) ?? "")"
        }.joined(separator: "\n")
    }

    private static func entry(name rawName: String, targetText: String, portText: String) throws -> ForwardImportEntry {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw PanelError.invalidInput("规则名称不能为空。") }
        return try ForwardImportEntry(
            name: name, targets: ForwardText.validateTargets(targetText), port: ForwardText.port(portText)
        )
    }

    private static func nyItem(_ raw: Any) throws -> ForwardImportEntry {
        guard let fields = raw as? [String: Any] else { throw PanelError.invalidInput("此项应为 JSON 对象。") }
        func first(_ keys: [String]) -> Any? { keys.compactMap { fields[$0] }.first }

        guard let name = first(["name", "forward_name", "forwardName"]) as? String else {
            throw PanelError.invalidInput("缺少规则名称 name。")
        }
        let dest = first(["dest", "dst", "target", "targets"])
        let targetText: String
        if let text = dest as? String {
            targetText = text
        } else if let values = dest as? [String], values.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            targetText = values.joined(separator: ",")
        } else {
            throw PanelError.invalidInput("dest 应为地址文本或地址数组。")
        }
        let portText: String
        switch first(["listen_port", "listenPort", "port", "in_port", "inPort"]) {
        case nil, is NSNull:
            portText = ""
        case let value as NSNumber where CFGetTypeID(value) != CFBooleanGetTypeID():
            guard let integer = Int(exactly: value.doubleValue) else {
                throw PanelError.invalidInput("listen_port 应为整数。")
            }
            portText = String(integer)
        case let value as String:
            portText = value
        default:
            throw PanelError.invalidInput("listen_port 应为整数。")
        }
        return try entry(name: name, targetText: targetText, portText: portText)
    }

    private static func jsonRecords(_ input: String) -> [String] {
        var records: [String] = []
        var depth = 0
        var quoted = false
        var escape = false
        var start: String.Index?
        var cursor = input.startIndex

        func appendResidual(until end: String.Index) {
            let residual = input[cursor..<end].trimmingCharacters(in: .whitespacesAndNewlines)
            if !residual.isEmpty { records.append(residual) }
        }

        for index in input.indices {
            let character = input[index]
            if escape {
                escape = false
                continue
            }
            if quoted {
                if character == "\\" { escape = true }
                else if character == "\"" { quoted = false }
                continue
            }
            if character == "\"" { quoted = true }
            else if character == "{" {
                if depth == 0 {
                    appendResidual(until: index)
                    start = index
                }
                depth += 1
            } else if character == "}", depth > 0 {
                depth -= 1
                if depth == 0, let lower = start {
                    records.append(String(input[lower...index]))
                    cursor = input.index(after: index)
                    start = nil
                }
            }
        }
        appendResidual(until: input.endIndex)
        return records
    }
}

struct PanelTextDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }
    var text: String

    init(_ text: String) { self.text = text }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents,
              let text = String(data: data, encoding: .utf8) else {
            throw PanelError.invalidInput("文件应使用 UTF-8 编码。")
        }
        self.text = text
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

struct ForwardImportEditor: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let session: PanelSession
    let onChanged: () async -> Void

    @State private var format = ForwardImportFormat.flux
    @State private var choices: [TunnelChoice]?
    @State private var tunnelId: Int64?
    @State private var text = ""
    @State private var error: String?
    @State private var working = false
    @State private var choosingFile = false
    @State private var reload = 0
    @State private var results: [ImportResult] = []

    private struct ImportResult: Identifiable {
        let id: Int
        let title: String
        let text: String
        let success: Bool
    }

    var body: some View {
        NavigationStack {
            ManagementForm(title: "导入规则") {
                Section {
                    Picker("格式", selection: $format) {
                        ForEach(ForwardImportFormat.allCases) { Text($0.rawValue).tag($0) }
                    }
                    if let choices {
                        Picker("导入到", selection: $tunnelId) {
                            Text("选择隧道").tag(nil as Int64?)
                            ForEach(choices) { Text($0.name).tag(Optional($0.id)) }
                        }
                    } else if error == nil {
                        ProgressView("正在读取可用隧道")
                    } else {
                        Button("重试读取隧道") { reload += 1 }
                    }
                }
                .disabled(working)

                Section {
                    TextEditor(text: $text)
                        .frame(minHeight: 126)
                        .font(.system(.subheadline, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityLabel("导入内容")
                    Button("从文件读取", systemImage: "folder") { choosingFile = true }
                } header: {
                    Text("导入内容")
                } footer: {
                    Text(format == .flux
                         ? "每行填写目标地址|规则名称|入口端口。入口端口可省略。"
                         : "支持 NY JSON 对象、数组及连续对象。dest 为目标地址，listen_port 可省略。")
                }
                .disabled(working)

                if let error { FormNotice(text: error) }
                if working {
                    Section { ProgressView("正在导入，已处理 \(results.count) 项") }
                }
                if !results.isEmpty {
                    Section("成功 \(results.count(where: \.success)) 项，共 \(results.count) 项") {
                        ForEach(results) { item in
                            VStack(alignment: .leading, spacing: 4) {
                                Label(item.title, systemImage: item.success ? "checkmark.circle" : "exclamationmark.circle")
                                Text(item.text).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() }.disabled(working) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("导入", action: runImport)
                        .disabled(working || tunnelId == nil || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .interactiveDismissDisabled(working)
            .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.plainText, .json], onCompletion: read)
            .task(id: reload) {
                error = nil
                do {
                    choices = try await session.api.forwardTunnels()
                    if choices?.count == 1 { tunnelId = choices?.first?.id }
                } catch {
                    self.error = store.message(for: error, session: session)
                }
            }
        }
    }

    private func read(_ result: Result<URL, any Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            text = try String(contentsOf: url, encoding: .utf8)
            if url.pathExtension.lowercased() == "json" { format = .ny }
            error = nil
        } catch {
            self.error = SessionStore.message(for: error)
        }
    }

    private func runImport() {
        guard !working, let target = choices?.first(where: { $0.id == tunnelId }) else { return }
        let rows = ForwardTransfer.rows(text, format: format)
        guard !rows.isEmpty else { return }

        working = true
        error = nil
        results = []
        Task {
            defer { working = false }
            for (index, row) in rows.enumerated() {
                do {
                    let record = try row.result.get()
                    let warnings = try await session.api.saveForward(record.payload(for: target))
                    results.append(ImportResult(
                        id: index, title: record.name,
                        text: warnings.isEmpty ? "导入成功。" : warnings.joined(separator: "\n"),
                        success: true
                    ))
                } catch {
                    guard let message = store.message(for: error, session: session) else { break }
                    results.append(ImportResult(
                        id: index, title: "第 \(index + 1) 项",
                        text: "\(message)\n\(row.text)", success: false
                    ))
                }
            }
            if results.contains(where: \.success) { await onChanged() }
        }
    }
}

struct ForwardExportView: View {
    @Environment(\.dismiss) private var dismiss
    let rules: [ForwardRule]

    @State private var tunnelId: Int64?
    @State private var exporting = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            ManagementForm(title: "导出规则") {
                Section {
                    Picker("隧道", selection: $tunnelId) {
                        Text("选择隧道").tag(nil as Int64?)
                        ForEach(tunnels, id: \.id) { tunnel in
                            Text(tunnel.name).tag(Optional(tunnel.id))
                        }
                    }
                }
                if !text.isEmpty {
                    Section("FLVX 格式") {
                        Text(text).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                    }
                    Section {
                        Button("复制规则数据", systemImage: "doc.on.doc") {
                            UIPasteboard.general.string = text
                            message = "已复制。"
                        }
                        Button("存到文件", systemImage: "square.and.arrow.down") { exporting = true }
                        ShareLink(item: text) { Label("分享规则数据", systemImage: "square.and.arrow.up") }
                    }
                }
                if let message { FormNotice(text: message) }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
            .onAppear { if tunnels.count == 1 { tunnelId = tunnels.first?.id } }
            .fileExporter(
                isPresented: $exporting, document: PanelTextDocument(text), contentType: .plainText,
                defaultFilename: "flux-forwards"
            ) { result in
                switch result {
                case .success: message = "规则已保存。"
                case .failure(let error): message = SessionStore.message(for: error)
                }
            }
        }
    }

    private var text: String {
        guard let tunnelId else { return "" }
        return ForwardTransfer.export(rules.filter { $0.tunnelId == tunnelId })
    }

    private var tunnels: [(id: Int64, name: String)] {
        var seen: Set<Int64> = []
        return rules.compactMap { rule in
            guard let id = rule.tunnelId, seen.insert(id).inserted else { return nil }
            return (id, rule.tunnel)
        }
    }
}
