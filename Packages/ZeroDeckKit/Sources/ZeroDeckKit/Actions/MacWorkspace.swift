#if os(macOS)
import AppKit
import CoreGraphics

/// NSWorkspace 기반 작업 공간
public struct MacWorkspace: WorkspaceProviding {
    public init() {}

    public func frontmostBundleId() async -> String? {
        await MainActor.run { NSWorkspace.shared.frontmostApplication?.bundleIdentifier }
    }

    public func isRunning(_ bundleId: String) async -> Bool {
        await MainActor.run { !NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).isEmpty }
    }

    public func launch(_ bundleId: String) async throws(ActionFailure) {
        guard let url = await MainActor.run(body: { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) }) else {
            throw ActionFailure(.appNotFound, bundleId)
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        do {
            _ = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
        } catch {
            throw ActionFailure(.appNotFound, error.localizedDescription)
        }
    }

    public func activate(_ bundleId: String) async {
        await MainActor.run {
            guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).first else { return }
            if !app.activate() {
                // 첫 시도가 실패하면 모든 창을 함께 올리는 옵션으로 한 번 더 시도합니다(설계서 10절).
                app.activate(options: [.activateAllWindows])
            }
        }
    }

    public func waitForActivation(of bundleId: String, timeout: TimeInterval) async -> Bool {
        let waiter = ActivationWaiter(bundleId: bundleId)
        return await waiter.wait(timeout: timeout)
    }

    public func hasWindowOnActiveSpace(_ bundleId: String) async -> Bool {
        let pids = await MainActor.run {
            NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).map(\.processIdentifier)
        }
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return false }
        return list.contains { info in
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, pids.contains(pid) else { return false }
            return (info[kCGWindowLayer as String] as? Int) == 0
        }
    }
}

/// 활성화 알림 대기
private final class ActivationWaiter: @unchecked Sendable {
    let bundleId: String
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Bool, Never>?
    private var observer: NSObjectProtocol?

    init(bundleId: String) { self.bundleId = bundleId }

    func wait(timeout: TimeInterval) async -> Bool {
        await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            lock.withLock { continuation = c }
            let center = NSWorkspace.shared.notificationCenter
            let obs = center.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                         object: nil, queue: nil) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                if app?.bundleIdentifier == self?.bundleId { self?.finish(true) }
            }
            lock.withLock { observer = obs }
            // 알림 등록 전에 이미 바뀌었을 수 있으므로 한 번 확인합니다.
            DispatchQueue.main.async { [weak self] in
                if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == self?.bundleId { self?.finish(true) }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak self] in self?.finish(false) }
        }
    }

    private func finish(_ value: Bool) {
        let (c, obs): (CheckedContinuation<Bool, Never>?, NSObjectProtocol?) = lock.withLock {
            defer { continuation = nil; observer = nil }
            return (continuation, observer)
        }
        if let obs { NSWorkspace.shared.notificationCenter.removeObserver(obs) }
        c?.resume(returning: value)
    }
}
#endif
