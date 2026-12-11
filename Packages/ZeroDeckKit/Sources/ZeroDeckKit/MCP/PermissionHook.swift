import Foundation

// MARK: Claude Code 권한 요청 훅(--hook permission-request)
//
// Claude Code가 터미널에 권한 확인을 띄우기 전에 실행하는 명령입니다. 표준 입력으로 받은 요청을 실행 중인 맥 에이전트의
// 로컬 API(127.0.0.1)로 보내고, 아이패드의 결정을 기다립니다. 결정이 없으면(에이전트 꺼짐, 아이패드 없음, 시간 초과)
// 아무것도 출력하지 않고 끝나 Claude Code가 평소대로 터미널에서 묻게 합니다. 표준 출력에는 결정 JSON 한 줄만 씁니다.

/// 훅 표준 입력(필요한 필드만 읽고 나머지는 무시)
public struct PermissionHookInput: Codable, Equatable, Sendable {
    public var sessionId: String?
    public var cwd: String?
    public var toolName: String?
    public var toolInput: JSONValue?
    public var hookEventName: String?

    public init(sessionId: String?, cwd: String?, toolName: String?, toolInput: JSONValue?, hookEventName: String? = nil) {
        self.sessionId = sessionId
        self.cwd = cwd
        self.toolName = toolName
        self.toolInput = toolInput
        self.hookEventName = hookEventName
    }

    private enum CodingKeys: String, CodingKey {
        case sessionId = "session_id", cwd, toolName = "tool_name", toolInput = "tool_input", hookEventName = "hook_event_name"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sessionId = try? c.decodeIfPresent(String.self, forKey: .sessionId)
        cwd = try? c.decodeIfPresent(String.self, forKey: .cwd)
        toolName = try? c.decodeIfPresent(String.self, forKey: .toolName)
        toolInput = try? c.decodeIfPresent(JSONValue.self, forKey: .toolInput)
        hookEventName = try? c.decodeIfPresent(String.self, forKey: .hookEventName)
    }
}

/// 맥 에이전트가 훅에 돌려주는 결정
public enum HookDecision: String, Codable, Sendable {
    case allow, deny
    /// 결정 없음(Claude Code가 평소대로 묻게 함)
    case none
}

public struct HookDecisionResponse: Codable, Equatable, Sendable {
    public var decision: HookDecision
    public init(decision: HookDecision) { self.decision = decision }
}

public enum PermissionHookOutput {
    public static let allow = #"{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}"#
    public static let deny = #"{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"deny","message":"아이패드에서 거부했습니다."}}}"#

    /// 결정에 맞는 출력 줄(결정 없음이면 nil, 아무것도 출력하지 않음)
    public static func line(for decision: HookDecision) -> String? {
        switch decision {
        case .allow: allow
        case .deny: deny
        case .none: nil
        }
    }
}

/// 권한 요청을 짧게 설명합니다(Bash는 명령 앞 120자, Edit와 Write는 파일 경로, 그 밖에는 JSON 앞 120자).
public enum ApprovalSummary {
    public static let limit = 120

    public static func summarize(toolName: String, input: JSONValue?) -> String {
        let obj = input?.objectValue ?? [:]
        switch toolName {
        case "Bash":
            if let cmd = obj["command"]?.stringValue { return String(cmd.prefix(limit)) }
        case "Edit", "Write", "MultiEdit", "NotebookEdit", "Read":
            if let path = obj["file_path"]?.stringValue ?? obj["notebook_path"]?.stringValue { return path }
        default:
            break
        }
        guard let input, let data = try? input.encodeData() else { return "" }
        return String(String(decoding: data, as: UTF8.self).prefix(limit))
    }
}

#if os(macOS)
public enum PermissionHookClient {
    public static let path = "/hook/permission-request"
    /// 훅이 에이전트를 기다리는 최대 시간(에이전트의 대기 시간 최대 120초 + 여유)
    public static let maxWaitSec: TimeInterval = 130

    /// 훅 한 번 실행: 표준 입력을 에이전트에 보내고 출력할 줄을 돌려줍니다(없으면 nil).
    public static func run(input: Data, infoFileURL: URL = LocalAPIServer.defaultInfoURL) async -> String? {
        guard !input.isEmpty,
              (try? JSONDecoder().decode(PermissionHookInput.self, from: input)) != nil,
              let infoData = try? Data(contentsOf: infoFileURL),
              let info = try? JSONDecoder().decode(LocalAPIInfo.self, from: infoData),
              kill(info.pid, 0) == 0,
              let url = URL(string: "http://127.0.0.1:\(info.port)\(path)") else {
            log("맥 에이전트가 실행 중이지 않거나 로컬 API가 꺼져 있습니다.")
            return nil
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(info.token)", forHTTPHeaderField: "Authorization")
        request.httpBody = input
        request.timeoutInterval = maxWaitSec
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = maxWaitSec
        config.timeoutIntervalForResource = maxWaitSec
        config.connectionProxyDictionary = [:]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        do {
            let (data, response) = try await session.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let reply = try? JSONDecoder().decode(HookDecisionResponse.self, from: data) else {
                log("맥 에이전트 응답을 읽지 못했습니다.")
                return nil
            }
            return PermissionHookOutput.line(for: reply.decision)
        } catch {
            log("맥 에이전트에 연결하지 못했습니다: \(error.localizedDescription)")
            return nil
        }
    }

    /// 기록은 표준 오류에만 씁니다.
    static func log(_ text: String) {
        FileHandle.standardError.write(Data("zerodeck hook: \(text)\n".utf8))
    }
}
#endif
