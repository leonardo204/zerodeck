import SwiftUI
import ZeroDeckKit

/// 버튼 모양(설정에서 고름)
enum ButtonLook: String, CaseIterable, Identifiable {
    /// 앱 아이콘과 기호가 버튼 전체를 채우고, 이름은 아래에 작게 표시
    case iconFill
    /// Apple HIG 방식: 차분한 바탕 위에 시스템 색 기호(계층 렌더링)와 옅은 색 원
    case refined
    /// 버튼 전체를 색으로 채움
    case filled
    var id: String { rawValue }
    var title: String {
        switch self {
        case .iconFill: "아이콘 가득"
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
    /// 고정 버튼처럼 기호만 보여 줄 때 끕니다(이름은 VoiceOver에서만 읽습니다).
    var showsTitle = true

    private var shownTitle: String { showsTitle ? title : "" }
    private var tint: Color { Color(rgb: Palette.color(at: style.colorIndex)) }
    private var radius: Double { side * 0.24 }

    var body: some View {
        if fillsIcon {
            fullBody
        } else {
            standardBody
        }
    }

    // MARK: 아이콘 가득

    private var fillsIcon: Bool {
        if state.buttonLook != .iconFill { return false }
        if case .none = icon { return false }
        return true
    }

    /// 맥 앱 아이콘 버튼은 아이콘만으로 앱을 알 수 있어 이름을 표시하지 않습니다.
    private var isAppIcon: Bool {
        if case .appIcon = icon, fillImage != nil { return true }
        return false
    }

    /// 사진과 맥 앱 아이콘은 그림 자체로 버튼을 채웁니다(그림이 아직 없으면 색 칸으로 표시).
    private var fillImage: UIImage? {
        switch icon {
        case .appIcon(let id): state.appIconImage(id)
        case .image(let sha): state.image(sha256: sha)
        default: nil
        }
    }

    private var fullBody: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let image = fillImage
        return ZStack(alignment: .bottom) {
            if let image {
                Image(uiImage: image).resizable().interpolation(.high).scaledToFill()
                    .frame(width: side, height: side)
                    .background(deck.isLight ? Color.white : Color(rgb: 0x1C1C21))
            } else {
                // 기호 버튼: 단축어 앱처럼 시스템 색 칸 위에 흰 기호를 크게 올립니다.
                shape.fill(LinearGradient(colors: [tint.opacity(0.95), tint.opacity(0.72)],
                                          startPoint: .top, endPoint: .bottom))
                    .overlay(shape.fill(Color.black.opacity(deck.isLight ? 0 : 0.12)))
                IconView(icon: icon, size: side * (compact ? 0.5 : 0.46))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.bottom, shownTitle.isEmpty ? 0 : side * 0.14)
            }
            if !shownTitle.isEmpty, !isAppIcon {
                Text(shownTitle)
                    .font(.system(size: max(12, side * (compact ? 0.15 : 0.1)), weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .shadow(color: .black.opacity(0.5), radius: 1.5, y: 0.5)
                    .padding(.horizontal, side * 0.07)
                    .padding(.top, side * 0.1)
                    .padding(.bottom, side * 0.06)
                    .frame(maxWidth: .infinity)
                    .background(image == nil ? nil : LinearGradient(colors: [.clear, .black.opacity(0.62)],
                                                                     startPoint: .top, endPoint: .bottom))
            }
            if let badge, !compact {
                Text(badge)
                    .font(.system(size: max(12, side * 0.085), weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.black.opacity(0.32), in: Capsule())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(side * 0.07)
            }
            if isFolder {
                Image(systemName: "chevron.right.circle.fill")
                    .font(.system(size: side * 0.12))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(side * 0.07)
            }
        }
        .frame(width: side, height: side)
        .clipShape(shape)
        // 앱 아이콘 버튼은 이름을 화면에 쓰지 않지만 VoiceOver는 이름을 읽습니다.
        .accessibilityLabel(title)
        .overlay(shape.strokeBorder(failed ? Color.red : (lit ? deck.accent : Color.white.opacity(deck.isLight ? 0 : 0.08)),
                                    lineWidth: failed ? 3 : (lit ? 3 : 1)))
    }

    // MARK: 기존 모양

    private var standardBody: some View {
        ZStack {
            background
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(borderColor, lineWidth: failed ? 3 : (lit ? 2 : 1))
            VStack(spacing: side * 0.07) {
                iconView
                if !shownTitle.isEmpty {
                    Text(shownTitle)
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
