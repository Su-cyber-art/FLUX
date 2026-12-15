import Foundation

struct PanelShare: Decodable, Identifiable, Sendable {
    struct Port: Decodable, Identifiable, Sendable {
        let runtimeId: Int64
        let port: Int
        let role: String
        let `protocol`: String
        let resourceKey: String
        let applied: Int
        let updatedTime: Int64

        var id: Int64 { runtimeId }
    }

    let id: Int64
    let name: String
    let nodeId: Int64
    let token: String
    let maxBandwidth: Int64
    let expiryTime: Int64
    let portRangeStart: Int
    let portRangeEnd: Int
    let currentFlow: Int64
    let isActive: Int
    let allowedDomains: String
    let allowedIps: String
    let usedPorts: [Int]
    let usedPortDetails: [Port]
    let activeRuntimeNum: Int

    var expires: Date? { PanelExpiry.date(expiryTime) }
    var limitText: String { maxBandwidth > 0 ? Traffic(Double(maxBandwidth)).description : "不限" }
    var status: String {
        if isActive != 1 { return "停用" }
        if let expires, expires <= .now { return "已过期" }
        if maxBandwidth > 0, currentFlow >= maxBandwidth { return "已达流量上限" }
        return "可用"
    }
}

struct PanelShareInput: Encodable, Sendable {
    let id: Int64?
    let nodeId: Int64?
    let name: String
    let maxBandwidth: Int64
    let expiryTime: Int64
    let portRangeStart: Int
    let portRangeEnd: Int
    let allowedDomains: String
    let allowedIps: String
}

extension PanelAPI {
    func panelShares() async throws -> [PanelShare] {
        try require(await post("federation/share/list"))
    }

    func savePanelShare(_ input: PanelShareInput) async throws {
        try await mutate(input.id == nil ? "federation/share/create" : "federation/share/update", body: input)
    }

    func deletePanelShare(_ id: Int64) async throws {
        try await mutate("federation/share/delete", body: RecordID(id: id), timeout: 120)
    }

    func resetPanelShareTraffic(_ id: Int64) async throws {
        try await mutate("federation/share/reset-flow", body: RecordID(id: id))
    }
}
