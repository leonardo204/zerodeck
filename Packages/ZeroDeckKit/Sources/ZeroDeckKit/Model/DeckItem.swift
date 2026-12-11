import Foundation

public enum DeckItem: Codable, Equatable, Identifiable, Sendable {
    case button(DeckButton)
    case folder(Folder)
    case spacer(id: UUID)

    public var id: UUID {
        switch self {
        case .button(let b): b.id
        case .folder(let f): f.id
        case .spacer(let id): id
        }
    }

    public var isSpacer: Bool {
        if case .spacer = self { return true }
        return false
    }

    public static func newSpacer() -> DeckItem { .spacer(id: UUID()) }
}

public struct DeckButton: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var icon: Icon
    public var style: ButtonStyle
    public var action: Action
    public var stateBinding: StateBinding?
    /// 실시간 표시(1.0.17부터, 선택). 예전 앱은 이 필드를 모르고 무시합니다. 없으면 JSON에 쓰지 않습니다.
    public var live: LiveSource?

    public init(id: UUID = UUID(), title: String, icon: Icon = .none,
                style: ButtonStyle = ButtonStyle(), action: Action,
                stateBinding: StateBinding? = nil, live: LiveSource? = nil) {
        self.id = id
        self.title = title
        self.icon = icon
        self.style = style
        self.action = action
        self.stateBinding = stateBinding
        self.live = live
    }

    private enum CodingKeys: String, CodingKey { case id, title, icon, style, action, stateBinding, live }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        icon = try c.decode(Icon.self, forKey: .icon)
        style = try c.decode(ButtonStyle.self, forKey: .style)
        action = try c.decode(Action.self, forKey: .action)
        stateBinding = try c.decodeIfPresent(StateBinding.self, forKey: .stateBinding)
        // 나중 버전이 만든 모르는 실시간 표시 종류는 버튼 전체를 버리지 않고 실시간 표시만 비웁니다.
        live = try? c.decodeIfPresent(LiveSource.self, forKey: .live)
    }
}

/// 폴더는 1단계까지만 허용합니다. 폴더 안의 폴더는 검증에서 거절합니다.
public struct Folder: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var icon: Icon
    public var style: ButtonStyle
    public var items: [DeckItem]

    public init(id: UUID = UUID(), title: String, icon: Icon = .symbol("folder.fill"),
                style: ButtonStyle = ButtonStyle(), items: [DeckItem]) {
        self.id = id
        self.title = title
        self.icon = icon
        self.style = style
        self.items = items
    }
}

public enum Icon: Codable, Equatable, Sendable {
    case none
    /// SF Symbols 이름
    case symbol(String)
    /// 맥 앱 아이콘(맥 에이전트가 PNG로 만들어 보냄)
    case appIcon(bundleId: String)
    /// 사용자 이미지(SHA-256 해시, 소문자 16진수)
    case image(sha256: String)
}

public struct ButtonStyle: Codable, Equatable, Sendable {
    /// `Palette.colors` 번호
    public var colorIndex: Int

    public init(colorIndex: Int = 0) {
        self.colorIndex = colorIndex
    }
}

public enum StateBinding: Codable, Equatable, Sendable {
    case muted
    case playing
    case appRunning(bundleId: String)
}

/// 버튼 배경색 팔레트 12종(어두운 배경 기준)
public enum Palette {
    public static let colors: [UInt32] = [
        // Apple HIG 시스템 색(어두운 화면 값). 버튼에서는 기호 색과 옅은 바탕으로 씁니다.
        0x98989F, // 회색
        0x5E5CE6, // 남색(indigo)
        0x0A84FF, // 파랑
        0x40C8E0, // 청록(cyan)
        0x30D158, // 초록
        0xFFD60A, // 노랑
        0xFF9F0A, // 주황
        0xFF453A, // 빨강
        0xFF375F, // 분홍
        0xBF5AF2, // 보라
        0xAC8E68, // 갈색
        0x636366  // 흑연
    ]
    public static let names = ["회색", "남색", "파랑", "청록", "초록", "노랑",
                               "주황", "빨강", "분홍", "보라", "갈색", "흑연"]
    public static let litAccent: UInt32 = 0x2EE6C5
    public static let appBackground: UInt32 = 0x0E0F14

    public static func color(at index: Int) -> UInt32 {
        colors[((index % colors.count) + colors.count) % colors.count]
    }

    /// 상대 밝기(0~1). 글자색을 흰색/검정 중에서 고를 때 씁니다.
    public static func luminance(_ rgb: UInt32) -> Double {
        func channel(_ v: UInt32) -> Double {
            let c = Double(v) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let r = channel((rgb >> 16) & 0xFF), g = channel((rgb >> 8) & 0xFF), b = channel(rgb & 0xFF)
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    /// 흰 글자와 검정 글자 중 명암비(WCAG 기준)가 더 높은 쪽을 고릅니다.
    public static func prefersDarkText(on rgb: UInt32) -> Bool {
        let l = luminance(rgb)
        return (l + 0.05) / 0.05 > 1.05 / (l + 0.05)
    }
}
