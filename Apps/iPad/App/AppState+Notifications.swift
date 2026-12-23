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

    /// 앱별로 묶은 알림(가장 최근 알림이 온 앱부터, 묶음 안은 최신순)
    var macNotificationGroups: [MacNotificationGroup] {
        var order: [String] = []
        var map: [String: [MacNotification]] = [:]
        for item in visibleMacNotifications {
            if map[item.bundleId] == nil { order.append(item.bundleId) }
            map[item.bundleId, default: []].append(item)
        }
        return order.map { MacNotificationGroup(bundleId: $0, items: map[$0] ?? []) }
    }

    /// 알림 카드에 쓸 앱 아이콘 중 없는 것을 맥에 요청합니다(앱마다 한 번).
    func ensureNotificationIcons() {
        guard isConnected else { return }
        let ids = Set(visibleMacNotifications.map(\.bundleId)).filter {
            !$0.isEmpty && appIconImage($0) == nil && !requestedNotificationIconIds.contains($0)
        }
        guard !ids.isEmpty else { return }
        requestedNotificationIconIds.formUnion(ids)
        Task { await ensureAssets(extraBundleIds: ids) }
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

    /// 알림 여러 개를 지웁니다(그룹 삭제, 모두 지우기). 목록에서 먼저 숨기고, 맥에서 지우지 못한 알림은 다시 보입니다.
    /// 맥 에이전트가 여러 개 삭제를 모르면 notification.dismiss를 하나씩 차례로 보냅니다.
    func dismissMacNotifications(_ items: [MacNotification]) {
        guard !items.isEmpty else { return }
        if items.count == 1 { return dismissMacNotification(items[0]) }
        guard isConnected else {
            notificationError = "맥에 연결되지 않아 알림을 삭제하지 못했습니다."
            return
        }
        notificationError = nil
        let ids = items.map(\.id)
        hiddenNotificationIds.formUnion(ids)
        Task {
            if macNotificationsBatchSupported {
                do {
                    let reply = try await connection.request(
                        .notificationDismissBatch, NotificationDismissBatchPayload(ids: ids),
                        expecting: NotificationDismissBatchResultPayload.self,
                        timeout: MacNotifications.batchTimeout(count: ids.count) + 5)
                    if !reply.payload.failed.isEmpty {
                        hiddenNotificationIds.subtract(reply.payload.failed)
                        notificationError = reply.payload.reason ?? "맥 알림 센터에서 일부 알림을 삭제하지 못했습니다."
                    }
                } catch {
                    hiddenNotificationIds.subtract(ids)
                    notificationError = "맥 응답이 없어 알림을 삭제하지 못했습니다."
                }
                return
            }
            // 예전 맥 에이전트: 하나씩 차례로(맥에서도 한 번에 하나씩 처리합니다)
            var failures = 0
            var lastReason: String?
            for id in ids {
                do {
                    let reply = try await connection.request(.notificationDismiss, NotificationDismissPayload(id: id),
                                                             expecting: NotificationDismissResultPayload.self)
                    if !reply.payload.ok {
                        failures += 1
                        lastReason = reply.payload.reason
                        hiddenNotificationIds.remove(id)
                    }
                } catch {
                    failures += 1
                    lastReason = "맥 응답이 없어 일부 알림을 삭제하지 못했습니다."
                    hiddenNotificationIds.remove(id)
                }
            }
            if failures > 0 {
                notificationError = failures == ids.count
                    ? (lastReason ?? "맥 알림 센터에서 삭제하지 못했습니다.")
                    : "알림 \(failures)개를 삭제하지 못했습니다. \(lastReason ?? "")"
            }
        }
    }
}

/// 같은 앱의 알림 묶음
struct MacNotificationGroup: Identifiable, Equatable {
    var bundleId: String
    var items: [MacNotification]
    var id: String { bundleId }
    var appName: String { items.first?.appName ?? bundleId }
}
