import Foundation

struct ManagedUser: Decodable, Identifiable, Sendable {
    let id: Int64
    let user: String
    let name: String?
    let status: Int
    let flow: Int64
    let flowMiB: Int64?
    let inFlow: Int64
    let outFlow: Int64
    let num: Int
    let expTime: Int64
    let flowResetTime: Int
    let maxConn: Int
    let createdTime: Int64?
    let dailyQuotaGB: Int64?
    let monthlyQuotaGB: Int64?
    let dailyUsedBytes: Int64?
    let monthlyUsedBytes: Int64?
    let disabledByQuota: Int?

    var title: String { name ?? user }
    var isEnabled: Bool { status == 1 }
    var isQuotaBlocked: Bool { (disabledByQuota ?? 0) != 0 }
    var expires: Date? { PanelExpiry.date(expTime) }
    var traffic: Double { Double(inFlow) + Double(outFlow) }
    var trafficLimit: String { TrafficAllowance(flow: flow, flowMiB: flowMiB ?? 0).title }

    var isExpiring: Bool {
        guard let expiry = expires else { return false }
        return expiry.timeIntervalSinceNow <= 7 * 86_400
    }
}

struct UserInput: Encodable, Sendable {
    let id: Int64?
    let user: String
    let pwd: String?
    let status: Int
    let flow: Int64
    let flowMiB: Int64
    let num: Int
    let expTime: Int64
    let flowResetTime: Int
    let maxConn: Int
    let dailyQuotaGB: Int64
    let monthlyQuotaGB: Int64
    let groupIds: [Int64]?
}

struct UserTunnelGrant: Decodable, Identifiable, Sendable {
    let id: Int64
    let userId: Int64
    let tunnelId: Int64
    let tunnelName: String
    let status: Int
    let flow: Int64
    let flowMiB: Int64?
    let num: Int
    let expTime: Int64
    let flowResetTime: Int
    let speedId: Int64?
    let speedLimitName: String?
    let inFlow: Int64
    let outFlow: Int64

    var isEnabled: Bool { status == 1 }
    var expires: Date? { PanelExpiry.date(expTime) }
    var traffic: Double { Double(inFlow) + Double(outFlow) }
    var trafficLimit: String { TrafficAllowance(flow: flow, flowMiB: flowMiB ?? 0).title }
}

struct UserTunnelGrantInput: Encodable, Sendable {
    let id: Int64
    let flow: Int64
    let flowMiB: Int64
    let num: Int
    let expTime: Int64
    let flowResetTime: Int
    let speedId: Int64?
    let status: Int
}

struct UserTunnelAssignment: Encodable, Sendable {
    let tunnelId: Int64
    let speedId: Int64?
}

enum UserQuotaReset: String, CaseIterable, Identifiable, Sendable {
    case daily, monthly, all

    var id: Self { self }
    var title: String {
        switch self {
        case .daily: "重置每日配额"
        case .monthly: "重置每月配额"
        case .all: "重置每日和每月配额"
        }
    }
}

enum UserTrafficScope: Int, Sendable {
    case account = 1
    case tunnel = 2
}

struct TrafficAllowance: Sendable {
    static let unlimited = Int64(99_999)
    static let bytesPerMiB = Int64(1_048_576)
    static let bytesPerGiB = bytesPerMiB * 1_024

    let flow: Int64
    let flowMiB: Int64

    var isUnlimited: Bool { flow == Self.unlimited && flowMiB == 0 }
    var bytes: Double? {
        if isUnlimited { return nil }
        if flowMiB > 0 { return Double(flowMiB) * Double(Self.bytesPerMiB) }
        return Double(flow) * Double(Self.bytesPerGiB)
    }
    var title: String { bytes.map { Traffic($0).description } ?? "无限制" }
}

enum TrafficAllocationUnit: String, CaseIterable, Identifiable {
    case megabytes = "MB"
    case gigabytes = "GB"
    case terabytes = "TB"
    case petabytes = "PB"

    var id: Self { self }
    var factor: Int64 {
        switch self {
        case .megabytes: 1
        case .gigabytes: 1_024
        case .terabytes: 1_048_576
        case .petabytes: 1_073_741_824
        }
    }
}

struct TrafficAllowanceDraft: Equatable {
    var amount: String
    var unit: TrafficAllocationUnit
    var unlimited: Bool

    init(flow: Int64, flowMiB: Int64?) {
        let exact = flowMiB ?? 0
        unlimited = TrafficAllowance(flow: flow, flowMiB: exact).isUnlimited
        if exact > 0 {
            unit = TrafficAllocationUnit.allCases.reversed().first { exact % $0.factor == 0 } ?? .megabytes
            amount = String(exact / unit.factor)
        } else {
            unit = .gigabytes
            amount = unlimited ? "" : String(flow)
        }
    }

    func validated() throws -> TrafficAllowance {
        if unlimited { return TrafficAllowance(flow: TrafficAllowance.unlimited, flowMiB: 0) }
        let text = amount.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Double(text) else {
            throw PanelError.invalidInput("请输入有效的流量限制，最小为 1 MB。")
        }
        let megabytes = value * Double(unit.factor)
        guard let count = Int64(exactly: megabytes),
              count > 0, count <= Int64.max / TrafficAllowance.bytesPerMiB else {
            throw PanelError.invalidInput("流量限制须换算为正整数 MB，且不能超过面板容量。")
        }
        // Keep the old panel field as well as the exact quota.
        return TrafficAllowance(flow: (count - 1) / 1_024 + 1, flowMiB: count)
    }
}

enum PanelExpiry {
    static func date(_ milliseconds: Int64) -> Date? {
        guard milliseconds > 0 else { return nil }
        return Date(timeIntervalSince1970: Double(milliseconds) / 1_000)
    }

    static func title(_ date: Date?) -> String {
        date?.formatted(date: .abbreviated, time: .omitted) ?? "永久有效"
    }
}

struct ExpiryDraft {
    private let original: Int64?
    var date: Date
    var unlimited: Bool

    init(_ milliseconds: Int64?, now: Date = .now) {
        original = milliseconds
        let defaultDate = Calendar.current.date(byAdding: .year, value: 1, to: now) ?? now
        date = milliseconds.flatMap(PanelExpiry.date) ?? defaultDate
        unlimited = milliseconds.map { $0 <= 0 } ?? false
    }

    func milliseconds(calendar: Calendar = .current) throws -> Int64 {
        if unlimited { return 0 }
        if let original, let existing = PanelExpiry.date(original), calendar.isDate(date, inSameDayAs: existing) {
            return original
        }
        guard let end = calendar.dateInterval(of: .day, for: date)?.end,
              let value = Int64(exactly: end.addingTimeInterval(-1).timeIntervalSince1970 * 1_000),
              value > 0 else {
            throw PanelError.invalidInput("请选择有效的到期日期。")
        }
        return value
    }
}

extension PanelAPI {
    func managedUsers() async throws -> [ManagedUser] {
        try require(await post("user/list"))
    }

    func userGroupOptions() async throws -> [PanelGroup] {
        try require(await post("group/user/list"))
    }

    func userGroupIDs(_ id: Int64) async throws -> [Int64] {
        try require(await post("user/groups", body: RecordID(id: id)))
    }

    func saveUser(_ input: UserInput) async throws -> [String] {
        struct Saved: Decodable { let warnings: [String]? }

        let path = input.id == nil ? "user/create" : "user/update"
        let reply: Saved? = try await post(path, body: input, timeout: 120)
        return reply?.warnings ?? []
    }

    func deleteUser(_ id: Int64) async throws {
        try await mutate("user/delete", body: RecordID(id: id), timeout: 120)
    }

    func resetUserTraffic(_ id: Int64, scope: UserTrafficScope) async throws {
        struct Reset: Encodable { let id: Int64; let type: Int }

        try await mutate("user/reset", body: Reset(id: id, type: scope.rawValue))
    }

    func resetUserQuota(_ id: Int64, scope: UserQuotaReset) async throws {
        struct Reset: Encodable { let userId: Int64; let scope: String }

        try await mutate("user/quota/reset", body: Reset(userId: id, scope: scope.rawValue), timeout: 120)
    }

    func userTunnelGrants(_ id: Int64) async throws -> [UserTunnelGrant] {
        try require(await post("tunnel/user/list", body: ["userId": id]))
    }

    func assignUserTunnels(_ id: Int64, tunnels: [UserTunnelAssignment]) async throws {
        struct Assignment: Encodable { let userId: Int64; let tunnels: [UserTunnelAssignment] }

        try await mutate("tunnel/user/batch-assign", body: Assignment(userId: id, tunnels: tunnels), timeout: 120)
    }

    func updateUserTunnel(_ input: UserTunnelGrantInput) async throws {
        try await mutate("tunnel/user/update", body: input, timeout: 120)
    }

    func removeUserTunnel(_ id: Int64) async throws {
        try await mutate("tunnel/user/remove", body: RecordID(id: id), timeout: 120)
    }

    func monitoringUsers() async throws -> Set<Int64> {
        struct Permission: Decodable { let userId: Int64 }

        let permissions: [Permission] = try require(await get("monitor/permission/list"))
        return Set(permissions.map(\.userId))
    }

    func setUserMonitoring(_ id: Int64, enabled: Bool) async throws {
        let operation = enabled ? "assign" : "remove"
        try await mutate("monitor/permission/\(operation)", body: ["userId": id])
    }
}
