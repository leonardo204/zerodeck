import SwiftUI
import ZeroDeckKit

/// 버튼 모양(설정에서 고름)
enum ButtonLook: String, CaseIterable, Identifiable {
    /// Apple HIG 방식: 차분한 바탕 위에 시스템 색 기호(계층 렌더링)와 옅은 색 원
    case refined
    /// 버튼 전체를 색으로 채움
    case filled
    var id: String { rawValue }
    var title: String {
        switch self {
        case .refined: "세련된 기본"
        case .filled: "색 채움"
        }
    }
}

/// 버튼 겉모습. 격자 버튼과 고정 버튼이 함께 씁니다.
struct KeyFace: View {
    @Environment(AppState.self) private var state
    @Environment(\.deckStyle) private var deck
    let title: String
    let icon: Icon
    let style: ZeroDeckKit.ButtonStyle
    let lit: Bool
    var badge: String?
    var isFolder = false
    var failed = false
    let side: Double
    /// 고정 버튼처럼 작은 칸에서는 이름을 한 줄로 줄입니다.
    var compact = false

    private var tint: Color { Color(rgb: Palette.color(at: style.colorIndex)) }
    private var radius: Double { side * 0.24 }

    var body: some View {
        ZStack {
            background
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(borderColor, lineWidth: failed ? 3 : (lit ? 2 : 1))
            VStack(spacing: side * 0.07) {
                iconView
                if !title.isEmpty {
                    Text(title)
                        .font(.system(size: max(12, side * (compact ? 0.13 : 0.115)), weight: .semibold, design: .rounded))
                        .foregroundStyle(textColor)
                        .lineLimit(compact ? 1 : 2)
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, side * 0.07)
                }
            }
            if let badge, !compact {
                Text(badge)
                    .font(.system(size: max(12, side * 0.085), weight: .medium, design: .rounded))
                    .foregroundStyle(textColor.opacity(0.55))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(side * 0.08)
            }
            if isFolder {
                Image(systemName: "chevron.right.circle.fill")
                    .font(.system(size: side * 0.12))
                    .foregroundStyle(textColor.opacity(0.5))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(side * 0.07)
            }
        }
        .frame(width: side, height: side)
    }

    private var isRefined: Bool { state.buttonLook == .refined }

    @ViewBuilder private var background: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if isRefined {
            if deck.isLight {
                shape.fill(LinearGradient(colors: [.white, Color(rgb: 0xF2F2F7)], startPoint: .top, endPoint: .bottom))
                    .overlay(lit ? shape.fill(tint.opacity(0.18)) : nil)
            } else {
                shape.fill(LinearGradient(colors: [Color(rgb: 0x2A2A30), Color(rgb: 0x1C1C21)],
                                          startPoint: .top, endPoint: .bottom))
                    .overlay(lit ? shape.fill(tint.opacity(0.28)) : nil)
                    .overlay(alignment: .top) {
                        // 위쪽 가장자리의 옅은 빛(유리 질감)
                        shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.16), .clear],
                                                          startPoint: .top, endPoint: .center), lineWidth: 1)
                    }
            }
        } else {
            shape.fill(LinearGradient(colors: [tint, tint.opacity(0.8)], startPoint: .top, endPoint: .bottom))
        }
    }

    private var borderColor: Color {
        if failed { return .red }
        if lit { return deck.accent }
        return isRefined ? (deck.isLight ? .black.opacity(0.08) : .white.opacity(0.06)) : deck.hairline
    }

    private var textColor: Color {
        if isRefined { return deck.isLight ? Color(rgb: 0x1C1C1E) : .white.opacity(0.92) }
        return Palette.prefersDarkText(on: Palette.color(at: style.colorIndex)) ? .black : .white
    }

    @ViewBuilder private var iconView: some View {
        let size = side * (compact ? 0.4 : 0.36)
        if isRefined, case .symbol = icon {
            // HIG: 시스템 색 하나로 계층 렌더링하고, 같은 색의 옅은 원 위에 올립니다.
            ZStack {
                Circle().fill(tint.opacity(deck.isLight ? 0.16 : 0.22))
                IconView(icon: icon, size: size * 0.78)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(tint)
            }
            .frame(width: size * 1.25, height: size * 1.25)
        } else if isRefined, case .none = icon {
            EmptyView()
        } else {
            IconView(icon: icon, size: size).foregroundStyle(textColor)
        }
    }
}
