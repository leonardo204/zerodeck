import Foundation

/// 6자리 페어링 번호 상태(3분 유효, 5회 실패 시 재발급)
public struct PairingCodeState: Sendable {
    public private(set) var code: String?
    public private(set) var expiresAt: Date?
    public private(set) var failures = 0
    public let lifetime: TimeInterval
    public let maxFailures: Int

    public init(lifetime: TimeInterval = ZeroDeckProtocol.pairingCodeLifetimeSec,
                maxFailures: Int = ZeroDeckProtocol.pairingMaxFailures) {
        self.lifetime = lifetime
        self.maxFailures = maxFailures
    }

    @discardableResult
    public mutating func issue(now: Date = Date(), code newCode: String = Pairing.makeCode()) -> String {
        code = newCode
        expiresAt = now.addingTimeInterval(lifetime)
        failures = 0
        return newCode
    }

    public mutating func cancel() {
        code = nil
        expiresAt = nil
        failures = 0
    }

    public func activeCode(now: Date = Date()) -> String? {
        guard let code, let expiresAt, now < expiresAt else { return nil }
        return code
    }

    public enum Outcome: Equatable, Sendable {
        case accepted
        case rejected(remaining: Int)
        /// 5회 실패로 새 번호를 발급함
        case locked(newCode: String)
        case noActiveCode
    }

    /// 증명 값 검증 결과를 기록합니다.
    public mutating func check(now: Date = Date(), verify: (String) -> Bool) -> Outcome {
        guard let active = activeCode(now: now) else { return .noActiveCode }
        if verify(active) {
            cancel()
            return .accepted
        }
        failures += 1
        if failures >= maxFailures {
            let next = issue(now: now)
            return .locked(newCode: next)
        }
        return .rejected(remaining: maxFailures - failures)
    }
}
