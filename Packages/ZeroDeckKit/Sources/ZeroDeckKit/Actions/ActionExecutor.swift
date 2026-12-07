import Foundation

public struct ActionFailure: Error, Equatable, Sendable {
    public var code: ErrorCode
    public var message: String?

    public init(_ code: ErrorCode, _ message: String? = nil) {
        self.code = code
        self.message = message
    }
}

/// 개별 동작(연속 동작 제외)을 실제로 실행하는 쪽. 맥에서는 MacActionPerformer, 테스트에서는 가짜 구현을 씁니다.
public protocol ActionPerforming: Sendable {
    func perform(_ action: Action) async throws(ActionFailure)
}

extension Action {
    /// 손쉬운 사용 권한이 필요한 동작(키 입력 신호를 보내는 동작)
    public var requiresAccessibility: Bool {
        switch self {
        case .hotkey, .text, .media: true
        case .system(let c): [.lockScreen, .screenshot, .showDesktop].contains(c)
        default: false
        }
    }

    /// 맥 메뉴 막대 창의 "스크립트 동작 허용" 대상
    public var isScript: Bool {
        switch self {
        case .appleScript, .shell: true
        default: false
        }
    }
}

/// 동작 실행 큐(설계서 3절 처리 분리, 6절 실행).
/// - 기기별로 순서대로 실행하고, 대기열이 20개를 넘으면 E_BUSY로 거절합니다.
/// - 동작별 제한 시간을 넘기면 E_TIMEOUT을 돌려주고 작업을 취소합니다.
public final class ActionExecutor: Sendable {
    private let performer: any ActionPerforming
    private let maxQueued: Int
    private let allowScripts: @Sendable () -> Bool
    private let isAccessibilityTrusted: @Sendable () -> Bool
    private let state = QueueState()

    public init(performer: any ActionPerforming,
                maxQueued: Int = ZeroDeckProtocol.maxQueuedActions,
                allowScripts: @escaping @Sendable () -> Bool = { true },
                isAccessibilityTrusted: @escaping @Sendable () -> Bool = { true }) {
        self.performer = performer
        self.maxQueued = maxQueued
        self.allowScripts = allowScripts
        self.isAccessibilityTrusted = isAccessibilityTrusted
    }

    public func run(_ action: Action, deviceId: String) async -> ActionResultPayload {
        let start = Date()
        // 대기열 검사, 앞 작업 조회, 새 표 발급을 액터 메서드 하나에서 처리합니다.
        // 두 번에 나눠 await하면 그 사이에 같은 기기의 다른 요청이 끼어들어 순서가 깨질 수 있습니다.
        guard let (previous, ticket) = await state.enqueue(deviceId: deviceId, limit: maxQueued) else {
            return ActionResultPayload(ok: false, errorCode: .busy, message: nil, elapsedMs: 0)
        }
        await previous?.wait()
        let result: ActionResultPayload
        do {
            try await execute(action)
            result = ActionResultPayload(ok: true, elapsedMs: Self.ms(since: start))
        } catch {
            result = ActionResultPayload(ok: false, errorCode: error.code, message: error.message,
                                         elapsedMs: Self.ms(since: start))
        }
        ticket.finish()
        await state.dequeue(deviceId: deviceId)
        return result
    }

    private static func ms(since start: Date) -> Int {
        Int(Date().timeIntervalSince(start) * 1000)
    }

    private func execute(_ action: Action) async throws(ActionFailure) {
        do { try action.validate() } catch { throw ActionFailure(.invalid, "\(error)") }
        let timeout = TimeInterval(action.timeoutSec)
        try await withTimeout(timeout) { () throws(ActionFailure) in
            try await self.performChecked(action)
        }
    }

    private func performChecked(_ action: Action) async throws(ActionFailure) {
        switch action {
        case .sequence(let steps):
            for step in steps {
                if step.delayMs > 0 {
                    try? await Task.sleep(for: .milliseconds(step.delayMs))
                }
                if Task.isCancelled { throw ActionFailure(.timeout) }
                try await performChecked(step.action)
            }
        case .page:
            // 아이패드 안에서만 처리하는 동작
            return
        default:
            if action.isScript, !allowScripts() { throw ActionFailure(.permission) }
            if action.requiresAccessibility, !isAccessibilityTrusted() {
                throw ActionFailure(.permissionAccessibility)
            }
            try await performer.perform(action)
        }
    }

    /// 제한 시간 안에 끝나지 않으면 작업을 취소하고 E_TIMEOUT
    private func withTimeout(_ seconds: TimeInterval,
                             _ body: @escaping @Sendable () async throws(ActionFailure) -> Void) async throws(ActionFailure) {
        let outcome: Result<Void, ActionFailure> = await withTaskGroup(of: Result<Void, ActionFailure>?.self) { group in
            group.addTask {
                do throws(ActionFailure) {
                    try await body()
                    return .success(())
                } catch {
                    return .failure(error)
                }
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(seconds))
                return Task.isCancelled ? nil : .failure(ActionFailure(.timeout))
            }
            var first: Result<Void, ActionFailure> = .failure(ActionFailure(.timeout))
            for await value in group {
                if let value { first = value; break }
            }
            group.cancelAll()
            return first
        }
        try outcome.get()
    }
}

/// 기기별 대기열 상태
private actor QueueState {
    private var counts: [String: Int] = [:]
    private var tails: [String: Ticket] = [:]

    /// 대기열에 넣을 수 있으면 (앞 작업의 표, 이 작업의 표), 넘치면 nil
    func enqueue(deviceId: String, limit: Int) -> (Ticket?, Ticket)? {
        let count = counts[deviceId, default: 0]
        guard count < limit else { return nil }
        counts[deviceId] = count + 1
        let previous = tails[deviceId]
        let ticket = Ticket()
        tails[deviceId] = ticket
        return (previous, ticket)
    }

    func dequeue(deviceId: String) {
        let count = counts[deviceId, default: 1] - 1
        counts[deviceId] = max(0, count)
        if count <= 0 { tails[deviceId] = nil }
    }
}

/// 앞 작업이 끝났음을 알리는 표
final class Ticket: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func finish() {
        let toResume: [CheckedContinuation<Void, Never>] = lock.withLock {
            done = true
            defer { waiters.removeAll() }
            return waiters
        }
        toResume.forEach { $0.resume() }
    }

    func wait() async {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            let resumeNow: Bool = lock.withLock {
                if done { return true }
                waiters.append(c)
                return false
            }
            if resumeNow { c.resume() }
        }
    }
}
