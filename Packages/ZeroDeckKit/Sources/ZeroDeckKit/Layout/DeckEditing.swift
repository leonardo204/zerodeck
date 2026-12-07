import Foundation

/// 편집 화면의 빈칸 규칙(설계서 8절 편집 상태)
public enum DeckEditing {
    /// 항목 뒤쪽 남은 칸까지 포함한 화면 칸 목록. nil은 편집 상태에서만 보이는 가상 "+" 칸입니다.
    public static func slots(items: [DeckItem], slotsPerScreen: Int) -> [DeckItem?] {
        let screens = max(1, Int((Double(items.count) / Double(max(slotsPerScreen, 1))).rounded(.up)))
        let total = screens * max(slotsPerScreen, 1)
        return items.map { Optional($0) } + Array(repeating: nil, count: max(0, total - items.count))
    }

    /// 칸 번호에 항목을 넣습니다. 항목 뒤쪽 가상 칸이면 그 칸 앞의 빈 칸만 spacer로 채웁니다.
    public static func place(_ item: DeckItem, atSlot slot: Int, in items: [DeckItem]) -> [DeckItem] {
        var result = items
        if slot < result.count {
            if result[slot].isSpacer {
                result[slot] = item
            } else {
                result.insert(item, at: slot)
            }
        } else {
            while result.count < slot { result.append(.newSpacer()) }
            result.append(item)
        }
        return trimmingTrailingSpacers(result)
    }

    /// 순서 변경(끌어다 놓기)
    public static func move(from source: Int, to destination: Int, in items: [DeckItem]) -> [DeckItem] {
        guard items.indices.contains(source) else { return items }
        var result = items
        let item = result.remove(at: source)
        if destination >= result.count {
            while result.count < destination { result.append(.newSpacer()) }
            result.append(item)
        } else {
            result.insert(item, at: max(0, destination))
        }
        return trimmingTrailingSpacers(result)
    }

    /// 삭제한 자리는 spacer로 남겨 뒤 버튼 위치가 밀리지 않게 합니다.
    public static func remove(at index: Int, in items: [DeckItem]) -> [DeckItem] {
        guard items.indices.contains(index) else { return items }
        var result = items
        result[index] = .newSpacer()
        return trimmingTrailingSpacers(result)
    }

    /// 마지막 항목 뒤에 붙은 spacer 정리(저장 전)
    public static func trimmingTrailingSpacers(_ items: [DeckItem]) -> [DeckItem] {
        var result = items
        while let last = result.last, last.isSpacer { result.removeLast() }
        return result
    }
}

public enum ConfigValidationError: Error, Equatable, Sendable {
    case noProfiles
    case unknownDefaultProfile
    case nestedFolder(UUID)
    case invalidAction(UUID, ActionValidationError)
}

extension DeckConfig {
    /// 저장 전 검증: 폴더 1단계 제한, 동작 규칙
    public func validate() throws(ConfigValidationError) {
        guard !profiles.isEmpty else { throw .noProfiles }
        guard profiles.contains(where: { $0.id == defaultProfileId }) else { throw .unknownDefaultProfile }
        func check(_ items: [DeckItem], insideFolder: Bool) throws(ConfigValidationError) {
            for item in items {
                switch item {
                case .button(let b):
                    do { try b.action.validate() } catch { throw .invalidAction(b.id, error) }
                case .folder(let f):
                    if insideFolder { throw .nestedFolder(f.id) }
                    try check(f.items, insideFolder: true)
                case .spacer:
                    break
                }
            }
        }
        for profile in profiles {
            for page in profile.pages { try check(page.items, insideFolder: false) }
        }
        try check(pinned.map { .button($0) }, insideFolder: true)
    }
}
