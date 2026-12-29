import SwiftUI
import ZeroDeckKit

/// 실시간 표시 버튼 겉모습(맥 에이전트 1.0.17 이상). 명령, 단축어 결과는 이름을 작게 위에, 값을 크게 아래에 보여 주고,
/// AI 작업 상태는 기호와 한 단어 상태(확인 대기, 작업 중, 쉬는 중)를 보여 줍니다.
struct LiveKeyFace: View {
    @Environment(AppState.self) private var state
    @Environment(\.deckStyle) private var deck
    let button: DeckButton
    let live: LiveSource
    let failed: Bool
    let side: Double
    @State private var pulse = false

    private var radius: Double { side * 0.24 }

    var body: some View {
        ZStack {
            KeyFace(title: "", icon: .none, style: button.style, lit: false, failed: failed, side: side)
            switch live.kind {
            case .command, .shortcut:
                valueBody
            case .aiSessions(let source, let project):
                aiBody(source: source, project: project)
            case .toggle:
                EmptyView()
            }
        }
        .frame(width: side, height: side)
        .accessibilityElement(children: .combine)
    }

    private var textColor: Color {
        if state.buttonLook == .refined { return deck.isLight ? Color(rgb: 0x1C1C1E) : .white.opacity(0.92) }
        return Palette.prefersDarkText(on: Palette.color(at: button.style.colorIndex)) ? .black : .white
    }

    // MARK: 명령, 단축어 결과

    private var valueBody: some View {
        let value = state.liveValue(button)
        let isError = value?.state == .error
        return VStack(spacing: side * 0.04) {
            Text(button.title)
                .font(.system(size: max(11, side * 0.095), weight: .semibold, design: .rounded))
                .foregroundStyle(textColor.opacity(0.7))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let value, !(value.state == .running && value.text.isEmpty) {
                Text(isError ? "오류" : (value.text.isEmpty ? "-" : value.text))
                    .font(.system(size: side * 0.2, weight: .bold, design: .rounded))
                    .foregroundStyle(isError ? Color.red : textColor)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .minimumScaleFactor(0.45)
                    .multilineTextAlignment(.center)
            } else {
                ProgressView().tint(textColor)
            }
        }
        .padding(side * 0.09)
        .frame(width: side, height: side)
        .background {
            if isError {
                RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.red.opacity(0.16))
            }
        }
        .accessibilityLabel("\(button.title), \(isError ? "오류" : (value?.text ?? "값 없음"))")
    }

    // MARK: AI 작업 상태

    private func aiBody(source: AISource, project: String?) -> some View {
        let summary = state.live?.ai?.summary(source: source, project: project) ?? AIStatusSummary(state: .idle, count: 0)
        let color: Color = switch summary.state {
        case .waiting: .orange
        case .busy: Color(rgb: 0x0A84FF)
        case .idle: textColor.opacity(0.8)
        }
        let subtitle = project.map { ($0 as NSString).lastPathComponent } ?? button.title
        return VStack(spacing: side * 0.05) {
            Image(systemName: summary.symbol)
                .font(.system(size: side * 0.26, weight: .semibold))
                .foregroundStyle(color)
                .symbolEffect(.pulse, options: .repeating, isActive: summary.state == .busy && !deck.reduceEffects)
            Text(summary.text)
                .font(.system(size: max(12, side * 0.13), weight: .bold, design: .rounded))
                .foregroundStyle(summary.state == .idle ? textColor : color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: max(10, side * 0.085), weight: .medium, design: .rounded))
                    .foregroundStyle(textColor.opacity(0.6))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .minimumScaleFactor(0.7)
            }
        }
        .padding(side * 0.08)
        .frame(width: side, height: side)
        .overlay {
            if summary.state != .idle {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(color.opacity(summary.state == .waiting ? (pulse ? 1 : 0.45) : 0.6),
                                  lineWidth: summary.state == .waiting ? 3 : 2)
            }
        }
        .shadow(color: summary.state == .waiting && !deck.reduceEffects ? Color.orange.opacity(pulse ? 0.7 : 0.3) : .clear,
                radius: pulse ? 14 : 8)
        .onChange(of: summary.state, initial: true) { _, newState in
            if newState == .waiting && !deck.reduceEffects {
                withAnimation(.easeInOut(duration: 1).repeatForever(autoreverses: true)) { pulse = true }
            } else {
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) { pulse = false }
            }
        }
        .accessibilityLabel("\(subtitle), \(summary.text)")
    }
}

/// 확인 대기 알림(버튼이 없어도 위쪽에 표시). AI 작업이 맥에서 권한 확인이나 질문을 띄우면 보여 주고,
/// 세션이 대기에서 벗어나면 저절로 사라집니다. 응답은 맥에서만 하므로 작업을 띄운 앱을 앞으로 가져오는 버튼과 닫기 버튼만 둡니다.
/// 덱 화면을 가리지 않고, 맨 오른쪽 x를 누르거나 위로 밀면 이번 대기 알림만 닫습니다.
struct WaitingBanner: View {
    @Environment(AppState.self) private var state

    var body: some View {
        if let session = state.waitingSessions.first {
            HStack(spacing: 10) {
                Image(systemName: "hand.raised.fill").foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 1) {
                    Text(session.waitingBannerText)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let detail = session.waitingBannerDetail {
                        Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer()
                if state.waitingSessions.count > 1 {
                    Text("외 \(state.waitingSessions.count - 1)건").font(.caption).foregroundStyle(.secondary)
                }
                Button(session.openAppTitle) { state.focusSession(session) }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    .lineLimit(1)
                    .layoutPriority(1)
                Button { state.dismissWaiting(session) } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("알림 닫기")
            }
            .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 4)
            .background(Color.orange.opacity(0.14))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 12).onEnded { value in
                    if value.translation.height < -20 { state.dismissWaiting(session) }
                }
            )
            .id(AppState.waitingKey(session))
            .transition(.move(edge: .top).combined(with: .opacity))
            .accessibilityElement(children: .contain)
            .accessibilityLabel(session.waitingBannerText)
            .accessibilityAction(named: "알림 닫기") { state.dismissWaiting(session) }
        }
    }
}
