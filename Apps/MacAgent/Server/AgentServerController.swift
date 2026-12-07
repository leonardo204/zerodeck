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
            Task { @MainActor in self?.onConnectedDevices?(ids) }
        }
        server.onDevicePaired = { [weak self] _ in
            Task { @MainActor in self?.onDevicesChanged?() }
        }
        let configStore = configStore
        let frontApp = frontApp
        server.authOkProvider = {
            AuthOkPayload(configVersion: configStore.currentVersion, frontApp: frontApp.current)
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
            Task.detached {
                let result = await executor.run(payload.action, deviceId: request.deviceId)
                request.reply(.actionResult, result)
                if result.errorCode == .permissionAccessibility {
                    NSLog("zerodeck: 손쉬운 사용 권한이 없어 동작을 거절했습니다.")
                }
            }
        case .appsList:
            Task.detached { request.reply(.appsList, AppsListPayload(apps: AppCatalog.installedApps())) }
        case .shortcutsList:
            Task.detached { request.reply(.shortcutsList, ShortcutsListPayload(names: await AppCatalog.shortcuts())) }
        case .subscribe:
            request.reply(.subscribe, EmptyPayload())
        default:
            request.replyError(.invalid, "지원하지 않는 요청: \(request.header.type.rawValue)")
        }
    }

    private func report(_ text: String) {
        NSLog("zerodeck: \(text)")
        Task { @MainActor in self.onServerState?(text) }
    }
}
