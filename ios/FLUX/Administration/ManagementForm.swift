import SwiftUI

struct ManagementForm<Content: View>: View {
    @Environment(\.native) private var palette
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        Form {
            content
                .listRowBackground(palette.glass)
                .listRowSeparatorTint(palette.hairline)
        }
            .environment(\.defaultMinListRowHeight, NativeDesign.rowHeight)
            .scrollContentBackground(.hidden)
            .background { NativeBackground() }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }
}

struct FormNotice: View {
    let text: String

    var body: some View {
        Section {
            NativeMessage(text: text)
        }
    }
}

struct BatchResultView: View {
    @Environment(\.dismiss) private var dismiss

    let title: String
    let result: BatchResult

    var body: some View {
        NavigationStack {
            ManagementForm(title: title) {
                Section {
                    LabeledContent("成功", value: result.successCount.formatted())
                    LabeledContent("失败", value: result.failCount.formatted())
                }
                if let failures = result.failures, !failures.isEmpty {
                    Section("失败详情") {
                        ForEach(Array(failures.enumerated()), id: \.offset) { _, failure in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(failure.title).font(.headline)
                                Text(failure.reason).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

struct RecordOrderSheet: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    struct Item: Identifiable {
        let id: Int64
        let name: String
    }

    let title: String
    let session: PanelSession
    let persist: ([Int64]) async throws -> Void
    let onSaved: () async -> Void

    @State private var order: [Item]
    @State private var issue: String?
    @State private var working = false

    init(
        title: String, session: PanelSession, records: [Item], persist: @escaping ([Int64]) async throws -> Void,
        onSaved: @escaping () async -> Void
    ) {
        self.title = title
        self.session = session
        self.persist = persist
        self.onSaved = onSaved
        _order = State(initialValue: records)
    }

    var body: some View {
        NavigationStack {
            List {
                if let issue { FormNotice(text: issue) }
                Section {
                    ForEach(order) { Text($0.name) }
                        .onMove { sources, target in order.move(fromOffsets: sources, toOffset: target) }
                } footer: {
                    Text("拖动右侧手柄调整顺序。")
                }
            }
            .environment(\.editMode, .constant(.active))
            .scrollContentBackground(.hidden)
            .background { NativeBackground() }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .disabled(working)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.disabled(working)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(working ? "保存中" : "保存") { save() }.disabled(working)
                }
            }
            .interactiveDismissDisabled(working)
        }
    }

    private func save() {
        working = true
        issue = nil
        Task {
            defer { working = false }
            do {
                try await persist(order.map(\.id))
                await onSaved()
                dismiss()
            } catch {
                issue = store.message(for: error, session: session)
            }
        }
    }
}
