import Foundation
import Testing
#if os(macOS)
import AppKit
#endif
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
        // 디스크, 켜진 시간, 부하(배터리는 맥 종류에 따라 없을 수 있음)
        let du = try #require(s.diskUsed), dt = try #require(s.diskTotal)
        #expect(du > 0 && du <= dt)
        #expect((s.uptimeSec ?? 0) > 60)
        #expect(s.load1 != nil && (s.cpuCores ?? 0) > 0)
        if let b = s.batteryPercent { #expect((0...100).contains(b)) }
        print("STATS disk", du, dt, "uptime", s.uptimeSec ?? 0, "battery", s.batteryPercent as Any, "load", s.load1 as Any)
    }

    @Test("앨범 표지: 비정사각형 이미지를 가운데 정사각형으로 자름")
    func squareCrop() throws {
        // 왼쪽 1/3 빨강, 가운데 초록, 오른쪽 파랑인 300×100 이미지
        let ctx = CGContext(data: nil, width: 300, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for (i, c) in [(0, CGColor(red: 1, green: 0, blue: 0, alpha: 1)), (1, CGColor(red: 0, green: 1, blue: 0, alpha: 1)),
                       (2, CGColor(red: 0, green: 0, blue: 1, alpha: 1))] {
            ctx.setFillColor(c); ctx.fill(CGRect(x: i * 100, y: 0, width: 100, height: 100))
        }
        let src = NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
        let png = try #require(ImageCrop.squarePNG(src, size: 64))
        let rep = try #require(NSBitmapImageRep(data: png))
        #expect(rep.pixelsWide == 64 && rep.pixelsHigh == 64)
        // 가운데를 잘랐으므로 모서리까지 초록이어야 함(늘어나지 않음)
        for (x, y) in [(1, 1), (62, 1), (1, 62), (62, 62), (32, 32)] {
            let color = try #require(rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
            #expect(color.greenComponent > 0.9 && color.redComponent < 0.1 && color.blueComponent < 0.1)
        }
    }

    @Test("앱 아이콘 PNG(Finder)")
    func appIcon() throws {
        let png = try #require(AppIconRenderer.png(forBundleId: "com.apple.finder"))
        #expect(png.count > 1000 && png.count < ZeroDeckProtocol.maxAssetBytes)
        #expect(png.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47]))
        #expect(AppIconRenderer.png(forBundleId: "com.example.none") == nil)
        // 여백을 잘라 512px 정사각형이고, 왼쪽 가장자리 가운데가 아이콘 본체(불투명)여야 버튼을 가득 채웁니다.
        let rep = try #require(NSBitmapImageRep(data: png))
        #expect(rep.pixelsWide == 512 && rep.pixelsHigh == 512)
        let edge = try #require(rep.colorAt(x: 2, y: 256))
        #expect(edge.alphaComponent > 0.7)
        if let dir = ProcessInfo.processInfo.environment["ZD_ICON_DUMP"] {
            let listed = (try? String(contentsOfFile: dir + "/ids.txt", encoding: .utf8))?.split(separator: "\n").map(String.init)
            for id in listed ?? ["com.apple.finder", "com.apple.Safari", "com.kakao.KakaoTalkMac", "com.microsoft.Outlook"] {
                if let d = AppIconRenderer.png(forBundleId: id) {
                    print("ICON", id, d.count)
                    try d.write(to: URL(fileURLWithPath: dir).appendingPathComponent(id + ".png"))
                }
            }
        }
    }
    #endif
}

@Suite("맥 상태 경고 기준")
struct StatThresholdTests {
    func stats(cpu: Double = 10, mem: Double = 0.5, disk: Double = 0.5, battery: Int? = 80, charging: Bool = false,
               load: Double = 1, cores: Int = 10, uptimeDays: Double = 1) -> SystemStatsPayload {
        SystemStatsPayload(cpu: cpu, memUsed: UInt64(mem * 1000), memTotal: 1000, netIn: 0, netOut: 0,
                           diskUsed: UInt64(disk * 1000), diskTotal: 1000, uptimeSec: uptimeDays * 86_400,
                           batteryPercent: battery, batteryCharging: charging, load1: load, cpuCores: cores)
    }

    @Test("기본 기준: 정상, 주의, 위험")
    func levels() {
        let t = StatThresholds()
        #expect(t.level(.cpu, stats(cpu: 50)) == .normal)
        #expect(t.level(.cpu, stats(cpu: 88)) == .warning)
        #expect(t.level(.cpu, stats(cpu: 97)) == .critical)
        #expect(t.level(.memory, stats(mem: 0.9)) == .warning)
        #expect(t.level(.memory, stats(mem: 0.96)) == .critical)
        #expect(t.level(.disk, stats(disk: 0.92)) == .warning)
        #expect(t.level(.battery, stats(battery: 15)) == .warning)
        #expect(t.level(.battery, stats(battery: 8)) == .critical)
        #expect(t.level(.battery, stats(battery: 8, charging: true)) == .normal)
        #expect(t.level(.load, stats(load: 12, cores: 10)) == .warning)
        #expect(t.level(.load, stats(load: 16, cores: 10)) == .critical)
        #expect(t.level(.uptime, stats(uptimeDays: 20)) == .warning)
        #expect(t.level(.netIn, stats()) == .normal)
        #expect(t.level(.cpu, nil) == .normal)
    }

    @Test("주의 기준을 바꾸면 위험 기준도 함께 움직임")
    func custom() {
        var t = StatThresholds()
        t.cpuPercent = 60
        #expect(t.level(.cpu, stats(cpu: 65)) == .warning)
        #expect(t.level(.cpu, stats(cpu: 71)) == .critical)
    }
}
