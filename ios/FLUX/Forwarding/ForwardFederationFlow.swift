import Foundation

struct ForwardShareUsage: Decodable, Sendable {
    struct Binding: Decodable, Sendable {
        let tunnelId: Int64
        let chainType: Int
    }

    let shareId: Int64
    let currentFlow: Double
    let bindings: [Binding]
}

struct ForwardLocalShare: Decodable, Sendable {
    let id: Int64
    let currentFlow: Double
}

enum ForwardFederationFlow {
    static func applying(
        remote: [ForwardShareUsage], local: [ForwardLocalShare], rules: [ForwardRule]
    ) -> [ForwardRule] {
        var totalByShare: [Int64: Double] = [:]
        var sharesByTunnel: [Int64: Set<Int64>] = [:]

        for usage in remote where usage.shareId > 0 {
            totalByShare[usage.shareId] = max(totalByShare[usage.shareId] ?? 0, usage.currentFlow)
            for binding in usage.bindings where binding.chainType == 1 && binding.tunnelId > 0 {
                sharesByTunnel[binding.tunnelId, default: []].insert(usage.shareId)
            }
        }
        for share in local where share.id > 0 {
            totalByShare[share.id] = max(totalByShare[share.id] ?? 0, share.currentFlow)
        }
        guard !totalByShare.isEmpty else { return rules }

        var selectedShare: [Int64: Int64] = [:]
        var rulesPerShare: [Int64: Int] = [:]
        for rule in rules {
            var candidates = rule.tunnelId.flatMap { sharesByTunnel[$0] } ?? []
            if let shareId = shareId(from: rule.tunnelName) { candidates.insert(shareId) }
            let selected = candidates
                .filter { (totalByShare[$0] ?? 0) > 0 }
                .max { left, right in (totalByShare[left] ?? 0) < (totalByShare[right] ?? 0) }
            if let selected {
                selectedShare[rule.id] = selected
                rulesPerShare[selected, default: 0] += 1
            }
        }

        return rules.map { rule in
            var displayed = rule
            if rule.directTraffic <= 0, let share = selectedShare[rule.id],
               let total = totalByShare[share], let count = rulesPerShare[share] {
                displayed.federationShareFlow = max(1, floor(total / Double(count)))
            }
            return displayed
        }
    }

    private static func shareId(from title: String?) -> Int64? {
        guard let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines),
              trimmed.hasPrefix("Share-"), let divider = trimmed.range(of: "-Port-") else { return nil }
        let first = trimmed.index(trimmed.startIndex, offsetBy: "Share-".count)
        guard first < divider.lowerBound,
              let id = Int64(trimmed[first..<divider.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)),
              id > 0 else { return nil }
        return id
    }
}

extension PanelAPI {
    func forwardShareFlow(for rules: [ForwardRule]) async throws -> [ForwardRule] {
        async let remote: [ForwardShareUsage] = require(await post("federation/share/remote-usage/list"))
        async let local: [ForwardLocalShare] = require(await post("federation/share/list"))
        return try await ForwardFederationFlow.applying(remote: remote, local: local, rules: rules)
    }
}
