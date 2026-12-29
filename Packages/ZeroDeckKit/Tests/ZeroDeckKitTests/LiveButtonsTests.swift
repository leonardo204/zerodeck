#if os(macOS)
import Foundation
import Testing
@testable import ZeroDeckKit

@Suite("실시간 표시 버튼")
struct LiveButtonsTests {
    func tempDir() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("zd-live-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    // MARK: LiveSource 형식

    @Test("LiveSource 왕복: 네 종류 모두 같은 값으로 돌아옴")
    func roundTrip() throws {
        let sources: [LiveSource] = [
            LiveSource(kind: .command(shell: "date +%H:%M"), intervalSec: 60),
            LiveSource(kind: .shortcut(name: "배터리")),
            LiveSource(kind: .aiSessions(source: .naby, project: "zerodeck")),
            LiveSource(kind: .aiSessions(source: .any, project: nil)),
            LiveSource(kind: .toggle(.micMute)),
            LiveSource(kind: .toggle(.camera)),
            LiveSource(kind: .toggle(.wifi))
        ]
        for source in sources {
            let data = try JSONEncoder().encode(source)
            #expect(try JSONDecoder().decode(LiveSource.self, from: data) == source)
        }
        let json = String(decoding: try JSONEncoder().encode(LiveSource(kind: .command(shell: "ls"), intervalSec: 10)), as: UTF8.self)
        #expect(json.contains("\"type\":\"command\""))
        #expect(json.contains("\"shell\":\"ls\""))
    }

    @Test("버튼 왕복: live가 없으면 JSON에 쓰지 않음")
    func buttonOmitsNilLive() throws {
        let plain = DeckButton(title: "메모", action: .appOpen(bundleId: "com.apple.Notes"))
        let json = String(decoding: try JSONEncoder().encode(plain), as: UTF8.self)
        #expect(!json.contains("live"))
        let live = DeckButton(title: "마이크", action: .openURL(ToggleKind.micMute.settingsURL), live: LiveSource(kind: .toggle(.micMute)))
        let decoded = try JSONDecoder().decode(DeckButton.self, from: try JSONEncoder().encode(live))
        #expect(decoded == live)
    }

    @Test("모르는 실시간 표시 종류: live만 비우고 버튼은 읽음")
    func lossyDecode() throws {
        let id = UUID()
        let json = """
        {"id":"\(id.uuidString)","title":"미래 버튼","icon":{"symbol":{"_0":"star"}},"style":{"colorIndex":2},
         "action":{"type":"app.open","bundleId":"com.apple.Terminal"},
         "live":{"kind":{"type":"weather","city":"서울"},"intervalSec":60}}
        """
        let button = try JSONDecoder().decode(DeckButton.self, from: Data(json.utf8))
        #expect(button.id == id)
        #expect(button.title == "미래 버튼")
        #expect(button.action == .appOpen(bundleId: "com.apple.Terminal"))
        #expect(button.live == nil)
        // live 형식이 아예 틀려도 버튼은 읽습니다.
        let broken = json.replacingOccurrences(of: #"{"kind":{"type":"weather","city":"서울"},"intervalSec":60}"#, with: "\"oops\"")
        #expect(try JSONDecoder().decode(DeckButton.self, from: Data(broken.utf8)).live == nil)
    }

    /// 1.0.16의 DeckButton과 같은 모양(자동 Codable, live 필드 없음)
    struct OldDeckButton: Codable, Equatable {
        var id: UUID
        var title: String
        var icon: Icon
        var style: ButtonStyle
        var action: Action
        var stateBinding: StateBinding?
    }

    @Test("예전 규칙(1.0.16)으로 live 버튼이 든 설정 읽기: 기존 필드가 그대로")
    func oldDecoderIgnoresLive() throws {
        var config = DefaultConfig.make()
        let live = DeckButton(title: "AI 작업", icon: .symbol("sparkles"), style: ButtonStyle(colorIndex: 2),
                              action: .appOpen(bundleId: "com.apple.Terminal"), stateBinding: .muted,
                              live: LiveSource(kind: .aiSessions(source: .claudeCode, project: "zerodeck")))
        config.pinned.append(live)
        let data = try JSONEncoder().encode(config)
        let root = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        let pinned = try JSONSerialization.data(withJSONObject: root["pinned"]!)
        let old = try JSONDecoder().decode([OldDeckButton].self, from: pinned)
        let last = try #require(old.last)
        #expect(last == OldDeckButton(id: live.id, title: live.title, icon: live.icon, style: live.style,
                                      action: live.action, stateBinding: live.stateBinding))
        // 예전 앱이 다시 저장하면 live가 빠지지만 맥은 같은 ID 버튼의 live를 유지합니다.
        let resaved = try JSONEncoder().encode(old)
        var fromOld = config
        fromOld.pinned = try JSONDecoder().decode([DeckButton].self, from: resaved)
        #expect(fromOld.pinned.last?.live == nil)
        #expect(fromOld.keepingLive(from: config).pinned.last?.live == live.live)
        // 전체 설정도 읽힙니다.
        #expect(try JSONDecoder().decode(DeckConfig.self, from: data).liveButtons.map(\.id) == [live.id])
    }

    @Test("기본 동작과 출력 다듬기")
    func fallbackAndDisplay() {
        #expect(LiveSource(kind: .toggle(.wifi)).fallbackAction() == .openURL("x-apple.systempreferences:com.apple.wifi-settings-extension"))
        #expect(LiveSource(kind: .toggle(.micMute)).fallbackAction() == .openURL("x-apple.systempreferences:com.apple.Sound-Settings.extension?input"))
        #expect(LiveSource(kind: .aiSessions(source: .naby, project: nil)).fallbackAction(nabyBundleId: "dev.naby.app") == .appOpen(bundleId: "dev.naby.app"))
        #expect(LiveSource(kind: .aiSessions(source: .claudeCode, project: nil)).fallbackAction() == .appOpen(bundleId: "com.apple.Terminal"))
        #expect(LiveSource(kind: .command(shell: "x")).fallbackAction() == nil)
        #expect(LiveSource(kind: .command(shell: "x"), intervalSec: 1).clampedIntervalSec == 5)
        #expect(LiveSource(kind: .command(shell: "x"), intervalSec: 99999).clampedIntervalSec == 3600)
        #expect(LiveSource(kind: .command(shell: "x")).clampedIntervalSec == 30)
        let shown = LiveButtons.display(from: "  \n  첫 줄 값이 아주 길어서 스물네 글자를 넘어가는 경우입니다  \n둘째 줄\n")
        #expect(shown.face == "첫 줄 값이 아주 길어서 스물네 글자를 넘어")
        #expect(shown.face.count == 24)
        #expect(shown.full.hasPrefix("첫 줄"))
        #expect(shown.full.contains("둘째 줄"))
    }

    // MARK: AI 세션 파일

    static let cliJSON = #"{"pid":3433,"sessionId":"1ecc-cli","cwd":"/Volumes/ExtSSD/main_work/91_ADX/naby","startedAt":1796809101352,"version":"2.1.339","kind":"interactive","entrypoint":"cli","name":"naby-fb","status":"idle","updatedAt":1796963073763,"statusUpdatedAt":1796963073763}"#
    static let sdkJSON = #"{"pid":9338,"sessionId":"c555-sdk","cwd":"/Users/zerolive/work/zerodeck","entrypoint":"sdk-ts","name":"zerodeck-79","status":"busy","updatedAt":1796963073000,"statusUpdatedAt":1796963074000}"#

    @Test("세션 파일 읽기: 실제 예시 두 개, 죽은 프로세스 제외, naby 구분")
    func sessionFiles() throws {
        let home = tempDir()
        let claudeDir = home.appendingPathComponent(".claude/sessions")
        let nabyDir = home.appendingPathComponent(".naby/claude-accounts/acct-1/sessions")
        try FileManager.default.createDirectory(at: claudeDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: nabyDir, withIntermediateDirectories: true)
        try Data(Self.cliJSON.utf8).write(to: claudeDir.appendingPathComponent("3433.json"))
        try Data(Self.sdkJSON.utf8).write(to: nabyDir.appendingPathComponent("9338.json"))
        // 죽은 프로세스, 깨진 파일, 모르는 필드
        try Data(#"{"pid":1111,"sessionId":"dead","status":"busy"}"#.utf8).write(to: claudeDir.appendingPathComponent("1111.json"))
        try Data("not json".utf8).write(to: claudeDir.appendingPathComponent("bad.json"))
        try Data(#"{"pid":2222,"sessionId":"w","status":"waiting","waitingFor":"permission","newField":[1,2]}"#.utf8)
            .write(to: claudeDir.appendingPathComponent("2222.json"))

        let reader = AISessionReader(home: home, isAlive: { [3433, 9338, 2222].contains($0) })
        let sessions = reader.read()
        #expect(Set(sessions.map(\.id)) == ["1ecc-cli", "c555-sdk", "w"])
        let cli = try #require(sessions.first { $0.id == "1ecc-cli" })
        #expect(cli.source == .claudeCode)
        #expect(cli.status == .idle)
        #expect(cli.name == "naby-fb")
        #expect(cli.project == "/Volumes/ExtSSD/main_work/91_ADX/naby")
        #expect(cli.statusSince == Date(timeIntervalSince1970: 1796963073.763))
        let sdk = try #require(sessions.first { $0.id == "c555-sdk" })
        #expect(sdk.source == .naby)
        #expect(sdk.status == .busy)
        let waiting = try #require(sessions.first { $0.id == "w" })
        #expect(waiting.waitingFor == "permission")
        #expect(reader.watchDirectories().count == 3)
    }

    @Test("묶음 상태: 승인 대기 > 작업 중 > 쉬는 중, 프로젝트와 출처 조건")
    func summary() throws {
        let cli = try #require(AISessionReader.parse(Data(Self.cliJSON.utf8), source: .claudeCode))
        let sdk = try #require(AISessionReader.parse(Data(Self.sdkJSON.utf8), source: .claudeCode))
        var payload = AIStatusPayload(sessions: [cli, sdk])
        #expect(payload.summary(source: .any, project: nil) == AIStatusSummary(state: .busy, count: 1))
        #expect(payload.summary(source: .any, project: "naby").state == .idle)
        #expect(payload.summary(source: .naby, project: nil) == AIStatusSummary(state: .idle, count: 0))
        #expect(payload.summary(source: .claudeCode, project: "/Users/zerolive/work/zerodeck").state == .busy)
        var second = sdk
        second.id = "other"
        payload.sessions.append(second)
        #expect(payload.summary(source: .any, project: "zerodeck").text == "작업 중 2")
        var waiting = cli
        waiting.status = .waiting
        waiting.waitingFor = "permission"
        payload.sessions[0] = waiting
        #expect(payload.summary(source: .any, project: "naby") == AIStatusSummary(state: .waiting, count: 1))
        #expect(payload.summary(source: .any, project: "naby").text == "확인 대기")
        #expect(payload.summary(source: .any, project: "zerodeck").state == .busy)
        #expect(payload.waitingSessions.map(\.id) == [cli.id])
        #expect(waiting.waitingBannerText == "naby · 확인 대기 · 권한 확인")
    }

    @Test("대기 이유 번역: 아는 값만, 모르는 값은 생략")
    func waitingReason() {
        #expect(AISession.waitingReasonLabel("permission") == "권한 확인")
        #expect(AISession.waitingReasonLabel("input needed") == "답변 필요")
        #expect(AISession.waitingReasonLabel("dialog open") == "확인 창")
        #expect(AISession.waitingReasonLabel("sandbox request") == "네트워크 허용 요청")
        #expect(AISession.waitingReasonLabel("something new") == nil)
        #expect(AISession.waitingReasonLabel(nil) == nil)
        let s = AISession(id: "n", source: .naby, project: nil, name: nil, status: .waiting, waitingFor: "unknown")
        #expect(s.waitingBannerText == "naby · 확인 대기")
    }

    @Test("확인 대기 알림: 실제 앱 이름과 작업 이름, 예전 맥 에이전트면 폴더 이름과 출처")
    func waitingAppName() throws {
        var s = AISession(id: "i", source: .claudeCode, project: "/tmp/worktrees/834caf7d", name: "성능 비교",
                          status: .waiting, waitingFor: "permission")
        #expect(s.waitingBannerText == "834caf7d · 확인 대기 · 권한 확인")
        #expect(s.waitingBannerDetail == nil)
        #expect(s.openAppTitle == "터미널 열기")
        s.appName = "Indigo"
        let decoded = try JSONDecoder().decode(AISession.self, from: JSONEncoder().encode(s))
        #expect(decoded.waitingBannerText == "Indigo · 확인 대기 · 권한 확인")
        #expect(decoded.waitingBannerDetail == "성능 비교")
        #expect(decoded.openAppTitle == "Indigo 열기")
        s.name = nil
        #expect(s.waitingBannerDetail == "834caf7d")
    }

    // MARK: 예전 훅 정리

    @Test("예전 권한 요청 훅 정리: 우리 훅만 지우고 다른 키와 훅은 그대로")
    func legacyHookCleanup() throws {
        let url = tempDir().appendingPathComponent("settings.json")
        let original = """
        {
          "model": "opus",
          "permissions": {"allow": ["Bash(ls:*)"]},
          "hooks": {
            "SessionStart": [{"matcher": "", "hooks": [{"type": "command", "command": "echo hi"}]}],
            "PermissionRequest": [
              {"matcher": "*", "hooks": [{"type": "command", "command": "'/Applications/zerodeck Agent.app/Contents/MacOS/zerodeck Agent' --hook permission-request", "timeout": 35}]},
              {"matcher": "Bash", "hooks": [{"type": "command", "command": "other-tool"}]}
            ]
          },
          "env": {"FOO": "1"}
        }
        """
        try Data(original.utf8).write(to: url)
        #expect(LegacyHookCleanup.run(settingsURL: url))
        var root = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        #expect(root["model"] as? String == "opus")
        #expect((root["env"] as? [String: String]) == ["FOO": "1"])
        #expect(((root["permissions"] as? [String: Any])?["allow"] as? [String]) == ["Bash(ls:*)"])
        var hooks = root["hooks"] as! [String: Any]
        #expect((hooks["SessionStart"] as? [Any])?.count == 1)
        let entries = hooks["PermissionRequest"] as! [[String: Any]]
        #expect(entries.count == 1)
        #expect(((entries[0]["hooks"] as? [[String: Any]])?.first?["command"] as? String) == "other-tool")
        // 백업 파일은 만들지 않습니다.
        let files = try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)
        #expect(files == ["settings.json"])

        // 우리 훅만 있던 PermissionRequest 키는 지웁니다.
        try Data(#"{"hooks":{"PermissionRequest":[{"matcher":"*","hooks":[{"type":"command","command":"'/x/agent' --hook permission-request"}]}]},"theme":"dark"}"#.utf8).write(to: url)
        #expect(LegacyHookCleanup.run(settingsURL: url))
        root = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        hooks = root["hooks"] as! [String: Any]
        #expect(hooks["PermissionRequest"] == nil)
        #expect(root["theme"] as? String == "dark")
    }

    @Test("예전 권한 요청 훅 정리: 없으면 파일을 한 바이트도 바꾸지 않음")
    func legacyHookCleanupUntouched() throws {
        let url = tempDir().appendingPathComponent("settings.json")
        let original = """
        {
          "model": "opus",
          "hooks": {
            "PermissionRequest": [{"matcher": "Bash", "hooks": [{"type": "command", "command": "other-tool"}]}],
            "SessionStart": [{"matcher": "", "hooks": [{"type": "command", "command": "echo hi"}]}]
          },
          "env": {"FOO": "1"}
        }
        """
        let bytes = Data(original.utf8)
        try bytes.write(to: url)
        let before = try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
        #expect(!LegacyHookCleanup.run(settingsURL: url))
        #expect(try Data(contentsOf: url) == bytes)
        #expect(try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date == before)
        // 깨진 파일과 없는 파일도 그대로 둡니다.
        try Data("{ broken".utf8).write(to: url)
        #expect(!LegacyHookCleanup.run(settingsURL: url))
        #expect(try Data(contentsOf: url) == Data("{ broken".utf8))
        let missing = url.deletingLastPathComponent().appendingPathComponent("none.json")
        #expect(!LegacyHookCleanup.run(settingsURL: missing))
        #expect(!FileManager.default.fileExists(atPath: missing.path))
    }

    // MARK: MCP

    @Test("MCP: live 추가, 검증, 수정, 제거와 AI 상태 도구")
    func mcpLive() async throws {
        let dir = tempDir()
        let store = ConfigStore(directory: dir)
        _ = try store.loadOrCreate()
        var hooks = AgentHostHooks()
        hooks.aiStatus = { AIStatusPayload(sessions: [AISession(id: "s1", source: .claudeCode, project: "/p/zerodeck", name: "z", status: .busy)]) }
        hooks.nabyBundleId = { "dev.naby.app" }
        let service = DeckToolService(configStore: store, host: hooks)

        // ai는 action 없이도 기본 동작을 채웁니다.
        let added = try service.addButton(args: ["title": .string("AI"), "pinned": .bool(true),
                                                 "live": .object(["type": .string("ai"), "source": .string("naby")])])
        #expect(added.objectValue?["button"]?.objectValue?["live"] != nil)
        var config = try store.loadOrCreate()
        let ai = try #require(config.pinned.last)
        #expect(ai.action == .appOpen(bundleId: "dev.naby.app"))
        #expect(ai.live == LiveSource(kind: .aiSessions(source: .naby, project: nil)))

        _ = try service.addButton(args: ["title": .string("시각"), "action": .object(["type": .string("app.open"), "bundleId": .string("com.apple.clock")]),
                                         "live": .object(["kind": .object(["type": .string("command"), "shell": .string("date")]), "intervalSec": .int(1)])])
        config = try store.loadOrCreate()
        let clock = try #require(config.liveButtons.first { $0.title == "시각" })
        #expect(clock.live?.intervalSec == 5)

        #expect(throws: DeckToolError.self) {
            try service.addButton(args: ["title": .string("빈 명령"), "action": .object(["type": .string("media"), "command": .string("next")]),
                                         "live": .object(["type": .string("command"), "shell": .string("  ")])])
        }
        #expect(throws: DeckToolError.self) {
            try service.addButton(args: ["title": .string("블루투스"), "live": .object(["type": .string("toggle"), "toggle": .string("bluetooth")])])
        }
        #expect(throws: DeckToolError.self) {
            try service.addButton(args: ["title": .string("명령만"), "live": .object(["type": .string("command"), "shell": .string("ls")])])
        }

        _ = try service.updateButton(args: ["buttonIdOrTitle": .string("시각"), "live": .object(["type": .string("toggle"), "toggle": .string("wifi")])])
        #expect(try store.loadOrCreate().liveButtons.first { $0.title == "시각" }?.live == LiveSource(kind: .toggle(.wifi)))
        _ = try service.updateButton(args: ["buttonIdOrTitle": .string("시각"), "clearLive": .bool(true)])
        #expect(try store.loadOrCreate().liveButtons.first { $0.title == "시각" } == nil)

        // AI 상태 도구
        let status = try service.manageAIStatus(args: [:]).objectValue ?? [:]
        #expect(status["sessions"]?.arrayValue?.count == 1)
        #expect(status["sessions"]?.arrayValue?.first?.objectValue?["label"] == .string("작업 중"))
        #expect(status["hook"] == nil)
        #expect(throws: DeckToolError.self) { try service.manageAIStatus(args: ["operation": .string("link_hook"), "confirm": .bool(true)]) }

        let names = MCPToolCatalog.definitions.compactMap { $0.objectValue?["name"]?.stringValue }
        #expect(names.contains("zerodeck_manage_ai_status"))
    }
}
#endif
