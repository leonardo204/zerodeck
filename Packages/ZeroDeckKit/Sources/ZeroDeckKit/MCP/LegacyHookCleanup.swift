#if os(macOS)
import Foundation

/// 예전 1.0.17 개발 버전이 Claude Code 사용자 설정(~/.claude/settings.json)에 넣었을 수 있는 권한 요청 훅을 지웁니다.
/// 아이패드 승인 기능을 뺐으므로 이 훅이 남아 있으면 터미널 권한 확인이 늦어질 수 있습니다.
/// - hooks.PermissionRequest 안에서 명령에 `--hook permission-request`가 든 훅만 지우고, 그래서 빈 항목과 빈 PermissionRequest 키도 지웁니다.
/// - 그런 훅이 없으면 파일을 전혀 건드리지 않습니다. 백업 파일은 만들지 않습니다. ~/.claude.json은 다루지 않습니다.
public enum LegacyHookCleanup {
    static let marker = "--hook permission-request"
    static let eventName = "PermissionRequest"

    public static var defaultSettingsURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    }

    /// 지웠으면 true. 파일이 없거나, 읽지 못하거나, 지울 훅이 없으면 false(파일은 그대로)입니다.
    @discardableResult
    public static func run(settingsURL: URL = defaultSettingsURL) -> Bool {
        guard let data = try? Data(contentsOf: settingsURL), !data.isEmpty,
              var root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              var hooks = root["hooks"] as? [String: Any],
              let entries = hooks[eventName] as? [Any], containsLegacy(entries) else { return false }
        let remaining = removingLegacy(from: entries)
        if remaining.isEmpty { hooks.removeValue(forKey: eventName) } else { hooks[eventName] = remaining }
        root["hooks"] = hooks
        guard var output = try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .withoutEscapingSlashes]) else {
            return false
        }
        output.append(0x0A)
        do {
            try output.write(to: settingsURL, options: [.atomic])
            return true
        } catch {
            return false
        }
    }

    static func isLegacy(_ hook: Any) -> Bool {
        ((hook as? [String: Any])?["command"] as? String)?.contains(marker) ?? false
    }

    static func containsLegacy(_ entries: [Any]) -> Bool {
        entries.contains { entry in
            ((entry as? [String: Any])?["hooks"] as? [Any])?.contains(where: isLegacy) ?? false
        }
    }

    /// 예전 훅을 뺀 항목 목록(다른 훅과 같은 항목에 있으면 예전 훅만 뺌)
    static func removingLegacy(from entries: [Any]) -> [Any] {
        entries.compactMap { entry -> Any? in
            guard var obj = entry as? [String: Any], let inner = obj["hooks"] as? [Any] else { return entry }
            let kept = inner.filter { !isLegacy($0) }
            if kept.count == inner.count { return entry }
            if kept.isEmpty { return nil }
            obj["hooks"] = kept
            return obj
        }
    }
}
#endif
