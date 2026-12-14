import Foundation
import Network

/// 아이패드가 저장하는 페어링 정보(키체인에 보관)
public struct ClientCredentials: Codable, Equatable, Sendable {
    public var agentId: String
    public var agentName: String
    public var fingerprint: Data
    public var token: String

    public init(agentId: String, agentName: String, fingerprint: Data, token: String) {
        self.agentId = agentId
        self.agentName = agentName
        self.fingerprint = fingerprint
        self.token = token
    }
}

public enum DisconnectReason: Equatable, Sendable {
    /// 네트워크 오류. 자동 재연결 대상
    case network(String)
    /// 저장된 인증서 지문과 다름. 자동 재연결하지 않음
    case certificateMismatch
    case pingTimeout
    /// stop() 호출
    case cancelled

    public var shouldReconnect: Bool {
        switch self {
        case .network, .pingTimeout: true
        case .certificateMismatch, .cancelled: false
        }
    }
}

public enum ClientEvent: Sendable {
    /// 페어링 정보가 없어 번호 입력이 필요함
    case pairingRequired(HelloPayload, fingerprint: Data)
    case paired(ClientCredentials)
    case pairRejected(ErrorCode, remaining: Int)
    case authenticated(AuthOkPayload)
    /// 맥이 인증을 거절함. 자동 재연결하지 않음
    case authFailed(AuthFailReason)
    /// 요청에 대한 응답이 아닌 알림(state.*, config.changed 등)
    case notification(EnvelopeHeader, Data)
    case binary(Data)
    case disconnected(DisconnectReason)
}

public enum ClientError: Error, Equatable, Sendable {
    case notConnected
    case timeout
    case server(ErrorCode, String?)
    case decoding
}

/// 아이패드 쪽 연결 하나(설계서 3절). 재연결 정책은 앱의 ConnectionManager가 담당합니다.
public final class DeckClient: @unchecked Sendable {
    public struct Options: Sendable {
        public var pingInterval: TimeInterval
        public var pingTimeout: TimeInterval
        public var requestTimeout: TimeInterval

        public init(pingInterval: TimeInterval = ZeroDeckProtocol.pingIntervalSec,
                    pingTimeout: TimeInterval = ZeroDeckProtocol.pingTimeoutSec,
                    requestTimeout: TimeInterval = 10) {
            self.pingInterval = pingInterval
            self.pingTimeout = pingTimeout
            self.requestTimeout = requestTimeout
        }
    }

    public let endpoint: NWEndpoint
    public let deviceId: String
    public let deviceName: String
    /// 아이패드 앱 버전(인증, 페어링 요청에 넣어 맥이 기기 버전을 알게 함)
    public let appVersion: String?
    public let options: Options
    private let queue = DispatchQueue(label: "zerodeck.client")
    private var credentials: ClientCredentials?
    /// QR 페어링: 페어링 정보가 없어도 이 지문과 같은 인증서에만 연결합니다.
    private let expectedFingerprint: Data?
    private var connection: NWConnection?
    private var hello: HelloPayload?
    private var seenFingerprint: Data?
    private var certificateMismatch = false
    private var pending: [String: CheckedContinuation<Data, Error>] = [:]
    private var lastPong = Date()
    private var pingTimer: DispatchSourceTimer?
    private var finished = false
    private let eventHandler: @Sendable (ClientEvent) -> Void

    public init(endpoint: NWEndpoint, deviceId: String, deviceName: String,
                credentials: ClientCredentials?, expectedFingerprint: Data? = nil, options: Options = Options(),
                appVersion: String? = nil,
                eventHandler: @escaping @Sendable (ClientEvent) -> Void) {
        self.expectedFingerprint = expectedFingerprint
        self.appVersion = appVersion
        self.endpoint = endpoint
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.credentials = credentials
        self.options = options
        self.eventHandler = eventHandler
    }

    /// 연결을 시작합니다. Bonjour 서비스면 먼저 IP 주소와 포트를 확인합니다.
    /// Network.framework의 WebSocket 클라이언트는 `wss://` 주소 형태의 대상이 있어야 업그레이드 요청을 만들 수 있습니다.
    public func start() {
        queue.async {
            switch self.endpoint {
            case .service:
                EndpointResolver.resolve(self.endpoint, queue: self.queue) { [weak self] resolved in
                    guard let self, !self.finished else { return }
                    guard let resolved, let url = EndpointResolver.websocketURL(for: resolved) else {
                        self.finish(.network("맥의 주소를 확인하지 못했습니다."))
                        return
                    }
                    self.connect(to: .url(url))
                }
            default:
                guard let url = EndpointResolver.websocketURL(for: self.endpoint) else {
                    self.finish(.network("잘못된 주소입니다."))
                    return
                }
                self.connect(to: .url(url))
            }
        }
    }

    private func connect(to target: NWEndpoint) {
        let tls = Transport.tlsOptions()
        let pinned = credentials?.fingerprint ?? expectedFingerprint
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { [weak self] metadata, _, complete in
            guard let self, let der = leafCertificateDER(from: metadata) else {
                complete(false)
                return
            }
            let fp = Pairing.fingerprint(ofCertificateDER: der)
            self.seenFingerprint = fp
            if let pinned, pinned != fp {
                self.certificateMismatch = true
                complete(false)
                return
            }
            // 지문이 없으면 페어링 모드로만 진행합니다(hello 후 번호 입력).
            complete(true)
        }, queue)
        let connection = NWConnection(to: target, using: Transport.parameters(tls: tls))
        self.connection = connection
        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.lastPong = Date()
                self.receive()
                self.startPing()
            case .waiting(let error):
                // 대상에 닿지 않는 상태가 계속되면 실패로 보고 재연결 정책에 맡깁니다.
                self.finish(self.certificateMismatch ? .certificateMismatch : .network("\(error)"))
            case .failed(let error):
                self.finish(self.certificateMismatch ? .certificateMismatch : .network("\(error)"))
            case .cancelled:
                self.finish(.cancelled)
            default:
                break
            }
        }
        connection.start(queue: queue)
    }

    public func stop() {
        queue.async { self.finish(.cancelled) }
    }

    /// 연결이 살아 있는지 바로 확인합니다(네트워크가 바뀌었을 때).
    /// timeout 안에 pong이 오지 않으면 pingTimeout으로 끊어 재연결 정책에 맡깁니다.
    public func probe(timeout: TimeInterval = 3) {
        queue.async { [weak self] in
            guard let self, let connection = self.connection, connection.state == .ready, !self.finished else { return }
            let answered = OnceFlag()
            Transport.sendPing(on: connection, queue: self.queue) { [weak self] error in
                guard answered.set(), let self else { return }
                if error == nil {
                    self.lastPong = Date()
                } else if self.connection === connection {
                    self.finish(.pingTimeout)
                }
            }
            self.queue.asyncAfter(deadline: .now() + timeout) { [weak self] in
                guard answered.set(), let self, self.connection === connection else { return }
                self.finish(.pingTimeout)
            }
        }
    }

    /// 맥 메뉴 막대 창에 표시된 6자리 번호로 페어링을 요청합니다.
    public func pair(code: String) {
        queue.async {
            guard let hello = self.hello, let fp = self.seenFingerprint else { return }
            let clientNonce = Pairing.randomBase64(byteCount: 16)
            let proof = Pairing.proof(code: code, certFingerprint: fp,
                                      serverNonce: hello.serverNonce, clientNonce: clientNonce)
            self.sendEnvelope(Envelope(type: .pairRequest,
                                       payload: PairRequestPayload(deviceId: self.deviceId,
                                                                   deviceName: self.deviceName,
                                                                   clientNonce: clientNonce, proof: proof,
                                                                   appVersion: self.appVersion)))
        }
    }

    /// 요청을 보내고 응답(replyTo가 같은 메시지)을 기다립니다.
    public func request<P: Codable & Sendable, R: Codable & Sendable>(
        _ type: MessageType, _ payload: P, expecting: R.Type, timeout: TimeInterval? = nil
    ) async throws -> Envelope<R> {
        let envelope = Envelope(type: type, payload: payload)
        let data: Data = try await withCheckedThrowingContinuation { continuation in
            queue.async {
                guard self.connection?.state == .ready, !self.finished else {
                    continuation.resume(throwing: ClientError.notConnected)
                    return
                }
                self.pending[envelope.id] = continuation
                self.sendEnvelope(envelope)
                self.queue.asyncAfter(deadline: .now() + (timeout ?? self.options.requestTimeout)) {
                    if let c = self.pending.removeValue(forKey: envelope.id) {
                        c.resume(throwing: ClientError.timeout)
                    }
                }
            }
        }
        let header = try MessageCoder.header(of: data)
        if header.type == .error {
            let err = try? MessageCoder.decode(ErrorPayload.self, from: data).payload
            throw ClientError.server(err?.code ?? .invalid, err?.message)
        }
        do {
            return try MessageCoder.decode(R.self, from: data)
        } catch {
            throw ClientError.decoding
        }
    }

    public func send<P: Codable & Sendable>(_ type: MessageType, _ payload: P) {
        queue.async { self.sendEnvelope(Envelope(type: type, payload: payload)) }
    }

    public func sendBinary(_ data: Data) {
        queue.async {
            guard let connection = self.connection, !self.finished else { return }
            Transport.sendBinary(data, on: connection)
        }
    }

    // MARK: 내부(client 큐)

    private func sendEnvelope<P>(_ envelope: Envelope<P>) {
        guard let connection, !finished, let data = try? MessageCoder.encode(envelope) else { return }
        Transport.sendText(data, on: connection)
    }

    private func receive() {
        guard let connection else { return }
        Transport.receiveLoop(on: connection, handler: { [weak self] incoming in
            guard let self else { return }
            self.queue.async { self.handle(incoming) }
        }, onError: { [weak self] error in
            guard let self else { return }
            self.queue.async { self.finish(.network(error.map { "\($0)" } ?? "연결 종료")) }
        })
    }

    private func handle(_ incoming: Transport.Incoming) {
        switch incoming {
        case .close:
            finish(.network("서버가 연결을 닫음"))
        case .binary(let data):
            eventHandler(.binary(data))
        case .text(let data):
            guard let header = try? MessageCoder.header(of: data) else { return }
            if let replyTo = header.replyTo, let continuation = pending.removeValue(forKey: replyTo) {
                continuation.resume(returning: data)
                // 인증 관련 응답은 이벤트로도 알립니다.
                if ![.authOk, .authFail, .pairAccept, .pairReject].contains(header.type) { return }
            }
            switch header.type {
            case .hello:
                guard let payload = try? MessageCoder.decode(HelloPayload.self, from: data).payload else { return }
                hello = payload
                if let credentials, credentials.agentId == payload.agentId {
                    sendEnvelope(Envelope(type: .auth, payload: AuthPayload(deviceId: deviceId, token: credentials.token,
                                                                                appVersion: appVersion)))
                } else {
                    eventHandler(.pairingRequired(payload, fingerprint: seenFingerprint ?? Data()))
                }
            case .pairAccept:
                guard let payload = try? MessageCoder.decode(PairAcceptPayload.self, from: data).payload,
                      let hello, let fp = seenFingerprint else { return }
                let creds = ClientCredentials(agentId: hello.agentId, agentName: hello.name,
                                              fingerprint: fp, token: payload.token)
                credentials = creds
                eventHandler(.paired(creds))
            case .pairReject:
                guard let payload = try? MessageCoder.decode(PairRejectPayload.self, from: data).payload else { return }
                eventHandler(.pairRejected(payload.code, remaining: payload.remainingAttempts))
            case .authOk:
                guard let payload = try? MessageCoder.decode(AuthOkPayload.self, from: data).payload else { return }
                eventHandler(.authenticated(payload))
            case .authFail:
                guard let payload = try? MessageCoder.decode(AuthFailPayload.self, from: data).payload else { return }
                credentials = nil
                eventHandler(.authFailed(payload.reason))
                finish(nil)
            default:
                eventHandler(.notification(header, data))
            }
        }
    }

    private func startPing() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + options.pingInterval, repeating: options.pingInterval)
        timer.setEventHandler { [weak self] in
            guard let self, let connection = self.connection else { return }
            if Date().timeIntervalSince(self.lastPong) > self.options.pingTimeout {
                self.finish(.pingTimeout)
                return
            }
            Transport.sendPing(on: connection, queue: self.queue) { [weak self] error in
                if error == nil { self?.lastPong = Date() }
            }
        }
        timer.resume()
        pingTimer = timer
    }

    /// reason이 nil이면 이벤트를 따로 보내지 않습니다(auth.fail을 이미 보낸 경우).
    private func finish(_ reason: DisconnectReason?) {
        guard !finished else { return }
        finished = true
        pingTimer?.cancel()
        pingTimer = nil
        connection?.stateUpdateHandler = nil
        connection?.cancel()
        connection = nil
        for (_, c) in pending { c.resume(throwing: ClientError.notConnected) }
        pending.removeAll()
        if let reason { eventHandler(.disconnected(reason)) }
    }
}
