import Foundation
import SwiftUI

enum GroupKind: String, CaseIterable, Identifiable {
    case user, tunnel

    var id: Self { self }
    var title: String { self == .user ? "用户分组" : "隧道分组" }
    var memberName: String { self == .user ? "用户" : "隧道" }
    var path: String { "group/\(rawValue)" }
}

struct PanelGroup: Decodable, Identifiable, Sendable {
    let id: Int64
    let name: String
    let status: Int
    let userIds: [Int64]?
    let userNames: [String]?
    let tunnelIds: [Int64]?
    let tunnelNames: [String]?

    var members: [Int64] { userIds ?? tunnelIds ?? [] }
    var memberNames: [String] { userNames ?? tunnelNames ?? [] }
    var active: Bool { status == 1 }
}

struct GroupPermission: Decodable, Identifiable, Sendable {
    let id: Int64
    let userGroupId: Int64
    let userGroupName: String
    let tunnelGroupId: Int64
    let tunnelGroupName: String
}

struct GroupInput: Encodable, Sendable {
    let id: Int64?
    let name: String
    let status: Int
}

struct GroupMember: Identifiable, Sendable {
    let id: Int64
    let name: String
}

struct GroupsData: Sendable {
    let users: [PanelGroup]
    let tunnels: [PanelGroup]
    let grants: [GroupPermission]
}

extension PanelAPI {
    func groups() async throws -> GroupsData {
        async let users = userGroupOptions()
        async let tunnels: [PanelGroup] = require(await post("group/tunnel/list"))
        async let grants: [GroupPermission] = require(await post("group/permission/list"))
        return try await GroupsData(users: users, tunnels: tunnels, grants: grants)
    }

    func groupMembers(_ kind: GroupKind) async throws -> [GroupMember] {
        switch kind {
        case .user:
            struct User: Decodable { let id: Int64; let user: String }
            let records: [User] = try require(await post("user/list"))
            return records.map { GroupMember(id: $0.id, name: $0.user) }
        case .tunnel:
            let records: [TunnelChoice] = try require(await post("tunnel/list"))
            return records.map { GroupMember(id: $0.id, name: $0.name) }
        }
    }

    func saveGroup(_ kind: GroupKind, input: GroupInput) async throws {
        try await mutate("\(kind.path)/\(input.id == nil ? "create" : "update")", body: input)
    }

    func deleteGroup(_ kind: GroupKind, id: Int64) async throws {
        try await mutate("\(kind.path)/delete", body: RecordID(id: id))
    }

    func assignGroupMembers(_ kind: GroupKind, groupId: Int64, ids: [Int64]) async throws {
        struct Users: Encodable { let groupId: Int64; let userIds: [Int64] }
        struct Tunnels: Encodable { let groupId: Int64; let tunnelIds: [Int64] }
        switch kind {
        case .user:
            try await mutate("\(kind.path)/assign", body: Users(groupId: groupId, userIds: ids))
        case .tunnel:
            try await mutate("\(kind.path)/assign", body: Tunnels(groupId: groupId, tunnelIds: ids))
        }
    }

    func grantAccess(userGroupId: Int64, tunnelGroupId: Int64) async throws {
        try await mutate("group/permission/assign", body: ["userGroupId": userGroupId, "tunnelGroupId": tunnelGroupId])
    }

    func removeGroupAccess(_ id: Int64) async throws {
        try await mutate("group/permission/remove", body: RecordID(id: id))
    }
}

struct GroupsScreen: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.native) private var palette

    let session: PanelSession

    @State private var data = PageLoad<GroupsData>.loading
    @State private var revision = 0
    @State private var visible = SectionKind.users
    @State private var editor: Editor?
    @State private var deletion: Deletion?
    @State private var deleting = false
    @State private var error: String?

    private enum SectionKind: String, CaseIterable, Identifiable {
        case users = "用户组", tunnels = "隧道组", permissions = "组授权"
        var id: Self { self }
    }

    private enum Editor: Identifiable {
        case group(GroupKind, PanelGroup?)
        case members(GroupKind, PanelGroup)
        case permission(GroupsData)

        var id: String {
            switch self {
            case .group(let kind, let group): "\(kind.rawValue)-\(group?.id ?? 0)"
            case .members(let kind, let group): "\(kind.rawValue)-members-\(group.id)"
            case .permission: "permission"
            }
        }
    }

    private enum Deletion {
        case group(GroupKind, PanelGroup), grant(GroupPermission)

        var title: String {
            switch self {
            case .group(_, let group): "删除「\(group.name)」"
            case .grant(let permission): "撤销「\(permission.userGroupName)」的授权"
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NativeDesign.gap) {
                Picker("分组类型", selection: $visible) {
                    ForEach(SectionKind.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                if let error { NativeCallout(text: error, tone: .critical) }
                switch data {
                case .loading:
                    NativeLoading(title: "正在读取分组", minHeight: 150)
                case .failed(let message):
                    RetryPanel(message: message) { revision += 1 }
                case .loaded(let groups):
                    switch visible {
                    case .users: groupList(groups.users, kind: .user)
                    case .tunnels: groupList(groups.tunnels, kind: .tunnel)
                    case .permissions: grantList(groups.grants)
                    }
                }
            }
            .padding(NativeDesign.page)
        }
        .background { NativeBackground() }
        .navigationTitle("分组权限")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if case .loaded(let groups) = data {
                    Button("新增", systemImage: "plus") {
                        switch visible {
                        case .users: editor = .group(.user, nil)
                        case .tunnels: editor = .group(.tunnel, nil)
                        case .permissions: editor = .permission(groups)
                        }
                    }
                    .disabled(deleting)
                }
            }
        }
        .sheet(item: $editor) { route in
            switch route {
            case .group(let kind, let group):
                GroupEditor(session: session, kind: kind, group: group, onSaved: load)
            case .members(let kind, let group):
                GroupMembersEditor(session: session, kind: kind, group: group, onSaved: load)
            case .permission(let groups):
                GroupPermissionEditor(session: session, groups: groups, onSaved: load)
            }
        }
        .confirmationDialog(
            deletion?.title ?? "确认操作",
            isPresented: Binding(get: { deletion != nil }, set: { if !$0 { deletion = nil } }),
            titleVisibility: .visible,
            presenting: deletion
        ) { action in
            Button("确认", role: .destructive) { remove(action) }
            Button("取消", role: .cancel) {}
        } message: { action in
            Text(action.title + "后，相关成员的分组授权会更新。")
        }
        .task(id: revision) { await load() }
        .refreshable { await load() }
    }

    @ViewBuilder
    private func groupList(_ groups: [PanelGroup], kind: GroupKind) -> some View {
        if groups.isEmpty {
            NativeEmptyState(title: "暂无\(kind.title)", systemImage: "rectangle.stack",
                             message: "新增分组后可统一管理\(kind.memberName)权限。")
        } else {
            NativePanel(padding: 0) {
                LazyVStack(spacing: 0) {
                    ForEach(groups) { group in
                        HStack(spacing: 6) {
                            Button {
                                editor = .members(kind, group)
                            } label: {
                                HStack(alignment: .top, spacing: 13) {
                                    NativeIconBadge(
                                        systemImage: kind == .user ? "person.2.fill" : "point.3.connected.trianglepath.dotted",
                                        tint: kind == .user ? NativeDesign.info : NativeDesign.violet,
                                        size: 34, style: .soft
                                    )
                        .saturation((group.active) ? 1 : 0.15)
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack(spacing: 8) {
                                            Text(group.name).font(.body.weight(.medium)).foregroundStyle(palette.ink)
                                                .lineLimit(1)
                                            NativeStatusBadge(
                                                title: group.active ? "启用" : "停用",
                                                color: group.active ? NativeDesign.positive : NativeDesign.slate
                                            )
                                        }
                                        Text("\(group.members.count) 个\(kind.memberName)")
                                            .foregroundStyle(palette.secondary).font(.caption.monospacedDigit())
                                        if !group.memberNames.isEmpty {
                                            Text(group.memberNames.joined(separator: "、"))
                                                .font(.caption).foregroundStyle(palette.secondary).lineLimit(2)
                                        }
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.pressable)
                            .accessibilityElement(children: .combine)

                            Menu {
                                Button("分配\(kind.memberName)", systemImage: "checklist") { editor = .members(kind, group) }
                                Button("编辑", systemImage: "pencil") { editor = .group(kind, group) }
                                Button("删除", systemImage: "trash", role: .destructive) { deletion = .group(kind, group) }
                            } label: {
                                Label("分组操作", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
                                    .font(.title3)
                                    .foregroundStyle(palette.secondary)
                                    .frame(minWidth: 44, minHeight: 44)
                            }
                        }
                        .padding(.leading, 16)
                        .padding(.trailing, 8)
                        .padding(.vertical, 12)
                        .frame(minHeight: NativeDesign.detailRowHeight)
                        if group.id != groups.last?.id { NativeDivider(inset: 66) }
                    }
                }
                .padding(.vertical, 4)
            }
            .disabled(deleting)
        }
    }

    @ViewBuilder
    private func grantList(_ grants: [GroupPermission]) -> some View {
        if grants.isEmpty {
            NativeEmptyState(title: "暂无组授权", systemImage: "lock.open",
                             message: "可将用户组授权给一个隧道组。")
        } else {
            NativePanel(padding: 0) {
                LazyVStack(spacing: 0) {
                    ForEach(grants) { grant in
                        HStack(spacing: 13) {
                            NativeIconBadge(systemImage: "key.fill", tint: NativeDesign.teal, size: 34, style: .soft)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(grant.userGroupName).font(.body.weight(.medium)).foregroundStyle(palette.ink)
                                    .lineLimit(1)
                                HStack(spacing: 5) {
                                    Text("可用隧道组")
                                    Image(systemName: "arrow.right").font(.caption2.weight(.bold))
                                        .foregroundStyle(palette.tertiary)
                                        .accessibilityHidden(true)
                                    Text(grant.tunnelGroupName)
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(palette.ink.opacity(0.85))
                                        .lineLimit(1)
                                        .padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(palette.well.opacity(0.8), in: Capsule())
                                }
                                .font(.caption).foregroundStyle(palette.secondary)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("可用隧道组 · \(grant.tunnelGroupName)")
                            }
                            Spacer(minLength: 6)
                            Menu {
                                Button("撤销授权", systemImage: "minus.circle", role: .destructive) { deletion = .grant(grant) }
                            } label: {
                                Label("授权操作", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
                                    .font(.title3)
                                    .foregroundStyle(palette.secondary)
                                    .frame(minWidth: 44, minHeight: 44)
                            }
                        }
                        .padding(.leading, 16)
                        .padding(.trailing, 8)
                        .padding(.vertical, 9)
                        .frame(minHeight: NativeDesign.detailRowHeight)
                        if grant.id != grants.last?.id { NativeDivider(inset: 66) }
                    }
                }
                .padding(.vertical, 4)
            }
            .disabled(deleting)
        }
    }

    private func load() async {
        error = nil
        do {
            let value = try await session.api.groups()
            try Task.checkCancellation()
            data = .loaded(value)
        } catch {
            if let message = store.message(for: error, session: session) {
                if case .loaded = data { self.error = message }
                else { data = .failed(message) }
            }
        }
    }

    private func remove(_ action: Deletion) {
        guard !deleting else { return }
        deleting = true
        error = nil
        Task {
            defer { deleting = false }
            do {
                switch action {
                case .group(let kind, let group): try await session.api.deleteGroup(kind, id: group.id)
                case .grant(let permission): try await session.api.removeGroupAccess(permission.id)
                }
                await load()
            } catch {
                self.error = store.message(for: error, session: session)
            }
        }
    }
}

private struct GroupEditor: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let session: PanelSession
    let kind: GroupKind
    let group: PanelGroup?
    let onSaved: () async -> Void

    @State private var name: String
    @State private var active: Bool
    @State private var saving = false
    @State private var error: String?

    init(session: PanelSession, kind: GroupKind, group: PanelGroup?, onSaved: @escaping () async -> Void) {
        self.session = session
        self.kind = kind
        self.group = group
        self.onSaved = onSaved
        _name = State(initialValue: group?.name ?? "")
        _active = State(initialValue: group?.active ?? true)
    }

    var body: some View {
        NavigationStack {
            ManagementForm(title: "\(group == nil ? "新增" : "编辑")\(kind.title)") {
                Section {
                    TextField("分组名称", text: $name)
                    Toggle("启用", isOn: $active)
                }
                .disabled(saving)
                if let error { FormNotice(text: error) }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save).disabled(saving || trimmedName.isEmpty)
                }
            }
            .interactiveDismissDisabled(saving)
        }
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func save() {
        guard !saving else { return }
        saving = true
        error = nil
        Task {
            defer { saving = false }
            do {
                try await session.api.saveGroup(kind, input: GroupInput(
                    id: group?.id, name: trimmedName, status: active ? 1 : 0
                ))
                await onSaved()
                dismiss()
            } catch {
                self.error = store.message(for: error, session: session)
            }
        }
    }
}

private struct GroupMembersEditor: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let session: PanelSession
    let kind: GroupKind
    let group: PanelGroup
    let onSaved: () async -> Void

    @State private var members: [GroupMember]?
    @State private var selected: Set<Int64>
    @State private var search = ""
    @State private var saving = false
    @State private var error: String?
    @State private var revision = 0

    init(session: PanelSession, kind: GroupKind, group: PanelGroup, onSaved: @escaping () async -> Void) {
        self.session = session
        self.kind = kind
        self.group = group
        self.onSaved = onSaved
        _selected = State(initialValue: Set(group.members))
    }

    var body: some View {
        NavigationStack {
            ManagementForm(title: "分配\(kind.memberName)") {
                if let members {
                    let shown = members.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
                    Section("\(group.name) · 已选 \(selected.count)") {
                        if shown.isEmpty { Text("暂无匹配的\(kind.memberName)").foregroundStyle(.secondary) }
                        ForEach(shown) { member in
                            Toggle(member.name, isOn: selectedBinding(member.id))
                        }
                    }
                    .disabled(saving)
                } else if error == nil {
                    Section { ProgressView("正在读取\(kind.memberName)") }
                } else {
                    Section { Button("重试") { revision += 1 } }
                }
                if let error { FormNotice(text: error) }
            }
            .searchable(text: $search, prompt: "搜索\(kind.memberName)")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save).disabled(saving || members == nil)
                }
            }
            .interactiveDismissDisabled(saving)
            .task(id: revision) {
                error = nil
                do {
                    members = try await session.api.groupMembers(kind)
                } catch {
                    self.error = store.message(for: error, session: session)
                }
            }
        }
    }

    private func selectedBinding(_ id: Int64) -> Binding<Bool> {
        Binding(get: { selected.contains(id) }, set: { value in
            if value { selected.insert(id) }
            else { selected.remove(id) }
        })
    }

    private func save() {
        guard !saving else { return }
        saving = true
        error = nil
        Task {
            defer { saving = false }
            do {
                try await session.api.assignGroupMembers(kind, groupId: group.id, ids: selected.sorted())
                await onSaved()
                dismiss()
            } catch {
                self.error = store.message(for: error, session: session)
            }
        }
    }
}

private struct GroupPermissionEditor: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let session: PanelSession
    let groups: GroupsData
    let onSaved: () async -> Void

    @State private var userGroupId: Int64?
    @State private var tunnelGroupId: Int64?
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ManagementForm(title: "新增组授权") {
                Section {
                    Picker("用户分组", selection: $userGroupId) {
                        Text("选择用户分组").tag(nil as Int64?)
                        ForEach(groups.users) { Text($0.name).tag(Optional($0.id)) }
                    }
                    Picker("可访问的隧道组", selection: $tunnelGroupId) {
                        Text("选择隧道分组").tag(nil as Int64?)
                        ForEach(groups.tunnels) { Text($0.name).tag(Optional($0.id)) }
                    }
                }
                .disabled(saving)
                if let error { FormNotice(text: error) }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("授予访问", action: save).disabled(saving || userGroupId == nil || tunnelGroupId == nil)
                }
            }
            .interactiveDismissDisabled(saving)
        }
    }

    private func save() {
        guard !saving, let userGroupId, let tunnelGroupId else { return }
        saving = true
        error = nil
        Task {
            defer { saving = false }
            do {
                try await session.api.grantAccess(userGroupId: userGroupId, tunnelGroupId: tunnelGroupId)
                await onSaved()
                dismiss()
            } catch {
                self.error = store.message(for: error, session: session)
            }
        }
    }
}
