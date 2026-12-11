import Foundation

// MARK: 아이패드 화면 설정(맥과 공유)
//
// 1.0.15까지는 아이패드 안(UserDefaults)에만 저장했습니다. 1.0.16부터 맥 에이전트 설정(config.json)의
// `ipadSettings`에 두어 Claude Code(MCP)에서 바꿀 수 있고, 연결된 아이패드 여러 대가 같은 값을 씁니다.
//
// 호환성 규칙
// - 모든 필드는 선택입니다. 필드가 없으면 아이패드는 자기 기기 값(UserDefaults)을 그대로 씁니다.
//   새 아이패드가 처음 연결되면 비어 있는 필드를 자기 값으로 채워 올립니다(이전).
// - 예전 아이패드(1.0.15 이하)는 이 키를 모르므로 설정을 다시 저장해도 이 값을 보내지 않습니다.
//   맥 에이전트는 아이패드 저장 요청에 이 값이 없으면 기존 값을 유지합니다(ConfigStore.save keepAgentManaged).
// - 예전 맥 에이전트는 auth.ok에 features를 보내지 않습니다. 그때 새 아이패드는 기기 값만 씁니다.
// - 1.0.17에서 추가한 항목(pinnedButtonSide)은 1.0.16 아이패드가 모릅니다. 1.0.16 아이패드는 이 항목을 빼고
//   ipadSettings를 다시 보내므로, 맥 에이전트는 요청에 이 항목이 없으면 기존 값을 유지합니다(DeckConfig.keepingAgentManaged).

/// 공유하는 아이패드 화면 설정 항목
public enum IPadSettingKey: String, CaseIterable, Codable, Sendable {
    case theme, buttonLook, buttonSide, tapSound, showPinnedBar, keepAwake, nowPlayingVisibility
    case statAlerts, statThresholds, personalize, sidebarExpanded
    /// 1.0.17부터
    case pinnedButtonSide

    /// 이 항목을 적용하는 첫 아이패드 앱 버전
    public var minimumAppVersion: String {
        switch self {
        case .pinnedButtonSide: "1.0.17"
        default: IPadSettingsSync.minimumAppVersion
        }
    }

    /// 공유 설정을 처음 만든 1.0.16 뒤에 추가한 항목. 1.0.16 아이패드는 이 항목을 빼고 저장 요청을 보냅니다.
    public static var addedAfterSharedLaunch: [IPadSettingKey] {
        allCases.filter { $0.minimumAppVersion != IPadSettingsSync.minimumAppVersion }
    }

    /// 연결된 아이패드 앱 버전이 이 항목을 적용하는지(버전을 모르면 예전 앱으로 봅니다)
    public func isSupported(byAppVersion appVersion: String?) -> Bool {
        guard let v = appVersion, !v.isEmpty else { return false }
        return !UpdateInfo.isNewer(minimumAppVersion, than: v)
    }
}

/// 맥 설정 파일에 저장하는 아이패드 화면 설정. 값이 없는 필드는 아이패드 기기 값을 씁니다.
public struct IPadSettings: Codable, Equatable, Sendable {
    /// 화면 테마(IPadSettingsCatalog.themes의 id)
    public var theme: String?
    /// 버튼 모양(iconFill, refined, filled)
    public var buttonLook: String?
    /// 자동 배치에서 목표로 하는 버튼 크기(pt, 90~160)
    public var buttonSide: Double?
    /// 버튼 누를 때 효과음
    public var tapSound: Bool?
    /// 화면 아래 고정 버튼 줄 표시
    public var showPinnedBar: Bool?
    /// 앱을 켜 두는 동안 자동 잠금 끄기
    public var keepAwake: Bool?
    /// 재생 정보 표시줄(always, whenPlaying, hidden)
    public var nowPlayingVisibility: String?
    /// 맥 상태가 기준을 넘으면 표시
    public var statAlerts: Bool?
    /// 아이패드 쪽 맥 상태 경고 기준
    public var statThresholds: StatThresholds?
    /// 자주 쓰는 순서로 버튼 정렬(개인화)
    public var personalize: Bool?
    /// 옆 페이지 목록 펼침
    public var sidebarExpanded: Bool?
    /// 화면 아래 고정 버튼 크기(pt, 40~120). 0은 자동(작은 화면 60, 큰 화면 72)입니다. 1.0.17부터.
    /// 값이 없으면(nil) 아이패드 기기 값을 쓰므로 자동을 명시할 때는 0을 저장합니다.
    public var pinnedButtonSide: Double?

    public init(theme: String? = nil, buttonLook: String? = nil, buttonSide: Double? = nil, tapSound: Bool? = nil,
                showPinnedBar: Bool? = nil, keepAwake: Bool? = nil, nowPlayingVisibility: String? = nil,
                statAlerts: Bool? = nil, statThresholds: StatThresholds? = nil, personalize: Bool? = nil,
                sidebarExpanded: Bool? = nil, pinnedButtonSide: Double? = nil) {
        self.theme = theme
        self.buttonLook = buttonLook
        self.buttonSide = buttonSide
        self.tapSound = tapSound
        self.showPinnedBar = showPinnedBar
        self.keepAwake = keepAwake
        self.nowPlayingVisibility = nowPlayingVisibility
        self.statAlerts = statAlerts
        self.statThresholds = statThresholds
        self.personalize = personalize
        self.sidebarExpanded = sidebarExpanded
        self.pinnedButtonSide = pinnedButtonSide
    }

    /// 모든 값을 채운 설정
    public init(_ values: IPadSettingsValues) {
        self.init()
        for key in IPadSettingKey.allCases { set(key, from: values) }
    }

    private enum CodingKeys: String, CodingKey {
        case theme, buttonLook, buttonSide, tapSound, showPinnedBar, keepAwake, nowPlayingVisibility
        case statAlerts, statThresholds, personalize, sidebarExpanded, pinnedButtonSide
    }

    /// 필드 하나가 잘못되어도(뒤 버전이 형식을 바꾼 경우 등) 나머지는 읽습니다.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        theme = try? c.decodeIfPresent(String.self, forKey: .theme)
        buttonLook = try? c.decodeIfPresent(String.self, forKey: .buttonLook)
        buttonSide = try? c.decodeIfPresent(Double.self, forKey: .buttonSide)
        tapSound = try? c.decodeIfPresent(Bool.self, forKey: .tapSound)
        showPinnedBar = try? c.decodeIfPresent(Bool.self, forKey: .showPinnedBar)
        keepAwake = try? c.decodeIfPresent(Bool.self, forKey: .keepAwake)
        nowPlayingVisibility = try? c.decodeIfPresent(String.self, forKey: .nowPlayingVisibility)
        statAlerts = try? c.decodeIfPresent(Bool.self, forKey: .statAlerts)
        statThresholds = try? c.decodeIfPresent(StatThresholds.self, forKey: .statThresholds)
        personalize = try? c.decodeIfPresent(Bool.self, forKey: .personalize)
        sidebarExpanded = try? c.decodeIfPresent(Bool.self, forKey: .sidebarExpanded)
        pinnedButtonSide = try? c.decodeIfPresent(Double.self, forKey: .pinnedButtonSide)
    }

    /// 값이 들어 있는 항목
    public var storedKeys: [IPadSettingKey] {
        IPadSettingKey.allCases.filter { has($0) }
    }

    public func has(_ key: IPadSettingKey) -> Bool {
        switch key {
        case .theme: theme != nil
        case .buttonLook: buttonLook != nil
        case .buttonSide: buttonSide != nil
        case .tapSound: tapSound != nil
        case .showPinnedBar: showPinnedBar != nil
        case .keepAwake: keepAwake != nil
        case .nowPlayingVisibility: nowPlayingVisibility != nil
        case .statAlerts: statAlerts != nil
        case .statThresholds: statThresholds != nil
        case .personalize: personalize != nil
        case .sidebarExpanded: sidebarExpanded != nil
        case .pinnedButtonSide: pinnedButtonSide != nil
        }
    }

    /// 항목 하나를 values의 값으로 채웁니다.
    public mutating func set(_ key: IPadSettingKey, from v: IPadSettingsValues) {
        switch key {
        case .theme: theme = v.theme
        case .buttonLook: buttonLook = v.buttonLook
        case .buttonSide: buttonSide = v.buttonSide
        case .tapSound: tapSound = v.tapSound
        case .showPinnedBar: showPinnedBar = v.showPinnedBar
        case .keepAwake: keepAwake = v.keepAwake
        case .nowPlayingVisibility: nowPlayingVisibility = v.nowPlayingVisibility
        case .statAlerts: statAlerts = v.statAlerts
        case .statThresholds: statThresholds = v.statThresholds
        case .personalize: personalize = v.personalize
        case .sidebarExpanded: sidebarExpanded = v.sidebarExpanded
        case .pinnedButtonSide: pinnedButtonSide = v.pinnedButtonSide ?? IPadSettingsCatalog.pinnedButtonSideAuto
        }
    }

    /// 항목 하나를 다른 설정의 값(없으면 nil)으로 바꿉니다.
    public mutating func copy(_ key: IPadSettingKey, from o: IPadSettings) {
        switch key {
        case .theme: theme = o.theme
        case .buttonLook: buttonLook = o.buttonLook
        case .buttonSide: buttonSide = o.buttonSide
        case .tapSound: tapSound = o.tapSound
        case .showPinnedBar: showPinnedBar = o.showPinnedBar
        case .keepAwake: keepAwake = o.keepAwake
        case .nowPlayingVisibility: nowPlayingVisibility = o.nowPlayingVisibility
        case .statAlerts: statAlerts = o.statAlerts
        case .statThresholds: statThresholds = o.statThresholds
        case .personalize: personalize = o.personalize
        case .sidebarExpanded: sidebarExpanded = o.sidebarExpanded
        case .pinnedButtonSide: pinnedButtonSide = o.pinnedButtonSide
        }
    }

    /// 비어 있는 항목만 values의 값으로 채운 설정(첫 연결 이전에 씀)
    public func filled(from values: IPadSettingsValues) -> IPadSettings {
        var result = self
        for key in IPadSettingKey.allCases where !has(key) { result.set(key, from: values) }
        return result
    }

    /// 이 설정을 기기 값 위에 덮어쓴 결과. 값이 없거나 알 수 없는 값(예: 모르는 테마)인 항목은 기기 값을 씁니다.
    /// - Parameter except: 덮어쓰지 않을 항목(아이패드에서 바꾸고 아직 맥에 올리지 못한 항목)
    public func applied(to local: IPadSettingsValues, except: Set<IPadSettingKey> = []) -> IPadSettingsValues {
        var v = local
        func take(_ key: IPadSettingKey) -> Bool { !except.contains(key) }
        if take(.theme), let t = theme, IPadSettingsCatalog.themeIds.contains(t) { v.theme = t }
        if take(.buttonLook), let b = buttonLook, IPadSettingsCatalog.buttonLookIds.contains(b) { v.buttonLook = b }
        if take(.buttonSide), let s = buttonSide, s.isFinite { v.buttonSide = IPadSettingsCatalog.clampButtonSide(s) }
        if take(.tapSound), let b = tapSound { v.tapSound = b }
        if take(.showPinnedBar), let b = showPinnedBar { v.showPinnedBar = b }
        if take(.keepAwake), let b = keepAwake { v.keepAwake = b }
        if take(.nowPlayingVisibility), let n = nowPlayingVisibility, IPadSettingsCatalog.nowPlayingIds.contains(n) {
            v.nowPlayingVisibility = n
        }
        if take(.statAlerts), let b = statAlerts { v.statAlerts = b }
        if take(.statThresholds), let t = statThresholds { v.statThresholds = t }
        if take(.personalize), let b = personalize { v.personalize = b }
        if take(.sidebarExpanded), let b = sidebarExpanded { v.sidebarExpanded = b }
        if take(.pinnedButtonSide), let s = pinnedButtonSide, s.isFinite {
            v.pinnedButtonSide = s == IPadSettingsCatalog.pinnedButtonSideAuto ? nil : IPadSettingsCatalog.clampPinnedButtonSide(s)
        }
        return v
    }
}

/// 모든 항목이 채워진 아이패드 화면 설정. 기본값은 1.0.15까지 아이패드 기본값과 같습니다.
public struct IPadSettingsValues: Equatable, Sendable {
    public var theme = "dark"
    public var buttonLook = "iconFill"
    public var buttonSide: Double = 120
    public var tapSound = false
    public var showPinnedBar = true
    public var keepAwake = true
    public var nowPlayingVisibility = "whenPlaying"
    public var statAlerts = true
    public var statThresholds = StatThresholds()
    public var personalize = true
    public var sidebarExpanded = false
    /// 고정 버튼 크기(pt). nil은 자동(작은 화면 60, 큰 화면 72)입니다.
    public var pinnedButtonSide: Double? = nil

    public init() {}

    public static let defaults = IPadSettingsValues()

    /// 값이 다른 항목
    public func differingKeys(from other: IPadSettingsValues) -> Set<IPadSettingKey> {
        Set(IPadSettingKey.allCases.filter { key in
            var a = IPadSettings(), b = IPadSettings()
            a.set(key, from: self)
            b.set(key, from: other)
            return a != b
        })
    }
}

/// 항목별 이름, 허용 값, 기본값(MCP describe와 검증에 씀). 아이패드 앱의 DeckTheme, ButtonLook, NowPlayingVisibility와 id가 같아야 합니다.
public enum IPadSettingsCatalog {
    public static let themes: [(id: String, title: String)] = [
        ("system", "시스템 설정 따름"), ("light", "밝은 화면"), ("dark", "어두운 화면"), ("lowPower", "저전력"),
        ("violet", "보라"), ("teal", "청록"), ("midnight", "남색"),
    ]
    public static let buttonLooks: [(id: String, title: String)] = [
        ("iconFill", "아이콘 가득"), ("refined", "세련된 기본"), ("filled", "색 채움"),
    ]
    public static let nowPlayingOptions: [(id: String, title: String)] = [
        ("always", "항상 표시"), ("whenPlaying", "곡 정보가 있을 때만"), ("hidden", "숨기기"),
    ]
    public static var themeIds: [String] { themes.map(\.id) }
    public static var buttonLookIds: [String] { buttonLooks.map(\.id) }
    public static var nowPlayingIds: [String] { nowPlayingOptions.map(\.id) }

    public static let buttonSideRange: ClosedRange<Double> = 90...160

    public static func clampButtonSide(_ v: Double) -> Double {
        min(max(v, buttonSideRange.lowerBound), buttonSideRange.upperBound)
    }

    /// 고정 버튼 크기 범위(pt)
    public static let pinnedButtonSideRange: ClosedRange<Double> = 40...120
    /// 맥 설정 파일에서 고정 버튼 크기 "자동"을 나타내는 값
    public static let pinnedButtonSideAuto: Double = 0
    /// 자동일 때 쓰는 크기(아이패드 1.0.16까지와 같음)
    public static let pinnedButtonSideAutoCompact: Double = 60
    public static let pinnedButtonSideAutoRegular: Double = 72

    /// 고정 버튼 크기 선택지(아이패드 설정 화면, MCP 이름). side가 nil이면 자동입니다.
    public static let pinnedButtonSizes: [(id: String, title: String, side: Double?)] = [
        ("auto", "자동", nil), ("small", "작게", 48), ("medium", "보통", 64), ("large", "크게", 84), ("xlarge", "아주 크게", 104),
    ]

    public static func clampPinnedButtonSide(_ v: Double) -> Double {
        min(max(v, pinnedButtonSideRange.lowerBound), pinnedButtonSideRange.upperBound)
    }

    /// 고정 버튼 크기 표시 이름. 예: "자동", "크게(84pt)", "90pt"
    public static func pinnedButtonSizeLabel(_ side: Double?) -> String {
        guard let side else { return "자동" }
        let n = side.rounded() == side ? String(Int(side)) : String(side)
        if let hit = pinnedButtonSizes.first(where: { $0.side == side }) { return "\(hit.title)(\(n)pt)" }
        return "\(n)pt"
    }

    /// 경고 기준 항목(아이패드 설정 화면의 범위와 같음)
    public struct ThresholdSpec: Sendable {
        public let key: String
        public let title: String
        public let range: ClosedRange<Double>
        public let step: Double
        public let keyPath: WritableKeyPath<StatThresholds, Double> & Sendable
    }

    public static let thresholdSpecs: [ThresholdSpec] = [
        ThresholdSpec(key: "cpuPercent", title: "CPU 사용률(%) 이상", range: 50...95, step: 5, keyPath: \.cpuPercent),
        ThresholdSpec(key: "memoryPercent", title: "메모리 사용률(%) 이상", range: 50...95, step: 1, keyPath: \.memoryPercent),
        ThresholdSpec(key: "diskPercent", title: "디스크 사용률(%) 이상", range: 50...95, step: 1, keyPath: \.diskPercent),
        ThresholdSpec(key: "batteryPercent", title: "배터리 잔량(%) 이하(충전 중 제외)", range: 5...50, step: 5, keyPath: \.batteryPercent),
        ThresholdSpec(key: "loadPerCore", title: "1분 평균 부하가 코어 수의 몇 배 이상", range: 0.5...3, step: 0.1, keyPath: \.loadPerCore),
        ThresholdSpec(key: "uptimeDays", title: "켜진 시간(일) 이상", range: 1...60, step: 1, keyPath: \.uptimeDays),
    ]

    public static func title(_ key: IPadSettingKey) -> String {
        switch key {
        case .theme: "테마"
        case .buttonLook: "버튼 모양"
        case .buttonSide: "버튼 크기(pt)"
        case .tapSound: "버튼 누를 때 효과음"
        case .showPinnedBar: "화면 아래 고정 버튼 표시"
        case .keepAwake: "앱을 켜 두는 동안 자동 잠금 끄기"
        case .nowPlayingVisibility: "재생 정보 표시줄"
        case .statAlerts: "맥 상태가 기준을 넘으면 표시"
        case .statThresholds: "맥 상태 경고 기준"
        case .personalize: "자주 쓰는 순서로 버튼 정렬"
        case .sidebarExpanded: "옆 페이지 목록 펼침"
        case .pinnedButtonSide: "고정 버튼 크기(pt)"
        }
    }
}

/// 아이패드와 맥 사이 공유 설정 맞추기
public enum IPadSettingsSync {
    /// auth.ok features에 넣는 이름(이 값이 있으면 맥 에이전트가 공유 설정을 받습니다)
    public static let feature = "ipadSettings"
    /// 공유 설정을 받는 첫 아이패드 앱 버전
    public static let minimumAppVersion = "1.0.16"

    /// 지금 화면에 쓸 값. 맥이 공유 설정을 모르거나 값이 없으면 기기 값을 씁니다.
    public static func effective(shared: IPadSettings?, local: IPadSettingsValues, agentSupportsShared: Bool) -> IPadSettingsValues {
        guard agentSupportsShared, let shared else { return local }
        return shared.applied(to: local)
    }

    /// 맥에 올릴 설정. 올릴 것이 없으면 nil입니다.
    /// - Parameters:
    ///   - base: 맥에서 받은 최신 설정
    ///   - local: 아이패드 지금 값
    ///   - changedKeys: 아이패드에서 사용자가 바꾼 항목
    ///   - status: 아이패드에서 바꾼 맥 상태 표시줄(크기, 항목). nil이면 바꾸지 않음
    ///   - localStatus: 첫 연결 이전에 쓸 아이패드의 맥 상태 표시줄 값
    ///   - migration: 첫 연결 이전. 맥 쪽에 비어 있는 항목만 아이패드 값으로 채웁니다(이미 있는 값은 맥 값을 따름).
    public static func upload(base: DeckConfig, local: IPadSettingsValues, changedKeys: Set<IPadSettingKey>,
                              status: (size: StatusDisplaySize, items: [StatusItemEntry])?,
                              localStatus: (size: StatusDisplaySize, items: [StatusItemEntry]),
                              migration: Bool) -> DeckConfig? {
        var next = base
        var settings = base.ipadSettings ?? IPadSettings()
        for key in changedKeys { settings.set(key, from: local) }
        if migration { settings = settings.filled(from: local) }
        if settings != (base.ipadSettings ?? IPadSettings()) || (migration && base.ipadSettings == nil) {
            next.ipadSettings = settings
        }
        let statusSource = status ?? ((migration && base.statusDisplay == nil) ? localStatus : nil)
        if let s = statusSource {
            next.statusDisplay = StatusDisplayConfig(revision: (base.statusDisplay?.revision ?? 0) + 1, size: s.size, items: s.items)
        }
        return next == base ? nil : next
    }

    /// 연결된 아이패드 앱 버전이 공유 설정을 받는지(버전을 모르면 예전 앱으로 봅니다)
    public static func appReceivesShared(_ appVersion: String?) -> Bool {
        guard let v = appVersion, !v.isEmpty else { return false }
        return !UpdateInfo.isNewer(minimumAppVersion, than: v)
    }
}
