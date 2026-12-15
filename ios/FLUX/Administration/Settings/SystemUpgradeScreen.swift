import SwiftUI

struct SystemUpgradeScreen: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("flux.panel.releaseChannel") private var channel = PanelReleaseChannel.stable

    let session: PanelSession

    @State private var status: PanelSystemVersion?
    @State private var selectedVersion = ""
    @State private var job: PanelUpgradeJob?
    @State private var updating = false
    @State private var fetchingVersions = false
    @State private var error: String?
    @State private var jobError: String?
    @State private var action: Action?
    @State private var statusRevision = 0

    private enum Action: Equatable {
        case start(String)
        case recover

        var title: String {
            switch self {
            case .start: "升级面板"
            case .recover: "解除维护"
            }
        }

        var message: String {
            switch self {
            case .start(let target): "面板会备份部署与数据库，并切换到 \(target)。切换期间部分功能暂时不可用。"
            case .recover: "面板会检查前端和后端服务，确认健康后解除维护。"
            }
        }
    }

    private var target: String { selectedVersion.isEmpty ? status?.latestVersion ?? "" : selectedVersion }
    private var blocked: Bool { job?.running == true || job?.maintenance == true }
    private var canUpgrade: Bool {
        guard let status else { return false }
        return status.capability.capable && !blocked && !target.isEmpty && target != status.currentVersion
    }

    var body: some View {
        ManagementForm(title: "面板更新") {
            if let error { FormNotice(text: error) }
            versionSection
            if let job { progressSection(job) }
            if let jobError {
                Section {
                    NativeMessage(text: "升级状态暂未更新。\n\(jobError)")
                    Button("重试读取状态") { statusRevision += 1 }
                }
            }
            if updating { Section { ProgressView("正在处理面板请求") } }
        }
        .task(id: channel) {
            selectedVersion = ""
            status = nil
            await loadVersions(fresh: false)
        }
        .task(id: PollingKey(active: scenePhase == .active, revision: statusRevision)) {
            guard scenePhase == .active else { return }
            await observeJob()
        }
        .refreshable {
            async let version: Void = loadVersions(fresh: false)
            await readJob()
            await version
        }
        .disabled(updating)
        .confirmationDialog(action?.title ?? "确认操作", isPresented: Binding(
            get: { action != nil }, set: { if !$0 { action = nil } }
        ), titleVisibility: .visible, presenting: action) { choice in
            Button("确认", role: .destructive) { perform(choice) }
            Button("取消", role: .cancel) {}
        } message: { choice in
            Text(choice.message)
        }
    }

    private struct PollingKey: Equatable {
        let active: Bool
        let revision: Int
    }

    private var versionSection: some View {
        Section("版本") {
            Picker("更新频道", selection: $channel) {
                ForEach(PanelReleaseChannel.allCases) { option in Text(option.title).tag(option) }
            }
            .pickerStyle(.segmented)
            if let status {
                LabeledContent("当前版本", value: status.currentVersion.isEmpty ? "未知" : status.currentVersion)
                if !status.latestVersion.isEmpty {
                    LabeledContent("最新版本", value: status.latestVersion)
                    if status.hasUpdate { Text("当前频道有更新。").font(.subheadline) }
                } else if let reason = status.reason, !reason.isEmpty {
                    NativeMessage(text: reason)
                }
                if let releases = status.releases, !releases.isEmpty {
                    Picker("目标版本", selection: $selectedVersion) {
                        Text("最新\(channel.title)").tag("")
                        ForEach(releases) { release in
                            Text(release.name.isEmpty || release.name == release.version
                                 ? release.version : "\(release.version) · \(release.name)").tag(release.version)
                        }
                    }
                }
            }
            Button("检查更新", systemImage: "arrow.clockwise") { Task { await loadVersions(fresh: true) } }
                .disabled(fetchingVersions)
                .accessibilityIdentifier("system.checkUpdates")
            if fetchingVersions { ProgressView("正在查询版本") }
            if let status, !status.capability.capable {
                ForEach(Array((status.capability.reasons ?? []).enumerated()), id: \.offset) { _, reason in
                    NativeMessage(text: reason)
                }
            } else if canUpgrade {
                Button("升级面板", systemImage: "arrow.up.circle") { action = .start(target) }
                    .disabled(fetchingVersions)
                    .accessibilityIdentifier("system.upgrade")
            }
        }
    }

    private func progressSection(_ job: PanelUpgradeJob) -> some View {
        Section("升级进度") {
            LabeledContent("任务状态", value: job.title)
            LabeledContent("版本", value: "\(job.fromVersion) → \(job.version)")
            if !job.stage.isEmpty { LabeledContent("当前阶段", value: job.stage) }
            if job.total > 0 {
                ProgressView(
                    "\(Traffic(Double(job.downloaded)).description) / \(Traffic(Double(job.total)).description)",
                    value: Double(min(job.total, max(0, job.downloaded))), total: Double(job.total)
                )
            } else if job.running {
                ProgressView()
            }
            if !job.message.isEmpty { Text(job.message).font(.subheadline) }
            if let error = job.error, !error.isEmpty { NativeMessage(text: error) }
            if let start = PanelExpiry.date(job.startedAt) {
                LabeledContent("开始时间", value: start.formatted(date: .abbreviated, time: .shortened))
            }
            if let finish = job.finishedAt.flatMap(PanelExpiry.date) {
                LabeledContent("结束时间", value: finish.formatted(date: .abbreviated, time: .shortened))
            }
            if let backupPath = job.backupPath, !backupPath.isEmpty {
                LabeledContent("服务器备份") { Text(backupPath).textSelection(.enabled) }
            }
            if let events = job.events, !events.isEmpty {
                DisclosureGroup("任务日志（\(events.count)）") {
                    ForEach(Array(events.enumerated()), id: \.offset) { _, event in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(event.message).font(.subheadline)
                            if let date = PanelExpiry.date(event.time) {
                                Text(date.formatted(.dateTime.hour().minute().second()))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            if job.recovering {
                Button("检查服务并解除维护", systemImage: "wrench.and.screwdriver") { action = .recover }
            }
        }
    }

    private func loadVersions(fresh: Bool) async {
        let requested = channel
        fetchingVersions = true
        error = nil
        defer { if channel == requested && !Task.isCancelled { fetchingVersions = false } }
        do {
            let loaded = try await session.api.systemVersion(requested, check: fresh)
            try Task.checkCancellation()
            guard channel == requested, store.session == session else { return }
            status = loaded
            if !(loaded.releases?.contains { $0.version == selectedVersion } ?? false) { selectedVersion = "" }
        } catch {
            if channel == requested { self.error = store.message(for: error, session: session) }
        }
    }

    private func observeJob() async {
        while !Task.isCancelled, store.session == session {
            await readJob()
            do { try await Task.sleep(for: .seconds(blocked || updating ? 2 : 10)) }
            catch { return }
        }
    }

    private func readJob() async {
        do {
            let fresh = try await session.api.upgradeStatus()
            try Task.checkCancellation()
            guard store.session == session else { return }
            let finished = job?.running == true && fresh?.running == false
            job = fresh
            jobError = nil
            if finished { await loadVersions(fresh: false) }
        } catch {
            jobError = store.message(for: error, session: session)
        }
    }

    private func perform(_ choice: Action) {
        updating = true
        error = nil
        Task {
            defer {
                updating = false
                statusRevision += 1
            }
            do {
                switch choice {
                case .start(let target):
                    job = try await session.api.startPanelUpgrade(version: target, channel: channel)
                case .recover:
                    job = try await session.api.recoverPanelUpgrade()
                    await loadVersions(fresh: false)
                }
            } catch {
                self.error = store.message(for: error, session: session)
            }
        }
    }
}
