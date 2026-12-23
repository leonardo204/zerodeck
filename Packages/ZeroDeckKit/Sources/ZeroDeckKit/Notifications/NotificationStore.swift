import Foundation
import SQLite3

/// 알림 센터 데이터베이스의 기록 하나(앱 이름을 붙이기 전 값)
public struct NotificationRecord: Equatable, Sendable {
    public var recId: Int64
    /// 기록의 uuid(알림 센터 화면의 배너 식별자와 같은 값)
    public var uuid: String?
    public var bundleId: String
    public var title: String
    public var subtitle: String?
    public var body: String
    /// 알림 요청 식별자(req의 iden)
    public var requestId: String?
    public var date: Date?

    public init(recId: Int64, uuid: String?, bundleId: String, title: String, subtitle: String?, body: String,
                requestId: String? = nil, date: Date?) {
        self.recId = recId
        self.uuid = uuid
        self.bundleId = bundleId
        self.title = title
        self.subtitle = subtitle
        self.body = body
        self.requestId = requestId
        self.date = date
    }

    /// 아이패드로 보낼 고유 값
    public var stableId: String { uuid ?? "rec-\(recId)" }

    public func notification(appName: String) -> MacNotification {
        let limit = MacNotifications.maxTextLength
        return MacNotification(id: stableId, bundleId: bundleId, appName: appName,
                               title: String(title.prefix(limit)), subtitle: subtitle.map { String($0.prefix(limit)) },
                               body: String(body.prefix(limit)), date: date)
    }
}

/// record.data(바이너리 plist) 해석. 키: "app"(번들 ID), "date"(2001년 기준 초), "req" 사전의 "titl", "subt", "body", "iden"
public enum NotificationRecordDecoder {
    public struct Fields: Equatable, Sendable {
        public var bundleId: String?
        public var title: String
        public var subtitle: String?
        public var body: String
        public var requestId: String?
        public var date: Date?
    }

    public static func decode(_ data: Data) -> Fields? {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dict = plist as? [String: Any] else { return nil }
        let req = dict["req"] as? [String: Any] ?? [:]
        func text(_ value: Any?) -> String? {
            guard let s = value as? String else { return nil }
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : t
        }
        var date: Date?
        if let d = dict["date"] as? Double {
            date = Date(timeIntervalSinceReferenceDate: d)
        } else if let d = dict["date"] as? Date {
            date = d
        }
        return Fields(bundleId: text(dict["app"]), title: text(req["titl"]) ?? "", subtitle: text(req["subt"]),
                      body: text(req["body"]) ?? "", requestId: text(req["iden"]), date: date)
    }
}

#if os(macOS)
public enum NotificationStoreError: Error, Equatable, Sendable {
    /// 전체 디스크 접근 권한이 없어 파일을 열 수 없습니다.
    case accessDenied
    /// 데이터베이스 파일이 없습니다.
    case missing
    case sqlite(String)
}

/// 알림 센터 데이터베이스(~/Library/Group Containers/group.com.apple.usernoted/db2/db) 읽기.
/// 원본은 열지 않고 임시 폴더에 복사한 사본(db, db-wal)만 엽니다. usernoted가 쓰는 원본에는 아무것도 쓰지 않습니다.
public enum NotificationStore {
    public static var defaultDatabaseURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Group Containers/group.com.apple.usernoted/db2/db")
    }

    /// 원본 파일을 읽을 수 있는지(전체 디스크 접근 권한). 권한이 없으면 open이 EPERM으로 실패합니다.
    public static func checkAccess(_ url: URL = defaultDatabaseURL) -> Result<Void, NotificationStoreError> {
        let fd = open(url.path, O_RDONLY)
        if fd >= 0 {
            close(fd)
            return .success(())
        }
        switch errno {
        case ENOENT: return .failure(.missing)
        case EPERM, EACCES: return .failure(.accessDenied)
        default: return .failure(.sqlite(String(cString: strerror(errno))))
        }
    }

    /// 원본의 변경 표시(db, db-wal의 크기와 수정 시각). 같으면 다시 복사하지 않습니다.
    public static func signature(_ url: URL = defaultDatabaseURL) -> String {
        let fm = FileManager.default
        return [url.path, url.path + "-wal"].map { path in
            guard let a = try? fm.attributesOfItem(atPath: path) else { return "-" }
            let size = (a[.size] as? NSNumber)?.int64Value ?? 0
            let time = (a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            return "\(size)@\(time)"
        }.joined(separator: "|")
    }

    /// 원본(db, db-wal)을 directory에 복사하고 사본 경로를 돌려줍니다. db-shm은 복사하지 않습니다(사본을 열 때 다시 만듦).
    public static func copyDatabase(from url: URL = defaultDatabaseURL, to directory: URL) throws -> URL {
        switch checkAccess(url) {
        case .success: break
        case .failure(let e): throw e
        }
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let target = directory.appendingPathComponent("db")
        for suffix in ["", "-wal", "-shm", "-journal"] {
            try? fm.removeItem(atPath: target.path + suffix)
        }
        do {
            try fm.copyItem(atPath: url.path, toPath: target.path)
            if fm.fileExists(atPath: url.path + "-wal") {
                try fm.copyItem(atPath: url.path + "-wal", toPath: target.path + "-wal")
            }
        } catch let error as NSError where error.domain == NSCocoaErrorDomain
                    && (error.code == NSFileReadNoPermissionError || error.code == NSFileWriteNoPermissionError) {
            throw NotificationStoreError.accessDenied
        }
        return target
    }

    /// 사본 데이터베이스에서 기록을 최신순으로 읽습니다. 없는 열은 건너뜁니다.
    public static func readRecords(databaseAt url: URL, limit: Int = MacNotifications.maxItems) throws -> [NotificationRecord] {
        var db: OpaquePointer?
        // 사본이라 쓰기로 엽니다(WAL 내용을 반영하려면 -shm을 만들어야 합니다).
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let db else {
            let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "열기 실패"
            sqlite3_close(db)
            throw NotificationStoreError.sqlite(message)
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 500)

        let recordColumns = try columns(of: "record", in: db)
        guard recordColumns.contains("rec_id"), recordColumns.contains("data") else {
            throw NotificationStoreError.sqlite("record 표 형식이 다릅니다.")
        }
        let appColumns = try columns(of: "app", in: db)
        let joinApp = recordColumns.contains("app_id") && appColumns.contains("app_id") && appColumns.contains("identifier")

        let uuidExpr = recordColumns.contains("uuid") ? "r.uuid" : "NULL"
        let dateExpr = recordColumns.contains("delivered_date") ? "r.delivered_date" : "NULL"
        let appExpr = joinApp ? "a.identifier" : "NULL"
        let join = joinApp ? "LEFT JOIN app a ON a.app_id = r.app_id" : ""
        let order = recordColumns.contains("delivered_date") ? "r.delivered_date DESC, r.rec_id DESC" : "r.rec_id DESC"
        let sql = "SELECT r.rec_id, \(uuidExpr), r.data, \(dateExpr), \(appExpr) FROM record r \(join) ORDER BY \(order)"

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw NotificationStoreError.sqlite(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }

        var result: [NotificationRecord] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let recId = sqlite3_column_int64(stmt, 0)
            let uuid = uuidString(stmt, 1)
            guard let data = blob(stmt, 2), let fields = NotificationRecordDecoder.decode(data) else { continue }
            var date = fields.date
            if sqlite3_column_type(stmt, 3) != SQLITE_NULL {
                date = Date(timeIntervalSinceReferenceDate: sqlite3_column_double(stmt, 3))
            }
            let bundleId = text(stmt, 4) ?? fields.bundleId ?? ""
            // 제목과 본문이 모두 없는 기록(소리만, 배지만)은 보이지 않으므로 뺍니다.
            guard !(fields.title.isEmpty && fields.body.isEmpty && fields.subtitle == nil) else { continue }
            result.append(NotificationRecord(recId: recId, uuid: uuid, bundleId: bundleId, title: fields.title,
                                             subtitle: fields.subtitle, body: fields.body,
                                             requestId: fields.requestId, date: date))
            if result.count >= max(1, limit) { break }
        }
        return result
    }

    // MARK: 내부

    private static func columns(of table: String, in db: OpaquePointer) throws -> Set<String> {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "PRAGMA table_info(\(table))", -1, &stmt, nil) == SQLITE_OK else {
            throw NotificationStoreError.sqlite(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        var names: Set<String> = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let name = text(stmt, 1) { names.insert(name) }
        }
        return names
    }

    private static func text(_ stmt: OpaquePointer?, _ index: Int32) -> String? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL, let c = sqlite3_column_text(stmt, index) else { return nil }
        return String(cString: c)
    }

    private static func blob(_ stmt: OpaquePointer?, _ index: Int32) -> Data? {
        let count = Int(sqlite3_column_bytes(stmt, index))
        guard count > 0, let p = sqlite3_column_blob(stmt, index) else { return nil }
        return Data(bytes: p, count: count)
    }

    /// uuid 열은 16바이트 BLOB이 보통이고, 글자로 들어 있으면 그대로 씁니다.
    private static func uuidString(_ stmt: OpaquePointer?, _ index: Int32) -> String? {
        switch sqlite3_column_type(stmt, index) {
        case SQLITE_BLOB:
            guard let data = blob(stmt, index), data.count == 16 else { return nil }
            let b = [UInt8](data)
            return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7],
                               b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15])).uuidString
        case SQLITE_TEXT:
            return text(stmt, index).flatMap { UUID(uuidString: $0)?.uuidString ?? $0 }
        default:
            return nil
        }
    }
}
#endif
