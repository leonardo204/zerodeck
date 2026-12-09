import Foundation

/// 버튼 동작. JSON에서는 `type` 값으로 종류를 구분하는 평면 객체입니다(설계서 6절).
public enum Action: Equatable, Sendable {
    case hotkey(Hotkey)
    case text(TextInput)
    case appOpen(bundleId: String)
    case appQuit(bundleId: String)
    case openURL(String)
    case openPath(String)
    case media(MediaCommand)
    case volume(VolumeCommand)
    case shortcut(name: String, input: String?)
    case appleScript(source: String)
    case shell(command: String, timeoutSec: Int?)
    case system(SystemCommand)
    case sequence([SequenceStep])
    /// 아이패드 안에서만 처리하는 페이지 이동
    case page(pageId: UUID)

    public static let maxSequenceSteps = 20
    public static let maxShellTimeoutSec = 120

    public var typeName: String {
        switch self {
        case .hotkey: "hotkey"
        case .text: "text"
        case .appOpen: "app.open"
        case .appQuit: "app.quit"
        case .openURL: "open.url"
        case .openPath: "open.path"
        case .media: "media"
        case .volume: "volume"
        case .shortcut: "shortcut"
        case .appleScript: "applescript"
        case .shell: "shell"
        case .system: "system"
        case .sequence: "sequence"
        case .page: "page"
        }
    }

    /// 실행 분류(설계서 6절 실행 분류 표)
    public var executionClass: ExecutionClass {
        switch self {
        case .hotkey(let h): h.target == nil ? .currentAppKeyInput : .targetAppKeyInput
        case .text(let t): t.target == nil ? .currentAppKeyInput : .targetAppKeyInput
        case .page: .local
        case .sequence: .sequence
        default: .global
        }
    }

    /// 동작별 제한 시간(초)
    public var timeoutSec: Int {
        switch self {
        case .shell(_, let t): min(max(t ?? 30, 1), Action.maxShellTimeoutSec)
        case .shortcut: 60
        case .sequence(let steps):
            steps.reduce(0) { $0 + $1.action.timeoutSec + ($1.delayMs + 999) / 1000 }
        default: 10
        }
    }

    public func validate() throws(ActionValidationError) {
        switch self {
        case .hotkey(let h):
            guard KeyCodes.code(for: h.key) != nil else { throw .unknownKey(h.key) }
        case .text(let t):
            guard !t.text.isEmpty else { throw .emptyValue("text") }
        case .appOpen(let id), .appQuit(let id):
            guard !id.isEmpty else { throw .emptyValue("bundleId") }
        case .openURL(let s):
            guard let url = URL(string: s), url.scheme != nil else { throw .invalidURL(s) }
        case .openPath(let p):
            guard !p.isEmpty else { throw .emptyValue("path") }
        case .shortcut(let name, _):
            guard !name.isEmpty else { throw .emptyValue("name") }
        case .appleScript(let src):
            guard !src.isEmpty else { throw .emptyValue("source") }
        case .shell(let cmd, let t):
            guard !cmd.isEmpty else { throw .emptyValue("command") }
            if let t, !(1...Action.maxShellTimeoutSec).contains(t) { throw .timeoutOutOfRange(t) }
        case .volume(let v):
            if case .set(let value) = v, !(0...100).contains(value) { throw .volumeOutOfRange(value) }
            if case .up(let step) = v, !(1...100).contains(step) { throw .volumeOutOfRange(step) }
            if case .down(let step) = v, !(1...100).contains(step) { throw .volumeOutOfRange(step) }
        case .sequence(let steps):
            guard !steps.isEmpty else { throw .emptyValue("steps") }
            guard steps.count <= Action.maxSequenceSteps else { throw .tooManySteps(steps.count) }
            for step in steps {
                if case .sequence = step.action { throw .nestedSequence }
                guard step.delayMs >= 0, step.delayMs <= 10_000 else { throw .delayOutOfRange(step.delayMs) }
                try step.action.validate()
            }
        case .media, .system, .page:
            break
        }
    }
}

public enum ExecutionClass: String, Sendable {
    /// 앞에 있는 앱과 상관없이 바로 실행
    case global
    /// 대상 앱을 활성화하고 확인한 뒤 키 입력
    case targetAppKeyInput
    /// 지금 앞에 있는 앱에 바로 키 입력
    case currentAppKeyInput
    /// 여러 동작을 순서대로 실행
    case sequence
    /// 아이패드 안에서만 처리
    case local
}

public enum ActionValidationError: Error, Equatable, Sendable {
    case unknownKey(String)
    case emptyValue(String)
    case invalidURL(String)
    case timeoutOutOfRange(Int)
    case volumeOutOfRange(Int)
    case tooManySteps(Int)
    case nestedSequence
    case delayOutOfRange(Int)
}

public struct ActionTarget: Codable, Equatable, Sendable {
    /// 번들 식별자 대신 쓰는 특수 값: 맥의 기본 브라우저(Safari, Chrome, Arc 등 사용자가 정한 브라우저)
    public static let defaultBrowser = "default.browser"

    public var bundleId: String
    /// 키 입력 후 원래 앞에 있던 앱으로 되돌릴지 여부
    public var returnToPrevious: Bool

    public init(bundleId: String, returnToPrevious: Bool = false) {
        self.bundleId = bundleId
        self.returnToPrevious = returnToPrevious
    }

    private enum CodingKeys: String, CodingKey { case bundleId, returnToPrevious }

    /// returnToPrevious가 빠진 JSON(Claude Code가 만든 동작 등)도 읽습니다. 저장할 때는 늘 함께 씁니다.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bundleId = try c.decode(String.self, forKey: .bundleId)
        returnToPrevious = try c.decodeIfPresent(Bool.self, forKey: .returnToPrevious) ?? false
    }
}

public enum KeyModifier: String, Codable, CaseIterable, Sendable {
    case cmd, shift, option, control, fn
}

public struct Hotkey: Equatable, Sendable {
    public var key: String
    public var modifiers: [KeyModifier]
    public var target: ActionTarget?

    public init(key: String, modifiers: [KeyModifier] = [], target: ActionTarget? = nil) {
        self.key = key
        self.modifiers = modifiers
        self.target = target
    }

    /// 화면 표시용 문자열(예: ⌃⌘Q)
    public var displayString: String {
        let order: [KeyModifier: String] = [.control: "⌃", .option: "⌥", .shift: "⇧", .cmd: "⌘", .fn: "fn"]
        let mods = [KeyModifier.fn, .control, .option, .shift, .cmd]
            .filter { modifiers.contains($0) }
            .compactMap { order[$0] }
            .joined()
        return mods + KeyCodes.displayName(for: key)
    }
}

public enum TextInputMethod: String, Codable, Sendable {
    /// 유니코드 문자열 주입(16자씩 분할)
    case unicode
    /// 클립보드 붙여넣기(전송 후 원래 클립보드 복원)
    case paste
}

public struct TextInput: Equatable, Sendable {
    public var text: String
    public var method: TextInputMethod
    public var target: ActionTarget?

    public init(text: String, method: TextInputMethod = .unicode, target: ActionTarget? = nil) {
        self.text = text
        self.method = method
        self.target = target
    }
}

public enum MediaCommand: String, Codable, CaseIterable, Sendable {
    case playPause, next, previous
}

public enum VolumeCommand: Equatable, Sendable {
    case up(step: Int)
    case down(step: Int)
    case set(value: Int)
    case toggleMute
}

public enum SystemCommand: String, Codable, CaseIterable, Sendable {
    case lockScreen, screenshot, missionControl, showDesktop, sleepDisplay
}

public struct SequenceStep: Codable, Equatable, Sendable {
    public var action: Action
    public var delayMs: Int

    public init(action: Action, delayMs: Int = 0) {
        self.action = action
        self.delayMs = delayMs
    }
}

// MARK: - Codable

extension Action: Codable {
    private enum CodingKeys: String, CodingKey {
        case type, key, modifiers, target, text, method, bundleId, url, path, command
        case step, value, name, input, source, timeoutSec, steps, pageId
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        switch type {
        case "hotkey":
            self = .hotkey(Hotkey(key: try c.decode(String.self, forKey: .key),
                                  modifiers: try c.decodeIfPresent([KeyModifier].self, forKey: .modifiers) ?? [],
                                  target: try c.decodeIfPresent(ActionTarget.self, forKey: .target)))
        case "text":
            self = .text(TextInput(text: try c.decode(String.self, forKey: .text),
                                   method: try c.decodeIfPresent(TextInputMethod.self, forKey: .method) ?? .unicode,
                                   target: try c.decodeIfPresent(ActionTarget.self, forKey: .target)))
        case "app.open": self = .appOpen(bundleId: try c.decode(String.self, forKey: .bundleId))
        case "app.quit": self = .appQuit(bundleId: try c.decode(String.self, forKey: .bundleId))
        case "open.url": self = .openURL(try c.decode(String.self, forKey: .url))
        case "open.path": self = .openPath(try c.decode(String.self, forKey: .path))
        case "media": self = .media(try c.decode(MediaCommand.self, forKey: .command))
        case "volume":
            let cmd = try c.decode(String.self, forKey: .command)
            switch cmd {
            case "up": self = .volume(.up(step: try c.decodeIfPresent(Int.self, forKey: .step) ?? 6))
            case "down": self = .volume(.down(step: try c.decodeIfPresent(Int.self, forKey: .step) ?? 6))
            case "set": self = .volume(.set(value: try c.decode(Int.self, forKey: .value)))
            case "toggleMute": self = .volume(.toggleMute)
            default:
                throw DecodingError.dataCorruptedError(forKey: .command, in: c,
                                                       debugDescription: "알 수 없는 볼륨 명령: \(cmd)")
            }
        case "shortcut":
            self = .shortcut(name: try c.decode(String.self, forKey: .name),
                             input: try c.decodeIfPresent(String.self, forKey: .input))
        case "applescript": self = .appleScript(source: try c.decode(String.self, forKey: .source))
        case "shell":
            self = .shell(command: try c.decode(String.self, forKey: .command),
                          timeoutSec: try c.decodeIfPresent(Int.self, forKey: .timeoutSec))
        case "system": self = .system(try c.decode(SystemCommand.self, forKey: .command))
        case "sequence": self = .sequence(try c.decode([SequenceStep].self, forKey: .steps))
        case "page": self = .page(pageId: try c.decode(UUID.self, forKey: .pageId))
        default:
            throw DecodingError.dataCorruptedError(forKey: .type, in: c,
                                                   debugDescription: "알 수 없는 동작 종류: \(type)")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(typeName, forKey: .type)
        switch self {
        case .hotkey(let h):
            try c.encode(h.key, forKey: .key)
            try c.encode(h.modifiers, forKey: .modifiers)
            try c.encodeIfPresent(h.target, forKey: .target)
        case .text(let t):
            try c.encode(t.text, forKey: .text)
            try c.encode(t.method, forKey: .method)
            try c.encodeIfPresent(t.target, forKey: .target)
        case .appOpen(let id), .appQuit(let id):
            try c.encode(id, forKey: .bundleId)
        case .openURL(let u): try c.encode(u, forKey: .url)
        case .openPath(let p): try c.encode(p, forKey: .path)
        case .media(let m): try c.encode(m, forKey: .command)
        case .volume(let v):
            switch v {
            case .up(let s): try c.encode("up", forKey: .command); try c.encode(s, forKey: .step)
            case .down(let s): try c.encode("down", forKey: .command); try c.encode(s, forKey: .step)
            case .set(let value): try c.encode("set", forKey: .command); try c.encode(value, forKey: .value)
            case .toggleMute: try c.encode("toggleMute", forKey: .command)
            }
        case .shortcut(let name, let input):
            try c.encode(name, forKey: .name)
            try c.encodeIfPresent(input, forKey: .input)
        case .appleScript(let src): try c.encode(src, forKey: .source)
        case .shell(let cmd, let t):
            try c.encode(cmd, forKey: .command)
            try c.encodeIfPresent(t, forKey: .timeoutSec)
        case .system(let s): try c.encode(s, forKey: .command)
        case .sequence(let steps): try c.encode(steps, forKey: .steps)
        case .page(let id): try c.encode(id, forKey: .pageId)
        }
    }
}
