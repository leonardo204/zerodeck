import CryptoKit
import Foundation

/// 페어링 증명 값과 토큰 처리(설계서 3절)
public enum Pairing {
    /// proof = HMAC-SHA256(key: 번호, data: 인증서 지문(32바이트) || serverNonce || clientNonce)
    public static func proof(code: String, certFingerprint: Data, serverNonce: String, clientNonce: String) -> String {
        let key = SymmetricKey(data: Data(code.utf8))
        var message = Data()
        message.append(certFingerprint)
        message.append(Data(serverNonce.utf8))
        message.append(Data(clientNonce.utf8))
        let mac = HMAC<SHA256>.authenticationCode(for: message, using: key)
        return Data(mac).base64EncodedString()
    }

    /// 상수 시간 비교로 증명 값을 검증합니다.
    public static func verify(proof: String, code: String, certFingerprint: Data,
                              serverNonce: String, clientNonce: String) -> Bool {
        guard let given = Data(base64Encoded: proof) else { return false }
        let key = SymmetricKey(data: Data(code.utf8))
        var message = Data()
        message.append(certFingerprint)
        message.append(Data(serverNonce.utf8))
        message.append(Data(clientNonce.utf8))
        return HMAC<SHA256>.isValidAuthenticationCode(given, authenticating: message, using: key)
    }

    /// 6자리 페어링 번호
    public static func makeCode<G: RandomNumberGenerator>(using generator: inout G) -> String {
        String(format: "%06d", Int.random(in: 0...999_999, using: &generator))
    }

    public static func makeCode() -> String {
        var g = SystemRandomNumberGenerator()
        return makeCode(using: &g)
    }

    /// 무작위 바이트를 Base64로(난수, 토큰용)
    public static func randomBase64(byteCount: Int = 32) -> String {
        var g = SystemRandomNumberGenerator()
        let bytes = (0..<byteCount).map { _ in UInt8.random(in: .min ... .max, using: &g) }
        return Data(bytes).base64EncodedString()
    }

    /// 맥은 토큰 원문이 아니라 해시만 저장합니다.
    public static func tokenHash(_ token: String) -> String {
        Hex.encode(Data(SHA256.hash(data: Data(token.utf8))))
    }

    public static func tokenMatches(_ token: String, storedHash: String) -> Bool {
        let a = Array(tokenHash(token).utf8), b = Array(storedHash.utf8)
        guard a.count == b.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<a.count { diff |= a[i] ^ b[i] }
        return diff == 0
    }

    /// 인증서 DER의 SHA-256 지문
    public static func fingerprint(ofCertificateDER der: Data) -> Data {
        Data(SHA256.hash(data: der))
    }

    /// 화면에 보여 줄 지문 앞 4자리(대문자 16진수)
    public static func shortFingerprint(_ fingerprint: Data) -> String {
        Hex.encode(fingerprint.prefix(2)).uppercased()
    }
}
