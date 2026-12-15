import Foundation

enum NodeForwardingMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case agent, nftables

    var id: Self { self }
    var title: String { self == .agent ? "Agent" : "nftables" }
}

struct ManagedNode: Decodable, Identifiable, Sendable {
    let id: Int64
    let name: String
    let remark: String?
    let expiryTime: Int64?
    let renewalCycle: String?
    let expiryReminderDismissed: Int
    let serverIp: String
    let serverIpV4: String?
    let serverIpV6: String?
    let extraIPs: String?
    let port: String
    let tcpListenAddr: String
    let udpListenAddr: String
    let interfaceName: String?
    let version: String?
    let http: Int
    let tls: Int
    let socks: Int
    var status: Int
    let isRemote: Int
    let remoteUrl: String?
    let syncError: String?
    let forwardMode: NodeForwardingMode
    let deleteState: Int
    let sshConfig: NodeSSHSettings?

    var remote: Bool { isRemote == 1 }
    var online: Bool { status == 1 && syncError == nil }
    var canUpgrade: Bool { !remote && forwardMode == .agent && online }
    var renewalAnchor: Date? { expiryTime.flatMap(PanelExpiry.date) }
    var cycle: RenewalCycle? { renewalCycle.flatMap(RenewalCycle.init(rawValue:)) }

    func nextRenewal(at now: Date) -> Date? {
        guard let cycle, let renewalAnchor else { return nil }
        return cycle.dueDate(from: renewalAnchor, now: now)
    }
}

enum NodeSSHAuthentication: String, Codable, CaseIterable, Identifiable, Sendable {
    case password
    case privateKey = "private_key"

    var id: Self { self }
    var title: String { self == .password ? "密码" : "私钥" }
}

enum NodeSSHElevation: String, Codable, CaseIterable, Identifiable, Sendable {
    case none, sudo
    case sudoSU = "sudo_su"

    var id: Self { self }
    var title: String {
        switch self {
        case .none: "直接执行"
        case .sudo: "sudo"
        case .sudoSU: "sudo su"
        }
    }
}

struct NodeSSHSettings: Decodable, Sendable {
    let host: String
    let port: Int
    let username: String
    let authType: NodeSSHAuthentication
    let sudoMode: NodeSSHElevation
}

struct NodeSSHInput: Encodable, Sendable {
    let host: String
    let port: Int
    let username: String
    let authType: NodeSSHAuthentication
    let password: String?
    let privateKey: String?
    let passphrase: String?
    let sudoMode: NodeSSHElevation
}

struct NodeInput: Encodable, Sendable {
    let id: Int64?
    let name: String
    let remark: String
    let expiryTime: Int64
    let renewalCycle: String
    let serverIp: String
    let serverIpV4: String
    let serverIpV6: String
    let extraIPs: String
    let port: String
    let tcpListenAddr: String
    let udpListenAddr: String
    let interfaceName: String
    let forwardMode: NodeForwardingMode
    let sshConfig: NodeSSHInput?
    let http: Int
    let tls: Int
    let socks: Int
}

enum PanelReleaseChannel: String, Codable, CaseIterable, Identifiable, Sendable {
    case stable, dev

    var id: Self { self }
    var title: String { self == .stable ? "正式版" : "测试版" }
}

struct PanelRelease: Decodable, Identifiable, Sendable {
    let version: String
    let name: String
    let publishedAt: String

    var id: String { version }
}

struct NodeUpgradeResult: Decodable, Sendable {
    struct Item: Decodable, Identifiable, Sendable {
        let id: Int64
        let success: Bool
        let message: String
    }

    let version: String
    let results: [Item]
}

enum NodeNftablesAction: String, Sendable {
    case test, reconcile, clear

    var title: String {
        switch self {
        case .test: "测试 SSH 连接"
        case .reconcile: "重新下发 nftables"
        case .clear: "清除 nftables 转发"
        }
    }
}

struct RemoteNodeUsage: Decodable, Identifiable, Sendable {
    struct Binding: Decodable, Identifiable, Sendable {
        let bindingId: Int64
        let tunnelId: Int64
        let tunnelName: String
        let chainType: Int
        let hopInx: Int
        let allocatedPort: Int
        let updatedTime: Int64

        var id: Int64 { bindingId }
        var role: String {
            switch chainType {
            case 1: "入口"
            case 2: "第 \(hopInx) 跳"
            case 3: "出口"
            default: "未标记链路"
            }
        }
    }

    let nodeId: Int64
    let nodeName: String
    let remoteUrl: String
    let shareId: Int64
    let portRangeStart: Int
    let portRangeEnd: Int
    let maxBandwidth: Int64
    let currentFlow: Int64
    let expiryTime: Int64
    let usedPorts: [Int]
    let bindings: [Binding]
    let activeBindingNum: Int
    let syncError: String?

    var id: Int64 { nodeId }
    var portCount: Int { max(0, portRangeEnd - portRangeStart + 1) }
}

extension PanelAPI {
    func managedNodes() async throws -> [ManagedNode] {
        try require(await post("node/list", timeout: 40))
    }

    func saveManagedNode(_ input: NodeInput) async throws {
        try await mutate(input.id == nil ? "node/create" : "node/update", body: input, timeout: 40)
    }

    func reorderNodes(_ ids: [Int64]) async throws {
        let positions = ids.enumerated().map { RecordPosition(id: $0.element, inx: $0.offset) }
        try await mutate("node/update-order", body: ["nodes": positions])
    }

    func dismissNodeRenewal(_ id: Int64) async throws {
        try await mutate("node/dismiss-expiry-reminder", body: RecordID(id: id))
    }

    func removeNode(_ id: Int64, force: Bool) async throws {
        try await mutate(force ? "node/force-delete" : "node/delete", body: RecordID(id: id), timeout: 45)
    }

    func removeNodes(_ ids: [Int64], force: Bool) async throws -> BatchResult {
        try require(await post(
            force ? "node/batch-force-delete" : "node/batch-delete", body: RecordIDs(ids: ids),
            timeout: max(45, Double(ids.count) * 35 + 5)
        ))
    }

    func nodeInstallCommand(_ id: Int64, channel: PanelReleaseChannel) async throws -> String {
        struct Request: Encodable {
            let id: Int64
            let channel: PanelReleaseChannel
        }

        return try require(await post("node/install", body: Request(id: id, channel: channel)))
    }

    func nodeReleases(_ channel: PanelReleaseChannel) async throws -> [PanelRelease] {
        try require(await post("node/releases", body: ["channel": channel]))
    }

    func upgradeNode(_ id: Int64, channel: PanelReleaseChannel, version: String) async throws -> NodeUpgradeResult {
        struct Request: Encodable {
            let id: Int64
            let version: String
            let channel: PanelReleaseChannel
        }
        struct Receipt: Decodable {
            let version: String
            let message: String
        }

        let receipt: Receipt = try require(await post(
            "node/upgrade", body: Request(id: id, version: version, channel: channel), timeout: 300
        ))
        return NodeUpgradeResult(
            version: receipt.version, results: [.init(id: id, success: true, message: receipt.message)]
        )
    }

    func upgradeNodes(_ ids: [Int64], channel: PanelReleaseChannel, version: String) async throws -> NodeUpgradeResult {
        struct Request: Encodable {
            let ids: [Int64]
            let version: String
            let channel: PanelReleaseChannel
        }

        return try require(await post(
            "node/batch-upgrade", body: Request(ids: ids, version: version, channel: channel), timeout: 900
        ))
    }

    func rollbackNode(_ id: Int64) async throws -> String {
        struct Receipt: Decodable { let message: String }
        let receipt: Receipt = try require(await post("node/rollback", body: RecordID(id: id), timeout: 40))
        return receipt.message
    }

    func nftables(_ action: NodeNftablesAction, node: Int64) async throws {
        try await mutate("node/nftables/\(action.rawValue)", body: ["nodeId": node], timeout: 60)
    }

    func importRemoteNode(address: String, token: String) async throws {
        try await mutate("federation/node/import", body: ["remoteUrl": address, "token": token], timeout: 40)
    }

    func remoteNodeUsage() async throws -> [RemoteNodeUsage] {
        try require(await post("federation/share/remote-usage/list", timeout: 40))
    }
}
