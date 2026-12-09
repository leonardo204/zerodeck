#if os(macOS)
import Foundation
import Testing
@testable import ZeroDeckKit

/// 1.0.15에서 늘어난 MCP 도구: 즉시 실행·검사, 맥 정보, 이용 기록, 설정 관리, 일괄 편집, 진단, 사용자 앱 묶음, 안내
@Suite("MCP 확장 도구")
struct MCPExtendedToolsTests {
    func tempDir() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("zd-mcpx-\(UUID().uuidString)", isDirectory: true)
    }

    final class Box<T>: @unchecked Sendable {
        private let lock = NSLock()
        private var _value: T
        init(_ v: T) { _value = v }
        var value: T {
            get { lock.withLock { _value } }
            set { lock.withLock { _value = newValue } }
        }
    }

    func o(_ v: JSONValue) -> [String: JSONValue] { v.objectValue ?? [:] }

    static let apps = [
        AppDetail(name: "Safari", bundleId: "com.apple.Safari", path: "/Applications/Safari.app"),
        AppDetail(name: "계산기", bundleId: "com.apple.calculator", path: "/System/Applications/Calculator.app"),
        AppDetail(name: "Slack", bundleId: "com.tinyspeck.slackmacgap", path: "/Applications/Slack.app"),
    ]

    func makeService(dir: URL? = nil, hooks: AgentHostHooks? = nil, usage: UsageTracker? = nil,
                     shortcuts: [String] = ["집중 모드", "회의 시작"], historyLimit: Int = 30) -> (ConfigStore, DeckToolService) {
        let store = ConfigStore(directory: dir ?? tempDir())
        store.historyLimit = historyLimit
        var h = hooks ?? AgentHostHooks(agentVersion: "test")
        if hooks == nil {
            h.installedApps = { Self.apps }
            h.appPath = { id in Self.apps.first { $0.bundleId == id }?.path }
        }
        let service = DeckToolService(configStore: store,
                                      appsProvider: { Self.apps.map { AppInfo(name: $0.name, bundleId: $0.bundleId) } },
                                      shortcutsProvider: { shortcuts },
                                      host: h, usageTracker: usage)
        return (store, service)
    }

    // MARK: 동작 검사와 실행

    @Test("동작 검사: 정상, 없는 앱, 잘못된 키, 없는 단축어, 없는 파일, 없는 페이지, 확인 필요")
    func actionCheck() async throws {
        let (_, service) = makeService()
        let ok = o(try await service.action(args: ["operation": .string("check"),
                                                   "action": .object(["type": .string("app.open"), "bundleId": .string("com.apple.Safari")])]))
        #expect(ok["valid"]?.boolValue == true)
        #expect(ok["needsConfirm"]?.boolValue == false)
        #expect(ok["summary"]?.stringValue == "Safari 열기")

        let missingApp = o(try await service.action(args: ["operation": .string("check"),
                                                           "action": .object(["type": .string("app.open"), "bundleId": .string("com.example.none")])]))
        #expect(missingApp["valid"]?.boolValue == false)
        #expect(missingApp["errors"]?.arrayValue?.first?.stringValue?.contains("찾지 못했습니다") == true)

        let badKey = o(try await service.action(args: ["operation": .string("check"),
                                                       "action": .object(["type": .string("hotkey"), "key": .string("enter"),
                                                                          "target": .object(["bundleId": .string("com.apple.Safari")])])]))
        #expect(badKey["valid"]?.boolValue == false)
        #expect(badKey["errors"]?.arrayValue?.first?.stringValue?.contains("return") == true)
        #expect(badKey["needsConfirm"]?.boolValue == true)

        // 대문자 키 이름도 받고, 대상 앱이 없으면 앞 앱으로 들어간다고 알립니다.
        let upper = o(try await service.action(args: ["operation": .string("check"),
                                                      "action": .object(["type": .string("hotkey"), "key": .string("T"), "modifiers": .array([.string("cmd")])])]))
        #expect(upper["valid"]?.boolValue == true)
        #expect(upper["warnings"]?.arrayValue?.contains { $0.stringValue?.contains("앞에 있는 앱") == true } == true)
        let unknown = o(try await service.action(args: ["operation": .string("check"),
                                                        "action": .object(["type": .string("hotkey"), "key": .string("retrun")])]))
        #expect(unknown["errors"]?.arrayValue?.first?.stringValue?.contains("return") == true)

        let shortcut = o(try await service.action(args: ["operation": .string("check"),
                                                         "action": .object(["type": .string("shortcut"), "name": .string("회의 시작하기")])]))
        #expect(shortcut["valid"]?.boolValue == false)
        #expect(shortcut["errors"]?.arrayValue?.first?.stringValue?.contains("회의 시작") == true)

        let path = o(try await service.action(args: ["operation": .string("check"),
                                                     "action": .object(["type": .string("open.path"), "path": .string("/nonexistent/zd-\(UUID().uuidString)")])]))
        #expect(path["valid"]?.boolValue == false)

        let page = o(try await service.action(args: ["operation": .string("check"),
                                                     "action": .object(["type": .string("page"), "pageId": .string(UUID().uuidString)])]))
        #expect(page["valid"]?.boolValue == false)
        #expect(page["runnableOnMac"]?.boolValue == false)

        let lock = o(try await service.action(args: ["operation": .string("check"),
                                                     "action": .object(["type": .string("system"), "command": .string("lockScreen")])]))
        #expect(lock["valid"]?.boolValue == true)
        #expect(lock["needsConfirm"]?.boolValue == true)

        let seq = o(try await service.action(args: ["operation": .string("check"), "action": .object([
            "type": .string("sequence"),
            "steps": .array([
                .object(["action": .object(["type": .string("app.open"), "bundleId": .string("com.apple.Safari")]), "delayMs": .int(100)]),
                .object(["action": .object(["type": .string("hotkey"), "key": .string("nokey")]), "delayMs": .int(0)])
            ])
        ])]))
        #expect(seq["valid"]?.boolValue == false)
        #expect(seq["errors"]?.arrayValue?.first?.stringValue?.contains("steps[1]") == true)

        // 형식이 틀린 동작은 검사 결과로 돌려줍니다.
        let malformed = o(try await service.action(args: ["operation": .string("check"), "action": .object(["type": .string("teleport")])]))
        #expect(malformed["valid"]?.boolValue == false)

        await #expect(throws: DeckToolError.self) {
            _ = try await service.action(args: ["operation": .string("fly")])
        }
    }

    @Test("동작 실행: 실행기 호출, 확인 필요 동작은 confirm 없으면 거절, 저장된 버튼 실행, 에이전트 없으면 오류")
    func actionRun() async throws {
        let ran = Box<[Action]>([])
        var hooks = AgentHostHooks(agentVersion: "test")
        hooks.installedApps = { Self.apps }
        hooks.runAction = { action in
            ran.value.append(action)
            return ActionResultPayload(ok: true, elapsedMs: 3)
        }
        let (_, service) = makeService(hooks: hooks)

        let result = o(try await service.action(args: ["action": .object(["type": .string("app.open"), "bundleId": .string("com.apple.calculator")])]))
        #expect(result["ok"]?.boolValue == true)
        #expect(ran.value == [.appOpen(bundleId: "com.apple.calculator")])

        await #expect(throws: DeckToolError.self) {
            _ = try await service.action(args: ["action": .object(["type": .string("system"), "command": .string("lockScreen")])])
        }
        #expect(ran.value.count == 1)
        _ = try await service.action(args: ["action": .object(["type": .string("system"), "command": .string("lockScreen")]),
                                            "confirm": .bool(true)])
        #expect(ran.value.last == .system(.lockScreen))

        // 오류가 있는 동작은 실행하지 않습니다.
        await #expect(throws: DeckToolError.self) {
            _ = try await service.action(args: ["action": .object(["type": .string("app.open"), "bundleId": .string("com.example.none")])])
        }
        #expect(ran.value.count == 2)

        // 저장된 버튼(기본 설정의 고정 버튼 등)을 이름으로 실행
        _ = try service.addButton(args: ["title": .string("사파리 테스트"), "pageNameOrId": .string("앱"),
                                         "action": .object(["type": .string("app.open"), "bundleId": .string("com.apple.Safari")])])
        let byButton = o(try await service.action(args: ["buttonIdOrTitle": .string("사파리 테스트")]))
        #expect(byButton["button"]?.objectValue?["title"]?.stringValue == "사파리 테스트")
        #expect(ran.value.last == .appOpen(bundleId: "com.apple.Safari"))

        // 실행 실패 결과를 안내 문구로 돌려줍니다.
        var failing = hooks
        failing.runAction = { _ in ActionResultPayload(ok: false, errorCode: .permissionAccessibility, elapsedMs: 1) }
        let (_, failService) = makeService(hooks: failing)
        let failed = o(try await failService.action(args: ["action": .object(["type": .string("media"), "command": .string("next")])]))
        #expect(failed["ok"]?.boolValue == false)
        #expect(failed["errorCode"]?.stringValue == "E_PERMISSION_ACCESSIBILITY")

        let (_, noHost) = makeService(hooks: AgentHostHooks(agentVersion: "test"))
        await #expect(throws: DeckToolError.self) {
            _ = try await noHost.action(args: ["action": .object(["type": .string("media"), "command": .string("next")])])
        }
    }

    // MARK: 맥 정보

    @Test("맥 정보: 앱, Dock, 실행 중, 앞 앱, 단축어, 키, 상태, 메뉴, 오류")
    func macInfo() async throws {
        var hooks = AgentHostHooks(agentVersion: "test")
        hooks.installedApps = { Self.apps }
        hooks.dockApps = { [AppInfo(name: "Safari", bundleId: "com.apple.Safari")] }
        hooks.runningApps = { [RunningAppInfo(name: "Slack", bundleId: "com.tinyspeck.slackmacgap", pid: 42, active: true, hidden: false)] }
        hooks.frontApp = { FrontApp(bundleId: "com.tinyspeck.slackmacgap", name: "Slack") }
        hooks.systemStats = {
            SystemStatsPayload(cpu: 91, memUsed: 8 << 30, memTotal: 16 << 30, netIn: 2048, netOut: 0,
                               diskUsed: 950, diskTotal: 1000, uptimeSec: 90_000, batteryPercent: 50, batteryCharging: false,
                               load1: 4, cpuCores: 8)
        }
        hooks.menuTree = { bundleId, depth, _ in .object(["app": .string(bundleId ?? "front"), "depth": .int(depth)]) }
        let (_, service) = makeService(hooks: hooks)

        let apps = o(try await service.macInfo(args: ["operation": .string("apps"), "query": .string("slack")]))
        #expect(apps["total"]?.intValue == 1)
        #expect(apps["apps"]?.arrayValue?.first?.objectValue?["path"]?.stringValue == "/Applications/Slack.app")
        #expect(o(try await service.macInfo(args: ["operation": .string("dock")]))["apps"]?.arrayValue?.count == 1)
        #expect(o(try await service.macInfo(args: ["operation": .string("running")]))["apps"]?.arrayValue?.first?.objectValue?["pid"]?.intValue == 42)
        let front = o(try await service.macInfo(args: ["operation": .string("front")]))
        #expect(front["app"]?.objectValue?["bundleId"]?.stringValue == "com.tinyspeck.slackmacgap")
        #expect(front["currentTabSource"] != nil)
        #expect(o(try await service.macInfo(args: ["operation": .string("shortcuts"), "query": .string("회의")]))["total"]?.intValue == 1)
        let keys = o(try await service.macInfo(args: ["operation": .string("keys")]))
        #expect(keys["function"]?.arrayValue?.first?.stringValue == "f1")
        #expect(keys["modifiers"]?.arrayValue?.count == KeyModifier.allCases.count)
        let stats = o(try await service.macInfo(args: ["operation": .string("stats")]))
        let items = stats["items"]?.objectValue ?? [:]
        #expect(items["cpu"]?.objectValue?["level"]?.stringValue == "warning")
        #expect(items["disk"]?.objectValue?["level"]?.stringValue == "critical")
        #expect(items["load"]?.objectValue?["perCore"]?.doubleValue == 0.5)
        #expect(stats["culpritAlerting"]?.arrayValue?.contains(.string("cpu")) == true)
        let menu = o(try await service.macInfo(args: ["operation": .string("menu"), "bundleId": .string("com.apple.Safari"), "maxDepth": .int(9)]))
        #expect(menu["depth"]?.intValue == 6)

        let (_, bare) = makeService(hooks: AgentHostHooks(agentVersion: "test"))
        await #expect(throws: DeckToolError.self) { _ = try await bare.macInfo(args: ["operation": .string("dock")]) }
        await #expect(throws: DeckToolError.self) { _ = try await bare.macInfo(args: ["operation": .string("menu")]) }
        await #expect(throws: DeckToolError.self) { _ = try await bare.macInfo(args: ["operation": .string("stats")]) }
        await #expect(throws: DeckToolError.self) { _ = try await service.macInfo(args: ["operation": .string("weather")]) }
    }

    @Test("메뉴 단축키 해석: 보조 키 값과 키 이름")
    func menuKeyParsing() {
        #expect(MenuReader.modifiers(fromAX: 0) == [.cmd])
        #expect(MenuReader.modifiers(fromAX: 1) == [.shift, .cmd])
        #expect(MenuReader.modifiers(fromAX: 8 | 4 | 16) == [.control, .fn])
        #expect(MenuReader.keyName(cmdChar: "T", virtualKey: nil) == "t")
        #expect(MenuReader.keyName(cmdChar: nil, virtualKey: 0x7B) == "left")
        #expect(MenuReader.keyName(cmdChar: "☃", virtualKey: nil) == nil)
    }

    // MARK: 이용 기록

    @Test("이용 기록: 조회, 제외, 고정, 반감 주기, 점수 지우기, 전체 지우기 확인")
    func usageTools() throws {
        let tracker = UsageTracker(fileURL: nil)
        let t0 = Date()
        tracker.frontChanged(bundleId: "com.apple.Safari", name: "Safari", at: t0.addingTimeInterval(-600))
        tracker.frontChanged(bundleId: "com.game.fun", name: "게임", at: t0.addingTimeInterval(-300))
        tracker.frontChanged(bundleId: "com.apple.Safari", name: "Safari", at: t0.addingTimeInterval(-60))
        let buttonId = UUID()
        tracker.buttonPressed(buttonId)
        let changed = Box(0)
        var hooks = AgentHostHooks(agentVersion: "test")
        hooks.installedApps = { Self.apps }
        hooks.onUsageChanged = { changed.value += 1 }
        let (_, service) = makeService(hooks: hooks, usage: tracker)

        let got = o(try service.manageUsage(args: [:]))
        #expect(got["totalApps"]?.intValue == 2)
        #expect(got["apps"]?.arrayValue?.first?.objectValue?["bundleId"]?.stringValue == "com.apple.Safari")

        _ = try service.manageUsage(args: ["operation": .string("exclude"), "bundleIds": .array([.string("com.game.fun")])])
        #expect(!tracker.payload().apps.contains { $0.bundleId == "com.game.fun" })
        // 제외한 앱은 앞으로 와도 기록하지 않습니다.
        let gameBefore = tracker.snapshot().apps["com.game.fun"]?.value
        tracker.frontChanged(bundleId: "com.game.fun", name: "게임")
        #expect(tracker.snapshot().apps["com.game.fun"]?.value == gameBefore)

        _ = try service.manageUsage(args: ["operation": .string("pin"), "bundleId": .string("com.tinyspeck.slackmacgap"), "weight": .double(500)])
        #expect(tracker.payload().apps.first?.bundleId == "com.tinyspeck.slackmacgap")
        #expect(tracker.payload().apps.first?.name == "Slack")
        _ = try service.manageUsage(args: ["operation": .string("unpin"), "bundleIds": .array([.string("com.tinyspeck.slackmacgap")])])
        #expect(tracker.payload().apps.first?.bundleId == "com.apple.Safari")

        _ = try service.manageUsage(args: ["operation": .string("set"), "halfLifeDays": .double(14)])
        #expect(tracker.personalization.halfLifeDays == 14)
        #expect(throws: DeckToolError.self) { _ = try service.manageUsage(args: ["operation": .string("set"), "halfLifeDays": .double(0)]) }
        #expect(throws: DeckToolError.self) { _ = try service.manageUsage(args: ["operation": .string("pin"), "bundleId": .string("com.example.none")]) }
        #expect(throws: DeckToolError.self) { _ = try service.manageUsage(args: ["operation": .string("pin"), "bundleId": .string("com.apple.Safari"), "weight": .double(5000)]) }

        let resetApp = o(try service.manageUsage(args: ["operation": .string("reset_app"), "bundleIds": .array([.string("com.apple.Safari")])]))
        #expect(resetApp["removed"]?.intValue == 1)
        let resetButton = o(try service.manageUsage(args: ["operation": .string("reset_button"), "buttonIdOrTitle": .string(buttonId.uuidString)]))
        #expect(resetButton["removed"]?.intValue == 1)
        #expect(throws: DeckToolError.self) { _ = try service.manageUsage(args: ["operation": .string("reset_all")]) }
        _ = try service.manageUsage(args: ["operation": .string("reset_all"), "confirm": .bool(true)])
        #expect(tracker.snapshot().apps.isEmpty)
        #expect(changed.value >= 6)

        // 개인화 설정은 agent-settings.json에 남고 config.json에는 들어가지 않습니다.
        let settings = service.agentSettings.load()
        #expect(settings.usage.halfLifeDays == 14)
        #expect(settings.usage.excludedApps == ["com.game.fun"])

        let (_, noTracker) = makeService()
        #expect(throws: DeckToolError.self) { _ = try noTracker.manageUsage(args: [:]) }
        #expect(throws: DeckToolError.self) { _ = try service.manageUsage(args: ["operation": .string("boost")]) }
    }

    // MARK: 설정 관리

    @Test("설정 관리: 백업, 목록, 복원(자동 백업), 삭제, 잘못된 이름")
    func backupRestore() throws {
        let (store, service) = makeService()
        let original = try store.loadOrCreate()
        let made = o(try service.manageConfig(args: ["operation": .string("backup"), "note": .string("처음")]))
        let name = try #require(made["name"]?.stringValue)
        #expect(name.hasPrefix("config-"))

        _ = try service.addButton(args: ["title": .string("임시 버튼"), "action": .object(["type": .string("media"), "command": .string("next")])])
        #expect(try store.loadOrCreate().profiles != original.profiles)

        let restored = o(try service.manageConfig(args: ["operation": .string("restore"), "name": .string(name)]))
        #expect(restored["ok"]?.boolValue == true)
        #expect(try store.loadOrCreate().profiles == original.profiles)
        #expect(restored["changes"]?.objectValue?["removed"]?.intValue == 1)
        let list = o(try service.manageConfig(args: ["operation": .string("list_backups")]))
        #expect(list["backups"]?.arrayValue?.count == 2) // 처음 + 복원 전 자동 백업
        #expect(list["backups"]?.arrayValue?.contains { $0.objectValue?["note"]?.stringValue == "처음" } == true)

        _ = try service.manageConfig(args: ["operation": .string("delete_backup"), "name": .string(name)])
        #expect(o(try service.manageConfig(args: ["operation": .string("list_backups")]))["backups"]?.arrayValue?.count == 1)
        #expect(throws: DeckToolError.self) { _ = try service.manageConfig(args: ["operation": .string("restore"), "name": .string("../config.json")]) }
        #expect(throws: DeckToolError.self) { _ = try service.manageConfig(args: ["operation": .string("restore"), "name": .string("nope.json")]) }
        #expect(throws: DeckToolError.self) { _ = try service.manageConfig(args: ["operation": .string("restore")]) }
        #expect(throws: DeckToolError.self) { _ = try service.manageConfig(args: ["operation": .string("explode")]) }

        // config.json 그대로인 파일도 복원합니다.
        let plain = store.backupsURL.appendingPathComponent("plain.json")
        try JSONEncoder().encode(original).write(to: plain)
        let plainRestored = o(try service.manageConfig(args: ["operation": .string("restore"), "name": .string("plain")]))
        #expect(plainRestored["ok"]?.boolValue == true)
    }

    @Test("설정 관리: 검사와 자동 수리(ID 중복, 고정 버튼 초과, 없는 이미지, 페이지 없는 프로필, 앱 중복 연결)")
    func validateRepair() throws {
        let dir = tempDir()
        var config = DefaultConfig.make()
        let dupId = UUID()
        let b1 = DeckButton(id: dupId, title: "가", icon: .symbol("a"), style: ButtonStyle(colorIndex: 0), action: .media(.next))
        let b2 = DeckButton(id: dupId, title: "나", icon: .image(sha256: "deadbeef"), style: ButtonStyle(colorIndex: 0), action: .media(.next))
        config.profiles[0].pages[0].items += [.button(b1), .button(b2), .newSpacer(), .newSpacer()]
        config.pinned = (0..<10).map { DeckButton(title: "고정\($0)", icon: .symbol("star"), style: ButtonStyle(colorIndex: 0), action: .media(.next)) }
        config.profiles.append(Profile(name: "빈 프로필", bundleIds: ["com.x"], pages: []))
        config.profiles.append(Profile(name: "겹침", bundleIds: ["com.x"], pages: [Page(name: "p", items: [])]))
        config.profiles.append(Profile(name: "깨진 링크", pages: [Page(name: "q", items: [
            .button(DeckButton(title: "가기", icon: .symbol("arrow.right"), style: ButtonStyle(colorIndex: 0), action: .page(pageId: UUID())))
        ])]))
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try JSONEncoder().encode(config).write(to: dir.appendingPathComponent("config.json"))
        let (store, service) = makeService(dir: dir)

        let checked = o(try service.manageConfig(args: ["operation": .string("validate")]))
        #expect(checked["ok"]?.boolValue == false)
        let codes = Set((checked["issues"]?.arrayValue ?? []).compactMap { $0.objectValue?["code"]?.stringValue })
        #expect(codes.isSuperset(of: ["duplicate_id", "too_many_pinned", "missing_image", "profile_without_pages", "bundle_conflict", "broken_page_link", "trailing_spacers", "empty_page"]))

        let repaired = o(try service.manageConfig(args: ["operation": .string("repair")]))
        #expect(repaired["changed"]?.boolValue == true)
        let after = try store.loadOrCreate()
        #expect(after.pinned.count == DeckConfig.maxPinned)
        #expect(after.profiles.allSatisfy { !$0.pages.isEmpty })
        #expect(after.profiles.filter { $0.bundleIds.contains("com.x") }.count == 1)
        let remaining = ConfigDoctor.check(after, imageExists: { _ in false })
        #expect(!remaining.contains { $0.code == "duplicate_id" || $0.code == "missing_image" })
        // 고칠 수 없는 문제(없는 페이지로 가는 버튼)는 남습니다.
        #expect(remaining.contains { $0.code == "broken_page_link" })

        let again = o(try service.manageConfig(args: ["operation": .string("repair")]))
        #expect(again["changed"]?.boolValue == false)
    }

    @Test("설정 관리: 변경 이력, 비교, 되돌리기 연속, 이력 번호로 복원, 보관 개수")
    func historyUndo() throws {
        let (store, service) = makeService(historyLimit: 30)
        let s0 = try store.loadOrCreate()
        _ = try service.addButton(args: ["title": .string("하나"), "action": .object(["type": .string("media"), "command": .string("next")])])
        let s1 = try store.loadOrCreate()
        _ = try service.addButton(args: ["title": .string("둘"), "action": .object(["type": .string("media"), "command": .string("next")])])

        let history = o(try service.manageConfig(args: ["operation": .string("history")]))
        let entries = history["entries"]?.arrayValue ?? []
        #expect(entries.count == 2)
        #expect(entries.first?.objectValue?["source"]?.stringValue == "Claude Code")
        #expect(entries.first?.objectValue?["changes"]?.objectValue?["added"]?.intValue == 1)

        let diff = o(try service.manageConfig(args: ["operation": .string("diff"), "version": .int(s0.version)]))
        #expect(diff["changes"]?.objectValue?["added"]?.intValue == 2)

        _ = try service.manageConfig(args: ["operation": .string("undo")])
        #expect(try store.loadOrCreate().profiles == s1.profiles)
        _ = try service.manageConfig(args: ["operation": .string("undo")])
        #expect(try store.loadOrCreate().profiles == s0.profiles)
        #expect(throws: DeckToolError.self) { _ = try service.manageConfig(args: ["operation": .string("undo")]) }

        // 이력 번호로 그때 상태(하나만 추가된 상태)로
        _ = try service.manageConfig(args: ["operation": .string("restore_version"), "version": .int(s1.version)])
        #expect(try store.loadOrCreate().profiles == s1.profiles)
        // 일반 저장 뒤 되돌리기는 그 저장 직전으로
        _ = try service.manageConfig(args: ["operation": .string("undo")])
        #expect(try store.loadOrCreate().profiles == s0.profiles)

        #expect(throws: DeckToolError.self) { _ = try service.manageConfig(args: ["operation": .string("restore_version"), "version": .int(99_999)]) }
        #expect(throws: DeckToolError.self) { _ = try service.manageConfig(args: ["operation": .string("diff")]) }
        #expect(throws: DeckToolError.self) { _ = try service.manageConfig(args: ["operation": .string("set_history_limit"), "limit": .int(1)]) }

        _ = try service.manageConfig(args: ["operation": .string("set_history_limit"), "limit": .int(5)])
        for i in 0..<8 {
            _ = try service.addButton(args: ["title": .string("반복\(i)"), "action": .object(["type": .string("media"), "command": .string("next")])])
        }
        #expect(store.history().count == 5)
        #expect(service.agentSettings.load().historyLimit == 5)

        // 이력이 꺼진 저장소에서는 되돌리기 안내
        let (_, noHistory) = makeService(historyLimit: 0)
        #expect(throws: DeckToolError.self) { _ = try noHistory.manageConfig(args: ["operation": .string("undo")]) }
    }

    // MARK: 일괄 편집과 페이지 복제

    @Test("일괄 편집: 추가, 수정, 복사, 이동, 삭제를 한 번에, 하나라도 실패하면 저장 안 함")
    func bulkEdit() throws {
        let (store, service) = makeService()
        _ = try service.addButtons(args: ["buttons": .array([
            .object(["title": .string("A"), "pageNameOrId": .string("앱"), "action": .object(["type": .string("media"), "command": .string("next")])]),
            .object(["title": .string("B"), "pageNameOrId": .string("앱"), "action": .object(["type": .string("media"), "command": .string("next")])])
        ])])
        let before = try store.loadOrCreate().version
        let result = o(try service.bulkEdit(args: ["items": .array([
            .object(["operation": .string("add"), "title": .string("C"), "pageNameOrId": .string("앱"), "action": .object(["type": .string("media"), "command": .string("previous")])]),
            .object(["operation": .string("update"), "buttonIdOrTitle": .string("A"), "pageNameOrId": .string("앱"), "color": .string("초록")]),
            .object(["operation": .string("copy"), "buttonIdOrTitle": .string("A"), "pageNameOrId": .string("앱"), "toPageNameOrId": .string("회의")]),
            .object(["operation": .string("move"), "buttonIdOrTitle": .string("B"), "pageNameOrId": .string("앱"), "toPinned": .bool(false), "toPageNameOrId": .string("미디어")]),
            .object(["operation": .string("delete"), "buttonIdOrTitle": .string("C"), "pageNameOrId": .string("앱")])
        ])]))
        #expect(result["count"]?.intValue == 5)
        let config = try store.loadOrCreate()
        #expect(config.version == before + 1)
        func titles(_ page: String) -> [String] {
            config.defaultProfile!.pages.first { $0.name == page }!.items.compactMap { if case .button(let b) = $0 { b.title } else { nil } }
        }
        #expect(titles("회의").contains("A"))
        #expect(titles("미디어").contains("B"))
        #expect(!titles("앱").contains("B"))
        #expect(!titles("앱").contains("C"))
        let a = config.defaultProfile!.pages.first { $0.name == "앱" }!.items.first { if case .button(let b) = $0 { b.title == "A" } else { false } }
        if case .button(let b)? = a { #expect(b.style.colorIndex == 4) }
        // 복사본은 새 ID
        let copyId = config.defaultProfile!.pages.first { $0.name == "회의" }!.items.compactMap { if case .button(let b) = $0, b.title == "A" { b.id } else { nil } }.first
        #expect(copyId != a?.id)

        let version = config.version
        #expect(throws: DeckToolError.self) {
            _ = try service.bulkEdit(args: ["items": .array([
                .object(["operation": .string("delete"), "buttonIdOrTitle": .string("A"), "pageNameOrId": .string("앱")]),
                .object(["operation": .string("delete"), "buttonIdOrTitle": .string("없는 버튼")])
            ])])
        }
        #expect(try store.loadOrCreate().version == version)
        #expect(throws: DeckToolError.self) { _ = try service.bulkEdit(args: ["items": .array([.object(["buttonIdOrTitle": .string("A")])])]) }
        #expect(throws: DeckToolError.self) { _ = try service.bulkEdit(args: [:]) }
    }

    @Test("페이지 복제와 다른 페이지로 버튼 전체 복사")
    func pageDuplicateCopy() throws {
        let (store, service) = makeService()
        let before = try store.loadOrCreate()
        let meeting = before.defaultProfile!.pages.first { $0.name == "회의" }!
        let dup = o(try service.managePage(args: ["operation": .string("duplicate"), "pageNameOrId": .string("회의"), "name": .string("회의 2")]))
        #expect(dup["page"]?.objectValue?["name"]?.stringValue == "회의 2")
        let after = try store.loadOrCreate()
        let pages = after.defaultProfile!.pages
        let idx = pages.firstIndex { $0.name == "회의" }!
        #expect(pages[idx + 1].name == "회의 2")
        #expect(pages[idx + 1].items.count == meeting.items.count)
        #expect(Set(pages[idx + 1].items.map(\.id)).isDisjoint(with: Set(meeting.items.map(\.id))))

        _ = try service.manageProfile(args: ["operation": .string("add"), "name": .string("복사 대상")])
        let copied = o(try service.managePage(args: ["operation": .string("copy_items"), "pageNameOrId": .string("회의"),
                                                     "toProfileNameOrId": .string("복사 대상"), "toPageNameOrId": .string("버튼")]))
        #expect(copied["copiedCount"]?.intValue == meeting.items.filter { !$0.isSpacer }.count)
        #expect(throws: DeckToolError.self) {
            _ = try service.managePage(args: ["operation": .string("copy_items"), "pageNameOrId": .string("회의"), "toPageNameOrId": .string("회의")])
        }
        #expect(throws: DeckToolError.self) { _ = try service.managePage(args: ["operation": .string("duplicate"), "pageNameOrId": .string("없는 페이지")]) }
    }

    // MARK: 원인 앱 제외 목록

    @Test("원인 앱 제외 목록: 조회, 추가, 빼기, 기본값으로, 기본 제외 앱은 못 뺌, 분석에 반영")
    func culpritExclusions() throws {
        let applied = Box<AgentSettings?>(nil)
        var hooks = AgentHostHooks(agentVersion: "test")
        hooks.onAgentSettingsChanged = { applied.value = $0 }
        let (store, service) = makeService(hooks: hooks)
        let versionBefore = try store.loadOrCreate().version

        let listed = o(try service.manageCulpritApps(args: ["operation": .string("list_exclusions")]))
        #expect(listed["programsCustomized"]?.boolValue == false)
        #expect(listed["programs"]?.arrayValue?.contains(.string("kernel_task")) == true)

        _ = try service.manageCulpritApps(args: ["operation": .string("add_exclusions"), "programs": .array([.string("mds_stores")]),
                                                 "bundleIds": .array([.string("com.docker.docker")])])
        var e = service.agentSettings.load().culprit
        #expect(e.effectivePrograms.contains("mds_stores") && e.effectivePrograms.contains("kernel_task"))
        #expect(e.effectiveApps.contains("com.docker.docker"))
        #expect(applied.value?.culprit.apps == ["com.docker.docker"])

        _ = try service.manageCulpritApps(args: ["operation": .string("remove_exclusions"), "programs": .array([.string("kernel_task")])])
        e = service.agentSettings.load().culprit
        #expect(!e.effectivePrograms.contains("kernel_task"))
        #expect(throws: DeckToolError.self) {
            _ = try service.manageCulpritApps(args: ["operation": .string("remove_exclusions"), "bundleIds": .array([.string("com.leonardo204.zerodeck.agent")])])
        }
        #expect(throws: DeckToolError.self) { _ = try service.manageCulpritApps(args: ["operation": .string("add_exclusions")]) }
        _ = try service.manageCulpritApps(args: ["operation": .string("reset_exclusions")])
        #expect(service.agentSettings.load().culprit == CulpritExclusions())
        // 제외 목록은 config.json을 바꾸지 않습니다.
        #expect(try store.loadOrCreate().version == versionBefore)

        // 분석: 지정한 프로그램 이름만 제외
        let samples = [ProcessSample(pid: 10, ppid: 1, path: "/usr/libexec/kernel_task", cpuTimeNs: 2_000_000_000, residentBytes: 1),
                       ProcessSample(pid: 11, ppid: 1, path: "/usr/bin/mds_stores", cpuTimeNs: 1_000_000_000, residentBytes: 1)]
        let prev: [Int32: UInt64] = [10: 0, 11: 0]
        let defaultGroups = CulpritFinder.analyze(previous: prev, current: samples, elapsed: 1, resolve: { _ in nil }).groups
        #expect(defaultGroups.map(\.name) == ["mds_stores"])
        let custom = CulpritFinder.analyze(previous: prev, current: samples, elapsed: 1, ignoredPrograms: ["mds_stores"], resolve: { _ in nil }).groups
        #expect(custom.map(\.name) == ["kernel_task"])
    }

    // MARK: 사용자 앱 묶음

    @Test("사용자 앱 묶음: 만들기, 목록, 프로필에 적용, 내장 복사, 내보내기와 가져오기, 삭제, 오류")
    func userPresets() throws {
        let (store, service) = makeService()
        _ = try service.manageUserPresets(args: [
            "operation": .string("create"), "bundleId": .string("com.apple.Safari"),
            "buttons": .array([
                .object(["title": .string("새 탭"), "action": .object(["type": .string("hotkey"), "key": .string("t"), "modifiers": .array([.string("cmd")])])]),
                .object(["title": .string("닫기"), "action": .object(["type": .string("hotkey"), "key": .string("w"), "modifiers": .array([.string("cmd")])])])
            ])
        ])
        let list = o(try service.manageUserPresets(args: [:]))
        #expect(list["presets"]?.arrayValue?.first?.objectValue?["name"]?.stringValue == "Safari")
        #expect(o(try service.listAppPresets(bundleId: nil))["userPresets"]?.arrayValue?.count == 1)

        let applied = o(try service.manageUserPresets(args: ["operation": .string("apply"), "bundleId": .string("com.apple.Safari")]))
        #expect(applied["presetSource"]?.stringValue == "user")
        #expect(applied["addedCount"]?.intValue == 2)
        let config = try store.loadOrCreate()
        let safariProfile = try #require(config.profiles.first { $0.id != config.defaultProfileId && $0.bundleIds.contains("com.apple.Safari") })
        #expect(safariProfile.pages[0].items.contains { if case .button(let b) = $0 { b.title == "새 탭" } else { false } })

        let exported = o(try service.manageUserPresets(args: ["operation": .string("export"), "bundleId": .string("com.apple.Safari")]))
        let json = try #require(exported["json"]?.stringValue)
        _ = try service.manageUserPresets(args: ["operation": .string("delete"), "bundleId": .string("com.apple.Safari")])
        #expect(service.agentSettings.load().userPresets.isEmpty)
        _ = try service.manageUserPresets(args: ["operation": .string("import"), "json": .string(json)])
        #expect(service.agentSettings.load().userPresets.first?.items.count == 2)

        let builtinId = try #require(AppButtonCatalog.bundleIds.sorted().first)
        _ = try service.manageUserPresets(args: ["operation": .string("copy_builtin"), "bundleId": .string(builtinId)])
        #expect(service.agentSettings.load().userPresets.contains { $0.bundleId == builtinId })

        _ = try service.manageUserPresets(args: ["operation": .string("save_from_profile"), "profileNameOrId": .string("com.apple.Safari"),
                                                 "bundleId": .string("com.apple.Safari"), "name": .string("내 사파리")])
        #expect(service.agentSettings.load().userPresets.first { $0.bundleId == "com.apple.Safari" }?.name == "내 사파리")

        #expect(throws: DeckToolError.self) { _ = try service.manageUserPresets(args: ["operation": .string("create"), "bundleId": .string("x")]) }
        #expect(throws: DeckToolError.self) {
            _ = try service.manageUserPresets(args: ["operation": .string("create"), "bundleId": .string("x"),
                                                     "buttons": .array([.object(["title": .string("나쁜"), "action": .object(["type": .string("hotkey"), "key": .string("nokey")])])])])
        }
        #expect(throws: DeckToolError.self) { _ = try service.manageUserPresets(args: ["operation": .string("delete"), "bundleId": .string("com.none")]) }
        #expect(throws: DeckToolError.self) { _ = try service.manageUserPresets(args: ["operation": .string("import"), "json": .string("{}")]) }
        #expect(throws: DeckToolError.self) { _ = try service.importAppPreset(args: ["bundleId": .string("com.none"), "source": .string("user")]) }
        #expect(throws: DeckToolError.self) { _ = try service.manageUserPresets(args: ["operation": .string("dance")]) }
    }

    // MARK: 에이전트 진단

    @Test("에이전트 진단: 상태, 기기, 페어링 번호, 해제 확인, 업데이트, 기록, 에이전트 없을 때")
    func agentTools() async throws {
        let revoked = Box<[String]>([])
        var hooks = AgentHostHooks(agentVersion: "1.0.15")
        hooks.agentStatus = { ["serverState": .string("포트 52520에서 연결 대기 중")] }
        hooks.accessibilityTrusted = { false }
        hooks.scriptsAllowed = { true }
        hooks.devices = { [DeviceStatus(id: "d1", name: "아이패드", pairedAt: Date(timeIntervalSince1970: 0), connected: true)] }
        hooks.issuePairingCode = { PairingCodeInfo(code: "123456", expiresAt: Date(), link: "zerodeck://pair?x", shortFingerprint: "AB12") }
        hooks.revokeDevice = { revoked.value.append($0) }
        hooks.checkUpdate = { UpdateInfo(currentVersion: "1.0.14", latestVersion: "1.0.15", updateAvailable: true, downloadURL: "https://x", releaseURL: nil) }
        hooks.systemLog = { _, _ in ["시스템 기록 한 줄"] }
        let (_, service) = makeService(hooks: hooks)

        let status = o(try await service.agent(args: [:]))
        #expect(status["agentVersion"]?.stringValue == "1.0.15")
        #expect(status["accessibility"]?.boolValue == false)
        #expect(status["connectedDevices"]?.intValue == 1)
        #expect((status["hints"]?.arrayValue?.count ?? 0) >= 1)
        #expect(o(try await service.agent(args: ["operation": .string("devices")]))["devices"]?.arrayValue?.count == 1)
        let pair = o(try await service.agent(args: ["operation": .string("pair")]))
        #expect(pair["code"]?.stringValue == "123456")
        #expect(pair["qrLink"]?.stringValue == "zerodeck://pair?x")
        await #expect(throws: DeckToolError.self) { _ = try await service.agent(args: ["operation": .string("revoke"), "deviceIdOrName": .string("아이패드")]) }
        #expect(revoked.value.isEmpty)
        _ = try await service.agent(args: ["operation": .string("revoke"), "deviceIdOrName": .string("아이패드"), "confirm": .bool(true)])
        #expect(revoked.value == ["d1"])
        await #expect(throws: DeckToolError.self) { _ = try await service.agent(args: ["operation": .string("revoke"), "deviceIdOrName": .string("없음"), "confirm": .bool(true)]) }
        #expect(o(try await service.agent(args: ["operation": .string("check_update")]))["updateAvailable"]?.boolValue == true)
        AgentLog.shared.log("테스트 기록", alsoNSLog: false)
        let logs = o(try await service.agent(args: ["operation": .string("logs"), "lines": .int(5), "includeSystemLog": .bool(true)]))
        #expect(logs["agentLog"]?.arrayValue?.contains { $0.stringValue?.contains("테스트 기록") == true } == true)
        #expect(logs["systemLog"]?.arrayValue?.count == 1)

        let (_, bare) = makeService(hooks: AgentHostHooks(agentVersion: "test"))
        #expect(o(try await bare.agent(args: [:]))["running"]?.boolValue == false)
        await #expect(throws: DeckToolError.self) { _ = try await bare.agent(args: ["operation": .string("pair")]) }
        await #expect(throws: DeckToolError.self) { _ = try await bare.agent(args: ["operation": .string("check_update")]) }
        await #expect(throws: DeckToolError.self) { _ = try await service.agent(args: ["operation": .string("reboot")]) }
    }

    @Test("버전 비교")
    func versionCompare() {
        #expect(UpdateInfo.isNewer("1.0.15", than: "1.0.14"))
        #expect(UpdateInfo.isNewer("v1.1", than: "1.0.99"))
        #expect(!UpdateInfo.isNewer("1.0.9", than: "1.0.10"))
        #expect(!UpdateInfo.isNewer("1.0.15", than: "1.0.15"))
    }

    // MARK: 안내와 도구 목록

    @Test("도구 안내와 도구 목록: 새 도구가 모두 목록에 있고 호출할 수 있음")
    func helpAndCatalog() async throws {
        let help = o(MCPHelp.render(topic: nil))
        #expect((help["tools"]?.arrayValue?.count ?? 0) >= 15)
        #expect(help["iPadOnlySettings"] != nil)
        let filtered = o(MCPHelp.render(topic: "백업"))
        #expect(filtered["tools"]?.arrayValue?.count == 1)
        #expect(o(MCPHelp.render(topic: "없는주제xyz"))["message"] != nil)

        let names = Set(MCPToolCatalog.definitions.compactMap { $0.objectValue?["name"]?.stringValue })
        let added = ["zerodeck_action", "zerodeck_mac_info", "zerodeck_manage_usage", "zerodeck_manage_config",
                     "zerodeck_bulk_edit", "zerodeck_agent", "zerodeck_manage_user_presets", "zerodeck_help"]
        #expect(names.isSuperset(of: added))
        #expect(names.count == MCPToolCatalog.definitions.count) // 이름 중복 없음

        // 모든 도구가 서버에서 "알 수 없는 도구"가 아님(인자가 없으면 안내 오류여도 됨)
        let (_, service) = makeService()
        let handler = MCPServerHandler(service: service)
        for name in names {
            let response = await handler.callTool(name: name, arguments: [:])
            let text = response.objectValue?["content"]?.arrayValue?.first?.objectValue?["text"]?.stringValue ?? ""
            #expect(!text.contains("알 수 없는 도구"), "도구 \(name)")
        }
        let unknown = await handler.callTool(name: "zerodeck_nothing", arguments: [:])
        #expect(unknown.objectValue?["isError"]?.boolValue == true)

        // stdio 브리지는 에이전트 없이도 도구 안내에 답합니다.
        let line = Data(#"{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"zerodeck_help","arguments":{}}}"#.utf8)
        let missingInfo = FileManager.default.temporaryDirectory.appendingPathComponent("zd-none-\(UUID().uuidString).json")
        let reply = await MCPStdioBridge.handleLine(line, infoFileURL: missingInfo, fallbackHandler: handler)
        let obj = try JSONDecoder().decode([String: JSONValue].self, from: try #require(reply))
        #expect(obj["result"]?.objectValue?["isError"]?.boolValue == false)
    }
}

/// 이미 배포된 아이패드(1.0.12~1.0.14)가 새 맥 에이전트의 설정과 이용 기록을 그대로 읽는지
@Suite("아이패드 호환: 새 에이전트 데이터를 예전 아이패드 모델로 읽기")
struct IPadCompatibilityTests {
    /// 1.0.12 아이패드의 DeckConfig 필드(culpritApps 없음). 모르는 키가 있으면 실패하도록 엄격하게 읽습니다.
    struct LegacyDeckConfig1012: Decodable {
        var schemaVersion: Int
        var version: Int
        var profiles: [Profile]
        var defaultProfileId: UUID
        var autoSwitch: Bool?
        var pinned: [DeckButton]?
        var statusDisplay: StatusDisplayConfig?
    }

    static let ipad1014Keys: Set<String> = ["schemaVersion", "version", "profiles", "defaultProfileId", "autoSwitch", "pinned", "statusDisplay", "culpritApps"]

    @Test("확장 도구를 두루 쓴 뒤의 config.json: 최상위 키는 1.0.14 아이패드가 아는 키뿐이고 예전 모델로 읽힘")
    func configStaysCompatible() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("zd-compat-\(UUID().uuidString)", isDirectory: true)
        let store = ConfigStore(directory: dir)
        store.historyLimit = 10
        let tracker = UsageTracker(fileURL: nil)
        var hooks = AgentHostHooks(agentVersion: "test")
        hooks.installedApps = { [AppDetail(name: "Safari", bundleId: "com.apple.Safari", path: "/Applications/Safari.app")] }
        let service = DeckToolService(configStore: store, host: hooks, usageTracker: tracker)

        _ = try service.manageUsage(args: ["operation": .string("pin"), "bundleId": .string("com.apple.Safari")])
        _ = try service.manageCulpritApps(args: ["operation": .string("add_exclusions"), "programs": .array([.string("node")])])
        _ = try service.manageCulpritApps(args: ["operation": .string("set"), "cpuPercent": .double(70)])
        _ = try service.manageUserPresets(args: ["operation": .string("copy_builtin"), "bundleId": .string(AppButtonCatalog.bundleIds.sorted().first!)])
        _ = try service.managePage(args: ["operation": .string("duplicate"), "pageNameOrId": .string("회의")])
        _ = try service.bulkEdit(args: ["items": .array([.object(["operation": .string("add"), "title": .string("X"),
                                                                  "action": .object(["type": .string("media"), "command": .string("next")])])])])
        _ = try service.manageConfig(args: ["operation": .string("backup")])
        _ = try service.manageConfig(args: ["operation": .string("repair"), "removeEmptyPages": .bool(true)])
        _ = try service.manageConfig(args: ["operation": .string("undo")])
        _ = try service.manageStatusItems(args: ["operation": .string("set_size"), "size": .string("small")])

        let data = try Data(contentsOf: store.fileURL)
        let raw = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        #expect(Set(raw.keys).isSubset(of: Self.ipad1014Keys))
        // 1.0.14 아이패드 모델(지금 패키지의 DeckConfig)과 1.0.12 모델로 읽기
        let current = try JSONDecoder().decode(DeckConfig.self, from: data)
        let legacy = try JSONDecoder().decode(LegacyDeckConfig1012.self, from: data)
        #expect(legacy.profiles == current.profiles)
        #expect(current.culpritApps?.cpuPercent == 70)
        // 에이전트 전용 값은 config.json에 없습니다.
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains("pinnedApps") && !text.contains("userPresets") && !text.contains("\"programs\""))
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("agent-settings.json").path))

        // 아이패드가 다시 저장해도(모르는 필드 없음) 에이전트 전용 설정은 그대로입니다.
        let before = service.agentSettings.load()
        _ = try store.save(current, baseVersion: current.version, source: "아이패드")
        #expect(AgentSettingsStore.defaultStore(directory: dir).load() == before)
    }

    @Test("개인화를 반영한 이용 기록(state.usage)은 예전과 같은 키만 보냄")
    func usagePayloadStaysCompatible() throws {
        let tracker = UsageTracker(fileURL: nil)
        tracker.frontChanged(bundleId: "com.apple.Safari", name: "Safari", at: Date().addingTimeInterval(-100))
        tracker.personalization = UsagePersonalization(halfLifeDays: 3, excludedApps: ["com.x"],
                                                       pinnedApps: [.init(bundleId: "com.tinyspeck.slackmacgap", name: "Slack", weight: 99)])
        let payload = tracker.payload()
        let data = try JSONEncoder().encode(payload)
        let raw = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        #expect(Set(raw.keys).isSubset(of: ["apps", "buttons", "culprits"]))
        let apps = raw["apps"] as? [[String: Any]] ?? []
        #expect(apps.allSatisfy { Set($0.keys).isSubset(of: ["bundleId", "name", "score", "lastUsed"]) })
        let decoded = try JSONDecoder().decode(UsagePayload.self, from: data)
        #expect(decoded.apps.first?.bundleId == "com.tinyspeck.slackmacgap")
    }

    @Test("에이전트 전용 설정 파일: 빠지거나 깨진 값은 기본값으로 읽음")
    func agentSettingsLenient() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("zd-as-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("agent-settings.json")
        try Data(#"{"usage":{"halfLifeDays":3},"culprit":"broken","historyLimit":12,"future":true}"#.utf8).write(to: url)
        let s = AgentSettingsStore(fileURL: url).load()
        #expect(s.usage.halfLifeDays == 3)
        #expect(s.culprit == CulpritExclusions())
        #expect(s.historyLimit == 12)
        try Data("not json".utf8).write(to: url)
        #expect(AgentSettingsStore(fileURL: url).load() == AgentSettings())
    }
}
#endif
