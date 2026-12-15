import SwiftUI
import UniformTypeIdentifiers

struct BackupScreen: View {
    @Environment(SessionStore.self) private var store
    let session: PanelSession

    @State private var storage: PageLoad<PanelStorageSummary> = .loading
    @State private var exportScopes = Set(BackupScope.allCases)
    @State private var restoreScopes: Set<BackupScope> = []
    @State private var incoming: Archive?
    @State private var report: Restore?
    @State private var file: BackupDocument?
    @State private var filename = ""
    @State private var choosingFile = false
    @State private var savingFile = false
    @State private var confirming = false
    @State private var working = false
    @State private var notice: String?

    private struct Archive {
        let name: String
        let contents: PanelBackup
    }

    private struct Restore {
        let scopes: [BackupScope]
        let report: BackupRestoreReport
    }

    var body: some View {
        ManagementForm(title: "备份与恢复") {
            if let notice { FormNotice(text: notice) }
            storageSection
            Section("导出") {
                scopeSelection(available: Set(BackupScope.allCases), selection: $exportScopes)
                Button("导出 JSON 备份", systemImage: "square.and.arrow.up") { export() }
                    .disabled(exportScopes.isEmpty)
                    .accessibilityIdentifier("backup.export")
            }
            Section("恢复") {
                Button("选择 JSON 备份", systemImage: "doc.badge.plus") { choosingFile = true }
                    .accessibilityIdentifier("backup.choose")
                if let incoming {
                    LabeledContent("文件", value: incoming.name)
                    LabeledContent("备份版本", value: incoming.contents.version)
                    if let date = incoming.contents.exportedAt.flatMap(PanelExpiry.date) {
                        LabeledContent("导出时间", value: date.formatted(date: .abbreviated, time: .shortened))
                    }
                    if incoming.contents.scopes.isEmpty {
                        Text("备份中没有可恢复的数据。").foregroundStyle(.secondary)
                    } else {
                        scopeSelection(available: incoming.contents.scopes, selection: $restoreScopes)
                        Button("恢复所选数据", systemImage: "arrow.counterclockwise.circle") { confirming = true }
                            .disabled(restoreScopes.isEmpty)
                            .accessibilityIdentifier("backup.restore")
                    }
                }
            }
            if let report { result(report) }
            if working { Section { ProgressView("正在处理备份") } }
        }
        .disabled(working)
        .task { await loadStorage() }
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.json]) { selection in
            switch selection {
            case .success(let url): read(url)
            case .failure(let error): notice = SessionStore.message(for: error)
            }
        }
        .fileExporter(isPresented: $savingFile, document: file, contentType: .json, defaultFilename: filename) { receipt in
            file = nil
            switch receipt {
            case .success: notice = "备份已保存。"
            case .failure(let error): notice = SessionStore.message(for: error)
            }
        }
        .confirmationDialog("确认恢复备份", isPresented: $confirming, titleVisibility: .visible) {
            Button("恢复", role: .destructive) { restore() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("导入可能更新面板中相同的数据。面板会先生成恢复前备份。")
        }
    }

    private var storageSection: some View {
        Section("数据库") {
            switch storage {
            case .loading:
                ProgressView("正在读取存储信息")
            case .failed(let message):
                NativeMessage(text: message)
                Button("重试读取") { Task { await loadStorage() } }
            case .loaded(let details):
                LabeledContent("类型", value: details.dbType)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("backup.databaseType")
                LabeledContent("大小", value: details.databaseSizeText)
            }
        }
    }

    private func scopeSelection(available: Set<BackupScope>, selection: Binding<Set<BackupScope>>) -> some View {
        DisclosureGroup("数据范围（\(selection.wrappedValue.count) / \(available.count)）") {
            Button(selection.wrappedValue == available ? "取消全选" : "全选") {
                selection.wrappedValue = selection.wrappedValue == available ? [] : available
            }
            ForEach(BackupScope.allCases.filter { available.contains($0) }) { scope in
                Toggle(scope.title, isOn: Binding(get: {
                    selection.wrappedValue.contains(scope)
                }, set: { checked in
                    if checked { selection.wrappedValue.insert(scope) }
                    else { selection.wrappedValue.remove(scope) }
                }))
            }
        }
    }

    private func result(_ restore: Restore) -> some View {
        Section("恢复结果") {
            ForEach(restore.scopes) { scope in
                LabeledContent(scope.title, value: restore.report.counts.count(scope).formatted())
            }
            if let original = restore.report.previousBackup {
                Button("保存恢复前备份", systemImage: "square.and.arrow.up") { present(original, prefix: "恢复前备份") }
            }
        }
    }

    private func loadStorage() async {
        do {
            let details = try await session.api.storageSummary()
            try Task.checkCancellation()
            storage = .loaded(details)
        } catch {
            if let error = store.message(for: error, session: session) { storage = .failed(error) }
        }
    }

    private func export() {
        let scopes = BackupScope.allCases.filter { exportScopes.contains($0) }
        guard !scopes.isEmpty else { return }
        working = true
        notice = nil
        Task {
            defer { working = false }
            do {
                let backup = try await session.api.exportBackup(scopes)
                present(backup.data, prefix: "FLUX-备份")
            } catch {
                notice = store.message(for: error, session: session)
            }
        }
    }

    private func read(_ url: URL) {
        working = true
        notice = nil
        Task {
            defer { working = false }
            do {
                let backup = try await Task.detached(priority: .userInitiated) {
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    return try PanelBackup(data: Data(contentsOf: url))
                }.value
                incoming = Archive(name: url.lastPathComponent, contents: backup)
                restoreScopes = backup.scopes
                report = nil
            } catch {
                notice = SessionStore.message(for: error)
            }
        }
    }

    private func restore() {
        guard let incoming else { return }
        let scopes = BackupScope.allCases.filter { restoreScopes.contains($0) }
        guard !scopes.isEmpty else { return }
        working = true
        notice = nil
        report = nil
        Task {
            defer { working = false }
            do {
                let result = try await session.api.restoreBackup(incoming.contents, scopes: scopes)
                report = Restore(scopes: scopes, report: result)
                notice = "所选数据已恢复。"
                await loadStorage()
            } catch {
                notice = store.message(for: error, session: session)
            }
        }
    }

    private func present(_ data: Data, prefix: String) {
        let date = Date.now.formatted(.iso8601.year().month().day().dateSeparator(.dash).time(includingFractionalSeconds: false))
        filename = "\(prefix)-\(date.replacingOccurrences(of: ":", with: ""))"
        file = BackupDocument(data: data)
        savingFile = true
    }
}

private struct BackupDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw PanelError.invalidResponse }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
