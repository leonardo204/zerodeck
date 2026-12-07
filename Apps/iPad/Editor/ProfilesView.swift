import SwiftUI
import ZeroDeckKit

/// 프로필 관리: 추가, 이름 변경, 연결할 맥 앱, 기본 프로필, 자동 전환
struct ProfilesView: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("앞에 있는 맥 앱에 맞춰 프로필 자동 전환", isOn: Binding(
                        get: { state.config.autoSwitch },
                        set: { v in state.edit { $0.autoSwitch = v } }))
                } footer: {
                    Text("프로필에 연결한 앱이 맥에서 앞에 오면 그 프로필로 바뀝니다. 연결된 프로필이 없는 앱이면 기본 프로필을 보여 줍니다.")
                }
                Section("프로필") {
                    ForEach(state.config.profiles) { profile in
                        NavigationLink {
                            ProfileDetailView(profileId: profile.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(profile.name)
                                    if profile.id == state.config.defaultProfileId {
                                        Text("기본").font(.caption2.weight(.semibold))
                                            .padding(.horizontal, 6).padding(.vertical, 2)
                                            .background(Color.deckLit.opacity(0.2), in: Capsule())
                                    }
                                }
                                Text(profile.bundleIds.isEmpty ? "연결된 앱 없음"
                                     : profile.bundleIds.map(state.appName).joined(separator: ", "))
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                    Button("프로필 추가", systemImage: "plus") {
                        let n = state.config.profiles.count + 1
                        state.edit { _ = $0.addProfile(name: "프로필 \(n)") }
                    }
                }
            }
            .navigationTitle("프로필 관리")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("닫기") { dismiss() } }
            }
        }
        .tint(.deckLit)
        .onDisappear { state.fixSelection() }
    }
}

struct ProfileDetailView: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    let profileId: UUID
    @State private var query = ""

    private var profile: Profile? { state.config.profiles.first { $0.id == profileId } }

    var body: some View {
        if let profile {
            Form {
                Section("이름") {
                    TextField("프로필 이름", text: Binding(
                        get: { profile.name },
                        set: { v in state.edit { $0.updateProfile(profileId) { $0.name = v } } }))
                }
                Section {
                    if profile.id == state.config.defaultProfileId {
                        Label("기본 프로필입니다", systemImage: "checkmark.seal")
                    } else {
                        Button("기본 프로필로 지정") { state.edit { $0.defaultProfileId = profileId } }
                    }
                }
                Section {
                    TextField("앱 검색", text: $query)
                    let apps = query.isEmpty ? state.catalogApps
                        : state.catalogApps.filter { $0.name.localizedCaseInsensitiveContains(query) }
                    if state.catalogApps.isEmpty {
                        Text("맥에서 앱 목록을 받지 못했습니다.").foregroundStyle(.secondary)
                    }
                    ForEach(apps) { app in
                        let on = profile.bundleIds.contains(app.bundleId)
                        Button {
                            state.edit { config in
                                config.updateProfile(profileId) { p in
                                    if on { p.bundleIds.removeAll { $0 == app.bundleId } } else { p.bundleIds.append(app.bundleId) }
                                }
                            }
                        } label: {
                            HStack {
                                Text(app.name).foregroundStyle(.primary)
                                Spacer()
                                if on { Image(systemName: "checkmark").foregroundStyle(Color.deckLit) }
                            }
                        }
                    }
                } header: {
                    Text("연결할 맥 앱(\(profile.bundleIds.count)개)")
                } footer: {
                    Text("한 앱은 한 프로필에만 연결됩니다. 다른 프로필에 연결된 앱을 고르면 그 프로필에서 빠집니다.")
                }
                if profile.id != state.config.defaultProfileId {
                    Section {
                        Button("프로필 삭제", role: .destructive) {
                            state.edit { $0.removeProfile(profileId) }
                            state.fixSelection()
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(profile.name)
        }
    }
}

/// 페이지 이름, 아이콘, 배치 설정
struct PageSettingsView: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    let pageId: UUID

    private var profileId: UUID? { state.activeProfile?.id }
    private var page: Page? { profileId.flatMap { state.config.page($0, pageId) } }

    static let pageSymbols = ["square.grid.3x3", "square.grid.2x2", "play.circle", "gearshape", "globe",
                              "folder", "terminal", "paintbrush", "film", "gamecontroller", "music.note",
                              "keyboard", "lightbulb", "star", "briefcase", "house"]

    var body: some View {
        NavigationStack {
            if let page, let profileId {
                Form {
                    Section("이름") {
                        TextField("페이지 이름", text: Binding(
                            get: { page.name },
                            set: { v in state.edit { $0.updatePage(profileId, pageId) { $0.name = v } } }))
                    }
                    Section("아이콘") {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 8), spacing: 12) {
                            ForEach(Self.pageSymbols, id: \.self) { name in
                                Image(systemName: name)
                                    .font(.title3)
                                    .frame(width: 36, height: 36)
                                    .background(page.symbol == name ? Color.deckLit.opacity(0.25) : .clear,
                                                in: RoundedRectangle(cornerRadius: 8))
                                    .onTapGesture { state.edit { $0.updatePage(profileId, pageId) { $0.symbol = name } } }
                            }
                        }
                    }
                    Section {
                        let isAuto = page.layout == .auto
                        Picker("배치", selection: Binding(
                            get: { isAuto },
                            set: { auto in state.edit { $0.updatePage(profileId, pageId) {
                                $0.layout = auto ? .auto : .fixed(columns: 5, rows: 3) } } })) {
                            Text("화면 크기에 맞춤").tag(true)
                            Text("열과 행 지정").tag(false)
                        }
                        .pickerStyle(.segmented)
                        if case .fixed(let c, let r) = page.layout {
                            Stepper("열 \(c)", value: Binding(get: { c }, set: { v in
                                state.edit { $0.updatePage(profileId, pageId) { $0.layout = .fixed(columns: v, rows: r) } }
                            }), in: 2...10)
                            Stepper("행 \(r)", value: Binding(get: { r }, set: { v in
                                state.edit { $0.updatePage(profileId, pageId) { $0.layout = .fixed(columns: c, rows: v) } }
                            }), in: 1...8)
                        }
                    } header: {
                        Text("배치")
                    } footer: {
                        Text("열과 행을 지정했는데 화면이 좁아 버튼이 너무 작아지면 자동 배치로 표시합니다.")
                    }
                }
                .navigationTitle("페이지 설정")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("닫기") { dismiss() } }
                }
            }
        }
        .tint(.deckLit)
    }
}
