import SwiftUI
import ZeroDeckKit

struct DeckRootView: View {
    @Environment(\.deckStyle) private var deck
    @Environment(AppState.self) private var state
    @Environment(\.horizontalSizeClass) private var hSize
    var body: some View {
        // 옆 페이지 목록: 기본은 접힌 막대(아이콘과 짧은 이름). 펼치면 이름이 다 보이는 목록이 됩니다.
        // 고른 상태는 기기에 저장하고, 맥 에이전트 1.0.16 이상이면 맥 공유 설정(sidebarExpanded)에도 저장합니다.
        @Bindable var state = state
        ZStack(alignment: .bottom) {
            deck.backgroundView.ignoresSafeArea()
            VStack(spacing: 0) {
                TopBar(showSidebar: $state.sidebarExpanded)
                PermissionBanner()
                WaitingBanner()
                if state.showStats {
                    StatsStrip()
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                HStack(spacing: 0) {
                    if hSize == .regular {
                        if state.sidebarExpanded {
                            PageSidebar()
                                .frame(width: 200)
                                .transition(.move(edge: .leading))
                        } else {
                            PageRail(expand: { state.sidebarExpanded = true })
                                .frame(width: 84)
                                .transition(.move(edge: .leading))
                        }
                    }
                    PageGridView()
                        .padding(16)
                    if hSize == .regular && state.notificationsVisible {
                        // 맥 알림 센터처럼 오른쪽에서 나오는 고정 패널. 버튼 그리드 자리를 나눠 쓰며, 맥 상태 표시와 따로 켜고 끕니다.
                        HStack(spacing: 0) {
                            Divider()
                            NotificationsView()
                                .frame(width: 340)
                        }
                        .background(deck.panel)
                        .transition(.move(edge: .trailing))
                    }
                }
                .clipped()
                if state.showPinnedBar && !state.config.pinned.isEmpty {
                    PinnedBar(compact: hSize == .compact)
                }
                if state.showsNowPlayingBar {
                    NowPlayingBar(compact: hSize == .compact)
                }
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
        .sheet(item: Bindable(state).editorTarget) { target in
            ButtonEditorSheet(target: target)
                .environment(state)
        }
        .sheet(isPresented: Bindable(state).showSettings) {
            SettingsView()
                .environment(state)
        }
        .sheet(isPresented: Bindable(state).showStatEditor) {
            NavigationStack {
                StatItemsEditor()
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("완료") { state.showStatEditor = false } } }
            }
        }
        // 가로 폭이 좁으면(아이패드 미니 분할 화면 등) 패널 자리가 없어 시트로 보여 줍니다.
        .sheet(isPresented: Binding(get: { hSize == .compact && state.notificationsVisible },
                                    set: { if !$0 && hSize == .compact { state.showNotifications = false } })) {
            NotificationsView()
                .environment(state)
        }
        .sheet(isPresented: Bindable(state).showProfiles) {
            ProfilesView()
                .environment(state)
        }
        .sheet(item: Binding(get: { state.pageSettingsId.map(PageRef.init) },
                             set: { state.pageSettingsId = $0?.id })) { ref in
            PageSettingsView(pageId: ref.id)
                .environment(state)
        }
        .animation(.easeInOut(duration: 0.2), value: state.waitingSessions.map(\.id))
        .animation(.easeInOut(duration: 0.25), value: state.sidebarExpanded)
        .animation(.easeInOut(duration: 0.2), value: state.showStats)
        .animation(.easeInOut(duration: 0.25), value: state.notificationsVisible)
        .task(id: state.notificationsAutoOpenBlocked) {
            // 닫히는 창의 애니메이션이 끝난 뒤, 그동안 온 알림이 있으면 알림 화면을 엽니다.
            guard !state.notificationsAutoOpenBlocked else { return }
            try? await Task.sleep(for: .seconds(0.6))
            if !Task.isCancelled { state.openPendingNotifications() }
        }
    }
}

struct TopBar: View {
    @Environment(\.deckStyle) private var deck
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
                        Image(systemName: showSidebar ? "sidebar.left" : "sidebar.squares.left").font(.title2)
                    }
                    .accessibilityLabel(showSidebar ? "페이지 목록 접기" : "페이지 목록 펼치기")
                }
                Text(state.showingCurrent ? state.currentTabTitle : (state.selectedPage?.name ?? "zerodeck")).font(.headline)
            }
            Spacer()
            if let app = state.frontApp {
                Text(app.name).font(.subheadline).foregroundStyle(.secondary)
            }
            if !state.isEditing {
                Button { state.showSettings = true } label: { Image(systemName: "gearshape").font(.title2) }
                    .accessibilityLabel("설정")
            }
            if state.isConnected && !state.isEditing && state.macNotificationsSupported {
                let unread = state.unreadMacNotificationCount
                let open = state.showNotifications
                Button { state.showNotifications.toggle() } label: {
                    Image(systemName: open ? "bell.fill" : "bell").font(.title2)
                        .overlay(alignment: .topTrailing) {
                            if unread > 0 {
                                Text(unread > 99 ? "99+" : "\(unread)")
                                    .font(.caption2.weight(.bold).monospacedDigit())
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 5).frame(minWidth: 18, minHeight: 18)
                                    .background(.red, in: Capsule())
                                    .offset(x: 10, y: -8)
                            }
                        }
                }
                .accessibilityLabel(unread > 0 ? "맥 알림, 새 알림 \(unread)개" : "맥 알림")
                .accessibilityValue(open ? "열림" : "닫힘")
            }
            if state.isConnected && !state.isEditing {
                Button { state.showStats.toggle() } label: {
                    Image(systemName: state.showStats ? "gauge.with.dots.needle.67percent" : "gauge.with.dots.needle.33percent").font(.title2)
                        // 맥 상태 표시줄을 닫아 두어도 기준을 넘은 항목이 있으면 점으로 알립니다.
                        .overlay(alignment: .topTrailing) {
                            if state.worstStatAlert != .normal {
                                Circle().fill(state.worstStatAlert.color)
                                    .frame(width: 10, height: 10)
                                    .overlay(Circle().strokeBorder(.background, lineWidth: 1.5))
                                    .offset(x: 3, y: -3)
                            }
                        }
                }
                .accessibilityLabel(state.worstStatAlert == .normal ? "맥 상태" : "맥 상태, \(state.worstStatAlert.label) 항목 있음")
            }
            Button { state.connection.showSetup = true } label: {
                StatusDot(phase: state.connection.phase, label: state.connection.statusLabel)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("연결 설정")
            if state.isEditing {
                Button("취소") { state.cancelEditing() }.font(.body.weight(.semibold))
                if state.isSaving {
                    ProgressView()
                } else {
                    Button("완료") { Task { await state.finishEditing() } }.font(.body.weight(.semibold))
                        .fontWeight(.semibold)
                }
            } else {
                Button("편집") { state.beginEditing() }.font(.body.weight(.semibold))
                    .fontWeight(.semibold)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 54)
        .tint(deck.accent)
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

struct PageRef: Identifiable { let id: UUID }

/// 접힌 페이지 막대: 맨 위에 현재 앱(아이콘과 이름)을 늘 보여 주고, 아래에 페이지 아이콘과 짧은 이름을 둡니다.
/// 한 번 눌러 바로 페이지로 가고, 오른쪽으로 밀면 이름이 다 보이는 목록으로 펼칩니다.
struct PageRail: View {
    @Environment(\.deckStyle) private var deck
    @Environment(AppState.self) private var state
    let expand: () -> Void

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 6) {
                if !state.isEditing {
                    CurrentAppTab(compact: true)
                        .padding(.vertical, 8)
                        .background(state.showingCurrent ? deck.accent.opacity(0.16) : .clear,
                                    in: RoundedRectangle(cornerRadius: 12))
                    Divider().padding(.horizontal, 10)
                }
                ForEach(state.activeProfile?.pages ?? []) { page in
                    let selected = !state.showingCurrent && page.id == state.selectedPage?.id
                    Button { state.select(page: page) } label: {
                        VStack(spacing: 4) {
                            Image(systemName: page.symbol).font(.title3)
                            Text(page.name).font(.caption2).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(selected ? deck.accent.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 12))
                        .foregroundStyle(selected ? deck.accent : .secondary)
                    }
                    .buttonStyle(.plain)
                    .contextMenu { PageMenu(page: page) }
                    .accessibilityLabel(page.name)
                }
                if state.isEditing, let profile = state.activeProfile {
                    Button {
                        state.edit { _ = $0.addPage(to: profile.id, name: "페이지 \(profile.pages.count + 1)") }
                    } label: {
                        Image(systemName: "plus").font(.title3).frame(maxWidth: .infinity).padding(.vertical, 8)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(deck.accent)
                    .accessibilityLabel("페이지 추가")
                }
            }
            .padding(.horizontal, 6).padding(.vertical, 8)
        }
        .background(deck.panel)
        .gesture(DragGesture(minimumDistance: 30).onEnded { v in
            if v.translation.width > 40 { expand() }
        })
    }
}

struct PageSidebar: View {
    @Environment(\.deckStyle) private var deck
    @Environment(AppState.self) private var state

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                if !state.isEditing {
                    CurrentAppTab(compact: false)
                    Divider().padding(.horizontal, 12).padding(.vertical, 4)
                }
                ForEach(state.activeProfile?.pages ?? []) { page in
                    let selected = !state.showingCurrent && page.id == state.selectedPage?.id
                    Button { state.select(page: page) } label: {
                        Label(page.name, systemImage: page.symbol)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12).padding(.vertical, 10)
                            .background(selected ? deck.accent.opacity(0.16) : .clear,
                                        in: RoundedRectangle(cornerRadius: 10))
                            .foregroundStyle(selected ? deck.accent : .primary)
                    }
                    .buttonStyle(.plain)
                    .contextMenu { PageMenu(page: page) }
                }
                if state.isEditing, let profile = state.activeProfile {
                    Button {
                        let count = profile.pages.count + 1
                        state.edit { _ = $0.addPage(to: profile.id, name: "페이지 \(count)") }
                    } label: {
                        Label("페이지 추가", systemImage: "plus")
                            .padding(.horizontal, 12).padding(.vertical, 10)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(deck.accent)
                    Text("페이지를 길게 누르면 이름, 배치, 순서를 바꿀 수 있습니다.")
                        .font(.caption2).foregroundStyle(.secondary)
                        .padding(.horizontal, 12)
                }
            }
            .padding(8)
        }
        .background(deck.panel)
    }
}

/// 맨 위 "현재 앱" 탭: 지금 맥에서 앞에 있는 앱 이름을 그대로 보여 주고, 그 앱에 맞춘 버튼을 엽니다.
struct CurrentAppTab: View {
    @Environment(\.deckStyle) private var deck
    @Environment(AppState.self) private var state
    let compact: Bool

    var body: some View {
        let selected = state.showingCurrent
        Button { state.selectCurrent() } label: {
            if compact {
                VStack(spacing: 2) {
                    icon(size: 20)
                    Text(state.currentTabTitle).font(.caption2).lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .foregroundStyle(selected ? deck.accent : .secondary)
            } else {
                HStack(spacing: 10) {
                    icon(size: 24)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(state.currentTabTitle).lineLimit(1)
                        if state.frontApp != nil {
                            Text("현재 앱").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(selected ? deck.accent.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 10))
                .foregroundStyle(selected ? deck.accent : .primary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("현재 앱: \(state.currentTabTitle)")
        .accessibilityHint("지금 맥에서 앞에 있는 앱에 맞춘 버튼을 엽니다.")
    }

    @ViewBuilder private func icon(size: Double) -> some View {
        if let id = state.frontApp?.bundleId, let image = state.appIconImage(id) {
            Image(uiImage: image).resizable().interpolation(.high)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
        } else {
            Image(systemName: "scope").font(.system(size: size * 0.8)).frame(width: size, height: size)
        }
    }
}

/// 프로필 선택(화면에는 더 이상 보이지 않음. 앱별 버튼은 "현재 앱" 탭으로 보여 줌)
struct ProfileMenu: View {
    @Environment(\.deckStyle) private var deck
    @Environment(AppState.self) private var state

    var body: some View {
        Menu {
            Button(state.autoProfileDescription, systemImage: "wand.and.stars") { state.selectProfile(nil) }
            Divider()
            ForEach(state.config.profiles) { profile in
                Button(profile.name) { state.selectProfile(profile.id) }
            }
            Divider()
            Button("프로필 관리", systemImage: "person.2.badge.gearshape") {
                if !state.isEditing { state.beginEditing() }
                if state.isEditing { state.showProfiles = true }
            }
        } label: {
            HStack(spacing: 4) {
                if state.profileOverrideId == nil && state.config.autoSwitch {
                    Image(systemName: "wand.and.stars").foregroundStyle(deck.accent)
                }
                Text(state.activeProfile?.name ?? "")
                Image(systemName: "chevron.up.chevron.down")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
        }
    }
}

/// 페이지 길게 누르기 메뉴(편집 상태에서만)
struct PageMenu: View {
    @Environment(AppState.self) private var state
    let page: Page

    var body: some View {
        if state.isEditing, let profile = state.activeProfile {
            let pages = profile.pages
            let index = pages.firstIndex { $0.id == page.id } ?? 0
            Button("이름, 배치 설정", systemImage: "slider.horizontal.3") { state.pageSettingsId = page.id }
            if index > 0 {
                Button("앞으로 이동", systemImage: "arrow.up") {
                    state.edit { $0.movePages(in: profile.id, from: IndexSet(integer: index), to: index - 1) }
                }
            }
            if index < pages.count - 1 {
                Button("뒤로 이동", systemImage: "arrow.down") {
                    state.edit { $0.movePages(in: profile.id, from: IndexSet(integer: index), to: index + 2) }
                }
            }
            if pages.count > 1 {
                Button("페이지 삭제", systemImage: "trash", role: .destructive) {
                    state.edit { $0.removePage(page.id, from: profile.id) }
                    state.fixSelection()
                }
            }
        }
    }
}

struct PageTabBar: View {
    @Environment(\.deckStyle) private var deck
    @Environment(AppState.self) private var state

    var body: some View {
        let pages = state.activeProfile?.pages ?? []
        // 페이지가 5개를 넘으면 4개만 보이고 나머지는 "더 보기"에 둡니다.
        // 맨 앞의 "현재 앱" 탭까지 다섯 칸이 넘으면 페이지는 3개만 보이고 나머지는 "더 보기"에 둡니다.
        let visible = pages.count > 4 ? Array(pages.prefix(3)) : pages
        let overflow = pages.count > 4 ? Array(pages.dropFirst(3)) : []
        HStack {
            if !state.isEditing { CurrentAppTab(compact: true) }
            ForEach(visible) { page in
                let selected = !state.showingCurrent && page.id == state.selectedPage?.id
                Button { state.select(page: page) } label: {
                    VStack(spacing: 2) {
                        Image(systemName: page.symbol)
                        Text(page.name).font(.caption2).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(selected ? deck.accent : .secondary)
                }
                .buttonStyle(.plain)
                .contextMenu { PageMenu(page: page) }
            }
            if !overflow.isEmpty {
                let selectedInOverflow = !state.showingCurrent && overflow.contains { $0.id == state.selectedPage?.id }
                Menu {
                    ForEach(overflow) { page in
                        if state.isEditing {
                            // 편집 중에는 "더 보기" 안의 페이지도 설정, 순서, 삭제를 할 수 있게 합니다.
                            Menu(page.name) {
                                Button("열기", systemImage: page.symbol) { state.select(page: page) }
                                PageMenu(page: page)
                            }
                        } else {
                            Button(page.name, systemImage: page.symbol) { state.select(page: page) }
                        }
                    }
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "ellipsis.circle")
                        Text("더 보기").font(.caption2)
                    }
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(selectedInOverflow ? deck.accent : .secondary)
                }
            }
            if state.isEditing, let profile = state.activeProfile {
                Button {
                    let count = profile.pages.count + 1
                    state.edit { _ = $0.addPage(to: profile.id, name: "페이지 \(count)") }
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "plus.rectangle.on.rectangle")
                        Text("페이지 추가").font(.caption2)
                    }
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(deck.accent)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 8)
        .background(deck.panel)
    }
}
