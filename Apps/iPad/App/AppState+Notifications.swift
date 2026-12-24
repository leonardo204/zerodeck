import Foundation
import ZeroDeckKit

/// 맥 알림 목록 보기와 지우기(맥 에이전트가 "macNotifications" 기능을 알릴 때만).
/// 지우기는 아이패드 목록에서만 처리합니다. 맥에는 아무것도 보내지 않으며 맥 알림 센터의 알림은 그대로 있습니다.
extension AppState {
    /// 화면에 보일 알림(아이패드에서 지운 알림 제외, 최신순)
    var visibleMacNotifications: [MacNotification] {
        clearedNotifications.visible(macNotifications?.items ?? [])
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
        let arrived = notificationArrivals.receive(payload)
        // 맥에서 사라진 알림과 같은 고유 값으로 다시 온 알림은 본 목록에서 뺍니다.
        let ids = Set(payload.items.map(\.id))
        let seen = seenNotificationIds.intersection(ids).subtracting(arrived.map(\.id))
        if seen != seenNotificationIds { setSeenNotifications(seen) }
        if !arrived.isEmpty && autoShowNotifications && !showNotifications {
            pendingNotificationsOpen = true
            openPendingNotifications()
        }
        if notificationsVisible { markMacNotificationsSeen() }
    }

    /// 버튼 편집 중이거나 다른 창이 떠 있으면 알림 화면을 자동으로 열지 않고 끝날 때까지 미룹니다.
    var notificationsAutoOpenBlocked: Bool {
        isEditing || connection.showSetup || showSettings || showStatEditor || showProfiles
            || editorTarget != nil || pageSettingsId != nil
    }

    /// 새 알림 때문에 미뤄 둔 자동 열기를 처리합니다.
    func openPendingNotifications() {
        guard pendingNotificationsOpen, !notificationsAutoOpenBlocked else { return }
        pendingNotificationsOpen = false
        // 미루는 동안 맥에서 지워졌거나 이미 본 알림이면 열지 않습니다.
        if unreadMacNotificationCount > 0 { showNotifications = true }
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

    /// 알림을 아이패드 목록에서만 지웁니다(하나, 앱별 묶음, 전체). 지운 기록은 기기에 저장해 다시 연결하거나 앱을 다시 실행해도 유지합니다.
    func clearMacNotifications(_ items: [MacNotification]) {
        guard !items.isEmpty else { return }
        clearedNotifications.clear(items, current: macNotifications?.items ?? [])
        UserDefaults.standard.set(clearedNotifications.keys, forKey: "clearedMacNotifications")
    }

    /// "모두 지우기": 보이는 알림을 아이패드 목록에서 모두 지우고 알림 화면을 닫습니다.
    func clearAllMacNotifications() {
        clearMacNotifications(visibleMacNotifications)
        showNotifications = false
    }
}

/// 같은 앱의 알림 묶음
struct MacNotificationGroup: Identifiable, Equatable {
    var bundleId: String
    var items: [MacNotification]
    var id: String { bundleId }
    var appName: String { items.first?.appName ?? bundleId }
}
