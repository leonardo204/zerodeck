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

    /// 전체 디스크 접근 권한(맥 알림 목록을 아이패드에 보낼 때 필요)
    static var hasFullDiskAccess: Bool { NotificationHub.accessGranted }

    static func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
