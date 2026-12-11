import Foundation

/// 설정 원본. 맥 에이전트가 저장하고 아이패드는 사본을 보관합니다.
public struct DeckConfig: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    /// 저장할 때마다 1씩 증가합니다. 동시 편집 충돌 검사에 씁니다.
    public var version: Int
    public var profiles: [Profile]
    public var defaultProfileId: UUID
    /// 앞에 있는 맥 앱에 따라 프로필을 자동 전환할지 여부
    public var autoSwitch: Bool
    /// 고정 버튼: 프로필, 페이지와 관계없이 화면 아래에 늘 보이는 버튼(자주 쓰는 시스템, 앱 버튼)
    public var pinned: [DeckButton]
    public static let maxPinned = 8
    /// 위쪽 맥 상태 표시줄 설정(선택). 맥 에이전트나 Claude Code에서 바꿀 때 사용합니다.
    public var statusDisplay: StatusDisplayConfig?
    /// 시스템 주의 단계일 때 원인 앱 표시 설정(선택, 없으면 기본값). 맥 에이전트가 읽고 Claude Code(MCP)에서 바꿉니다.
    public var culpritApps: CulpritAppsConfig?
    /// 아이패드 화면 설정(선택, 1.0.16부터). 테마, 버튼 모양과 크기 등. 없거나 빈 항목은 아이패드 기기 값을 씁니다(IPadSettings 참고).
    public var ipadSettings: IPadSettings?

    public init(schemaVersion: Int = DeckConfig.currentSchemaVersion,
                version: Int = 1,
                profiles: [Profile],
                defaultProfileId: UUID,
                autoSwitch: Bool = true,
                pinned: [DeckButton] = [],
                statusDisplay: StatusDisplayConfig? = nil,
                culpritApps: CulpritAppsConfig? = nil,
                ipadSettings: IPadSettings? = nil) {
        self.schemaVersion = schemaVersion
        self.version = version
        self.profiles = profiles
        self.defaultProfileId = defaultProfileId
        self.autoSwitch = autoSwitch
        self.pinned = pinned
        self.statusDisplay = statusDisplay
        self.culpritApps = culpritApps
        self.ipadSettings = ipadSettings
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, version, profiles, defaultProfileId, autoSwitch, pinned, statusDisplay, culpritApps, ipadSettings
    }

    /// 고정 버튼이나 상태 표시 설정이 없던 예전 설정 파일도 읽습니다.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        version = try c.decode(Int.self, forKey: .version)
        profiles = try c.decode([Profile].self, forKey: .profiles)
        defaultProfileId = try c.decode(UUID.self, forKey: .defaultProfileId)
        autoSwitch = try c.decodeIfPresent(Bool.self, forKey: .autoSwitch) ?? true
        pinned = try c.decodeIfPresent([DeckButton].self, forKey: .pinned) ?? []
        statusDisplay = try c.decodeIfPresent(StatusDisplayConfig.self, forKey: .statusDisplay)
        culpritApps = try? c.decodeIfPresent(CulpritAppsConfig.self, forKey: .culpritApps)
        ipadSettings = try? c.decodeIfPresent(IPadSettings.self, forKey: .ipadSettings)
    }

    /// 맥 에이전트와 Claude Code가 관리하는 값(아이패드 예전 버전이 모르는 값). 아이패드 저장 요청에 빠져 있으면 기존 값을 유지합니다.
    /// 새 아이패드도 이 값을 지우지는 않습니다(nil로 보내는 일이 없음).
    public func keepingAgentManaged(from stored: DeckConfig) -> DeckConfig {
        var result = self
        if result.statusDisplay == nil { result.statusDisplay = stored.statusDisplay }
        if result.culpritApps == nil { result.culpritApps = stored.culpritApps }
        if result.ipadSettings == nil {
            result.ipadSettings = stored.ipadSettings
        } else if let storedSettings = stored.ipadSettings {
            // 1.0.16 아이패드는 그 뒤에 추가한 항목(고정 버튼 크기 등)을 빼고 보냅니다. 빠진 항목은 기존 값을 유지합니다.
            for key in IPadSettingKey.addedAfterSharedLaunch where !(result.ipadSettings?.has(key) ?? false) && storedSettings.has(key) {
                result.ipadSettings?.copy(key, from: storedSettings)
            }
        }
        return result
    }

    public var defaultProfile: Profile? {
        profiles.first { $0.id == defaultProfileId } ?? profiles.first
    }

    /// 앞에 있는 앱의 번들 식별자에 맞는 프로필. 없으면 기본 프로필.
    public func profile(forFrontApp bundleId: String?) -> Profile? {
        guard autoSwitch, let bundleId else { return defaultProfile }
        return profiles.first { $0.bundleIds.contains(bundleId) } ?? defaultProfile
    }

    /// 설정 안에서 쓰는 모든 이미지 해시. 저장 전 이미지 존재 여부 검사에 씁니다.
    public var referencedImageHashes: Set<String> {
        var result = Set<String>()
        func visit(_ items: [DeckItem]) {
            for item in items {
                switch item {
                case .button(let b):
                    if case .image(let sha) = b.icon { result.insert(sha) }
                case .folder(let f):
                    if case .image(let sha) = f.icon { result.insert(sha) }
                    visit(f.items)
                case .spacer:
                    break
                }
            }
        }
        for profile in profiles { for page in profile.pages { visit(page.items) } }
        visit(pinned.map { .button($0) })
        return result
    }
}

public struct Profile: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    /// 이 앱들이 앞에 오면 자동 전환합니다.
    public var bundleIds: [String]
    public var pages: [Page]

    public init(id: UUID = UUID(), name: String, bundleIds: [String] = [], pages: [Page]) {
        self.id = id
        self.name = name
        self.bundleIds = bundleIds
        self.pages = pages
    }
}

public struct Page: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var symbol: String
    public var layout: GridLayout
    /// 순서 목록. 창 크기에 맞춰 왼쪽 위부터 순서대로 배치합니다.
    public var items: [DeckItem]

    public init(id: UUID = UUID(), name: String, symbol: String = "square.grid.3x3",
                layout: GridLayout = .auto, items: [DeckItem]) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.layout = layout
        self.items = items
    }
}

public enum GridLayout: Codable, Equatable, Sendable {
    case auto
    case fixed(columns: Int, rows: Int)
}

/// 위쪽 맥 상태 표시줄 크기
public enum StatusDisplaySize: String, CaseIterable, Codable, Identifiable, Sendable {
    case small, large
    public var id: String { rawValue }
    public var title: String { self == .small ? "작은 아이콘" : "큰 아이콘" }
}

/// 위쪽 맥 상태 표시줄에 보일 수 있는 항목
public enum StatusItemKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case cpu, memory, disk, battery, uptime, load, netIn, netOut
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .cpu: "CPU"
        case .memory: "메모리"
        case .disk: "디스크"
        case .battery: "배터리"
        case .uptime: "켜진 시간"
        case .load: "부하"
        case .netIn: "받기"
        case .netOut: "보내기"
        }
    }

    public static let defaultEntries: [StatusItemEntry] = [
        .init(item: .cpu, on: true), .init(item: .memory, on: true), .init(item: .disk, on: true),
        .init(item: .battery, on: true), .init(item: .uptime, on: true), .init(item: .netIn, on: true),
        .init(item: .netOut, on: true), .init(item: .load, on: true),
    ]

    public static func parse(_ raw: String) -> StatusItemKind? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let exact = StatusItemKind(rawValue: trimmed) { return exact }
        switch trimmed.lowercased() {
        case "cpu", "씨피유", "프로세서": return .cpu
        case "memory", "mem", "ram", "메모리", "램": return .memory
        case "disk", "storage", "ssd", "디스크", "하드디스크", "저장공간", "용량": return .disk
        case "battery", "배터리", "전원": return .battery
        case "uptime", "켜진 시간", "가동 시간", "업타임": return .uptime
        case "load", "loadavg", "부하", "로드": return .load
        case "netin", "net_in", "download", "rx", "받기", "다운로드": return .netIn
        case "netout", "net_out", "upload", "tx", "보내기", "업로드": return .netOut
        default: return nil
        }
    }
}

public struct StatusItemEntry: Codable, Equatable, Identifiable, Sendable {
    public var item: StatusItemKind
    public var on: Bool
    public var id: String { item.rawValue }

    public init(item: StatusItemKind, on: Bool) {
        self.item = item
        self.on = on
    }

    /// 저장된 목록에 없는 새 항목은 꺼진 채로 뒤에 붙입니다.
    public static func normalized(_ saved: [StatusItemEntry]) -> [StatusItemEntry] {
        var seen = Set<StatusItemKind>()
        var result = saved.filter { seen.insert($0.item).inserted }
        for item in StatusItemKind.allCases where !seen.contains(item) {
            result.append(.init(item: item, on: false))
        }
        return result
    }
}

/// 맥 상태 표시줄 구성(아이패드와 맥 에이전트 사이에서 동기화할 때 사용)
public struct StatusDisplayConfig: Codable, Equatable, Sendable {
    public var revision: Int
    public var size: StatusDisplaySize
    public var items: [StatusItemEntry]

    public init(revision: Int = 1,
                size: StatusDisplaySize = .large,
                items: [StatusItemEntry] = StatusItemKind.defaultEntries) {
        self.revision = revision
        self.size = size
        self.items = StatusItemEntry.normalized(items)
    }
}
