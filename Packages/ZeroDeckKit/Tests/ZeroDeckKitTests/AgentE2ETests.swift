#if os(macOS)
import AppKit
import Foundation
import Network
import Testing
@testable import ZeroDeckKit

/// 실행 중인 맥 에이전트에 접속하는 종단 간 확인. ZD_E2E_PORT, ZD_E2E_CODE가 있을 때만 실행합니다.
/// 에이전트는 디버그 빌드를 ZD_TEST_PAIRING_CODE=<같은 번호>로 실행해 둡니다.
@Suite("에이전트 종단 간(선택 실행)", .serialized,
       .enabled(if: ProcessInfo.processInfo.environment["ZD_E2E_PORT"] != nil))
struct AgentE2ETests {
    /// 페어링 번호는 한 번만 쓸 수 있으므로 첫 페어링 정보를 재사용합니다.
    nonisolated(unsafe) static var saved: ClientCredentials?

    static func connect() async throws -> (DeckClient, EventProbe) {
        let env = ProcessInfo.processInfo.environment
        let port = UInt16(env["ZD_E2E_PORT"]!)!
        let probe = EventProbe()
        let client = DeckClient(endpoint: .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!),
                                deviceId: "e2e-tester", deviceName: "E2E 시험", credentials: saved) { probe.record($0) }
        client.start()
        if saved == nil {
            _ = try #require(await probe.wait { if case .pairingRequired = $0 { true } else { false } })
            client.pair(code: env["ZD_E2E_CODE"]!)
            if case .paired(let creds)? = await probe.wait({ if case .paired = $0 { true } else { false } }) {
                saved = creds
            }
        }
        _ = try #require(await probe.wait { if case .authenticated = $0 { true } else { false } })
        return (client, probe)
    }

    static func run(_ client: DeckClient, _ action: Action) async throws -> ActionResultPayload {
        try await client.request(.actionRun, ActionRunPayload(buttonId: nil, action: action),
                                 expecting: ActionResultPayload.self, timeout: 30).payload
    }

    @Test("스크립트 동작 허용을 끄면 E_PERMISSION",
          .enabled(if: ProcessInfo.processInfo.environment["ZD_E2E_SCRIPTS_BLOCKED"] != nil))
    func scriptsBlocked() async throws {
        let (client, _) = try await Self.connect()
        defer { client.stop() }
        #expect(try await Self.run(client, .shell(command: "true", timeoutSec: 5)).errorCode == .permission)
        #expect(try await Self.run(client, .appleScript(source: "return 1")).errorCode == .permission)
    }

    @Test("안전한 동작 실행",
          .enabled(if: ProcessInfo.processInfo.environment["ZD_E2E_SCRIPTS_BLOCKED"] == nil))
    func safeActions() async throws {
        let (client, _) = try await Self.connect()
        defer { client.stop() }

        // 셸
        let marker = FileManager.default.temporaryDirectory.appendingPathComponent("zd-e2e-\(UUID().uuidString)")
        let shell = try await Self.run(client, .shell(command: "touch '\(marker.path)'", timeoutSec: 10))
        print("E2E shell", shell)
        #expect(shell.ok)
        #expect(FileManager.default.fileExists(atPath: marker.path))

        // AppleScript(다른 앱을 대상으로 하지 않아 자동화 권한 창이 뜨지 않음)
        let script = try await Self.run(client, .appleScript(source: "return 1 + 1"))
        print("E2E applescript", script)
        #expect(script.ok)

        // 연속 동작
        let marker2 = marker.appendingPathExtension("2")
        let seq = try await Self.run(client, .sequence([
            SequenceStep(action: .shell(command: "true", timeoutSec: 5)),
            SequenceStep(action: .shell(command: "touch '\(marker2.path)'", timeoutSec: 5), delayMs: 100)
        ]))
        #expect(seq.ok)
        #expect(FileManager.default.fileExists(atPath: marker2.path))

        // 없는 폴더, 없는 앱
        #expect(try await Self.run(client, .openPath("~/zd-missing-\(UUID().uuidString)")).errorCode == .invalid)
        #expect(try await Self.run(client, .appOpen(bundleId: "com.example.zerodeck.none")).errorCode == .appNotFound)

        // 셸 제한 시간
        let slow = try await Self.run(client, .shell(command: "sleep 5", timeoutSec: 1))
        #expect(slow.errorCode == .timeout)
    }

    @Test("앱 열기와 종료(계산기)")
    func openQuitCalculator() async throws {
        let id = "com.apple.calculator"
        let wasRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty
        let (client, _) = try await Self.connect()
        defer { client.stop() }
        let open = try await Self.run(client, .appOpen(bundleId: id))
        print("E2E app.open", open)
        #expect(open.ok)
        try await Task.sleep(for: .seconds(1.5))
        #expect(!NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty)
        if !wasRunning {
            let quit = try await Self.run(client, .appQuit(bundleId: id))
            #expect(quit.ok)
            try await Task.sleep(for: .seconds(1.5))
            #expect(NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty)
        }
    }

    @Test("볼륨 설정 후 원래 값으로 복원")
    func volume() async throws {
        guard let original = SystemAudio.volume() else {
            print("E2E volume: 볼륨 조절을 지원하지 않는 출력 장치")
            return
        }
        let originalMute = SystemAudio.isMuted()
        let (client, _) = try await Self.connect()
        defer { client.stop() }
        let target = original == 23 ? 24 : 23
        let set = try await Self.run(client, .volume(.set(value: target)))
        print("E2E volume set", set, "원래", original)
        #expect(set.ok)
        #expect(SystemAudio.volume() == target)
        let up = try await Self.run(client, .volume(.up(step: 6)))
        #expect(up.ok)
        #expect(SystemAudio.volume() == target + 6)
        _ = try await Self.run(client, .volume(.set(value: original)))
        if let originalMute { try? SystemAudio.setMuted(originalMute) }
        #expect(SystemAudio.volume() == original)
    }

    @Test("편집용 목록과 설정 저장 충돌 검사")
    func catalogAndSave() async throws {
        let (client, _) = try await Self.connect()
        defer { client.stop() }
        let apps = try await client.request(.appsList, EmptyPayload(), expecting: AppsListPayload.self, timeout: 20)
        print("E2E apps.list", apps.payload.apps.count)
        #expect(apps.payload.apps.contains { $0.bundleId == "com.apple.Safari" })
        let shortcuts = try await client.request(.shortcutsList, EmptyPayload(), expecting: ShortcutsListPayload.self, timeout: 20)
        print("E2E shortcuts.list", shortcuts.payload.names.count)

        let current = try await client.request(.configGet, EmptyPayload(), expecting: DeckConfig.self).payload
        // 오래된 버전으로 저장하면 거절
        await #expect(throws: ClientError.server(.conflict, nil)) {
            _ = try await client.request(.configSave, ConfigSavePayload(baseVersion: current.version - 1, config: current),
                                         expecting: ConfigVersionPayload.self)
        }
        // 없는 이미지 해시를 쓰면 거절
        var bad = current
        bad.profiles[0].pages[0].items.append(.button(DeckButton(title: "x", icon: .image(sha256: String(repeating: "0", count: 64)),
                                                                 action: .media(.next))))
        do {
            _ = try await client.request(.configSave, ConfigSavePayload(baseVersion: current.version, config: bad),
                                         expecting: ConfigVersionPayload.self)
            Issue.record("없는 이미지가 저장됨")
        } catch ClientError.server(let code, _) {
            #expect(code == .invalid)
        }
        // 같은 설정을 현재 버전으로 저장하면 버전 1 증가
        let saved = try await client.request(.configSave, ConfigSavePayload(baseVersion: current.version, config: current),
                                             expecting: ConfigVersionPayload.self)
        #expect(saved.payload.version == current.version + 1)
    }

    @Test("손쉬운 사용 권한 상태에 따른 키 입력 결과")
    func keyInputPermission() async throws {
        let (client, _) = try await Self.connect()
        defer { client.stop() }
        // F20 키: 대부분의 앱에서 아무 동작도 하지 않는 키
        let r = try await Self.run(client, .hotkey(Hotkey(key: "f20")))
        print("E2E hotkey f20", r)
        #expect(r.ok || r.errorCode == .permissionAccessibility)
    }
}
#endif
