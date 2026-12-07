import Foundation
import Network
import Observation
import UIKit
import ZeroDeckKit

/// 맥 검색, 연결, 페어링, 재연결 정책(설계서 3절)
@MainActor
@Observable
final class ConnectionManager {
    enum Phase: Equatable {
        /// 페어링한 맥이 없음
        case unpaired
        case connecting(String)
        /// 번호 입력 대기
        case pairing(macName: String, fingerprint: String)
        case connected(String)
        /// 재연결 대기(초)
        case retrying(after: Int)
        /// 맥이 인증을 거절함
        case authFailed(AuthFailReason)
        case certificateMismatch
    }

    private(set) var phase: Phase = .unpaired
    private(set) var discovered: [DiscoveredAgent] = []
    var pairingMessage: String?
    var lastError: String?
    var showSetup = false
    private(set) var credentials: ClientCredentials? = CredentialStore.load()

    @ObservationIgnored private var client: DeckClient?
    @ObservationIgnored private let browser = DeckBrowser()
    @ObservationIgnored private var currentTarget: SavedTarget?
    @ObservationIgnored private var retryAttempt = 0
    @ObservationIgnored private var retryTask: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    /// 지금 연결이 저장된 페어링 정보를 썼는지(저장 대상과 같은 맥일 때만 사용)
    @ObservationIgnored private var usingSavedCredentials = false
    @ObservationIgnored weak var app: AppState?

    init() {
        browser.onChange = { [weak self] agents in
            Task { @MainActor in self?.discovered = agents }
        }
        browser.onError = { [weak self] message in
            Task { @MainActor in self?.lastError = "맥 검색 오류: \(message)" }
        }
    }

    var isConnected: Bool {
        if case .connected = phase { return true }
        return false
    }

    var statusLabel: String {
        switch phase {
        case .unpaired: "연결 안 됨"
        case .connecting(let name): "\(name) 연결 중"
        case .pairing: "페어링 대기"
        case .connected(let name): name
        case .retrying(let s): "\(s)초 후 재연결"
        case .authFailed: "인증 거절됨"
        case .certificateMismatch: "인증서 변경됨"
        }
    }

    // MARK: 시작과 화면 복귀

    func start() {
        browser.start()
        #if DEBUG
        if startTestAutoConnect() { return }
        #endif
        if credentials != nil, let target = CredentialStore.savedTarget {
            connect(to: target)
        } else {
            phase = .unpaired
            showSetup = true
        }
    }

    /// 앱이 다시 화면에 나오면 즉시 재연결합니다.
    func resume() {
        switch phase {
        case .retrying, .unpaired where credentials != nil:
            if let target = currentTarget ?? CredentialStore.savedTarget { connect(to: target) }
        default:
            break
        }
    }

    // MARK: 연결

    func connect(to agent: DiscoveredAgent) {
        connect(to: .service(name: agent.name))
    }

    func connect(host: String, port: UInt16) {
        connect(to: .host(host.trimmingCharacters(in: .whitespaces), port: port))
    }

    func connect(to target: SavedTarget) {
        retryTask?.cancel()
        client?.stop()
        generation += 1
        let gen = generation
        currentTarget = target
        pairingMessage = nil
        lastError = nil
        phase = .connecting(target.label)

        let endpoint: NWEndpoint
        switch target {
        case .service(let name):
            endpoint = .service(name: name, type: ZeroDeckProtocol.bonjourType, domain: "local.", interface: nil)
        case .host(let host, let port):
            guard let p = NWEndpoint.Port(rawValue: port), !host.isEmpty else {
                lastError = "주소 또는 포트가 올바르지 않습니다."
                phase = .unpaired
                return
            }
            endpoint = .hostPort(host: NWEndpoint.Host(host), port: p)
        }
        // 저장된 맥과 다른 대상을 고르면 지문 대조 없이 새 페어링을 시작합니다.
        // 저장된 지문을 그대로 넘기면 TLS 단계에서 인증서 불일치로 막히기 때문입니다.
        let sameAsSaved = credentials != nil && target == CredentialStore.savedTarget
        usingSavedCredentials = sameAsSaved
        let assets = app?.assets
        let client = DeckClient(endpoint: endpoint, deviceId: CredentialStore.deviceId,
                                deviceName: UIDevice.current.name,
                                credentials: sameAsSaved ? credentials : nil) { [weak self] event in
            // 이미지 프레임은 받은 순서대로 바로 저장합니다(뒤따르는 JSON 응답보다 먼저 저장되도록).
            if case .binary(let frame) = event { assets?.store(frame: frame) }
            Task { @MainActor in self?.handle(event, generation: gen) }
        }
        self.client = client
        client.start()
    }

    func pair(code: String) {
        let digits = code.filter(\.isNumber)
        guard digits.count == 6 else {
            pairingMessage = "6자리 번호를 입력해 주세요."
            return
        }
        pairingMessage = nil
        client?.pair(code: digits)
    }

    /// 페어링 정보를 지우고 연결을 끊습니다.
    func forget() {
        retryTask?.cancel()
        client?.stop()
        client = nil
        generation += 1
        credentials = nil
        CredentialStore.delete()
        CredentialStore.savedTarget = nil
        phase = .unpaired
        app?.connectionLost()
    }

    /// 인증서가 바뀐 맥과 다시 페어링
    func repair() {
        let target = currentTarget
        forget()
        if let target { connect(to: target) }
    }

    func sendBinary(_ data: Data) {
        client?.sendBinary(data)
    }

    func request<P: Codable & Sendable, R: Codable & Sendable>(
        _ type: MessageType, _ payload: P, expecting: R.Type
    ) async throws -> Envelope<R> {
        guard let client, isConnected else { throw ClientError.notConnected }
        return try await client.request(type, payload, expecting: R.self)
    }

    // MARK: 이벤트

    private func handle(_ event: ClientEvent, generation gen: Int) {
        guard gen == generation else { return }
        switch event {
        case .pairingRequired(let hello, let fp):
            if let saved = credentials, saved.agentId != hello.agentId {
                lastError = "\(saved.agentName)와 페어링되어 있습니다. 새로 페어링하면 \(hello.name)로 바뀝니다."
            }
            phase = .pairing(macName: hello.name, fingerprint: Pairing.shortFingerprint(fp))
            showSetup = true
            #if DEBUG
            if let code = ProcessInfo.processInfo.environment["ZD_TEST_PAIRING_CODE"] { pair(code: code) }
            #endif
        case .paired(let creds):
            credentials = creds
            usingSavedCredentials = true
            CredentialStore.save(creds)
            CredentialStore.savedTarget = currentTarget
            pairingMessage = nil
        case .pairRejected(let code, let remaining):
            switch code {
            case .pairLocked:
                pairingMessage = "5회 잘못 입력해 맥에서 새 번호를 발급했습니다. 맥의 새 번호를 입력해 주세요."
            default:
                pairingMessage = remaining > 0
                    ? "번호가 맞지 않습니다. \(remaining)회 남았습니다."
                    : "맥에서 번호가 발급되지 않았거나 만료되었습니다. 맥 메뉴 막대에서 \"새 아이패드 연결\"을 눌러 주세요."
            }
        case .authenticated(let ok):
            retryAttempt = 0
            phase = .connected(credentials?.agentName ?? currentTarget?.label ?? "Mac")
            if credentials != nil { CredentialStore.savedTarget = currentTarget }
            showSetup = false
            app?.connected(ok)
        case .authFailed(let reason):
            credentials = nil
            CredentialStore.delete()
            phase = .authFailed(reason)
            showSetup = true
            app?.connectionLost()
        case .notification(let header, let data):
            app?.handleNotification(header, data)
        case .binary:
            app?.assetArrived()
        case .disconnected(let reason):
            app?.connectionLost()
            if reason == .certificateMismatch {
                phase = .certificateMismatch
                showSetup = true
                return
            }
            if case .pairing = phase, !usingSavedCredentials {
                lastError = "연결이 끊겼습니다. 다시 시도해 주세요."
                phase = credentials == nil ? .unpaired : .retrying(after: 0)
                if credentials != nil, let saved = CredentialStore.savedTarget { scheduleRetry(saved) }
                return
            }
            // 새 대상과 페어링하려다 실패했으면 원래 저장된 맥으로 재연결합니다.
            if !usingSavedCredentials {
                if case .network(let msg) = reason { lastError = "연결 실패: \(msg)" }
                if credentials != nil, let saved = CredentialStore.savedTarget {
                    scheduleRetry(saved)
                } else {
                    phase = .unpaired
                }
                return
            }
            guard reason.shouldReconnect, credentials != nil, let target = currentTarget else {
                if credentials == nil { phase = .unpaired }
                if case .network(let msg) = reason { lastError = "연결 실패: \(msg)" }
                return
            }
            scheduleRetry(target)
        }
    }

    private func scheduleRetry(_ target: SavedTarget) {
        let delays = ZeroDeckProtocol.reconnectDelaysSec
        let delay = delays[min(retryAttempt, delays.count - 1)]
        retryAttempt += 1
        phase = .retrying(after: Int(delay))
        retryTask?.cancel()
        retryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self, case .retrying = self.phase else { return }
            self.connect(to: target)
        }
    }

    #if DEBUG
    /// 자동 종단 간 확인용(디버그 빌드에서만).
    /// ZD_TEST_AUTOCONNECT=호스트:포트 또는 bonjour(처음 찾은 맥), ZD_TEST_PAIRING_CODE=번호
    private func startTestAutoConnect() -> Bool {
        let env = ProcessInfo.processInfo.environment
        guard let target = env["ZD_TEST_AUTOCONNECT"] else { return false }
        if env["ZD_TEST_RESET"] != nil {
            CredentialStore.delete()
            CredentialStore.savedTarget = nil
            credentials = nil
        }
        if target == "bonjour" {
            Task { @MainActor in
                for _ in 0..<100 {
                    if let first = self.discovered.first { self.connect(to: first); return }
                    try? await Task.sleep(for: .milliseconds(100))
                }
                self.lastError = "Bonjour로 맥을 찾지 못했습니다."
            }
            return true
        }
        let parts = target.split(separator: ":")
        guard parts.count == 2, let port = UInt16(parts[1]) else { return false }
        connect(host: String(parts[0]), port: port)
        return true
    }
    #endif
}
