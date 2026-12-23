import Foundation

// MARK: 맥 알림 메시지
//
// 맥 에이전트는 알림 센터 데이터베이스를 읽어 아이패드에 목록을 보내고, 아이패드에서 지운 알림은
// 손쉬운 사용 기능으로 맥 알림 센터에서도 지웁니다.
// - 맥 에이전트가 auth.ok features에 "macNotifications"를 넣을 때만 아이패드가 notifications.* 메시지를 보냅니다.
// - 예전 아이패드 앱은 notifications.snapshot을 모르는 종류로 보고 무시합니다(머리 부분 해석 실패 시 버림).

public enum MacNotifications {
    /// auth.ok features에 넣는 이름
    public static let feature = "macNotifications"
    /// 아이패드로 보낼 최대 알림 수(최신순)
    public static let maxItems = 100
    /// 제목, 부제, 본문 최대 글자 수
    public static let maxTextLength = 500
}

/// 맥 알림 하나
public struct MacNotification: Codable, Equatable, Hashable, Sendable, Identifiable {
    /// 알림 고유 값(알림 센터 기록의 uuid, 없으면 "rec-" + 기록 번호)
    public var id: String
    public var bundleId: String
    public var appName: String
    public var title: String
    public var subtitle: String?
    public var body: String
    /// 알림이 온 시각
    public var date: Date?

    public init(id: String, bundleId: String, appName: String, title: String, subtitle: String? = nil,
                body: String, date: Date? = nil) {
        self.id = id
        self.bundleId = bundleId
        self.appName = appName
        self.title = title
        self.subtitle = subtitle
        self.body = body
        self.date = date
    }
}

/// notifications.snapshot: 맥 알림 센터의 지금 목록(최신순)
public struct NotificationsSnapshotPayload: Codable, Equatable, Sendable {
    /// 맥 에이전트에 전체 디스크 접근 권한이 있어 알림 기록을 읽을 수 있는지
    public var accessGranted: Bool
    public var items: [MacNotification]

    public init(accessGranted: Bool, items: [MacNotification] = []) {
        self.accessGranted = accessGranted
        self.items = items
    }
}

/// notification.dismiss
public struct NotificationDismissPayload: Codable, Equatable, Sendable {
    public var id: String
    public init(id: String) { self.id = id }
}

/// notification.dismissResult
public struct NotificationDismissResultPayload: Codable, Equatable, Sendable {
    public var id: String
    public var ok: Bool
    /// 실패 이유(아이패드에 그대로 보여 줄 문장)
    public var reason: String?

    public init(id: String, ok: Bool, reason: String? = nil) {
        self.id = id
        self.ok = ok
        self.reason = reason
    }
}
