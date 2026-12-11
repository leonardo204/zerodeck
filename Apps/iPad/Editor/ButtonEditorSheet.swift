import PhotosUI
import SwiftUI
import ZeroDeckKit

/// 버튼(또는 폴더) 설정 시트(설계서 8절 화면 목록)
struct ButtonEditorSheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    let target: EditorTarget

    @State private var isFolder = false
    @State private var title = ""
    @State private var icon: Icon = .symbol("star.fill")
    @State private var colorIndex = 1
    @State private var draft = ActionDraft()
    @State private var binding: BindingKind = .none
    @State private var bindingApp = ""
    @State private var titleEdited = false
    @State private var liveDraft = LiveDraft()
    /// 편집 전 실시간 표시(맥이 지원하지 않을 때 그대로 둠)
    @State private var originalLive: LiveSource?
    @State private var loaded = false

    enum BindingKind: String, CaseIterable, Identifiable {
        case none, muted, playing, appRunning
        var id: String { rawValue }
        var label: String {
            switch self {
            case .none: "없음"
            case .muted: "음소거 중"
            case .playing: "재생 중"
            case .appRunning: "앱 실행 중"
            }
        }
    }

    private var isNew: Bool { if case .new = target { true } else { false } }
    private var canBeFolder: Bool { target.container.folderId == nil }

    var body: some View {
        NavigationStack {
            Form {
                if isNew && canBeFolder {
                    Picker("종류", selection: $isFolder) {
                        Text("버튼").tag(false)
                        Text("폴더").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    HStack {
                        Spacer()
                        PreviewKey(title: title, icon: icon, colorIndex: colorIndex)
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                }
                Section("모양") {
                    TextField("이름", text: $title)
                        .onChange(of: title) { _, _ in if loaded { titleEdited = true } }
                    IconPicker(icon: $icon)
                    ColorGrid(selection: $colorIndex)
                }
                if !isFolder, state.liveSupported {
                    LiveEditor(draft: $liveDraft)
                }
                if !isFolder {
                    ActionEditor(draft: $draft)
                    Section {
                        Picker("켜진 상태 표시", selection: $binding) {
                            ForEach(BindingKind.allCases) { Text($0.label).tag($0) }
                        }
                        if binding == .appRunning {
                            AppPicker(title: "앱", bundleId: $bindingApp, allowNone: false)
                        }
                    } footer: {
                        Text("조건이 맞으면 버튼 테두리가 청록색으로 빛납니다.")
                    }
                    Section {
                        Button("지금 시험 실행", systemImage: "play.circle") { state.testRun(draft.build()) }
                            .disabled(draft.validationMessage != nil || draft.kind == .page)
                    } footer: {
                        Text("저장하지 않고 맥에서 한 번 실행해 봅니다.")
                    }
                }
                if !isNew {
                    Section {
                        Button("삭제", role: .destructive) {
                            if case .edit(let item, let c) = target {
                                state.edit { $0.removeItem(id: item.id, in: c) }
                            }
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(isNew ? "새 \(isFolder ? "폴더" : "버튼")" : (isFolder ? "폴더 설정" : "버튼 설정"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장") { save(); dismiss() }
                        .disabled((!isFolder && (draft.validationMessage != nil || liveInvalid)) || icon == .image(sha256: ""))
                }
            }
            .onChange(of: liveDraft) { old, new in
                guard loaded, !isFolder else { return }
                // AI 작업 상태와 켜짐 상태는 예전 아이패드용 기본 동작을 채웁니다.
                let changedTarget = old.kind != new.kind || old.aiSource != new.aiSource || old.toggle != new.toggle
                if changedTarget, let fallback = new.fallbackAction(nabyBundleId: state.live?.ai?.nabyBundleId) {
                    draft = ActionDraft(fallback)
                }
                if !titleEdited, let suggested = new.suggestedTitle {
                    title = suggested
                    icon = .symbol(new.symbol)
                }
            }
            .onChange(of: draft) { _, newValue in
                guard !titleEdited, !isFolder else { return }
                if let suggested = liveDraft.suggestedTitle {
                    title = suggested
                    icon = .symbol(liveDraft.symbol)
                    return
                }
                title = newValue.suggestedTitle(appName: state.appName)
                if newValue.kind == .appOpen || newValue.kind == .appQuit, !newValue.bundleId.isEmpty {
                    icon = .appIcon(bundleId: newValue.bundleId)
                    Task { await state.ensureAssets(extraBundleIds: [newValue.bundleId]) }
                } else if case .appIcon = icon {
                    icon = .symbol(newValue.kind.symbol)
                }
            }
        }
        .tint(.deckLit)
        .onAppear(perform: load)
    }

    private var liveInvalid: Bool { state.liveSupported && liveDraft.validationMessage != nil }

    private func load() {
        defer { DispatchQueue.main.async { loaded = true } }
        guard case .edit(let item, _) = target else {
            draft.kind = .hotkey
            title = draft.suggestedTitle(appName: state.appName)
            icon = .symbol("command")
            return
        }
        titleEdited = true
        switch item {
        case .button(let b):
            title = b.title; icon = b.icon; colorIndex = b.style.colorIndex
            draft = ActionDraft(b.action)
            liveDraft = LiveDraft(b.live)
            originalLive = b.live
            switch b.stateBinding {
            case .none: binding = .none
            case .muted?: binding = .muted
            case .playing?: binding = .playing
            case .appRunning(let id)?: binding = .appRunning; bindingApp = id
            }
        case .folder(let f):
            isFolder = true; title = f.title; icon = f.icon; colorIndex = f.style.colorIndex
        case .spacer:
            break
        }
    }

    private func save() {
        let c = target.container
        let existingId: UUID? = if case .edit(let item, _) = target { item.id } else { nil }
        let item: DeckItem
        if isFolder {
            item = .folder(Folder(id: existingId ?? UUID(), title: title.isEmpty ? "폴더" : title, icon: icon,
                                  style: ButtonStyle(colorIndex: colorIndex), items: []))
        } else {
            let stateBinding: StateBinding? = switch binding {
            case .none: nil
            case .muted: .muted
            case .playing: .playing
            case .appRunning: bindingApp.isEmpty ? nil : .appRunning(bundleId: bindingApp)
            }
            item = .button(DeckButton(id: existingId ?? UUID(), title: title, icon: icon,
                                      style: ButtonStyle(colorIndex: colorIndex), action: draft.build(),
                                      stateBinding: stateBinding,
                                      live: state.liveSupported ? liveDraft.build() : originalLive))
        }
        switch target {
        case .new(let slot, _):
            state.edit { _ = $0.place(item, atSlot: slot, in: c) }
        case .edit:
            state.edit { $0.replaceItem(item, in: c) }
        }
    }
}

struct PreviewKey: View {
    let title: String
    let icon: Icon
    let colorIndex: Int

    var body: some View {
        let rgb = Palette.color(at: colorIndex)
        let fg: Color = Palette.prefersDarkText(on: rgb) ? .black : .white
        VStack(spacing: 8) {
            IconView(icon: icon, size: 44).foregroundStyle(fg)
            Text(title.isEmpty ? "이름 없음" : title)
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(fg).lineLimit(2)
                .multilineTextAlignment(.center)
        }
        .padding(8)
        .frame(width: 120, height: 120)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Color(rgb: rgb)))
    }
}

struct ColorGrid: View {
    @Binding var selection: Int

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 6), spacing: 10) {
            ForEach(Palette.colors.indices, id: \.self) { i in
                Circle()
                    .fill(Color(rgb: Palette.colors[i]))
                    .frame(height: 34)
                    .overlay(Circle().strokeBorder(selection == i ? Color.deckLit : Color.white.opacity(0.15),
                                                   lineWidth: selection == i ? 3 : 1))
                    .onTapGesture { selection = i }
                    .accessibilityLabel(Palette.names[i])
                    .accessibilityAddTraits(selection == i ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(.vertical, 4)
    }
}

/// 아이콘 고르기: SF Symbols(기호), 맥 앱 아이콘, 사진, 없음
struct IconPicker: View {
    @Environment(AppState.self) private var state
    @Binding var icon: Icon
    @State private var query = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var uploading = false

    static let symbols = [
        "star.fill", "heart.fill", "bolt.fill", "flame.fill", "command", "keyboard", "terminal", "globe",
        "safari", "envelope.fill", "message.fill", "phone.fill", "video.fill", "mic.fill", "mic.slash.fill",
        "speaker.wave.3.fill", "speaker.slash.fill", "play.fill", "pause.fill", "playpause.fill",
        "forward.fill", "backward.fill", "music.note", "headphones", "camera.fill", "camera.viewfinder",
        "photo", "folder.fill", "doc.fill", "doc.text", "trash.fill", "square.and.arrow.up", "link",
        "lock.fill", "lock.open.fill", "moon.fill", "sun.max.fill", "lightbulb.fill", "power",
        "gearshape.fill", "wrench.and.screwdriver.fill", "hammer.fill", "paintbrush.fill", "pencil",
        "scissors", "magnifyingglass", "plus", "minus", "xmark", "checkmark", "arrow.clockwise",
        "arrow.uturn.backward", "rectangle.3.group", "macwindow", "menubar.dock.rectangle",
        "rectangle.split.2x1", "sidebar.left", "app.badge", "calendar", "clock.fill", "timer",
        "cup.and.saucer.fill", "gamecontroller.fill", "cart.fill", "chart.bar.fill", "list.bullet",
        "text.bubble.fill", "person.fill", "person.2.fill", "house.fill", "airplane", "car.fill"
    ]

    private enum Mode: String { case symbol, app, photo, none }

    private var mode: Mode {
        switch icon {
        case .symbol: .symbol
        case .appIcon: .app
        case .image: .photo
        case .none: .none
        }
    }

    var body: some View {
        Picker("아이콘", selection: Binding(get: { mode }, set: { m in
            switch m {
            case .symbol: icon = .symbol("star.fill")
            case .app: icon = .appIcon(bundleId: state.catalogApps.first?.bundleId ?? "com.apple.finder")
            case .photo: icon = .image(sha256: "")
            case .none: icon = .none
            }
        })) {
            Text("기호").tag(Mode.symbol)
            Text("맥 앱 아이콘").tag(Mode.app)
            Text("사진").tag(Mode.photo)
            Text("없음").tag(Mode.none)
        }
        .pickerStyle(.segmented)
        switch icon {
        case .symbol(let current):
            TextField("기호 이름 직접 입력(예: bolt.fill)", text: $query)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .onSubmit { if UIImage(systemName: query) != nil { icon = .symbol(query) } }
            let list = query.isEmpty ? Self.symbols : Self.symbols.filter { $0.contains(query.lowercased()) }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 8), spacing: 12) {
                ForEach(list, id: \.self) { name in
                    Image(systemName: name)
                        .font(.title3)
                        .frame(width: 36, height: 36)
                        .background(current == name ? Color.deckLit.opacity(0.25) : .clear,
                                    in: RoundedRectangle(cornerRadius: 8))
                        .onTapGesture { icon = .symbol(name) }
                        .accessibilityLabel(name)
                }
            }
            .padding(.vertical, 4)
        case .appIcon:
            AppPicker(title: "앱", bundleId: Binding(get: {
                if case .appIcon(let id) = icon { id } else { "" }
            }, set: { icon = .appIcon(bundleId: $0) }), allowNone: false)
                .onChange(of: icon) { _, newIcon in
                    // 저장 전이라도 고른 앱의 아이콘을 바로 받아 미리보기에 보여 줍니다.
                    if case .appIcon(let id) = newIcon { Task { await state.ensureAssets(extraBundleIds: [id]) } }
                }
        case .image(let sha):
            PhotosPicker(selection: $photoItem, matching: .images) {
                Label(sha.isEmpty ? "사진 고르기" : "다른 사진 고르기", systemImage: "photo.on.rectangle")
            }
            if uploading { ProgressView("맥에 올리는 중") }
            Text("가운데를 정사각형으로 잘라 256px로 줄인 뒤 맥에 저장합니다.")
                .font(.caption).foregroundStyle(.secondary)
                .onChange(of: photoItem) { _, item in
                    guard let item else { return }
                    uploading = true
                    Task {
                        defer { uploading = false }
                        if let data = try? await item.loadTransferable(type: Data.self),
                           let newSha = await state.uploadImage(data) {
                            icon = .image(sha256: newSha)
                        }
                    }
                }
        case .none:
            EmptyView()
        }
    }
}
