import Foundation

struct MonitoredTunnel: Decodable, Identifiable, Sendable {
    let id: Int64
    let name: String
    let status: Int

    var isEnabled: Bool { status == 1 }
}

struct TunnelMeasurement: Decodable, Identifiable, Sendable {
    let timestamp: Int64
    let bytesIn: Int64
    let bytesOut: Int64
    let connections: Int64
    let errors: Int64

    var id: Int64 { timestamp }
    var date: Date { Date(timeIntervalSince1970: Double(timestamp) / 1_000) }
}

struct TunnelQualityReading: Decodable, Identifiable, Sendable {
    let tunnelId: Int64
    let timestamp: Int64
    let entryToExitLatency: Double
    let exitToBingLatency: Double
    let entryToExitLoss: Double
    let exitToBingLoss: Double
    let probeTargetHost: String?
    let probeTargetPort: Int?
    let success: Bool
    let errorMessage: String?
    let chainDetails: String?

    var id: Int64 { timestamp }
    var date: Date { Date(timeIntervalSince1970: Double(timestamp) / 1_000) }

    var endpoint: String? {
        guard let host = probeTargetHost, !host.isEmpty, let port = probeTargetPort, port > 0 else { return nil }
        return host.contains(":") && !host.hasPrefix("[") ? "[\(host)]:\(port)" : "\(host):\(port)"
    }

    func routeDetails() throws -> TunnelQualityRoute? {
        guard let chainDetails, !chainDetails.isEmpty else { return nil }
        return try JSONDecoder().decode(TunnelQualityRoute.self, from: Data(chainDetails.utf8))
    }

    private enum Keys: String, CodingKey {
        case tunnelId, timestamp, entryToExitLatency, exitToBingLatency, entryToExitLoss, exitToBingLoss
        case probeTargetHost, probeTargetPort, success, errorMessage, chainDetails
    }

    init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: Keys.self)
        tunnelId = try fields.decode(Int64.self, forKey: .tunnelId)
        timestamp = try fields.decode(Int64.self, forKey: .timestamp)
        entryToExitLatency = try fields.decode(Double.self, forKey: .entryToExitLatency)
        exitToBingLatency = try fields.decode(Double.self, forKey: .exitToBingLatency)
        entryToExitLoss = try fields.decode(Double.self, forKey: .entryToExitLoss)
        exitToBingLoss = try fields.decode(Double.self, forKey: .exitToBingLoss)
        probeTargetHost = try fields.decodeIfPresent(String.self, forKey: .probeTargetHost)
        probeTargetPort = try fields.decodeIfPresent(Int.self, forKey: .probeTargetPort)
        if let flag = try? fields.decode(Bool.self, forKey: .success) {
            success = flag
        } else {
            success = try fields.decode(Int.self, forKey: .success) == 1
        }
        errorMessage = try fields.decodeIfPresent(String.self, forKey: .errorMessage)
        chainDetails = try fields.decodeIfPresent(String.self, forKey: .chainDetails)
    }
}

struct TunnelQualityRoute: Decodable, Sendable {
    struct Hop: Decodable, Sendable {
        let fromNodeId: Int64
        let fromNodeName: String
        let toNodeId: Int64
        let toNodeName: String
        let latency: Double
        let loss: Double
        let targetIp: String?
        let targetPort: Int?
        let hopIndex: Int?
        let selected: Bool?
        let errorMessage: String?

        var from: String { fromNodeName.isEmpty ? "节点 \(fromNodeId)" : fromNodeName }
        var to: String {
            if !toNodeName.isEmpty { return toNodeName }
            return targetIp ?? "节点 \(toNodeId)"
        }
    }

    let primaryPath: [Hop]?
    let candidateHops: [Hop]?
}

struct TunnelQualitySettings: Equatable, Sendable {
    let enabled: Bool
    let interval: Int
}

extension PanelAPI {
    func monitoredTunnels() async throws -> [MonitoredTunnel] {
        try require(await get("monitor/tunnels"))
    }

    func currentTunnelQuality() async throws -> [TunnelQualityReading] {
        try require(await get("monitor/tunnels/quality"))
    }

    func tunnelQualityHistory(_ id: Int64, range: MonitorHistoryRange) async throws -> [TunnelQualityReading] {
        try require(await get("monitor/tunnels/\(id)/quality", query: range.query(), timeout: 60))
    }

    func tunnelMeasurements(_ id: Int64, range: MonitorHistoryRange) async throws -> [TunnelMeasurement] {
        try require(await get("monitor/tunnels/\(id)/metrics", query: range.query(), timeout: 60))
    }

    func tunnelQualitySettings() async throws -> TunnelQualitySettings {
        async let enabled = configurationValue("monitor_tunnel_quality_enabled")
        async let interval = configurationValue("monitor_tunnel_quality_interval_sec")
        let (flag, seconds) = try await (enabled, interval)
        let value = seconds.flatMap(Int.init)
        return TunnelQualitySettings(
            enabled: flag.map { $0 == "true" } ?? true,
            interval: value.flatMap { (1...3_600).contains($0) ? $0 : nil } ?? 1
        )
    }

}
