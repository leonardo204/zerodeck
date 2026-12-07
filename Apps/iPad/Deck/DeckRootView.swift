import SwiftUI
import ZeroDeckKit

struct DeckRootView: View {
    @Environment(AppState.self) private var state
    @Environment(\.horizontalSizeClass) private var hSize
    @State private var showSidebar = true

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.deckBackground.ignoresSafeArea()
            VStack(spacing: 0) {
                TopBar(showSidebar: $showSidebar)
                HStack(spacing: 0) {
                    if hSize == .regular && showSidebar {
                        PageSidebar()
                            .frame(width: 200)
                            .transition(.move(edge: .leading))
                    }
                    PageGridView()
                        .padding(16)
                }
                NowPlayingBar(compact: hSize == .compact)
                if hSize == .compact {
                    PageTabBar()
                }
            }
            if let toast = state.toast {
                Text(toast)
                    .font(.callout.weight(.medium))
                    .padding(.horizontal, 18).padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.bottom, 96)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: state.toast)
        .sheet(isPresented: Bindable(state.connection).showSetup) {
            ConnectView()
                .environment(state)
        }
        .animation(.easeInOut(duration: 0.25), value: showSidebar)
    }
}

struct TopBar: View {
    @Environment(AppState.self) private var state
    @Environment(\.horizontalSizeClass) private var hSize
    @Binding var showSidebar: Bool

    var body: some View {
        HStack(spacing: 12) {
            if let folder = state.openFolder {
                Button {
                    state.openFolderId = nil
                } label: {
                    Label("뒤로", systemImage: "chevron.left")
                }
                Text(folder.title).font(.headline)
            } else {
                if hSize == .regular {
                    Button { showSidebar.toggle() } label: {
                        Image(systemName: "sidebar.left")
                    }
                    .accessibilityLabel("페이지 목록")
                }
                Text(state.selectedPage?.name ?? "zerodeck").font(.headline)
            }
            Spacer()
            if let app = state.frontApp {
                Text(app.name).font(.subheadline).foregroundStyle(.secondary)
            }
            Button { state.connection.showSetup = true } label: {
                StatusDot(phase: state.connection.phase, label: state.connection.statusLabel)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("연결 설정")
            Button(state.isEditing ? "완료" : "편집") {
                state.isEditing.toggle()
            }
            .fontWeight(.semibold)
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
        .tint(.deckLit)
    }
}

struct StatusDot: View {
    let phase: ConnectionManager.Phase
    let label: String

    var color: Color {
        switch phase {
        case .connected: .green
        case .connecting, .retrying, .pairing: .yellow
        default: .red
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label).font(.footnote).foregroundStyle(.secondary)
        }
    }
}

struct PageSidebar: View {
    @Environment(AppState.self) private var state

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                Text(state.activeProfile?.name ?? "")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12).padding(.top, 8)
                ForEach(state.activeProfile?.pages ?? []) { page in
                    let selected = page.id == state.selectedPage?.id
                    Button { state.select(page: page) } label: {
                        Label(page.name, systemImage: page.symbol)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12).padding(.vertical, 10)
                            .background(selected ? Color.deckLit.opacity(0.16) : .clear,
                                        in: RoundedRectangle(cornerRadius: 10))
                            .foregroundStyle(selected ? Color.deckLit : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(8)
        }
        .background(Color.deckPanel)
    }
}

struct PageTabBar: View {
    @Environment(AppState.self) private var state

    var body: some View {
        HStack {
            ForEach((state.activeProfile?.pages ?? []).prefix(5)) { page in
                let selected = page.id == state.selectedPage?.id
                Button { state.select(page: page) } label: {
                    VStack(spacing: 2) {
                        Image(systemName: page.symbol)
                        Text(page.name).font(.caption2)
                    }
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(selected ? Color.deckLit : .secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 8)
        .background(Color.deckPanel)
    }
}
