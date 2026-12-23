import AppKit
import Foundation
import ZeroDeckKit

/// 맥 알림 센터 기록을 2초마다 읽어, 목록이 바뀌면 받겠다고 한 아이패드에 보냅니다.
/// 기록은 전체 디스크 접근 권한이 있어야 읽을 수 있습니다. 원본은 열지 않고 임시 폴더의 사본만 엽니다.
final class NotificationHub: @unchecked Sendable {
    static let interval: TimeInterval = 2

    private let queue = DispatchQueue(label: "zerodeck.notifications", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var subscribers: Set<String> = []
    private var snapshot = NotificationsSnapshotPayload(accessGranted: false)
    private var records: [String: NotificationRecord] = [:]
    private var lastSignature: String?
    private var appNames: [String: String] = [:]
    private var lastError: String?
    private let copyDirectory = FileManager.default.temporaryDirectory
        .appendingPathComponent("zerodeck-notifications", isDirectory: true)

    /// 아이패드로 보내기(server 쪽에서 설정)
    var send: (@Sendable (NotificationsSnapshotPayload, Set<String>) -> Void)?

    /// 아이패드가 notifications.get을 보냈을 때. 지금 목록을 새로 읽어 reply로 돌려줍니다(server 큐를 붙잡지 않음).
    func subscribe(deviceId: String, reply: @escaping @Sendable (NotificationsSnapshotPayload) -> Void) {
        queue.async {
            self.subscribers.insert(deviceId)
            self.startTimerIfNeeded()
            self.refresh(force: true, notify: false)
            reply(self.snapshot)
        }
    }

    /// 전체 디스크 접근 권한이 있는지(메뉴 막대 창 표시용)
    static var accessGranted: Bool {
        if case .failure(.accessDenied) = NotificationStore.checkAccess() { return false }
        return true
    }

    /// 연결이 끊긴 기기를 뺍니다. 받을 기기가 없으면 읽기를 멈춥니다.
    func prune(connected ids: [String]) {
        queue.async {
            self.subscribers.formIntersection(ids)
            if self.subscribers.isEmpty {
                self.timer?.cancel()
                self.timer = nil
            }
        }
    }

    /// 삭제할 알림의 기록
    func record(id: String) -> NotificationRecord? {
        queue.sync { records[id] }
    }

    /// 기록의 앱 이름(목록에 보낸 이름과 같음)
    func appName(for record: NotificationRecord) -> String {
        queue.sync { appName(for: record.bundleId) }
    }

    /// 삭제가 끝난 알림을 목록에서 바로 빼고 보냅니다. 다음 읽기에서 기록이 남아 있으면 다시 들어갑니다.
    func removeLocally(id: String) {
        removeLocally(ids: [id])
    }

    /// 여러 개를 한 번에 빼고 목록은 한 번만 보냅니다.
    func removeLocally(ids: [String]) {
        queue.async {
            let ids = Set(ids).filter { self.records[$0] != nil }
            guard !ids.isEmpty else { return }
            for id in ids { self.records[id] = nil }
            self.snapshot.items.removeAll { ids.contains($0.id) }
            self.send?(self.snapshot, self.subscribers)
            // 알림 센터가 기록을 지우는 데 시간이 조금 걸려, 잠시 뒤 다시 읽습니다.
            self.queue.asyncAfter(deadline: .now() + 0.8) { self.refresh(force: true, notify: true) }
        }
    }

    // MARK: 내부(queue에서 호출)

    private func startTimerIfNeeded() {
        guard timer == nil else { return }
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + Self.interval, repeating: Self.interval, leeway: .milliseconds(300))
        t.setEventHandler { [weak self] in self?.refresh(force: false, notify: true) }
        t.resume()
        timer = t
    }

    private func refresh(force: Bool, notify: Bool) {
        let previous = snapshot
        let source = NotificationStore.defaultDatabaseURL
        switch NotificationStore.checkAccess(source) {
        case .failure(.accessDenied):
            snapshot = NotificationsSnapshotPayload(accessGranted: false)
            records = [:]
            lastSignature = nil
        case .failure(.missing):
            snapshot = NotificationsSnapshotPayload(accessGranted: true)
            records = [:]
            lastSignature = nil
            logOnce("알림 센터 기록 파일이 없습니다.")
        case .failure(let e):
            logOnce("알림 센터 기록을 열지 못했습니다: \(e)")
        case .success:
            let signature = NotificationStore.signature(source)
            if !force, signature == lastSignature, previous.accessGranted { return }
            do {
                let copy = try NotificationStore.copyDatabase(from: source, to: copyDirectory)
                let list = try NotificationStore.readRecords(databaseAt: copy)
                lastSignature = signature
                records = Dictionary(list.map { ($0.stableId, $0) }, uniquingKeysWith: { a, _ in a })
                snapshot = NotificationsSnapshotPayload(accessGranted: true,
                                                        items: list.map { $0.notification(appName: appName(for: $0.bundleId)) })
                lastError = nil
            } catch NotificationStoreError.accessDenied {
                snapshot = NotificationsSnapshotPayload(accessGranted: false)
                records = [:]
            } catch {
                logOnce("알림 센터 기록을 읽지 못했습니다: \(error)")
            }
            // 사본에는 알림 내용이 있으니 읽은 뒤 바로 지웁니다.
            try? FileManager.default.removeItem(at: copyDirectory)
        }
        if notify, snapshot != previous, !subscribers.isEmpty {
            send?(snapshot, subscribers)
        }
    }

    private func appName(for bundleId: String) -> String {
        if let name = appNames[bundleId] { return name }
        var name = bundleId
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) {
            name = FileManager.default.displayName(atPath: url.path)
            if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
        } else if bundleId.isEmpty {
            name = "알 수 없는 앱"
        }
        appNames[bundleId] = name
        return name
    }

    private func logOnce(_ text: String) {
        guard text != lastError else { return }
        lastError = text
        AgentLog.shared.log(text)
    }
}
