import Foundation
import SQLite3
import Testing
@testable import ZeroDeckKit

@Suite("맥 알림 기록 읽기")
struct MacNotificationsTests {
    static func plist(app: String, title: String?, subtitle: String? = nil, body: String?, iden: String? = nil,
                      date: Double = 788_000_000) throws -> Data {
        var req: [String: Any] = [:]
        if let title { req["titl"] = title }
        if let subtitle { req["subt"] = subtitle }
        if let body { req["body"] = body }
        if let iden { req["iden"] = iden }
        let dict: [String: Any] = ["app": app, "date": date, "req": req, "styl": 1]
        return try PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0)
    }

    /// 알림 센터와 같은 형식의 시험용 데이터베이스
    final class Fixture {
        let dir: URL
        let url: URL
        var db: OpaquePointer?

        init(wal: Bool = false, withUUID: Bool = true, withDelivered: Bool = true) throws {
            dir = FileManager.default.temporaryDirectory.appendingPathComponent("zd-nc-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            url = dir.appendingPathComponent("db")
            #expect(sqlite3_open(url.path, &db) == SQLITE_OK)
            if wal { exec("PRAGMA journal_mode=WAL; PRAGMA wal_autocheckpoint=0;") }
            exec("CREATE TABLE app (app_id INTEGER PRIMARY KEY, identifier VARCHAR, badge INTEGER NULL)")
            var cols = ["rec_id INTEGER PRIMARY KEY", "app_id INTEGER"]
            if withUUID { cols.append("uuid BLOB") }
            cols.append("data BLOB")
            cols += ["request_date REAL", "request_last_date REAL"]
            if withDelivered { cols.append("delivered_date REAL") }
            cols += ["presented Bool", "style INTEGER", "snooze_fire_date REAL"]
            exec("CREATE TABLE record (\(cols.joined(separator: ", ")))")
        }

        deinit {
            sqlite3_close(db)
            try? FileManager.default.removeItem(at: dir)
        }

        func exec(_ sql: String) {
            #expect(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK, "\(String(cString: sqlite3_errmsg(db)))")
        }

        func addApp(_ id: Int, _ identifier: String) {
            exec("INSERT INTO app (app_id, identifier) VALUES (\(id), '\(identifier)')")
        }

        func addRecord(_ recId: Int, app: Int, uuid: UUID?, data: Data, delivered: Double?, hasUUID: Bool = true,
                       hasDelivered: Bool = true) {
            var names = ["rec_id", "app_id"]
            if hasUUID { names.append("uuid") }
            names.append("data")
            if hasDelivered { names.append("delivered_date") }
            let marks = names.map { _ in "?" }.joined(separator: ",")
            var stmt: OpaquePointer?
            #expect(sqlite3_prepare_v2(db, "INSERT INTO record (\(names.joined(separator: ","))) VALUES (\(marks))", -1, &stmt, nil) == SQLITE_OK)
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            var i: Int32 = 1
            sqlite3_bind_int64(stmt, i, Int64(recId)); i += 1
            sqlite3_bind_int64(stmt, i, Int64(app)); i += 1
            if hasUUID {
                if let uuid {
                    var raw = uuid.uuid
                    _ = withUnsafeBytes(of: &raw) { sqlite3_bind_blob(stmt, i, $0.baseAddress, 16, transient) }
                } else {
                    sqlite3_bind_null(stmt, i)
                }
                i += 1
            }
            _ = data.withUnsafeBytes { sqlite3_bind_blob(stmt, i, $0.baseAddress, Int32(data.count), transient) }
            i += 1
            if hasDelivered {
                if let delivered { sqlite3_bind_double(stmt, i, delivered) } else { sqlite3_bind_null(stmt, i) }
            }
            #expect(sqlite3_step(stmt) == SQLITE_DONE)
            sqlite3_finalize(stmt)
        }
    }

    @Test("plist 해석: 제목, 부제, 본문, 앱, 시각")
    func decodePlist() throws {
        let data = try Self.plist(app: "com.apple.Notes", title: " 메모 ", subtitle: "부제", body: "본문 내용", iden: "abc")
        let f = try #require(NotificationRecordDecoder.decode(data))
        #expect(f.bundleId == "com.apple.Notes")
        #expect(f.title == "메모")
        #expect(f.subtitle == "부제")
        #expect(f.body == "본문 내용")
        #expect(f.requestId == "abc")
        #expect(f.date == Date(timeIntervalSinceReferenceDate: 788_000_000))
        #expect(NotificationRecordDecoder.decode(Data("not a plist".utf8)) == nil)
        // req가 없으면 빈 제목, 빈 본문
        let empty = try PropertyListSerialization.data(fromPropertyList: ["app": "x"], format: .binary, options: 0)
        #expect(NotificationRecordDecoder.decode(empty)?.title == "")
    }

    @Test("기록을 최신순으로 읽고 uuid와 번들 ID를 붙임")
    func readRecords() throws {
        let fx = try Fixture()
        fx.addApp(1, "com.apple.Notes")
        fx.addApp(2, "com.microsoft.teams2")
        let u1 = UUID(), u2 = UUID()
        fx.addRecord(10, app: 1, uuid: u1, data: try Self.plist(app: "com.apple.Notes", title: "오래된", body: "하나"), delivered: 100)
        fx.addRecord(11, app: 2, uuid: u2, data: try Self.plist(app: "com.microsoft.teams2", title: "새", subtitle: "팀", body: "둘"), delivered: 200)
        // 제목과 본문이 없는 기록과 깨진 plist는 뺍니다.
        fx.addRecord(12, app: 1, uuid: UUID(), data: try Self.plist(app: "com.apple.Notes", title: nil, body: nil), delivered: 300)
        fx.addRecord(13, app: 1, uuid: UUID(), data: Data("broken".utf8), delivered: 400)

        let records = try NotificationStore.readRecords(databaseAt: fx.url)
        #expect(records.map(\.recId) == [11, 10])
        #expect(records[0].uuid == u2.uuidString)
        #expect(records[0].stableId == u2.uuidString)
        #expect(records[0].bundleId == "com.microsoft.teams2")
        #expect(records[0].subtitle == "팀")
        #expect(records[0].date == Date(timeIntervalSinceReferenceDate: 200))
        #expect(records[1].title == "오래된")

        let item = records[0].notification(appName: "Teams")
        #expect(item == MacNotification(id: u2.uuidString, bundleId: "com.microsoft.teams2", appName: "Teams",
                                        title: "새", subtitle: "팀", body: "둘", date: Date(timeIntervalSinceReferenceDate: 200)))
        #expect(try NotificationStore.readRecords(databaseAt: fx.url, limit: 1).count == 1)
    }

    @Test("uuid, delivered_date 열이 없어도 읽음")
    func missingColumns() throws {
        let fx = try Fixture(withUUID: false, withDelivered: false)
        fx.addApp(1, "com.apple.Notes")
        fx.addRecord(5, app: 1, uuid: nil, data: try Self.plist(app: "com.apple.Notes", title: "a", body: "b", date: 50),
                     delivered: nil, hasUUID: false, hasDelivered: false)
        fx.addRecord(6, app: 9, uuid: nil, data: try Self.plist(app: "com.other", title: "c", body: "d", date: 60),
                     delivered: nil, hasUUID: false, hasDelivered: false)
        let records = try NotificationStore.readRecords(databaseAt: fx.url)
        #expect(records.map(\.stableId) == ["rec-6", "rec-5"])
        // app 표에 없는 앱은 plist의 번들 ID를 씁니다.
        #expect(records[0].bundleId == "com.other")
        #expect(records[1].date == Date(timeIntervalSinceReferenceDate: 50))
    }

    @Test("WAL에만 있는 기록도 사본에서 읽고 원본은 그대로 둠")
    func copyWithWAL() throws {
        let fx = try Fixture(wal: true)
        fx.addApp(1, "com.apple.Notes")
        fx.addRecord(1, app: 1, uuid: UUID(), data: try Self.plist(app: "com.apple.Notes", title: "WAL", body: "본문"), delivered: 10)
        #expect(FileManager.default.fileExists(atPath: fx.url.path + "-wal"))
        let before = try Data(contentsOf: fx.url)
        let copyDir = fx.dir.appendingPathComponent("copy")
        let copy = try NotificationStore.copyDatabase(from: fx.url, to: copyDir)
        let records = try NotificationStore.readRecords(databaseAt: copy)
        #expect(records.map(\.title) == ["WAL"])
        #expect(try Data(contentsOf: fx.url) == before)
        #expect(NotificationStore.signature(fx.url).contains("|"))
        // 다시 복사해도 이전 사본을 지우고 새로 씁니다.
        _ = try NotificationStore.copyDatabase(from: fx.url, to: copyDir)
    }

    @Test("파일이 없으면 missing")
    func missingFile() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("zd-none-\(UUID().uuidString)")
        #expect(throws: NotificationStoreError.missing) {
            _ = try NotificationStore.copyDatabase(from: url, to: url.deletingLastPathComponent())
        }
    }

    @Test("메시지 종류와 페이로드 왕복")
    func payloads() throws {
        #expect(MessageType.notificationsSnapshot.rawValue == "notifications.snapshot")
        #expect(MessageType.notificationDismiss.rawValue == "notification.dismiss")
        let snap = NotificationsSnapshotPayload(accessGranted: true, items: [
            MacNotification(id: "x", bundleId: "b", appName: "앱", title: "t", body: "본문", date: Date(timeIntervalSince1970: 1000)),
        ])
        let data = try MessageCoder.encode(Envelope(type: .notificationsSnapshot, payload: snap))
        #expect(try MessageCoder.decode(NotificationsSnapshotPayload.self, from: data).payload == snap)
        let result = NotificationDismissResultPayload(id: "x", ok: false, reason: "이유")
        let rdata = try MessageCoder.encode(Envelope(type: .notificationDismissResult, payload: result))
        #expect(try MessageCoder.decode(NotificationDismissResultPayload.self, from: rdata).payload == result)
    }

    @Test("여러 개 삭제 메시지 종류와 페이로드 왕복")
    func batchPayloads() throws {
        #expect(MessageType.notificationDismissBatch.rawValue == "notification.dismissBatch")
        #expect(MessageType.notificationDismissBatchResult.rawValue == "notification.dismissBatchResult")
        #expect(MacNotifications.batchFeature == "macNotificationsBatch")
        let req = NotificationDismissBatchPayload(ids: ["a", "b", "rec-3"])
        let data = try MessageCoder.encode(Envelope(type: .notificationDismissBatch, payload: req))
        #expect(try MessageCoder.header(of: data).type == .notificationDismissBatch)
        #expect(try MessageCoder.decode(NotificationDismissBatchPayload.self, from: data).payload == req)
        #expect(String(decoding: data, as: UTF8.self).contains(#""ids":["a","b","rec-3"]"#))

        let result = NotificationDismissBatchResultPayload(dismissed: ["a", "b"], failed: ["rec-3"], reason: "이유")
        let rdata = try MessageCoder.encode(Envelope(type: .notificationDismissBatchResult, payload: result))
        #expect(try MessageCoder.decode(NotificationDismissBatchResultPayload.self, from: rdata).payload == result)
        // 실패 이유가 없으면 생략해도 해석됨
        let json = #"{"v":1,"id":"x","type":"notification.dismissBatchResult","payload":{"dismissed":["a"],"failed":[]}}"#
        let decoded = try MessageCoder.decode(NotificationDismissBatchResultPayload.self, from: Data(json.utf8)).payload
        #expect(decoded == NotificationDismissBatchResultPayload(dismissed: ["a"], failed: []))
    }

    @Test("여러 개 삭제 시간 한도는 개수에 따라 늘고 90초를 넘지 않음")
    func batchTimeout() {
        #expect(MacNotifications.batchTimeout(count: 0) == 6.5)
        #expect(MacNotifications.batchTimeout(count: 1) == 6.5)
        #expect(MacNotifications.batchTimeout(count: 10) == 20)
        #expect(MacNotifications.batchTimeout(count: 100) == 90)
    }

    @Test("모르는 메시지 종류는 머리 부분 해석이 실패(예전 앱은 버림)")
    func unknownTypeIgnored() {
        let json = #"{"v":1,"id":"a","type":"notifications.future","payload":{}}"#
        #expect((try? MessageCoder.header(of: Data(json.utf8))) == nil)
    }
}
