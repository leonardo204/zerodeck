import AppKit
import ApplicationServices
import Foundation
import ZeroDeckKit

/// 맥 알림 센터에서 알림 하나를 지웁니다(손쉬운 사용 기능).
///
/// 1. 제어 센터의 시계 메뉴 막대 항목을 눌러 알림 센터를 엽니다.
/// 2. 알림 목록(AXNotificationListItems)에서 배너(AXNotificationCenterBanner)를 찾습니다.
///    배너 식별자(AXIdentifier)가 기록의 uuid와 같으면 그 배너를, 아니면 제목, 부제, 본문이 같은 맨 위(가장 최근) 배너를 고릅니다.
///    묶인 알림(AXNotificationCenterBannerStack)에 있으면 눌러 펼친 뒤 다시 찾습니다.
/// 3. 배너의 "닫기" 동작을 실행하고, 배너가 사라졌는지 확인한 뒤 알림 센터를 닫습니다.
/// 요청은 한 번에 하나씩 처리하고, 5초가 지나면 실패로 돌려줍니다.
///
/// 여러 개 삭제(dismissBatch)는 알림 센터를 한 번만 열고 요청한 알림을 차례로 지웁니다.
/// - 보이는 배너는 하나씩 닫습니다.
/// - 묶인 알림은 눌러 펼친 뒤, 펼쳐서 새로 나타난 배너가 모두 요청에 들어 있으면 그 묶음 제목 옆의 "지우기" 버튼을 누르고,
///   하나라도 요청에 없으면 요청한 배너만 하나씩 닫습니다.
/// - 알림 센터 맨 위의 전체 "모두 지우기" 버튼은 쓰지 않습니다(아이패드 목록은 최근 100개뿐이라 요청 밖의 알림까지 지울 수 있음).
final class NotificationDismisser: @unchecked Sendable {
    struct Target: Sendable {
        var ids: [String]
        var appName: String
        var title: String
        var subtitle: String?
        var body: String

        init(record: NotificationRecord, appName: String) {
            ids = [record.uuid, record.requestId].compactMap { $0 }
            self.appName = appName
            title = record.title
            subtitle = record.subtitle
            body = record.body
        }

        init(ids: [String], appName: String, title: String, subtitle: String?, body: String) {
            self.ids = ids
            self.appName = appName
            self.title = title
            self.subtitle = subtitle
            self.body = body
        }
    }

    struct Outcome: Sendable, Equatable {
        var ok: Bool
        var reason: String?
        /// 진단용 기록(로그에만 남김)
        var detail: String

        static func success(_ detail: String) -> Outcome { Outcome(ok: true, reason: nil, detail: detail) }
        static func failure(_ reason: String, _ detail: String) -> Outcome { Outcome(ok: false, reason: reason, detail: detail) }
    }

    static let timeout: TimeInterval = 5
    /// 펼친 묶음 제목 옆의 묶음 지우기 버튼 설명(한국어, 영어)
    static let clearGroupButtonNames: Set<String> = ["지우기", "Clear"]

    /// 여러 개 삭제의 결과(요청한 key는 dismissed나 failed 한쪽에 들어감)
    struct BatchOutcome: Sendable, Equatable {
        var dismissed: [String] = []
        var failed: [String] = []
        var reason: String?
        var detail: [String] = []
    }
    /// 배너를 닫는 동작 이름(한국어, 영어)
    static let closeActionNames: Set<String> = ["닫기", "지우기", "Close", "Clear"]
    /// 시계 메뉴 막대 항목 설명(식별자가 없을 때만 씀)
    static let clockDescriptions: Set<String> = ["시계", "Clock"]

    private let queue = DispatchQueue(label: "zerodeck.notification.dismiss", qos: .userInitiated)

    func dismiss(_ target: Target) async -> Outcome {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: self.run(target))
            }
        }
    }

    /// 여러 알림을 한 번에 지웁니다. targets의 key는 결과에 그대로 돌려줄 값(아이패드 알림 id)입니다.
    func dismissBatch(_ targets: [(key: String, target: Target)]) async -> BatchOutcome {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: self.runBatch(targets))
            }
        }
    }

    // MARK: 내부(queue에서 호출)

    private struct Banner {
        let element: AXUIElement
        let identifier: String?
        let title: String?
        let subtitle: String?
        let body: String?
    }

    private func run(_ target: Target) -> Outcome {
        guard AXIsProcessTrusted() else {
            return .failure("맥에서 zerodeck Agent의 손쉬운 사용 권한을 허용해 주세요.", "손쉬운 사용 권한 없음")
        }
        let deadline = Date().addingTimeInterval(Self.timeout)
        guard let clock = clockItem() else {
            return .failure("맥 알림 센터를 열지 못했습니다.", "시계 메뉴 막대 항목을 찾지 못함")
        }
        guard let ncApp = notificationCenterApp() else {
            return .failure("맥 알림 센터를 열지 못했습니다.", "NotificationCenter 프로세스 없음")
        }
        AXUIElementSetMessagingTimeout(ncApp, 1.0)

        // 직접 연 경우에만 닫습니다(사용자가 열어 둔 알림 센터는 그대로 둡니다).
        var opened = false
        defer {
            if opened, listElement(ncApp) != nil {
                AXUIElementPerformAction(clock, kAXPressAction as CFString)
                // 다음 요청이 닫히는 중인 창을 열린 창으로 보지 않도록, 닫힐 때까지 잠시 기다립니다.
                _ = waitFor(deadline: Date().addingTimeInterval(1.5)) { self.listElement(ncApp) == nil }
            }
        }
        /// 알림 목록을 돌려줍니다. 닫혀 있으면(닫히는 중이었던 경우 포함) 한 번 엽니다.
        func openList() -> AXUIElement? {
            if let list = listElement(ncApp) { return list }
            if !opened {
                opened = true
                AXUIElementPerformAction(clock, kAXPressAction as CFString)
            }
            var found: AXUIElement?
            _ = waitFor(deadline: deadline) {
                found = self.listElement(ncApp)
                return found != nil
            }
            return found
        }
        guard openList() != nil else {
            return .failure("맥 알림 센터를 열지 못했습니다.", "알림 목록(AXNotificationListItems)이 나타나지 않음")
        }

        var expanded: Set<String> = []
        while Date() < deadline {
            guard let list = openList() else { break }
            let banners = collectBanners(in: list)
            if let banner = match(target, in: banners) {
                return close(banner, ncApp: ncApp, target: target, deadline: deadline)
            }
            // 묶인 알림 가운데 이 앱이나 같은 내용의 묶음을 펼칩니다(한 묶음은 한 번만).
            let stacks = collectElements(in: list, subrole: "AXNotificationCenterBannerStack")
            guard let stack = stacks.first(where: { s in
                let key = string(s, kAXIdentifierAttribute) ?? string(s, kAXDescriptionAttribute) ?? ""
                return !expanded.contains(key) && stackMayContain(s, target)
            }) else {
                return .failure("맥 알림 센터에서 이 알림을 찾지 못했습니다.",
                                "배너 \(banners.count)개, 묶음 \(stacks.count)개에서 일치 없음")
            }
            expanded.insert(string(stack, kAXIdentifierAttribute) ?? string(stack, kAXDescriptionAttribute) ?? "")
            AXUIElementPerformAction(stack, kAXPressAction as CFString)
            Thread.sleep(forTimeInterval: 0.6)
        }
        return .failure("맥 알림 센터의 응답이 늦어 삭제하지 못했습니다.", "시간 초과")
    }

    private func runBatch(_ targets: [(key: String, target: Target)]) -> BatchOutcome {
        var outcome = BatchOutcome()
        guard !targets.isEmpty else { return outcome }
        func failAll(_ reason: String, _ detail: String) -> BatchOutcome {
            BatchOutcome(dismissed: [], failed: targets.map(\.key), reason: reason, detail: [detail])
        }
        guard AXIsProcessTrusted() else {
            return failAll("맥에서 zerodeck Agent의 손쉬운 사용 권한을 허용해 주세요.", "손쉬운 사용 권한 없음")
        }
        let deadline = Date().addingTimeInterval(MacNotifications.batchTimeout(count: targets.count))
        guard let clock = clockItem() else {
            return failAll("맥 알림 센터를 열지 못했습니다.", "시계 메뉴 막대 항목을 찾지 못함")
        }
        guard let ncApp = notificationCenterApp() else {
            return failAll("맥 알림 센터를 열지 못했습니다.", "NotificationCenter 프로세스 없음")
        }
        AXUIElementSetMessagingTimeout(ncApp, 1.0)

        var opened = false
        defer {
            if opened, listElement(ncApp) != nil {
                AXUIElementPerformAction(clock, kAXPressAction as CFString)
                _ = waitFor(deadline: Date().addingTimeInterval(1.5)) { self.listElement(ncApp) == nil }
            }
        }
        // 알림 센터가 닫히는 중이면 여는 누름이 무시될 수 있어, 목록이 사라지면 한 번 더 누릅니다(최대 2번).
        var presses = 0
        func openList() -> AXUIElement? {
            if let list = listElement(ncApp) { return list }
            if presses < 2 {
                presses += 1
                opened = true
                AXUIElementPerformAction(clock, kAXPressAction as CFString)
            }
            var found: AXUIElement?
            _ = waitFor(deadline: min(deadline, Date().addingTimeInterval(3))) {
                found = self.listElement(ncApp)
                return found != nil
            }
            return found
        }
        guard openList() != nil else {
            return failAll("맥 알림 센터를 열지 못했습니다.", "알림 목록(AXNotificationListItems)이 나타나지 않음")
        }

        var remaining = targets
        var failReason: String?
        /// 묶음마다 펼치기를 시도한 횟수(닫히는 중인 알림 센터에서는 누름이 무시될 수 있어 3번까지)
        var expandAttempts: [String: Int] = [:]
        func finish(_ key: String, ok: Bool, reason: String? = nil) {
            remaining.removeAll { $0.key == key }
            if ok {
                outcome.dismissed.append(key)
            } else {
                outcome.failed.append(key)
                if failReason == nil { failReason = reason }
            }
        }

        while !remaining.isEmpty, Date() < deadline {
            guard let list = openList() else { break }
            let banners = collectBanners(in: list)
            // 1. 보이는 배너 가운데 요청한 알림을 하나 닫습니다.
            if let (key, banner) = firstMatch(remaining, in: banners).map({ ($0.0, $0.1) }) {
                let target = remaining.first { $0.key == key }!.target
                let result = close(banner, ncApp: ncApp, target: target, deadline: deadline)
                outcome.detail.append("\(key): \(result.detail)")
                finish(key, ok: result.ok, reason: result.reason)
                continue
            }
            // 2. 요청한 알림이 있을 수 있는 묶음을 펼칩니다(한 묶음은 한 번만).
            let stacks = collectElements(in: list, subrole: "AXNotificationCenterBannerStack")
            guard let stack = stacks.first(where: { s in
                expandAttempts[stackKey(s), default: 0] < 3 && remaining.contains { stackMayContain(s, $0.target) }
            }) else {
                outcome.detail.append("배너 \(banners.count)개, 묶음 \(stacks.count)개에서 남은 \(remaining.count)개 일치 없음")
                break
            }
            expandAttempts[stackKey(stack), default: 0] += 1
            let appName = Self.stackAppName(string(stack, kAXDescriptionAttribute))
            let stackId = string(stack, kAXIdentifierAttribute)
            let before = banners
            AXUIElementPerformAction(stack, kAXPressAction as CFString)
            Thread.sleep(forTimeInterval: 0.6)
            guard let after = openList().map(collectBanners(in:)) else { continue }
            // 펼쳐서 새로 나타난 배너가 이 묶음의 알림입니다(맨 위 배너는 묶음과 같은 식별자).
            let members = after.filter { b in
                if let id = b.identifier, id == stackId { return true }
                return !before.contains { old in
                    if let a = old.identifier, let c = b.identifier { return a == c }
                    return CFEqual(old.element, b.element)
                }
            }
            // 펼쳐지지 않았으면 잠시 뒤 다시 시도합니다.
            if members.isEmpty {
                Thread.sleep(forTimeInterval: 0.4)
                continue
            }
            guard members.count >= 2, let assigned = assign(members, to: remaining) else { continue }
            // 묶음의 알림이 모두 요청에 들어 있으면 묶음 지우기 버튼을 누릅니다.
            guard let list2 = listElement(ncApp), let button = clearGroupButton(in: list2, appName: appName) else {
                outcome.detail.append("묶음 \(appName) 지우기 버튼 없음, 하나씩 닫음")
                continue
            }
            let result = AXUIElementPerformAction(button, kAXPressAction as CFString)
            let memberIds = members.compactMap(\.identifier)
            let gone = result == .success && memberIds.count == members.count && waitFor(deadline: min(deadline, Date().addingTimeInterval(2.5))) {
                guard let l = self.listElement(ncApp) else { return true }
                let now = self.collectBanners(in: l).compactMap(\.identifier)
                    + self.collectElements(in: l, subrole: "AXNotificationCenterBannerStack").compactMap { self.string($0, kAXIdentifierAttribute) }
                return Set(now).isDisjoint(with: memberIds)
            }
            outcome.detail.append("묶음 \(appName) \(members.count)개 지우기: \(gone ? "성공" : "확인 못함(\(result.rawValue))")")
            if gone {
                for key in assigned { finish(key, ok: true) }
            }
            // 확인하지 못했으면 남은 배너는 다음 반복에서 하나씩 닫습니다.
        }
        let timedOut = !remaining.isEmpty && Date() >= deadline
        for item in remaining {
            finish(item.key, ok: false, reason: timedOut ? "맥 알림 센터의 응답이 늦어 일부 알림을 삭제하지 못했습니다."
                                                         : "맥 알림 센터에서 일부 알림을 찾지 못했습니다.")
        }
        outcome.reason = failReason
        return outcome
    }

    private func stackKey(_ stack: AXUIElement) -> String {
        string(stack, kAXIdentifierAttribute) ?? string(stack, kAXDescriptionAttribute) ?? ""
    }

    /// "스크립트 편집기, zd-test 3, zd 본문 3, 스택" → "스크립트 편집기"
    static func stackAppName(_ description: String?) -> String {
        (description ?? "").components(separatedBy: ", ").first ?? ""
    }

    /// 남은 요청 가운데 보이는 배너와 맞는 첫 알림(식별자가 같은 배너를 먼저, 없으면 내용이 같은 배너)
    private func firstMatch(_ remaining: [(key: String, target: Target)], in banners: [Banner]) -> (String, Banner)? {
        for item in remaining {
            let ids = Set(item.target.ids.map { $0.uppercased() })
            if let b = banners.first(where: { $0.identifier.map { ids.contains($0.uppercased()) } ?? false }) {
                return (item.key, b)
            }
        }
        for item in remaining {
            if let b = banners.first(where: { Self.textsMatch(item.target, title: $0.title, subtitle: $0.subtitle, body: $0.body) }) {
                return (item.key, b)
            }
        }
        return nil
    }

    /// 묶음의 배너마다 서로 다른 요청을 짝짓습니다. 하나라도 짝이 없으면 nil(묶음 지우기를 쓰지 않음).
    private func assign(_ members: [Banner], to remaining: [(key: String, target: Target)]) -> [String]? {
        Self.assign(members.map { BannerInfo(identifier: $0.identifier, title: $0.title, subtitle: $0.subtitle, body: $0.body) },
                    to: remaining)
    }

    struct BannerInfo: Equatable {
        var identifier: String?
        var title: String?
        var subtitle: String?
        var body: String?
    }

    /// 배너마다 서로 다른 요청 하나를 짝짓습니다(식별자 우선, 다음은 내용). 하나라도 짝이 없으면 nil.
    static func assign(_ members: [BannerInfo], to remaining: [(key: String, target: Target)]) -> [String]? {
        var free = remaining
        var keys: [String?] = Array(repeating: nil, count: members.count)
        for (i, m) in members.enumerated() {
            guard let id = m.identifier?.uppercased() else { continue }
            if let j = free.firstIndex(where: { $0.target.ids.contains { $0.uppercased() == id } }) {
                keys[i] = free[j].key
                free.remove(at: j)
            }
        }
        for (i, m) in members.enumerated() where keys[i] == nil {
            guard let j = free.firstIndex(where: { textsMatch($0.target, title: m.title, subtitle: m.subtitle, body: m.body) }) else {
                return nil
            }
            keys[i] = free[j].key
            free.remove(at: j)
        }
        return keys.compactMap { $0 }
    }

    /// 펼친 묶음 제목(앱 이름) 뒤에 오는 묶음 지우기 버튼. 다음 제목이 나오기 전까지만 찾습니다.
    private func clearGroupButton(in list: AXUIElement, appName: String) -> AXUIElement? {
        guard !appName.isEmpty else { return nil }
        let items = children(list)
        guard let start = items.firstIndex(where: {
            string($0, kAXRoleAttribute) == "AXHeading" && string($0, kAXDescriptionAttribute) == appName
        }) else { return nil }
        for e in items[(start + 1)...] {
            let role = string(e, kAXRoleAttribute)
            if role == "AXHeading" || string(e, kAXSubroleAttribute)?.hasPrefix("AXNotificationCenterBanner") == true { return nil }
            if role == kAXButtonRole, Self.clearGroupButtonNames.contains(string(e, kAXDescriptionAttribute) ?? "") { return e }
        }
        return nil
    }

    private func close(_ banner: Banner, ncApp: AXUIElement, target: Target, deadline: Date) -> Outcome {
        guard let action = actionNames(banner.element).first(where: { Self.closeActionNames.contains(Self.displayName(ofAction: $0)) }) else {
            return .failure("이 알림은 맥에서 삭제할 수 없습니다.",
                            "닫기 동작 없음: \(actionNames(banner.element).map(Self.displayName(ofAction:)))")
        }
        let result = AXUIElementPerformAction(banner.element, action as CFString)
        guard result == .success else {
            return .failure("맥 알림 센터에서 삭제하지 못했습니다.", "닫기 동작 실패(\(result.rawValue))")
        }
        // 배너가 사라졌는지 확인합니다(사라지는 동작이 끝날 때까지 잠시 기다림).
        let gone = waitFor(deadline: min(deadline, Date().addingTimeInterval(2))) {
            guard let list = self.listElement(ncApp) else { return true }
            let banners = self.collectBanners(in: list)
            if let id = banner.identifier { return !banners.contains { $0.identifier == id } }
            return !banners.contains { CFEqual($0.element, banner.element) }
        }
        guard gone else {
            return .failure("맥 알림 센터에서 삭제를 확인하지 못했습니다.", "닫기 후에도 배너가 남아 있음")
        }
        return .success("배너 \(banner.identifier ?? "식별자 없음") 닫음")
    }

    /// 식별자가 같으면 그 배너, 아니면 내용이 같은 맨 위 배너(알림 센터는 최신 알림을 위에 둡니다)
    private func match(_ target: Target, in banners: [Banner]) -> Banner? {
        let ids = Set(target.ids.map { $0.uppercased() })
        if !ids.isEmpty, let byId = banners.first(where: { $0.identifier.map { ids.contains($0.uppercased()) } ?? false }) {
            return byId
        }
        return banners.first { Self.textsMatch(target, title: $0.title, subtitle: $0.subtitle, body: $0.body) }
    }

    static func textsMatch(_ target: Target, title: String?, subtitle: String?, body: String?) -> Bool {
        let n = normalize
        guard n(body) == n(target.body) else { return false }
        if !target.title.isEmpty, n(title) != n(target.title) { return false }
        if let sub = target.subtitle, !sub.isEmpty, n(subtitle) != n(sub) { return false }
        return !(target.body.isEmpty && target.title.isEmpty)
    }

    static func normalize(_ s: String?) -> String {
        (s ?? "").split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// "Name:닫기\nTarget:0x0\nSelector:(null)" → "닫기"
    static func displayName(ofAction raw: String) -> String {
        let first = raw.components(separatedBy: "\n").first ?? raw
        return first.hasPrefix("Name:") ? String(first.dropFirst(5)) : first
    }

    private func stackMayContain(_ stack: AXUIElement, _ target: Target) -> Bool {
        let desc = string(stack, kAXDescriptionAttribute) ?? ""
        if !target.appName.isEmpty, desc.hasPrefix(target.appName) { return true }
        let texts = children(stack).compactMap { string($0, kAXValueAttribute) }
        return texts.contains { Self.normalize($0) == Self.normalize(target.title) && !target.title.isEmpty }
            || texts.contains { Self.normalize($0) == Self.normalize(target.body) && !target.body.isEmpty }
    }

    private func collectBanners(in list: AXUIElement) -> [Banner] {
        collectElements(in: list, subrole: "AXNotificationCenterBanner").map { e in
            var title: String?, subtitle: String?, body: String?
            for c in children(e) {
                switch string(c, kAXIdentifierAttribute) {
                case "title": title = string(c, kAXValueAttribute)
                case "subtitle": subtitle = string(c, kAXValueAttribute)
                case "body": body = string(c, kAXValueAttribute)
                default: break
                }
            }
            return Banner(element: e, identifier: string(e, kAXIdentifierAttribute), title: title, subtitle: subtitle, body: body)
        }
    }

    /// 화면 순서(위에서 아래)대로 모읍니다. 배너 안쪽은 더 내려가지 않습니다.
    private func collectElements(in root: AXUIElement, subrole: String, depth: Int = 0) -> [AXUIElement] {
        var result: [AXUIElement] = []
        for c in children(root) {
            if string(c, kAXSubroleAttribute) == subrole {
                result.append(c)
            } else if depth < 4, string(c, kAXRoleAttribute) == kAXGroupRole {
                result += collectElements(in: c, subrole: subrole, depth: depth + 1)
            }
        }
        return result
    }

    /// 알림 센터 창(AXSystemDialog) 안의 알림 목록
    private func listElement(_ app: AXUIElement) -> AXUIElement? {
        let windows = (attribute(app, kAXWindowsAttribute) as? [AXUIElement]) ?? []
        for w in windows where string(w, kAXSubroleAttribute) == "AXSystemDialog" {
            if let found = find(in: w, depth: 0, where: { self.string($0, kAXIdentifierAttribute) == "AXNotificationListItems" }) {
                return found
            }
        }
        return nil
    }

    private func find(in e: AXUIElement, depth: Int, where test: (AXUIElement) -> Bool) -> AXUIElement? {
        if test(e) { return e }
        guard depth < 7 else { return nil }
        for c in children(e) {
            if let f = find(in: c, depth: depth + 1, where: test) { return f }
        }
        return nil
    }

    private func clockItem() -> AXUIElement? {
        guard let pid = runningPid(bundleId: "com.apple.controlcenter", executable: "ControlCenter") else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1.0)
        guard let barValue = attribute(app, "AXExtrasMenuBar") else { return nil }
        let items = children(barValue as! AXUIElement)
        return items.first { string($0, kAXIdentifierAttribute) == "com.apple.menuextra.clock" }
            ?? items.first { Self.clockDescriptions.contains(string($0, kAXDescriptionAttribute) ?? "") }
    }

    private func notificationCenterApp() -> AXUIElement? {
        runningPid(bundleId: "com.apple.notificationcenterui", executable: "NotificationCenter").map(AXUIElementCreateApplication)
    }

    private func runningPid(bundleId: String, executable: String) -> pid_t? {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId).first {
            return app.processIdentifier
        }
        return NSWorkspace.shared.runningApplications.first { $0.executableURL?.lastPathComponent == executable }?.processIdentifier
    }

    private func waitFor(deadline: Date, _ condition: () -> Bool) -> Bool {
        while true {
            if condition() { return true }
            if Date() >= deadline { return false }
            Thread.sleep(forTimeInterval: 0.1)
        }
    }

    private func attribute(_ e: AXUIElement, _ name: String) -> AnyObject? {
        var value: AnyObject?
        return AXUIElementCopyAttributeValue(e, name as CFString, &value) == .success ? value : nil
    }

    private func string(_ e: AXUIElement, _ name: String) -> String? { attribute(e, name) as? String }

    private func children(_ e: AXUIElement) -> [AXUIElement] {
        (attribute(e, kAXChildrenAttribute) as? [AXUIElement]) ?? []
    }

    private func actionNames(_ e: AXUIElement) -> [String] {
        var names: CFArray?
        guard AXUIElementCopyActionNames(e, &names) == .success else { return [] }
        return (names as? [String]) ?? []
    }
}
