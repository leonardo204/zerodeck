import Foundation
import Testing
@testable import ZeroDeckKit

@Suite("페어링 번호 상태와 신뢰 목록")
struct PairingStateTests {
    @Test("3분 뒤 만료")
    func expiry() {
        var s = PairingCodeState()
        let now = Date()
        s.issue(now: now, code: "123456")
        #expect(s.activeCode(now: now.addingTimeInterval(179)) == "123456")
        #expect(s.activeCode(now: now.addingTimeInterval(181)) == nil)
        #expect(s.check(now: now.addingTimeInterval(200)) { _ in true } == .noActiveCode)
    }

    @Test("성공하면 번호 소멸, 5회 실패 시 재발급")
    func checkOutcomes() {
        var s = PairingCodeState()
        s.issue(code: "123456")
        for remaining in [4, 3, 2, 1] {
            #expect(s.check { _ in false } == .rejected(remaining: remaining))
        }
        guard case .locked(let next) = s.check(verify: { _ in false }) else { Issue.record("잠금 안 됨"); return }
        #expect(s.activeCode() == next)
        #expect(s.failures == 0)
        #expect(s.check { $0 == next } == .accepted)
        #expect(s.activeCode() == nil)
    }

    @Test("신뢰 목록: 해제, 인증서 재생성 사유, 파일 권한")
    func trustStore() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("zd-trust-\(UUID().uuidString).json")
        let store = TrustStore(fileURL: url)
        let token = Pairing.randomBase64()
        store.add(TrustedDevice(id: "a", name: "A", tokenHash: Pairing.tokenHash(token)))
        store.add(TrustedDevice(id: "b", name: "B", tokenHash: Pairing.tokenHash("tb")))
        #expect(store.verify(deviceId: "a", token: token) == .ok(store.devices.first { $0.id == "a" }!))
        #expect(store.verify(deviceId: "a", token: "wrong") == .fail(.unknownDevice))
        store.revoke(deviceId: "a")
        #expect(store.verify(deviceId: "a", token: token) == .fail(.revoked))
        store.resetForNewIdentity()
        #expect(store.verify(deviceId: "b", token: "tb") == .fail(.identityReset))
        #expect(store.verify(deviceId: "zzz", token: "x") == .fail(.unknownDevice))

        let reloaded = TrustStore(fileURL: url)
        #expect(reloaded.devices.isEmpty)
        #expect(reloaded.verify(deviceId: "a", token: token) == .fail(.revoked))
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        #expect((attrs[.posixPermissions] as? Int) == 0o600)
        // 다시 페어링하면 해제 기록이 지워짐
        reloaded.add(TrustedDevice(id: "a", name: "A", tokenHash: Pairing.tokenHash("new")))
        #expect(reloaded.verify(deviceId: "a", token: "new") != .fail(.revoked))
    }
}
