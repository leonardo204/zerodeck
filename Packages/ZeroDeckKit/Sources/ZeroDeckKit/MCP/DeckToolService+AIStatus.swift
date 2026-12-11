import Foundation

// MARK: AI 작업 상태와 아이패드 승인(zerodeck_manage_ai_status, 1.0.17부터)

extension DeckToolService {
    public func manageAIStatus(args: [String: JSONValue]) throws -> JSONValue {
        let operation = args["operation"]?.stringValue ?? "status"
        switch operation {
        case "status":
            return aiStatusReport()
        case "link_hook", "unlink_hook":
            guard args["confirm"]?.boolValue == true else {
                throw DeckToolError("\(operation)는 Claude Code 설정 파일(~/.claude/settings.json)을 고칩니다. 사용자에게 확인한 뒤 confirm: true를 넣어 다시 불러 주세요.")
            }
            #if os(macOS)
            let url = host.claudeSettingsURL ?? ClaudeHookLinker.defaultSettingsURL
            if operation == "link_hook" {
                guard let path = host.agentExecutablePath, !path.isEmpty else {
                    throw DeckToolError("맥 에이전트 실행 파일 경로를 알 수 없습니다. 맥 에이전트에서만 연결할 수 있습니다.")
                }
                try ClaudeHookLinker.link(executablePath: path, timeoutSec: agentSettings.load().aiApproval.hookTimeoutSec, settingsURL: url)
            } else {
                try ClaudeHookLinker.unlink(settingsURL: url)
            }
            var report = aiStatusReport()
            if case .object(var obj) = report {
                obj["ok"] = .bool(true)
                obj["message"] = .string(operation == "link_hook"
                    ? "Claude Code 권한 요청 훅을 연결했습니다. 새로 시작한 Claude Code 세션부터 적용됩니다. 원본은 settings.json.zerodeck-backup으로 보관했습니다."
                    : "Claude Code 권한 요청 훅을 해제했습니다. 다른 설정과 훅은 그대로 두었습니다.")
                report = .object(obj)
            }
            return report
            #else
            throw DeckToolError("맥 에이전트에서만 쓸 수 있습니다.")
            #endif
        case "set":
            var changed = false
            let settings = try agentSettings.update { s in
                if let enabled = args["approvalEnabled"]?.boolValue {
                    s.aiApproval.enabled = enabled
                    changed = true
                }
                if let value = args["approvalWaitSec"] {
                    guard let sec = value.intValue, AIApprovalSettings.waitRange.contains(sec) else {
                        throw DeckToolError("approvalWaitSec는 \(AIApprovalSettings.waitRange.lowerBound)~\(AIApprovalSettings.waitRange.upperBound)초입니다.")
                    }
                    s.aiApproval.waitSec = sec
                    changed = true
                }
            }
            guard changed else { throw DeckToolError("set에는 approvalEnabled 또는 approvalWaitSec가 필요합니다.") }
            host.onAgentSettingsChanged?(settings)
            #if os(macOS)
            // 훅 제한 시간(대기 시간 + 10초)을 맞춥니다.
            let url = host.claudeSettingsURL ?? ClaudeHookLinker.defaultSettingsURL
            if case .linked(_, let path?) = ClaudeHookLinker.status(settingsURL: url), args["approvalWaitSec"] != nil {
                try ClaudeHookLinker.link(executablePath: host.agentExecutablePath ?? path,
                                          timeoutSec: settings.aiApproval.hookTimeoutSec, settingsURL: url)
            }
            #endif
            return aiStatusReport()
        default:
            throw DeckToolError("알 수 없는 작업입니다: \(operation). status, link_hook, unlink_hook, set을 쓸 수 있습니다.")
        }
    }

    func aiStatusReport() -> JSONValue {
        let approval = agentSettings.load().aiApproval
        var obj: [String: JSONValue] = [
            "approvalEnabled": .bool(approval.enabled),
            "approvalWaitSec": .int(approval.clampedWaitSec)
        ]
        if let status = host.aiStatus?() {
            func date(_ d: Date?) -> JSONValue { d.map { .string(ISO8601DateFormatter().string(from: $0)) } ?? .null }
            obj["sessions"] = .array(status.sessions.map { s in
                .object([
                    "id": .string(s.id),
                    "source": .string(s.source.rawValue),
                    "project": s.project.map(JSONValue.string) ?? .null,
                    "name": s.name.map(JSONValue.string) ?? .null,
                    "status": .string(s.status.rawValue),
                    "waitingFor": s.waitingFor.map(JSONValue.string) ?? .null,
                    "statusSince": date(s.statusSince)
                ])
            })
            obj["pendingApprovals"] = .array(status.approvals.map { r in
                .object([
                    "id": .string(r.id),
                    "project": r.project.map(JSONValue.string) ?? .null,
                    "toolName": .string(r.toolName),
                    "summary": .string(r.summary),
                    "expiresAt": date(r.expiresAt)
                ])
            })
        } else {
            obj["sessions"] = .array([])
            obj["pendingApprovals"] = .array([])
            obj["note"] = .string("세션과 승인 요청은 실행 중인 맥 에이전트에서만 볼 수 있습니다.")
        }
        #if os(macOS)
        let url = host.claudeSettingsURL ?? ClaudeHookLinker.defaultSettingsURL
        let status = ClaudeHookLinker.status(settingsURL: url)
        var hook: [String: JSONValue] = ["linked": .bool(status.isLinked), "settingsFile": .string(url.path)]
        if case .linked(let command, _) = status {
            hook["command"] = .string(command)
            hook["needsPathUpdate"] = .bool(status.isStale(currentExecutablePath: host.agentExecutablePath ?? ""))
        }
        obj["hook"] = .object(hook)
        #endif
        return .object(obj)
    }
}
