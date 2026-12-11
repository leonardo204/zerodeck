import SwiftUI
import ZeroDeckKit

/// 화면 아래 고정 버튼 막대: 프로필, 페이지와 관계없이 늘 보이는 자주 쓰는 버튼(기호만 표시)
struct PinnedBar: View {
    @Environment(AppState.self) private var state
    @Environment(\.deckStyle) private var deck
    @AppStorage("pinnedHintShown") private var hintShown = false
    let compact: Bool

    private let spacing: Double = 10
    private let inset: Double = 12

    var body: some View {
        // 크기 설정(1.0.17부터)이 있으면 그 값을, 없으면 자동(작은 화면 60, 큰 화면 72)을 최대 크기로 씁니다.
        let maxSide: Double = state.pinnedButtonSide.map(IPadSettingsCatalog.clampPinnedButtonSide)
            ?? (compact ? IPadSettingsCatalog.pinnedButtonSideAutoCompact : IPadSettingsCatalog.pinnedButtonSideAutoRegular)
        let count = max(1, state.config.pinned.count)
        GeometryReader { geo in
            // 막대 안쪽 여백과 바깥 여백을 뺀 폭을 개수로 나눠 한 변을 정합니다. 모든 버튼 크기가 같습니다.
            let available = geo.size.width - 32 - inset * 2 - spacing * Double(count - 1)
            let side = max(24, min(maxSide, (available / Double(count)).rounded(.down)))
            VStack(alignment: .leading, spacing: 4) {
                if !hintShown {
                    Text("버튼을 길게 눌러 고정 버튼을 바꿀 수 있습니다")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                        .onTapGesture { hintShown = true }
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        Image(systemName: "pin.fill")
                        Text("고정")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("고정 버튼 막대")
                    HStack(spacing: spacing) {
                        ForEach(state.config.pinned) { button in
                            KeyFace(title: button.title, icon: button.icon, style: button.style,
                                    lit: state.isLit(button), side: side, compact: true,
                                    showsTitle: false)
                                .opacity(state.isConnected ? 1 : 0.55)
                                .onTapGesture {
                                    hintShown = true
                                    state.tap(.button(button), fromPinned: true)
                                }
                                .contextMenu {
                                    Button("고정 해제", systemImage: "pin.slash") { state.unpin(button) }
                                }
                                .accessibilityElement(children: .combine)
                                .accessibilityLabel(button.title)
                                .accessibilityAddTraits(.isButton)
                        }
                    }
                    .padding(inset)
                    .background(deck.panel, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(deck.hairline, lineWidth: 1))
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 16)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
        }
        .frame(height: barHeight(maxSide))
    }

    /// 안내 문구 줄(처음 한 번), "고정" 라벨 줄, 버튼 줄 높이를 더합니다.
    private func barHeight(_ maxSide: Double) -> Double {
        let side = maxSide
        return side + inset * 2 + 22 + (hintShown ? 0 : 18) + 8
    }
}
