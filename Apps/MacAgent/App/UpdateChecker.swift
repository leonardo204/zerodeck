import AppKit
import Foundation
import Observation

/// GitHub 릴리스 기반 업데이트 확인과 설치
@MainActor
@Observable
final class UpdateChecker {
    enum State: Equatable {
        case idle
        case checking
        case upToDate(String)
        case available(version: String, downloadURL: URL)
        case downloading
        case installing
        case failed(String)
    }

    static let autoCheckKey = "autoCheckUpdates"
    private static let teamID = "XU8HS9JUTS"
    private static let bundleID = "com.leonardo204.zerodeck.agent"
    private static let latestURL = URL(string: "https://api.github.com/repos/leonardo204/zerodeck/releases/latest")!

    var state: State = .idle
    var autoCheck: Bool {
        didSet {
            UserDefaults.standard.set(autoCheck, forKey: Self.autoCheckKey)
            if autoCheck { startAutoCheck() } else { timerTask?.cancel(); timerTask = nil }
        }
    }

    let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    @ObservationIgnored private var timerTask: Task<Void, Never>?

    init() {
        autoCheck = UserDefaults.standard.object(forKey: Self.autoCheckKey) as? Bool ?? true
    }

    /// 실행 10초 뒤 첫 확인, 이후 24시간마다 반복합니다.
    func startAutoCheck() {
        timerTask?.cancel()
        guard autoCheck else { return }
        timerTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            while !Task.isCancelled {
                await self?.check(manual: false)
                try? await Task.sleep(for: .seconds(24 * 60 * 60))
            }
        }
    }

    // MARK: - 확인

    private struct Release: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: URL
        }
        let tag_name: String
        let assets: [Asset]
    }

    func check(manual: Bool = true) async {
        switch state {
        case .checking, .downloading, .installing: return
        default: break
        }
        if !manual, case .available = state { return }
        state = .checking
        var request = URLRequest(url: Self.latestURL, timeoutInterval: 20)
        request.setValue("zerodeck-agent/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw UpdateError("업데이트 정보를 가져오지 못했습니다.")
            }
            let release = try JSONDecoder().decode(Release.self, from: data)
            let latest = release.tag_name
            let latestClean = latest.hasPrefix("v") ? String(latest.dropFirst()) : latest
            if Self.isNewer(latestClean, than: currentVersion) {
                guard let asset = release.assets.first(where: { $0.name.hasPrefix("zerodeck-agent-") && $0.name.hasSuffix(".zip") }) else {
                    throw UpdateError("내려받을 파일을 찾지 못했습니다.")
                }
                state = .available(version: latestClean, downloadURL: asset.browser_download_url)
            } else {
                state = .upToDate(currentVersion)
            }
        } catch {
            state = manual ? .failed(Self.message(error)) : .idle
        }
    }

    nonisolated static func isNewer(_ a: String, than b: String) -> Bool {
        func parts(_ s: String) -> [Int] {
            let t = s.hasPrefix("v") ? String(s.dropFirst()) : s
            return t.split(separator: ".").map { Int($0.prefix(while: \.isNumber)) ?? 0 }
        }
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    // MARK: - 설치

    private struct UpdateError: Error { let text: String; init(_ t: String) { text = t } }

    private static func message(_ error: Error) -> String {
        (error as? UpdateError)?.text ?? error.localizedDescription
    }

    func install() async {
        guard case .available(_, let url) = state else { return }
        state = .downloading
        let work = FileManager.default.temporaryDirectory
            .appendingPathComponent("zerodeck-update-\(UUID().uuidString)", isDirectory: true)
        do {
            let extractDir = work.appendingPathComponent("app", isDirectory: true)
            try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)
            var request = URLRequest(url: url, timeoutInterval: 120)
            request.setValue("zerodeck-agent/\(currentVersion)", forHTTPHeaderField: "User-Agent")
            let (tmp, response) = try await URLSession.shared.download(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw UpdateError("업데이트 파일을 내려받지 못했습니다.")
            }
            let zip = work.appendingPathComponent("update.zip")
            try FileManager.default.moveItem(at: tmp, to: zip)

            state = .installing
            try await Self.run("/usr/bin/ditto", ["-x", "-k", zip.path, extractDir.path])
            let newApp = extractDir.appendingPathComponent("zerodeck Agent.app")
            guard FileManager.default.fileExists(atPath: newApp.path) else {
                throw UpdateError("내려받은 파일에 앱이 없습니다.")
            }
            try await Self.verify(newApp)

            let dest = Bundle.main.bundleURL
            let parent = dest.deletingLastPathComponent()
            guard FileManager.default.isWritableFile(atPath: parent.path) else {
                NSWorkspace.shared.activateFileViewerSelecting([newApp])
                state = .failed("응용 프로그램 폴더에 쓸 수 없습니다. 내려받은 파일을 직접 옮겨 주십시오.")
                return
            }

            let script = work.appendingPathComponent("install.sh")
            let body = """
            #!/bin/sh
            PID="$1"; NEW="$2"; DEST="$3"
            while kill -0 "$PID" 2>/dev/null; do sleep 0.5; done
            # 새 앱을 옆에 먼저 복사하고, 성공했을 때만 기존 앱과 바꿉니다. 실패하면 기존 앱을 그대로 다시 엽니다.
            STAGE="$DEST.new"; OLD="$DEST.old"
            rm -rf "$STAGE" "$OLD"
            if /usr/bin/ditto "$NEW" "$STAGE" && mv "$DEST" "$OLD" && mv "$STAGE" "$DEST"; then
              /usr/bin/xattr -dr com.apple.quarantine "$DEST" 2>/dev/null
              rm -rf "$OLD"
            else
              [ -d "$OLD" ] && [ ! -d "$DEST" ] && mv "$OLD" "$DEST"
              rm -rf "$STAGE"
            fi
            /usr/bin/open "$DEST"
            """
            try body.write(to: script, atomically: true, encoding: .utf8)
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = [script.path, String(ProcessInfo.processInfo.processIdentifier), newApp.path, dest.path]
            p.standardInput = FileHandle.nullDevice
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            try p.run()
            NSApp.terminate(nil)
        } catch {
            state = .failed(Self.message(error))
        }
    }

    private static func verify(_ app: URL) async throws {
        try await run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])
        let info = try await run("/usr/bin/codesign", ["-dv", app.path])
        guard info.contains("TeamIdentifier=\(teamID)"), info.contains("Identifier=\(bundleID)") else {
            throw UpdateError("내려받은 앱의 서명 정보가 일치하지 않습니다.")
        }
        try await run("/usr/sbin/spctl", ["--assess", "--type", "execute", app.path])
    }

    /// 명령을 실행하고 표준 출력과 표준 오류를 합쳐 돌려줍니다. 실패하면 오류를 던집니다.
    @discardableResult
    private static func run(_ path: String, _ args: [String]) async throws -> String {
        try await Task.detached {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: path)
            p.arguments = args
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = pipe
            try p.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            let out = String(decoding: data, as: UTF8.self)
            guard p.terminationStatus == 0 else {
                throw UpdateError("업데이트 검증에 실패했습니다(\((path as NSString).lastPathComponent)).")
            }
            return out
        }.value
    }
}
