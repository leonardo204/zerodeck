import Foundation
import Testing
@testable import ZeroDeckKit

@Suite("아이패드에서만 지운 맥 알림")
struct ClearedNotificationsTests {
    private func item(_ id: String, _ seconds: TimeInterval? = 100) -> MacNotification {
        MacNotification(id: id, bundleId: "app", appName: "App", title: id, body: "",
                        date: seconds.map { Date(timeIntervalSince1970: $0) })
    }

    @Test("키는 고유 값과 시각으로 만들고, 시각이 없으면 고유 값만 씀")
    func key() {
        #expect(ClearedNotifications.key(for: item("a", 100.9)) == "a|100")
        #expect(ClearedNotifications.key(for: item("a", nil)) == "a")
    }

    @Test("지운 알림은 새 목록과 재실행 뒤에도 숨기고, 새 알림은 보임")
    func staysHidden() {
        var cleared = ClearedNotifications()
        cleared.clear([item("a")], current: [item("a"), item("b")])
        #expect(cleared.visible([item("c", 200), item("a"), item("b")]).map(\.id) == ["c", "b"])
        let restored = ClearedNotifications(keys: cleared.keys)
        #expect(restored == cleared)
        #expect(restored.visible([item("a")]).isEmpty)
    }

    @Test("같은 고유 값이라도 시각이 새로우면 다시 보임")
    func redelivered() {
        var cleared = ClearedNotifications()
        cleared.clear([item("a", 100)], current: [item("a", 100)])
        #expect(cleared.visible([item("a", 200)]).count == 1)
    }

    @Test("목록에서 빠졌다가 돌아온 알림은 계속 숨김")
    func absentThenBack() {
        var cleared = ClearedNotifications()
        cleared.clear([item("a")], current: [item("a")])
        #expect(cleared.visible([]).isEmpty)
        cleared.clear([item("b")], current: [item("b")])
        #expect(cleared.visible([item("a"), item("b")]).isEmpty)
    }

    @Test("같은 알림을 거듭 지워도 한 번만 기록")
    func noDuplicates() {
        var cleared = ClearedNotifications(keys: ["x", "x"])
        cleared.clear([item("a"), item("a")], current: [])
        cleared.clear([item("a")], current: [])
        #expect(cleared.keys == ["x", "a|100"])
    }

    @Test("한도를 넘으면 오래된 키부터 버리고, 지금 목록에 있는 키는 보관")
    func trimming() {
        var cleared = ClearedNotifications()
        cleared.clear(["a", "b", "c", "d"].map { item($0) }, current: [item("a")], limit: 2)
        #expect(cleared.keys == ["a|100", "d|100"])
        #expect(cleared.visible([item("a"), item("b")]).map(\.id) == ["b"])
        let all = ["e", "f", "g"].map { item($0) }
        cleared.clear(all, current: all, limit: 2)
        #expect(cleared.keys == ["e|100", "f|100", "g|100"])
    }
}
