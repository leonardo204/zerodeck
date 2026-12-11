import Foundation

// MARK: 실시간 표시 메시지(1.0.17부터)

public enum LiveButtons {
    /// auth.ok features에 넣는 이름. 이 값이 있을 때만 아이패드가 실시간 표시 편집 화면을 보이고 live.* 메시지를 보냅니다.
    public static let feature = "liveButtons"
    /// 버튼 얼굴에 보여 줄 최대 글자 수
    public static let faceLimit = 24
    /// 길게 누를 때 보여 줄 전체 결과 최대 글자 수
    public static let fullLimit = 200

    /// 명령 출력에서 버튼에 보여 줄 값(공백을 뺀 첫 줄, 24자)과 전체 값(200자)을 만듭니다.
    public static func display(from output: String) -> (face: String, full: String) {
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        let firstLine = trimmed.split(whereSeparator: \.isNewline).first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        return (String(firstLine.prefix(faceLimit)), String(trimmed.prefix(fullLimit)))
    }
}

public enum LiveValueState: String, Codable, Sendable {
    case ok, error, running
}

/// 명령, 단축어 결과 하나
public struct LiveValue: Codable, Equatable, Sendable {
    /// 버튼에 보여 줄 값(첫 줄, 24자)
    public var text: String
    /// 길게 누를 때 보여 줄 전체 결과(200자)
    public var fullText: String?
    public var state: LiveValueState
    public var updatedAt: Date

    public init(text: String, fullText: String? = nil, state: LiveValueState, updatedAt: Date = Date()) {
        self.text = text
        self.fullText = fullText
        self.state = state
        self.updatedAt = updatedAt
    }

    /// 시각만 다른 값은 같은 값으로 봅니다(바뀐 것만 보낼 때).
    public func sameContent(as other: LiveValue) -> Bool {
        text == other.text && fullText == other.fullText && state == other.state
    }
}

/// AI 세션 상태. 모르는 값은 쉬는 중으로 읽습니다.
public enum AISessionStatus: String, Codable, Sendable {
    case busy, waiting, idle

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = AISessionStatus(rawValue: raw) ?? .idle
    }
}

/// 아이패드에서 허용, 거부할 Claude Code 권한 요청
public struct ApprovalRequest: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var sessionId: String?
    /// 작업 폴더(cwd)
    public var project: String?
    public var toolName: String
    /// 짧은 설명(Bash는 명령 앞 120자, Edit와 Write는 파일 경로)
    public var summary: String
    public var createdAt: Date
    public var expiresAt: Date

    public init(id: String, sessionId: String?, project: String?, toolName: String, summary: String,
                createdAt: Date, expiresAt: Date) {
        self.id = id
        self.sessionId = sessionId
        self.project = project
        self.toolName = toolName
        self.summary = summary
        self.createdAt = createdAt
        self.expiresAt = expiresAt
    }

    /// 화면에 보여 줄 프로젝트 이름(폴더 이름)
    public var projectName: String {
        guard let project, !project.isEmpty else { return "Claude Code" }
        return (project as NSString).lastPathComponent
    }
}

/// Claude Code, naby 세션 하나
public struct AISession: Codable, Equatable, Identifiable, Sendable {
    public enum Source: String, Codable, Sendable {
        case claudeCode, naby
    }

    public var id: String
    public var source: Source
    /// 작업 폴더(cwd)
    public var project: String?
    public var name: String?
    public var status: AISessionStatus
    /// waiting일 때 이유(permission, input needed 등)
    public var waitingFor: String?
    public var statusSince: Date?
    public var pendingApproval: ApprovalRequest?
    /// 세션 프로세스 번호(맥 안에서만 씀, 아이패드로는 보내지 않음)
    public var pid: Int32?

    public init(id: String, source: Source, project: String?, name: String?, status: AISessionStatus,
                waitingFor: String? = nil, statusSince: Date? = nil, pendingApproval: ApprovalRequest? = nil,
                pid: Int32? = nil) {
        self.id = id
        self.source = source
        self.project = project
        self.name = name
        self.status = status
        self.waitingFor = waitingFor
        self.statusSince = statusSince
        self.pendingApproval = pendingApproval
        self.pid = pid
    }

    private enum CodingKeys: String, CodingKey {
        case id, source, project, name, status, waitingFor, statusSince, pendingApproval
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        source = (try? c.decode(Source.self, forKey: .source)) ?? .claudeCode
        project = try c.decodeIfPresent(String.self, forKey: .project)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        status = (try? c.decode(AISessionStatus.self, forKey: .status)) ?? .idle
        waitingFor = try c.decodeIfPresent(String.self, forKey: .waitingFor)
        statusSince = try c.decodeIfPresent(Date.self, forKey: .statusSince)
        pendingApproval = try? c.decodeIfPresent(ApprovalRequest.self, forKey: .pendingApproval)
        pid = nil
    }

    /// 작업 폴더가 project 조건에 맞는지(전체 경로가 같거나 폴더 이름이 같음)
    public func matches(project filter: String?) -> Bool {
        guard let filter = filter?.trimmingCharacters(in: .whitespacesAndNewlines), !filter.isEmpty else { return true }
        guard let project, !project.isEmpty else { return false }
        let normalized = filter.hasSuffix("/") && filter.count > 1 ? String(filter.dropLast()) : filter
        return project == normalized || (project as NSString).lastPathComponent == normalized
    }

    public func matches(source filter: AISource) -> Bool {
        switch filter {
        case .any: true
        case .claudeCode: source == .claudeCode
        case .naby: source == .naby
        }
    }

    /// 승인 대기(세션이 waiting이거나 아이패드 승인 요청이 있음)
    public var isWaiting: Bool { status == .waiting || pendingApproval != nil }
}

public struct AIStatusPayload: Codable, Equatable, Sendable {
    public var sessions: [AISession]
    /// 대기 중인 권한 요청 전체(세션 파일을 찾지 못한 요청도 포함, 위쪽 알림에 씀)
    public var approvals: [ApprovalRequest]
    /// 맥에 설치된 naby 앱 번들 ID(편집 화면에서 예전 아이패드용 기본 동작을 채울 때 씀)
    public var nabyBundleId: String?

    public init(sessions: [AISession] = [], approvals: [ApprovalRequest] = [], nabyBundleId: String? = nil) {
        self.sessions = sessions
        self.approvals = approvals
        self.nabyBundleId = nabyBundleId
    }

    private enum CodingKeys: String, CodingKey { case sessions, approvals, nabyBundleId }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sessions = (try? c.decodeIfPresent([AISession].self, forKey: .sessions)) ?? []
        approvals = (try? c.decodeIfPresent([ApprovalRequest].self, forKey: .approvals)) ?? []
        nabyBundleId = try? c.decodeIfPresent(String.self, forKey: .nabyBundleId)
    }

    /// 조건에 맞는 세션
    public func sessions(source: AISource, project: String?) -> [AISession] {
        sessions.filter { $0.matches(source: source) && $0.matches(project: project) }
    }

    /// 조건에 맞는 Claude Code 세션의 대기 중 권한 요청(가장 오래된 것부터)
    public func pendingApprovals(source: AISource, project: String?) -> [ApprovalRequest] {
        guard source != .naby else { return [] }
        let ids = Set(sessions(source: source, project: project).map(\.id))
        return approvals.filter { req in
            if let sid = req.sessionId, ids.contains(sid) { return true }
            // 세션 파일을 찾지 못한 요청은 작업 폴더로 맞춥니다.
            let probe = AISession(id: req.sessionId ?? req.id, source: .claudeCode, project: req.project, name: nil, status: .waiting)
            return !sessions.contains { $0.id == req.sessionId } && probe.matches(project: project)
        }.sorted { $0.createdAt < $1.createdAt }
    }

    /// 버튼에 보여 줄 묶음 상태
    public func summary(source: AISource, project: String?) -> AIStatusSummary {
        let matched = sessions(source: source, project: project)
        let approvals = pendingApprovals(source: source, project: project)
        let waiting = matched.filter(\.isWaiting).count
        if waiting > 0 || !approvals.isEmpty {
            return AIStatusSummary(state: .waiting, count: max(waiting, approvals.isEmpty ? 0 : 1))
        }
        let busy = matched.filter { $0.status == .busy }.count
        if busy > 0 { return AIStatusSummary(state: .busy, count: busy) }
        return AIStatusSummary(state: .idle, count: matched.count)
    }
}

/// AI 작업 버튼의 묶음 상태(승인 대기 > 작업 중 > 쉬는 중)
public struct AIStatusSummary: Equatable, Sendable {
    public var state: AISessionStatus
    /// 같은 상태인 세션 수
    public var count: Int

    public init(state: AISessionStatus, count: Int) {
        self.state = state
        self.count = count
    }

    public var label: String {
        switch state {
        case .waiting: "승인 대기"
        case .busy: "작업 중"
        case .idle: "쉬는 중"
        }
    }

    /// 버튼 글자(둘 이상이면 개수를 붙임, 예: 작업 중 2)
    public var text: String {
        count > 1 && state != .idle ? "\(label) \(count)" : label
    }

    public var symbol: String {
        switch state {
        case .waiting: "hand.raised.fill"
        case .busy: "sparkles"
        case .idle: "moon.zzz.fill"
        }
    }
}

/// 켜짐 상태 지금 값. 읽지 못한 값은 비어 있습니다.
public struct LiveToggles: Codable, Equatable, Sendable {
    public var micMuted: Bool?
    public var cameraInUse: Bool?
    public var wifiOn: Bool?

    public init(micMuted: Bool? = nil, cameraInUse: Bool? = nil, wifiOn: Bool? = nil) {
        self.micMuted = micMuted
        self.cameraInUse = cameraInUse
        self.wifiOn = wifiOn
    }

    public func value(_ kind: ToggleKind) -> Bool? {
        switch kind {
        case .micMute: micMuted
        case .camera: cameraInUse
        case .wifi: wifiOn
        }
    }
}

/// state.live 내용. 바뀐 부분만 다시 보내지 않고 늘 전체를 보냅니다(값이 바뀔 때만, 0.5초에 한 번까지).
public struct LivePayload: Codable, Equatable, Sendable {
    /// 버튼 ID(UUID 문자열) → 명령, 단축어 결과
    public var values: [String: LiveValue]
    public var ai: AIStatusPayload?
    public var toggles: LiveToggles?

    public init(values: [String: LiveValue] = [:], ai: AIStatusPayload? = nil, toggles: LiveToggles? = nil) {
        self.values = values
        self.ai = ai
        self.toggles = toggles
    }

    private enum CodingKeys: String, CodingKey { case values, ai, toggles }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        values = (try? c.decodeIfPresent([String: LiveValue].self, forKey: .values)) ?? [:]
        ai = try? c.decodeIfPresent(AIStatusPayload.self, forKey: .ai)
        toggles = try? c.decodeIfPresent(LiveToggles.self, forKey: .toggles)
    }
}

/// live.subscribe
public struct LiveSubscribePayload: Codable, Equatable, Sendable {
    public var enabled: Bool
    public init(enabled: Bool = true) { self.enabled = enabled }
}

/// live.refresh, live.press
public struct LiveButtonPayload: Codable, Equatable, Sendable {
    public var buttonId: UUID
    public init(buttonId: UUID) { self.buttonId = buttonId }
}

/// ai.decide
public struct AIDecidePayload: Codable, Equatable, Sendable {
    public var requestId: String
    public var allow: Bool
    public init(requestId: String, allow: Bool) {
        self.requestId = requestId
        self.allow = allow
    }
}
