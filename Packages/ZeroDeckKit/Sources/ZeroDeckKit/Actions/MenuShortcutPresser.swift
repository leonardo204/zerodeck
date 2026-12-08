#if os(macOS)
import AppKit
import ApplicationServices

/// 앞에 있는 앱의 메뉴에서 단축키가 같은 항목을 찾아 누릅니다.
/// macOS는 프로그램이 보낸 fn + control + 방향키를 창 배치 단축키로 받아들이지 않습니다(F, C 조합은 받아들임).
/// 그래서 방향키에 fn이 붙은 단축키는 윈도우 메뉴의 "이동 및 크기 조절" 항목(왼쪽, 오른쪽 등)을 직접 누릅니다.
public enum MenuShortcutPresser {
    /// 키 입력 대신 메뉴 항목을 눌러야 하는 단축키인지
    public static func prefersMenuPress(_ hotkey: Hotkey) -> Bool {
        ["left", "right", "up", "down"].contains(hotkey.key.lowercased()) && hotkey.modifiers.contains(.fn)
    }

    /// 손쉬운 사용 API의 메뉴 단축키 조합 값(AXMenuItemCmdModifiers)
    /// Shift 1, Option 2, Control 4, Command 없음 8, fn 16(macOS 15 윈도우 메뉴에서 확인한 값)
    public static func axModifiers(_ modifiers: [KeyModifier]) -> Int {
        var v = 0
        if modifiers.contains(.shift) { v |= 1 }
        if modifiers.contains(.option) { v |= 2 }
        if modifiers.contains(.control) { v |= 4 }
        if !modifiers.contains(.cmd) { v |= 8 }
        if modifiers.contains(.fn) { v |= 16 }
        return v
    }

    /// 메뉴 항목을 찾아 눌렀으면 true
    @MainActor
    public static func press(_ hotkey: Hotkey) -> Bool {
        guard let code = KeyCodes.code(for: hotkey.key),
              let app = NSWorkspace.shared.frontmostApplication else { return false }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        guard let bar = attribute(element, kAXMenuBarAttribute) else { return false }
        // swiftlint:disable:next force_cast
        guard let item = find(bar as! AXUIElement, virtualKey: Int(code), modifiers: axModifiers(hotkey.modifiers), depth: 0)
        else { return false }
        return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
    }

    private static func attribute(_ e: AXUIElement, _ name: String) -> AnyObject? {
        var value: AnyObject?
        return AXUIElementCopyAttributeValue(e, name as CFString, &value) == .success ? value : nil
    }

    private static func find(_ e: AXUIElement, virtualKey: Int, modifiers: Int, depth: Int) -> AXUIElement? {
        if depth > 6 { return nil }
        if (attribute(e, "AXMenuItemCmdVirtualKey") as? Int) == virtualKey,
           (attribute(e, "AXMenuItemCmdModifiers") as? Int) == modifiers,
           (attribute(e, kAXEnabledAttribute) as? Bool) != false {
            return e
        }
        for child in (attribute(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] {
            if let found = find(child, virtualKey: virtualKey, modifiers: modifiers, depth: depth + 1) { return found }
        }
        return nil
    }
}
#endif
