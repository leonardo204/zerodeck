import Foundation

/// 맥이 보낸 알림 목록을 차례로 비교해 새로 온 알림을 가려냅니다(연결 한 번 동안만 씁니다).
/// 연결 후 처음 받은 목록은 이미 와 있던 알림이므로 새 알림으로 보지 않습니다.
public struct NotificationArrivals: Equatable, Sendable {
    private var started = false
    private var known: Set<String> = []
    /// 지금까지 받은 알림 중 가장 최근 시각
    private var latest: Date?

    public init() {}

    /// 목록을 기록하고 새로 온 알림만 돌려줍니다.
    /// 맥은 최신 100개만 보내므로 맥에서 알림을 지우면 더 오래된 알림이 목록에 들어올 수 있습니다. 이런 알림은 시각으로 걸러냅니다.
    public mutating func receive(_ payload: NotificationsSnapshotPayload) -> [MacNotification] {
        // 권한이 없어 읽지 못한 목록은 기준으로 쓰지 않습니다.
        guard payload.accessGranted else { return [] }
        let isFirst = !started
        started = true
        let arrived = payload.items.filter { item in
            guard !isFirst, !known.contains(ClearedNotifications.key(for: item)) else { return false }
            guard let date = item.date, let latest else { return true }
            return date >= latest
        }
        known.formUnion(payload.items.map(ClearedNotifications.key(for:)))
        latest = (payload.items.compactMap(\.date) + [latest].compactMap { $0 }).max()
        return arrived
    }
}
