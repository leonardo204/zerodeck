#if os(macOS)
import AppKit
import Foundation
import Testing
@testable import ZeroDeckKit

/// 실제 맥 에이전트로 창 배치(왼쪽 절반, 오른쪽 절반)를 확인합니다(선택 실행).
/// ZD_E2E_KEYINPUT=1, ZD_E2E_PORT, ZD_E2E_CREDS가 있을 때만 실행합니다. 텍스트 편집기 창 하나를 옮겼다가 닫습니다.
@Suite("실제 창 배치(선택 실행)", .serialized,
       .enabled(if: ProcessInfo.processInfo.environment["ZD_E2E_KEYINPUT"] != nil))
struct WindowTileE2ETests {
    static func frame(_ pid: pid_t) -> CGRect? {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        for w in list where (w[kCGWindowOwnerPID as String] as? pid_t) == pid && (w[kCGWindowLayer as String] as? Int) == 0 {
            if let b = w[kCGWindowBounds as String] as? NSDictionary { return CGRect(dictionaryRepresentation: b) }
        }
        return nil
    }

    @Test("왼쪽 절반, 오른쪽 절반(대상 앱: 텍스트 편집기)")
    func tile() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("zd-tile.txt")
        try "창 배치 시험".write(to: file, atomically: true, encoding: .utf8)
        _ = KeyInputE2ETests.shell(["/usr/bin/open", "-a", "TextEdit", file.path])
        try await Task.sleep(for: .seconds(2))
        let app = try #require(NSRunningApplication.runningApplications(withBundleIdentifier: KeyInputE2ETests.textEdit).first)
        let client = try await KeyInputE2ETests.connect()
        defer { client.stop() }
        let target = ActionTarget(bundleId: KeyInputE2ETests.textEdit)
        var frames: [CGRect] = []
        for item in DefaultConfig.windowTileButtons().prefix(2) {
            guard case .button(let b) = item, case .hotkey(var h) = b.action else { continue }
            h.target = target
            #expect(try await KeyInputE2ETests.run(client, .hotkey(h)).ok)
            try await Task.sleep(for: .seconds(1.2))
            let f = try #require(Self.frame(app.processIdentifier))
            print("TILE", b.title, f)
            frames.append(f)
        }
        _ = KeyInputE2ETests.shell(["/usr/bin/osascript", "-e", "tell application \"TextEdit\" to quit saving no"])
        try? FileManager.default.removeItem(at: file)
        #expect(frames.count == 2)
        // 왼쪽 절반과 오른쪽 절반은 너비가 같고, 오른쪽 창이 왼쪽 창의 너비만큼 오른쪽에 있습니다.
        #expect(abs(frames[0].width - frames[1].width) < 4)
        #expect(abs(frames[1].minX - frames[0].maxX) < 24)
    }
}
#endif
