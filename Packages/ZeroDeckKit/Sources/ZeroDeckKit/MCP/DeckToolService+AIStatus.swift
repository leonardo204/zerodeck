import Foundation

// MARK: AI 작업 상태(zerodeck_manage_ai_status, 1.0.17부터)

extension DeckToolService {
    public func manageAIStatus(args: [String: JSONValue]) throws -> JSONValue {
        let operation = args["operation"]?.stringValue ?? "status"
        switch operation {
        case "status":
            return aiStatusReport()
        default:
            throw DeckToolError("알 수 없는 작업입니다: \(operation). status만 쓸 수 있습니다.")
        }
    }

    func aiStatusReport() -> JSONValue {
        var obj: [String: JSONValue] = [:]
        if let status = host.aiStatus?() {
            func date(_ d: Date?) -> JSONValue { d.map { .string(ISO8601DateFormatter().string(from: $0)) } ?? .null }
            obj["sessions"] = .array(status.sessions.map { s in
                .object([
                    "id": .string(s.id),
                    "source": .string(s.source.rawValue),
                    "project": s.project.map(JSONValue.string) ?? .null,
                    "name": s.name.map(JSONValue.string) ?? .null,
                    "status": .string(s.status.rawValue),
                    "label": .string(AIStatusSummary(state: s.status, count: 1).label),
                    "waitingFor": s.waitingFor.map(JSONValue.string) ?? .null,
                    "waitingReason": s.waitingReason.map(JSONValue.string) ?? .null,
                    "statusSince": date(s.statusSince)
                ])
            })
        } else {
            obj["sessions"] = .array([])
            obj["note"] = .string("세션 상태는 실행 중인 맥 에이전트에서만 볼 수 있습니다.")
        }
        return .object(obj)
    }
}
