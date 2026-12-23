import Foundation
import ZeroDeckKit

/// 맥 알림 목록과 삭제(맥 에이전트가 "macNotifications" 기능을 알릴 때만)
extension AppState {
    /// 화면에 보일 알림(삭제 요청 중인 알림 제외, 최신순)
    var visibleMacNotifications: [MacNotification] {
        (macNotifications?.items ?? [])
            .filter { !hiddenNotificationIds.contains($0.id) }
            .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }

    /// 아직 알림 목록에서 보지 않은 알림 수
    var unreadMacNotificationCount: Int {
        visibleMacNotifications.filter { !seenNotificationIds.contains($0.id) }.count
    }

    func requestMacNotifications() {
        guard macNotificationsSupported, isConnected else { return }
        Task {
            if let reply = try? await connection.request(.notificationsGet, EmptyPayload(),
                                                         expecting: NotificationsSnapshotPayload.self) {
                applyMacNotifications(reply.payload)
            }
        }
    }

    func applyMacNotifications(_ payload: NotificationsSnapshotPayload) {
        macNotifications = payload
        // 맥에서 사라진 알림은 숨김 목록과 본 목록에서도 뺍니다.
        let ids = Set(payload.items.map(\.id))
        hiddenNotificationIds.formIntersection(ids)
        let seen = seenNotificationIds.intersection(ids)
        if seen != seenNotificationIds { setSeenNotifications(seen) }
        if notificationsVisible { markMacNotificationsSeen() }
    }

    /// 알림 목록을 연 동안 보이는 알림은 모두 본 것으로 둡니다.
    func markMacNotificationsSeen() {
        let all = seenNotificationIds.union(visibleMacNotifications.map(\.id))
        if all != seenNotificationIds { setSeenNotifications(all) }
    }

    private func setSeenNotifications(_ ids: Set<String>) {
        seenNotificationIds = ids
        UserDefaults.standard.set(Array(ids), forKey: "seenMacNotifications")
    }

    /// 알림을 지웁니다. 목록에서 먼저 숨기고, 맥에서 지우지 못하면 다시 보이고 이유를 알려 줍니다.
    func dismissMacNotification(_ item: MacNotification) {
        guard isConnected else {
            notificationError = "맥에 연결되지 않아 알림을 삭제하지 못했습니다."
            return
        }
        notificationError = nil
        hiddenNotificationIds.insert(item.id)
        Task {
            do {
                let reply = try await connection.request(.notificationDismiss, NotificationDismissPayload(id: item.id),
                                                         expecting: NotificationDismissResultPayload.self)
                if !reply.payload.ok {
                    hiddenNotificationIds.remove(item.id)
                    notificationError = reply.payload.reason ?? "맥 알림 센터에서 삭제하지 못했습니다."
                }
            } catch {
                hiddenNotificationIds.remove(item.id)
                notificationError = "맥 응답이 없어 알림을 삭제하지 못했습니다."
            }
        }
    }
}
