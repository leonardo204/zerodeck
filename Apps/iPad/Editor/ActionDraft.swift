import Foundation
import ZeroDeckKit

/// 편집 화면에서 다루는 동작 초안. 종류를 바꿔도 입력값을 유지하고, 저장할 때 Action으로 만듭니다.
struct ActionDraft: Equatable {
    enum Kind: String, CaseIterable, Identifiable {
        case hotkey, text, appOpen, appQuit, openURL, openPath, media, volume
        case shortcut, appleScript, shell, system, sequence, page

        var id: String { rawValue }

        var label: String {
            switch self {
            case .hotkey: "단축키"
            case .text: "글자 입력"
            case .appOpen: "앱 열기"
            case .appQuit: "앱 종료"
            case .openURL: "웹 주소 열기"
            case .openPath: "파일, 폴더 열기"
            case .media: "미디어 제어"
            case .volume: "볼륨"
            case .shortcut: "단축어 실행"
            case .appleScript: "AppleScript"
            case .shell: "셸 명령"
            case .system: "시스템"
            case .sequence: "연속 동작"
            case .page: "페이지 이동"
            }
        }

        var symbol: String {
            switch self {
            case .hotkey: "command"
            case .text: "character.cursor.ibeam"
            case .appOpen: "app.badge"
            case .appQuit: "xmark.app"
            case .openURL: "globe"
            case .openPath: "folder"
            case .media: "playpause"
            case .volume: "speaker.wave.2"
            case .shortcut: "square.stack.3d.up"
            case .appleScript: "applescript"
            case .shell: "terminal"
            case .system: "gearshape"
            case .sequence: "list.number"
            case .page: "rectangle.on.rectangle"
            }
        }
    }

    enum VolumeKind: String, CaseIterable, Identifiable {
        case up, down, set, toggleMute
        var id: String { rawValue }
        var label: String {
            switch self {
            case .up: "높이기"
            case .down: "낮추기"
            case .set: "값 지정"
            case .toggleMute: "음소거 켜기/끄기"
            }
        }
    }

    var kind: Kind = .hotkey
    var key = "c"
    var modifiers: Set<KeyModifier> = [.cmd]
    var targetBundleId = ""
    var returnToPrevious = false
    var text = ""
    var textMethod: TextInputMethod = .unicode
    var bundleId = ""
    var url = "https://"
    var path = "~/"
    var media: MediaCommand = .playPause
    var volumeKind: VolumeKind = .up
    var volumeStep = 6
    var volumeValue = 50
    var shortcutName = ""
    var script = ""
    var shellCommand = ""
    var shellTimeout = 30
    var system: SystemCommand = .screenshot
    var steps: [Step] = []
    var pageId: UUID?

    struct Step: Equatable, Identifiable {
        var id = UUID()
        var draft: ActionDraft
        var delayMs: Int
    }

    init() {}

    init(_ action: Action) {
        switch action {
        case .hotkey(let h):
            kind = .hotkey; key = h.key; modifiers = Set(h.modifiers)
            targetBundleId = h.target?.bundleId ?? ""; returnToPrevious = h.target?.returnToPrevious ?? false
        case .text(let t):
            kind = .text; text = t.text; textMethod = t.method
            targetBundleId = t.target?.bundleId ?? ""; returnToPrevious = t.target?.returnToPrevious ?? false
        case .appOpen(let id): kind = .appOpen; bundleId = id
        case .appQuit(let id): kind = .appQuit; bundleId = id
        case .openURL(let u): kind = .openURL; url = u
        case .openPath(let p): kind = .openPath; path = p
        case .media(let m): kind = .media; media = m
        case .volume(let v):
            kind = .volume
            switch v {
            case .up(let s): volumeKind = .up; volumeStep = s
            case .down(let s): volumeKind = .down; volumeStep = s
            case .set(let value): volumeKind = .set; volumeValue = value
            case .toggleMute: volumeKind = .toggleMute
            }
        case .shortcut(let name, _): kind = .shortcut; shortcutName = name
        case .appleScript(let src): kind = .appleScript; script = src
        case .shell(let cmd, let t): kind = .shell; shellCommand = cmd; shellTimeout = t ?? 30
        case .system(let c): kind = .system; system = c
        case .sequence(let s):
            kind = .sequence
            steps = s.map { Step(draft: ActionDraft($0.action), delayMs: $0.delayMs) }
        case .page(let id): kind = .page; pageId = id
        }
    }

    var target: ActionTarget? {
        targetBundleId.isEmpty ? nil : ActionTarget(bundleId: targetBundleId, returnToPrevious: returnToPrevious)
    }

    /// 순서를 고정한 수정 키 목록
    var orderedModifiers: [KeyModifier] {
        [KeyModifier.control, .option, .shift, .cmd, .fn].filter { modifiers.contains($0) }
    }

    func build() -> Action {
        switch kind {
        case .hotkey: .hotkey(Hotkey(key: key.lowercased(), modifiers: orderedModifiers, target: target))
        case .text: .text(TextInput(text: text, method: textMethod, target: target))
        case .appOpen: .appOpen(bundleId: bundleId)
        case .appQuit: .appQuit(bundleId: bundleId)
        case .openURL: .openURL(url.trimmingCharacters(in: .whitespaces))
        case .openPath: .openPath(path)
        case .media: .media(media)
        case .volume:
            switch volumeKind {
            case .up: .volume(.up(step: volumeStep))
            case .down: .volume(.down(step: volumeStep))
            case .set: .volume(.set(value: volumeValue))
            case .toggleMute: .volume(.toggleMute)
            }
        case .shortcut: .shortcut(name: shortcutName, input: nil)
        case .appleScript: .appleScript(source: script)
        case .shell: .shell(command: shellCommand, timeoutSec: shellTimeout)
        case .system: .system(system)
        case .sequence: .sequence(steps.map { SequenceStep(action: $0.draft.build(), delayMs: $0.delayMs) })
        case .page: .page(pageId: pageId ?? UUID())
        }
    }

    /// 저장 전 검증 오류 문구(없으면 nil)
    var validationMessage: String? {
        if kind == .page, pageId == nil { return "이동할 페이지를 골라 주세요." }
        do {
            try build().validate()
            return nil
        } catch {
            return switch error {
            case .unknownKey(let k): "알 수 없는 키입니다: \(k)"
            case .emptyValue: "필요한 값을 입력해 주세요."
            case .invalidURL: "웹 주소가 올바르지 않습니다."
            case .timeoutOutOfRange: "제한 시간은 1~120초입니다."
            case .volumeOutOfRange: "볼륨 값은 0~100입니다."
            case .tooManySteps: "연속 동작은 20단계까지입니다."
            case .nestedSequence: "연속 동작 안에 연속 동작은 넣을 수 없습니다."
            case .delayOutOfRange: "대기 시간은 0~10000ms입니다."
            }
        }
    }

    /// 기본 버튼 이름과 아이콘 제안
    func suggestedTitle(appName: (String) -> String) -> String {
        switch kind {
        case .hotkey: Hotkey(key: key, modifiers: orderedModifiers).displayString
        case .appOpen: appName(bundleId)
        case .appQuit: "\(appName(bundleId)) 종료"
        case .media: ["playPause": "재생/일시정지", "next": "다음 곡", "previous": "이전 곡"][media.rawValue] ?? "미디어"
        case .shortcut: shortcutName
        default: kind.label
        }
    }
}

extension SystemCommand {
    var label: String {
        switch self {
        case .lockScreen: "화면 잠금"
        case .screenshot: "스크린샷"
        case .missionControl: "Mission Control"
        case .showDesktop: "데스크톱 보기"
        case .sleepDisplay: "화면 끄기"
        }
    }
}

extension MediaCommand {
    var label: String {
        switch self {
        case .playPause: "재생/일시정지"
        case .next: "다음 곡"
        case .previous: "이전 곡"
        }
    }
}

extension KeyModifier {
    var label: String {
        switch self {
        case .cmd: "⌘ Command"
        case .shift: "⇧ Shift"
        case .option: "⌥ Option"
        case .control: "⌃ Control"
        case .fn: "fn"
        }
    }
}
