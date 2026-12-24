import SwiftUI
import ZeroDeckKit

/// 실제 영역 크기로 격자를 계산합니다. 회전, 분할 화면에서도 다시 계산합니다.
struct PageGridView: View {
    @Environment(AppState.self) private var state
    @State private var screenIndex = 0

    var body: some View {
        GeometryReader { geo in
            let layout = (state.openFolder == nil && !state.showingCurrent) ? (state.selectedPage?.layout ?? .auto) : .auto
            // 기본 묶음은 한 화면에 모두 보여 줍니다. 버튼 크기는 최소 크기까지 줄일 수 있습니다.
            // 2페이지 이상은 사용자가 프로필을 만들어 버튼을 늘렸을 때만 생깁니다.
            let builtIn = state.showingBuiltInSet
            let options: GridCalculator.Options = {
                var o = GridCalculator.Options(preferredSide: state.preferredButtonSide)
                if builtIn { o.preferredSide = min(o.preferredSide, o.minSide) }
                return o
            }()
            let dotsHeight: Double = 20
            // 고정 버튼 줄에 같은 동작이 있으면 편집 중이 아닐 때 격자에서 숨깁니다.
            let filtered: [DeckItem] = {
                let all = state.visibleItems
                guard state.showPinnedBar, !state.isEditing, !state.config.pinned.isEmpty else { return all }
                let pinnedActions = state.config.pinned.map(\.action)
                return all.filter { item in
                    if case .button(let b) = item { return !pinnedActions.contains(b.action) }
                    return true
                }
            }()
            // 최소 크기로도 한 화면에 다 들어가지 않으면(아주 작은 창) 뒤쪽의 자주 쓰는 앱 바로가기부터 줄입니다.
            let base: [DeckItem] = {
                guard builtIn else { return filtered }
                let probe = GridCalculator.compute(width: geo.size.width, height: geo.size.height - dotsHeight,
                                                   layout: .auto, itemCount: filtered.count, options: options)
                return Array(filtered.prefix(probe.slotsPerScreen))
            }()
            // 버튼이 적으면 화면을 크게 채우고, 많아지면 설정 크기까지 줄인 뒤 여러 화면으로 나눕니다.
            // 편집 중에는 "+" 칸 자리를 두기 위해 설정 크기 격자를 씁니다.
            let first = GridCalculator.compute(width: geo.size.width,
                                               height: geo.size.height - dotsHeight,
                                               layout: layout,
                                               itemCount: state.isEditing ? nil : base.count,
                                               options: options)
            // "현재 앱" 탭과 앱 바로가기 페이지는 빈칸이 남지 않게 자주 쓰는 앱으로 채웁니다(화면에만 보이고 저장하지 않음).
            let items = state.fillsEmptySlots(base)
                ? Personalizer.fill(base, to: first.screenCount(itemCount: base.count) * first.slotsPerScreen,
                                    candidates: state.fillCandidates)
                : base
            let metrics = items.count == base.count ? first
                : GridCalculator.compute(width: geo.size.width, height: geo.size.height - dotsHeight,
                                         layout: layout, itemCount: items.count, options: options)
            let slots: [DeckItem?] = state.isEditing
                ? DeckEditing.slots(items: items, slotsPerScreen: metrics.slotsPerScreen)
                : items.map { Optional($0) }
            let screens = max(1, Int((Double(slots.count) / Double(metrics.slotsPerScreen)).rounded(.up)))

            VStack(spacing: 0) {
                TabView(selection: $screenIndex) {
                    ForEach(0..<screens, id: \.self) { screen in
                        ScreenGrid(slots: Array(slots.dropFirst(screen * metrics.slotsPerScreen)
                                                    .prefix(metrics.slotsPerScreen)),
                                   baseIndex: screen * metrics.slotsPerScreen,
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
    @Environment(AppState.self) private var state
    let slots: [DeckItem?]
    let baseIndex: Int
    let metrics: GridMetrics

    var body: some View {
        DeckGridLayout(columns: metrics.columns, side: metrics.side, gap: metrics.gap) {
            ForEach(Array(slots.enumerated()), id: \.offset) { offset, slot in
                let index = baseIndex + offset
                Group {
                    if let item = slot {
                        if item.isSpacer && state.isEditing {
                            AddSlot(side: metrics.side) { addItem(at: index) }
                        } else {
                            if state.isEditing {
                                // 끌어다 놓기는 편집 상태에서만 켭니다(일반 누르기, 길게 누르기와 겹치지 않게).
                                DeckCell(item: item, side: metrics.side)
                                    .draggable(item.id.uuidString)
                            } else {
                                DeckCell(item: item, side: metrics.side)
                            }
                        }
                    } else {
                        AddSlot(side: metrics.side) { addItem(at: index) }
                    }
                }
                .dropDestination(for: String.self) { ids, _ in
                    guard state.isEditing, let raw = ids.first, let id = UUID(uuidString: raw),
                          let container = state.currentContainer else { return false }
                    state.edit { $0.moveItem(id: id, toSlot: index, in: container) }
                    return true
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }
}

/// 같은 크기의 칸을 왼쪽 위부터 채우는 격자.
/// LazyVGrid는 오른쪽 알림 화면을 여닫아 열 수와 버튼 수가 함께 바뀌면 일부 버튼이 이동 중인 위치에 멈춰 겹치므로 쓰지 않습니다.
/// 한 화면의 버튼 수가 적어 한꺼번에 배치해도 부담이 없습니다.
struct DeckGridLayout: Layout {
    var columns: Int
    var side: Double
    var gap: Double

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let cols = max(1, columns)
        let rows = (subviews.count + cols - 1) / cols
        return CGSize(width: Double(cols) * side + Double(cols - 1) * gap,
                      height: Double(rows) * side + Double(max(0, rows - 1)) * gap)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let cols = max(1, columns)
        for (index, subview) in subviews.enumerated() {
            let center = CGPoint(x: bounds.minX + Double(index % cols) * (side + gap) + side / 2,
                                 y: bounds.minY + Double(index / cols) * (side + gap) + side / 2)
            subview.place(at: center, anchor: .center, proposal: ProposedViewSize(width: side, height: side))
        }
    }
}

extension ScreenGrid {
    private func addItem(at index: Int) {
        guard let container = state.currentContainer else { return }
        state.editorTarget = .new(slot: index, container)
    }
}

struct PageDots: View {
    @Environment(\.deckStyle) private var deck
    let count: Int
    let index: Int

    var body: some View {
        HStack(spacing: 6) {
            if count > 1 {
                ForEach(0..<count, id: \.self) { i in
                    Circle()
                        .fill(i == index ? deck.accent : deck.hairline.opacity(2.5))
                        .frame(width: 6, height: 6)
                }
            }
        }
    }
}
