import SwiftUI
import ZeroDeckKit

/// 동작 종류별 입력 항목
struct ActionEditor: View {
    @Environment(AppState.self) private var state
    @Binding var draft: ActionDraft
    var allowSequence = true

    static let specialKeys = ["return", "tab", "space", "delete", "escape", "left", "right", "up", "down",
                              "pageup", "pagedown", "home", "end", "forwarddelete"] + (1...20).map { "f\($0)" }

    var body: some View {
        Section("동작") {
            Picker("종류", selection: $draft.kind) {
                ForEach(ActionDraft.Kind.allCases.filter { allowSequence || $0 != .sequence }) { kind in
                    Label(kind.label, systemImage: kind.symbol).tag(kind)
                }
            }
            fields
            if let message = draft.validationMessage {
                Text(message).font(.footnote).foregroundStyle(.orange)
            }
        }
        if draft.kind == .sequence {
            sequenceSection
        }
    }

    @ViewBuilder private var fields: some View {
        switch draft.kind {
        case .hotkey:
            Picker("키", selection: $draft.key) {
                ForEach(Array("abcdefghijklmnopqrstuvwxyz0123456789").map(String.init), id: \.self) {
                    Text($0.uppercased()).tag($0)
                }
                ForEach(Array("-=[];',./`\\").map(String.init), id: \.self) { Text($0).tag($0) }
                ForEach(Self.specialKeys, id: \.self) { Text(KeyCodes.displayName(for: $0)).tag($0) }
            }
            ForEach(KeyModifier.allCases, id: \.self) { m in
                Toggle(m.label, isOn: Binding(get: { draft.modifiers.contains(m) },
                                              set: { on in if on { draft.modifiers.insert(m) } else { draft.modifiers.remove(m) } }))
            }
            targetFields
        case .text:
            TextField("입력할 글자", text: $draft.text, axis: .vertical)
                .lineLimit(2...6)
            Picker("입력 방식", selection: $draft.textMethod) {
                Text("직접 입력(기본)").tag(TextInputMethod.unicode)
                Text("붙여넣기").tag(TextInputMethod.paste)
            }
            targetFields
        case .appOpen, .appQuit:
            AppPicker(title: "앱", bundleId: $draft.bundleId, allowNone: false)
        case .openURL:
            TextField("https://", text: $draft.url)
                .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
        case .openPath:
            TextField("~/Downloads", text: $draft.path)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
        case .media:
            Picker("명령", selection: $draft.media) {
                ForEach(MediaCommand.allCases, id: \.self) { Text($0.label).tag($0) }
            }
        case .volume:
            Picker("명령", selection: $draft.volumeKind) {
                ForEach(ActionDraft.VolumeKind.allCases) { Text($0.label).tag($0) }
            }
            if draft.volumeKind == .up || draft.volumeKind == .down {
                Stepper("단계 \(draft.volumeStep)", value: $draft.volumeStep, in: 1...50)
            }
            if draft.volumeKind == .set {
                Stepper("볼륨 \(draft.volumeValue)", value: $draft.volumeValue, in: 0...100, step: 5)
            }
        case .shortcut:
            if state.catalogShortcuts.isEmpty {
                TextField("단축어 이름", text: $draft.shortcutName)
            } else {
                Picker("단축어", selection: $draft.shortcutName) {
                    Text("선택").tag("")
                    ForEach(state.catalogShortcuts, id: \.self) { Text($0).tag($0) }
                }
            }
        case .appleScript:
            TextField("tell application \"Finder\" to activate", text: $draft.script, axis: .vertical)
                .font(.system(.body, design: .monospaced))
                .lineLimit(3...10)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            Text("맥 메뉴 막대 창에서 \"스크립트 동작 허용\"이 켜져 있어야 실행됩니다.")
                .font(.caption).foregroundStyle(.secondary)
        case .shell:
            TextField("open -a Terminal", text: $draft.shellCommand, axis: .vertical)
                .font(.system(.body, design: .monospaced))
                .lineLimit(1...6)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            Stepper("제한 시간 \(draft.shellTimeout)초", value: $draft.shellTimeout, in: 1...120)
        case .system:
            Picker("명령", selection: $draft.system) {
                ForEach(SystemCommand.allCases, id: \.self) { Text($0.label).tag($0) }
            }
        case .sequence:
            Text("아래에서 단계를 추가합니다.").foregroundStyle(.secondary)
        case .page:
            Picker("페이지", selection: $draft.pageId) {
                Text("선택").tag(UUID?.none)
                ForEach(state.activeProfile?.pages ?? []) { Text($0.name).tag(Optional($0.id)) }
            }
        }
    }

    @ViewBuilder private var targetFields: some View {
        AppPicker(title: "대상 앱", bundleId: $draft.targetBundleId, allowNone: true)
        if !draft.targetBundleId.isEmpty {
            Toggle("실행 후 원래 앱으로 돌아가기", isOn: $draft.returnToPrevious)
        }
        Text(draft.targetBundleId.isEmpty
             ? "대상 앱을 고르지 않으면 지금 맥에서 앞에 있는 앱에 보냅니다."
             : "대상 앱을 먼저 앞으로 불러온 뒤 보냅니다. 앞으로 오지 않으면 보내지 않습니다.")
            .font(.caption).foregroundStyle(.secondary)
    }

    private var sequenceSection: some View {
        Section {
            ForEach($draft.steps) { $step in
                VStack(alignment: .leading, spacing: 8) {
                    stepHeader(step.id)
                    Picker("단계", selection: $step.draft.kind) {
                        ForEach(ActionDraft.Kind.allCases.filter { $0 != .sequence && $0 != .page }) {
                            Text($0.label).tag($0)
                        }
                    }
                    StepFields(draft: $step.draft)
                    Stepper("앞 단계 후 대기 \(step.delayMs)ms", value: $step.delayMs, in: 0...10_000, step: 100)
                }
            }
            .onDelete { draft.steps.remove(atOffsets: $0) }
            if draft.steps.count < Action.maxSequenceSteps {
                Button("단계 추가", systemImage: "plus") {
                    var d = ActionDraft()
                    d.kind = .hotkey
                    draft.steps.append(.init(draft: d, delayMs: draft.steps.isEmpty ? 0 : 200))
                }
            }
        } header: {
            Text("연속 동작 단계(\(draft.steps.count)/\(Action.maxSequenceSteps))")
        } footer: {
            Text("위로, 아래로 버튼으로 실행 순서를 바꿉니다. 단계를 지우려면 휴지통 버튼을 누르거나 왼쪽으로 밉니다.")
        }
    }

    /// 단계 번호와 순서 변경, 삭제 버튼.
    /// 목록 한 줄에 버튼이 여럿이면 줄 전체가 한 버튼처럼 눌리므로 borderless 스타일로 따로 눌리게 합니다.
    private func stepHeader(_ id: UUID) -> some View {
        let index = draft.steps.firstIndex { $0.id == id } ?? 0
        let count = draft.steps.count
        return HStack(spacing: 18) {
            Text("\(index + 1)단계").font(.subheadline.weight(.semibold))
            Spacer()
            Button {
                moveStep(at: index, by: -1)
            } label: {
                Image(systemName: "arrow.up")
            }
            .disabled(index == 0)
            .accessibilityLabel("위로")
            Button {
                moveStep(at: index, by: 1)
            } label: {
                Image(systemName: "arrow.down")
            }
            .disabled(index >= count - 1)
            .accessibilityLabel("아래로")
            Button(role: .destructive) {
                if draft.steps.indices.contains(index) { draft.steps.remove(at: index) }
            } label: {
                Image(systemName: "trash")
            }
            .accessibilityLabel("단계 삭제")
        }
        .buttonStyle(.borderless)
        .font(.body.weight(.medium))
    }

    private func moveStep(at index: Int, by offset: Int) {
        let target = index + offset
        guard draft.steps.indices.contains(index), draft.steps.indices.contains(target) else { return }
        withAnimation { draft.steps.swapAt(index, target) }
    }
}

/// 연속 동작 단계 안의 간단한 입력 항목
struct StepFields: View {
    @Binding var draft: ActionDraft

    var body: some View {
        switch draft.kind {
        case .hotkey:
            HStack {
                TextField("키", text: $draft.key).frame(width: 80)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                ForEach([KeyModifier.control, .option, .shift, .cmd], id: \.self) { m in
                    Toggle(String(m.label.prefix(1)), isOn: Binding(
                        get: { draft.modifiers.contains(m) },
                        set: { on in if on { draft.modifiers.insert(m) } else { draft.modifiers.remove(m) } }))
                        .toggleStyle(.button)
                }
            }
            AppPicker(title: "대상 앱", bundleId: $draft.targetBundleId, allowNone: true)
        case .text:
            TextField("입력할 글자", text: $draft.text)
        case .appOpen, .appQuit:
            AppPicker(title: "앱", bundleId: $draft.bundleId, allowNone: false)
        case .openURL:
            TextField("https://", text: $draft.url).textInputAutocapitalization(.never)
        case .openPath:
            TextField("~/", text: $draft.path).textInputAutocapitalization(.never)
        case .media:
            Picker("명령", selection: $draft.media) {
                ForEach(MediaCommand.allCases, id: \.self) { Text($0.label).tag($0) }
            }
        case .volume:
            Picker("명령", selection: $draft.volumeKind) {
                ForEach(ActionDraft.VolumeKind.allCases) { Text($0.label).tag($0) }
            }
        case .shortcut:
            TextField("단축어 이름", text: $draft.shortcutName)
        case .appleScript:
            TextField("AppleScript", text: $draft.script).font(.system(.body, design: .monospaced))
        case .shell:
            TextField("셸 명령", text: $draft.shellCommand).font(.system(.body, design: .monospaced))
                .textInputAutocapitalization(.never)
        case .system:
            Picker("명령", selection: $draft.system) {
                ForEach(SystemCommand.allCases, id: \.self) { Text($0.label).tag($0) }
            }
        case .sequence, .page:
            EmptyView()
        }
    }
}

/// 맥에 설치된 앱 고르기
struct AppPicker: View {
    @Environment(AppState.self) private var state
    let title: String
    @Binding var bundleId: String
    let allowNone: Bool

    var body: some View {
        if state.catalogApps.isEmpty {
            TextField("\(title) 번들 식별자(예: com.apple.Safari)", text: $bundleId)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
        } else {
            Picker(title, selection: $bundleId) {
                Text(allowNone ? "없음" : "선택").tag("")
                Text("기본 브라우저(맥에서 정한 브라우저)").tag(ActionTarget.defaultBrowser)
                if !bundleId.isEmpty, bundleId != ActionTarget.defaultBrowser,
                   !state.catalogApps.contains(where: { $0.bundleId == bundleId }) {
                    Text(bundleId).tag(bundleId)
                }
                ForEach(state.catalogApps) { Text($0.name).tag($0.bundleId) }
            }
        }
    }
}
