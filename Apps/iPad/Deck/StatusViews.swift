import SwiftUI
import ZeroDeckKit

/// 맥 상태(CPU, 메모리, 네트워크). 보이는 동안만 맥에 수집을 요청합니다(기본 2초, 저전력 테마 10초).
struct StatsStrip: View {
    @Environment(\.deckStyle) private var deck
    @Environment(AppState.self) private var state
    @State private var width: Double = 1000

    var body: some View {
        let s = state.systemStats
        let cards = state.statEntries.filter(\.on).compactMap { e in e.item.value(s).map { (e.item, $0) } }
        // 옆으로 밀지 않고 모든 항목을 한 번에 보여 줍니다. 5개를 넘으면 두 줄로 나누고,
        // 좁은 화면에서는 칸 너비(최소 140pt)에 맞춰 줄 수를 늘립니다.
        let wanted = cards.count <= 5 ? max(cards.count, 1) : Int((Double(cards.count) / 2).rounded(.up))
        let fit = max(1, Int((width + 10) / 150))
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: max(1, min(wanted, fit)))
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(cards, id: \.0) { card($0.0, $0.1) }
        }
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(deck.panel)
        .contextMenu {
            Button("표시 항목 편집", systemImage: "slider.horizontal.3") { state.openStatEditor() }
        }
    }

    private func card(_ item: StatItem, _ v: (text: String, fraction: Double?)) -> some View {
        StatCard(title: item.title, value: v.text, fraction: v.fraction, symbol: item.symbol)
    }
}

struct StatCard: View {
    @Environment(\.deckStyle) private var deck
    let title: String
    let value: String
    let fraction: Double?
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: symbol).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(.callout, design: .rounded).weight(.semibold).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.7)
            // 막대가 없는 항목도 같은 높이를 차지해 줄이 가지런히 맞도록 자리를 둡니다.
            ProgressView(value: min(max(fraction ?? 0, 0), 1)).tint((fraction ?? 0) > 0.85 ? .orange : deck.accent)
                .opacity(fraction == nil ? 0 : 1)
                .accessibilityHidden(fraction == nil)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(deck.hairline.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
    }
}

/// 맥 손쉬운 사용 권한이 꺼져 있을 때 안내
struct PermissionBanner: View {
    @Environment(AppState.self) private var state

    var body: some View {
        if state.isConnected, state.permissions?.accessibility == false, !state.permissionBannerDismissed {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text("맥에서 손쉬운 사용 권한이 꺼져 있어 단축키, 글자 입력, 미디어 키 버튼이 동작하지 않습니다. 맥의 시스템 설정 > 개인정보 보호 및 보안 > 손쉬운 사용에서 zerodeck Agent를 허용해 주세요.")
                    .font(.footnote)
                Spacer()
                Button { state.permissionBannerDismissed = true } label: { Image(systemName: "xmark") }
                    .accessibilityLabel("안내 닫기")
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(Color.orange.opacity(0.12))
        }
    }
}
