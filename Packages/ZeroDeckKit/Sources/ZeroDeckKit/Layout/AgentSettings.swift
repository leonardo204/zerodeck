import Foundation

// MARK: 맥 에이전트 전용 설정(agent-settings.json)
//
// 아이패드가 받아서 쓰는 config.json(DeckConfig)과 따로 둡니다. 이미 배포된 아이패드는 DeckConfig에 없는 필드를 모르고,
// 아이패드가 설정을 저장할 때 모르는 필드는 사라지기 때문입니다. 여기 값은 맥 에이전트만 읽고, 효과는 에이전트가 만드는
// 데이터(이용 점수, 원인 앱 판단, 앱별 묶음 복사)를 거쳐 아이패드에 나타납니다.

/// 이용 기록 개인화(자주 쓰는 앱 점수에 반영)
public struct UsagePersonalization: Codable, Equatable, Sendable {
    /// 늘 점수를 더해 줄 앱(자주 쓰는 앱 바로가기에 고정하고 싶은 앱)
    public struct PinnedApp: Codable, Equatable, Sendable {
        public var bundleId: String
        public var name: String
        /// 점수에 더할 값(1~1000)
        public var weight: Double

        public init(bundleId: String, name: String, weight: Double) {
            self.bundleId = bundleId
            self.name = name
            self.weight = weight
        }
    }

    public static let defaultHalfLifeDays: Double = 7
    public static let halfLifeRange: ClosedRange<Double> = 1...90
    public static let weightRange: ClosedRange<Double> = 1...1000

    /// 점수가 절반으로 줄어드는 기간(일)
    public var halfLifeDays: Double
    /// 점수에 넣지 않을 앱(기록하지 않고, 아이패드로 보내지도 않음)
    public var excludedApps: [String]
    public var pinnedApps: [PinnedApp]

    public init(halfLifeDays: Double = UsagePersonalization.defaultHalfLifeDays,
                excludedApps: [String] = [], pinnedApps: [PinnedApp] = []) {
        self.halfLifeDays = halfLifeDays
        self.excludedApps = excludedApps
        self.pinnedApps = pinnedApps
    }

    public var halfLife: TimeInterval {
        min(max(halfLifeDays, Self.halfLifeRange.lowerBound), Self.halfLifeRange.upperBound) * 86_400
    }

    private enum CodingKeys: String, CodingKey { case halfLifeDays, excludedApps, pinnedApps }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        halfLifeDays = try c.decodeIfPresent(Double.self, forKey: .halfLifeDays) ?? Self.defaultHalfLifeDays
        excludedApps = try c.decodeIfPresent([String].self, forKey: .excludedApps) ?? []
        pinnedApps = (try? c.decodeIfPresent([PinnedApp].self, forKey: .pinnedApps)) ?? []
    }
}

/// 원인 앱 판단에서 뺄 대상
public struct CulpritExclusions: Codable, Equatable, Sendable {
    /// 원인으로 보지 않을 프로그램(실행 파일 이름). nil이면 기본 목록(CulpritFinder.ignoredSystemPrograms)
    public var programs: [String]?
    /// 원인으로 보지 않을 앱 번들 ID(에이전트 자신, 로그인 화면 등 기본 제외에 더함)
    public var apps: [String]

    public init(programs: [String]? = nil, apps: [String] = []) {
        self.programs = programs
        self.apps = apps
    }

    public var effectivePrograms: Set<String> {
        programs.map(Set.init) ?? CulpritFinder.ignoredSystemPrograms
    }

    public var effectiveApps: Set<String> {
        UsageTracker.excluded.union(apps)
    }

    private enum CodingKeys: String, CodingKey { case programs, apps }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        programs = try c.decodeIfPresent([String].self, forKey: .programs)
        apps = try c.decodeIfPresent([String].self, forKey: .apps) ?? []
    }
}

/// 사용자가 만든 앱별 버튼 묶음(프로필에 복사해서 씁니다)
public struct UserAppPreset: Codable, Equatable, Sendable {
    public var bundleId: String
    public var name: String
    public var items: [DeckItem]
    public var updatedAt: Date

    public init(bundleId: String, name: String, items: [DeckItem], updatedAt: Date = Date()) {
        self.bundleId = bundleId
        self.name = name
        self.items = items
        // 파일에는 초 단위(ISO 8601)로 남으므로 처음부터 초 단위로 둡니다.
        self.updatedAt = Date(timeIntervalSince1970: updatedAt.timeIntervalSince1970.rounded(.down))
    }
}

/// 아이패드에서 Claude Code 권한 요청 승인(1.0.17부터)
public struct AIApprovalSettings: Codable, Equatable, Sendable {
    public static let defaultWaitSec = 25
    public static let waitRange: ClosedRange<Int> = 5...120

    /// 아이패드 승인 사용
    public var enabled: Bool
    /// 아이패드 결정을 기다리는 시간(초). 지나면 Claude Code가 평소대로 터미널에서 묻습니다.
    public var waitSec: Int

    public init(enabled: Bool = true, waitSec: Int = AIApprovalSettings.defaultWaitSec) {
        self.enabled = enabled
        self.waitSec = waitSec
    }

    public var clampedWaitSec: Int { min(max(waitSec, Self.waitRange.lowerBound), Self.waitRange.upperBound) }

    /// Claude Code 설정에 넣을 훅 제한 시간(대기 시간 + 10초)
    public var hookTimeoutSec: Int { clampedWaitSec + 10 }

    private enum CodingKeys: String, CodingKey { case enabled, waitSec }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? true
        waitSec = (try? c.decodeIfPresent(Int.self, forKey: .waitSec)) ?? Self.defaultWaitSec
    }
}

public struct AgentSettings: Codable, Equatable, Sendable {
    public static let defaultHistoryLimit = 30
    public static let historyLimitRange: ClosedRange<Int> = 5...200

    public var usage: UsagePersonalization
    public var culprit: CulpritExclusions
    public var userPresets: [UserAppPreset]
    /// 설정 변경 이력 보관 개수
    public var historyLimit: Int
    /// 아이패드에서 Claude Code 권한 요청 승인
    public var aiApproval: AIApprovalSettings

    public init(usage: UsagePersonalization = UsagePersonalization(),
                culprit: CulpritExclusions = CulpritExclusions(),
                userPresets: [UserAppPreset] = [],
                historyLimit: Int = AgentSettings.defaultHistoryLimit,
                aiApproval: AIApprovalSettings = AIApprovalSettings()) {
        self.usage = usage
        self.culprit = culprit
        self.userPresets = userPresets
        self.historyLimit = historyLimit
        self.aiApproval = aiApproval
    }

    private enum CodingKeys: String, CodingKey { case usage, culprit, userPresets, historyLimit, aiApproval }

    /// 빠지거나 읽지 못하는 값은 기본값으로 읽습니다.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        usage = (try? c.decodeIfPresent(UsagePersonalization.self, forKey: .usage)) ?? UsagePersonalization()
        culprit = (try? c.decodeIfPresent(CulpritExclusions.self, forKey: .culprit)) ?? CulpritExclusions()
        userPresets = (try? c.decodeIfPresent([UserAppPreset].self, forKey: .userPresets)) ?? []
        historyLimit = (try? c.decodeIfPresent(Int.self, forKey: .historyLimit)) ?? Self.defaultHistoryLimit
        aiApproval = (try? c.decodeIfPresent(AIApprovalSettings.self, forKey: .aiApproval)) ?? AIApprovalSettings()
    }
}

/// agent-settings.json 저장소
public final class AgentSettingsStore: @unchecked Sendable {
    public let fileURL: URL
    private let lock = NSLock()
    private var cached: AgentSettings?

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public static func defaultStore(directory: URL) -> AgentSettingsStore {
        AgentSettingsStore(fileURL: directory.appendingPathComponent("agent-settings.json"))
    }

    public func load() -> AgentSettings {
        lock.withLock {
            if let cached { return cached }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let loaded = (try? Data(contentsOf: fileURL)).flatMap { try? decoder.decode(AgentSettings.self, from: $0) }
                ?? AgentSettings()
            cached = loaded
            return loaded
        }
    }

    /// 고친 뒤 저장하고 저장한 값을 돌려줍니다.
    @discardableResult
    public func update(_ edit: (inout AgentSettings) throws -> Void) throws -> AgentSettings {
        var settings = load()
        try edit(&settings)
        try save(settings)
        return settings
    }

    public func save(_ settings: AgentSettings) throws {
        try lock.withLock {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(settings).write(to: fileURL, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
            cached = settings
        }
    }
}
