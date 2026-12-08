#if os(macOS)
import Foundation

public enum ClaudeCodeLinkerError: Error, LocalizedError, Equatable {
    case invalidConfigFile
    case executableNotFound

    public var errorDescription: String? {
        switch self {
        case .invalidConfigFile: "Claude Code 설정 파일(.claude.json) 형식을 읽지 못했습니다."
        case .executableNotFound: "zerodeck Agent 실행 파일 경로를 찾지 못했습니다."
        }
    }
}

/// 사용자의 Claude Code(~/.claude.json)에 zerodeck MCP 서버를 등록하거나 해제합니다.
public enum ClaudeCodeLinker {
    public static let serverName = "zerodeck"

    public static var defaultConfigURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude.json")
    }

    public enum Status: Equatable, Sendable {
        case notLinked
        case linked(command: String)
    }

    public static func status(configURL: URL = defaultConfigURL) -> Status {
        guard let root = try? readObjectIfExists(configURL),
              let servers = root["mcpServers"] as? [String: Any],
              let entry = servers[serverName] as? [String: Any],
              let command = entry["command"] as? String else {
            return .notLinked
        }
        return .linked(command: command)
    }

    public static func link(executablePath: String, configURL: URL = defaultConfigURL) throws {
        guard !executablePath.isEmpty else { throw ClaudeCodeLinkerError.executableNotFound }
        var root = try readObjectIfExists(configURL) ?? [:]
        var servers = (root["mcpServers"] as? [String: Any]) ?? [:]
        servers[serverName] = [
            "type": "stdio",
            "command": executablePath,
            "args": ["--mcp"]
        ]
        root["mcpServers"] = servers
        try writeObject(root, to: configURL)
    }

    public static func unlink(configURL: URL = defaultConfigURL) throws {
        guard var root = try readObjectIfExists(configURL),
              var servers = root["mcpServers"] as? [String: Any],
              servers[serverName] != nil else {
            return
        }
        servers.removeValue(forKey: serverName)
        root["mcpServers"] = servers
        try writeObject(root, to: configURL)
    }

    public static func cliCommand(executablePath: String) -> String {
        "claude mcp add --scope user \(serverName) -- \"\(executablePath)\" --mcp"
    }

    private static func readObjectIfExists(_ url: URL) throws -> [String: Any]? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data = try Data(contentsOf: url)
        if data.isEmpty { return [:] }
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ClaudeCodeLinkerError.invalidConfigFile
        }
        return object
    }

    private static func writeObject(_ object: [String: Any], to url: URL) throws {
        let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: url, options: [.atomic])
    }
}
#endif
