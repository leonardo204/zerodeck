import AppKit
import ApplicationServices

enum PermissionMonitor {
    static var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    /// 시스템 안내 창을 띄웁니다.
    static func promptAccessibility() {
        let key = "AXTrustedCheckOptionPrompt" as CFString
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
