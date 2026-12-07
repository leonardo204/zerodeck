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

    @Test("이미지 올리기와 받기, 앱 아이콘, 상태 알림 구독")
    func assetsAndStatus() async throws {
        let (client, probe) = try await Self.connect()
        defer { client.stop() }
        // 앱 아이콘: 해시를 먼저 받고 이미지는 asset.get으로
        let info = try await client.request(.appIconGet, AppIconGetPayload(bundleIds: ["com.apple.Safari", "com.example.none"]),
                                            expecting: AppIconInfoPayload.self, timeout: 20)
        #expect(info.payload.items.map(\.bundleId) == ["com.apple.Safari"])
        let iconSha = try #require(info.payload.items.first?.sha256)
        let bogus = String(repeating: "a", count: 64)
        let got = try await client.request(.assetGet, HashListPayload(sha256: [iconSha, bogus]), expecting: HashListPayload.self)
        #expect(got.type == .assetMissing)
        #expect(got.payload.sha256 == [bogus])
        let frame = await probe.wait { if case .binary = $0 { true } else { false } }
        guard case .binary(let data)? = frame else { Issue.record("이미지 프레임 없음"); return }
        #expect(try AssetFrame.parse(data).sha256 == iconSha)

        // 이미지 올리기: 이진 프레임 뒤 asset.put → asset.stored
        let png = try #require(AppIconRenderer.png(forBundleId: "com.apple.finder", size: 64))
        client.sendBinary(try AssetFrame.make(png: png))
        let put = try await client.request(.assetPut, HashListPayload(sha256: [AssetFrame.hash(of: png)]), expecting: HashListPayload.self)
        #expect(put.type == .assetStored)
        let notSent = try await client.request(.assetPut, HashListPayload(sha256: [bogus]), expecting: HashListPayload.self)
        #expect(notSent.type == .assetMissing)

        // 구독: 볼륨/실행 중 앱, 권한, 시스템 상태(2초 간격)
        _ = try await client.request(.subscribe, SubscribePayload(system: true, nowPlaying: true), expecting: EmptyPayload.self)
        let toggles = await probe.wait { if case .notification(let h, _) = $0, h.type == .stateToggles { true } else { false } }
        if case .notification(_, let d)? = toggles {
            let t = try MessageCoder.decode(TogglesPayload.self, from: d).payload
            print("E2E toggles", t.volume as Any, t.muted as Any, t.runningApps.count)
            #expect(t.runningApps.contains("com.apple.finder"))
        } else { Issue.record("state.toggles 없음") }
        let perm = await probe.wait { if case .notification(let h, _) = $0, h.type == .statePermissions { true } else { false } }
        #expect(perm != nil)
        var statsCount = 0
        for _ in 0..<2 {
            if case .notification(_, let d)? = await probe.wait(timeout: 4, { if case .notification(let h, _) = $0, h.type == .stateSystem { true } else { false } }) {
                let s = try MessageCoder.decode(SystemStatsPayload.self, from: d).payload
                print("E2E system", s.cpu, s.memUsed, s.memTotal, s.netIn, s.netOut)
                statsCount += 1
            }
        }
        #expect(statsCount == 2)
        // 구독 해제 후에는 시스템 상태가 오지 않음
        _ = try await client.request(.subscribe, SubscribePayload(system: false, nowPlaying: true), expecting: EmptyPayload.self)
        try await Task.sleep(for: .milliseconds(300))
        _ = await probe.wait(timeout: 0.1) { if case .notification(let h, _) = $0, h.type == .stateSystem { true } else { false } }
        let after = await probe.wait(timeout: 3) { if case .notification(let h, _) = $0, h.type == .stateSystem { true } else { false } }
        #expect(after == nil)

        // 볼륨 변경 시 state.toggles 알림(원래 값으로 복원)
        if let original = SystemAudio.volume() {
            _ = try await Self.run(client, .volume(.set(value: original == 31 ? 32 : 31)))
            let changed = await probe.wait { if case .notification(let h, _) = $0, h.type == .stateToggles { true } else { false } }
            #expect(changed != nil)
            _ = try await Self.run(client, .volume(.set(value: original)))
        }
    }

    @Test("응답 속도(계획서 9절: 대상 앱 활성화 없는 동작 중간값 100ms 이내)",
          .enabled(if: ProcessInfo.processInfo.environment["ZD_E2E_SCRIPTS_BLOCKED"] == nil))
    func latency() async throws {
        let (client, _) = try await Self.connect()
        defer { client.stop() }
        func measure(_ action: Action, count: Int) async throws -> (median: Double, p95: Double) {
            var samples: [Double] = []
            for _ in 0..<count {
                let start = Date()
                let r = try await Self.run(client, action)
                #expect(r.ok)
                samples.append(Date().timeIntervalSince(start) * 1000)
            }
            samples.sort()
            return (samples[samples.count / 2], samples[Int(Double(samples.count) * 0.95)])
        }
        // 페이지 이동: 맥에서 실행할 것이 없어 통신과 실행 큐만 거치는 왕복
        let roundTrip = try await measure(.page(pageId: UUID()), count: 100)
        // 셸 true: 실제 프로세스 실행 포함(로그인 셸 시작 시간 포함)
        let shell = try await measure(.shell(command: "true", timeoutSec: 5), count: 30)
        print(String(format: "E2E latency roundtrip median %.1fms p95 %.1fms / shell median %.1fms p95 %.1fms",
                     roundTrip.median, roundTrip.p95, shell.median, shell.p95))
        #expect(roundTrip.median < 100)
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
