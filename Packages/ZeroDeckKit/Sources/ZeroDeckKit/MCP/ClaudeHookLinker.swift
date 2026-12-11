#if os(macOS)
import Foundation

public enum ClaudeHookLinkerError: Error, LocalizedError, Equatable {
    case invalidSettingsFile
    case executableNotFound

    public var errorDescription: String? {
        switch self {
        case .invalidSettingsFile: "Claude Code 설정 파일(~/.claude/settings.json) 형식을 읽지 못했습니다. 파일을 고친 뒤 다시 시도해 주세요."
        case .executableNotFound: "zerodeck Agent 실행 파일 경로를 찾지 못했습니다."
        }
    }
}

/// Claude Code 사용자 설정(~/.claude/settings.json)에 권한 요청 훅(PermissionRequest)을 등록하거나 해제합니다.
/// 이 파일만 고치고, 우리 항목은 명령에 든 `--hook permission-request`로 알아봅니다. 다른 키와 다른 훅은 그대로 둡니다.
public enum ClaudeHookLinker {
    public static let marker = "--hook permission-request"
    public static let eventName = "PermissionRequest"

    public static var defaultSettingsURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    }

    public static func backupURL(for settingsURL: URL) -> URL {
        settingsURL.deletingLastPathComponent().appendingPathComponent(settingsURL.lastPathComponent + ".zerodeck-backup")
    }

    public enum Status: Equatable, Sendable {
        case notLinked
        /// command: 등록된 명령 전체, executablePath: 명령에서 읽은 실행 파일 경로
        case linked(command: String, executablePath: String?)

        public var isLinked: Bool { if case .linked = self { true } else { false } }

        /// 앱을 옮겨 등록된 경로가 지금 실행 파일과 다른지
        public func isStale(currentExecutablePath: String) -> Bool {
            guard case .linked(_, let path) = self, !currentExecutablePath.isEmpty else { return false }
            return path != currentExecutablePath
        }
    }

    /// 훅 명령(작은따옴표로 경로를 감쌈)
    public static func command(executablePath: String) -> String {
        "'\(executablePath.replacingOccurrences(of: "'", with: "'\\''"))' \(marker)"
    }

    /// 명령에서 실행 파일 경로를 읽습니다.
    static func executablePath(fromCommand command: String) -> String? {
        guard let range = command.range(of: " " + marker) else { return nil }
        var path = String(command[..<range.lowerBound])
        if path.hasPrefix("'"), path.hasSuffix("'"), path.count >= 2 {
            path = String(path.dropFirst().dropLast()).replacingOccurrences(of: "'\\''", with: "'")
        }
        return path
    }

    public static func status(settingsURL: URL = defaultSettingsURL) -> Status {
        guard let root = try? readObjectIfExists(settingsURL),
              let hooks = root["hooks"] as? [String: Any],
              let entries = hooks[eventName] as? [Any] else { return .notLinked }
        for entry in entries {
            guard let inner = (entry as? [String: Any])?["hooks"] as? [Any] else { continue }
            for hook in inner {
                if let cmd = (hook as? [String: Any])?["command"] as? String, cmd.contains(marker) {
                    return .linked(command: cmd, executablePath: executablePath(fromCommand: cmd))
                }
            }
        }
        return .notLinked
    }

    /// 등록(이미 있으면 바꿈). timeoutSec는 Claude Code가 훅을 기다리는 최대 시간입니다.
    public static func link(executablePath: String, timeoutSec: Int, settingsURL: URL = defaultSettingsURL) throws {
        guard !executablePath.isEmpty else { throw ClaudeHookLinkerError.executableNotFound }
        var root = try readObjectIfExists(settingsURL) ?? [:]
        var hooks = (root["hooks"] as? [String: Any]) ?? [:]
        var entries = removingOurs(from: (hooks[eventName] as? [Any]) ?? [])
        entries.append([
            "matcher": "*",
            "hooks": [[
                "type": "command",
                "command": command(executablePath: executablePath),
                "timeout": timeoutSec
            ] as [String: Any]]
        ] as [String: Any])
        hooks[eventName] = entries
        root["hooks"] = hooks
        try write(root, to: settingsURL)
    }

    /// 해제(우리 항목만 지우고, 그래서 비게 된 배열과 객체도 지움)
    public static func unlink(settingsURL: URL = defaultSettingsURL) throws {
        guard status(settingsURL: settingsURL).isLinked, var root = try readObjectIfExists(settingsURL),
              var hooks = root["hooks"] as? [String: Any],
              let entries = hooks[eventName] as? [Any] else { return }
        let remaining = removingOurs(from: entries)
        if remaining.isEmpty { hooks.removeValue(forKey: eventName) } else { hooks[eventName] = remaining }
        if hooks.isEmpty { root.removeValue(forKey: "hooks") } else { root["hooks"] = hooks }
        try write(root, to: settingsURL)
    }

    /// 우리 훅을 뺀 항목 목록(다른 훅과 같은 항목에 있으면 우리 훅만 뺌)
    static func removingOurs(from entries: [Any]) -> [Any] {
        entries.compactMap { entry -> Any? in
            guard var obj = entry as? [String: Any], let inner = obj["hooks"] as? [Any] else { return entry }
            let kept = inner.filter { hook in
                !(((hook as? [String: Any])?["command"] as? String)?.contains(marker) ?? false)
            }
            if kept.count == inner.count { return entry }
            if kept.isEmpty { return nil }
            obj["hooks"] = kept
            return obj
        }
    }

    private static func readObjectIfExists(_ url: URL) throws -> [String: Any]? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data = try Data(contentsOf: url)
        if data.isEmpty { return [:] }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ClaudeHookLinkerError.invalidSettingsFile
        }
        return object
    }

    /// 원본을 백업(같은 이름에 .zerodeck-backup, 덮어씀)한 뒤 원자적으로 씁니다.
    private static func write(_ object: [String: Any], to url: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: url.path) {
            let backup = backupURL(for: url)
            try? fm.removeItem(at: backup)
            try fm.copyItem(at: url, to: backup)
        }
        var data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .withoutEscapingSlashes])
        data.append(0x0A)
        try data.write(to: url, options: [.atomic])
    }
}
#endif
