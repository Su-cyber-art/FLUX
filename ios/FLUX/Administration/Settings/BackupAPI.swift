import Foundation

enum BackupScope: String, CaseIterable, Identifiable, Sendable {
    case users, nodes, tunnels, forwards, userTunnels, speedLimits, tunnelGroups, userGroups, permissions, configs

    var id: Self { self }
    var title: String {
        switch self {
        case .users: "用户"
        case .nodes: "节点"
        case .tunnels: "隧道"
        case .forwards: "转发规则"
        case .userTunnels: "用户隧道权限"
        case .speedLimits: "限速策略"
        case .tunnelGroups: "隧道分组"
        case .userGroups: "用户分组"
        case .permissions: "分组权限"
        case .configs: "系统配置"
        }
    }
}

struct PanelBackup: Sendable {
    let data: Data
    let version: String
    let exportedAt: Int64?
    let scopes: Set<BackupScope>

    init(data: Data) throws {
        let object = try Self.backupObject(data)
        guard let version = object["version"] as? String, !version.isEmpty else {
            throw PanelError.invalidInput("备份缺少版本。")
        }
        self.data = data
        self.version = version
        exportedAt = (object["exportedAt"] as? NSNumber)?.int64Value
        scopes = Set(BackupScope.allCases.filter { scope in
            if scope == .configs { return object[scope.rawValue] is [String: Any] }
            return object[scope.rawValue] is [Any]
        })
    }

    func requestBody(scopes: [BackupScope]) throws -> Data {
        var object = try Self.backupObject(data)
        object["types"] = scopes.map(\.rawValue)
        return try JSONSerialization.data(withJSONObject: object)
    }

    private static func backupObject(_ data: Data) throws -> [String: Any] {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PanelError.invalidInput("请选择面板导出的 JSON 备份文件。")
        }
        return object
    }
}

struct BackupRestoreCounts: Decodable, Sendable {
    let usersImported: Int
    let nodesImported: Int
    let tunnelsImported: Int
    let forwardsImported: Int
    let userTunnelsImported: Int
    let speedLimitsImported: Int
    let tunnelGroupsImported: Int
    let userGroupsImported: Int
    let permissionsImported: Int
    let configsImported: Int

    func count(_ scope: BackupScope) -> Int {
        switch scope {
        case .users: usersImported
        case .nodes: nodesImported
        case .tunnels: tunnelsImported
        case .forwards: forwardsImported
        case .userTunnels: userTunnelsImported
        case .speedLimits: speedLimitsImported
        case .tunnelGroups: tunnelGroupsImported
        case .userGroups: userGroupsImported
        case .permissions: permissionsImported
        case .configs: configsImported
        }
    }
}

struct BackupRestoreReport: Sendable {
    let counts: BackupRestoreCounts
    let previousBackup: Data?
}

extension PanelAPI {
    func exportBackup(_ scopes: [BackupScope]) async throws -> PanelBackup {
        let body = try JSONEncoder().encode(["types": scopes.map(\.rawValue)])
        let request = makeRequest("backup/export", method: "POST", body: body, timeout: 120)
        let (data, raw) = try await Self.transport.data(for: request)
        guard let response = raw as? HTTPURLResponse else { throw PanelError.invalidResponse }
        guard (200..<300).contains(response.statusCode),
              response.value(forHTTPHeaderField: "Content-Disposition")?.lowercased().contains("attachment") == true else {
            let _: BackupRestoreCounts? = try decodeEnvelope(data, status: response.statusCode)
            throw PanelError.invalidResponse
        }
        return try PanelBackup(data: data)
    }

    func restoreBackup(_ backup: PanelBackup, scopes: [BackupScope]) async throws -> BackupRestoreReport {
        let request = makeRequest(
            "backup/import", method: "POST", body: try backup.requestBody(scopes: scopes), timeout: 120
        )
        let (data, raw) = try await Self.transport.data(for: request)
        guard let response = raw as? HTTPURLResponse else { throw PanelError.invalidResponse }
        let counts: BackupRestoreCounts = try require(decodeEnvelope(data, status: response.statusCode))
        let envelope = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let payload = envelope?["data"] as? [String: Any]
        let snapshot = try payload?["autoBackup"].flatMap { value in
            JSONSerialization.isValidJSONObject(value) ? try JSONSerialization.data(withJSONObject: value) : nil
        }
        return BackupRestoreReport(counts: counts, previousBackup: snapshot)
    }
}
