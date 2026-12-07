#if os(macOS)
import AppKit
import CoreGraphics

/// 키 입력 신호 생성(설계서 6절 키 입력)
public enum KeyboardSynth {
    public static func flags(for modifiers: [KeyModifier]) -> CGEventFlags {
        var flags: CGEventFlags = []
        for m in modifiers {
            switch m {
            case .cmd: flags.insert(.maskCommand)
            case .shift: flags.insert(.maskShift)
            case .option: flags.insert(.maskAlternate)
            case .control: flags.insert(.maskControl)
            case .fn: flags.insert(.maskSecondaryFn)
            }
        }
        return flags
    }

    public static func sendHotkey(_ hotkey: Hotkey) async throws(ActionFailure) {
        guard let code = KeyCodes.code(for: hotkey.key) else { throw ActionFailure(.invalid, "알 수 없는 키") }
        var f = flags(for: hotkey.modifiers)
        if KeyCodes.carriesFunctionFlag(hotkey.key) { f.insert(.maskSecondaryFn) }
        try await sendKey(code: CGKeyCode(code), flags: f)
    }

    public static func sendKey(code: CGKeyCode, flags: CGEventFlags) async throws(ActionFailure) {
        let source = CGEventSource(stateID: .hidSystemState)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false) else {
            throw ActionFailure(.permissionAccessibility)
        }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        try? await Task.sleep(for: .milliseconds(10))
        up.post(tap: .cghidEventTap)
    }

    /// 유니코드 문자열 주입: 16자씩 나눠 보내고 묶음 사이 5ms
    public static func typeUnicode(_ text: String) async throws(ActionFailure) {
        let source = CGEventSource(stateID: .hidSystemState)
        for chunk in TextChunker.chunks(text) {
            guard let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
                  let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) else {
                throw ActionFailure(.permissionAccessibility)
            }
            chunk.withUnsafeBufferPointer { buf in
                down.keyboardSetUnicodeString(stringLength: buf.count, unicodeString: buf.baseAddress)
                up.keyboardSetUnicodeString(stringLength: buf.count, unicodeString: buf.baseAddress)
            }
            down.flags = []
            up.flags = []
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    /// 클립보드 붙여넣기: 원래 내용을 보관하고, 붙여넣은 뒤 500ms 후 복원합니다.
    public static func paste(_ text: String) async throws(ActionFailure) {
        let saved = await MainActor.run { () -> [[NSPasteboard.PasteboardType: Data]] in
            let pb = NSPasteboard.general
            let items = (pb.pasteboardItems ?? []).map { item in
                Dictionary(uniqueKeysWithValues: item.types.compactMap { t in item.data(forType: t).map { (t, $0) } })
            }
            pb.clearContents()
            pb.setString(text, forType: .string)
            return items
        }
        try await sendKey(code: CGKeyCode(KeyCodes.code(for: "v")!), flags: .maskCommand)
        try? await Task.sleep(for: .milliseconds(500))
        await MainActor.run {
            let pb = NSPasteboard.general
            pb.clearContents()
            let items = saved.map { dict -> NSPasteboardItem in
                let item = NSPasteboardItem()
                for (t, d) in dict { item.setData(d, forType: t) }
                return item
            }
            if !items.isEmpty { pb.writeObjects(items) }
        }
    }
}
#endif
