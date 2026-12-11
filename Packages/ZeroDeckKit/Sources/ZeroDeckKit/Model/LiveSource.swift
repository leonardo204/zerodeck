import Foundation

// MARK: 실시간 표시 버튼(1.0.17부터)
//
// 버튼에 붙는 선택 필드 `live`. 예전 아이패드와 맥 에이전트(1.0.16 이하)는 이 필드를 모르고 무시하므로,
// 실시간 버튼도 늘 예전 앱에서 쓸 수 있는 보통 동작(action)을 함께 가집니다.

/// 맥에서 읽어 버튼에 실시간으로 보여 줄 값의 출처
public struct LiveSource: Codable, Equatable, Sendable {
    public static let intervalRange: ClosedRange<Int> = 5...3600
    public static let defaultIntervalSec = 30

    public var kind: LiveKind
    /// 갱신 간격(초). 명령 결과와 단축어 결과에만 씁니다.
    public var intervalSec: Int?

    public init(kind: LiveKind, intervalSec: Int? = nil) {
        self.kind = kind
        self.intervalSec = intervalSec
    }

    /// 5~3600초 범위로 맞춘 갱신 간격(없으면 30초)
    public var clampedIntervalSec: Int {
        min(max(intervalSec ?? Self.defaultIntervalSec, Self.intervalRange.lowerBound), Self.intervalRange.upperBound)
    }

    /// 맥에서 주기적으로 실행해 결과를 보여 주는 종류(명령, 단축어)
    public var isPeriodic: Bool {
        switch kind {
        case .command, .shortcut: true
        case .aiSessions, .toggle: false
        }
    }

    public func validate() throws(LiveSourceError) {
        switch kind {
        case .command(let shell):
            guard !shell.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw .emptyValue("shell") }
        case .shortcut(let name):
            guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw .emptyValue("name") }
        case .aiSessions, .toggle:
            break
        }
    }

    /// 예전 아이패드가 누를 때 실행할 기본 동작(AI 작업 상태, 켜짐 상태). 명령과 단축어는 사용자가 정합니다.
    public func fallbackAction(terminalBundleId: String = LiveSource.defaultTerminalBundleId,
                               nabyBundleId: String? = nil) -> Action? {
        switch kind {
        case .command, .shortcut:
            return nil
        case .aiSessions(let source, _):
            if source == .naby, let nabyBundleId { return .appOpen(bundleId: nabyBundleId) }
            return .appOpen(bundleId: terminalBundleId)
        case .toggle(let t):
            return .openURL(t.settingsURL)
        }
    }

    public static let defaultTerminalBundleId = "com.apple.Terminal"
}

public enum LiveSourceError: Error, Equatable, Sendable {
    case emptyValue(String)
}

/// 실시간 표시 종류. JSON에서는 `type`으로 구분합니다(command, shortcut, ai, toggle).
public enum LiveKind: Equatable, Sendable {
    /// 맥에서 /bin/zsh -lc로 실행한 명령의 결과 첫 줄
    case command(shell: String)
    /// macOS 단축어 실행 결과 첫 줄
    case shortcut(name: String)
    /// Claude Code, naby 작업 상태. project는 작업 폴더(cwd) 경로나 폴더 이름(선택)
    case aiSessions(source: AISource, project: String?)
    /// 맥의 켜짐 상태(마이크 음소거, 카메라 사용, 와이파이)
    case toggle(ToggleKind)

    public var typeName: String {
        switch self {
        case .command: "command"
        case .shortcut: "shortcut"
        case .aiSessions: "ai"
        case .toggle: "toggle"
        }
    }
}

extension LiveKind: Codable {
    private enum CodingKeys: String, CodingKey { case type, shell, name, source, project, toggle }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        switch type {
        case "command": self = .command(shell: try c.decode(String.self, forKey: .shell))
        case "shortcut": self = .shortcut(name: try c.decode(String.self, forKey: .name))
        case "ai":
            self = .aiSessions(source: try c.decodeIfPresent(AISource.self, forKey: .source) ?? .any,
                               project: try c.decodeIfPresent(String.self, forKey: .project))
        case "toggle": self = .toggle(try c.decode(ToggleKind.self, forKey: .toggle))
        default:
            throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "알 수 없는 실시간 표시 종류: \(type)")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(typeName, forKey: .type)
        switch self {
        case .command(let shell): try c.encode(shell, forKey: .shell)
        case .shortcut(let name): try c.encode(name, forKey: .name)
        case .aiSessions(let source, let project):
            try c.encode(source, forKey: .source)
            try c.encodeIfPresent(project, forKey: .project)
        case .toggle(let t): try c.encode(t, forKey: .toggle)
        }
    }
}

/// AI 작업 상태를 볼 대상
public enum AISource: String, Codable, CaseIterable, Sendable {
    case claudeCode, naby, any

    public var label: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .naby: "naby"
        case .any: "모두"
        }
    }
}

/// 켜짐 상태 종류
public enum ToggleKind: String, Codable, CaseIterable, Sendable {
    case micMute, camera, wifi

    public var label: String {
        switch self {
        case .micMute: "마이크 음소거"
        case .camera: "카메라 사용"
        case .wifi: "와이파이"
        }
    }

    public var symbol: String {
        switch self {
        case .micMute: "mic.slash.fill"
        case .camera: "video.fill"
        case .wifi: "wifi"
        }
    }

    /// 예전 아이패드에서 누를 때 여는 시스템 설정 화면
    public var settingsURL: String {
        switch self {
        case .micMute: "x-apple.systempreferences:com.apple.Sound-Settings.extension?input"
        case .camera: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera"
        case .wifi: "x-apple.systempreferences:com.apple.wifi-settings-extension"
        }
    }

    /// 아이패드에서 눌렀을 때 맥에서 켜고 끌 수 있는지(카메라는 읽기만 함)
    public var isSettable: Bool { self != .camera }
}

// MARK: 설정에서 실시간 버튼 찾기

public extension DeckConfig {
    /// 모든 프로필, 페이지, 폴더, 고정 버튼에서 실시간 표시가 있는 버튼(같은 ID는 한 번만)
    var liveButtons: [DeckButton] {
        var seen = Set<UUID>()
        var result: [DeckButton] = []
        func visit(_ items: [DeckItem]) {
            for item in items {
                switch item {
                case .button(let b):
                    if b.live != nil, seen.insert(b.id).inserted { result.append(b) }
                case .folder(let f):
                    visit(f.items)
                case .spacer:
                    break
                }
            }
        }
        for profile in profiles { for page in profile.pages { visit(page.items) } }
        visit(pinned.map { .button($0) })
        return result
    }

    /// ID로 버튼 찾기(프로필, 페이지, 폴더, 고정 버튼 전체)
    func button(id: UUID) -> DeckButton? {
        func find(_ items: [DeckItem]) -> DeckButton? {
            for item in items {
                switch item {
                case .button(let b) where b.id == id: return b
                case .folder(let f): if let b = find(f.items) { return b }
                default: break
                }
            }
            return nil
        }
        for profile in profiles { for page in profile.pages { if let b = find(page.items) { return b } } }
        return pinned.first { $0.id == id }
    }

    /// 예전 아이패드(1.0.16 이하)가 저장한 설정: 그 앱은 `live`를 몰라 빼고 보내므로, 같은 ID 버튼의 기존 값을 유지합니다.
    func keepingLive(from stored: DeckConfig) -> DeckConfig {
        var lives: [UUID: LiveSource] = [:]
        for b in stored.liveButtons { lives[b.id] = b.live }
        guard !lives.isEmpty else { return self }
        func fill(_ items: [DeckItem]) -> [DeckItem] {
            items.map { item in
                switch item {
                case .button(var b):
                    if b.live == nil, let live = lives[b.id] { b.live = live }
                    return .button(b)
                case .folder(var f):
                    f.items = fill(f.items)
                    return .folder(f)
                case .spacer:
                    return item
                }
            }
        }
        var result = self
        for p in result.profiles.indices {
            for g in result.profiles[p].pages.indices {
                result.profiles[p].pages[g].items = fill(result.profiles[p].pages[g].items)
            }
        }
        result.pinned = fill(result.pinned.map { .button($0) }).compactMap {
            if case .button(let b) = $0 { return b }
            return nil
        }
        return result
    }
}
