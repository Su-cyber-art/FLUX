import Foundation

struct RecordID: Encodable, Sendable {
    let id: Int64
}

struct RecordIDs: Encodable, Sendable {
    let ids: [Int64]
}

struct RecordPosition: Encodable, Sendable {
    let id: Int64
    let inx: Int
}

struct BatchResult: Decodable, Sendable {
    struct Failure: Decodable, Sendable {
        let id: Int64
        let name: String?
        let reason: String

        var title: String { name ?? "记录 \(id)" }
    }

    let successCount: Int
    let failCount: Int
    let failures: [Failure]?
}

struct SpeedLimit: Decodable, Identifiable, Sendable {
    let id: Int64
    let name: String
    let speed: Int
    let status: Int

    var isActive: Bool { status == 1 }
    var representsUnlimited: Bool { name.trimmingCharacters(in: .whitespacesAndNewlines) == "不限速" }
    var displayRate: String { "\(speed.formatted()) Mbps" }
}

struct SpeedLimitInput: Encodable, Sendable {
    let id: Int64?
    let name: String
    let speed: Int
    let status: Int
}

struct TunnelChoice: Decodable, Identifiable, Hashable, Sendable {
    let id: Int64
    let name: String
    let portRangeMin: Int?
    let portRangeMax: Int?

    var portRange: ClosedRange<Int>? {
        guard let portRangeMin, let portRangeMax, portRangeMin > 0, portRangeMin <= portRangeMax else { return nil }
        return portRangeMin...portRangeMax
    }
}

struct ForwardOptions: Sendable {
    struct Entry: Sendable {
        let addresses: [String]
        let defaultBindOnly: Bool
    }

    let tunnels: [TunnelChoice]
    let speedLimits: [SpeedLimit]
    let entries: [Int64: Entry]
}

enum ForwardStrategy: String, CaseIterable, Sendable {
    case fifo, round, rand, hash

    var title: String {
        switch self {
        case .fifo: "主备"
        case .round: "轮询"
        case .rand: "随机"
        case .hash: "IP 哈希"
        }
    }
}

enum ForwardAction: String, Identifiable, Sendable {
    case pause, resume, delete, forceDelete = "force-delete", resetFlow = "reset-flow"
    case redeploy, changeTunnel = "change-tunnel"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pause: "暂停"
        case .resume: "启用"
        case .delete: "删除"
        case .forceDelete: "强制删除"
        case .resetFlow: "重置流量"
        case .redeploy: "重新下发"
        case .changeTunnel: "更换隧道"
        }
    }

    var requiresConfirmation: Bool { self == .delete || self == .forceDelete || self == .resetFlow }
}

struct ForwardInput: Encodable, Sendable {
    let id: Int64?
    let name: String
    let tunnelId: Int64
    let inPort: Int?
    let inIp: String?
    let remoteAddr: String
    let strategy: ForwardStrategy
    var maxConn: Int? = nil
    var ipMaxConn: Int? = nil
    var proxyProtocolReceive: Int? = nil
    var proxyProtocolSend: Int? = nil
    var includeLimits = false
    var speedId: Int64? = nil
    var ipSpeedId: Int64? = nil

    private enum CodingKeys: String, CodingKey {
        case id, name, tunnelId, inPort, inIp, remoteAddr, strategy, speedId, ipSpeedId
        case maxConn, ipMaxConn, proxyProtocolReceive, proxyProtocolSend, proxyProtocol
    }

    func encode(to encoder: any Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encodeIfPresent(id, forKey: .id)
        try fields.encode(name, forKey: .name)
        try fields.encode(tunnelId, forKey: .tunnelId)
        try fields.encodeIfPresent(inPort, forKey: .inPort)
        try fields.encodeIfPresent(inIp, forKey: .inIp)
        try fields.encode(remoteAddr, forKey: .remoteAddr)
        try fields.encode(strategy.rawValue, forKey: .strategy)
        try fields.encodeIfPresent(maxConn, forKey: .maxConn)
        try fields.encodeIfPresent(ipMaxConn, forKey: .ipMaxConn)
        try fields.encodeIfPresent(proxyProtocolReceive, forKey: .proxyProtocolReceive)
        try fields.encodeIfPresent(proxyProtocolSend, forKey: .proxyProtocolSend)
        try fields.encodeIfPresent(proxyProtocolSend, forKey: .proxyProtocol)
        if includeLimits {
            // Null removes an existing assignment. An absent member field keeps it.
            try fields.encode(speedId, forKey: .speedId)
            try fields.encode(ipSpeedId, forKey: .ipSpeedId)
        }
    }
}

private struct ForwardTunnelDetail: Decodable, Sendable {
    struct Node: Decodable, Sendable { let nodeId: Int64 }

    let id: Int64
    let inIp: String?
    let inNodeId: [Node]?
}

private struct ForwardEntryNode: Decodable, Sendable {
    let id: Int64
    let forwardMode: String?
    let serverIp: String?
    let serverIpV4: String?
    let serverIpV6: String?
    let extraIPs: String?

    var addresses: [String] {
        [serverIp, serverIpV4, serverIpV6, extraIPs].compactMap { $0 }
            .flatMap { $0.split(whereSeparator: { $0 == "," || $0.isWhitespace }) }
            .map(String.init)
    }
}

extension PanelAPI {
    func forwardTunnels() async throws -> [TunnelChoice] {
        try require(await post("tunnel/user/tunnel"))
    }

    func forwardOptions(admin: Bool) async throws -> ForwardOptions {
        guard admin else {
            return try await ForwardOptions(tunnels: forwardTunnels(), speedLimits: [], entries: [:])
        }

        async let choices = forwardTunnels()
        async let limits = speedLimits()
        async let details: [ForwardTunnelDetail] = require(await post("tunnel/list"))
        async let nodes: [ForwardEntryNode] = require(await post("node/list"))
        let (tunnels, speedRules, allDetails, allNodes) = try await (choices, limits, details, nodes)
        let nodesByID = Dictionary(uniqueKeysWithValues: allNodes.map { ($0.id, $0) })
        let entries = allDetails.map { tunnel in
            let ids = tunnel.inNodeId ?? []
            if ids.count > 1 || ids.contains(where: { nodesByID[$0.nodeId]?.forwardMode == "nftables" }) {
                return (tunnel.id, ForwardOptions.Entry(addresses: [], defaultBindOnly: true))
            }
            let found = ids.flatMap { nodesByID[$0.nodeId]?.addresses ?? [] }
            let fallback = tunnel.inIp?.split(separator: ",").map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            } ?? []
            let ips = found.isEmpty ? fallback : found

            return (tunnel.id, ForwardOptions.Entry(addresses: Array(Set(ips)).sorted(), defaultBindOnly: false))
        }

        return ForwardOptions(
            tunnels: tunnels,
            speedLimits: speedRules.filter { !$0.representsUnlimited },
            entries: Dictionary(uniqueKeysWithValues: entries)
        )
    }

    func saveForward(_ input: ForwardInput) async throws -> [String] {
        struct Saved: Decodable { let warnings: [String]? }
        let path = input.id == nil ? "forward/create" : "forward/update"
        let result: Saved? = try await post(path, body: input, timeout: 90)
        return result?.warnings ?? []
    }

    func forwardAction(_ action: ForwardAction, id: Int64) async throws {
        try await mutate("forward/\(action.rawValue)", body: RecordID(id: id), timeout: 90)
    }

    func forwardBatch(_ action: ForwardAction, ids: [Int64]) async throws -> BatchResult {
        try require(await post("forward/batch-\(action.rawValue)", body: RecordIDs(ids: ids), timeout: 120))
    }

    func moveForwards(_ ids: [Int64], to tunnelId: Int64) async throws -> BatchResult {
        struct Move: Encodable {
            let forwardIds: [Int64]
            let targetTunnelId: Int64
        }
        return try require(await post("forward/batch-change-tunnel", body: Move(forwardIds: ids, targetTunnelId: tunnelId), timeout: 120))
    }

    func orderForwards(_ ids: [Int64]) async throws {
        struct Order: Encodable { let forwards: [RecordPosition] }
        try await mutate("forward/update-order", body: Order(
            forwards: ids.enumerated().map { RecordPosition(id: $0.element, inx: $0.offset) }
        ))
    }

    func speedLimits() async throws -> [SpeedLimit] {
        try require(await post("speed-limit/list"))
    }

    func saveSpeedLimit(_ input: SpeedLimitInput) async throws {
        try await mutate(input.id == nil ? "speed-limit/create" : "speed-limit/update", body: input)
    }

    func deleteSpeedLimit(_ id: Int64) async throws {
        try await mutate("speed-limit/delete", body: RecordID(id: id))
    }
}
