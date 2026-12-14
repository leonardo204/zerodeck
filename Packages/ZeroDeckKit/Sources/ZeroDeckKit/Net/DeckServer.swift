import Foundation
import Network

/// 인증된 기기에서 온 요청. 핸들러는 reply 또는 replyError로 한 번 응답합니다.
public struct ServerRequest: Sendable {
    public let header: EnvelopeHeader
    public let data: Data
    public let deviceId: String
    let session: ServerSession

    public func decode<P: Codable & Sendable>(_ type: P.Type) throws -> P {
        try MessageCoder.decode(type, from: data).payload
    }

    public func reply<P: Codable & Sendable>(_ type: MessageType, _ payload: P) {
        let session = session, id = header.id
        session.server.queue.async { session.send(type, payload, replyTo: id) }
    }

    public func replyError(_ code: ErrorCode, _ message: String? = nil) {
        reply(.error, ErrorPayload(code: code, message: message))
    }

    public func sendBinary(_ data: Data) {
        let session = session
        session.server.queue.async { session.sendBinary(data) }
    }
}

/// 맥 에이전트 서버(설계서 3절). Network.framework의 NWListener로 TLS WebSocket을 엽니다.
public final class DeckServer: @unchecked Sendable {
    public struct Configuration: Sendable {
        public var agentId: String
        public var name: String
        public var port: UInt16
        /// Bonjour 알림 여부(테스트에서는 끔)
        public var advertise: Bool

        public init(agentId: String, name: String, port: UInt16 = ZeroDeckProtocol.defaultPort, advertise: Bool = true) {
            self.agentId = agentId
            self.name = name
            self.port = port
            self.advertise = advertise
        }
    }

    public enum State: Equatable, Sendable {
        case idle
        case listening(port: UInt16)
        case failed(String)
    }

    public let configuration: Configuration
    public let trustStore: TrustStore
    let identity: SecIdentity
    let fingerprint: Data
    let queue = DispatchQueue(label: "zerodeck.server")
    private static let queueKey = DispatchSpecificKey<Bool>()

    /// server 큐 안(요청 처리 콜백 등)에서 불려도 멈추지 않도록, 이미 큐 안이면 바로 실행합니다.
    private func onQueue<T>(_ body: () -> T) -> T {
        DispatchQueue.getSpecific(key: Self.queueKey) == true ? body() : queue.sync(execute: body)
    }

    private var listener: NWListener?
    private var sessions: [ObjectIdentifier: ServerSession] = [:]
    private var pairing = PairingCodeState()

    // 아래 콜백은 start() 전에 설정합니다. 모두 server 큐에서 호출됩니다.
    public var onStateChange: (@Sendable (State) -> Void)?
    public var onPairingCodeChange: (@Sendable (String?, Date?) -> Void)?
    public var onSessionsChange: (@Sendable ([String]) -> Void)?
    public var onDevicePaired: (@Sendable (TrustedDevice) -> Void)?
    /// auth.ok에 담을 현재 상태
    public var authOkProvider: (@Sendable () -> AuthOkPayload)?
    /// 인증 후 요청 처리
    public var requestHandler: (@Sendable (ServerRequest) -> Void)?
    public var binaryHandler: (@Sendable (String, Data, ServerRequestContext) -> Void)?
    /// 연결 기록(기기 연결, 끊김, 페어링 결과). 번호, 토큰 같은 비밀 값은 담지 않습니다.
    public var onLog: (@Sendable (String) -> Void)?

    public init(configuration: Configuration, identity: SecIdentity, certificateDER: Data, trustStore: TrustStore) {
        self.configuration = configuration
        self.identity = identity
        self.fingerprint = Pairing.fingerprint(ofCertificateDER: certificateDER)
        self.trustStore = trustStore
        queue.setSpecific(key: Self.queueKey, value: true)
    }

    public var certificateFingerprint: Data { fingerprint }

    public func start() throws {
        let tls = Transport.tlsOptions()
        guard let secIdentity = sec_identity_create(identity) else {
            throw NSError(domain: "zerodeck", code: 1, userInfo: [NSLocalizedDescriptionKey: "서버 인증서를 불러오지 못했습니다."])
        }
        sec_protocol_options_set_local_identity(tls.securityProtocolOptions, secIdentity)
        let params = Transport.parameters(tls: tls)
        params.allowLocalEndpointReuse = true

        let listener: NWListener
        if configuration.port == 0 {
            listener = try NWListener(using: params)
        } else {
            do {
                listener = try NWListener(using: params, on: NWEndpoint.Port(rawValue: configuration.port)!)
            } catch {
                // 기본 포트를 쓸 수 없으면 빈 포트를 씁니다.
                listener = try NWListener(using: params)
            }
        }
        if configuration.advertise {
            // 아이패드가 IP 주소가 바뀐 맥을 다시 찾을 때 에이전트 ID로 고릅니다(AgentMatcher).
            let txt = NWTXTRecord(AgentTXT(agentId: configuration.agentId, name: configuration.name).dictionary)
            listener.service = NWListener.Service(name: configuration.name, type: ZeroDeckProtocol.bonjourType,
                                                  domain: nil, txtRecord: txt)
        }
        listener.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.onStateChange?(.listening(port: listener.port?.rawValue ?? 0))
            case .failed(let error):
                self.onStateChange?(.failed("\(error)"))
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        self.listener = listener
        listener.start(queue: queue)
    }

    public func stop() {
        onQueue {
            listener?.cancel()
            listener = nil
            for session in sessions.values { session.close() }
            sessions.removeAll()
        }
    }

    /// 대기 중 포트(테스트용)
    public var port: UInt16? {
        onQueue { listener?.port?.rawValue }
    }

    // MARK: 페어링 번호

    /// code는 테스트에서 고정 번호를 쓸 때만 지정합니다.
    @discardableResult
    public func issuePairingCode(_ fixed: String? = nil) -> String {
        onQueue {
            let code = fixed.map { pairing.issue(code: $0) } ?? pairing.issue()
            onPairingCodeChange?(code, pairing.expiresAt)
            return code
        }
    }

    /// 지금 유효한 페어링 번호와 만료 시각(네트워크가 바뀌어 QR을 다시 만들 때)
    public var activePairingCode: (code: String, expiresAt: Date)? {
        onQueue {
            guard let code = pairing.activeCode(), let expiresAt = pairing.expiresAt else { return nil }
            return (code, expiresAt)
        }
    }

    public func cancelPairingCode() {
        onQueue {
            pairing.cancel()
            onPairingCodeChange?(nil, nil)
        }
    }

    // MARK: 기기 관리

    /// 페어링 해제: 해당 기기 연결에 auth.fail을 보내고 끊습니다.
    public func revoke(deviceId: String) {
        trustStore.revoke(deviceId: deviceId)
        queue.async {
            for session in self.sessions.values where session.deviceId == deviceId {
                session.send(.authFail, AuthFailPayload(reason: .revoked))
                session.close(after: 0.2)
            }
        }
    }

    /// 인증된 모든 기기에 알림
    public func broadcast<P: Codable & Sendable>(_ type: MessageType, _ payload: P) {
        queue.async {
            for session in self.sessions.values where session.deviceId != nil {
                session.send(type, payload)
            }
        }
    }

    /// 지정한 기기에만 알림(실시간 표시처럼 받겠다고 한 아이패드에만 보낼 때)
    public func send<P: Codable & Sendable>(_ type: MessageType, _ payload: P, toDevices ids: Set<String>) {
        guard !ids.isEmpty else { return }
        queue.async {
            for session in self.sessions.values {
                if let id = session.deviceId, ids.contains(id) { session.send(type, payload) }
            }
        }
    }

    public var connectedDeviceIds: [String] {
        onQueue { sessions.values.compactMap(\.deviceId) }
    }

    /// 연결된 기기의 아이패드 앱 버전(기기 ID → 버전). 버전을 보내지 않는 예전 앱(1.0.15 이하)은 빠집니다.
    public var connectedDeviceAppVersions: [String: String] {
        onQueue {
            var result: [String: String] = [:]
            for session in sessions.values {
                if let id = session.deviceId, let v = session.appVersion { result[id] = v }
            }
            return result
        }
    }

    // MARK: 내부

    private func accept(_ connection: NWConnection) {
        let session = ServerSession(connection: connection, server: self)
        sessions[ObjectIdentifier(session)] = session
        session.start()
    }

    func sessionClosed(_ session: ServerSession) {
        let hadDevice = session.deviceId != nil
        sessions[ObjectIdentifier(session)] = nil
        if hadDevice {
            onLog?("기기 연결 끊김: \(session.deviceName ?? "이름 없음")")
            notifySessions()
        }
    }

    func notifySessions() {
        onSessionsChange?(sessions.values.compactMap(\.deviceId))
    }

    /// server 큐에서 호출
    func handlePairRequest(_ request: PairRequestPayload, session: ServerSession, replyTo: String) {
        let outcome = pairing.check { code in
            Pairing.verify(proof: request.proof, code: code, certFingerprint: fingerprint,
                           serverNonce: session.serverNonce, clientNonce: request.clientNonce)
        }
        switch outcome {
        case .accepted:
            let token = Pairing.randomBase64()
            let device = TrustedDevice(id: request.deviceId, name: request.deviceName,
                                       tokenHash: Pairing.tokenHash(token))
            trustStore.add(device)
            session.deviceId = device.id
            session.deviceName = device.name
            session.appVersion = request.appVersion
            onLog?("페어링 수락: \(device.name)")
            session.send(.pairAccept, PairAcceptPayload(token: token), replyTo: replyTo)
            onPairingCodeChange?(nil, nil)
            onDevicePaired?(device)
            notifySessions()
            sendAuthOk(to: session, replyTo: nil)
        case .rejected(let remaining):
            onLog?("페어링 거절: \(request.deviceName)(번호 불일치, \(remaining)회 남음)")
            session.send(.pairReject, PairRejectPayload(code: .pairCode, remainingAttempts: remaining), replyTo: replyTo)
        case .locked(let newCode):
            onLog?("페어링 거절: \(request.deviceName)(5회 실패, 새 번호 발급)")
            session.send(.pairReject, PairRejectPayload(code: .pairLocked, remainingAttempts: pairing.maxFailures),
                         replyTo: replyTo)
            onPairingCodeChange?(newCode, pairing.expiresAt)
        case .noActiveCode:
            onLog?("페어링 거절: \(request.deviceName)(발급된 번호 없음)")
            session.send(.pairReject, PairRejectPayload(code: .pairCode, remainingAttempts: 0), replyTo: replyTo)
        }
    }

    func handleAuth(_ request: AuthPayload, session: ServerSession, replyTo: String) {
        switch trustStore.verify(deviceId: request.deviceId, token: request.token) {
        case .ok(let device):
            session.deviceId = device.id
            session.deviceName = device.name
            session.appVersion = request.appVersion
            onLog?("기기 연결: \(device.name)")
            notifySessions()
            sendAuthOk(to: session, replyTo: replyTo)
        case .fail(let reason):
            onLog?("기기 인증 거절: \(reason.rawValue)")
            session.send(.authFail, AuthFailPayload(reason: reason), replyTo: replyTo)
            session.close(after: 0.2)
        }
    }

    private func sendAuthOk(to session: ServerSession, replyTo: String?) {
        let payload = authOkProvider?() ?? AuthOkPayload(configVersion: 0, frontApp: nil)
        session.send(.authOk, payload, replyTo: replyTo)
    }
}

public struct ServerRequestContext: Sendable {
    public let deviceId: String
    let session: ServerSession

    public func send<P: Codable & Sendable>(_ type: MessageType, _ payload: P, replyTo: String? = nil) {
        let session = session
        session.server.queue.async { session.send(type, payload, replyTo: replyTo) }
    }

    public func sendBinary(_ data: Data) {
        let session = session
        session.server.queue.async { session.sendBinary(data) }
    }
}

/// 연결 하나. 상태는 server 큐에서만 바꿉니다.
final class ServerSession: @unchecked Sendable {
    let connection: NWConnection
    unowned let server: DeckServer
    let serverNonce = Pairing.randomBase64(byteCount: 16)
    var deviceId: String?
    /// 기기 이름(연결 기록용)
    var deviceName: String?
    /// 아이패드 앱 버전(1.0.16부터 보냄)
    var appVersion: String?
    private var closed = false

    init(connection: NWConnection, server: DeckServer) {
        self.connection = connection
        self.server = server
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.send(.hello, HelloPayload(agentId: self.server.configuration.agentId,
                                               name: self.server.configuration.name,
                                               serverNonce: self.serverNonce))
                self.receive()
            case .failed, .cancelled:
                self.finish()
            default:
                break
            }
        }
        connection.start(queue: server.queue)
    }

    private func receive() {
        Transport.receiveLoop(on: connection, handler: { [weak self] incoming in
            guard let self else { return }
            self.server.queue.async { self.handle(incoming) }
        }, onError: { [weak self] _ in
            guard let self else { return }
            self.server.queue.async { self.close() }
        })
    }

    private func handle(_ incoming: Transport.Incoming) {
        switch incoming {
        case .close:
            close()
        case .binary(let data):
            guard let deviceId else { return }
            server.binaryHandler?(deviceId, data, ServerRequestContext(deviceId: deviceId, session: self))
        case .text(let data):
            guard let header = try? MessageCoder.header(of: data), header.v == ZeroDeckProtocol.version else {
                send(.error, ErrorPayload(code: .invalid, message: "메시지 형식 오류"))
                return
            }
            if deviceId == nil {
                switch header.type {
                case .pairRequest:
                    if let req = try? MessageCoder.decode(PairRequestPayload.self, from: data).payload {
                        server.handlePairRequest(req, session: self, replyTo: header.id)
                    }
                case .auth:
                    if let req = try? MessageCoder.decode(AuthPayload.self, from: data).payload {
                        server.handleAuth(req, session: self, replyTo: header.id)
                    }
                default:
                    send(.error, ErrorPayload(code: .unauthorized), replyTo: header.id)
                }
                return
            }
            guard let handler = server.requestHandler, let deviceId else {
                send(.error, ErrorPayload(code: .invalid, message: "처리할 수 없는 요청"), replyTo: header.id)
                return
            }
            handler(ServerRequest(header: header, data: data, deviceId: deviceId, session: self))
        }
    }

    func send<P: Codable & Sendable>(_ type: MessageType, _ payload: P, replyTo: String? = nil) {
        guard !closed, let data = Transport.encodeReply(type, payload, replyTo: replyTo) else { return }
        Transport.sendText(data, on: connection)
    }

    func sendBinary(_ data: Data) {
        guard !closed else { return }
        Transport.sendBinary(data, on: connection)
    }

    func close(after delay: TimeInterval = 0) {
        if delay > 0 {
            server.queue.asyncAfter(deadline: .now() + delay) { [weak self] in self?.close() }
            return
        }
        guard !closed else { return }
        closed = true
        connection.cancel()
        finish()
    }

    private func finish() {
        closed = true
        server.sessionClosed(self)
    }
}
