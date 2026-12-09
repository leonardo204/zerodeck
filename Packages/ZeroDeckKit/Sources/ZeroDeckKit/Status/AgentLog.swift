import Foundation

/// 맥 에이전트 최근 기록(메모리에만 둠). Claude Code(MCP) 진단 도구가 최근 N줄을 읽습니다.
public final class AgentLog: @unchecked Sendable {
    public static let shared = AgentLog()
    public static let capacity = 500

    private let lock = NSLock()
    private var lines: [String] = []

    public init() {}

    /// 한 줄 남기고 시스템 기록(NSLog)에도 씁니다.
    public func log(_ message: String, alsoNSLog: Bool = true, at date: Date = Date()) {
        if alsoNSLog { NSLog("zerodeck: %@", message) }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let line = "\(f.string(from: date)) \(message)"
        lock.withLock {
            lines.append(line)
            if lines.count > Self.capacity { lines.removeFirst(lines.count - Self.capacity) }
        }
    }

    /// 최근 count줄(오래된 순)
    public func recent(_ count: Int) -> [String] {
        lock.withLock { Array(lines.suffix(max(0, count))) }
    }
}
