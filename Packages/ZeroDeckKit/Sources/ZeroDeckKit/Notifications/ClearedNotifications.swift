import Foundation

/// 아이패드 목록에서만 지운 맥 알림의 기록. 맥 알림 센터에는 아무 영향이 없습니다.
/// 맥 에이전트는 최신 알림 100개만 보내므로, 받은 목록에 없다는 이유로 기록을 버리지 않습니다.
public struct ClearedNotifications: Equatable, Sendable {
    public static let defaultLimit = 1000

    /// 지운 알림의 키(오래된 것부터). 이 순서 그대로 저장합니다.
    public private(set) var keys: [String]
    private var lookup: Set<String>

    public init(keys: [String] = []) {
        var seen = Set<String>()
        self.keys = keys.filter { seen.insert($0).inserted }
        lookup = seen
    }

    /// 알림 고유 값과 온 시각을 합친 키. 같은 고유 값으로 다시 온 알림은 시각이 달라 새 알림으로 봅니다.
    public static func key(for item: MacNotification) -> String {
        guard let date = item.date,
              let seconds = Int(exactly: date.timeIntervalSince1970.rounded(.towardZero)) else { return item.id }
        return "\(item.id)|\(seconds)"
    }

    public func contains(_ item: MacNotification) -> Bool {
        lookup.contains(Self.key(for: item))
    }

    /// 지우지 않은 알림만 원래 순서대로 돌려줍니다.
    public func visible(_ items: [MacNotification]) -> [MacNotification] {
        lookup.isEmpty ? items : items.filter { !contains($0) }
    }

    /// 알림을 지운 것으로 기록하고, 한도를 넘으면 오래된 키부터 버립니다.
    /// 지금 받은 목록(current)에 있는 키는 버리면 알림이 다시 보이므로 한도를 넘어도 보관합니다.
    public mutating func clear(_ items: [MacNotification], current: [MacNotification],
                               limit: Int = ClearedNotifications.defaultLimit) {
        for item in items {
            let key = Self.key(for: item)
            if lookup.insert(key).inserted { keys.append(key) }
        }
        var excess = keys.count - limit
        guard excess > 0 else { return }
        let kept = Set(current.map(Self.key(for:)))
        keys.removeAll { key in
            guard excess > 0, !kept.contains(key) else { return false }
            excess -= 1
            lookup.remove(key)
            return true
        }
    }
}
