import CryptoKit
import Foundation

/// 이진 프레임: 해시 32바이트 + PNG 데이터. 해시로만 연결합니다.
public enum AssetFrame {
    public enum FrameError: Error, Equatable {
        case tooShort
        case tooLarge
        case hashMismatch
    }

    public static func make(png: Data) throws(FrameError) -> Data {
        guard png.count <= ZeroDeckProtocol.maxAssetBytes else { throw .tooLarge }
        return Data(SHA256.hash(data: png)) + png
    }

    /// 프레임을 해시(소문자 16진수)와 PNG로 나누고, PNG 해시를 다시 계산해 대조합니다.
    public static func parse(_ frame: Data) throws(FrameError) -> (sha256: String, png: Data) {
        guard frame.count > 32 else { throw .tooShort }
        let header = frame.prefix(32)
        let png = frame.dropFirst(32)
        guard png.count <= ZeroDeckProtocol.maxAssetBytes else { throw .tooLarge }
        let actual = Data(SHA256.hash(data: png))
        guard actual == Data(header) else { throw .hashMismatch }
        return (Hex.encode(actual), Data(png))
    }

    public static func hash(of png: Data) -> String {
        Hex.encode(Data(SHA256.hash(data: png)))
    }
}

public enum Hex {
    public static func encode(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }
}
