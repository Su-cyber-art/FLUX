import Foundation

struct PanelSession: Codable, Equatable, Sendable {
    let panel: URL
    let account: LoginResult

    var api: PanelAPI { PanelAPI(panel: panel, token: account.token) }
}

struct LoginResult: Codable, Equatable, Sendable {
    let token: String
    let name: String
    let roleId: Int
    let requirePasswordChange: Bool?
}

struct DashboardData: Decodable, Sendable {
    let userInfo: UserQuota
    let tunnelPermissions: [DashboardTunnelPermission]
    let forwards: [ForwardRule]
    let statisticsFlows: [TrafficHour]
}

struct UserQuota: Decodable, Sendable {
    let flow: Double
    let flowMiB: Double?
    let inFlow: Double
    let outFlow: Double
    let num: Int
    let expTime: Int64?
    let flowResetTime: Int?

    var used: Double { inFlow + outFlow }

    var trafficLimit: Double? {
        if let flowMiB, flowMiB > 0 { return flowMiB * 1_048_576 }
        return flow == 99_999 ? nil : flow * 1_073_741_824
    }

    var ruleLimit: Int? { num == 99_999 ? nil : num }

    var expiry: Date? {
        guard let expTime, expTime > 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(expTime) / 1000)
    }
}

struct TrafficHour: Decodable, Sendable {
    let time: String
    let flow: Double
}

struct TrafficSample: Identifiable, Sendable {
    let id: Int
    let hour: String
    let bytes: Double
}

struct Traffic {
    let number: String
    let unit: String

    init(_ bytes: Double) {
        let units = ["B", "KB", "MB", "GB", "TB", "PB"]
        var value = max(0, bytes)
        var index = 0

        while value >= 1024 && index < units.count - 1 {
            value /= 1024
            index += 1
        }

        number = value.formatted(.number.precision(.fractionLength(index == 0 ? 0 : 2)))
        unit = units[index]
    }

    var description: String { "\(number) \(unit)" }

    static func samples(from hours: [TrafficHour]) -> [TrafficSample] {
        hours.enumerated().map { index, hour in
            TrafficSample(id: index, hour: hour.time, bytes: hour.flow)
        }
    }
}

struct ForwardRule: Decodable, Identifiable, Hashable, Sendable {
    let id: Int64
    let name: String
    let tunnelId: Int64?
    let tunnelName: String?
    let tunnelTrafficRatio: Double?
    let userId: Int64?
    let userName: String?
    let inIp: String?
    let bindIp: String?
    let inPort: Int?
    let remoteAddr: String?
    let inFlow: Double?
    let outFlow: Double?
    let status: Int
    let strategy: String?
    let speedId: Int64?
    let ipSpeedId: Int64?
    let ipMaxConn: Int?
    let maxConn: Int?
    let proxyProtocol: Int?
    let proxyProtocolReceive: Int?
    let proxyProtocolSend: Int?
    var federationShareFlow: Double? = nil

    var isRunning: Bool { status == 1 }
    var tunnel: String { tunnelName ?? "未命名隧道" }
    var directTraffic: Double { (inFlow ?? 0) + (outFlow ?? 0) }
    var traffic: Double { directTraffic > 0 ? directTraffic : (federationShareFlow ?? 0) }
    var targets: [String] { addresses(remoteAddr) }

    var entries: [String] {
        addresses(inIp).map { host in
            guard let inPort, inPort > 0, URL(string: "tcp://\(host)")?.port == nil else {
                return host
            }
            let isBareIPv6 = host.filter { $0 == ":" }.count > 1 && !host.hasPrefix("[")
            return isBareIPv6 ? "[\(host)]:\(inPort)" : "\(host):\(inPort)"
        }
    }

    private func addresses(_ value: String?) -> [String] {
        value?.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } ?? []
    }
}

struct MonitorAccess: Decodable, Sendable {
    let allowed: Bool
    let reason: String?
}

struct MonitorNode: Decodable, Identifiable, Sendable {
    let id: Int64
    let name: String
    var status: Int
    let version: String?

    var isOnline: Bool { status == 1 }
}

struct NodeMetrics: Decodable, Sendable {
    let cpuUsage: Double
    let memoryUsage: Double
    let diskUsage: Double
    let netInSpeed: Double?
    let netOutSpeed: Double?
    let tcpConns: Int?
    let udpConns: Int?
    let uptime: Int64?
    let netInBytes: UInt64?
    let netOutBytes: UInt64?
    let bytesReceived: UInt64?
    let bytesTransmitted: UInt64?
    let load1: Double?
    let load5: Double?
    let load15: Double?

    var downloadBytes: UInt64? { netInBytes ?? bytesReceived }
    var uploadBytes: UInt64? { netOutBytes ?? bytesTransmitted }
}

struct NodeUpgradeProgress: Decodable, Sendable {
    struct Values: Decodable, Sendable {
        let stage: String
        let percent: Int
    }

    let data: Values
    let message: String

    var stageTitle: String {
        switch data.stage {
        case "downloading": "下载"
        case "verifying": "验证"
        case "installing": "安装"
        default: "升级"
        }
    }
}

enum MonitorEvent: Decodable, Sendable {
    case status(Int64, Int)
    case metric(Int64, NodeMetrics)
    case deleted(Int64)
    case upgradeProgress(Int64, NodeUpgradeProgress)
    case ignored

    private enum CodingKeys: String, CodingKey { case id, type, data }

    init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        let type = try fields.decode(String.self, forKey: .type)
        guard ["status", "metric", "info", "node_deleted", "upgrade_progress"].contains(type) else {
            self = .ignored
            return
        }

        let id: Int64
        if let number = try? fields.decode(Int64.self, forKey: .id) {
            id = number
        } else {
            let value = try fields.decode(String.self, forKey: .id)
            guard let number = Int64(value) else {
                throw DecodingError.dataCorruptedError(forKey: .id, in: fields, debugDescription: "Invalid node ID")
            }
            id = number
        }

        switch type {
        case "status":
            self = .status(id, try fields.decode(Int.self, forKey: .data))
        case "info":
            self = .status(id, 1)
        case "node_deleted":
            self = .deleted(id)
        case "upgrade_progress":
            let text = try fields.decode(String.self, forKey: .data)
            let progress = try JSONDecoder().decode(NodeUpgradeProgress.self, from: Data(text.utf8))
            self = .upgradeProgress(id, progress)
        default:
            if let encoded = try? fields.decode(String.self, forKey: .data) {
                let decoder = JSONDecoder()
                decoder.keyDecodingStrategy = .convertFromSnakeCase
                self = .metric(id, try decoder.decode(NodeMetrics.self, from: Data(encoded.utf8)))
            } else {
                self = .metric(id, try fields.decode(NodeMetrics.self, forKey: .data))
            }
        }
    }
}
