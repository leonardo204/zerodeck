#if os(macOS)
import Foundation

/// 실시간 표시 버튼(명령 결과, 단축어 결과)을 버튼마다 정한 간격으로 실행합니다.
/// 실시간 표시를 받는 아이패드가 연결된 동안만 돌고, 한 번 실행은 10초까지, 동시에 4개까지 실행합니다.
public final class LiveValueRunner: @unchecked Sendable {
    public static let maxConcurrent = 4
    public static let timeoutSec: TimeInterval = 10

    public struct Job: Equatable, Sendable {
        public var id: UUID
        public var kind: LiveKind
        public var intervalSec: Int
    }

    public typealias Executor = @Sendable (LiveKind) async -> LiveValue

    private let queue = DispatchQueue(label: "zerodeck.live.runner")
    private let executor: Executor
    private var jobs: [UUID: Job] = [:]
    private var nextDue: [UUID: Date] = [:]
    private var running: Set<UUID> = []
    private var values: [UUID: LiveValue] = [:]
    private var active = false
    private var timer: DispatchSourceTimer?

    /// 값이 바뀌면 부릅니다(runner 큐에서).
    public var onChange: (@Sendable () -> Void)?

    public init(executor: @escaping Executor = LiveValueRunner.defaultExecutor) {
        self.executor = executor
    }

    /// 설정의 실시간 버튼으로 할 일을 맞춥니다. 새로 생기거나 바뀐 버튼은 바로 실행합니다.
    public func update(buttons: [DeckButton]) {
        var next: [UUID: Job] = [:]
        for b in buttons {
            guard let live = b.live, live.isPeriodic, (try? live.validate()) != nil else { continue }
            next[b.id] = Job(id: b.id, kind: live.kind, intervalSec: live.clampedIntervalSec)
        }
        queue.async {
            var changed = false
            for (id, job) in next where self.jobs[id] != job {
                self.nextDue[id] = .distantPast
                if self.jobs[id]?.kind != job.kind, self.values[id] != nil {
                    self.values[id] = nil
                    changed = true
                }
            }
            for id in self.jobs.keys where next[id] == nil {
                self.nextDue[id] = nil
                if self.values.removeValue(forKey: id) != nil { changed = true }
            }
            self.jobs = next
            if changed { self.onChange?() }
            self.tick()
        }
    }

    public func setActive(_ on: Bool) {
        queue.async {
            guard self.active != on else { return }
            self.active = on
            if on {
                // 다시 연결되면 모두 바로 새로 고칩니다.
                for id in self.jobs.keys { self.nextDue[id] = .distantPast }
                let t = DispatchSource.makeTimerSource(queue: self.queue)
                t.schedule(deadline: .now(), repeating: 1, leeway: .milliseconds(200))
                t.setEventHandler { [weak self] in self?.tick() }
                t.resume()
                self.timer = t
            } else {
                self.timer?.cancel()
                self.timer = nil
            }
        }
    }

    /// 지금 새로 고침
    public func refresh(_ id: UUID) {
        queue.async {
            guard self.jobs[id] != nil else { return }
            self.nextDue[id] = .distantPast
            self.tick()
        }
    }

    /// 버튼 ID(UUID 문자열) → 마지막 값. 실행 중인 버튼은 state가 running입니다(이전 글자는 유지).
    public func snapshot() -> [String: LiveValue] {
        queue.sync {
            var result: [String: LiveValue] = [:]
            for (id, v) in values { result[id.uuidString] = v }
            for id in running where values[id] == nil {
                result[id.uuidString] = LiveValue(text: "", state: .running)
            }
            return result
        }
    }

    private func tick() {
        guard active else { return }
        let now = Date()
        let due = jobs.values
            .filter { !running.contains($0.id) && (nextDue[$0.id] ?? .distantPast) <= now }
            .sorted { (nextDue[$0.id] ?? .distantPast) < (nextDue[$1.id] ?? .distantPast) }
        for job in due {
            guard running.count < Self.maxConcurrent else { break }
            running.insert(job.id)
            let first = values[job.id] == nil
            if first { onChange?() }
            let executor = executor
            Task.detached { [weak self] in
                let value = await executor(job.kind)
                self?.finish(job, value)
            }
        }
    }

    private func finish(_ job: Job, _ value: LiveValue) {
        queue.async {
            self.running.remove(job.id)
            guard let current = self.jobs[job.id], current.kind == job.kind else { return }
            self.nextDue[job.id] = Date().addingTimeInterval(TimeInterval(current.intervalSec))
            let old = self.values[job.id]
            self.values[job.id] = value
            if old.map({ !$0.sameContent(as: value) }) ?? true { self.onChange?() }
            self.tick()
        }
    }

    /// 명령은 /bin/zsh -lc, 단축어는 /usr/bin/shortcuts run으로 실행합니다. 종료 코드가 0이 아니면 오류입니다.
    public static let defaultExecutor: Executor = { kind in
        let (path, args): (String, [String])
        switch kind {
        case .command(let shell): (path, args) = ("/bin/zsh", ["-lc", shell])
        case .shortcut(let name): (path, args) = ("/usr/bin/shortcuts", ["run", name])
        case .aiSessions, .toggle: return LiveValue(text: "", state: .error)
        }
        do {
            let out = try await ProcessRunner.run(path, args, timeout: timeoutSec)
            let shown = LiveButtons.display(from: out.stdout)
            if out.status != 0 {
                let detail = LiveButtons.display(from: out.stderr.isEmpty ? out.stdout : out.stderr).full
                return LiveValue(text: "오류", fullText: "종료 코드 \(out.status)" + (detail.isEmpty ? "" : ": \(detail)"), state: .error)
            }
            return LiveValue(text: shown.face, fullText: shown.full, state: .ok)
        } catch let error as ActionFailure {
            let message = error.code == .timeout ? "\(Int(timeoutSec))초 안에 끝나지 않아 중단했습니다." : (error.message ?? error.code.userMessage)
            return LiveValue(text: "오류", fullText: message, state: .error)
        } catch {
            return LiveValue(text: "오류", fullText: error.localizedDescription, state: .error)
        }
    }
}
#endif
