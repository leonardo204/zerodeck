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
        let small = state.statSize == .small
        // 옆으로 밀지 않고 모든 항목을 한 번에 보여 줍니다.
        // 작게: 한 줄에 최대 8개(칸 최소 84pt), 크게: 5개 이하면 한 줄, 넘으면 두 줄(칸 최소 140pt).
        let wanted = small ? 8 : (cards.count <= 5 ? max(cards.count, 1) : Int((Double(cards.count) / 2).rounded(.up)))
        let fit = max(1, Int((width + 10) / (small ? 92 : 150)))
        let rows = StatLayout.rows(count: cards.count, maxPerRow: min(wanted, fit))
        VStack(spacing: small ? 6 : 8) {
            // 줄마다 칸 수를 고르게 나누고 칸을 줄 너비에 맞춰 늘려, 끝에 빈 칸이 남지 않게 합니다.
            ForEach(Array(rows.enumerated()), id: \.offset) { _, range in
                HStack(spacing: small ? 6 : 10) {
                    ForEach(Array(cards[range]), id: \.0) { item, v in
                        if small {
                            StatChip(item: item, value: item.shortValue(s) ?? v.text, fraction: v.fraction)
                        } else {
                            StatCard(title: item.title, value: v.text, fraction: v.fraction, symbol: item.symbol)
                        }
                    }
                }
            }
        }
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
        .padding(.horizontal, 16).padding(.vertical, small ? 6 : 8)
        .background(deck.panel)
        .contextMenu {
            Picker("크기", selection: Bindable(state).statSize) {
                ForEach(StatSize.allCases) { Text($0.title).tag($0) }
            }
            Button("표시 항목 편집", systemImage: "slider.horizontal.3") { state.openStatEditor() }
        }
    }
}

enum StatLayout {
    /// 항목을 줄마다 고르게 나눕니다. 예: 7개를 한 줄 최대 4개로 → 4개, 3개
    static func rows(count: Int, maxPerRow: Int) -> [Range<Int>] {
        guard count > 0 else { return [] }
        let per = max(1, maxPerRow)
        let rowCount = Int((Double(count) / Double(per)).rounded(.up))
        var result: [Range<Int>] = []
        var start = 0
        for r in 0..<rowCount {
            let size = count / rowCount + (r < count % rowCount ? 1 : 0)
            result.append(start..<(start + size))
            start += size
        }
        return result
    }
}

/// 작은 아이콘 모드의 한 칸: 기호와 짧은 값, 아래에 얇은 막대
struct StatChip: View {
    @Environment(\.deckStyle) private var deck
    let item: StatItem
    let value: String
    let fraction: Double?

    var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: item.symbol).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.system(.footnote, design: .rounded).weight(.semibold).monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            Capsule().fill(deck.hairline)
                .frame(height: 3)
                .overlay(alignment: .leading) {
                    GeometryReader { g in
                        Capsule().fill((fraction ?? 0) > 0.85 ? Color.orange : deck.accent)
                            .frame(width: g.size.width * min(max(fraction ?? 0, 0), 1))
                    }
                }
                .opacity(fraction == nil ? 0 : 1)
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(deck.hairline.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.title) \(value)")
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
