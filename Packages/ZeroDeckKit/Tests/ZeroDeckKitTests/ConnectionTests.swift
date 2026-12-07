#if os(macOS)
import Foundation
import Network
import Testing
@testable import ZeroDeckKit

/// 이벤트를 순서대로 받아 조건에 맞는 것을 기다립니다.
final class EventProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [ClientEvent] = []

    func record(_ e: ClientEvent) { lock.withLock { events.append(e) } }

    func wait(timeout: TimeInterval = 8, _ match: @escaping (ClientEvent) -> Bool) async -> ClientEvent? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let found = lock.withLock({ events.first(where: match) }) {
                lock.withLock { if let i = events.firstIndex(where: match) { events.remove(at: i) } }
                return found
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return nil
    }
}

struct TestServer {
    let server: DeckServer
    let identityDir: URL
    let port: UInt16

    static func start(identityDir: URL? = nil, trust: TrustStore = TrustStore(fileURL: nil),
                      port: UInt16 = 0) async throws -> TestServer {
        let dir = identityDir ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("zd-test-\(UUID().uuidString)", isDirectory: true)
        let identity = try ServerIdentityStore.loadOrCreate(directory: dir, commonName: "zerodeck-test")
        let server = DeckServer(configuration: .init(agentId: "agent-1", name: "테스트 맥", port: port, advertise: false),
                                identity: identity.identity, certificateDER: identity.certificateDER,
                                trustStore: trust)
        server.authOkProvider = { AuthOkPayload(configVersion: 7, frontApp: FrontApp(bundleId: "com.apple.Safari", name: "Safari")) }
        server.requestHandler = { request in
            switch request.header.type {
            case .configGet:
                request.reply(.configFull, DefaultConfig.make())
            default:
                request.replyError(.invalid, "테스트 서버")
            }
        }
        try server.start()
        var bound: UInt16?
        for _ in 0..<100 {
            if let p = server.port, p != 0 { bound = p; break }
            try await Task.sleep(for: .milliseconds(20))
        }
        return TestServer(server: server, identityDir: dir, port: try #require(bound))
    }

    func client(_ probe: EventProbe, credentials: ClientCredentials? = nil, deviceId: String = "ipad-1",
                expectedFingerprint: Data? = nil) -> DeckClient {
        DeckClient(endpoint: .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!),
                   deviceId: deviceId, deviceName: "테스트 아이패드", credentials: credentials,
                   expectedFingerprint: expectedFingerprint,
                   options: .init(pingInterval: 0.5, pingTimeout: 3, requestTimeout: 3)) { probe.record($0) }
    }
}

@Suite("연결 통합(TLS WebSocket, 127.0.0.1)", .serialized)
struct ConnectionTests {
    @Test("서버 인증서 생성과 메모리 불러오기, 재실행 시 지문 유지")
    func identityPersistence() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("zd-id-\(UUID().uuidString)")
        let a = try ServerIdentityStore.loadOrCreate(directory: dir, commonName: "zerodeck-test")
        let b = try ServerIdentityStore.loadOrCreate(directory: dir, commonName: "zerodeck-test")
        #expect(a.fingerprint == b.fingerprint)
        #expect(a.fingerprint.count == 32)
        let attrs = try FileManager.default.attributesOfItem(atPath: dir.appendingPathComponent("identity.p12").path)
        #expect((attrs[.posixPermissions] as? Int) == 0o600)
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("key.pem").path))
        let dirAttrs = try FileManager.default.attributesOfItem(atPath: dir.path)
        #expect((dirAttrs[.posixPermissions] as? Int) == 0o700)
        let c = try ServerIdentityStore.recreate(directory: dir, commonName: "zerodeck-test")
        #expect(c.fingerprint != a.fingerprint)
    }

    @Test("페어링 성공 후 인증, 요청과 응답, 재연결 시 번호 없이 인증")
    func pairAuthRequestReconnect() async throws {
        let ts = try await TestServer.start()
        defer { ts.server.stop() }
        let code = ts.server.issuePairingCode()
        let probe = EventProbe()
        let client = ts.client(probe)
        client.start()

        let required = await probe.wait { if case .pairingRequired = $0 { true } else { false } }
        guard case .pairingRequired(let hello, let fp)? = required else { Issue.record("hello 없음"); return }
        #expect(hello.name == "테스트 맥")
        #expect(fp == ts.server.certificateFingerprint)

        // 인증 전 요청은 거절
        await #expect(throws: ClientError.server(.unauthorized, nil)) {
            _ = try await client.request(.configGet, EmptyPayload(), expecting: DeckConfig.self)
        }

        client.pair(code: code)
        let paired = await probe.wait { if case .paired = $0 { true } else { false } }
        guard case .paired(let creds)? = paired else { Issue.record("페어링 실패"); return }
        #expect(creds.fingerprint == ts.server.certificateFingerprint)
        let authed = await probe.wait { if case .authenticated = $0 { true } else { false } }
        guard case .authenticated(let ok)? = authed else { Issue.record("인증 실패"); return }
        #expect(ok.configVersion == 7)
        #expect(ts.server.trustStore.devices.map(\.id) == ["ipad-1"])

        let config = try await client.request(.configGet, EmptyPayload(), expecting: DeckConfig.self)
        #expect(config.type == .configFull)
        #expect(config.payload.profiles.first?.pages.count == 6)

        // 이미 쓴 번호는 다시 쓸 수 없음
        client.stop()
        try await Task.sleep(for: .milliseconds(200))

        let probe2 = EventProbe()
        let again = ts.client(probe2, credentials: creds)
        again.start()
        let reauth = await probe2.wait { if case .authenticated = $0 { true } else { false } }
        #expect(reauth != nil)
        let noPairing = await probe2.wait(timeout: 0.3) { if case .pairingRequired = $0 { true } else { false } }
        #expect(noPairing == nil)
        again.stop()
    }

    @Test("잘못된 번호: 남은 횟수 감소, 5회 실패 시 번호 재발급")
    func wrongCodeLocks() async throws {
        let ts = try await TestServer.start()
        defer { ts.server.stop() }
        let codes = CodeRecorder()
        ts.server.onPairingCodeChange = { code, _ in codes.add(code) }
        let first = ts.server.issuePairingCode()
        let probe = EventProbe()
        let client = ts.client(probe)
        client.start()
        _ = await probe.wait { if case .pairingRequired = $0 { true } else { false } }

        let wrong = first == "000000" ? "111111" : "000000"
        for expected in [4, 3, 2, 1] {
            client.pair(code: wrong)
            let r = await probe.wait { if case .pairRejected = $0 { true } else { false } }
            guard case .pairRejected(let code, let remaining)? = r else { Issue.record("거절 없음"); return }
            #expect(code == .pairCode)
            #expect(remaining == expected)
        }
        client.pair(code: wrong)
        let locked = await probe.wait { if case .pairRejected(.pairLocked, _) = $0 { true } else { false } }
        #expect(locked != nil)
        let latest = try #require(codes.last)
        #expect(latest != first)

        // 예전 번호는 더 이상 통하지 않고 새 번호는 통함
        client.pair(code: first)
        let stale = await probe.wait { if case .pairRejected = $0 { true } else { false } }
        #expect(stale != nil || first == latest)
        client.pair(code: latest)
        let paired = await probe.wait { if case .paired = $0 { true } else { false } }
        #expect(paired != nil)
        client.stop()
    }

    @Test("번호를 발급하지 않았으면 페어링 거절")
    func noActiveCode() async throws {
        let ts = try await TestServer.start()
        defer { ts.server.stop() }
        let probe = EventProbe()
        let client = ts.client(probe)
        client.start()
        _ = await probe.wait { if case .pairingRequired = $0 { true } else { false } }
        client.pair(code: "123456")
        let r = await probe.wait { if case .pairRejected(_, 0) = $0 { true } else { false } }
        #expect(r != nil)
        client.stop()
    }

    @Test("페어링 해제: 연결 중인 기기에 auth.fail(revoked), 재연결도 거절, 재연결 시도 안 함")
    func revoke() async throws {
        let ts = try await TestServer.start()
        defer { ts.server.stop() }
        let code = ts.server.issuePairingCode()
        let probe = EventProbe()
        let client = ts.client(probe)
        client.start()
        _ = await probe.wait { if case .pairingRequired = $0 { true } else { false } }
        client.pair(code: code)
        guard case .paired(let creds)? = await probe.wait({ if case .paired = $0 { true } else { false } }) else {
            Issue.record("페어링 실패"); return
        }
        _ = await probe.wait { if case .authenticated = $0 { true } else { false } }

        ts.server.revoke(deviceId: "ipad-1")
        let failed = await probe.wait { if case .authFailed(.revoked) = $0 { true } else { false } }
        #expect(failed != nil)
        // auth.fail 뒤에는 disconnected 이벤트를 따로 보내지 않음(재연결 정책이 동작하지 않게)
        let disc = await probe.wait(timeout: 0.5) { if case .disconnected = $0 { true } else { false } }
        #expect(disc == nil)

        let probe2 = EventProbe()
        let again = ts.client(probe2, credentials: creds)
        again.start()
        let failed2 = await probe2.wait { if case .authFailed(.revoked) = $0 { true } else { false } }
        #expect(failed2 != nil)
    }

    @Test("모르는 기기 토큰은 auth.fail(unknown_device)")
    func unknownDevice() async throws {
        let ts = try await TestServer.start()
        defer { ts.server.stop() }
        let probe = EventProbe()
        let fake = ClientCredentials(agentId: "agent-1", agentName: "x",
                                     fingerprint: ts.server.certificateFingerprint, token: "bogus")
        let client = ts.client(probe, credentials: fake, deviceId: "stranger")
        client.start()
        let failed = await probe.wait { if case .authFailed(.unknownDevice) = $0 { true } else { false } }
        #expect(failed != nil)
    }

    @Test("QR 페어링: 링크의 지문과 같은 인증서면 번호로 바로 페어링")
    func qrPairing() async throws {
        let ts = try await TestServer.start()
        defer { ts.server.stop() }
        let code = ts.server.issuePairingCode()
        let link = PairingLink(name: "테스트 맥", hosts: ["127.0.0.1"], port: ts.port, code: code,
                               fingerprint: try #require(ts.server.certificateFingerprint))
        let parsed = try PairingLink.parse(link.url.absoluteString)
        let probe = EventProbe()
        let client = ts.client(probe, expectedFingerprint: parsed.fingerprint)
        client.start()
        guard case .pairingRequired? = await probe.wait({ if case .pairingRequired = $0 { true } else { false } }) else {
            Issue.record("hello 없음"); return
        }
        client.pair(code: parsed.code)
        let authed = await probe.wait { if case .authenticated = $0 { true } else { false } }
        #expect(authed != nil)
        client.stop()
    }

    @Test("QR 페어링: 링크의 지문과 다른 인증서면 번호를 보내기 전에 거절")
    func qrPairingWrongFingerprint() async throws {
        let ts = try await TestServer.start()
        defer { ts.server.stop() }
        _ = ts.server.issuePairingCode()
        let probe = EventProbe()
        let client = ts.client(probe, expectedFingerprint: Data(repeating: 0xAB, count: 32))
        client.start()
        let r = await probe.wait { if case .disconnected = $0 { true } else { false } }
        guard case .disconnected(let reason)? = r else { Issue.record("끊김 없음"); return }
        #expect(reason == .certificateMismatch)
        let hello = await probe.wait(timeout: 0.3) { if case .pairingRequired = $0 { true } else { false } }
        #expect(hello == nil)
        #expect(ts.server.trustStore.devices.isEmpty)
    }

    @Test("인증서가 바뀌면 연결 거절(certificateMismatch), 재연결 대상 아님")
    func certificateMismatch() async throws {
        let ts = try await TestServer.start()
        let code = ts.server.issuePairingCode()
        let probe = EventProbe()
        let client = ts.client(probe)
        client.start()
        _ = await probe.wait { if case .pairingRequired = $0 { true } else { false } }
        client.pair(code: code)
        guard case .paired(let creds)? = await probe.wait({ if case .paired = $0 { true } else { false } }) else {
            Issue.record("페어링 실패"); return
        }
        client.stop()
        ts.server.stop()

        // 같은 신뢰 목록, 다른 인증서로 서버 재시작
        _ = try ServerIdentityStore.recreate(directory: ts.identityDir, commonName: "zerodeck-test")
        let ts2 = try await TestServer.start(identityDir: ts.identityDir, trust: ts.server.trustStore)
        defer { ts2.server.stop() }
        let probe2 = EventProbe()
        let pinnedClient = ts2.client(probe2, credentials: creds)
        pinnedClient.start()
        let r = await probe2.wait { if case .disconnected = $0 { true } else { false } }
        guard case .disconnected(let reason)? = r else { Issue.record("끊김 없음"); return }
        #expect(reason == .certificateMismatch)
        #expect(!reason.shouldReconnect)
    }

    @Test("연결 확인 신호(ping)로 연결 유지, 서버 종료 시 network 끊김")
    func pingKeepsAlive() async throws {
        let ts = try await TestServer.start()
        let code = ts.server.issuePairingCode()
        let probe = EventProbe()
        let client = ts.client(probe)
        client.start()
        _ = await probe.wait { if case .pairingRequired = $0 { true } else { false } }
        client.pair(code: code)
        _ = await probe.wait { if case .authenticated = $0 { true } else { false } }
        // ping 간격 0.5초, 제한 3초. 4초 동안 끊기지 않아야 함
        let early = await probe.wait(timeout: 4) { if case .disconnected = $0 { true } else { false } }
        #expect(early == nil)
        ts.server.stop()
        let r = await probe.wait { if case .disconnected = $0 { true } else { false } }
        guard case .disconnected(let reason)? = r else { Issue.record("끊김 없음"); return }
        #expect(reason.shouldReconnect)
    }

    @Test("알림 전송(broadcast)은 인증된 기기만 받음")
    func broadcast() async throws {
        let ts = try await TestServer.start()
        defer { ts.server.stop() }
        let code = ts.server.issuePairingCode()
        let authedProbe = EventProbe(), anonProbe = EventProbe()
        let authed = ts.client(authedProbe)
        let anon = ts.client(anonProbe, deviceId: "anon")
        authed.start(); anon.start()
        _ = await authedProbe.wait { if case .pairingRequired = $0 { true } else { false } }
        _ = await anonProbe.wait { if case .pairingRequired = $0 { true } else { false } }
        authed.pair(code: code)
        _ = await authedProbe.wait { if case .authenticated = $0 { true } else { false } }
        ts.server.broadcast(.stateFrontApp, FrontApp(bundleId: "com.apple.Music", name: "Music"))
        let got = await authedProbe.wait {
            if case .notification(let h, _) = $0, h.type == .stateFrontApp { true } else { false }
        }
        #expect(got != nil)
        let leaked = await anonProbe.wait(timeout: 0.5) {
            if case .notification(let h, _) = $0, h.type == .stateFrontApp { true } else { false }
        }
        #expect(leaked == nil)
        authed.stop(); anon.stop()
    }
}

final class CodeRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var codes: [String] = []
    func add(_ c: String?) { if let c { lock.withLock { codes.append(c) } } }
    var last: String? { lock.withLock { codes.last } }
}
#endif
