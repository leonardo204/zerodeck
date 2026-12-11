import AppKit
import Foundation
import Observation
import ServiceManagement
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
    /// 페어링 QR 코드 내용(번호가 바뀔 때마다 새로 만듭니다)
    var pairingLink: PairingLink?
    var serverStatus = "시작 중"
    var accessibilityGranted = PermissionMonitor.isAccessibilityTrusted
    var allowScripts: Bool {
        didSet { UserDefaults.standard.set(allowScripts, forKey: "allowScripts") }
    }
    var allowLocalAPI: Bool {
        didSet {
            UserDefaults.standard.set(allowLocalAPI, forKey: "allowLocalAPI")
            controller.setLocalAPIEnabled(allowLocalAPI)
        }
    }
    var claudeLinked = false
    var claudeNeedsPathUpdate = false
    var claudeStatusMessage: String?
    /// 아이패드에서 Claude Code 권한 요청 승인(~/.claude/settings.json의 PermissionRequest 훅)
    var hookLinked = false
    var hookNeedsPathUpdate = false
    var hookStatusMessage: String?
    var approvalEnabled: Bool {
        didSet {
            guard approvalEnabled != oldValue else { return }
            saveApprovalSettings { $0.enabled = approvalEnabled }
        }
    }
    var approvalWaitSec: Int
    var launchAtLogin = SMAppService.mainApp.status == .enabled
    var launchAtLoginMessage: String?
    let configStore: ConfigStore
    let controller: AgentServerController
    private var connectedIds: [String] = []

    init() {
        configStore = ConfigStore(directory: ConfigStore.defaultDirectory)
        _ = try? configStore.loadOrCreate()
        allowScripts = UserDefaults.standard.object(forKey: "allowScripts") as? Bool ?? true
        allowLocalAPI = AgentServerController.localAPIAllowed()
        controller = AgentServerController(configStore: configStore)
        let approval = controller.agentSettings.load().aiApproval
        approvalEnabled = approval.enabled
        approvalWaitSec = approval.clampedWaitSec
        controller.onPairingCode = { [weak self] code, expires in
            guard let self else { return }
            self.pairingCode = code
            self.pairingExpiresAt = expires
            self.pairingLink = code.flatMap { self.controller.pairingLink(code: $0) }
            #if DEBUG
            // 자동 종단 간 확인용: QR 내용을 파일로 남깁니다(디버그 빌드에서만).
            if let path = ProcessInfo.processInfo.environment["ZD_TEST_LINK_FILE"], let link = self.pairingLink {
                try? link.url.absoluteString.write(toFile: path, atomically: true, encoding: .utf8)
            }
            #endif
        }
        controller.onConnectedDevices = { [weak self] ids in
            self?.connectedIds = ids
            self?.reloadDevices()
        }
        controller.onDevicesChanged = { [weak self] in self?.reloadDevices() }
        controller.onServerState = { [weak self] text in self?.serverStatus = text }
        controller.start()
        reloadDevices()
        refreshClaudeStatus()
        refreshHookStatus()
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

    var currentExecutablePath: String {
        Bundle.main.executablePath ?? ""
    }

    func refreshClaudeStatus() {
        switch ClaudeCodeLinker.status() {
        case .notLinked:
            claudeLinked = false
            claudeNeedsPathUpdate = false
        case .linked(let command):
            claudeLinked = true
            claudeNeedsPathUpdate = !currentExecutablePath.isEmpty && command != currentExecutablePath
        }
    }

    func linkClaudeCode() {
        do {
            try ClaudeCodeLinker.link(executablePath: currentExecutablePath)
            refreshClaudeStatus()
            claudeStatusMessage = "Claude Code에 연결했습니다. Claude Code에서 /mcp로 확인해 주세요."
        } catch {
            claudeStatusMessage = error.localizedDescription
        }
    }

    func unlinkClaudeCode() {
        do {
            try ClaudeCodeLinker.unlink()
            refreshClaudeStatus()
            claudeStatusMessage = "Claude Code 연결을 해제했습니다."
        } catch {
            claudeStatusMessage = error.localizedDescription
        }
    }

    func refreshHookStatus() {
        let status = ClaudeHookLinker.status()
        hookLinked = status.isLinked
        hookNeedsPathUpdate = status.isStale(currentExecutablePath: currentExecutablePath)
        let approval = controller.agentSettings.load().aiApproval
        approvalEnabled = approval.enabled
        approvalWaitSec = approval.clampedWaitSec
    }

    func linkHook() {
        do {
            if !approvalEnabled { approvalEnabled = true }
            try ClaudeHookLinker.link(executablePath: currentExecutablePath,
                                      timeoutSec: controller.agentSettings.load().aiApproval.hookTimeoutSec)
            refreshHookStatus()
            hookStatusMessage = "연결했습니다. 새로 시작한 Claude Code 세션부터 적용됩니다. 원본은 settings.json.zerodeck-backup으로 보관했습니다."
        } catch {
            hookStatusMessage = error.localizedDescription
        }
    }

    func unlinkHook() {
        do {
            try ClaudeHookLinker.unlink()
            refreshHookStatus()
            hookStatusMessage = "아이패드 승인 연결을 해제했습니다."
        } catch {
            hookStatusMessage = error.localizedDescription
        }
    }

    private func saveApprovalSettings(_ edit: (inout AIApprovalSettings) -> Void) {
        do {
            let settings = try controller.agentSettings.update { edit(&$0.aiApproval) }
            controller.applyAgentSettings(settings)
        } catch {
            hookStatusMessage = "설정을 저장하지 못했습니다: \(error.localizedDescription)"
        }
    }

    func copyClaudeCommand() {
        guard !currentExecutablePath.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(ClaudeCodeLinker.cliCommand(executablePath: currentExecutablePath), forType: .string)
        claudeStatusMessage = "터미널 등록 명령을 클립보드에 복사했습니다."
    }

    /// 로그인할 때 자동 실행(SMAppService). /Applications에 설치된 앱에서 쓰는 것을 권장합니다.
    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            launchAtLoginMessage = nil
        } catch {
            launchAtLoginMessage = "설정하지 못했습니다: \(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
        if SMAppService.mainApp.status == .requiresApproval {
            launchAtLoginMessage = "시스템 설정 > 일반 > 로그인 항목에서 허용해 주세요."
        }
    }

    var corruptConfigNotice: String? {
        configStore.corruptBackupURL.map { "설정 파일을 읽지 못해 \($0.lastPathComponent)로 보관하고 기본 설정으로 시작했습니다." }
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
