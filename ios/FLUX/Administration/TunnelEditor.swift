import SwiftUI

struct TunnelEditor: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let session: PanelSession
    let record: TunnelRecord?
    let onSaved: (TunnelSaveResult?) async -> Void
    let onFailed: () async -> Void

    @State private var draft: TunnelDraft
    @State private var nodes: [TunnelNodeOption]?
    @State private var nodeError: String?
    @State private var saveError: String?
    @State private var working = false

    init(
        session: PanelSession, record: TunnelRecord?,
        onSaved: @escaping (TunnelSaveResult?) async -> Void, onFailed: @escaping () async -> Void
    ) {
        self.session = session
        self.record = record
        self.onSaved = onSaved
        self.onFailed = onFailed
        _draft = State(initialValue: TunnelDraft(record))
    }

    var body: some View {
        NavigationStack {
            ManagementForm(title: record == nil ? "新增隧道" : "编辑隧道") {
                if let saveError { FormNotice(text: saveError) }
                basicFields
                if let nodes {
                    Section("入口配置") {
                        nodePicker(for: $draft.entry, in: nodes, title: "入口节点", isEntry: true)
                    }
                    if draft.type == 2 {
                        relayFields(nodes)
                    }
                } else if let nodeError {
                    Section("节点配置") {
                        NativeMessage(text: nodeError)
                        Button("重新读取节点") { Task { await loadNodes() } }
                    }
                } else {
                    Section("节点配置") { ProgressView("正在读取节点") }
                }
                advancedFields
            }
            .disabled(working)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.disabled(working)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(working ? "保存中" : "保存") { save() }
                        .disabled(working || nodes == nil)
                        .accessibilityIdentifier("tunnel.save")
                }
            }
            .interactiveDismissDisabled(working)
            .task { await loadNodes() }
        }
    }

    private var basicFields: some View {
        Section {
            TextField("隧道名称", text: $draft.name)
                .accessibilityIdentifier("tunnel.name")
            if let record {
                LabeledContent("隧道类型", value: record.typeTitle)
            } else {
                Picker("隧道类型", selection: $draft.type) {
                    Text("端口转发").tag(1)
                    Text("隧道转发").tag(2)
                }
                .accessibilityIdentifier("tunnel.type")
            }
        } header: {
            Text("基本资料")
        } footer: {
            if record != nil { Text("修改节点配置可能中断现有连接。") }
        }
    }

    @ViewBuilder
    private func relayFields(_ nodes: [TunnelNodeOption]) -> some View {
        ForEach($draft.hops) { route in
            Section("第 \((draft.hops.firstIndex { $0.id == route.wrappedValue.id } ?? 0) + 1) 跳") {
                nodePicker(for: route, in: nodes, title: "中转节点")
                TunnelRouteFields(route: route, nodes: nodes, isExit: false)
                Button("移除此跳", role: .destructive) {
                    let id = route.wrappedValue.id
                    draft.hops.removeAll { $0.id == id }
                }
            }
        }
        Section {
            Button("添加一跳", systemImage: "plus") { draft.hops.append(TunnelRouteDraft()) }
        } header: {
            if draft.hops.isEmpty { Text("转发链") }
        }
        Section("出口配置") {
            nodePicker(for: $draft.exit, in: nodes, title: "出口节点")
            TunnelRouteFields(route: $draft.exit, nodes: nodes, isExit: true)
        }
    }

    private var advancedFields: some View {
        Group {
            Section {
                Picker("流量计算", selection: $draft.flow) {
                    Text("单向计算").tag(1)
                    Text("双向计算").tag(2)
                }
                TextField("流量倍率", text: $draft.ratio)
                    .keyboardType(.decimalPad)
                    .accessibilityIdentifier("tunnel.ratio")
                TextField("入口 IP 或域名", text: $draft.addresses, axis: .vertical)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("tunnel.addresses")
                if draft.type == 2 {
                    Picker("连接地址偏好", selection: $draft.ipPreference) {
                        Text("自动选择").tag("")
                        Text("优先 IPv4").tag("v4")
                        Text("优先 IPv6").tag("v6")
                    }
                }
            } header: {
                Text("高级设置")
            } footer: {
                Text("入口地址每行填写一个。留空时使用入口节点地址。")
            }
            Section {
                TextField("Host", text: $draft.probeHost)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .accessibilityIdentifier("tunnel.probeHost")
                TextField("端口", text: $draft.probePort)
                    .keyboardType(.numberPad)
                    .accessibilityIdentifier("tunnel.probePort")
            } header: {
                Text("质量检测目标")
            } footer: {
                Text("质量检测、隧道诊断和最优出口评分共用此目标。留空时使用 www.bing.com:443。")
            }
        }
    }

    private func nodePicker(
        for route: Binding<TunnelRouteDraft>, in nodes: [TunnelNodeOption], title: String, isEntry: Bool = false
    ) -> some View {
        let group = route.wrappedValue
        let otherIDs = ([draft.entry] + draft.hops + [draft.exit])
            .filter { $0.id != group.id && (draft.type == 2 || $0.id == draft.entry.id) }
            .flatMap(\.nodeIDs)
        let catalog = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0) })
        let names = group.nodeIDs.map { catalog[$0]?.name ?? "节点 \($0)" }
        return NavigationLink {
            TunnelNodePicker(
                route: route, title: title, nodes: nodes, usedElsewhere: Set(otherIDs),
                existing: Set(record?.nodeIDs ?? []), isEntry: isEntry, relay: draft.type == 2
            )
        } label: {
            LabeledContent(title, value: names.isEmpty ? "选择节点" : names.joined(separator: "、"))
        }
        .accessibilityIdentifier("tunnel.nodes.\(title)")
    }

    private func loadNodes() async {
        nodeError = nil
        do {
            nodes = try await session.api.tunnelNodes()
        } catch {
            nodeError = store.message(for: error, session: session)
        }
    }

    private func save() {
        guard let nodes else { return }
        let entries = Set(draft.entry.nodeIDs)
        let isNftables = nodes.contains { entries.contains($0.id) && $0.isNftables }
        let input: TunnelInput
        do {
            input = try draft.input(nftables: isNftables)
        } catch {
            saveError = SessionStore.message(for: error)
            return
        }
        working = true
        saveError = nil
        Task {
            defer { working = false }
            do {
                let result = try await session.api.saveTunnel(input)
                await onSaved(result)
                dismiss()
            } catch {
                saveError = store.message(for: error, session: session)
                if saveError != nil { await onFailed() }
            }
        }
    }
}

private struct TunnelRouteFields: View {
    @Binding var route: TunnelRouteDraft
    let nodes: [TunnelNodeOption]
    let isExit: Bool

    private let protocols = ["tls", "wss", "tcp", "mtls", "mwss", "mtcp", "kcp"]
    private let strategies = [
        ("fifo", "主备"), ("round", "轮询"), ("rand", "随机"), ("best", "最优")
    ]

    var body: some View {
        Picker("协议", selection: Binding(get: { route.protocolName }, set: { route.setProtocol($0) })) {
            ForEach(protocols, id: \.self) { name in Text(name.uppercased()).tag(name) }
        }
        Picker("负载策略", selection: Binding(get: { route.strategy }, set: { route.setStrategy($0) })) {
            ForEach(isExit || route.strategy == "best" ? strategies : Array(strategies.dropLast()), id: \.0) { key, name in
                Text(name).tag(key)
            }
        }
        if route.nodes.count == 1, let node = nodes.first(where: { $0.id == route.nodes[0].nodeId }) {
            let options = node.addresses
            Picker("连接 IP", selection: $route.connectionIP) {
                Text("默认连接 IP").tag("")
                ForEach(options, id: \.self) { address in Text(address).tag(address) }
                if !route.connectionIP.isEmpty, !options.contains(route.connectionIP) {
                    Text(route.connectionIP).tag(route.connectionIP)
                }
            }
        } else if route.nodes.count > 1 {
            LabeledContent("连接 IP", value: "使用各节点默认地址")
        }
    }
}

private struct TunnelNodePicker: View {
    @Binding var route: TunnelRouteDraft
    let title: String
    let nodes: [TunnelNodeOption]
    let usedElsewhere: Set<Int64>
    let existing: Set<Int64>
    let isEntry: Bool
    let relay: Bool

    @State private var search = ""

    var body: some View {
        ManagementForm(title: title) {
            let keyword = search.trimmingCharacters(in: .whitespacesAndNewlines)
            let matching = nodes.filter {
                keyword.isEmpty || $0.name.localizedCaseInsensitiveContains(keyword)
                    || $0.addresses.contains { $0.localizedCaseInsensitiveContains(keyword) }
            }
            let known = Set(nodes.map(\.id))
            let missing = route.nodeIDs.filter { !known.contains($0) }
            if matching.isEmpty && missing.isEmpty {
                Text(nodes.isEmpty ? "暂无节点" : "未找到节点").foregroundStyle(.secondary)
            }
            ForEach(matching) { node in
                let selected = route.nodeIDs.contains(node.id)
                let reason = selected ? nil : restriction(node)
                Button {
                    route.toggle(node.id)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(node.name).foregroundStyle(.primary)
                            Text(reason ?? (node.isOnline ? "在线" : "离线"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if selected { Image(systemName: "checkmark").accessibilityHidden(true) }
                    }
                    .frame(minHeight: 35)
                    .contentShape(Rectangle())
                }
                .disabled(reason != nil)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("tunnel.node.\(node.id)")
            }
            ForEach(missing, id: \.self) { id in
                Button("移除不可用的节点 \(id)", role: .destructive) { route.toggle(id) }
            }
        }
        .searchable(text: $search, prompt: "搜索节点或地址")
    }

    private func restriction(_ node: TunnelNodeOption) -> String? {
        if usedElsewhere.contains(node.id) { return "已用于其他位置" }
        if !node.isOnline && !existing.contains(node.id) { return "离线" }
        if node.isNftables && (!isEntry || relay || !route.nodes.isEmpty) {
            return "nftables 仅用于单入口端口转发"
        }
        if isEntry && nodes.contains(where: { $0.isNftables && route.nodeIDs.contains($0.id) }) {
            return "此隧道仅支持一个入口"
        }
        return nil
    }
}
