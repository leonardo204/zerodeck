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

    public init(schemaVersion: Int = DeckConfig.currentSchemaVersion,
                version: Int = 1,
                profiles: [Profile],
                defaultProfileId: UUID,
                autoSwitch: Bool = true,
                pinned: [DeckButton] = []) {
        self.schemaVersion = schemaVersion
        self.version = version
        self.profiles = profiles
        self.defaultProfileId = defaultProfileId
        self.autoSwitch = autoSwitch
        self.pinned = pinned
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, version, profiles, defaultProfileId, autoSwitch, pinned
    }

    /// 고정 버튼이 없던 예전 설정 파일도 읽습니다.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        version = try c.decode(Int.self, forKey: .version)
        profiles = try c.decode([Profile].self, forKey: .profiles)
        defaultProfileId = try c.decode(UUID.self, forKey: .defaultProfileId)
        autoSwitch = try c.decodeIfPresent(Bool.self, forKey: .autoSwitch) ?? true
        pinned = try c.decodeIfPresent([DeckButton].self, forKey: .pinned) ?? []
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
