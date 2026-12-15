import Foundation

struct PanelStorageSummary: Decodable, Sendable {
    let dbType: String
    let databaseSizeBytes: Int64
    let databaseSizeText: String
}

struct PanelSystemVersion: Decodable, Sendable {
    struct Capability: Decodable, Sendable {
        let capable: Bool
        let reasons: [String]?
        let deployDir: String
        let backendContainer: String
    }

    let currentVersion: String
    let latestVersion: String
    let hasUpdate: Bool
    let reason: String?
    let capability: Capability
    let releases: [PanelRelease]?
}

struct PanelUpgradeJob: Decodable, Identifiable, Sendable {
    struct Event: Decodable, Sendable {
        let time: Int64
        let message: String
    }

    let id: String
    let fromVersion: String
    let version: String
    let status: String
    let stage: String
    let message: String
    let downloaded: Int64
    let total: Int64
    let startedAt: Int64
    let updatedAt: Int64
    let finishedAt: Int64?
    let error: String?
    let backupPath: String?
    let maintenance: Bool?
    let events: [Event]?

    var running: Bool { status == "running" }
    var recovering: Bool { maintenance == true && !running }
    var title: String {
        switch status {
        case "running": "升级中"
        case "succeeded": "升级完成"
        case "failed": "升级失败"
        case "rolled_back": "已回退"
        case "rollback_failed": "回退失败"
        default: status
        }
    }
}

extension PanelAPI {
    func settings() async throws -> [String: String] {
        try require(await post("config/list"))
    }

    func saveSettings(_ changed: [String: String]) async throws {
        try await mutate("config/update", body: changed, timeout: 45)
    }

    func saveAnnouncement(content: String, enabled: Bool) async throws {
        struct Input: Encodable {
            let content: String
            let enabled: Int
        }
        try await mutate("announcement/update", body: Input(content: content, enabled: enabled ? 1 : 0))
    }

    func storageSummary() async throws -> PanelStorageSummary {
        try require(await get("system/storage"))
    }

    func systemVersion(_ channel: PanelReleaseChannel, check: Bool = false) async throws -> PanelSystemVersion {
        try require(await post(check ? "system/check-updates" : "system/version", body: ["channel": channel], timeout: 25))
    }

    func upgradeStatus() async throws -> PanelUpgradeJob? {
        try await post("system/upgrade/status", timeout: 5)
    }

    func startPanelUpgrade(version: String, channel: PanelReleaseChannel) async throws -> PanelUpgradeJob {
        struct Input: Encodable {
            let version: String
            let channel: PanelReleaseChannel
        }
        struct Receipt: Decodable { let job: PanelUpgradeJob }
        let result: Receipt = try require(await post(
            "system/upgrade", body: Input(version: version, channel: channel), timeout: 60
        ))
        return result.job
    }

    func recoverPanelUpgrade() async throws -> PanelUpgradeJob? {
        try await post("system/upgrade/recover", timeout: 90)
    }
}
