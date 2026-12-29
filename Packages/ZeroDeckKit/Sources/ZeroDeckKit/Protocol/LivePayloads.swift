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
    /// 세션을 실제로 띄운 맥 앱 이름(예: Indigo, Naby, 터미널). 찾지 못했거나 예전 맥 에이전트(1.0.19 이하)면 nil
    public var appName: String?
    /// 세션 프로세스 번호(맥 안에서만 씀, 아이패드로는 보내지 않음)
    public var pid: Int32?

    public init(id: String, source: Source, project: String?, name: String?, status: AISessionStatus,
                waitingFor: String? = nil, statusSince: Date? = nil, appName: String? = nil, pid: Int32? = nil) {
        self.id = id
        self.source = source
        self.project = project
        self.name = name
        self.status = status
        self.waitingFor = waitingFor
        self.statusSince = statusSince
        self.appName = appName
        self.pid = pid
    }

    private enum CodingKeys: String, CodingKey {
        case id, source, project, name, status, waitingFor, statusSince, appName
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
        appName = try? c.decodeIfPresent(String.self, forKey: .appName)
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

    /// 확인 대기(Claude Code가 터미널에 권한 확인이나 질문을 띄우고 기다림)
    public var isWaiting: Bool { status == .waiting }

    /// 화면에 보여 줄 프로젝트 이름(작업 폴더 이름, 없으면 세션 이름이나 출처)
    public var projectName: String {
        if let project, !project.isEmpty { return (project as NSString).lastPathComponent }
        if let name, !name.isEmpty { return name }
        return source == .naby ? "naby" : "Claude Code"
    }

    /// 대기 이유를 한국어로(모르는 값이면 nil)
    public var waitingReason: String? {
        guard isWaiting else { return nil }
        return Self.waitingReasonLabel(waitingFor)
    }

    public static func waitingReasonLabel(_ raw: String?) -> String? {
        switch raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "permission": "권한 확인"
        case "input needed": "답변 필요"
        case "dialog open": "확인 창"
        case "sandbox request": "네트워크 허용 요청"
        default: nil
        }
    }

    /// 빈 값을 뺀 앱 이름
    private var knownAppName: String? { appName.flatMap { $0.isEmpty ? nil : $0 } }

    /// 확인 대기 알림의 버튼 이름(앱 이름을 모르면 출처로 정함)
    public var openAppTitle: String {
        "\(knownAppName ?? (source == .naby ? "naby" : "터미널")) 열기"
    }

    /// 확인 대기 알림의 둘째 줄(작업 이름, 없으면 폴더 이름). 앱 이름을 모르면 첫 줄에 폴더 이름이 나오므로 nil
    public var waitingBannerDetail: String? {
        guard knownAppName != nil else { return nil }
        if let name, !name.isEmpty { return name }
        return projectName
    }

    /// 확인 대기 알림 문구(예: Indigo · 확인 대기 · 권한 확인). 앱 이름을 모르면 폴더 이름을 씁니다.
    public var waitingBannerText: String {
        var text = "\(knownAppName ?? projectName) · \(AIStatusSummary.waitingLabel)"
        if let reason = waitingReason { text += " · \(reason)" }
        return text
    }
}

public struct AIStatusPayload: Codable, Equatable, Sendable {
    public var sessions: [AISession]
    /// 맥에 설치된 naby 앱 번들 ID(편집 화면에서 예전 아이패드용 기본 동작을 채울 때 씀)
    public var nabyBundleId: String?

    public init(sessions: [AISession] = [], nabyBundleId: String? = nil) {
        self.sessions = sessions
        self.nabyBundleId = nabyBundleId
    }

    private enum CodingKeys: String, CodingKey { case sessions, nabyBundleId }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sessions = (try? c.decodeIfPresent([AISession].self, forKey: .sessions)) ?? []
        nabyBundleId = try? c.decodeIfPresent(String.self, forKey: .nabyBundleId)
    }

    /// 조건에 맞는 세션
    public func sessions(source: AISource, project: String?) -> [AISession] {
        sessions.filter { $0.matches(source: source) && $0.matches(project: project) }
    }

    /// 확인 대기 중인 세션 전체(출처, 프로젝트와 상관없이, 먼저 기다린 순). 위쪽 알림에 씁니다.
    public var waitingSessions: [AISession] {
        sessions.filter(\.isWaiting).sorted { ($0.statusSince ?? .distantPast) < ($1.statusSince ?? .distantPast) }
    }

    /// 버튼에 보여 줄 묶음 상태
    public func summary(source: AISource, project: String?) -> AIStatusSummary {
        let matched = sessions(source: source, project: project)
        let waiting = matched.filter(\.isWaiting).count
        if waiting > 0 { return AIStatusSummary(state: .waiting, count: waiting) }
        let busy = matched.filter { $0.status == .busy }.count
        if busy > 0 { return AIStatusSummary(state: .busy, count: busy) }
        return AIStatusSummary(state: .idle, count: matched.count)
    }
}

/// AI 작업 버튼의 묶음 상태(확인 대기 > 작업 중 > 쉬는 중)
public struct AIStatusSummary: Equatable, Sendable {
    public var state: AISessionStatus
    /// 같은 상태인 세션 수
    public var count: Int

    public init(state: AISessionStatus, count: Int) {
        self.state = state
        self.count = count
    }

    /// 확인 대기 문구(Claude Code가 터미널에 권한 확인이나 질문을 띄움)
    public static let waitingLabel = "확인 대기"

    public var label: String {
        switch state {
        case .waiting: Self.waitingLabel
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

/// live.focus: AI 세션을 띄운 앱(Claude Code는 세션 프로세스의 터미널, naby는 naby 앱) 앞으로
public struct LiveFocusPayload: Codable, Equatable, Sendable {
    public var sessionId: String
    public init(sessionId: String) { self.sessionId = sessionId }
}
