import SwiftUI

struct SpeedLimitsScreen: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.native) private var palette
    let session: PanelSession

    @State private var limits: [SpeedLimit]?
    @State private var query = ""
    @State private var error: String?
    @State private var editor: Edit?
    @State private var deleting: SpeedLimit?
    @State private var working = false

    private struct Edit: Identifiable {
        let limit: SpeedLimit?
        var id: Int64 { limit?.id ?? 0 }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NativeDesign.gap) {
                if let error { NativeCallout(text: error, tone: .critical) }
                if let limits {
                    let visible = limits.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
                    if visible.isEmpty {
                        NativeEmptyState(
                            title: limits.isEmpty ? "暂无限速策略" : "未找到策略",
                            systemImage: "speedometer",
                            message: limits.isEmpty ? "新增策略后可用于规则和每 IP 限速。" : "试试其他策略名称。"
                        )
                    } else {
                        limitList(visible)
                    }
                } else if let error {
                    RetryPanel(message: error) { Task { await load() } }
                } else {
                    NativeLoading(title: "正在读取限速策略", minHeight: 140)
                }
            }
            .padding(NativeDesign.page)
        }
        .background { NativeBackground() }
        .navigationTitle("限速策略")
        .searchable(text: $query, prompt: "搜索策略")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("新增策略", systemImage: "plus") { editor = Edit(limit: nil) }
                    .disabled(working)
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .sheet(item: $editor) { edit in
            SpeedLimitEditor(session: session, limit: edit.limit) { await load() }
        }
        .confirmationDialog(
            "删除限速策略",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible,
            presenting: deleting
        ) { limit in
            Button("删除", role: .destructive) { delete(limit) }
            Button("取消", role: .cancel) {}
        } message: { limit in
            Text("将删除「\(limit.name)」。")
        }
    }

    private func limitList(_ records: [SpeedLimit]) -> some View {
        NativePanel(padding: 0) {
            LazyVStack(spacing: 0) {
                ForEach(records) { limit in
                    HStack(spacing: 6) {
                        Button { editor = Edit(limit: limit) } label: {
                            HStack(spacing: 13) {
                                NativeIconBadge(
                                    systemImage: "speedometer",
                                    tint: limit.isActive ? NativeDesign.teal : NativeDesign.slate,
                                    size: 34, style: .soft
                                )
                        .saturation((limit.isActive) ? 1 : 0.15)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(limit.name).font(.body.weight(.medium)).foregroundStyle(palette.ink).lineLimit(1)
                                    NativeStatusBadge(
                                        title: limit.isActive ? "启用" : "停用",
                                        color: limit.isActive ? NativeDesign.positive : NativeDesign.slate
                                    )
                                }
                                Spacer(minLength: 5)
                                HStack(alignment: .firstTextBaseline, spacing: 3) {
                                    Text(limit.speed.formatted())
                                        .font(.system(.title3, design: .rounded).weight(.semibold).monospacedDigit())
                                        .foregroundStyle(limit.isActive ? palette.ink : palette.secondary)
                                    Text("Mbps").font(.caption.weight(.medium)).foregroundStyle(palette.secondary)
                                }
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(limit.displayRate)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.pressable)

                        Menu {
                            Button("编辑", systemImage: "pencil") { editor = Edit(limit: limit) }
                            Button("删除", systemImage: "trash", role: .destructive) { deleting = limit }
                        } label: {
                            Label("策略操作", systemImage: "ellipsis.circle")
                                .labelStyle(.iconOnly)
                                .font(.title3)
                                .foregroundStyle(palette.secondary)
                                .frame(minWidth: 40, minHeight: 44)
                        }
                    }
                    .padding(.leading, 16)
                    .padding(.trailing, 8)
                    .padding(.vertical, 9)
                    .frame(minHeight: NativeDesign.detailRowHeight)
                    .disabled(working)
                    if limit.id != records.last?.id { NativeDivider(inset: 66) }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func load() async {
        error = nil
        do {
            let records = try await session.api.speedLimits()
            try Task.checkCancellation()
            limits = records
        } catch {
            self.error = store.message(for: error, session: session)
        }
    }

    private func delete(_ limit: SpeedLimit) {
        guard !working else { return }
        working = true
        Task {
            defer { working = false }
            do {
                try await session.api.deleteSpeedLimit(limit.id)
                await load()
            } catch {
                self.error = store.message(for: error, session: session)
            }
        }
    }
}

private struct SpeedLimitEditor: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let session: PanelSession
    let limit: SpeedLimit?
    let onSaved: () async -> Void

    @State private var name: String
    @State private var speed: String
    @State private var active: Bool
    @State private var working = false
    @State private var error: String?

    init(session: PanelSession, limit: SpeedLimit?, onSaved: @escaping () async -> Void) {
        self.session = session
        self.limit = limit
        self.onSaved = onSaved
        _name = State(initialValue: limit?.name ?? "")
        _speed = State(initialValue: limit.map { String($0.speed) } ?? "")
        _active = State(initialValue: limit?.isActive ?? true)
    }

    var body: some View {
        NavigationStack {
            ManagementForm(title: limit == nil ? "新增限速策略" : "编辑限速策略") {
                Section {
                    TextField("策略名称", text: $name)
                    TextField("速度上限（Mbps）", text: $speed).keyboardType(.numberPad)
                    Toggle("启用", isOn: $active)
                }
                .disabled(working)
                if let error { FormNotice(text: error) }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.disabled(working) }
                ToolbarItem(placement: .confirmationAction) { Button("保存", action: save).disabled(working) }
            }
            .interactiveDismissDisabled(working)
        }
    }

    private func save() {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            error = "请输入策略名称。"
            return
        }
        guard let rate = Int(speed.trimmingCharacters(in: .whitespacesAndNewlines)), rate > 0 else {
            error = "速度上限应为大于 0 的整数，单位 Mbps。"
            return
        }
        working = true
        error = nil
        Task {
            defer { working = false }
            do {
                try await session.api.saveSpeedLimit(
                    SpeedLimitInput(id: limit?.id, name: title, speed: rate, status: active ? 1 : 0)
                )
                await onSaved()
                dismiss()
            } catch {
                self.error = store.message(for: error, session: session)
            }
        }
    }
}
