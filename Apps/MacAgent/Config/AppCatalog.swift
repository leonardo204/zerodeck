import Foundation
import ZeroDeckKit

/// 편집 화면용 설치된 앱 목록과 단축어 목록
enum AppCatalog {
    static func installedApps() -> [AppInfo] {
        installedAppDetails().map { AppInfo(name: $0.name, bundleId: $0.bundleId) }
    }

    /// 설치된 앱(이름, 번들 ID, 경로)
    static func installedAppDetails() -> [AppDetail] {
        let fm = FileManager.default
        let roots = ["/Applications", "/System/Applications", "/System/Applications/Utilities",
                     "/Applications/Utilities", (NSHomeDirectory() as NSString).appendingPathComponent("Applications")]
        var seen = Set<String>()
        var result: [AppDetail] = []
        for root in roots {
            guard let names = try? fm.contentsOfDirectory(atPath: root) else { continue }
            for name in names where name.hasSuffix(".app") {
                let url = URL(fileURLWithPath: root).appendingPathComponent(name)
                guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier, !seen.contains(id) else { continue }
                seen.insert(id)
                let display = (bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String)
                    ?? (bundle.infoDictionary?["CFBundleDisplayName"] as? String)
                    ?? (bundle.infoDictionary?["CFBundleName"] as? String)
                    ?? (name as NSString).deletingPathExtension
                result.append(AppDetail(name: display, bundleId: id, path: url.path))
            }
        }
        return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func shortcuts() async -> [String] {
        guard let out = try? await ProcessRunner.run("/usr/bin/shortcuts", ["list"], timeout: 10), out.status == 0 else {
            return []
        }
        return out.stdout.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
    }
}
