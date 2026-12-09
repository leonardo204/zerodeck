import SwiftUI
import ZeroDeckKit

struct DeckCell: View {
    @Environment(AppState.self) private var state
    @Environment(\.deckStyle) private var deck
    let item: DeckItem
    let side: Double
    @State private var pressed = false
    /// 편집 상태의 흔들림(회전만 반복). 위치 변화에는 반복 애니메이션을 걸지 않습니다.
    @State private var jiggle = false

    var body: some View {
        switch item {
        case .spacer:
            Color.clear.frame(width: side, height: side)
        case .button(let b):
            key(title: b.title, icon: b.icon, style: b.style, lit: isLit(b), badge: hotkeyBadge(b),
                failed: state.failedButtonId == b.id, culprit: state.culprit(for: item))
        case .folder(let f):
            key(title: f.title, icon: f.icon, style: f.style, lit: false, badge: nil, isFolder: true)
        }
    }

    private func key(title: String, icon: Icon, style: ZeroDeckKit.ButtonStyle, lit: Bool,
                     badge: String?, isFolder: Bool = false, failed: Bool = false,
                     culprit: CulpritApp? = nil) -> some View {
        return KeyFace(title: title, icon: icon, style: style, lit: lit, badge: badge,
                       isFolder: isFolder, failed: failed, side: side)
        .overlay {
            // 시스템 주의 단계의 원인 앱: 맥 상태 "위험"과 같은 빨강 테두리
            if culprit != nil {
                RoundedRectangle(cornerRadius: side * 0.24, style: .continuous)
                    .strokeBorder(StatAlertLevel.critical.color, lineWidth: max(3, side * 0.035))
            }
        }
        .overlay(alignment: .topTrailing) {
            if let culprit {
                Text(culprit.badgeText)
                    .font(.system(size: max(9, side * 0.1), weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, side * 0.05).padding(.vertical, side * 0.02)
                    .background(StatAlertLevel.critical.color, in: Capsule())
                    .frame(maxWidth: side * 0.9, alignment: .trailing)
                    .padding(side * 0.05)
                    .accessibilityHidden(true)
            }
        }
        .shadow(color: deck.reduceEffects ? .clear : (lit ? deck.accent.opacity(0.55) : .black.opacity(deck.isLight ? 0.15 : 0.35)),
                radius: lit ? 12 : 6, y: lit ? 0 : 3)
        .scaleEffect(pressed ? 0.92 : 1)
        .opacity(!state.isConnected && !isLocal ? 0.55 : 1)
        .overlay(alignment: .topLeading) {
            if state.isEditing {
                Image(systemName: "pencil.circle.fill")
                    .font(.system(size: max(18, side * 0.18)))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.black, deck.accent)
                    .offset(x: -6, y: -6)
            }
        }
        .rotationEffect(.degrees(state.isEditing && !deck.reduceEffects ? (jiggle ? 1.2 : -1.2) : 0))
        .onChange(of: state.isEditing, initial: true) { _, editing in
            if editing && !deck.reduceEffects {
                withAnimation(.easeInOut(duration: 0.14).repeatForever()) { jiggle = true }
            } else {
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) { jiggle = false }
            }
        }
        .onTapGesture {
            if !deck.reduceEffects { withAnimation(.easeOut(duration: 0.06)) { pressed = true } }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                withAnimation(.easeOut(duration: 0.06)) { pressed = false }
            }
            state.tap(item)
        }
        .onLongPressGesture(minimumDuration: 0.6) {
            // 원인 앱 바로가기는 길게 누르면 편집 대신 원인 설명(메뉴)을 보여 줍니다.
            if !state.isEditing, culprit == nil { state.beginEditing() }
        }
        .contextMenu {
            if let culprit {
                // 길게 누르면 원인 설명을 맨 위에 보여 줍니다.
                Section {
                    Label(culprit.explanation, systemImage: "exclamationmark.triangle.fill")
                }
            }
            // 앱이 아닌 프로그램 원인 버튼(누르면 활동 상태 보기)은 고정하지 않습니다.
            if case .button(let b) = item, b.action.executionClass != .local, culprit?.isProgram != true {
                if state.config.isPinned(b) {
                    Button("고정 해제", systemImage: "pin.slash") { state.unpin(b) }
                } else {
                    Button("아래에 고정", systemImage: "pin") { state.pin(b) }
                }
            }
            if !state.isEditing {
                Button("버튼 편집", systemImage: "pencil") { state.beginEditing() }
            }
            if state.isEditing, let container = state.currentContainer {
                Button("설정", systemImage: "slider.horizontal.3") { state.editorTarget = .edit(item, container) }
                Button("삭제", systemImage: "trash", role: .destructive) {
                    state.edit { $0.removeItem(id: item.id, in: container) }
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(culprit?.explanation ?? "")
    }

    private var isLocal: Bool {
        switch item {
        case .folder: true
        case .button(let b): b.action.executionClass == .local
        case .spacer: true
        }
    }

    private func isLit(_ b: DeckButton) -> Bool {
        state.isLit(b.stateBinding)
    }

    private func hotkeyBadge(_ b: DeckButton) -> String? {
        if case .hotkey(let h) = b.action { return h.displayString }
        return nil
    }
}

struct IconView: View {
    @Environment(AppState.self) private var state
    let icon: Icon
    let size: Double

    var body: some View {
        switch icon {
        case .none:
            Color.clear.frame(width: size, height: size)
        case .symbol(let name):
            Image(systemName: name)
                .font(.system(size: size * 0.8, weight: .medium))
                .frame(width: size, height: size)
        case .appIcon(let bundleId):
            if let image = state.appIconImage(bundleId) {
                Image(uiImage: image)
                    .resizable().interpolation(.high)
                    .frame(width: size * 1.15, height: size * 1.15)
                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
            } else {
                Image(systemName: "app.dashed")
                    .font(.system(size: size * 0.8))
                    .frame(width: size, height: size)
            }
        case .image(let sha):
            if let image = state.image(sha256: sha) {
                Image(uiImage: image)
                    .resizable().scaledToFill()
                    .frame(width: size * 1.2, height: size * 1.2)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.25, style: .continuous))
            } else {
                Image(systemName: "photo")
                    .font(.system(size: size * 0.8))
                    .frame(width: size, height: size)
            }
        }
    }
}

struct AddSlot: View {
    @Environment(\.deckStyle) private var deck
    let side: Double
    var action: () -> Void = {}

    var body: some View {
        RoundedRectangle(cornerRadius: side * 0.22, style: .continuous)
            .strokeBorder(deck.hairline.opacity(2.5), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
            .overlay(Image(systemName: "plus").font(.system(size: side * 0.22)).foregroundStyle(.secondary))
            .frame(width: side, height: side)
            .contentShape(Rectangle())
            .onTapGesture(perform: action)
            .accessibilityLabel("버튼 추가")
            .accessibilityAddTraits(.isButton)
    }
}

struct NowPlayingBar: View {
    @Environment(AppState.self) private var state
    @Environment(\.deckStyle) private var deck
    let compact: Bool

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let sha = state.nowPlaying?.artworkSha256, let art = state.image(sha256: sha) {
                    Image(uiImage: art).resizable().scaledToFill()
                } else {
                    LinearGradient(colors: [Color(rgb: 0x27306B), Color(rgb: 0x7C5CFF)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                        .overlay(Image(systemName: "music.note").foregroundStyle(.white.opacity(0.8)))
                }
            }
            .frame(width: compact ? 36 : 44, height: compact ? 36 : 44)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(state.nowPlaying?.title ?? "재생 중인 곡 없음")
                    .font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(state.nowPlaying.map { [$0.artist, $0.source].filter { !$0.isEmpty }.joined(separator: " · ") }
                     ?? "Music, Spotify 재생 정보를 표시합니다")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            HStack(spacing: 22) {
                ForEach([("backward.fill", Action.media(.previous)),
                         (state.nowPlaying?.isPlaying == true ? "pause.fill" : "play.fill", Action.media(.playPause)),
                         ("forward.fill", Action.media(.next))], id: \.0) { symbol, action in
                    Button {
                        state.tap(.button(DeckButton(title: "", action: action)))
                    } label: {
                        Image(systemName: symbol).font(.title3)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.trailing, 8)
            if let volume = state.toggles?.volume {
                Label("\(volume)", systemImage: state.toggles?.muted == true ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(state.toggles?.muted == true ? .red : .secondary)
                    .frame(minWidth: 56, alignment: .trailing)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: compact ? 52 : 64)
        .background(deck.panel)
    }
}
