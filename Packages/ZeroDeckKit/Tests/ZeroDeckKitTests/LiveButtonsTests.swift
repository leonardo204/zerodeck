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
        let request = ApprovalRequest(id: "r1", sessionId: "1ecc-cli", project: cli.project, toolName: "Bash",
                                      summary: "ls", createdAt: Date(), expiresAt: Date().addingTimeInterval(25))
        payload.approvals = [request]
        #expect(payload.summary(source: .any, project: "naby").state == .waiting)
        #expect(payload.pendingApprovals(source: .claudeCode, project: "naby").map(\.id) == ["r1"])
        #expect(payload.pendingApprovals(source: .claudeCode, project: "zerodeck").isEmpty)
        #expect(payload.summary(source: .any, project: "zerodeck").state == .busy)
    }

    // MARK: 권한 요청 훅

    @Test("훅 출력 JSON 정확한 문자열과 요약")
    func hookOutput() throws {
        #expect(PermissionHookOutput.allow == #"{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}"#)
        #expect(PermissionHookOutput.deny == #"{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"deny","message":"아이패드에서 거부했습니다."}}}"#)
        #expect(PermissionHookOutput.line(for: .none) == nil)
        // 출력은 올바른 JSON입니다.
        for line in [PermissionHookOutput.allow, PermissionHookOutput.deny] {
            #expect((try? JSONSerialization.jsonObject(with: Data(line.utf8))) != nil)
        }
        let input = try JSONDecoder().decode(PermissionHookInput.self, from: Data("""
        {"session_id":"s1","cwd":"/tmp/p","hook_event_name":"PermissionRequest","tool_name":"Bash",
         "tool_input":{"command":"\(String(repeating: "x", count: 200))"},"permission_suggestions":[]}
        """.utf8))
        #expect(input.sessionId == "s1")
        #expect(ApprovalSummary.summarize(toolName: "Bash", input: input.toolInput).count == 120)
        #expect(ApprovalSummary.summarize(toolName: "Edit", input: .object(["file_path": .string("/a/b.swift")])) == "/a/b.swift")
        #expect(ApprovalSummary.summarize(toolName: "WebFetch", input: .object(["url": .string("https://x")])) == #"{"url":"https:\/\/x"}"# ||
                ApprovalSummary.summarize(toolName: "WebFetch", input: .object(["url": .string("https://x")])).contains("https"))
    }

    @Test("훅: 에이전트 정보 파일이 없으면 바로 결정 없음")
    func hookWithoutAgent() async {
        let start = Date()
        let line = await PermissionHookClient.run(input: Data(#"{"session_id":"s","tool_name":"Bash","tool_input":{}}"#.utf8),
                                                  infoFileURL: tempDir().appendingPathComponent("none.json"))
        #expect(line == nil)
        #expect(Date().timeIntervalSince(start) < 1)
    }

    @Test("승인 대기: 결정, 시간 초과, 연결 끊김")
    func broker() async throws {
        let broker = ApprovalBroker()
        let input = PermissionHookInput(sessionId: "s", cwd: "/p", toolName: "Bash", toolInput: .object(["command": .string("rm -rf build")]))
        async let allowed = broker.submit(input, waitSec: 5, connectionId: "c1")
        try await Task.sleep(for: .milliseconds(100))
        let pending = broker.pending
        #expect(pending.count == 1)
        #expect(pending.first?.summary == "rm -rf build")
        #expect(broker.decide(requestId: pending[0].id, allow: true))
        #expect(await allowed == .allow)
        #expect(broker.pending.isEmpty)

        async let cancelled = broker.submit(input, waitSec: 5, connectionId: "c2")
        try await Task.sleep(for: .milliseconds(100))
        broker.cancel(connectionId: "c2")
        #expect(await cancelled == HookDecision.none)

        let timedOut = await broker.submit(input, waitSec: 1, connectionId: "c3")
        #expect(timedOut == HookDecision.none)
        #expect(!broker.decide(requestId: "missing", allow: false))
    }

    // MARK: 훅 등록

    @Test("훅 등록, 다시 등록, 해제: 다른 키와 다른 훅은 그대로, 백업 작성")
    func hookLinker() throws {
        let dir = tempDir()
        let url = dir.appendingPathComponent("settings.json")
        let original = """
        {
          "model": "opus",
          "permissions": {"allow": ["Bash(ls:*)"]},
          "hooks": {
            "SessionStart": [{"matcher": "", "hooks": [{"type": "command", "command": "echo hi"}]}]
          },
          "env": {"FOO": "1"}
        }
        """
        try Data(original.utf8).write(to: url)
        #expect(ClaudeHookLinker.status(settingsURL: url) == .notLinked)

        try ClaudeHookLinker.link(executablePath: "/Applications/zerodeck Agent.app/Contents/MacOS/zerodeck Agent", timeoutSec: 35, settingsURL: url)
        let backup = ClaudeHookLinker.backupURL(for: url)
        #expect(String(decoding: try Data(contentsOf: backup), as: UTF8.self) == original)
        var root = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        #expect(root["model"] as? String == "opus")
        #expect((root["env"] as? [String: String]) == ["FOO": "1"])
        #expect(((root["permissions"] as? [String: Any])?["allow"] as? [String]) == ["Bash(ls:*)"])
        var hooks = root["hooks"] as! [String: Any]
        #expect((hooks["SessionStart"] as? [Any])?.count == 1)
        var entries = hooks["PermissionRequest"] as! [[String: Any]]
        #expect(entries.count == 1)
        #expect(entries[0]["matcher"] as? String == "*")
        let hook = (entries[0]["hooks"] as! [[String: Any]])[0]
        #expect(hook["type"] as? String == "command")
        #expect(hook["command"] as? String == "'/Applications/zerodeck Agent.app/Contents/MacOS/zerodeck Agent' --hook permission-request")
        #expect(hook["timeout"] as? Int == 35)
        let status = ClaudeHookLinker.status(settingsURL: url)
        #expect(status.isLinked)
        #expect(!status.isStale(currentExecutablePath: "/Applications/zerodeck Agent.app/Contents/MacOS/zerodeck Agent"))
        #expect(status.isStale(currentExecutablePath: "/Users/me/Downloads/zerodeck Agent.app/Contents/MacOS/zerodeck Agent"))

        // 다시 등록하면 바꿉니다(두 개가 되지 않음). 다른 사람이 넣은 PermissionRequest 훅도 그대로입니다.
        hooks["PermissionRequest"] = entries + [["matcher": "Bash", "hooks": [["type": "command", "command": "other-tool"]]]]
        root["hooks"] = hooks
        try JSONSerialization.data(withJSONObject: root).write(to: url)
        try ClaudeHookLinker.link(executablePath: "/tmp/it's/agent", timeoutSec: 50, settingsURL: url)
        root = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        hooks = root["hooks"] as! [String: Any]
        entries = hooks["PermissionRequest"] as! [[String: Any]]
        #expect(entries.count == 2)
        let ours = entries.compactMap { ($0["hooks"] as? [[String: Any]])?.first?["command"] as? String }
        #expect(ours.contains("other-tool"))
        #expect(ours.contains("'/tmp/it'\\''s/agent' --hook permission-request"))
        if case .linked(_, let path) = ClaudeHookLinker.status(settingsURL: url) { #expect(path == "/tmp/it's/agent") }

        // 해제는 우리 훅만 지웁니다.
        try ClaudeHookLinker.unlink(settingsURL: url)
        root = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        hooks = root["hooks"] as! [String: Any]
        entries = hooks["PermissionRequest"] as! [[String: Any]]
        #expect(entries.count == 1)
        #expect(((entries[0]["hooks"] as? [[String: Any]])?.first?["command"] as? String) == "other-tool")
        #expect((hooks["SessionStart"] as? [Any])?.count == 1)
        #expect(root["model"] as? String == "opus")
        #expect(ClaudeHookLinker.status(settingsURL: url) == .notLinked)
    }

    @Test("훅 해제: 우리가 만든 빈 배열과 객체는 지움, 파일이 없으면 만듦")
    func hookLinkerCleansUp() throws {
        let url = tempDir().appendingPathComponent(".claude/settings.json")
        try ClaudeHookLinker.link(executablePath: "/x/agent", timeoutSec: 35, settingsURL: url)
        #expect(!FileManager.default.fileExists(atPath: ClaudeHookLinker.backupURL(for: url).path))
        try ClaudeHookLinker.unlink(settingsURL: url)
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        #expect(root.isEmpty)
        // 깨진 파일은 고치지 않고 오류를 냅니다.
        try Data("{ broken".utf8).write(to: url)
        #expect(throws: ClaudeHookLinkerError.invalidSettingsFile) {
            try ClaudeHookLinker.link(executablePath: "/x/agent", timeoutSec: 35, settingsURL: url)
        }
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
        hooks.agentExecutablePath = "/Applications/zerodeck Agent.app/Contents/MacOS/zerodeck Agent"
        hooks.claudeSettingsURL = dir.appendingPathComponent("claude-settings.json")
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
        #expect(status["hook"]?.objectValue?["linked"] == .bool(false))
        #expect(throws: DeckToolError.self) { try service.manageAIStatus(args: ["operation": .string("link_hook")]) }
        let linked = try service.manageAIStatus(args: ["operation": .string("link_hook"), "confirm": .bool(true)]).objectValue ?? [:]
        #expect(linked["hook"]?.objectValue?["linked"] == .bool(true))
        _ = try service.manageAIStatus(args: ["operation": .string("set"), "approvalWaitSec": .int(40), "approvalEnabled": .bool(false)])
        #expect(service.agentSettings.load().aiApproval == AIApprovalSettings(enabled: false, waitSec: 40))
        if case .linked(let command, _) = ClaudeHookLinker.status(settingsURL: hooks.claudeSettingsURL!) { #expect(command.contains("--hook permission-request")) }
        let raw = try JSONSerialization.jsonObject(with: Data(contentsOf: hooks.claudeSettingsURL!)) as! [String: Any]
        let timeout = (((raw["hooks"] as? [String: Any])?["PermissionRequest"] as? [[String: Any]])?.first?["hooks"] as? [[String: Any]])?.first?["timeout"] as? Int
        #expect(timeout == 50)
        #expect(throws: DeckToolError.self) { try service.manageAIStatus(args: ["operation": .string("set"), "approvalWaitSec": .int(500)]) }
        _ = try service.manageAIStatus(args: ["operation": .string("unlink_hook"), "confirm": .bool(true)])
        #expect(ClaudeHookLinker.status(settingsURL: hooks.claudeSettingsURL!) == .notLinked)

        let names = MCPToolCatalog.definitions.compactMap { $0.objectValue?["name"]?.stringValue }
        #expect(names.contains("zerodeck_manage_ai_status"))
    }
}
#endif
