#if os(macOS)
import Foundation

/// Claude Code와 naby가 남기는 세션 파일을 읽습니다(읽기만 함).
/// - Claude Code CLI: `~/.claude/sessions/*.json`
/// - naby: `~/.naby/claude-accounts/*/sessions/*.json`(naby 작업은 한 번 응답하는 동안만 프로세스가 있음)
public struct AISessionReader: Sendable {
    /// 프로세스가 살아 있는지 확인(테스트에서 바꿔 넣음)
    public var isAlive: @Sendable (Int32) -> Bool
    public var home: URL

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                isAlive: @escaping @Sendable (Int32) -> Bool = AISessionReader.processAlive) {
        self.home = home
        self.isAlive = isAlive
    }

    public static let processAlive: @Sendable (Int32) -> Bool = { pid in
        guard pid > 0 else { return false }
        return kill(pid, 0) == 0 || errno == EPERM
    }

    public var claudeSessionsDirectory: URL { home.appendingPathComponent(".claude/sessions", isDirectory: true) }
    public var nabyAccountsDirectory: URL { home.appendingPathComponent(".naby/claude-accounts", isDirectory: true) }

    /// 감시할 폴더(있는 것만): Claude Code 세션 폴더, naby 계정 폴더, naby 계정별 세션 폴더
    public func watchDirectories() -> [URL] {
        var result = [claudeSessionsDirectory, nabyAccountsDirectory]
        result += nabySessionDirectories()
        return result.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    func nabySessionDirectories() -> [URL] {
        let fm = FileManager.default
        guard let accounts = try? fm.contentsOfDirectory(at: nabyAccountsDirectory, includingPropertiesForKeys: nil,
                                                          options: [.skipsHiddenFiles]) else { return [] }
        return accounts.map { $0.appendingPathComponent("sessions", isDirectory: true) }
            .filter { fm.fileExists(atPath: $0.path) }
    }

    /// 살아 있는 세션 전체(최근 상태 변경 순)
    public func read() -> [AISession] {
        var files: [(URL, AISession.Source)] = jsonFiles(in: claudeSessionsDirectory).map { ($0, .claudeCode) }
        for dir in nabySessionDirectories() { files += jsonFiles(in: dir).map { ($0, .naby) } }
        var seen = Set<String>()
        var result: [AISession] = []
        for (url, source) in files {
            guard let data = try? Data(contentsOf: url), data.count < 256 * 1024,
                  let session = Self.parse(data, source: source), isAlive(session.pid ?? 0),
                  seen.insert(session.id).inserted else { continue }
            result.append(session)
        }
        return result.sorted { ($0.statusSince ?? .distantPast) > ($1.statusSince ?? .distantPast) }
    }

    private func jsonFiles(in dir: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? [])
            .filter { $0.pathExtension == "json" }
    }

    /// 세션 파일 하나를 읽습니다. 모르는 필드는 무시하고, 빠진 필드는 비워 둡니다. pid나 sessionId가 없으면 nil입니다.
    public static func parse(_ data: Data, source: AISession.Source) -> AISession? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        guard let pid = (obj["pid"] as? NSNumber)?.int32Value,
              let id = obj["sessionId"] as? String, !id.isEmpty else { return nil }
        let status = (obj["status"] as? String).flatMap(AISessionStatus.init(rawValue:)) ?? .idle
        let millis = (obj["statusUpdatedAt"] as? NSNumber) ?? (obj["updatedAt"] as? NSNumber) ?? (obj["startedAt"] as? NSNumber)
        return AISession(id: id, source: source,
                         project: obj["cwd"] as? String,
                         name: obj["name"] as? String,
                         status: status,
                         waitingFor: status == .waiting ? obj["waitingFor"] as? String : nil,
                         statusSince: millis.map { Date(timeIntervalSince1970: $0.doubleValue / 1000) },
                         pid: pid)
    }
}
#endif

#if os(macOS)
/// naby 앱 정보(설치 위치의 Info.plist에서 번들 ID를 읽음, 짐작한 값을 넣지 않음)
public enum NabyApp {
    public static let defaultPath = "/Applications/Naby.app"

    public static func bundleId(appPath: String = defaultPath) -> String? {
        Bundle(url: URL(fileURLWithPath: appPath))?.bundleIdentifier
    }
}
#endif
