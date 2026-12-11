import Foundation

/// Claude Code 권한 요청 훅이 기다리는 동안 요청을 보관하고, 아이패드의 결정을 훅에 돌려줍니다(메모리에만 보관).
/// 요청은 결정, 시간 초과, 훅 연결 끊김 가운데 먼저 오는 것으로 끝납니다.
public final class ApprovalBroker: @unchecked Sendable {
    private struct Entry {
        var request: ApprovalRequest
        var connectionId: String
        var continuation: CheckedContinuation<HookDecision, Never>
    }

    private let lock = NSLock()
    private var entries: [String: Entry] = [:]

    /// 대기 목록이 바뀌면 부릅니다.
    public var onChange: (@Sendable () -> Void)?

    public init() {}

    /// 대기 중인 요청(오래된 순)
    public var pending: [ApprovalRequest] {
        lock.withLock { entries.values.map(\.request).sorted { $0.createdAt < $1.createdAt } }
    }

    /// 요청을 올리고 결정을 기다립니다. waitSec 안에 결정이 없으면 .none입니다.
    public func submit(_ input: PermissionHookInput, waitSec: Int, connectionId: String) async -> HookDecision {
        let now = Date()
        let tool = input.toolName ?? "도구"
        let request = ApprovalRequest(id: UUID().uuidString, sessionId: input.sessionId, project: input.cwd,
                                      toolName: tool, summary: ApprovalSummary.summarize(toolName: tool, input: input.toolInput),
                                      createdAt: now, expiresAt: now.addingTimeInterval(TimeInterval(waitSec)))
        let decision = await withCheckedContinuation { (c: CheckedContinuation<HookDecision, Never>) in
            lock.withLock { entries[request.id] = Entry(request: request, connectionId: connectionId, continuation: c) }
            onChange?()
            DispatchQueue.global().asyncAfter(deadline: .now() + .seconds(waitSec)) { [weak self] in
                self?.resolve(id: request.id, .none)
            }
        }
        return decision
    }

    /// 아이패드 결정. 대기 중인 요청이 없으면 false입니다.
    @discardableResult
    public func decide(requestId: String, allow: Bool) -> Bool {
        resolve(id: requestId, allow ? .allow : .deny)
    }

    /// 훅 프로세스 연결이 끊겼을 때
    public func cancel(connectionId: String) {
        let id = lock.withLock { entries.first { $0.value.connectionId == connectionId }?.key }
        if let id { resolve(id: id, .none) }
    }

    /// 대기 중인 요청을 모두 결정 없음으로 끝냅니다(아이패드 승인을 끌 때).
    public func cancelAll() {
        let ids = lock.withLock { Array(entries.keys) }
        for id in ids { resolve(id: id, .none) }
    }

    @discardableResult
    private func resolve(id: String, _ decision: HookDecision) -> Bool {
        let entry: Entry? = lock.withLock { entries.removeValue(forKey: id) }
        guard let entry else { return false }
        entry.continuation.resume(returning: decision)
        onChange?()
        return true
    }
}
