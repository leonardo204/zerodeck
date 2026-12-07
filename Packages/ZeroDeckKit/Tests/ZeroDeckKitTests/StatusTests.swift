import Foundation
import Testing
@testable import ZeroDeckKit

@Suite("상태 수집과 이미지 저장소")
struct StatusTests {
    @Test("재생 알림 해석")
    func nowPlaying() {
        let playing = NowPlayingParser.parse(source: .music, userInfo: [
            "Name": "봄날", "Artist": "BTS", "Album": "YOU NEVER WALK ALONE", "Player State": "Playing"])
        #expect(playing == NowPlayingPayload(source: "Music", title: "봄날", artist: "BTS",
                                             album: "YOU NEVER WALK ALONE", isPlaying: true))
        let paused = NowPlayingParser.parse(source: .spotify, userInfo: ["Name": "x", "Player State": "Paused"])
        #expect(paused?.isPlaying == false)
        #expect(paused?.artist == "")
        #expect(NowPlayingParser.parse(source: .music, userInfo: ["Player State": "Stopped", "Name": "x"]) == nil)
        #expect(NowPlayingParser.parse(source: .music, userInfo: ["Player State": "Playing"]) == nil)
    }

    @Test("이미지 저장소: 저장, 프레임 왕복, 잘못된 해시와 크기")
    func assetStore() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("zd-assets-\(UUID().uuidString)")
        let store = AssetStore(directory: dir)
        let png = Data((0..<2000).map { UInt8($0 % 256) })
        let sha = try #require(store.store(png: png))
        #expect(store.contains(sha))
        #expect(store.data(for: sha) == png)
        let frame = try #require(store.frame(for: sha))
        let other = AssetStore(directory: dir.appendingPathComponent("copy"))
        #expect(other.store(frame: frame) == sha)
        #expect(!store.contains("../../etc/passwd"))
        #expect(!AssetStore.isValidHash(String(repeating: "G", count: 64)))
        #expect(store.store(png: Data(count: ZeroDeckProtocol.maxAssetBytes + 1)) == nil)
        var bad = frame; bad[50] ^= 1
        #expect(other.store(frame: bad) == nil)
    }

    @Test("CPU 사용률 계산")
    func cpuPercent() {
        typealias T = SystemStatsSampler.CPUTicks
        #expect(SystemStatsSampler.cpuPercent(previous: T(busy: 100, total: 1000), current: T(busy: 150, total: 1100)) == 50)
        #expect(SystemStatsSampler.cpuPercent(previous: T(busy: 100, total: 1000), current: T(busy: 100, total: 1000)) == 0)
    }

    #if os(macOS)
    @Test("실제 측정값 범위")
    func realSample() async throws {
        let sampler = SystemStatsSampler()
        _ = sampler.sample()
        try await Task.sleep(for: .milliseconds(300))
        let s = sampler.sample()
        #expect((0...100).contains(s.cpu))
        #expect(s.memTotal == ProcessInfo.processInfo.physicalMemory)
        #expect(s.memUsed > 0 && s.memUsed <= s.memTotal)
        #expect(SystemStatsSampler.readCPU() != nil)
    }

    @Test("앱 아이콘 PNG(Finder)")
    func appIcon() throws {
        let png = try #require(AppIconRenderer.png(forBundleId: "com.apple.finder"))
        #expect(png.count > 1000 && png.count < ZeroDeckProtocol.maxAssetBytes)
        #expect(png.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47]))
        #expect(AppIconRenderer.png(forBundleId: "com.example.none") == nil)
    }
    #endif
}
