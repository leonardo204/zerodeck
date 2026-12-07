import AppKit
import Foundation
import ZeroDeckKit

/// 맥 에이전트의 서버 수명 관리: 인증서, 신뢰 목록, 요청 처리, 앞에 있는 앱 알림
final class AgentServerController: @unchecked Sendable {
    static var baseDirectory: URL { ConfigStore.defaultDirectory }
    static var identityDirectory: URL { baseDirectory.appendingPathComponent("identity", isDirectory: true) }

    let configStore: ConfigStore
    let trustStore: TrustStore
    let frontApp = FrontAppMonitor()
    let assets = AssetStore(directory: ConfigStore.defaultDirectory.appendingPathComponent("assets", isDirectory: true))
    lazy var status = StatusHub(assets: assets)
    private(set) var server: DeckServer?
    private let agentId: String
    private let name: String

    // 메뉴 막대 창으로 보내는 알림(주 스레드에서 호출)
    var onPairingCode: (@MainActor (String?, Date?) -> Void)?
    var onConnectedDevices: (@MainActor ([String]) -> Void)?
    var onDevicesChanged: (@MainActor () -> Void)?
    var onServerState: (@MainActor (String) -> Void)?
    /// 메뉴 막대 창의 "스크립트 동작 허용" 값(UserDefaults)을 실행할 때마다 읽습니다.
    static func scriptsAllowed() -> Bool {
        UserDefaults.standard.object(forKey: "allowScripts") as? Bool ?? true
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
                           code: code, fingerprint: fingerprint)
    }

    func start() {
        do {
            let identity = try ServerIdentityStore.loadOrCreate(directory: Self.identityDirectory,
                                                                commonName: "zerodeck-agent-\(agentId.prefix(8))")
            try startServer(identity: identity)
        } catch {
            report("서버를 시작하지 못했습니다: \(error)")
        }
        frontApp.onChange = { [weak self] app in
            self?.server?.broadcast(.stateFrontApp, app)
        }
        frontApp.start()
        status.broadcast = { [weak self] type, payload in
            self?.broadcastAny(type, payload)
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

    func issuePairingCode(_ fixed: String? = nil) { server?.issuePairingCode(fixed) }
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
            Task { @MainActor in self?.onPairingCode?(code, expires) }
        }
        server.onSessionsChange = { [weak self] ids in
            self?.status.setActive(!ids.isEmpty)
            self?.status.prune(connected: ids)
            Task { @MainActor in self?.onConnectedDevices?(ids) }
        }
        server.onDevicePaired = { [weak self] _ in
            Task { @MainActor in self?.onDevicesChanged?() }
        }
        let configStore = configStore
        let frontApp = frontApp
        let status = status
        server.authOkProvider = {
            let toggles = status.currentToggles()
            return AuthOkPayload(configVersion: configStore.currentVersion, frontApp: frontApp.current,
                                 muted: toggles.muted, volume: toggles.volume)
        }
        server.binaryHandler = { [weak self] _, frame, _ in
            // asset.put 전에 오는 이미지(해시 + PNG). 해시가 맞을 때만 저장합니다.
            self?.assets.store(frame: frame)
        }
        server.requestHandler = { [weak self] request in
            self?.handle(request)
        }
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
                let version = try configStore.save(payload.config, baseVersion: payload.baseVersion)
                request.reply(.configSaved, ConfigVersionPayload(version: version))
                server?.broadcast(.configChanged, ConfigVersionPayload(version: version))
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
            // 구독 직후 현재 상태를 한 번 보냅니다.
            request.reply(.stateToggles, status.currentToggles())
            request.reply(.statePermissions, status.currentPermissions())
            if let np = status.nowPlaying { request.reply(.stateNowPlaying, np) }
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

    private func broadcastAny(_ type: MessageType, _ payload: any Codable & Sendable) {
        guard let server else { return }
        func send<P: Codable & Sendable>(_ p: P) { server.broadcast(type, p) }
        send(payload)
    }

    private func report(_ text: String) {
        NSLog("zerodeck: \(text)")
        Task { @MainActor in self.onServerState?(text) }
    }
}
