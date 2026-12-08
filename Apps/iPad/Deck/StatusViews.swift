import SwiftUI
import ZeroDeckKit

/// 맥 상태(CPU, 메모리, 네트워크). 보이는 동안만 맥에 수집을 요청합니다(기본 2초, 저전력 테마 10초).
struct StatsStrip: View {
    @Environment(\.deckStyle) private var deck
    @Environment(AppState.self) private var state

    var body: some View {
        let s = state.systemStats
        let cards = state.statEntries.filter(\.on).compactMap { e in e.item.value(s).map { (e.item, $0) } }
        Group {
            if cards.count <= 5 {
                HStack(spacing: 10) { ForEach(cards, id: \.0) { card($0.0, $0.1) } }
            } else {
                // 항목이 많으면 옆으로 밀어 봅니다.
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) { ForEach(cards, id: \.0) { card($0.0, $0.1).frame(width: 168) } }
                }
            }
        }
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
            if let fraction {
                ProgressView(value: min(max(fraction, 0), 1)).tint(fraction > 0.85 ? .orange : deck.accent)
            }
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
