import AppKit
import Foundation
import Observation
import ZeroDeckKit

/// 메뉴 막대 창의 상태
@MainActor
@Observable
final class AgentModel {
    struct DeviceRow: Identifiable, Equatable {
        var id: String
        var name: String
        var connected: Bool
    }

    var devices: [DeviceRow] = []
    var pairingCode: String?
    var pairingExpiresAt: Date?
    var serverStatus = "시작 중"
    var accessibilityGranted = PermissionMonitor.isAccessibilityTrusted
    var allowScripts: Bool {
        didSet { UserDefaults.standard.set(allowScripts, forKey: "allowScripts") }
    }
    let configStore: ConfigStore
    let controller: AgentServerController
    private var connectedIds: [String] = []

    init() {
        configStore = ConfigStore(directory: ConfigStore.defaultDirectory)
        _ = try? configStore.loadOrCreate()
        allowScripts = UserDefaults.standard.object(forKey: "allowScripts") as? Bool ?? true
        controller = AgentServerController(configStore: configStore)
        controller.onPairingCode = { [weak self] code, expires in
            self?.pairingCode = code
            self?.pairingExpiresAt = expires
        }
        controller.onConnectedDevices = { [weak self] ids in
            self?.connectedIds = ids
            self?.reloadDevices()
        }
        controller.onDevicesChanged = { [weak self] in self?.reloadDevices() }
        controller.onServerState = { [weak self] text in self?.serverStatus = text }
        controller.start()
        reloadDevices()
        #if DEBUG
        // 자동 종단 간 확인용(디버그 빌드에서만): 고정 페어링 번호 발급
        if let code = ProcessInfo.processInfo.environment["ZD_TEST_PAIRING_CODE"] {
            controller.issuePairingCode(code)
        }
        #endif
    }

    var connectedCount: Int { devices.filter(\.connected).count }

    var menuBarImageName: String {
        if !accessibilityGranted { return "MenuBarWarning" }
        return connectedCount > 0 ? "MenuBarConnected" : "MenuBarIdle"
    }

    /// 인증서 지문 앞 4자리(아이패드 페어링 화면과 대조)
    var shortFingerprint: String {
        controller.fingerprint.map(Pairing.shortFingerprint) ?? "----"
    }

    func reloadDevices() {
        devices = controller.trustStore.devices
            .sorted { $0.pairedAt < $1.pairedAt }
            .map { DeviceRow(id: $0.id, name: $0.name, connected: connectedIds.contains($0.id)) }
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

    func showPairingCode() { controller.issuePairingCode() }
    func cancelPairingCode() { controller.cancelPairingCode() }
    func revoke(_ device: DeviceRow) { controller.revoke(deviceId: device.id) }

    func recreateIdentity() {
        let alert = NSAlert()
        alert.messageText = "인증서를 다시 만들까요?"
        alert.informativeText = "연결된 모든 아이패드의 페어링이 해제됩니다. 아이패드에서 다시 페어링해야 합니다."
        alert.addButton(withTitle: "다시 만들기")
        alert.addButton(withTitle: "취소")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            controller.recreateIdentity()
        }
    }
}
