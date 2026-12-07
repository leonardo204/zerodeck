import SwiftUI
import ZeroDeckKit

/// 화면 아래 고정 버튼 줄: 프로필, 페이지와 관계없이 늘 보이는 자주 쓰는 버튼
struct PinnedBar: View {
    @Environment(AppState.self) private var state
    @Environment(\.deckStyle) private var deck
    let compact: Bool

    var body: some View {
        let side: Double = compact ? 60 : 72
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                Image(systemName: "pin.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("고정 버튼")
                ForEach(state.config.pinned) { button in
                    KeyFace(title: button.title, icon: button.icon, style: button.style,
                            lit: state.isLit(button.stateBinding), side: side, compact: true)
                        .opacity(state.isConnected ? 1 : 0.55)
                        .onTapGesture { state.tap(.button(button), fromPinned: true) }
                        .contextMenu {
                            Button("고정 해제", systemImage: "pin.slash") { state.unpin(button) }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isButton)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .background(deck.panel.opacity(0.6))
    }
}
