import SwiftUI
import ZeroDeckKit

/// 실제 영역 크기로 격자를 계산합니다. 회전, 분할 화면에서도 다시 계산합니다.
struct PageGridView: View {
    @Environment(AppState.self) private var state
    @State private var screenIndex = 0

    var body: some View {
        GeometryReader { geo in
            let layout = state.openFolder == nil ? (state.selectedPage?.layout ?? .auto) : .auto
            let options = GridCalculator.Options(preferredSide: state.preferredButtonSide)
            let dotsHeight: Double = 20
            let metrics = GridCalculator.compute(width: geo.size.width,
                                                 height: geo.size.height - dotsHeight,
                                                 layout: layout, options: options)
            let items = state.visibleItems
            let slots: [DeckItem?] = state.isEditing
                ? DeckEditing.slots(items: items, slotsPerScreen: metrics.slotsPerScreen)
                : items.map { Optional($0) }
            let screens = max(1, Int((Double(slots.count) / Double(metrics.slotsPerScreen)).rounded(.up)))

            VStack(spacing: 0) {
                TabView(selection: $screenIndex) {
                    ForEach(0..<screens, id: \.self) { screen in
                        ScreenGrid(slots: Array(slots.dropFirst(screen * metrics.slotsPerScreen)
                                                    .prefix(metrics.slotsPerScreen)),
                                   metrics: metrics)
                            .tag(screen)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                PageDots(count: screens, index: screenIndex)
                    .frame(height: dotsHeight)
            }
            .overlay(alignment: .bottom) {
                if metrics.fellBackToAuto {
                    Text("버튼이 너무 작아 자동 배치로 표시합니다")
                        .font(.caption).foregroundStyle(.secondary)
                        .padding(.bottom, dotsHeight)
                }
            }
            .onChange(of: screens) { _, newValue in
                if screenIndex >= newValue { screenIndex = newValue - 1 }
            }
        }
    }
}

struct ScreenGrid: View {
    let slots: [DeckItem?]
    let metrics: GridMetrics

    var body: some View {
        let columns = Array(repeating: GridItem(.fixed(metrics.side), spacing: metrics.gap),
                            count: metrics.columns)
        LazyVGrid(columns: columns, spacing: metrics.gap) {
            ForEach(Array(slots.enumerated()), id: \.offset) { _, slot in
                if let item = slot {
                    DeckCell(item: item, side: metrics.side)
                } else {
                    AddSlot(side: metrics.side)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }
}

struct PageDots: View {
    let count: Int
    let index: Int

    var body: some View {
        HStack(spacing: 6) {
            if count > 1 {
                ForEach(0..<count, id: \.self) { i in
                    Circle()
                        .fill(i == index ? Color.deckLit : Color.white.opacity(0.25))
                        .frame(width: 6, height: 6)
                }
            }
        }
    }
}
