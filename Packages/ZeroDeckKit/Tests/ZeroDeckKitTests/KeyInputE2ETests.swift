#if os(macOS)
import AppKit
import Foundation
import Network
import Testing
@testable import ZeroDeckKit

/// 손쉬운 사용 권한을 받은 실제 맥 에이전트로 키 입력 동작을 확인합니다(선택 실행).
/// ZD_E2E_KEYINPUT=1, ZD_E2E_PORT, ZD_E2E_CREDS(ClientCredentials JSON 파일)가 있을 때만 실행합니다.
/// 텍스트 편집기(TextEdit)로 임시 파일을 열어 입력한 뒤 저장된 파일 내용으로 결과를 확인합니다.
/// 화면 잠금은 사용자 화면을 잠그므로 시험하지 않습니다.
@Suite("실제 키 입력(선택 실행)", .serialized,
       .enabled(if: ProcessInfo.processInfo.environment["ZD_E2E_KEYINPUT"] != nil))
struct KeyInputE2ETests {
    static let textEdit = "com.apple.TextEdit"

    static func connect() async throws -> DeckClient {
        let env = ProcessInfo.processInfo.environment
        let port = UInt16(env["ZD_E2E_PORT"]!)!
        let creds = try JSONDecoder().decode(ClientCredentials.self,
                                             from: Data(contentsOf: URL(fileURLWithPath: env["ZD_E2E_CREDS"]!)))
        let probe = EventProbe()
        let client = DeckClient(endpoint: .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!),
                                deviceId: "keyinput-tester", deviceName: "키 입력 시험", credentials: creds) { probe.record($0) }
        client.start()
        _ = try #require(await probe.wait { if case .authenticated = $0 { true } else { false } })
        return client
    }

    static func run(_ client: DeckClient, _ action: Action) async throws -> ActionResultPayload {
        let r = try await client.request(.actionRun, ActionRunPayload(buttonId: nil, action: action),
                                         expecting: ActionResultPayload.self, timeout: 30).payload
        print("KEYINPUT", action.typeName, r.ok ? "ok" : "fail \(String(describing: r.errorCode)) \(r.message ?? "")")
        return r
    }

    static func shell(_ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: args[0])
        p.arguments = Array(args.dropFirst())
        let pipe = Pipe()
        p.standardOutput = pipe
        try? p.run()
        p.waitUntilExit()
        return String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func frontBundleId() -> String {
        let asn = shell(["/usr/bin/lsappinfo", "front"])
        let info = shell(["/usr/bin/lsappinfo", "info", "-only", "bundleid", asn])
        return info.components(separatedBy: "\"").dropFirst(3).first ?? info
    }

    /// pbcopy, pbpaste는 시험 프로세스에 UTF-8 언어 설정이 없으면 한글을 비워 버리므로 NSPasteboard를 직접 씁니다.
    static func pasteboard() -> String {
        DispatchQueue.main.sync { NSPasteboard.general.string(forType: .string) ?? "" }
    }
    static func setPasteboard(_ s: String) {
        DispatchQueue.main.sync {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(s, forType: .string)
        }
    }

    static func save(_ client: DeckClient) async throws {
        _ = try await run(client, .hotkey(Hotkey(key: "s", modifiers: [.cmd], target: ActionTarget(bundleId: textEdit))))
        try await Task.sleep(for: .milliseconds(700))
    }

    static func read(_ url: URL) -> String {
        (try? String(contentsOf: url, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "<읽기 실패>"
    }

    /// TextEdit 창의 X 좌표. 앱 이름은 언어 설정에 따라 바뀌므로 프로세스 번호로 찾습니다.
    static func textEditWindowX() -> Double? {
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: textEdit).first?.processIdentifier,
              let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else { return nil }
        for w in list where (w[kCGWindowOwnerPID as String] as? Int32) == pid
            && (w[kCGWindowLayer as String] as? Int) == 0 {
            if let b = w[kCGWindowBounds as String] as? [String: Double], let h = b["Height"], h > 100 { return b["X"] }
        }
        return nil
    }

    @Test("단축키, 한글 입력(직접, 붙여넣기), 대상 앱 단축키, 스크린샷 도구, 데스크톱 보기")
    func keyInput() async throws {
        let client = try await Self.connect()
        defer { client.stop() }
        let file = URL(fileURLWithPath: "/tmp/zd-keyinput-\(UUID().uuidString.prefix(8)).txt")
        try "".write(to: file, atomically: true, encoding: .utf8)
        _ = Self.shell(["/usr/bin/open", "-a", "TextEdit", file.path])
        try await Task.sleep(for: .seconds(2))

        // 1) 글자 입력(직접 입력 방식, 대상 앱 지정): 한글, 영문, 숫자, 이모지
        let direct = "한글 직접 입력 시험 zerodeck 123 😀"
        #expect(try await Self.run(client, .text(TextInput(text: direct, method: .unicode,
                                                           target: ActionTarget(bundleId: Self.textEdit)))).ok)
        try await Task.sleep(for: .milliseconds(500))
        try await Self.save(client)
        let r1 = Self.read(file)
        print("KEYINPUT 결과 직접 입력:", r1)
        #expect(r1 == direct)

        // 2) 단축키(현재 앱): 전체 선택(⌘A) 뒤 붙여넣기 방식으로 교체, 클립보드 복원 확인
        Self.setPasteboard("원래 클립보드 내용")
        #expect(try await Self.run(client, .hotkey(Hotkey(key: "a", modifiers: [.cmd]))).ok)
        let pasted = "붙여넣기 방식 한글 시험"
        #expect(try await Self.run(client, .text(TextInput(text: pasted, method: .paste))).ok)
        try await Task.sleep(for: .milliseconds(800))
        let clip = Self.pasteboard()
        print("KEYINPUT 결과 클립보드:", clip)
        #expect(clip == "원래 클립보드 내용")
        try await Self.save(client)
        let r2 = Self.read(file)
        print("KEYINPUT 결과 붙여넣기:", r2)
        #expect(r2 == pasted)

        // 3) 대상 앱 단축키: Finder를 앞에 둔 상태에서 TextEdit로 보내고 원래 앱으로 복귀
        _ = Self.shell(["/usr/bin/open", "-a", "Finder"])
        try await Task.sleep(for: .seconds(1))
        let before = Self.frontBundleId()
        let target = ActionTarget(bundleId: Self.textEdit, returnToPrevious: true)
        #expect(try await Self.run(client, .hotkey(Hotkey(key: "a", modifiers: [.cmd], target: target))).ok)
        let targeted = "대상 앱 단축키 시험"
        #expect(try await Self.run(client, .text(TextInput(text: targeted, target: target))).ok)
        #expect(try await Self.run(client, .hotkey(Hotkey(key: "s", modifiers: [.cmd], target: target))).ok)
        try await Task.sleep(for: .milliseconds(800))
        let after = Self.frontBundleId()
        let r3 = Self.read(file)
        print("KEYINPUT 결과 대상 앱:", r3, "앞 앱", before, "->", after)
        #expect(r3 == targeted)
        #expect(after == before)

        // 4) 스크린샷(⌘⇧5 스크린샷 도구 열기) 후 Esc로 닫기
        _ = Self.shell(["/usr/bin/open", "-a", "TextEdit"])
        try await Task.sleep(for: .seconds(1))
        #expect(try await Self.run(client, .system(.screenshot)).ok)
        try await Task.sleep(for: .seconds(1.5))
        let ui = Self.shell(["/usr/bin/pgrep", "-x", "screencaptureui"])
        print("KEYINPUT 결과 스크린샷 도구 프로세스:", ui.isEmpty ? "없음" : ui)
        #expect(!ui.isEmpty)
        _ = try await Self.run(client, .hotkey(Hotkey(key: "escape")))
        try await Task.sleep(for: .seconds(1))

        // 5) 데스크톱 보기(F11): TextEdit 창이 옆으로 밀려나는지 확인하고 다시 F11로 되돌림
        let x0 = Self.textEditWindowX()
        #expect(try await Self.run(client, .system(.showDesktop)).ok)
        try await Task.sleep(for: .seconds(1.5))
        let x1 = Self.textEditWindowX()
        print("KEYINPUT 결과 데스크톱 보기 창 X:", String(describing: x0), "->", String(describing: x1))
        #expect(x0 != nil && x1 != nil && x0 != x1)
        _ = try await Self.run(client, .system(.showDesktop))
        try await Task.sleep(for: .seconds(1.5))

        // 정리: TextEdit 종료, 임시 파일 삭제
        _ = try await Self.run(client, .appQuit(bundleId: Self.textEdit))
        try? FileManager.default.removeItem(at: file)
    }

    @Test("미디어 키(재생/일시정지) 전송")
    func mediaKey() async throws {
        let client = try await Self.connect()
        defer { client.stop() }
        let r = try await Self.run(client, .media(.playPause))
        #expect(r.ok)
        try await Task.sleep(for: .seconds(1))
        // 같은 키를 한 번 더 보내 원래 재생 상태로 되돌립니다.
        _ = try await Self.run(client, .media(.playPause))
    }
}
#endif
