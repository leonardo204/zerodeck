import SwiftUI
import ZeroDeckKit

extension Color {
    init(rgb: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((rgb >> 16) & 0xFF) / 255,
                  green: Double((rgb >> 8) & 0xFF) / 255,
                  blue: Double(rgb & 0xFF) / 255,
                  opacity: opacity)
    }

    /// 편집 화면, 설정 화면처럼 테마와 관계없는 곳의 강조색
    static let deckLit = Color(rgb: Palette.litAccent)
}

/// 설정에서 고르는 화면 테마. 고른 값은 UserDefaults("theme")에 저장합니다.
enum DeckTheme: String, CaseIterable, Identifiable {
    case system, light, dark, lowPower, violet, teal, midnight

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "시스템 설정 따름"
        case .light: "밝은 화면"
        case .dark: "어두운 화면"
        case .lowPower: "저전력"
        case .violet: "보라"
        case .teal: "청록"
        case .midnight: "남색"
        }
    }

    var symbol: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max"
        case .dark: "moon"
        case .lowPower: "battery.25percent"
        case .violet, .teal, .midnight: "paintpalette"
        }
    }

    var detail: String? {
        switch self {
        case .system: "아이패드의 밝은 화면, 어두운 화면 설정을 따릅니다."
        case .lowPower: "검은 바탕을 쓰고 빛 번짐, 그림자, 움직임 효과를 끕니다. 맥 상태는 10초마다 받습니다."
        default: nil
        }
    }

    /// nil이면 아이패드 설정을 따릅니다.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        default: .dark
        }
    }

    /// 맥 상태(CPU, 메모리, 네트워크) 측정 간격(초)
    var systemIntervalSec: Int { self == .lowPower ? 10 : SubscribePayload.defaultSystemIntervalSec }

    func style(for scheme: ColorScheme) -> DeckStyle {
        switch self {
        case .system: scheme == .light ? DeckTheme.light.style(for: .light) : DeckTheme.dark.style(for: .dark)
        case .light:
            DeckStyle(background: [Color(rgb: 0xF2F3F7)], panel: Color(rgb: 0xFFFFFF), accent: Color(rgb: 0x0E9E8C),
                      hairline: .black.opacity(0.10), isLight: true)
        case .dark:
            DeckStyle(background: [Color(rgb: Palette.appBackground)], panel: Color(rgb: 0x171922),
                      accent: Color(rgb: Palette.litAccent), hairline: .white.opacity(0.10))
        case .lowPower:
            DeckStyle(background: [.black], panel: Color(rgb: 0x0A0A0C), accent: Color(rgb: 0x14B8A6),
                      hairline: .white.opacity(0.08), reduceEffects: true)
        case .violet:
            // 앱 아이콘 시안 B의 배경(남색에서 보라)
            DeckStyle(background: [Color(rgb: 0x1B1F4B), Color(rgb: 0x3B2E9A)], panel: Color(rgb: 0x15183D),
                      accent: Color(rgb: Palette.litAccent), hairline: .white.opacity(0.12))
        case .teal:
            DeckStyle(background: [Color(rgb: 0x04201E), Color(rgb: 0x0B3B37)], panel: Color(rgb: 0x0A2A27),
                      accent: Color(rgb: 0x5BF5DA), hairline: .white.opacity(0.10))
        case .midnight:
            DeckStyle(background: [Color(rgb: 0x0B0D1F), Color(rgb: 0x15183D)], panel: Color(rgb: 0x111432),
                      accent: Color(rgb: 0x8C7BFF), hairline: .white.opacity(0.10))
        }
    }
}

/// 화면에 실제로 쓰는 색과 효과
struct DeckStyle {
    /// 바탕(색이 둘 이상이면 위에서 아래로 그라데이션)
    var background: [Color]
    var panel: Color
    /// 켜진 버튼, 선택 표시
    var accent: Color
    /// 버튼 테두리, 구분선
    var hairline: Color
    var isLight = false
    /// 저전력: 그림자, 빛 번짐, 움직임 효과를 끕니다.
    var reduceEffects = false

    @ViewBuilder var backgroundView: some View {
        if background.count > 1 {
            LinearGradient(colors: background, startPoint: .topLeading, endPoint: .bottomTrailing)
        } else {
            background.first ?? .black
        }
    }

    static let standard = DeckTheme.dark.style(for: .dark)
}

private struct DeckStyleKey: EnvironmentKey {
    static let defaultValue = DeckStyle.standard
}

extension EnvironmentValues {
    var deckStyle: DeckStyle {
        get { self[DeckStyleKey.self] }
        set { self[DeckStyleKey.self] = newValue }
    }
}

/// 아래쪽 재생 정보 표시줄
enum NowPlayingVisibility: String, CaseIterable, Identifiable {
    case always, whenPlaying, hidden
    var id: String { rawValue }
    var title: String {
        switch self {
        case .always: "항상 표시"
        case .whenPlaying: "곡 정보가 있을 때만"
        case .hidden: "숨기기"
        }
    }
}
