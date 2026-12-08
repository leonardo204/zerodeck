#if os(macOS)
import AppKit
import Foundation

/// 맥에서 개별 동작을 실행합니다(설계서 6절).
public struct MacActionPerformer: ActionPerforming {
    public let activator: TargetActivator

    public init(workspace: any WorkspaceProviding = MacWorkspace()) {
        activator = TargetActivator(workspace: workspace)
    }

    public func perform(_ action: Action) async throws(ActionFailure) {
        switch action {
        case .hotkey(let hotkey):
            try await withTarget(hotkey.target) { () throws(ActionFailure) in
                // 창 배치(fn + control + 방향키)는 메뉴 항목을 직접 누르고, 찾지 못하면 키 입력으로 보냅니다.
                if MenuShortcutPresser.prefersMenuPress(hotkey), await MenuShortcutPresser.press(hotkey) { return }
                try await KeyboardSynth.sendHotkey(hotkey)
            }
        case .text(let input):
            try await withTarget(input.target) { () throws(ActionFailure) in
                switch input.method {
                case .unicode: try await KeyboardSynth.typeUnicode(input.text)
                case .paste: try await KeyboardSynth.paste(input.text)
                }
            }
        case .appOpen(let rawId):
            let bundleId = await Self.resolve(rawId)
            if await activator.workspace.isRunning(bundleId) {
                await activator.workspace.activate(bundleId)
            } else {
                try await activator.workspace.launch(bundleId)
            }
        case .appQuit(let rawId):
            let bundleId = await Self.resolve(rawId)
            await MainActor.run {
                NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).forEach { $0.terminate() }
            }
        case .openURL(let string):
            guard let url = URL(string: string) else { throw ActionFailure(.invalid, "잘못된 주소") }
            let ok = await MainActor.run { NSWorkspace.shared.open(url) }
            if !ok { throw ActionFailure(.invalid, "주소를 열지 못했습니다.") }
        case .openPath(let path):
            let expanded = (path as NSString).expandingTildeInPath
            guard FileManager.default.fileExists(atPath: expanded) else {
                throw ActionFailure(.invalid, "파일이나 폴더를 찾지 못했습니다: \(path)")
            }
            let ok = await MainActor.run { NSWorkspace.shared.open(URL(fileURLWithPath: expanded)) }
            if !ok { throw ActionFailure(.invalid, "열지 못했습니다: \(path)") }
        case .media(let command):
            await MediaKeys.send(command)
        case .volume(let command):
            // 높이기, 낮추기, 음소거는 키보드 볼륨 키와 같은 신호로 보냅니다(시스템 볼륨, 볼륨 표시).
            // 손쉬운 사용 권한이 없거나 값 지정이면 CoreAudio로 직접 바꿉니다.
            if case .set = command {
                try SystemAudio.apply(command)
            } else if AXIsProcessTrusted() {
                await MediaKeys.sendVolumeKey(command)
            } else {
                try SystemAudio.apply(command)
            }
        case .shortcut(let name, let input):
            try await runShortcut(name: name, input: input)
        case .appleScript(let source):
            try await runAppleScript(source)
        case .shell(let command, _):
            let out = try await ProcessRunner.run("/bin/zsh", ["-lc", command], timeout: TimeInterval(action.timeoutSec))
            if out.status != 0 { throw scriptFailure(out) }
        case .system(let command):
            try await runSystem(command)
        case .sequence, .page:
            // ActionExecutor가 처리합니다.
            break
        }
    }

    /// "기본 브라우저" 같은 특수 값을 실제 번들 식별자로 바꿉니다.
    @MainActor
    public static func resolve(_ bundleId: String) -> String {
        guard bundleId == ActionTarget.defaultBrowser else { return bundleId }
        if let url = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!),
           let id = Bundle(url: url)?.bundleIdentifier {
            return id
        }
        return "com.apple.Safari"
    }

    /// 대상 앱이 있으면 활성화를 확인한 뒤 실행하고, 필요하면 이전 앱으로 되돌립니다.
    private func withTarget(_ target: ActionTarget?,
                            _ body: () async throws(ActionFailure) -> Void) async throws(ActionFailure) {
        guard let target else {
            try await body()
            return
        }
        let bundleId = await Self.resolve(target.bundleId)
        let (_, previous) = try await activator.activate(bundleId)
        try await body()
        if target.returnToPrevious, let previous, previous != bundleId {
            try? await Task.sleep(for: .milliseconds(300))
            await activator.workspace.activate(previous)
        }
    }

    private func runShortcut(name: String, input: String?) async throws(ActionFailure) {
        var args = ["run", name]
        var tempURL: URL?
        if let input {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("zerodeck-input-\(UUID().uuidString).txt")
            try? Data(input.utf8).write(to: url)
            args += ["--input-path", url.path]
            tempURL = url
        }
        defer { if let tempURL { try? FileManager.default.removeItem(at: tempURL) } }
        let out = try await ProcessRunner.run("/usr/bin/shortcuts", args, timeout: 60)
        if out.status != 0 { throw scriptFailure(out) }
    }

    /// osascript로 실행합니다. 제한 시간에 프로세스를 끝낼 수 있고, 자동화 권한은 에이전트 기준으로 요청됩니다.
    private func runAppleScript(_ source: String) async throws(ActionFailure) {
        let out = try await ProcessRunner.run("/usr/bin/osascript", ["-"], timeout: 10, stdin: Data(source.utf8))
        guard out.status == 0 else {
            if out.stderr.contains("-1743") || out.stderr.contains("-1744") {
                throw ActionFailure(.permissionAutomation, String(out.stderr.prefix(500)))
            }
            throw scriptFailure(out)
        }
    }

    private func scriptFailure(_ out: ProcessRunner.Output) -> ActionFailure {
        let detail = out.stderr.isEmpty ? out.stdout : out.stderr
        return ActionFailure(.script, "종료 코드 \(out.status): \(String(detail.prefix(500)))")
    }

    private func runSystem(_ command: SystemCommand) async throws(ActionFailure) {
        switch command {
        case .lockScreen:
            try await KeyboardSynth.sendHotkey(Hotkey(key: "q", modifiers: [.control, .cmd]))
            try? await Task.sleep(for: .seconds(1))
            if !ScreenLock.isLocked {
                // 단축키로 잠기지 않으면 화면을 끕니다. "즉시 암호 요구" 설정이 켜져 있어야 잠깁니다.
                _ = try await ProcessRunner.run("/usr/bin/pmset", ["displaysleepnow"], timeout: 5)
            }
        case .screenshot:
            try await KeyboardSynth.sendHotkey(Hotkey(key: "5", modifiers: [.cmd, .shift]))
        case .missionControl:
            let out = try await ProcessRunner.run("/usr/bin/open", ["-a", "Mission Control"], timeout: 5)
            if out.status != 0 { throw scriptFailure(out) }
        case .showDesktop:
            try await KeyboardSynth.sendHotkey(Hotkey(key: "f11"))
        case .sleepDisplay:
            let out = try await ProcessRunner.run("/usr/bin/pmset", ["displaysleepnow"], timeout: 5)
            if out.status != 0 { throw scriptFailure(out) }
        }
    }
}
#endif
