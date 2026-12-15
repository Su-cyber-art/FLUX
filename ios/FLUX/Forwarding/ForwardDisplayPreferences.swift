import Foundation
import SwiftUI

struct ForwardDisplayPreferences: Codable, Equatable {
    var order: [String: [String]] = [:]
    var collapsed: [String: Bool] = [:]
    var compact = false

    enum Field { case order, collapsed }

    static func local(for session: PanelSession) -> ForwardDisplayPreferences {
        guard let data = UserDefaults.standard.data(forKey: storageKey(session)) else { return .init() }
        return (try? JSONDecoder().decode(Self.self, from: data)) ?? .init()
    }

    func refreshed(for session: PanelSession) async throws -> Self {
        var updated = self
        let api = session.api
        updated.compact = try await api.configValue("forward_compact_mode") == "true"

        if session.account.roleId == 0, let userId = session.forwardPreferenceUserId {
            async let orders: [String: [String: [String]]] = api.preferenceMap("forward_group_order_map")
            async let collapsed: [String: [String: Bool]] = api.preferenceMap("forward_group_collapsed_map")
            let (serverOrders, serverCollapsed) = try await (orders, collapsed)
            if let current = serverOrders[userId] { updated.order = current }
            if let current = serverCollapsed[userId] { updated.collapsed = current }
        }

        return updated
    }

    func storeLocally(for session: PanelSession) throws {
        UserDefaults.standard.set(try JSONEncoder().encode(self), forKey: Self.storageKey(session))
    }

    func sync(_ field: Field, for session: PanelSession) async throws {
        guard session.account.roleId == 0, let userId = session.forwardPreferenceUserId else { return }
        let api = session.api
        switch field {
        case .order:
            try await api.setPreference("forward_group_order_map", userId: userId, value: order)
        case .collapsed:
            try await api.setPreference("forward_group_collapsed_map", userId: userId, value: collapsed)
        }
    }

    private static func storageKey(_ session: PanelSession) -> String {
        "forward.preferences|\(session.panel.absoluteString)|\(session.forwardPreferenceUserId ?? session.account.name)"
    }
}

extension PanelSession {
    // The subject only identifies the user's display preferences. The panel still authorizes every request.
    var forwardPreferenceUserId: String? {
        struct Claims: Decodable { let sub: String }
        let parts = account.token.split(separator: ".")
        guard parts.count == 3 else { return nil }
        var value = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        value += String(repeating: "=", count: (4 - value.count % 4) % 4)
        guard let data = Data(base64Encoded: value) else { return nil }
        return try? JSONDecoder().decode(Claims.self, from: data).sub
    }
}

extension PanelAPI {
    func configValue(_ name: String) async throws -> String? {
        struct Config: Decodable { let value: String }
        do {
            let record: Config = try require(await post("config/get", body: ["name": name]))
            return record.value
        } catch PanelError.api(-1, "配置不存在") {
            return nil
        }
    }

    func setConfigValue(_ name: String, to value: String) async throws {
        try await mutate("config/update-single", body: ["name": name, "value": value])
    }

    fileprivate func preferenceMap<Value: Codable>(_ name: String) async throws -> [String: Value] {
        guard let text = try await configValue(name), !text.isEmpty else { return [:] }
        return try JSONDecoder().decode([String: Value].self, from: Data(text.utf8))
    }

    fileprivate func setPreference<Value: Codable>(_ name: String, userId: String, value: Value) async throws {
        var map: [String: Value] = try await preferenceMap(name)
        map[userId] = value
        let payload = String(decoding: try JSONEncoder().encode(map), as: UTF8.self)
        try await setConfigValue(name, to: payload)
    }
}

struct OrderedForwardGroups {
    struct Section: Identifiable {
        let id: Key
        let name: String
        let owner: String
        var rules: [ForwardRule]

        var collapseKey: String { "\(id.userId):\(id.tunnel)" }
    }

    struct Key: Hashable {
        let userId: String
        let tunnel: String
    }

    let sections: [Section]

    init(rules: [ForwardRule], order: [String: [String]]) {
        var positions: [Key: Int] = [:]
        var groups: [Section] = []

        for rule in rules {
            let name = rule.tunnelName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let tunnel = name.isEmpty || name == "未分类" ? "__uncategorized__" : name.lowercased()
            let key = Key(userId: String(rule.userId ?? 0), tunnel: tunnel)
            if let index = positions[key] {
                groups[index].rules.append(rule)
            } else {
                let owner = rule.userName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                positions[key] = groups.count
                groups.append(Section(
                    id: key, name: name.isEmpty ? "未分类" : name,
                    owner: owner.isEmpty ? "未知用户" : owner, rules: [rule]
                ))
            }
        }

        sections = groups.sorted { first, second in
            if first.id.userId != second.id.userId {
                return first.owner == second.owner ? first.id.userId < second.id.userId
                    : first.owner.localizedStandardCompare(second.owner) == .orderedAscending
            }

            let savedOrder = order[first.id.userId] ?? []
            let firstPosition = savedOrder.firstIndex(of: first.id.tunnel) ?? Int.max
            let secondPosition = savedOrder.firstIndex(of: second.id.tunnel) ?? Int.max
            if firstPosition != secondPosition { return firstPosition < secondPosition }
            if (first.id.tunnel == "__uncategorized__") != (second.id.tunnel == "__uncategorized__") {
                return second.id.tunnel == "__uncategorized__"
            }
            return first.name.localizedStandardCompare(second.name) == .orderedAscending
        }
    }
}

struct ForwardGroupOrderEditor: View {
    @Environment(\.dismiss) private var dismiss

    let onSaved: ([String: [String]]) async -> Void

    @State private var owners: [Owner]
    @State private var saving = false

    private struct Owner: Identifiable {
        var id: String
        var name: String
        var sections: [OrderedForwardGroups.Section]
    }

    init(groups: [OrderedForwardGroups.Section], onSaved: @escaping ([String: [String]]) async -> Void) {
        self.onSaved = onSaved
        let grouped = Dictionary(grouping: groups, by: { $0.id.userId })
        _owners = State(initialValue: grouped.compactMap { id, sections in
            guard let first = sections.first else { return nil }
            return Owner(id: id, name: first.owner, sections: sections)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending })
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach($owners) { $owner in
                    Section(owner.name) {
                        ForEach(owner.sections) { section in Text(section.name) }
                            .onMove { source, destination in owner.sections.move(fromOffsets: source, toOffset: destination) }
                    }
                }
            }
            .environment(\.editMode, .constant(.active))
            .scrollContentBackground(.hidden)
            .background { NativeBackground() }
            .navigationTitle("调整分组顺序")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) { Button("保存顺序", action: save).disabled(saving) }
            }
            .interactiveDismissDisabled(saving)
        }
    }

    private func save() {
        guard !saving else { return }
        saving = true
        let ordered = Dictionary(uniqueKeysWithValues: owners.map { ($0.id, $0.sections.map(\.id.tunnel)) })
        Task {
            defer { saving = false }
            await onSaved(ordered)
            dismiss()
        }
    }
}
