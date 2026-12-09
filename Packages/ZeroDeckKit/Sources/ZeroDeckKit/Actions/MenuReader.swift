#if os(macOS)
import AppKit
import ApplicationServices
import Foundation

/// 앱의 메뉴 막대 메뉴 항목과 단축키를 손쉬운 사용 API로 읽습니다(단축키 확인용, 누르지 않음).
public enum MenuReader {
    public struct Limits: Sendable {
        public var maxDepth: Int
        public var maxItems: Int
        public var includeDisabled: Bool
        public init(maxDepth: Int = 3, maxItems: Int = 800, includeDisabled: Bool = true) {
            self.maxDepth = maxDepth
            self.maxItems = maxItems
            self.includeDisabled = includeDisabled
        }
    }

    public enum ReadError: Error, LocalizedError {
        case notTrusted, appNotRunning(String), noMenuBar(String)
        public var errorDescription: String? {
            switch self {
            case .notTrusted: "메뉴를 읽으려면 손쉬운 사용 권한이 필요합니다. 시스템 설정 > 개인정보 보호 및 보안 > 손쉬운 사용에서 zerodeck Agent를 켜 주세요."
            case .appNotRunning(let id): "실행 중인 앱을 찾지 못했습니다: \(id)"
            case .noMenuBar(let name): "\(name) 앱의 메뉴 막대를 읽지 못했습니다."
            }
        }
    }

    /// AXMenuItemCmdModifiers 값을 보조 키 목록으로(Shift 1, Option 2, Control 4, Command 없음 8, fn 16)
    public static func modifiers(fromAX value: Int) -> [KeyModifier] {
        var result: [KeyModifier] = []
        if value & 4 != 0 { result.append(.control) }
        if value & 2 != 0 { result.append(.option) }
        if value & 1 != 0 { result.append(.shift) }
        if value & 8 == 0 { result.append(.cmd) }
        if value & 16 != 0 { result.append(.fn) }
        return result
    }

    /// 단축키 문자나 가상 키 코드를 zerodeck 키 이름으로
    public static func keyName(cmdChar: String?, virtualKey: Int?) -> String? {
        if let vk = virtualKey, let name = KeyCodes.table.first(where: { Int($0.value) == vk })?.key { return name }
        guard let ch = cmdChar?.lowercased(), !ch.isEmpty else { return nil }
        if KeyCodes.code(for: ch) != nil { return ch }
        return nil
    }

    /// 메뉴 트리 읽기. bundleId가 없으면 앞에 있는 앱
    public static func read(bundleId: String?, limits: Limits = Limits()) async throws -> JSONValue {
        guard AXIsProcessTrusted() else { throw ReadError.notTrusted }
        let target: (pid: pid_t, name: String, bundleId: String)? = await MainActor.run {
            let app: NSRunningApplication?
            if let bundleId, !bundleId.isEmpty {
                app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).first
            } else {
                app = NSWorkspace.shared.frontmostApplication
            }
            return app.map { ($0.processIdentifier, $0.localizedName ?? ($0.bundleIdentifier ?? ""), $0.bundleIdentifier ?? "") }
        }
        guard let target else { throw ReadError.appNotRunning(bundleId ?? "앞에 있는 앱") }
        let element = AXUIElementCreateApplication(target.pid)
        AXUIElementSetMessagingTimeout(element, 1.0)
        guard let barValue = attribute(element, kAXMenuBarAttribute) else { throw ReadError.noMenuBar(target.name) }
        // swiftlint:disable:next force_cast
        let bar = barValue as! AXUIElement
        var count = 0
        var truncated = false
        var shortcuts = 0

        func node(_ e: AXUIElement, depth: Int) -> [JSONValue] {
            var result: [JSONValue] = []
            for child in children(e) {
                if count >= limits.maxItems { truncated = true; break }
                let role = attribute(child, kAXRoleAttribute) as? String ?? ""
                // 메뉴 막대 항목 → 메뉴 → 메뉴 항목 구조. 메뉴(AXMenu)는 건너뛰고 그 안 항목을 바로 넣습니다.
                if role == (kAXMenuRole as String) {
                    result.append(contentsOf: node(child, depth: depth))
                    continue
                }
                let title = (attribute(child, kAXTitleAttribute) as? String) ?? ""
                if title.isEmpty, role == (kAXMenuItemRole as String), children(child).isEmpty { continue } // 구분선
                let enabled = (attribute(child, kAXEnabledAttribute) as? Bool) ?? true
                if !enabled, !limits.includeDisabled { continue }
                count += 1
                var obj: [String: JSONValue] = ["title": .string(title)]
                if !enabled { obj["enabled"] = .bool(false) }
                let cmdChar = attribute(child, "AXMenuItemCmdChar") as? String
                let vk = attribute(child, "AXMenuItemCmdVirtualKey") as? Int
                if (cmdChar?.isEmpty == false) || vk != nil {
                    let mods = modifiers(fromAX: (attribute(child, "AXMenuItemCmdModifiers") as? Int) ?? 0)
                    if let key = keyName(cmdChar: cmdChar, virtualKey: vk) {
                        let hotkey = Hotkey(key: key, modifiers: mods)
                        obj["shortcut"] = .string(hotkey.displayString)
                        obj["hotkey"] = .object(["key": .string(key), "modifiers": .array(mods.map { .string($0.rawValue) })])
                        shortcuts += 1
                    } else if let cmdChar, !cmdChar.isEmpty {
                        obj["shortcut"] = .string(Hotkey(key: cmdChar, modifiers: mods).displayString)
                    }
                }
                if depth < limits.maxDepth {
                    let sub = node(child, depth: depth + 1)
                    if !sub.isEmpty { obj["items"] = .array(sub) }
                }
                result.append(.object(obj))
            }
            return result
        }

        let menus = node(bar, depth: 1)
        return .object([
            "app": .object(["name": .string(target.name), "bundleId": .string(target.bundleId), "pid": .int(Int(target.pid))]),
            "menus": .array(menus),
            "itemCount": .int(count),
            "shortcutCount": .int(shortcuts),
            "truncated": .bool(truncated)
        ])
    }

    private static func attribute(_ e: AXUIElement, _ name: String) -> AnyObject? {
        var value: AnyObject?
        return AXUIElementCopyAttributeValue(e, name as CFString, &value) == .success ? value : nil
    }

    private static func children(_ e: AXUIElement) -> [AXUIElement] {
        (attribute(e, kAXChildrenAttribute) as? [AXUIElement]) ?? []
    }
}
#endif
