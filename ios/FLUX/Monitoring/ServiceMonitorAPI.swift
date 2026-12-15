import Foundation

enum ServiceProbeProtocol: String, Codable, CaseIterable, Identifiable, Sendable {
    case tcp, icmp

    var id: Self { self }
    var title: String { rawValue.uppercased() }
}

struct ServiceMonitorRecord: Decodable, Identifiable, Sendable {
    let id: Int64
    let name: String
    let type: String
    let target: String
    let intervalSec: Int
    let timeoutSec: Int
    let nodeId: Int64
    let enabled: Int

    var probe: ServiceProbeProtocol? { ServiceProbeProtocol(rawValue: type) }
    var isEnabled: Bool { enabled == 1 }
}

struct ServiceMonitorInput: Encodable, Sendable {
    let id: Int64?
    let name: String
    let type: ServiceProbeProtocol
    let target: String
    let intervalSec: Int
    let timeoutSec: Int
    let nodeId: Int64
    let enabled: Int
}

struct ServiceMonitorLimits: Decodable, Sendable {
    let checkerScanIntervalSec: Int
    let minIntervalSec: Int
    let defaultIntervalSec: Int
    let minTimeoutSec: Int
    let defaultTimeoutSec: Int
    let maxTimeoutSec: Int

    func isStale(_ result: ServiceProbeResult, monitor: ServiceMonitorRecord, now: Date) -> Bool {
        let interval = max(monitor.intervalSec, minIntervalSec)
        let secondsAllowed = Double(interval) + Double(checkerScanIntervalSec) + 35
        return monitor.isEnabled && now.timeIntervalSince(result.date) > secondsAllowed
    }
}

struct ServiceProbeResult: Decodable, Identifiable, Sendable {
    let id: Int64
    let monitorId: Int64
    let timestamp: Int64
    let success: Int
    let latencyMs: Double
    let errorMessage: String

    var passed: Bool { success == 1 }
    var date: Date { Date(timeIntervalSince1970: Double(timestamp) / 1_000) }
    var latency: String { "\(latencyMs.formatted(.number.precision(.fractionLength(0...1)))) ms" }
}

extension PanelAPI {
    func serviceMonitors() async throws -> [ServiceMonitorRecord] {
        try require(await get("monitor/services"))
    }

    func serviceLimits() async throws -> ServiceMonitorLimits {
        try require(await get("monitor/services/limits"))
    }

    func latestServiceResults() async throws -> [ServiceProbeResult] {
        try require(await get("monitor/services/latest-results"))
    }

    func serviceHistory(_ id: Int64, range: MonitorHistoryRange) async throws -> [ServiceProbeResult] {
        try require(await get("monitor/services/\(id)/results", query: range.query(), timeout: 60))
    }

    func saveServiceMonitor(_ value: ServiceMonitorInput) async throws {
        try await mutate(value.id == nil ? "monitor/services/create" : "monitor/services/update", body: value)
    }

    func deleteServiceMonitor(_ id: Int64) async throws {
        try await mutate("monitor/services/delete", body: RecordID(id: id))
    }

    func runServiceMonitor(_ id: Int64) async throws -> ServiceProbeResult {
        try require(await post("monitor/services/run", body: RecordID(id: id), timeout: 75))
    }
}
