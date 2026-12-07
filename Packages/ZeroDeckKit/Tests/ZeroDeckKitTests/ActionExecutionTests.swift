import Foundation
import Testing
@testable import ZeroDeckKit

/// 실행 기록과 지연, 실패를 흉내 내는 가짜 실행기
final class FakePerformer: ActionPerforming, @unchecked Sendable {
    private let lock = NSLock()
    private var _log: [String] = []
    var delay: Duration = .zero
    var failWith: ActionFailure?
    var log: [String] { lock.withLock { _log } }

    func perform(_ action: Action) async throws(ActionFailure) {
        if delay != .zero { try? await Task.sleep(for: delay) }
        if Task.isCancelled { lock.withLock { _log.append("cancelled:\(action.typeName)") }; return }
        if let failWith { throw failWith }
        let label: String = switch action {
        case .appOpen(let id): "open:\(id)"
        case .media(let m): "media:\(m.rawValue)"
        default: action.typeName
        }
        lock.withLock { _log.append(label) }
    }
}

@Suite("동작 실행 큐")
struct ActionExecutorTests {
    @Test("성공과 실패 결과")
    func results() async {
        let fake = FakePerformer()
        let executor = ActionExecutor(performer: fake)
        let ok = await executor.run(.media(.next), deviceId: "d")
        #expect(ok.ok && ok.errorCode == nil)
        fake.failWith = ActionFailure(.appNotFound, "x")
        let fail = await executor.run(.appOpen(bundleId: "x"), deviceId: "d")
        #expect(!fail.ok && fail.errorCode == .appNotFound)
    }

    @Test("잘못된 동작은 E_INVALID, 실행기 호출 안 함")
    func invalid() async {
        let fake = FakePerformer()
        let r = await ActionExecutor(performer: fake).run(.hotkey(Hotkey(key: "nope")), deviceId: "d")
        #expect(r.errorCode == .invalid)
        #expect(fake.log.isEmpty)
    }

    @Test("손쉬운 사용 권한이 없으면 키 입력 동작 거절, 다른 동작은 실행")
    func accessibilityGate() async {
        let fake = FakePerformer()
        let executor = ActionExecutor(performer: fake, isAccessibilityTrusted: { false })
        #expect(await executor.run(.hotkey(Hotkey(key: "c", modifiers: [.cmd])), deviceId: "d").errorCode == .permissionAccessibility)
        #expect(await executor.run(.text(TextInput(text: "가")), deviceId: "d").errorCode == .permissionAccessibility)
        #expect(await executor.run(.media(.playPause), deviceId: "d").errorCode == .permissionAccessibility)
        #expect(await executor.run(.system(.lockScreen), deviceId: "d").errorCode == .permissionAccessibility)
        #expect(await executor.run(.appOpen(bundleId: "a"), deviceId: "d").ok)
        #expect(await executor.run(.system(.missionControl), deviceId: "d").ok)
        #expect(await executor.run(.volume(.toggleMute), deviceId: "d").ok)
    }

    @Test("스크립트 동작 허용이 꺼져 있으면 셸과 AppleScript는 E_PERMISSION")
    func scriptGate() async {
        let fake = FakePerformer()
        let executor = ActionExecutor(performer: fake, allowScripts: { false })
        #expect(await executor.run(.shell(command: "ls", timeoutSec: nil), deviceId: "d").errorCode == .permission)
        #expect(await executor.run(.appleScript(source: "1"), deviceId: "d").errorCode == .permission)
        #expect(await executor.run(.shortcut(name: "x", input: nil), deviceId: "d").ok)
        // 연속 동작 안의 스크립트도 막힘
        let seq = Action.sequence([SequenceStep(action: .media(.next)), SequenceStep(action: .shell(command: "ls", timeoutSec: nil))])
        #expect(await executor.run(seq, deviceId: "d").errorCode == .permission)
    }

    @Test("연속 동작은 순서대로, 대기 시간 반영")
    func sequence() async {
        let fake = FakePerformer()
        let executor = ActionExecutor(performer: fake)
        let seq = Action.sequence([
            SequenceStep(action: .appOpen(bundleId: "a")),
            SequenceStep(action: .media(.next), delayMs: 150),
            SequenceStep(action: .appOpen(bundleId: "b"))
        ])
        let r = await executor.run(seq, deviceId: "d")
        #expect(r.ok)
        #expect(fake.log == ["open:a", "media:next", "open:b"])
        #expect(r.elapsedMs >= 150)
    }

    @Test("제한 시간을 넘기면 E_TIMEOUT")
    func timeout() async {
        let fake = FakePerformer()
        fake.delay = .seconds(3)
        let executor = ActionExecutor(performer: fake)
        // shell 제한 시간 1초
        let r = await executor.run(.shell(command: "x", timeoutSec: 1), deviceId: "d")
        #expect(r.errorCode == .timeout)
        #expect(r.elapsedMs < 2500)
    }

    @Test("같은 기기는 순서대로 실행, 대기열 초과 시 E_BUSY")
    func queueing() async {
        let fake = FakePerformer()
        fake.delay = .milliseconds(100)
        let executor = ActionExecutor(performer: fake, maxQueued: 3)
        let results = await withTaskGroup(of: (Int, ActionResultPayload).self) { group in
            for i in 0..<5 {
                group.addTask {
                    try? await Task.sleep(for: .milliseconds(i * 5))
                    return (i, await executor.run(.appOpen(bundleId: "app\(i)"), deviceId: "d"))
                }
            }
            var all: [(Int, ActionResultPayload)] = []
            for await r in group { all.append(r) }
            return all.sorted { $0.0 < $1.0 }
        }
        #expect(results.filter { $0.1.errorCode == .busy }.count == 2)
        #expect(fake.log == ["open:app0", "open:app1", "open:app2"])
        // 다른 기기는 별도 대기열
        let other = await executor.run(.appOpen(bundleId: "z"), deviceId: "other")
        #expect(other.ok)
    }

    @Test("페이지 이동은 맥에서 아무것도 하지 않음")
    func pageNoop() async {
        let fake = FakePerformer()
        #expect(await ActionExecutor(performer: fake).run(.page(pageId: UUID()), deviceId: "d").ok)
        #expect(fake.log.isEmpty)
    }
}

/// 상태를 바꿀 수 있는 가짜 작업 공간
final class FakeWorkspace: WorkspaceProviding, @unchecked Sendable {
    let lock = NSLock()
    var front: String?
    var running: Set<String> = []
    var installed: Set<String> = []
    var windowOnSpace = true
    /// activate 호출 후 앞으로 오기까지 걸리는 시간(nil이면 오지 않음)
    var activationDelay: TimeInterval? = 0.05
    /// 앞으로 온 뒤 창이 현재 데스크톱에 나타나기까지 걸리는 시간
    var windowDelay: TimeInterval = 0
    var activateCalls = 0
    private var windowReadyAt = Date.distantPast

    func frontmostBundleId() async -> String? { lock.withLock { front } }
    func isRunning(_ id: String) async -> Bool { lock.withLock { running.contains(id) } }
    func launch(_ id: String) async throws(ActionFailure) {
        guard lock.withLock({ installed.contains(id) }) else { throw ActionFailure(.appNotFound) }
        lock.withLock { running.insert(id); front = id }
    }
    func activate(_ id: String) async {
        lock.withLock { activateCalls += 1 }
        guard let delay = activationDelay else { return }
        Task {
            try? await Task.sleep(for: .seconds(delay))
            self.lock.withLock {
                self.front = id
                self.windowReadyAt = Date().addingTimeInterval(self.windowDelay)
            }
        }
    }
    func waitForActivation(of id: String, timeout: TimeInterval) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if lock.withLock({ front == id }) { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }
    func hasWindowOnActiveSpace(_ id: String) async -> Bool {
        lock.withLock { windowOnSpace && Date() >= windowReadyAt }
    }
}

@Suite("대상 앱 활성화")
struct TargetActivatorTests {
    @Test("이미 앞에 있으면 대기 없이 진행")
    func alreadyFront() async throws {
        let ws = FakeWorkspace()
        ws.front = "t"; ws.running = ["t"]
        let r = try await TargetActivator(workspace: ws).activate("t")
        #expect(r.path == .alreadyFront)
        #expect(ws.activateCalls == 0)
    }

    @Test("활성화 알림을 받고 진행, 이전 앱 기억")
    func activated() async throws {
        let ws = FakeWorkspace()
        ws.front = "prev"; ws.running = ["prev", "t"]
        let r = try await TargetActivator(workspace: ws).activate("t")
        #expect(r.path == .activated)
        #expect(r.previous == "prev")
    }

    @Test("시간 안에 앞으로 오지 않으면 E_ACTIVATE_TIMEOUT")
    func timeout() async {
        let ws = FakeWorkspace()
        ws.front = "prev"; ws.running = ["prev", "t"]
        ws.activationDelay = nil
        var timing = TargetActivator.Timing()
        timing.activationTimeout = 0.3
        await #expect(throws: ActionFailure(.activateTimeout)) {
            try await TargetActivator(workspace: ws, timing: timing).activate("t")
        }
    }

    @Test("다른 데스크톱 전환 지연은 추가 대기 후 진행")
    func spaceSwitchDelay() async throws {
        let ws = FakeWorkspace()
        ws.front = "prev"; ws.running = ["prev", "t"]
        ws.windowDelay = 0.4
        let r = try await TargetActivator(workspace: ws).activate("t")
        #expect(r.path == .activatedAfterExtraWait)
    }

    @Test("실행 중이 아니면 실행 후 진행, 설치되지 않았으면 E_APP_NOT_FOUND")
    func launch() async throws {
        let ws = FakeWorkspace()
        ws.front = "prev"; ws.running = ["prev"]; ws.installed = ["t"]
        let r = try await TargetActivator(workspace: ws).activate("t")
        #expect(r.path == .launched)
        await #expect(throws: ActionFailure(.appNotFound)) {
            try await TargetActivator(workspace: ws).activate("missing")
        }
    }
}

@Suite("글자 분할")
struct TextChunkerTests {
    @Test("16자 단위, 한글과 이모지 경계 유지")
    func chunks() {
        let text = String(repeating: "가", count: 20)
        let c = TextChunker.chunks(text)
        #expect(c.map(\.count) == [16, 4])
        #expect(String(utf16CodeUnits: c.flatMap { $0 }, count: c.flatMap { $0 }.count) == text)

        let emoji = String(repeating: "a", count: 15) + "😀b"
        let e = TextChunker.chunks(emoji)
        #expect(e.map(\.count) == [15, 3])  // 이모지(2단위)가 다음 묶음으로 넘어감

        let family = "👨‍👩‍👧‍👦" // 여러 문자를 이은 글자 하나(11단위)
        let f = TextChunker.chunks("abcdefgh" + family)
        #expect(f.count == 2)
        #expect(f[1].count == family.utf16.count)

        let decomposed = "한글".decomposedStringWithCanonicalMapping
        #expect(TextChunker.chunks(decomposed, maxUTF16: 3).map(\.count) == [3, 3])
        #expect(TextChunker.chunks("").isEmpty)
    }
}

#if os(macOS)
@Suite("외부 명령 실행")
struct ProcessRunnerTests {
    @Test("출력과 종료 코드")
    func output() async throws {
        let out = try await ProcessRunner.run("/bin/zsh", ["-c", "echo 안녕; echo err >&2; exit 3"], timeout: 5)
        #expect(out.status == 3)
        #expect(out.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "안녕")
        #expect(out.stderr.contains("err"))
    }

    @Test("표준 입력 전달(osascript)")
    func stdin() async throws {
        let out = try await ProcessRunner.run("/usr/bin/osascript", ["-"], timeout: 10, stdin: Data("return 1 + 1".utf8))
        #expect(out.status == 0)
        #expect(out.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "2")
    }

    @Test("제한 시간을 넘기면 프로세스 종료와 E_TIMEOUT")
    func timeout() async {
        let start = Date()
        await #expect(throws: ActionFailure(.timeout)) {
            _ = try await ProcessRunner.run("/bin/sleep", ["10"], timeout: 0.5)
        }
        #expect(Date().timeIntervalSince(start) < 3)
    }

    @Test("출력은 앞 4KB만 보관")
    func outputLimit() async throws {
        let out = try await ProcessRunner.run("/bin/zsh", ["-c", "head -c 20000 /dev/zero | tr '\\\\0' a"], timeout: 5)
        #expect(out.stdout.utf8.count == 4096)
    }

    @Test("수정 키 플래그 변환")
    func flags() {
        let f = KeyboardSynth.flags(for: [.cmd, .shift, .option, .control])
        #expect(f.contains(.maskCommand) && f.contains(.maskShift) && f.contains(.maskAlternate) && f.contains(.maskControl))
        #expect(KeyboardSynth.flags(for: []).isEmpty)
    }

    @Test("셸 동작 실행과 실패 코드(실제 실행기)")
    func shellPerformer() async throws {
        let marker = FileManager.default.temporaryDirectory.appendingPathComponent("zd-shell-\(UUID().uuidString)")
        let executor = ActionExecutor(performer: MacActionPerformer())
        let ok = await executor.run(.shell(command: "touch '\(marker.path)'", timeoutSec: 5), deviceId: "d")
        #expect(ok.ok)
        #expect(FileManager.default.fileExists(atPath: marker.path))
        let fail = await executor.run(.shell(command: "echo nope >&2; exit 7", timeoutSec: 5), deviceId: "d")
        #expect(fail.errorCode == .script)
        #expect(fail.message?.contains("7") == true)
        let script = await executor.run(.appleScript(source: "error \"zd\" number 42"), deviceId: "d")
        #expect(script.errorCode == .script)
        let missing = await executor.run(.openPath("~/zd-not-exists-\(UUID().uuidString)"), deviceId: "d")
        #expect(missing.errorCode == .invalid)
        let noApp = await executor.run(.appOpen(bundleId: "com.example.zerodeck.none"), deviceId: "d")
        #expect(noApp.errorCode == .appNotFound)
    }
}
#endif
