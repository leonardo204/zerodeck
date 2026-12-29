import AppKit
import Darwin

/// AI 세션을 띄운 맥 앱
struct HostApp: Equatable {
    var bundleId: String
    var name: String?
}

/// 세션 프로세스의 부모를 따라 올라가 사용자가 아는 앱을 찾습니다.
/// - 메뉴 막대형 앱(Dock에 없는 앱, 예: Indigo)도 앱으로 봅니다.
/// - 앱의 백그라운드 도우미가 띄운 세션(예: Rex Server)은 번들 ID 앞부분이 같은 실행 중 앱(Rex)으로 봅니다.
/// - 끝까지 없으면(tmux처럼 앱에서 떨어진 프로세스) nil입니다.
enum HostAppFinder {
    static func find(sessionPid: pid_t?) -> HostApp? {
        var pid = sessionPid ?? 0
        for _ in 0..<24 where pid > 1 {
            if let app = app(of: pid) { return app }
            guard let parent = parentPid(of: pid), parent != pid else { break }
            pid = parent
        }
        return nil
    }

    private static func app(of pid: pid_t) -> HostApp? {
        guard let path = executablePath(of: pid), let bundlePath = outermostApp(in: path),
              let id = Bundle(path: bundlePath)?.bundleIdentifier else { return nil }
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy != .prohibited }
        if let same = running.first(where: { $0.bundleIdentifier == id }) {
            return HostApp(bundleId: id, name: same.localizedName)
        }
        // 도우미: com.superlogical.rex.server → com.superlogical.rex(가장 길게 맞는 앱)
        let owner = running
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier.map { id.hasPrefix($0 + ".") } == true }
            .max { ($0.bundleIdentifier?.count ?? 0) < ($1.bundleIdentifier?.count ?? 0) }
        return owner.flatMap { app in app.bundleIdentifier.map { HostApp(bundleId: $0, name: app.localizedName) } }
    }

    /// 경로에서 가장 바깥 .app(앱 안에 든 도우미 앱은 본체로 봄)
    static func outermostApp(in path: String) -> String? {
        guard let range = path.range(of: ".app/") else { return nil }
        return String(path[..<range.lowerBound]) + ".app"
    }

    private static func executablePath(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(cString: buffer)
    }

    private static func parentPid(of pid: pid_t) -> pid_t? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
        return info.kp_eproc.e_ppid
    }
}
