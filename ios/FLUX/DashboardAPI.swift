import Foundation

struct PanelAnnouncement: Decodable, Identifiable, Sendable {
    let content: String
    let enabled: Int
    let updateTime: Int64?

    var id: Int64 { updateTime ?? 0 }
    var isVisible: Bool { enabled == 1 && !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

struct DashboardTunnelPermission: Decodable, Identifiable, Sendable {
    let id: Int64
    let tunnelId: Int64
    let tunnelName: String
    let tunnelFlow: Int
    let flow: Int64
    let flowMiB: Int64?
    let inFlow: Int64
    let outFlow: Int64
    let num: Int
    let flowResetTime: Int
    let expTime: Int64

    var used: Double { Double(inFlow) + Double(outFlow) }
    var allowance: TrafficAllowance { TrafficAllowance(flow: flow, flowMiB: flowMiB ?? 0) }
    var expires: Date? { PanelExpiry.date(expTime) }
}

enum RenewalCycle: String, CaseIterable, Identifiable, Sendable {
    case month, quarter, year

    var id: Self { self }
    var months: Int {
        switch self {
        case .month: 1
        case .quarter: 3
        case .year: 12
        }
    }
    var title: String {
        switch self {
        case .month: "月付"
        case .quarter: "季付"
        case .year: "年付"
        }
    }

    func dueDate(from anchor: Date, now: Date, calendar: Calendar = Calendar(identifier: .gregorian)) -> Date? {
        var due = anchor
        while due < now {
            var date = calendar.dateComponents([.era, .year, .month, .day, .hour, .minute, .second, .nanosecond], from: due)
            guard let day = date.day else { return nil }
            date.day = 1
            guard let monthStart = calendar.date(from: date),
                  let nextMonth = calendar.date(byAdding: .month, value: months, to: monthStart),
                  let next = calendar.date(byAdding: .day, value: day - 1, to: nextMonth),
                  next > due else { return nil }
            due = next
        }
        return due
    }
}

struct DashboardRenewalRecord: Decodable, Sendable {
    let id: Int64
    let name: String
    let remark: String?
    let expiryTime: Int64?
    let renewalCycle: String?
    let expiryReminderDismissed: Int?

    func reminder(at now: Date) -> DashboardRenewal? {
        guard (expiryReminderDismissed ?? 0) == 0,
              let anchor = expiryTime.flatMap(PanelExpiry.date),
              let cycle = renewalCycle.flatMap(RenewalCycle.init(rawValue:)),
              let due = cycle.dueDate(from: anchor, now: now),
              due.timeIntervalSince(now) <= 7 * 86_400 else { return nil }
        return DashboardRenewal(id: id, name: name, remark: remark, cycle: cycle, due: due)
    }
}

struct DashboardRenewal: Identifiable, Sendable {
    let id: Int64
    let name: String
    let remark: String?
    let cycle: RenewalCycle
    let due: Date

    var status: String {
        let days = Int(ceil(due.timeIntervalSinceNow / 86_400))
        if days <= 0 { return "今天到期" }
        if days == 1 { return "明天到期" }
        return "\(days) 天后到期"
    }
}

struct DashboardExpiryWarnings: Sendable {
    let fingerprint: String
    let messages: [String]

    init(data: DashboardData, now: Date = .now) {
        var parts = ["account:\(data.userInfo.expTime ?? 0)"]
        var warnings: [String] = []

        func append(_ title: String, expiry: Date?) {
            guard let expiry else { return }
            let remaining = expiry.timeIntervalSince(now)
            if remaining <= 0 {
                warnings.append("\(title)已过期。")
            } else if remaining <= 7 * 86_400 {
                let days = Int(ceil(remaining / 86_400))
                warnings.append(days == 1 ? "\(title)将于明天到期。" : "\(title)将于 \(days) 天后到期。")
            }
        }

        append("账号", expiry: data.userInfo.expiry)
        for tunnel in data.tunnelPermissions.sorted(by: { $0.id < $1.id }) {
            parts.append("\(tunnel.id):\(tunnel.expTime)")
            append("隧道「\(tunnel.tunnelName)」", expiry: tunnel.expires)
        }

        fingerprint = parts.joined(separator: "|")
        messages = warnings
    }
}

extension PanelAPI {
    func announcement() async throws -> PanelAnnouncement {
        try require(await get("announcement/get"))
    }

    func dashboardRenewals(now: Date = .now) async throws -> [DashboardRenewal] {
        let nodes: [DashboardRenewalRecord] = try require(await post("node/list"))
        return nodes.compactMap { $0.reminder(at: now) }.sorted {
            $0.due == $1.due ? $0.id < $1.id : $0.due < $1.due
        }
    }
}
