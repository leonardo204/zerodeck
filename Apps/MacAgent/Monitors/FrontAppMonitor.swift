import AppKit
import ZeroDeckKit

/// 앞에 있는 앱을 감지합니다(설계서 7절).
final class FrontAppMonitor: @unchecked Sendable {
    private let lock = NSLock()
    private var _current: FrontApp?
    private var observer: NSObjectProtocol?
    var onChange: (@Sendable (FrontApp) -> Void)?

    var current: FrontApp? { lock.withLock { _current } }

    func start() {
        update(NSWorkspace.shared.frontmostApplication)
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.update(app)
        }
    }

    private func update(_ app: NSRunningApplication?) {
        guard let app, let bundleId = app.bundleIdentifier else { return }
        let front = FrontApp(bundleId: bundleId, name: app.localizedName ?? bundleId)
        lock.withLock { _current = front }
        onChange?(front)
    }
}
