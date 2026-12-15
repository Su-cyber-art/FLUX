import Foundation

enum MonitorHistoryRange: Int, CaseIterable, Identifiable, Sendable {
    case fifteenMinutes = 900
    case hour = 3_600
    case sixHours = 21_600
    case day = 86_400

    var id: Self { self }
    var title: String {
        switch self {
        case .fifteenMinutes: "15 分钟"
        case .hour: "1 小时"
        case .sixHours: "6 小时"
        case .day: "24 小时"
        }
    }

    func query(ending now: Date = .now) -> [URLQueryItem] {
        let end = Int64(now.timeIntervalSince1970 * 1_000)
        return [
            URLQueryItem(name: "start", value: String(end - Int64(rawValue) * 1_000)),
            URLQueryItem(name: "end", value: String(end))
        ]
    }
}

struct NodeMetricSample: Decodable, Identifiable, Sendable {
    let id: Int64
    let timestamp: Int64
    let metrics: NodeMetrics

    var date: Date { Date(timeIntervalSince1970: Double(timestamp) / 1_000) }

    private enum Keys: String, CodingKey { case id, timestamp }

    init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: Keys.self)
        id = try fields.decode(Int64.self, forKey: .id)
        timestamp = try fields.decode(Int64.self, forKey: .timestamp)
        metrics = try NodeMetrics(from: decoder)
    }
}

extension PanelAPI {
    func nodeHistory(_ id: Int64, range: MonitorHistoryRange) async throws -> [NodeMetricSample] {
        try require(await get("monitor/nodes/\(id)/metrics", query: range.query(), timeout: 60))
    }
}
