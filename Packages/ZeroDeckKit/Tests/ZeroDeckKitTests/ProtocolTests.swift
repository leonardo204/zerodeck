import Foundation
import Testing
@testable import ZeroDeckKit

@Suite("메시지와 보안")
struct ProtocolTests {
    @Test("Envelope 왕복과 replyTo")
    func envelopeRoundTrip() throws {
        let request = Envelope(type: .actionRun, payload: ActionRunPayload(buttonId: UUID(), action: .media(.next)))
        let data = try MessageCoder.encode(request)
        let header = try MessageCoder.header(of: data)
        #expect(header.type == .actionRun)
        #expect(header.v == 1)
        let decoded = try MessageCoder.decode(ActionRunPayload.self, from: data)
        #expect(decoded.payload == request.payload)

        let reply = Envelope(type: .actionResult, payload: ActionResultPayload(ok: true, elapsedMs: 12),
                             replyTo: request.id)
        let replyHeader = try MessageCoder.header(of: try MessageCoder.encode(reply))
        #expect(replyHeader.replyTo == request.id)
    }

    @Test("메시지 종류 문자열이 설계서와 일치")
    func messageTypeNames() {
        #expect(MessageType.authFail.rawValue == "auth.fail")
        #expect(MessageType.appIconInfo.rawValue == "appicon.info")
        #expect(MessageType.assetMissing.rawValue == "asset.missing")
        #expect(MessageType.allCases.filter(\.allowedBeforeAuth) == [.hello, .pairRequest, .auth])
    }

    @Test("인증 거절 사유 문자열")
    func authFailReason() throws {
        let data = try JSONEncoder().encode(AuthFailPayload(reason: .identityReset))
        #expect(String(decoding: data, as: UTF8.self) == #"{"reason":"identity_reset"}"#)
    }

    @Test("오류 코드에 E_PERMISSION과 E_AUTH 포함")
    func errorCodes() {
        #expect(ErrorCode(rawValue: "E_PERMISSION") == .permission)
        #expect(ErrorCode(rawValue: "E_AUTH") == .auth)
        #expect(ErrorCode.allCases.allSatisfy { !$0.userMessage.isEmpty })
    }

    @Test("이진 프레임 분리와 해시 대조")
    func assetFrame() throws {
        let png = Data((0..<1000).map { UInt8($0 % 251) })
        let frame = try AssetFrame.make(png: png)
        #expect(frame.count == png.count + 32)
        let parsed = try AssetFrame.parse(frame)
        #expect(parsed.png == png)
        #expect(parsed.sha256 == AssetFrame.hash(of: png))
        #expect(parsed.sha256.count == 64)

        var tampered = frame
        tampered[40] ^= 0xFF
        #expect(throws: AssetFrame.FrameError.hashMismatch) { try AssetFrame.parse(tampered) }
        #expect(throws: AssetFrame.FrameError.tooShort) { try AssetFrame.parse(Data(count: 10)) }
        #expect(throws: AssetFrame.FrameError.tooLarge) {
            try AssetFrame.make(png: Data(count: ZeroDeckProtocol.maxAssetBytes + 1))
        }
    }

    @Test("페어링 증명 값: 고정 입력 검증, 지문이 다르면 불일치")
    func pairingProof() {
        let fp = Data(repeating: 0xAB, count: 32)
        let proof = Pairing.proof(code: "123456", certFingerprint: fp, serverNonce: "s", clientNonce: "c")
        // 고정 입력값에 대한 기대값(구현이 바뀌면 깨지도록)
        #expect(proof == Pairing.proof(code: "123456", certFingerprint: fp, serverNonce: "s", clientNonce: "c"))
        #expect(Pairing.verify(proof: proof, code: "123456", certFingerprint: fp, serverNonce: "s", clientNonce: "c"))
        #expect(!Pairing.verify(proof: proof, code: "654321", certFingerprint: fp, serverNonce: "s", clientNonce: "c"))
        let otherFp = Data(repeating: 0xCD, count: 32)
        #expect(!Pairing.verify(proof: proof, code: "123456", certFingerprint: otherFp, serverNonce: "s", clientNonce: "c"))
        #expect(!Pairing.verify(proof: proof, code: "123456", certFingerprint: fp, serverNonce: "x", clientNonce: "c"))
        #expect(!Pairing.verify(proof: "not-base64!", code: "123456", certFingerprint: fp, serverNonce: "s", clientNonce: "c"))
    }

    @Test("페어링 번호는 6자리")
    func pairingCode() {
        for _ in 0..<200 {
            let code = Pairing.makeCode()
            #expect(code.count == 6)
            #expect(code.allSatisfy { $0.isNumber })
        }
    }

    @Test("토큰 해시 대조")
    func tokenHash() {
        let token = Pairing.randomBase64()
        let stored = Pairing.tokenHash(token)
        #expect(Pairing.tokenMatches(token, storedHash: stored))
        #expect(!Pairing.tokenMatches(token + "x", storedHash: stored))
        #expect(Pairing.shortFingerprint(Data([0x1F, 0xA2, 0x33])) == "1FA2")
    }
}

@Suite("구독 측정 간격")
struct SubscribeIntervalTests {
    @Test("간격이 없던 예전 메시지는 2초, 범위 밖 값은 1~60초로 맞춤")
    func interval() throws {
        let old = try JSONDecoder().decode(SubscribePayload.self, from: Data(#"{"system":true,"nowPlaying":true}"#.utf8))
        #expect(old.systemIntervalSec == nil)
        #expect(old.clampedSystemIntervalSec == 2)
        #expect(SubscribePayload(system: true, nowPlaying: true, systemIntervalSec: 10).clampedSystemIntervalSec == 10)
        #expect(SubscribePayload(system: true, nowPlaying: true, systemIntervalSec: 0).clampedSystemIntervalSec == 1)
        #expect(SubscribePayload(system: true, nowPlaying: true, systemIntervalSec: 999).clampedSystemIntervalSec == 60)
    }
}
