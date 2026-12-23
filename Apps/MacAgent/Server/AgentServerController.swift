import AppKit
import Foundation
import Network
import ZeroDeckKit

/// 맥 에이전트의 서버 수명 관리: 인증서, 신뢰 목록, 요청 처리, 앞에 있는 앱 알림
final class AgentServerController: @unchecked Sendable {
    static var baseDirectory: URL { ConfigStore.defaultDirectory }
    static var identityDirectory: URL { baseDirectory.appendingPathComponent("identity", isDirectory: true) }

    let configStore: ConfigStore
    let trustStore: TrustStore
    let frontApp = FrontAppMonitor()
    let assets = AssetStore(directory: ConfigStore.defaultDirectory.appendingPathComponent("assets", isDirectory: true))
    /// 이용 패턴(이 맥 안에서만 보관, usage.json 권한 0600)
    let usage = UsageTracker(fileURL: ConfigStore.defaultDirectory.appendingPathComponent("usage.json"))
    private var usageBroadcastPending = false
    private let usageQueue = DispatchQueue(label: "zerodeck.usage")
    lazy var status = StatusHub(assets: assets)
    /// 실시간 표시 버튼(명령 결과, AI 작업 상태, 켜짐 상태, 1.0.17부터)
    lazy var live = LiveHub(configStore: configStore, agentSettings: agentSettings)
    /// 맥 알림 센터 목록(전체 디스크 접근 권한 필요)과 알림 삭제(손쉬운 사용)
    let notifications = NotificationHub()
    let notificationDismisser = NotificationDismisser()
    /// 시스템 주의 단계일 때 원인 앱(CPU, 부하, 메모리를 많이 쓰는 앱이나 프로그램)을 찾습니다. 2초마다 재고(프로세스 목록은 주의 단계일 때만 읽음),
    /// 바뀌면 이용 기록 전송 주기와 상관없이 바로 보냅니다.
    let culprits = CulpritMonitor(excluded: UsageTracker.excluded)
    private let culpritQueue = DispatchQueue(label: "zerodeck.culprit", qos: .utility)
    private var culpritTimer: DispatchSourceTimer?
    static let culpritInterval: TimeInterval = 2
    /// 맥 에이전트 전용 설정(agent-settings.json): 이용 기록 개인화, 원인 앱 제외 목록, 사용자 앱 묶음, 이력 보관 개수
    let agentSettings = AgentSettingsStore.defaultStore(directory: ConfigStore.defaultDirectory)
    /// 마지막 서버 상태 문구(진단 도구용)
    private(set) var lastServerState = "시작 중"
    /// 마지막으로 발급한 페어링 번호의 만료 시각
    private(set) var pairingExpiresAt: Date?
    let startedAt = Date()
    private(set) var server: DeckServer?
    private(set) var localAPI: LocalAPIServer?
    private let agentId: String
    private let dockLock = NSLock()
    private let dockQueue = DispatchQueue(label: "zerodeck.dock")
    private var dockTimer: DispatchSourceTimer?
    private let name: String
    /// 네트워크 변경 감시(회의실 이동처럼 IP 주소가 바뀌면 페어링 QR을 다시 만듭니다)
    private let pathMonitor = NWPathMonitor()
    private let networkQueue = DispatchQueue(label: "zerodeck.network")
    private var networkDebounce: DispatchWorkItem?
    private var lastAddresses: [String]?

    // 메뉴 막대 창으로 보내는 알림(주 스레드에서 호출)
    var onPairingCode: (@MainActor (String?, Date?) -> Void)?
    var onConnectedDevices: (@MainActor ([String]) -> Void)?
    var onDevicesChanged: (@MainActor () -> Void)?
    var onServerState: (@MainActor (String) -> Void)?
    /// 메뉴 막대 창의 "스크립트 동작 허용" 값(UserDefaults)을 실행할 때마다 읽습니다.
    static func scriptsAllowed() -> Bool {
        UserDefaults.standard.object(forKey: "allowScripts") as? Bool ?? true
    }
    /// Claude Code 연동용 로컬 API 허용 여부(127.0.0.1 루프백 전용)
    static func localAPIAllowed() -> Bool {
        UserDefaults.standard.object(forKey: "allowLocalAPI") as? Bool ?? true
    }
    let executor = ActionExecutor(performer: MacActionPerformer(),
                                  allowScripts: { AgentServerController.scriptsAllowed() },
                                  isAccessibilityTrusted: { PermissionMonitor.isAccessibilityTrusted })

    init(configStore: ConfigStore) {
        self.configStore = configStore
        self.trustStore = TrustStore(fileURL: Self.baseDirectory.appendingPathComponent("devices.json"))
        let defaults = UserDefaults.standard
        if let id = defaults.string(forKey: "agentId") {
            agentId = id
        } else {
            agentId = UUID().uuidString
            defaults.set(agentId, forKey: "agentId")
        }
        name = Host.current().localizedName ?? "Mac"
    }

    var fingerprint: Data? { server?.certificateFingerprint }

    /// 페어링 QR 코드에 담을 연결 정보. 서버가 떠 있지 않거나 주소가 없으면 nil입니다.
    func pairingLink(code: String) -> PairingLink? {
        guard let fingerprint else { return nil }
        let hosts = LocalAddresses.ipv4()
        guard !hosts.isEmpty else { return nil }
        return PairingLink(name: name, hosts: hosts, port: server?.port ?? ZeroDeckProtocol.defaultPort,
                           code: code, fingerprint: fingerprint, agentId: agentId)
    }

    /// 맥 에이전트 전용 설정을 이용 기록, 원인 앱 판단, 변경 이력 보관에 적용합니다.
    func applyAgentSettings(_ settings: AgentSettings) {
        usage.personalization = settings.usage
        culprits.setExclusions(apps: settings.culprit.effectiveApps, programs: settings.culprit.effectivePrograms)
        configStore.historyLimit = min(max(settings.historyLimit, AgentSettings.historyLimitRange.lowerBound),
                                       AgentSettings.historyLimitRange.upperBound)
    }

    func start() {
        // 예전 개발 버전이 Claude Code 설정에 넣었을 수 있는 권한 요청 훅을 한 번 지웁니다(없으면 파일을 건드리지 않음).
        if LegacyHookCleanup.run() {
            AgentLog.shared.log("Claude Code 설정에서 예전 권한 요청 훅을 지웠습니다.", alsoNSLog: false)
        }
        applyAgentSettings(agentSettings.load())
        AgentLog.shared.log("맥 에이전트 시작(\(MCPServerHandler.serverVersion))", alsoNSLog: false)
        migrateVolumeButtonsOnce()
        upgradeDefaultsOnce()
        moveSystemPageFirstOnce()
        upgradeDefaultsV3Once()
        do {
            let identity = try ServerIdentityStore.loadOrCreate(directory: Self.identityDirectory,
                                                                commonName: "zerodeck-agent-\(agentId.prefix(8))")
            try startServer(identity: identity)
        } catch {
            report("서버를 시작하지 못했습니다: \(error)")
        }
        frontApp.onChange = { [weak self] app in
            self?.server?.broadcast(.stateFrontApp, app)
            self?.usage.frontChanged(bundleId: app.bundleId, name: app.name)
            self?.scheduleUsageBroadcast()
        }
        frontApp.start()
        status.broadcast = { [weak self] type, payload in
            self?.broadcastAny(type, payload)
        }
        live.send = { [weak self] payload, ids in
            self?.server?.send(.stateLive, payload, toDevices: ids)
        }
        notifications.send = { [weak self] payload, ids in
            self?.server?.send(.notificationsSnapshot, payload, toDevices: ids)
        }
        let executor = executor
        live.runAction = { action in await executor.run(action, deviceId: "live") }
        live.configChanged()
        if Self.localAPIAllowed() {
            startLocalAPI()
        }
        startCulpritWatch()
        startNetworkWatch()
    }

    /// 네트워크가 바뀌면 주소를 기록하고, 페어링 번호가 유효하면 새 주소로 QR을 다시 만듭니다.
    /// 경로 변경 알림은 주소를 받기 전에 오기도 해서 2초 기다렸다가 주소를 읽습니다.
    private func startNetworkWatch() {
        pathMonitor.pathUpdateHandler = { [weak self] _ in
            guard let self else { return }
            self.networkDebounce?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.networkChanged() }
            self.networkDebounce = work
            self.networkQueue.asyncAfter(deadline: .now() + 2, execute: work)
        }
        pathMonitor.start(queue: networkQueue)
    }

    /// network 큐에서 호출
    private func networkChanged() {
        let addresses = LocalAddresses.ipv4()
        defer { lastAddresses = addresses }
        // 처음 한 번은 시작 시점 주소라 기록만 합니다.
        guard let previous = lastAddresses else { return }
        guard previous != addresses else { return }
        AgentLog.shared.log("네트워크 변경: \(addresses.isEmpty ? "주소 없음" : addresses.joined(separator: ", "))")
        if let active = server?.activePairingCode {
            Task { @MainActor in self.onPairingCode?(active.code, active.expiresAt) }
        }
    }

    func stop() {
        pathMonitor.cancel()
        culpritQueue.sync {
            culpritTimer?.cancel()
            culpritTimer = nil
        }
        localAPI?.stop()
        localAPI = nil
        setDockWatch(active: false)
        status.setActive(false)
        server?.stop()
        server = nil
        usage.save()
    }

    func setLocalAPIEnabled(_ enabled: Bool) {
        if enabled {
            if localAPI == nil { startLocalAPI() }
        } else {
            localAPI?.stop()
            localAPI = nil
        }
    }

    private func startLocalAPI() {
        let service = DeckToolService(
            configStore: configStore,
            appsProvider: { AppCatalog.installedApps() },
            shortcutsProvider: { await AppCatalog.shortcuts() },
            onConfigSaved: { [weak self] version in
                self?.server?.broadcast(.configChanged, ConfigVersionPayload(version: version))
                self?.live.configChanged()
                // 원인 앱 설정이 바뀌었을 수 있으니 바로 다시 판단합니다.
                self?.culpritTickSoon()
            },
            culpritStatusProvider: { [weak self] in
                guard let self else { return nil }
                let config = (try? self.configStore.loadOrCreate())?.culpritApps ?? CulpritAppsConfig()
                return self.culprits.status(fresh: true, config: config)
            },
            host: makeHostHooks(),
            usageTracker: usage,
            agentSettings: agentSettings
        )
        let api = LocalAPIServer(handler: MCPServerHandler(service: service))
        do {
            try api.start()
            localAPI = api
        } catch {
            report("로컬 API를 시작하지 못했습니다: \(error)")
        }
    }

    /// 인증서를 다시 만들고 모든 기기의 페어링을 해제합니다.
    func recreateIdentity() {
        server?.stop()
        server = nil
        trustStore.resetForNewIdentity()
        do {
            let identity = try ServerIdentityStore.recreate(directory: Self.identityDirectory,
                                                            commonName: "zerodeck-agent-\(agentId.prefix(8))")
            try startServer(identity: identity)
        } catch {
            report("인증서를 다시 만들지 못했습니다: \(error)")
        }
        Task { @MainActor in self.onDevicesChanged?() }
    }

    /// 맥 Dock에 있는 앱만 "앱" 페이지에 바로가기로 둡니다(Dock에서 빼면 바로가기도 삭제).
    /// 아이패드가 연결될 때와 연결된 동안 3초마다 Dock 목록을 확인합니다.
    func syncDockApps() {
        dockLock.lock()
        defer { dockLock.unlock() }
        let defaults = UserDefaults.standard
        guard var config = try? configStore.loadOrCreate() else { return }
        let base = config.version
        var changed = false
        // 1.0.2~1.0.4가 맥 설치 앱 전체를 넣은 버튼을 한 번 정리합니다.
        if !defaults.bool(forKey: "migration.legacyAppsCleanup.v1") {
            let legacy = Set(defaults.stringArray(forKey: "autoImportedApps") ?? [])
            if config.removeLegacyImportedApps(legacy) > 0 { changed = true }
        }
        var state = (defaults.data(forKey: "dockSyncState")).flatMap { try? JSONDecoder().decode(DockSyncState.self, from: $0) }
            ?? DockSyncState()
        let before = state
        if config.syncDockApps(DockReader.apps(), state: &state) { changed = true }
        do {
            if changed {
                let version = try configStore.save(config, baseVersion: base, source: "Dock 동기화")
                server?.broadcast(.configChanged, ConfigVersionPayload(version: version))
            }
            if state != before { defaults.set(try JSONEncoder().encode(state), forKey: "dockSyncState") }
            if !defaults.bool(forKey: "migration.legacyAppsCleanup.v1") {
                defaults.set(true, forKey: "migration.legacyAppsCleanup.v1")
                defaults.removeObject(forKey: "autoImportedApps")
            }
        } catch {
            report("Dock 앱 바로가기를 맞추지 못했습니다: \(error)")
        }
    }

    private func setDockWatch(active: Bool) {
        dockQueue.async {
            if active, self.dockTimer == nil {
                let timer = DispatchSource.makeTimerSource(queue: self.dockQueue)
                timer.schedule(deadline: .now() + 3, repeating: 3)
                timer.setEventHandler { [weak self] in self?.syncDockApps() }
                timer.resume()
                self.dockTimer = timer
            } else if !active, let timer = self.dockTimer {
                timer.cancel()
                self.dockTimer = nil
            }
        }
    }

    /// 예전 기본 설정에 AI 페이지, 예시 프로필(브라우저, 개발, 오피스, 메신저), 기본 브라우저 대상을 한 번만 추가합니다.
    func upgradeDefaultsOnce() {
        let key = "migration.defaults.v2"
        guard !UserDefaults.standard.bool(forKey: key), var config = try? configStore.loadOrCreate() else { return }
        let base = config.version
        if config.upgradeDefaults() {
            _ = try? configStore.save(config, baseVersion: base, source: "기본 설정 업그레이드")
        }
        UserDefaults.standard.set(true, forKey: key)
    }

    /// 기본 제공 버튼 세트(회의, 매크로 페이지, 마이크, 창 배치, 고정 버튼)를 예전 설정에 한 번만 추가합니다.
    func upgradeDefaultsV3Once() {
        let key = "migration.defaults.v3"
        guard !UserDefaults.standard.bool(forKey: key), var config = try? configStore.loadOrCreate() else { return }
        let base = config.version
        if config.upgradeDefaultsV3() { _ = try? configStore.save(config, baseVersion: base, source: "기본 설정 업그레이드") }
        UserDefaults.standard.set(true, forKey: key)
    }

    /// 기본 프로필에서 처음 보이는 페이지를 "시스템"으로 한 번만 바꿉니다.
    func moveSystemPageFirstOnce() {
        let key = "migration.systemPageFirst.v1"
        guard !UserDefaults.standard.bool(forKey: key), var config = try? configStore.loadOrCreate() else { return }
        let base = config.version
        if config.moveSystemPageFirst() { _ = try? configStore.save(config, baseVersion: base, source: "기본 설정 업그레이드") }
        UserDefaults.standard.set(true, forKey: key)
    }

    /// 예전 기본 설정의 미디어 페이지에 있던 볼륨 버튼을 시스템 페이지로 한 번만 옮깁니다.
    func migrateVolumeButtonsOnce() {
        let key = "migration.volumeToSystemPage.v1"
        guard !UserDefaults.standard.bool(forKey: key), var config = try? configStore.loadOrCreate() else { return }
        let base = config.version
        if config.moveVolumeButtonsOutOfMediaPage() > 0 {
            _ = try? configStore.save(config, baseVersion: base, source: "기본 설정 업그레이드")
        }
        UserDefaults.standard.set(true, forKey: key)
    }

    func issuePairingCode(_ fixed: String? = nil) { server?.issuePairingCode(fixed) }

    /// 페어링 번호를 새로 발급하고 번호, 만료 시각, QR 내용을 돌려줍니다(MCP 진단 도구용).
    func issuePairingInfo() -> PairingCodeInfo? {
        guard let server else { return nil }
        let code = server.issuePairingCode()
        return PairingCodeInfo(code: code, expiresAt: pairingExpiresAt,
                               link: pairingLink(code: code)?.url.absoluteString,
                               shortFingerprint: fingerprint.map(Pairing.shortFingerprint))
    }
    func cancelPairingCode() { server?.cancelPairingCode() }

    func revoke(deviceId: String) {
        server?.revoke(deviceId: deviceId)
        Task { @MainActor in self.onDevicesChanged?() }
    }

    private func startServer(identity: ServerIdentity) throws {
        let server = DeckServer(configuration: .init(agentId: agentId, name: name),
                                identity: identity.identity, certificateDER: identity.certificateDER,
                                trustStore: trustStore)
        server.onStateChange = { [weak self] state in
            let text: String
            switch state {
            case .idle: text = "대기"
            case .listening(let port): text = "포트 \(port)에서 연결 대기 중"
            case .failed(let msg): text = "서버 오류: \(msg)"
            }
            self?.report(text)
        }
        server.onPairingCodeChange = { [weak self] code, expires in
            self?.pairingExpiresAt = expires
            Task { @MainActor in self?.onPairingCode?(code, expires) }
        }
        server.onSessionsChange = { [weak self] ids in
            self?.setDockWatch(active: !ids.isEmpty)
            self?.status.setActive(!ids.isEmpty)
            self?.status.prune(connected: ids)
            self?.live.prune(connected: ids)
            self?.notifications.prune(connected: ids)
            Task { @MainActor in self?.onConnectedDevices?(ids) }
        }
        server.onDevicePaired = { [weak self] _ in
            // 인증 결과(authOk)를 보내기 전에 앱 버튼을 추가해, 아이패드가 새 설정 버전을 바로 받게 합니다.
            self?.syncDockApps()
            Task { @MainActor in self?.onDevicesChanged?() }
        }
        let configStore = configStore
        let frontApp = frontApp
        let status = status
        server.authOkProvider = { [weak self] in
            // 아이패드가 연결될 때 Dock 앱 바로가기를 맞춥니다(인증 결과의 설정 버전에 반영).
            self?.syncDockApps()
            let toggles = status.currentToggles()
            return AuthOkPayload(configVersion: configStore.currentVersion, frontApp: frontApp.current,
                                 muted: toggles.muted, volume: toggles.volume,
                                 features: [IPadSettingsSync.feature, LiveButtons.feature, MacNotifications.feature,
                                            MacNotifications.batchFeature])
        }
        server.binaryHandler = { [weak self] _, frame, _ in
            // asset.put 전에 오는 이미지(해시 + PNG). 해시가 맞을 때만 저장합니다.
            self?.assets.store(frame: frame)
        }
        server.requestHandler = { [weak self] request in
            self?.handle(request)
        }
        server.onLog = { AgentLog.shared.log($0) }
        try server.start()
        self.server = server
    }

    private func handle(_ request: ServerRequest) {
        switch request.header.type {
        case .configGet:
            do {
                request.reply(.configFull, try configStore.loadOrCreate())
            } catch {
                request.replyError(.invalid, "설정을 읽지 못했습니다.")
            }
        case .configSave:
            do {
                let payload = try request.decode(ConfigSavePayload.self)
                var incoming = payload.config
                // 예전 아이패드(1.0.16 이하)는 버튼의 실시간 표시(live)를 몰라 빼고 보내므로, 같은 버튼의 기존 값을 유지합니다.
                if !Self.appKnowsLive(server?.connectedDeviceAppVersions[request.deviceId]),
                   let stored = try? configStore.loadOrCreate() {
                    incoming = incoming.keepingLive(from: stored)
                }
                // 예전 아이패드(1.0.15 이하)는 맥 관리 값(아이패드 화면 설정 등)을 몰라 빼고 보내므로 기존 값을 유지합니다.
                let version = try configStore.save(incoming, baseVersion: payload.baseVersion, source: "아이패드",
                                                   keepAgentManaged: true)
                request.reply(.configSaved, ConfigVersionPayload(version: version))
                server?.broadcast(.configChanged, ConfigVersionPayload(version: version))
                culpritTickSoon()
                live.configChanged()
            } catch ConfigStoreError.conflict {
                request.replyError(.conflict)
            } catch {
                request.replyError(.invalid, "\(error)")
            }
        case .actionRun:
            guard let payload = try? request.decode(ActionRunPayload.self) else {
                request.replyError(.invalid, "동작 형식 오류")
                return
            }
            if let id = payload.buttonId {
                usage.buttonPressed(id)
                scheduleUsageBroadcast()
            }
            let executor = executor
            Task.detached { [self] in
                let result = await executor.run(payload.action, deviceId: request.deviceId)
                request.reply(.actionResult, result)
                if result.errorCode == .permissionAccessibility || result.errorCode == .permissionAutomation {
                    self.status.sendPermissionsIfChanged()
                }
                // 볼륨, 앱 열기/종료 뒤 상태를 바로 알립니다.
                switch payload.action {
                case .volume, .appOpen, .appQuit: self.status.sendToggles()
                default: break
                }
            }
        case .appsList:
            Task.detached { request.reply(.appsList, AppsListPayload(apps: AppCatalog.installedApps())) }
        case .shortcutsList:
            Task.detached { request.reply(.shortcutsList, ShortcutsListPayload(names: await AppCatalog.shortcuts())) }
        case .subscribe:
            let sub = (try? request.decode(SubscribePayload.self)) ?? SubscribePayload(system: false, nowPlaying: true)
            status.setSubscription(deviceId: request.deviceId, system: sub.system, intervalSec: sub.clampedSystemIntervalSec)
            request.reply(.subscribe, EmptyPayload())
            request.reply(.stateUsage, usagePayload())
            // 구독 직후 현재 상태를 한 번 보냅니다.
            request.reply(.stateToggles, status.currentToggles())
            request.reply(.statePermissions, status.currentPermissions())
            if let np = status.nowPlaying { request.reply(.stateNowPlaying, np) }
        case .liveSubscribe:
            let sub = (try? request.decode(LiveSubscribePayload.self)) ?? LiveSubscribePayload()
            live.subscribe(deviceId: request.deviceId, enabled: sub.enabled)
            request.reply(.liveSubscribe, EmptyPayload())
            // 구독 직후 지금 값을 한 번 보냅니다.
            if sub.enabled { request.reply(.stateLive, live.payload()) }
        case .liveRefresh:
            if let payload = try? request.decode(LiveButtonPayload.self) { live.runner.refresh(payload.buttonId) }
            request.reply(.liveRefresh, EmptyPayload())
        case .livePress:
            guard let payload = try? request.decode(LiveButtonPayload.self) else {
                request.replyError(.invalid, "요청 형식 오류")
                return
            }
            usage.buttonPressed(payload.buttonId)
            let live = live
            Task.detached {
                request.reply(.actionResult, await live.press(buttonId: payload.buttonId))
                self.status.sendToggles()
            }
        case .liveFocus:
            guard let payload = try? request.decode(LiveFocusPayload.self) else {
                request.replyError(.invalid, "요청 형식 오류")
                return
            }
            let live = live
            Task.detached {
                request.reply(.actionResult, await live.focus(sessionId: payload.sessionId))
            }
        case .notificationsGet:
            notifications.subscribe(deviceId: request.deviceId) { snapshot in
                request.reply(.notificationsSnapshot, snapshot)
            }
        case .notificationDismiss:
            guard let payload = try? request.decode(NotificationDismissPayload.self) else {
                request.replyError(.invalid, "요청 형식 오류")
                return
            }
            dismissNotification(payload.id, request: request)
        case .notificationDismissBatch:
            guard let payload = try? request.decode(NotificationDismissBatchPayload.self) else {
                request.replyError(.invalid, "요청 형식 오류")
                return
            }
            dismissNotifications(payload.ids, request: request)
        case .assetPut:
            let hashes = (try? request.decode(HashListPayload.self))?.sha256 ?? []
            let stored = hashes.filter { assets.contains($0) }
            let missing = hashes.filter { !assets.contains($0) }
            if missing.isEmpty {
                request.reply(.assetStored, HashListPayload(sha256: stored))
            } else {
                request.reply(.assetMissing, HashListPayload(sha256: missing))
            }
        case .assetGet:
            let hashes = (try? request.decode(HashListPayload.self))?.sha256 ?? []
            var missing: [String] = []
            for sha in hashes {
                if let frame = assets.frame(for: sha) { request.sendBinary(frame) } else { missing.append(sha) }
            }
            // 이미지 프레임을 모두 보낸 뒤 응답합니다(같은 연결이라 순서가 유지됨).
            request.reply(.assetMissing, HashListPayload(sha256: missing))
        case .appIconGet:
            let ids = (try? request.decode(AppIconGetPayload.self))?.bundleIds ?? []
            let assets = assets
            Task.detached {
                let items: [AppIconInfoPayload.Item] = ids.prefix(200).compactMap { id in
                    guard let png = AppIconRenderer.png(forBundleId: id), let sha = assets.store(png: png) else { return nil }
                    return AppIconInfoPayload.Item(bundleId: id, sha256: sha)
                }
                request.reply(.appIconInfo, AppIconInfoPayload(items: items))
            }
        default:
            request.replyError(.invalid, "지원하지 않는 요청: \(request.header.type.rawValue)")
        }
    }

    /// 아이패드에서 지운 알림을 맥 알림 센터에서도 지웁니다(손쉬운 사용 기능, 한 번에 하나씩).
    private func dismissNotification(_ id: String, request: ServerRequest) {
        guard let record = notifications.record(id: id) else {
            request.reply(.notificationDismissResult,
                          NotificationDismissResultPayload(id: id, ok: false, reason: "맥 알림 센터에서 이 알림을 찾지 못했습니다."))
            return
        }
        let appName = notifications.appName(for: record)
        let dismisser = notificationDismisser
        let notifications = notifications
        Task.detached {
            let outcome = await dismisser.dismiss(NotificationDismisser.Target(record: record, appName: appName))
            AgentLog.shared.log("알림 삭제 \(outcome.ok ? "성공" : "실패"): \(outcome.detail)", alsoNSLog: false)
            if outcome.ok { notifications.removeLocally(id: id) }
            request.reply(.notificationDismissResult,
                          NotificationDismissResultPayload(id: id, ok: outcome.ok, reason: outcome.reason))
        }
    }

    /// 아이패드에서 지운 여러 알림(그룹 삭제, 모두 지우기)을 맥 알림 센터에서도 지웁니다. 알림 센터는 한 번만 엽니다.
    private func dismissNotifications(_ ids: [String], request: ServerRequest) {
        var seen: Set<String> = []
        let unique = ids.filter { seen.insert($0).inserted }.prefix(MacNotifications.maxBatchCount)
        var targets: [(key: String, target: NotificationDismisser.Target)] = []
        var missing: [String] = []
        for id in unique {
            if let record = notifications.record(id: id) {
                targets.append((id, NotificationDismisser.Target(record: record, appName: notifications.appName(for: record))))
            } else {
                missing.append(id)
            }
        }
        // 한도를 넘은 id는 실패로 돌려줍니다.
        missing += ids.filter { !unique.contains($0) && !missing.contains($0) }
        let dismisser = notificationDismisser
        let notifications = notifications
        let requested = targets
        Task.detached {
            let outcome = await dismisser.dismissBatch(requested)
            AgentLog.shared.log("알림 \(requested.count)개 삭제: 성공 \(outcome.dismissed.count), 실패 \(outcome.failed.count). "
                                + outcome.detail.joined(separator: " / "), alsoNSLog: false)
            if !outcome.dismissed.isEmpty { notifications.removeLocally(ids: outcome.dismissed) }
            let failed = outcome.failed + missing
            let reason = outcome.reason ?? (failed.isEmpty ? nil : "맥 알림 센터에서 일부 알림을 찾지 못했습니다.")
            request.reply(.notificationDismissBatchResult,
                          NotificationDismissBatchResultPayload(dismissed: outcome.dismissed, failed: failed, reason: reason))
        }
    }

    /// 아이패드 앱이 버튼의 실시간 표시(live)를 아는지(1.0.17 이상). 버전을 모르면 예전 앱으로 봅니다.
    static func appKnowsLive(_ appVersion: String?) -> Bool {
        guard let v = appVersion, !v.isEmpty else { return false }
        return !UpdateInfo.isNewer("1.0.17", than: v)
    }

    /// 이용 점수는 바뀔 때마다 보내지 않고 20초에 한 번 묶어 보내며, 이때 파일에도 보관합니다.
    func scheduleUsageBroadcast(immediately: Bool = false) {
        usageQueue.async { [weak self] in
            guard let self, immediately || !self.usageBroadcastPending else { return }
            self.usageBroadcastPending = true
            self.usageQueue.asyncAfter(deadline: .now() + (immediately ? 0 : 20)) { [weak self] in
                guard let self else { return }
                self.usageBroadcastPending = false
                self.usage.save()
                self.server?.broadcast(.stateUsage, self.usagePayload())
            }
        }
    }

    /// 아이패드로 보낼 이용 기록. 주의 단계인 동안은 원인 앱을 맨 앞에 넣고 원인 앱 정보를 붙입니다.
    func usagePayload() -> UsagePayload {
        CulpritPlacement.apply(culprits.current, to: usage.payload())
    }

    // MARK: 원인 앱

    private func startCulpritWatch() {
        culpritQueue.async {
            guard self.culpritTimer == nil else { return }
            let timer = DispatchSource.makeTimerSource(queue: self.culpritQueue)
            timer.schedule(deadline: .now() + 1, repeating: Self.culpritInterval, leeway: .milliseconds(200))
            timer.setEventHandler { [weak self] in self?.culpritTick() }
            timer.resume()
            self.culpritTimer = timer
        }
    }

    private func culpritTickSoon() {
        culpritQueue.async { [weak self] in self?.culpritTick() }
    }

    /// 설정은 매번 설정 파일(메모리에 둔 사본)에서 읽어 바뀐 값이 바로 적용됩니다.
    /// 원인 앱이 바뀌면 이용 기록 전송 주기(20초)를 기다리지 않고 바로 보냅니다.
    private func culpritTick() {
        // 손쉬운 사용 권한을 켜고 끈 것을 2초 안에 아이패드 경고에 반영합니다.
        status.sendPermissionsIfChanged()
        let config = (try? configStore.loadOrCreate())?.culpritApps ?? CulpritAppsConfig()
        if culprits.tick(config: config) {
            let names = culprits.current.map { c in
                "\(c.name)\(c.program.map { p in c.isProgram ? "" : "/" + p } ?? "")(\(c.kinds.map(\.rawValue).joined(separator: ",")))"
            }
            AgentLog.shared.log("원인 앱 \(names.isEmpty ? "없음" : names.joined(separator: ", "))")
            scheduleUsageBroadcast(immediately: true)
        }
    }

    func resetUsage() {
        usage.reset()
        scheduleUsageBroadcast(immediately: true)
    }

    private func broadcastAny(_ type: MessageType, _ payload: any Codable & Sendable) {
        guard let server else { return }
        func send<P: Codable & Sendable>(_ p: P) { server.broadcast(type, p) }
        send(payload)
    }

    private func report(_ text: String) {
        AgentLog.shared.log(text)
        lastServerState = text
        Task { @MainActor in self.onServerState?(text) }
    }
}

/// 맥 Dock에 고정된 앱 목록(com.apple.dock의 persistent-apps)
enum DockReader {
    static func apps() -> [InstalledApp] {
        let domain = "com.apple.dock" as CFString
        CFPreferencesAppSynchronize(domain)
        guard let items = CFPreferencesCopyAppValue("persistent-apps" as CFString, domain) as? [[String: Any]] else { return [] }
        return items.compactMap { item in
            guard let tile = item["tile-data"] as? [String: Any],
                  let id = tile["bundle-identifier"] as? String, !id.isEmpty else { return nil }
            let name = (tile["file-label"] as? String) ?? id
            return InstalledApp(name: name, bundleId: id)
        }
    }
}
