import Foundation

struct TunnelRecord: Decodable, Identifiable, Sendable {
    let id: Int64
    let name: String
    let type: Int
    let flow: Int
    let trafficRatio: Double
    let status: Int
    let createdTime: Int64
    let inIp: String?
    let ipPreference: String
    let probeTargetHost: String
    let probeTargetPort: Int
    let inNodeId: [TunnelRouteNode]
    let outNodeId: [TunnelRouteNode]
    let chainNodes: [[TunnelRouteNode]]
    let bestExitState: TunnelBestExit?

    var isRelay: Bool { type == 2 }
    var isEnabled: Bool { status == 1 }
    var typeTitle: String { isRelay ? "隧道转发" : "端口转发" }
    var flowTitle: String { flow == 2 ? "双向计算" : "单向计算" }
    var nodeIDs: [Int64] { (inNodeId + chainNodes.flatMap { $0 } + outNodeId).map(\.nodeId) }

    var probeEndpoint: String {
        let host = probeTargetHost.isEmpty ? "www.bing.com" : probeTargetHost
        let port = probeTargetPort > 0 ? probeTargetPort : 443
        return host.contains(":") && !host.hasPrefix("[") ? "[\(host)]:\(port)" : "\(host):\(port)"
    }
}

struct TunnelRouteNode: Codable, Sendable {
    let nodeId: Int64
    var `protocol`: String?
    var strategy: String?
    var connectIp: String?
}

struct TunnelBestExit: Decodable, Sendable {
    struct Item: Decodable, Identifiable, Sendable {
        let ownerNodeId: Int64
        let ownerNodeName: String
        let ownerRole: String
        let exitNodeName: String?
        let reason: String?

        var id: Int64 { ownerNodeId }
        var ownerTitle: String {
            let role = ownerRole == "chain" ? "中转" : "入口"
            return "\(role) · \(ownerNodeName.isEmpty ? String(ownerNodeId) : ownerNodeName)"
        }
    }

    let enabled: Bool
    let summary: String
    let status: String
    let reason: String?
    let items: [Item]
}

struct TunnelNodeOption: Decodable, Identifiable, Sendable {
    let id: Int64
    let name: String
    let status: Int
    let forwardMode: String
    let serverIp: String
    let serverIpV4: String?
    let serverIpV6: String?
    let extraIPs: String?

    var isOnline: Bool { status == 1 }
    var isNftables: Bool { forwardMode == "nftables" }

    var addresses: [String] {
        let primary = [serverIpV4, serverIpV6, serverIp].compactMap { $0 }
        let extras = (extraIPs ?? "").split(separator: ",").map(String.init)
        var seen = Set<String>()
        return (primary + extras).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}

struct TunnelInput: Encodable, Sendable {
    let id: Int64?
    let name: String
    let type: Int
    let flow: Int
    let trafficRatio: Double
    let status: Int
    let forwardMode: String
    let inIp: String
    let ipPreference: String
    let probeTargetHost: String
    let probeTargetPort: Int
    let inNodeId: [TunnelRouteNode]
    let outNodeId: [TunnelRouteNode]
    let chainNodes: [[TunnelRouteNode]]
}

struct TunnelRouteDraft: Identifiable {
    let id = UUID()
    var nodes: [TunnelRouteNode]

    var nodeIDs: [Int64] { nodes.map(\.nodeId) }
    var protocolName = "tls"
    var strategy = "round"
    var connectionIP = ""

    init(_ nodes: [TunnelRouteNode] = []) {
        self.nodes = nodes
        if let first = nodes.first {
            protocolName = first.protocol ?? "tls"
            strategy = first.strategy ?? "round"
            connectionIP = first.connectIp ?? ""
        }
    }

    mutating func toggle(_ id: Int64) {
        if let index = nodes.firstIndex(where: { $0.nodeId == id }) {
            nodes.remove(at: index)
        } else {
            nodes.append(TunnelRouteNode(nodeId: id, protocol: protocolName, strategy: strategy))
        }
        connectionIP = ""
        for index in nodes.indices { nodes[index].connectIp = nil }
    }

    mutating func setProtocol(_ value: String) {
        protocolName = value
        for index in nodes.indices { nodes[index].protocol = value }
    }

    mutating func setStrategy(_ value: String) {
        strategy = value
        for index in nodes.indices { nodes[index].strategy = value }
    }

    var payload: [TunnelRouteNode] {
        guard nodes.count == 1 else { return nodes }
        var node = nodes[0]
        node.connectIp = connectionIP
        return [node]
    }
}

struct TunnelDraft {
    let id: Int64?
    let status: Int
    var name: String
    var type: Int
    var flow: Int
    var ratio: String
    var addresses: String
    var ipPreference: String
    var probeHost: String
    var probePort: String
    var entry: TunnelRouteDraft
    var hops: [TunnelRouteDraft]
    var exit: TunnelRouteDraft

    init(_ record: TunnelRecord?) {
        id = record?.id
        status = record?.status ?? 1
        name = record?.name ?? ""
        type = record?.type ?? 1
        flow = record?.flow ?? 1
        ratio = record.map { String($0.trafficRatio) } ?? "1"
        addresses = record?.inIp?.replacingOccurrences(of: ",", with: "\n") ?? ""
        ipPreference = record?.ipPreference ?? ""
        probeHost = record?.probeTargetHost ?? ""
        probePort = record.flatMap { $0.probeTargetPort > 0 ? String($0.probeTargetPort) : nil } ?? ""
        entry = TunnelRouteDraft(record?.inNodeId ?? [])
        hops = record?.chainNodes.map(TunnelRouteDraft.init) ?? []
        exit = TunnelRouteDraft(record?.outNodeId ?? [])
    }

    func input(nftables: Bool) throws -> TunnelInput {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (2...50).contains(title.utf16.count) else {
            throw PanelError.invalidInput("隧道名称须为 2 至 50 个字符。")
        }
        guard !entry.nodes.isEmpty else { throw PanelError.invalidInput("请选择至少一个入口节点。") }
        if nftables, type != 1 || entry.nodes.count != 1 {
            throw PanelError.invalidInput("nftables 仅支持单入口的端口转发。")
        }
        if type == 2 {
            guard !exit.nodes.isEmpty else { throw PanelError.invalidInput("请选择至少一个出口节点。") }
            if hops.contains(where: { $0.nodes.isEmpty }) {
                throw PanelError.invalidInput("请为每一跳选择节点，或移除空的转发链。")
            }
        }

        let decimalSeparator = Locale.current.decimalSeparator ?? "."
        let ratioText = ratio.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let trafficRatio = Double(ratioText) ?? Double(ratioText.replacingOccurrences(of: decimalSeparator, with: ".")),
              trafficRatio > 0, trafficRatio <= 100 else {
            throw PanelError.invalidInput("流量倍率须大于 0 且不超过 100。")
        }

        let host = probeHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let portText = probePort.trimmingCharacters(in: .whitespacesAndNewlines)
        let port: Int
        if host.isEmpty, portText.isEmpty {
            port = 0
        } else {
            guard !host.isEmpty else { throw PanelError.invalidInput("请输入质量检测目标 Host。") }
            guard let parsed = Int(portText), (1...65535).contains(parsed) else {
                throw PanelError.invalidInput("质量检测端口须为 1 至 65535。")
            }
            port = parsed
        }

        let inIp = addresses.split(whereSeparator: { $0.isNewline || $0 == "," })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.joined(separator: ",")
        return TunnelInput(
            id: id, name: title, type: type, flow: flow, trafficRatio: trafficRatio, status: status,
            forwardMode: nftables ? "nftables" : "agent", inIp: inIp, ipPreference: type == 2 ? ipPreference : "",
            probeTargetHost: host, probeTargetPort: port, inNodeId: entry.nodes,
            outNodeId: type == 2 ? exit.payload : [], chainNodes: type == 2 ? hops.map(\.payload) : []
        )
    }
}

struct TunnelSaveResult: Decodable, Sendable {
    let runtimeStatus: String
    let tunnelId: Int64
    let message: String
    let failures: [BatchResult.Failure]?
}

struct TunnelRemovalPreview: Decodable, Sendable {
    struct Item: Decodable, Identifiable, Sendable {
        struct Rule: Decodable, Identifiable, Sendable {
            let id: Int64
            let name: String
            let userId: Int64
            let userName: String
            let inPort: Int
        }

        let tunnelId: Int64
        let tunnelName: String
        let forwardCount: Int
        let sampleForwards: [Rule]

        var id: Int64 { tunnelId }
    }

    let tunnelCount: Int
    let totalForwardCount: Int
    let items: [Item]
}

enum TunnelRemovalAction: String, Encodable, CaseIterable, Identifiable {
    case replace
    case deleteForwards = "delete_forwards"

    var id: Self { self }
    var title: String {
        switch self {
        case .replace: "迁移到另一个隧道"
        case .deleteForwards: "删除关联规则"
        }
    }
}

struct TunnelRemovalResult: Decodable, Sendable {
    let successCount: Int
    let failCount: Int
    let failures: [BatchResult.Failure]?
    let migratedCount: Int
    let deletedForwardCount: Int
    let portAdjustedCount: Int
    let warnings: [String]?
}

extension PanelAPI {
    func managedTunnels() async throws -> [TunnelRecord] {
        try require(await post("tunnel/list"))
    }

    func tunnelNodes() async throws -> [TunnelNodeOption] {
        try require(await post("node/list"))
    }

    func saveTunnel(_ data: TunnelInput) async throws -> TunnelSaveResult? {
        try await post(data.id == nil ? "tunnel/create" : "tunnel/update", body: data, timeout: 120)
    }

    func reorderTunnels(_ ids: [Int64]) async throws {
        let positions = ids.enumerated().map { RecordPosition(id: $0.element, inx: $0.offset) }
        try await mutate("tunnel/update-order", body: ["tunnels": positions])
    }

    func redeployTunnels(_ ids: [Int64]) async throws -> BatchResult {
        try require(await post("tunnel/batch-redeploy", body: RecordIDs(ids: ids), timeout: 120))
    }

    func previewTunnelRemoval(_ ids: [Int64]) async throws -> TunnelRemovalPreview {
        try require(await post("tunnel/batch-delete-preview", body: RecordIDs(ids: ids)))
    }

    func removeTunnels(
        _ ids: [Int64], action: TunnelRemovalAction, target: Int64?
    ) async throws -> TunnelRemovalResult {
        struct Removal: Encodable {
            let ids: [Int64]
            let action: TunnelRemovalAction
            let targetTunnelId: Int64?
        }

        return try require(await post(
            "tunnel/batch-delete-with-forwards",
            body: Removal(ids: ids, action: action, targetTunnelId: target),
            timeout: max(120, Double(ids.count) * 35 + 5)
        ))
    }
}
