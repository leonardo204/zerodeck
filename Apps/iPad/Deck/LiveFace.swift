import SwiftUI
import ZeroDeckKit

/// 실시간 표시 버튼 겉모습(맥 에이전트 1.0.17 이상). 명령, 단축어 결과는 이름을 작게 위에, 값을 크게 아래에 보여 주고,
/// AI 작업 상태는 기호와 한 단어 상태(승인 대기, 작업 중, 쉬는 중)를 보여 줍니다.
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

/// Claude Code 권한 요청 알림(버튼이 없어도 위쪽에 표시)
struct ApprovalBanner: View {
    @Environment(AppState.self) private var state

    var body: some View {
        if let request = state.pendingApprovals.first {
            HStack(spacing: 10) {
                Image(systemName: "hand.raised.fill").foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(request.projectName) · \(request.toolName) 승인 요청")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    if !request.summary.isEmpty {
                        Text(request.summary).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer()
                if state.pendingApprovals.count > 1 {
                    Text("외 \(state.pendingApprovals.count - 1)건").font(.caption).foregroundStyle(.secondary)
                }
                Button("거부") { state.decide(request, allow: false) }
                    .buttonStyle(.bordered)
                Button("허용") { state.decide(request, allow: true) }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(Color.orange.opacity(0.14))
            .contentShape(Rectangle())
            .onTapGesture { state.approvalTarget = request }
            .transition(.move(edge: .top).combined(with: .opacity))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("\(request.projectName) 프로젝트 \(request.toolName) 승인 요청")
        }
    }
}

/// 권한 요청 자세히 보기와 허용, 거부
struct ApprovalSheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    let request: ApprovalRequest

    var body: some View {
        NavigationStack {
            Form {
                Section("요청") {
                    LabeledContent("프로젝트", value: request.projectName)
                    if let project = request.project, !project.isEmpty {
                        LabeledContent("작업 폴더") { Text(project).font(.caption.monospaced()).multilineTextAlignment(.trailing) }
                    }
                    LabeledContent("도구", value: request.toolName)
                }
                if !request.summary.isEmpty {
                    Section("내용") {
                        Text(request.summary).font(.callout.monospaced()).textSelection(.enabled)
                    }
                }
                Section {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let left = max(0, Int(request.expiresAt.timeIntervalSince(context.date)))
                        Text(left > 0 ? "\(left)초 안에 결정하지 않으면 맥 터미널에서 다시 묻습니다." : "곧 맥 터미널에서 다시 묻습니다.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Claude Code 승인 요청")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() } }
                ToolbarItemGroup(placement: .bottomBar) {
                    Button("거부", role: .destructive) { state.decide(request, allow: false); dismiss() }
                    Spacer()
                    Button("허용") { state.decide(request, allow: true); dismiss() }
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
