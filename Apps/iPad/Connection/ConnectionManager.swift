import Foundation
import Network
import Observation
import UIKit
import ZeroDeckKit

/// 맥 검색, 연결, 페어링, 재연결 정책(설계서 3절, 재연결 순서는 docs/19-reconnect.md)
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
    /// QR 코드로 페어링하는 중이면 그 연결 정보(페어링을 마치면 지웁니다)
    private(set) var qrLink: PairingLink?
    @ObservationIgnored private var qrHostIndex = 0
    @ObservationIgnored private var qrTimeoutTask: Task<Void, Never>?
    /// QR 주소 하나에 연결을 기다리는 시간(초). 닿지 않는 주소에서 오래 멈추지 않게 합니다.
    private static let qrHostTimeout: Double = 5
    @ObservationIgnored private var qrBonjourTried = false

    /// 저장된 맥으로 재연결하는 단계(사용자가 직접 고른 연결이면 nil)
    private enum ReconnectStage { case savedEndpoint, bonjour }
    @ObservationIgnored private var reconnectStage: ReconnectStage?
    @ObservationIgnored private var attemptTimeoutTask: Task<Void, Never>?
    @ObservationIgnored private var lookupTask: Task<Void, Never>?
    @ObservationIgnored private let pathMonitor = NWPathMonitor()
    @ObservationIgnored private var lastPathSignature: String?
    /// Bonjour로 맥을 다시 찾는 중(상태 문구 "맥을 다시 찾는 중입니다")
    private(set) var searching = false
    /// Bonjour 검색 결과에서 맥을 기다리는 시간(초)
    private static let bonjourLookupTimeout: Double = 4
    /// 저장된 IP 주소 연결을 기다리는 시간(초)
    private static let savedHostTimeout: Double = 5
    /// Bonjour 서비스 연결을 기다리는 시간(초). 주소 확인(IPv4 5초, 그 외 5초)을 포함합니다.
    private static let serviceTimeout: Double = 12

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
        case .connecting(let name): searching ? "맥을 다시 찾는 중입니다" : "\(name) 연결 중"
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
        startPathMonitor()
        #if DEBUG
        if startTestAutoConnect() { return }
        #endif
        if credentials != nil {
            reconnectSaved()
        } else {
            phase = .unpaired
            showSetup = true
            #if DEBUG
            // 화면 확인용: 연결 화면을 띄우지 않고 기본 버튼 화면을 보여 줍니다(디버그 빌드에서만).
            if ProcessInfo.processInfo.environment["ZD_TEST_NOSETUP"] != nil { showSetup = false }
            #endif
        }
    }

    /// 앱이 다시 화면에 나오면 즉시 재연결합니다.
    func resume() {
        switch phase {
        case .retrying, .unpaired where credentials != nil:
            reconnectSaved()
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
        endQRPairing()
        cancelReconnect()
        startConnection(to: target, expectedFingerprint: nil)
    }

    // MARK: 저장된 맥으로 재연결

    /// 저장된 맥으로 다시 연결합니다. 마지막으로 연결한 주소를 한 번 시도하고, 닿지 않으면 Bonjour에서
    /// 에이전트 ID가 같은 맥을 찾아 연결합니다. 인증서 지문은 저장된 페어링 정보와 같아야 합니다.
    private func reconnectSaved() {
        guard credentials != nil else {
            phase = .unpaired
            return
        }
        endQRPairing()
        cancelReconnect()
        let target = CredentialStore.savedTarget ?? CredentialStore.savedServiceName.map { SavedTarget.service(name: $0) }
        guard let target else {
            startBonjourLookup()
            return
        }
        reconnectStage = .savedEndpoint
        startConnection(to: target, expectedFingerprint: nil, savedMac: true)
        armAttemptTimeout(for: target)
    }

    /// 재연결 단계 하나가 실패함: 저장된 주소였으면 Bonjour로 다시 찾고, Bonjour까지 실패하면 대기 후 처음부터 반복합니다.
    private func savedAttemptFailed() {
        attemptTimeoutTask?.cancel()
        if reconnectStage == .savedEndpoint {
            startBonjourLookup()
        } else {
            scheduleRetry()
        }
    }

    private func startBonjourLookup() {
        guard let creds = credentials else {
            phase = .unpaired
            return
        }
        abandonClient()
        reconnectStage = .bonjour
        searching = true
        phase = .connecting(creds.agentName)
        let gen = generation
        let name = CredentialStore.savedServiceName ?? creds.agentName
        lookupTask?.cancel()
        lookupTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let found = await self.findAgent(agentId: creds.agentId, name: name)
            guard !Task.isCancelled, gen == self.generation, self.reconnectStage == .bonjour else { return }
            self.searching = false
            guard let found else {
                self.lastError = "같은 네트워크에서 페어링한 맥을 찾지 못했습니다. 맥에서 zerodeck Agent가 실행 중인지 확인해 주세요."
                self.scheduleRetry()
                return
            }
            let target = SavedTarget.service(name: found.name)
            self.startConnection(to: target, expectedFingerprint: nil, savedMac: true)
            self.armAttemptTimeout(for: target)
        }
    }

    /// Bonjour 검색 결과에서 맥을 기다립니다(최대 bonjourLookupTimeout초). 바로 보이지 않으면 검색을 새로 시작합니다.
    private func findAgent(agentId: String?, name: String?) async -> DiscoveredAgent? {
        if DiscoveredAgent.pick(from: discovered, agentId: agentId, name: name) == nil { restartBrowser() }
        let deadline = Date().addingTimeInterval(Self.bonjourLookupTimeout)
        while !Task.isCancelled {
            if let found = DiscoveredAgent.pick(from: discovered, agentId: agentId, name: name) { return found }
            if Date() >= deadline { return nil }
            try? await Task.sleep(for: .milliseconds(200))
        }
        return nil
    }

    private func restartBrowser() {
        browser.stop()
        discovered = []
        browser.start()
    }

    private func armAttemptTimeout(for target: SavedTarget) {
        attemptTimeoutTask?.cancel()
        let gen = generation
        let seconds = if case .service = target { Self.serviceTimeout } else { Self.savedHostTimeout }
        attemptTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self, gen == self.generation, self.reconnectStage != nil,
                  case .connecting = self.phase else { return }
            self.abandonClient()
            self.savedAttemptFailed()
        }
    }

    /// 지금 연결을 버립니다(이후 이벤트는 무시).
    private func abandonClient() {
        generation += 1
        client?.stop()
        client = nil
    }

    private func cancelReconnect() {
        reconnectStage = nil
        attemptTimeoutTask?.cancel()
        attemptTimeoutTask = nil
        lookupTask?.cancel()
        lookupTask = nil
        searching = false
    }

    /// 연결에 성공하면 그 맥의 Bonjour 서비스 이름을 보관합니다(IP 주소로 연결한 경우 검색 결과에서 찾음).
    private func rememberServiceName() {
        if case .service(let name)? = currentTarget {
            CredentialStore.savedServiceName = name
        } else if let creds = credentials,
                  let found = DiscoveredAgent.pick(from: discovered, agentId: creds.agentId, name: nil) {
            CredentialStore.savedServiceName = found.name
        }
    }

    // MARK: 네트워크 변경

    private func startPathMonitor() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let signature = "\(path.status)|"
                + path.availableInterfaces.map(\.name).joined(separator: ",") + "|"
                + path.gateways.map { "\($0)" }.joined(separator: ",")
            let satisfied = path.status == .satisfied
            Task { @MainActor in self?.networkChanged(signature: signature, satisfied: satisfied) }
        }
        pathMonitor.start(queue: DispatchQueue(label: "zerodeck.path"))
    }

    /// 네트워크가 바뀌면 연결 중에는 바로 ping으로 확인하고(끊긴 연결을 35초 대신 3초 안에 감지),
    /// 끊긴 상태면 대기 시간을 초기화하고 바로 재연결합니다.
    private func networkChanged(signature: String, satisfied: Bool) {
        let previous = lastPathSignature
        lastPathSignature = signature
        guard let previous, previous != signature, satisfied else { return }
        restartBrowser()
        if isConnected {
            client?.probe()
            return
        }
        guard credentials != nil, qrLink == nil else { return }
        switch phase {
        case .retrying, .unpaired:
            break
        case .connecting where reconnectStage != nil:
            break
        default:
            return
        }
        retryAttempt = 0
        reconnectSaved()
    }

    // MARK: QR 페어링

    /// 맥 메뉴 막대 창의 QR 코드(또는 카메라 앱에서 연 zerodeck:// 주소)로 페어링합니다.
    /// QR에 담긴 주소를 차례로 시도하고, 인증서 지문이 QR과 같은 맥에만 번호를 보냅니다.
    func pair(with link: PairingLink) {
        endQRPairing()
        cancelReconnect()
        qrLink = link
        qrHostIndex = 0
        showSetup = true
        connectNextQRHost()
    }

    /// 문자열(QR 내용, 열린 URL)을 해석해 페어링을 시작합니다. 형식이 틀리면 안내를 남기고 false를 돌려줍니다.
    @discardableResult
    func pair(withLinkString string: String) -> Bool {
        do {
            pair(with: try PairingLink.parse(string))
            return true
        } catch .notPairingLink {
            lastError = "zerodeck 페어링 QR 코드가 아닙니다. 맥 메뉴 막대 창에 표시된 QR 코드를 비춰 주세요."
        } catch .unsupportedVersion {
            lastError = "이 QR 코드는 다른 버전의 zerodeck Agent가 만든 것입니다. 앱과 맥 에이전트를 최신 버전으로 업데이트해 주세요."
        } catch {
            lastError = "QR 코드 내용을 읽지 못했습니다. 맥에서 새 QR 코드를 띄워 다시 시도해 주세요."
        }
        showSetup = true
        return false
    }

    private func connectNextQRHost() {
        guard let link = qrLink else { return }
        guard qrHostIndex < link.hosts.count else {
            // QR의 주소가 모두 닿지 않으면(QR을 만든 뒤 맥의 IP 주소가 바뀐 경우) Bonjour로 같은 맥을 찾습니다.
            if !qrBonjourTried {
                startQRBonjourLookup(link)
                return
            }
            failQRPairing("\(link.name)에 연결하지 못했습니다. 아이패드와 맥이 같은 와이파이에 있는지 확인해 주세요.")
            return
        }
        let host = link.hosts[qrHostIndex]
        startConnection(to: .host(host, port: link.port), expectedFingerprint: link.fingerprint)
        phase = .connecting(link.name)
        armQRTimeout(seconds: Self.qrHostTimeout)
    }

    /// QR의 에이전트 ID(예전 QR이면 맥 이름)로 Bonjour에서 맥을 찾고, QR의 인증서 지문으로 연결합니다.
    private func startQRBonjourLookup(_ link: PairingLink) {
        qrBonjourTried = true
        qrTimeoutTask?.cancel()
        abandonClient()
        searching = true
        phase = .connecting(link.name)
        let gen = generation
        lookupTask?.cancel()
        lookupTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let found = await self.findAgent(agentId: link.agentId, name: link.name)
            guard !Task.isCancelled, gen == self.generation, self.qrLink == link else { return }
            self.searching = false
            guard let found else {
                self.failQRPairing("\(link.name)에 연결하지 못했습니다. 아이패드와 맥이 같은 와이파이에 있는지 확인해 주세요.")
                return
            }
            self.startConnection(to: .service(name: found.name), expectedFingerprint: link.fingerprint)
            self.phase = .connecting(link.name)
            self.armQRTimeout(seconds: Self.serviceTimeout)
        }
    }

    private func armQRTimeout(seconds: Double) {
        let gen = generation
        qrTimeoutTask?.cancel()
        qrTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self, gen == self.generation, self.qrLink != nil,
                  case .connecting = self.phase else { return }
            self.qrHostIndex += 1
            self.connectNextQRHost()
        }
    }

    private func endQRPairing() {
        qrTimeoutTask?.cancel()
        qrTimeoutTask = nil
        qrLink = nil
        qrBonjourTried = false
    }

    /// QR 페어링 실패: 안내를 남기고, 원래 페어링한 맥이 있으면 그 맥으로 재연결합니다.
    private func failQRPairing(_ message: String) {
        endQRPairing()
        cancelReconnect()
        client?.stop()
        client = nil
        generation += 1
        lastError = message
        if credentials != nil {
            scheduleRetry()
        } else {
            phase = .unpaired
        }
    }

    /// savedMac: 저장된 맥으로 재연결(대상 주소가 저장된 것과 달라도 저장된 페어링 정보와 인증서 지문을 씀)
    private func startConnection(to target: SavedTarget, expectedFingerprint: Data?, savedMac: Bool = false) {
        retryTask?.cancel()
        attemptTimeoutTask?.cancel()
        searching = false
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
        // QR 페어링은 저장된 정보와 관계없이 항상 새로 페어링합니다.
        // 저장된 맥으로 재연결할 때는 Bonjour로 찾은 새 주소여도 저장된 지문을 그대로 대조합니다.
        let sameAsSaved = expectedFingerprint == nil && credentials != nil
            && (savedMac || target == CredentialStore.savedTarget)
        usingSavedCredentials = sameAsSaved
        let assets = app?.assets
        let client = DeckClient(endpoint: endpoint, deviceId: CredentialStore.deviceId,
                                deviceName: UIDevice.current.name,
                                credentials: sameAsSaved ? credentials : nil,
                                expectedFingerprint: expectedFingerprint,
                                appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) { [weak self] event in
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
        endQRPairing()
        cancelReconnect()
        qrHostIndex = 0
        retryAttempt = 0
        client?.stop()
        client = nil
        generation += 1
        credentials = nil
        CredentialStore.delete()
        CredentialStore.savedTarget = nil
        CredentialStore.savedServiceName = nil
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
        _ type: MessageType, _ payload: P, expecting: R.Type, timeout: TimeInterval? = nil
    ) async throws -> Envelope<R> {
        guard let client, isConnected else { throw ClientError.notConnected }
        return try await client.request(type, payload, expecting: R.self, timeout: timeout)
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
            if let link = qrLink {
                // QR 페어링: TLS 단계에서 지문을 이미 대조했으므로 번호를 바로 보냅니다.
                qrTimeoutTask?.cancel()
                pair(code: link.code)
                return
            }
            #if DEBUG
            if let code = ProcessInfo.processInfo.environment["ZD_TEST_PAIRING_CODE"] { pair(code: code) }
            #endif
        case .paired(let creds):
            endQRPairing()
            credentials = creds
            usingSavedCredentials = true
            CredentialStore.save(creds)
            CredentialStore.savedTarget = currentTarget
            pairingMessage = nil
        case .pairRejected(let code, let remaining):
            if qrLink != nil {
                failQRPairing(code == .pairLocked || remaining <= 0
                    ? "QR 코드가 만료되었거나 이미 사용되었습니다. 맥에서 \"새 QR 코드\"를 눌러 다시 스캔해 주세요."
                    : "QR 코드의 번호가 맞지 않습니다. 맥에서 \"새 QR 코드\"를 눌러 다시 스캔해 주세요.")
                return
            }
            switch code {
            case .pairLocked:
                pairingMessage = "5회 잘못 입력해 맥에서 새 번호를 발급했습니다. 맥의 새 번호를 입력해 주세요."
            default:
                pairingMessage = remaining > 0
                    ? "번호가 맞지 않습니다. \(remaining)회 남았습니다."
                    : "맥에서 번호가 발급되지 않았거나 만료되었습니다. 맥 메뉴 막대에서 \"새 아이패드 연결\"을 눌러 주세요."
            }
        case .authenticated(let ok):
            endQRPairing()
            cancelReconnect()
            retryAttempt = 0
            phase = .connected(credentials?.agentName ?? currentTarget?.label ?? "Mac")
            if credentials != nil {
                CredentialStore.savedTarget = currentTarget
                rememberServiceName()
            }
            showSetup = false
            app?.connected(ok)
        case .authFailed(let reason):
            cancelReconnect()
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
            if qrLink != nil {
                if reason == .certificateMismatch {
                    failQRPairing("QR 코드의 맥과 인증서가 다릅니다. 같은 네트워크에 맥으로 위장한 기기가 있을 수 있습니다. 맥에서 새 QR 코드를 띄워 다시 시도해 주세요.")
                } else {
                    qrHostIndex += 1
                    connectNextQRHost()
                }
                return
            }
            if reason == .certificateMismatch {
                // 저장된 IP 주소를 이제 다른 기기가 쓰고 있으면(맥의 IP 주소가 바뀐 경우) Bonjour로 다시 찾습니다.
                if reconnectStage == .savedEndpoint, case .host? = currentTarget {
                    savedAttemptFailed()
                    return
                }
                cancelReconnect()
                phase = .certificateMismatch
                showSetup = true
                return
            }
            if case .pairing = phase, !usingSavedCredentials {
                lastError = "연결이 끊겼습니다. 다시 시도해 주세요."
                phase = credentials == nil ? .unpaired : .retrying(after: 0)
                if credentials != nil { scheduleRetry() }
                return
            }
            // 새 대상과 페어링하려다 실패했으면 원래 저장된 맥으로 재연결합니다.
            if !usingSavedCredentials {
                if case .network(let msg) = reason { lastError = "연결 실패: \(msg)" }
                if credentials != nil {
                    scheduleRetry()
                } else {
                    phase = .unpaired
                }
                return
            }
            guard reason.shouldReconnect, credentials != nil else {
                cancelReconnect()
                if credentials == nil { phase = .unpaired }
                if case .network(let msg) = reason { lastError = "연결 실패: \(msg)" }
                return
            }
            // 재연결 시도 중이었으면 다음 단계(Bonjour)로, 연결된 상태에서 끊겼으면 대기 후 처음부터 시도합니다.
            if reconnectStage != nil {
                savedAttemptFailed()
            } else {
                scheduleRetry()
            }
        }
    }

    /// 대기 후 저장된 맥으로 재연결합니다(대기 시간은 1, 2, 4, 8, 15초로 늘고 15초에서 멈춤).
    /// 매번 저장된 주소와 Bonjour 검색을 모두 거칩니다.
    private func scheduleRetry() {
        cancelReconnect()
        let delays = ZeroDeckProtocol.reconnectDelaysSec
        let delay = delays[min(retryAttempt, delays.count - 1)]
        retryAttempt += 1
        phase = .retrying(after: Int(delay))
        retryTask?.cancel()
        retryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self, case .retrying = self.phase else { return }
            self.reconnectSaved()
        }
    }

    #if DEBUG
    /// 자동 종단 간 확인용(디버그 빌드에서만).
    /// ZD_TEST_AUTOCONNECT=호스트:포트 또는 bonjour(처음 찾은 맥), ZD_TEST_PAIRING_CODE=번호
    private func startTestAutoConnect() -> Bool {
        let env = ProcessInfo.processInfo.environment
        // ZD_TEST_QR_LINK=zerodeck://pair?... : QR 코드를 읽은 것과 같은 처리(카메라 없이 확인)
        if let link = env["ZD_TEST_QR_LINK"] {
            pair(withLinkString: link)
            return true
        }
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
