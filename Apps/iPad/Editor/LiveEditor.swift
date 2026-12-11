import SwiftUI
import ZeroDeckKit

/// 편집 화면의 실시간 표시 초안(맥 에이전트 1.0.17 이상에서만 보임)
struct LiveDraft: Equatable {
    enum Kind: String, CaseIterable, Identifiable {
        case none, command, shortcut, ai, toggle
        var id: String { rawValue }
        var label: String {
            switch self {
            case .none: "없음"
            case .command: "명령 결과"
            case .shortcut: "단축어 결과"
            case .ai: "AI 작업 상태"
            case .toggle: "켜짐 상태"
            }
        }
    }

    var kind: Kind = .none
    var shell = ""
    var intervalSec = LiveSource.defaultIntervalSec
    var shortcutName = ""
    var aiSource: AISource = .claudeCode
    var aiProject = ""
    var toggle: ToggleKind = .micMute

    init() {}

    init(_ live: LiveSource?) {
        guard let live else { return }
        intervalSec = live.clampedIntervalSec
        switch live.kind {
        case .command(let s): kind = .command; shell = s
        case .shortcut(let n): kind = .shortcut; shortcutName = n
        case .aiSessions(let source, let project): kind = .ai; aiSource = source; aiProject = project ?? ""
        case .toggle(let t): kind = .toggle; toggle = t
        }
    }

    func build() -> LiveSource? {
        switch kind {
        case .none: nil
        case .command: LiveSource(kind: .command(shell: shell.trimmingCharacters(in: .whitespacesAndNewlines)), intervalSec: intervalSec)
        case .shortcut: LiveSource(kind: .shortcut(name: shortcutName), intervalSec: intervalSec)
        case .ai:
            LiveSource(kind: .aiSessions(source: aiSource,
                                         project: aiProject.trimmingCharacters(in: .whitespaces).isEmpty ? nil : aiProject))
        case .toggle: LiveSource(kind: .toggle(toggle))
        }
    }

    var validationMessage: String? {
        guard let live = build() else { return nil }
        do {
            try live.validate()
            return nil
        } catch {
            return kind == .command ? "실행할 명령을 입력해 주세요." : "단축어를 골라 주세요."
        }
    }

    /// 예전 아이패드에서 누를 때 실행할 기본 동작(AI 작업 상태, 켜짐 상태만)
    func fallbackAction(nabyBundleId: String?) -> Action? {
        build()?.fallbackAction(nabyBundleId: nabyBundleId)
    }

    /// 이름과 기호 제안(AI 작업 상태, 켜짐 상태)
    var suggestedTitle: String? {
        switch kind {
        case .ai:
            let name = (aiProject as NSString).lastPathComponent
            return name.isEmpty ? "AI 작업" : name
        case .toggle: return toggle.label
        default: return nil
        }
    }

    var symbol: String {
        switch kind {
        case .none, .command: "terminal"
        case .shortcut: "square.stack.3d.up"
        case .ai: "sparkles"
        case .toggle: toggle.symbol
        }
    }
}

/// "실시간 표시" 구역
struct LiveEditor: View {
    @Environment(AppState.self) private var state
    @Binding var draft: LiveDraft

    var body: some View {
        Section {
            Picker("실시간 표시", selection: $draft.kind) {
                ForEach(LiveDraft.Kind.allCases) { Text($0.label).tag($0) }
            }
            switch draft.kind {
            case .none:
                EmptyView()
            case .command:
                TextField("맥에서 실행할 명령(예: date +%H:%M)", text: $draft.shell, axis: .vertical)
                    .lineLimit(1...4)
                    .font(.callout.monospaced())
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                intervalStepper
            case .shortcut:
                if state.catalogShortcuts.isEmpty {
                    TextField("단축어 이름", text: $draft.shortcutName)
                } else {
                    Picker("단축어", selection: $draft.shortcutName) {
                        Text("선택").tag("")
                        ForEach(state.catalogShortcuts, id: \.self) { Text($0).tag($0) }
                    }
                }
                intervalStepper
            case .ai:
                Picker("대상", selection: $draft.aiSource) {
                    ForEach(AISource.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                Picker("프로젝트", selection: $draft.aiProject) {
                    Text("모든 프로젝트").tag("")
                    ForEach(projects, id: \.self) { Text(($0 as NSString).lastPathComponent).tag($0) }
                }
            case .toggle:
                Picker("종류", selection: $draft.toggle) {
                    ForEach(ToggleKind.allCases, id: \.self) { Label($0.label, systemImage: $0.symbol).tag($0) }
                }
            }
            if let message = draft.validationMessage {
                Text(message).font(.footnote).foregroundStyle(.orange)
            }
        } header: {
            Text("실시간 표시")
        } footer: {
            Text(footer)
        }
    }

    private var intervalStepper: some View {
        Stepper("갱신 간격 \(intervalText)", value: $draft.intervalSec, in: LiveSource.intervalRange,
                step: draft.intervalSec >= 300 ? 60 : (draft.intervalSec >= 60 ? 30 : 5))
    }

    private var intervalText: String {
        draft.intervalSec >= 60 && draft.intervalSec % 60 == 0 ? "\(draft.intervalSec / 60)분" : "\(draft.intervalSec)초"
    }

    /// 지금 세션의 작업 폴더(고른 값이 목록에 없어도 넣음)
    private var projects: [String] {
        var list = (state.live?.ai?.sessions ?? []).filter { $0.matches(source: draft.aiSource) }.compactMap(\.project)
        if !draft.aiProject.isEmpty { list.append(draft.aiProject) }
        return Array(Set(list)).sorted()
    }

    private var footer: String {
        switch draft.kind {
        case .none: "버튼에 맥의 값을 실시간으로 보여 줍니다. 예전 버전 아이패드에서는 아래 동작만 실행합니다."
        case .command, .shortcut: "맥에서 정한 간격으로 실행해 결과 첫 줄을 보여 줍니다(한 번 실행은 10초까지). 길게 누르면 전체 결과와 새로 고침이 나옵니다. 누르면 아래 동작을 실행합니다."
        case .ai: "Claude Code, naby 작업 상태를 확인 대기, 작업 중, 쉬는 중으로 보여 줍니다. 누르면 작업 중인 앱(터미널, naby)을 앞으로 가져옵니다. 확인 대기 응답은 맥 터미널에서 합니다. 아래 동작은 예전 버전 아이패드에서 쓰입니다."
        case .toggle: draft.toggle == .camera
            ? "어떤 앱이든 맥 카메라를 쓰는 동안 켜짐으로 표시합니다. 누르면 아래 동작을 실행합니다."
            : "켜져 있으면 테두리가 빛나고, 누르면 맥에서 켜고 끕니다. 아래 동작은 예전 버전 아이패드에서 쓰입니다."
        }
    }
}
