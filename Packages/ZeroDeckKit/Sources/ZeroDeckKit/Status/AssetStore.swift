import Foundation

/// 이미지 저장소: `<폴더>/<sha256>.png`. 맥(설정 원본 옆 assets)과 아이패드(캐시)가 함께 씁니다.
public final class AssetStore: @unchecked Sendable {
    public let directory: URL
    private let lock = NSLock()

    public init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    public func url(for sha256: String) -> URL {
        directory.appendingPathComponent("\(sha256).png")
    }

    public func contains(_ sha256: String) -> Bool {
        guard Self.isValidHash(sha256) else { return false }
        return FileManager.default.fileExists(atPath: url(for: sha256).path)
    }

    public func data(for sha256: String) -> Data? {
        guard Self.isValidHash(sha256) else { return nil }
        return try? Data(contentsOf: url(for: sha256))
    }

    /// PNG를 저장하고 해시를 돌려줍니다. 크기 제한을 넘으면 nil
    @discardableResult
    public func store(png: Data) -> String? {
        guard !png.isEmpty, png.count <= ZeroDeckProtocol.maxAssetBytes else { return nil }
        let sha = AssetFrame.hash(of: png)
        lock.withLock {
            if !FileManager.default.fileExists(atPath: url(for: sha).path) {
                try? png.write(to: url(for: sha), options: [.atomic])
            }
        }
        return sha
    }

    /// 이진 프레임(해시 + PNG)을 검증해 저장합니다.
    @discardableResult
    public func store(frame: Data) -> String? {
        guard let (sha, png) = try? AssetFrame.parse(frame) else { return nil }
        return store(png: png) == sha ? sha : nil
    }

    public func frame(for sha256: String) -> Data? {
        guard let png = data(for: sha256) else { return nil }
        return try? AssetFrame.make(png: png)
    }

    /// 해시 형식(소문자 16진수 64자) 확인. 파일 이름에 다른 문자가 섞이지 않게 합니다.
    public static func isValidHash(_ s: String) -> Bool {
        s.count == 64 && s.allSatisfy { ("0"..."9").contains($0) || ("a"..."f").contains($0) }
    }
}
