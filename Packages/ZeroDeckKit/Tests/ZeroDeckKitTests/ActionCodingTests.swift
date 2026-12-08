import Foundation
import Testing
@testable import ZeroDeckKit

@Suite("동작 JSON 규격")
struct ActionCodingTests {
    static let samples: [Action] = [
        .hotkey(Hotkey(key: "s", modifiers: [.cmd, .shift],
                       target: ActionTarget(bundleId: "com.apple.FinalCut", returnToPrevious: true))),
        .hotkey(Hotkey(key: "f5")),
        .text(TextInput(text: "안녕하세요", method: .unicode)),
        .text(TextInput(text: "hello", method: .paste, target: ActionTarget(bundleId: "com.apple.TextEdit"))),
        .appOpen(bundleId: "com.apple.Safari"),
        .appQuit(bundleId: "com.apple.Safari"),
        .openURL("https://github.com"),
        .openPath("~/Downloads"),
        .media(.playPause), .media(.next), .media(.previous),
        .volume(.up(step: 6)), .volume(.down(step: 3)), .volume(.set(value: 40)), .volume(.toggleMute),
        .shortcut(name: "집중 모드 켜기", input: nil),
        .appleScript(source: "tell application \"Finder\" to activate"),
        .shell(command: "open -a Terminal", timeoutSec: 30),
        .system(.lockScreen), .system(.sleepDisplay),
        .sequence([SequenceStep(action: .appOpen(bundleId: "com.apple.Safari"), delayMs: 200),
                   SequenceStep(action: .hotkey(Hotkey(key: "t", modifiers: [.cmd])))]),
        .page(pageId: UUID())
    ]

    @Test("모든 동작 종류의 인코딩과 디코딩 왕복", arguments: samples)
    func roundTrip(action: Action) throws {
        let data = try JSONEncoder().encode(action)
        let decoded = try JSONDecoder().decode(Action.self, from: data)
        #expect(decoded == action)
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        #expect(object?["type"] as? String == action.typeName)
    }

    @Test("설계서 예시 JSON 해석")
    func decodesDesignExample() throws {
        let json = #"{"type":"hotkey","key":"s","modifiers":["cmd","shift"],"target":{"bundleId":"com.apple.FinalCut","returnToPrevious":false}}"#
        let action = try JSONDecoder().decode(Action.self, from: Data(json.utf8))
        #expect(action == .hotkey(Hotkey(key: "s", modifiers: [.cmd, .shift],
                                         target: ActionTarget(bundleId: "com.apple.FinalCut"))))
        #expect(action.executionClass == .targetAppKeyInput)
    }

    @Test("알 수 없는 동작 종류는 거절")
    func rejectsUnknownType() {
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(Action.self, from: Data(#"{"type":"teleport"}"#.utf8))
        }
    }

    @Test("실행 분류")
    func executionClasses() {
        #expect(Action.media(.next).executionClass == .global)
        #expect(Action.hotkey(Hotkey(key: "w", modifiers: [.cmd])).executionClass == .currentAppKeyInput)
        #expect(Action.text(TextInput(text: "a", target: ActionTarget(bundleId: "x"))).executionClass == .targetAppKeyInput)
        #expect(Action.page(pageId: UUID()).executionClass == .local)
    }

    @Test("검증 규칙")
    func validation() throws {
        #expect(throws: ActionValidationError.unknownKey("nope")) {
            try Action.hotkey(Hotkey(key: "nope")).validate()
        }
        #expect(throws: ActionValidationError.nestedSequence) {
            try Action.sequence([SequenceStep(action: .sequence([SequenceStep(action: .media(.next))]))]).validate()
        }
        let tooMany = (0..<21).map { _ in SequenceStep(action: .media(.next)) }
        #expect(throws: ActionValidationError.tooManySteps(21)) { try Action.sequence(tooMany).validate() }
        #expect(throws: ActionValidationError.timeoutOutOfRange(500)) {
            try Action.shell(command: "ls", timeoutSec: 500).validate()
        }
        #expect(throws: ActionValidationError.volumeOutOfRange(101)) { try Action.volume(.set(value: 101)).validate() }
        try Action.hotkey(Hotkey(key: "Q", modifiers: [.control, .cmd])).validate()
    }

    @Test("제한 시간")
    func timeouts() {
        #expect(Action.media(.next).timeoutSec == 10)
        #expect(Action.shell(command: "x", timeoutSec: nil).timeoutSec == 30)
        #expect(Action.shell(command: "x", timeoutSec: 999).timeoutSec == 120)
        #expect(Action.shortcut(name: "a", input: nil).timeoutSec == 60)
    }

    @Test("단축키 표시 문자열")
    func hotkeyDisplay() {
        #expect(Hotkey(key: "q", modifiers: [.cmd, .control]).displayString == "⌃⌘Q")
        #expect(Hotkey(key: "left", modifiers: [.option]).displayString == "⌥←")
    }
}

@Suite("fn 표시가 필요한 키")
struct FunctionFlagTests {
    @Test("F1~F20, 방향, 이동 키만 fn 표시")
    func keys() {
        #expect(KeyCodes.carriesFunctionFlag("f11"))
        #expect(KeyCodes.carriesFunctionFlag("F1"))
        #expect(KeyCodes.carriesFunctionFlag("f20"))
        #expect(KeyCodes.carriesFunctionFlag("left"))
        #expect(KeyCodes.carriesFunctionFlag("pagedown"))
        #expect(!KeyCodes.carriesFunctionFlag("f"))
        #expect(!KeyCodes.carriesFunctionFlag("f21"))
        #expect(!KeyCodes.carriesFunctionFlag("a"))
        #expect(!KeyCodes.carriesFunctionFlag("escape"))
    }
}

#if os(macOS)
@Suite("창 배치 메뉴 단축키")
struct MenuShortcutTests {
    @Test("fn + control + 방향키는 메뉴 항목을 누르고, 조합 값은 macOS 메뉴 값과 같음")
    func mapping() {
        #expect(MenuShortcutPresser.prefersMenuPress(Hotkey(key: "left", modifiers: [.control, .fn])))
        #expect(!MenuShortcutPresser.prefersMenuPress(Hotkey(key: "f", modifiers: [.control, .fn])))
        #expect(!MenuShortcutPresser.prefersMenuPress(Hotkey(key: "left", modifiers: [.cmd])))
        #expect(MenuShortcutPresser.axModifiers([.control, .fn]) == 28)
        #expect(MenuShortcutPresser.axModifiers([.control, .fn, .shift]) == 29)
        #expect(MenuShortcutPresser.axModifiers([.cmd]) == 0)
    }
}
#endif
