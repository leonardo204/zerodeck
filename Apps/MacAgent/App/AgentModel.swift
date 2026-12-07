import AppKit
import Foundation
import Observation
import ZeroDeckKit

/// 메뉴 막대 창의 상태. M1에서 AgentServer, PairingService가 연결 기기와 페어링 번호를 채웁니다.
@MainActor
@Observable
final class AgentModel {
    struct PairedDevice: Identifiable, Equatable {
        var id: String
        var name: String
        var connected: Bool
    }

    var devices: [PairedDevice] = []
    var pairingCode: String?
    var accessibilityGranted = PermissionMonitor.isAccessibilityTrusted
    var allowScripts = true
    let configStore: ConfigStore

    init() {
        configStore = ConfigStore(directory: ConfigStore.defaultDirectory)
        _ = try? configStore.loadOrCreate()
    }

    var connectedCount: Int { devices.filter(\.connected).count }

    var menuBarImageName: String {
        if !accessibilityGranted { return "MenuBarWarning" }
        return connectedCount > 0 ? "MenuBarConnected" : "MenuBarIdle"
    }

    func refreshPermissions() {
        accessibilityGranted = PermissionMonitor.isAccessibilityTrusted
    }

    func requestAccessibility() {
        PermissionMonitor.promptAccessibility()
        refreshPermissions()
    }

    func openAccessibilitySettings() {
        PermissionMonitor.openAccessibilitySettings()
    }

    func showPairingCode() {
        pairingCode = Pairing.makeCode()
    }
}
