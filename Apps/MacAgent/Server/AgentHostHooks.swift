import AppKit
import Foundation
import ZeroDeckKit

/// MCP 도구(DeckToolService)가 쓰는 맥 에이전트 연결점 구현
extension AgentServerController {
    func makeHostHooks() -> AgentHostHooks {
        var hooks = AgentHostHooks(agentVersion: MCPServerHandler.serverVersion)
        let executor = executor
        hooks.runAction = { [weak self] action in
            let result = await executor.run(action, deviceId: "claude-code")
            if let self {
                if result.errorCode == .permissionAccessibility || result.errorCode == .permissionAutomation {
                    self.status.sendPermissionsIfChanged()
                }
                switch action {
                case .volume, .appOpen, .appQuit: self.status.sendToggles()
                default: break
                }
            }
            return result
        }
        hooks.installedApps = { AppCatalog.installedAppDetails() }
        hooks.appPath = { bundleId in
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId)?.path
        }
        hooks.dockApps = { DockReader.apps().map { AppInfo(name: $0.name, bundleId: $0.bundleId) } }
        hooks.runningApps = {
            NSWorkspace.shared.runningApplications
                .filter { $0.activationPolicy == .regular }
                .compactMap { app in
                    app.bundleIdentifier.map {
                        RunningAppInfo(name: app.localizedName ?? $0, bundleId: $0, pid: app.processIdentifier,
                                       active: app.isActive, hidden: app.isHidden)
                    }
                }
        }
        hooks.frontApp = { [weak self] in self?.frontApp.current }
        hooks.menuTree = { bundleId, depth, includeDisabled in
            try await MenuReader.read(bundleId: bundleId, limits: .init(maxDepth: depth, includeDisabled: includeDisabled))
        }
        hooks.systemStats = {
            // CPU와 네트워크 속도는 두 번 재야 하므로 0.5초 간격으로 읽습니다.
            let sampler = SystemStatsSampler()
            _ = sampler.sample()
            try? await Task.sleep(for: .milliseconds(500))
            return sampler.sample()
        }
        hooks.accessibilityTrusted = { PermissionMonitor.isAccessibilityTrusted }
        hooks.scriptsAllowed = { AgentServerController.scriptsAllowed() }
        hooks.agentStatus = { [weak self] in
            guard let self else { return [:] }
            let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
            var obj: [String: JSONValue] = [
                "build": .string(build),
                "serverState": .string(self.lastServerState),
                "appPath": .string(Bundle.main.bundlePath),
                "agentUptimeSec": .int(Int(Date().timeIntervalSince(self.startedAt))),
                "localAPIAllowed": .bool(AgentServerController.localAPIAllowed()),
                "macName": .string(Host.current().localizedName ?? "Mac"),
                "addresses": .array(LocalAddresses.ipv4().map(JSONValue.string))
            ]
            if let port = self.server?.port { obj["serverPort"] = .int(Int(port)) }
            if let port = self.localAPI?.port { obj["localAPIPort"] = .int(Int(port)) }
            if let fp = self.fingerprint { obj["fingerprint"] = .string(Pairing.shortFingerprint(fp)) }
            if let front = self.frontApp.current { obj["frontApp"] = .string("\(front.name) (\(front.bundleId))") }
            return obj
        }
        hooks.devices = { [weak self] in
            guard let self else { return [] }
            let connected = Set(self.server?.connectedDeviceIds ?? [])
            let versions = self.server?.connectedDeviceAppVersions ?? [:]
            return self.trustStore.devices.sorted { $0.pairedAt < $1.pairedAt }.map {
                DeviceStatus(id: $0.id, name: $0.name, pairedAt: $0.pairedAt, connected: connected.contains($0.id),
                             appVersion: versions[$0.id])
            }
        }
        hooks.issuePairingCode = { [weak self] in self?.issuePairingInfo() }
        hooks.cancelPairingCode = { [weak self] in self?.cancelPairingCode() }
        hooks.revokeDevice = { [weak self] id in self?.revoke(deviceId: id) }
        hooks.checkUpdate = { try await AgentUpdateInfo.fetch() }
        hooks.systemLog = { minutes, limit in
            let predicate = "process == \"zerodeck Agent\""
            guard let out = try? await ProcessRunner.run("/usr/bin/log",
                                                          ["show", "--last", "\(minutes)m", "--style", "compact", "--predicate", predicate],
                                                          timeout: 30) else { return ["시스템 기록을 읽지 못했습니다."] }
            let lines = out.stdout.split(separator: "\n").map(String.init).filter { !$0.hasPrefix("Timestamp") }
            return Array(lines.suffix(limit))
        }
        let live = live
        hooks.aiStatus = { live.freshAIStatus() }
        hooks.nabyBundleId = { NabyApp.bundleId() }
        hooks.agentExecutablePath = Bundle.main.executablePath
        hooks.onUsageChanged = { [weak self] in self?.scheduleUsageBroadcast(immediately: true) }
        hooks.onAgentSettingsChanged = { [weak self] settings in
            self?.applyAgentSettings(settings)
            self?.scheduleUsageBroadcast(immediately: true)
        }
        return hooks
    }
}

/// GitHub 최신 릴리스 확인(메뉴 막대 창의 UpdateChecker와 같은 곳을 봅니다)
enum AgentUpdateInfo {
    private struct Release: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: URL
        }
        let tag_name: String
        let html_url: URL?
        let assets: [Asset]
    }

    static func fetch() async throws -> UpdateInfo {
        let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/leonardo204/zerodeck/releases/latest")!,
                                 timeoutInterval: 20)
        request.setValue("zerodeck-agent/\(current)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        let release = try JSONDecoder().decode(Release.self, from: data)
        let latest = release.tag_name.hasPrefix("v") ? String(release.tag_name.dropFirst()) : release.tag_name
        let asset = release.assets.first { $0.name.hasPrefix("zerodeck-agent-") && $0.name.hasSuffix(".zip") }
        return UpdateInfo(currentVersion: current, latestVersion: latest,
                          updateAvailable: UpdateInfo.isNewer(latest, than: current),
                          downloadURL: asset?.browser_download_url.absoluteString,
                          releaseURL: release.html_url?.absoluteString)
    }
}
