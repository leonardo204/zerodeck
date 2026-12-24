import Foundation
import Testing
@testable import ZeroDeckKit

@Suite("새로 온 맥 알림 가려내기")
struct NotificationArrivalsTests {
    private func item(_ id: String, _ seconds: TimeInterval?) -> MacNotification {
        MacNotification(id: id, bundleId: "a", appName: "A", title: id, body: "",
                        date: seconds.map { Date(timeIntervalSince1970: $0) })
    }
    private func snap(_ items: MacNotification...) -> NotificationsSnapshotPayload {
        NotificationsSnapshotPayload(accessGranted: true, items: items)
    }

    @Test("연결 후 첫 목록은 새 알림이 아니고, 그 뒤에 온 것만 새 알림")
    func firstIsBaseline() {
        var a = NotificationArrivals()
        #expect(a.receive(snap(item("1", 10))).isEmpty)
        #expect(a.receive(snap(item("2", 20), item("1", 10))).map(\.id) == ["2"])
        #expect(a.receive(snap(item("2", 20), item("1", 10))).isEmpty)
    }

    @Test("빈 목록에서 시작해도 첫 알림을 찾음")
    func emptyBaseline() {
        var a = NotificationArrivals()
        #expect(a.receive(snap()).isEmpty)
        #expect(a.receive(snap(item("1", 10))).map(\.id) == ["1"])
    }

    @Test("맥에서 지워 오래된 알림이 목록에 들어와도 새 알림이 아님")
    func olderSurfaced() {
        var a = NotificationArrivals()
        _ = a.receive(snap(item("3", 30), item("2", 20)))
        #expect(a.receive(snap(item("2", 20), item("1", 10))).isEmpty)
    }

    @Test("목록이 잠시 비었다가 돌아와도 새 알림이 아님")
    func flicker() {
        var a = NotificationArrivals()
        _ = a.receive(snap(item("1", 10)))
        #expect(a.receive(snap()).isEmpty)
        #expect(a.receive(snap(item("1", 10))).isEmpty)
    }

    @Test("같은 초에 온 다른 알림과 같은 고유 값으로 다시 온 알림은 새 알림")
    func sameSecondAndRedelivered() {
        var a = NotificationArrivals()
        _ = a.receive(snap(item("1", 10)))
        #expect(a.receive(snap(item("2", 10), item("1", 10))).map(\.id) == ["2"])
        #expect(a.receive(snap(item("1", 40), item("2", 10))).map(\.id) == ["1"])
    }

    @Test("권한이 없던 목록 다음에 받은 목록은 기준으로만 씀")
    func accessDenied() {
        var a = NotificationArrivals()
        #expect(a.receive(NotificationsSnapshotPayload(accessGranted: false)).isEmpty)
        #expect(a.receive(snap(item("1", 10))).isEmpty)
    }
}
