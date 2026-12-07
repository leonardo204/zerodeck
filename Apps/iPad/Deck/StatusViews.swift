import SwiftUI
import ZeroDeckKit

/// 맥 상태(CPU, 메모리, 네트워크). 보이는 동안만 맥에 수집을 요청합니다(기본 2초, 저전력 테마 10초).
struct StatsStrip: View {
    @Environment(\.deckStyle) private var deck
    @Environment(AppState.self) private var state

    var body: some View {
        let s = state.systemStats
        HStack(spacing: 10) {
            StatCard(title: "CPU", value: s.map { String(format: "%.0f%%", $0.cpu) } ?? "-",
                     fraction: s.map { $0.cpu / 100 }, symbol: "cpu")
            StatCard(title: "메모리",
                     value: s.map { "\(Self.gb($0.memUsed)) / \(Self.gb($0.memTotal))" } ?? "-",
                     fraction: s.map { $0.memTotal > 0 ? Double($0.memUsed) / Double($0.memTotal) : 0 },
                     symbol: "memorychip")
            StatCard(title: "받기", value: s.map { Self.rate($0.netIn) } ?? "-", fraction: nil, symbol: "arrow.down.circle")
            StatCard(title: "보내기", value: s.map { Self.rate($0.netOut) } ?? "-", fraction: nil, symbol: "arrow.up.circle")
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(deck.panel)
    }

    static func gb(_ bytes: UInt64) -> String {
        String(format: "%.1fGB", Double(bytes) / 1_073_741_824)
    }

    static func rate(_ bps: UInt64) -> String {
        let v = Double(bps)
        if v >= 1_048_576 { return String(format: "%.1fMB/s", v / 1_048_576) }
        if v >= 1024 { return String(format: "%.0fKB/s", v / 1024) }
        return "\(bps)B/s"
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
