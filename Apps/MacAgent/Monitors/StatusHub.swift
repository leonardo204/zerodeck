import AppKit
import AudioToolbox
import CoreAudio
import ZeroDeckKit

/// 상태 수집(설계서 7절). 아이패드가 하나라도 연결되어 있을 때만 동작합니다.
final class StatusHub: @unchecked Sendable {
    private let lock = NSLock()
    private var running = false
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var audioListeners: [(AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    private var statsTimer: DispatchSourceTimer?
    private let sampler = SystemStatsSampler()
    private let queue = DispatchQueue(label: "zerodeck.status")
    private var _nowPlaying: NowPlayingPayload?
    private var systemSubscribers = Set<String>()
    private var lastPermissions: PermissionsPayload?
    let assets: AssetStore

    /// 상태를 보낼 곳(모든 인증 기기에 전송)
    var broadcast: (@Sendable (MessageType, any Codable & Sendable) -> Void)?

    init(assets: AssetStore) {
        self.assets = assets
    }

    var nowPlaying: NowPlayingPayload? { lock.withLock { _nowPlaying } }

    // MARK: 시작과 정지

    func setActive(_ active: Bool) {
        let changed: Bool = lock.withLock {
            guard running != active else { return false }
            running = active
            return true
        }
        guard changed else { return }
        DispatchQueue.main.async { active ? self.start() : self.stop() }
    }

    private func start() {
        let dnc = DistributedNotificationCenter.default()
        for (name, source) in [(NowPlayingParser.musicNotification, NowPlayingParser.Source.music),
                               (NowPlayingParser.spotifyNotification, .spotify)] {
            let obs = dnc.addObserver(forName: Notification.Name(name), object: nil, queue: nil) { [weak self] note in
                self?.handleNowPlaying(source: source, userInfo: note.userInfo ?? [:])
            }
            observers.append((dnc, obs))
        }
        let wnc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            let obs = wnc.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in self?.sendToggles() }
            observers.append((wnc, obs))
        }
        addAudioListeners()
        sendToggles()
        queryInitialNowPlaying()
    }

    private func stop() {
        for (center, obs) in observers { center.removeObserver(obs) }
        observers.removeAll()
        for (id, addr, block) in audioListeners {
            var a = addr
            AudioObjectRemovePropertyListenerBlock(id, &a, queue, block)
        }
        audioListeners.removeAll()
        lock.withLock { systemSubscribers.removeAll() }
        updateStatsTimer()
    }

    // MARK: 구독

    func setSubscription(deviceId: String, system: Bool) {
        lock.withLock {
            if system { systemSubscribers.insert(deviceId) } else { systemSubscribers.remove(deviceId) }
        }
        updateStatsTimer()
    }

    /// 연결이 끊긴 기기의 구독 정리
    func prune(connected ids: [String]) {
        lock.withLock { systemSubscribers.formIntersection(ids) }
        updateStatsTimer()
    }

    private func updateStatsTimer() {
        let want = lock.withLock { running && !systemSubscribers.isEmpty }
        queue.async {
            if want, self.statsTimer == nil {
                let timer = DispatchSource.makeTimerSource(queue: self.queue)
                timer.schedule(deadline: .now(), repeating: 2)
                timer.setEventHandler { [weak self] in
                    guard let self else { return }
                    self.broadcast?(.stateSystem, self.sampler.sample())
                }
                timer.resume()
                self.statsTimer = timer
            } else if !want, let timer = self.statsTimer {
                timer.cancel()
                self.statsTimer = nil
            }
        }
    }

    // MARK: 볼륨, 음소거, 실행 중 앱

    func currentToggles() -> TogglesPayload {
        let apps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap(\.bundleIdentifier)
        return TogglesPayload(muted: SystemAudio.isMuted(), volume: SystemAudio.volume(), runningApps: apps)
    }

    func sendToggles() {
        broadcast?(.stateToggles, currentToggles())
    }

    private func addAudioListeners() {
        // 기본 출력 장치가 바뀌면 장치별 감지를 다시 붙입니다.
        let deviceChanged: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.removeDeviceListeners()
                self.addDeviceListeners()
                self.sendToggles()
            }
        }
        var defaultAddr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                     mScope: kAudioObjectPropertyScopeGlobal,
                                                     mElement: kAudioObjectPropertyElementMain)
        if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defaultAddr, queue, deviceChanged) == noErr {
            audioListeners.append((AudioObjectID(kAudioObjectSystemObject), defaultAddr, deviceChanged))
        }
        addDeviceListeners()
    }

    private func addDeviceListeners() {
        guard let device = SystemAudio.defaultOutputDevice() else { return }
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.sendToggles() }
        for selector in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute] {
            var addr = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioDevicePropertyScopeOutput,
                                                  mElement: kAudioObjectPropertyElementMain)
            if AudioObjectHasProperty(device, &addr),
               AudioObjectAddPropertyListenerBlock(device, &addr, queue, block) == noErr {
                audioListeners.append((device, addr, block))
            }
        }
    }

    private func removeDeviceListeners() {
        audioListeners.removeAll { id, addr, block in
            guard id != AudioObjectID(kAudioObjectSystemObject) else { return false }
            var a = addr
            AudioObjectRemovePropertyListenerBlock(id, &a, queue, block)
            return true
        }
    }

    // MARK: 권한

    func currentPermissions() -> PermissionsPayload {
        PermissionsPayload(accessibility: PermissionMonitor.isAccessibilityTrusted)
    }

    /// 권한이 바뀌었을 때만 보냅니다.
    func sendPermissionsIfChanged() {
        let now = currentPermissions()
        let changed: Bool = lock.withLock {
            defer { lastPermissions = now }
            return lastPermissions != now
        }
        if changed { broadcast?(.statePermissions, now) }
    }

    // MARK: 재생 곡

    private func handleNowPlaying(source: NowPlayingParser.Source, userInfo: [AnyHashable: Any]) {
        var payload = NowPlayingParser.parse(source: source, userInfo: userInfo)
        let previous = nowPlaying
        // 같은 곡이면 앨범 표지 해시를 이어서 씁니다.
        if var p = payload, let previous, previous.title == p.title, previous.artist == p.artist, previous.source == p.source {
            p.artworkSha256 = previous.artworkSha256
            payload = p
        }
        lock.withLock { _nowPlaying = payload }
        broadcast?(.stateNowPlaying, payload ?? NowPlayingPayload(source: source.rawValue, title: "", artist: "", isPlaying: false))
        if let p = payload, p.artworkSha256 == nil {
            fetchArtwork(source: source, for: p)
        }
    }

    /// 연결 직후 1회: 실행 중인 앱에만 AppleScript로 묻습니다(조회 때문에 앱이 실행되지 않게).
    private func queryInitialNowPlaying() {
        for source in [NowPlayingParser.Source.music, .spotify] {
            guard !NSRunningApplication.runningApplications(withBundleIdentifier: source.bundleId).isEmpty else { continue }
            let app = source.rawValue
            let script = """
            tell application "\(app)"
              if player state is stopped then return ""
              set s to "Paused"
              if player state is playing then set s to "Playing"
              return (name of current track) & "\\n" & (artist of current track) & "\\n" & (album of current track) & "\\n" & s
            end tell
            """
            Task.detached { [weak self] in
                guard let out = try? await ProcessRunner.run("/usr/bin/osascript", ["-"], timeout: 5, stdin: Data(script.utf8)),
                      out.status == 0 else { return }
                let parts = out.stdout.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\n")
                guard parts.count == 4 else { return }
                self?.handleNowPlaying(source: source, userInfo: ["Name": parts[0], "Artist": parts[1],
                                                                  "Album": parts[2], "Player State": parts[3]])
            }
        }
    }

    /// 앨범 표지: Music은 AppleScript로 원본 데이터를, Spotify는 표지 주소를 받아 256px PNG로 저장합니다.
    private func fetchArtwork(source: NowPlayingParser.Source, for payload: NowPlayingPayload) {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: source.bundleId).isEmpty else { return }
        queue.async { [weak self] in
            guard let self else { return }
            var imageData: Data?
            switch source {
            case .music:
                let script = NSAppleScript(source: """
                tell application "Music" to if player state is not stopped then return raw data of artwork 1 of current track
                """)
                var error: NSDictionary?
                imageData = script?.executeAndReturnError(&error).data
            case .spotify:
                let script = NSAppleScript(source: "tell application \"Spotify\" to return artwork url of current track")
                var error: NSDictionary?
                if let s = script?.executeAndReturnError(&error).stringValue, let url = URL(string: s), url.scheme == "https" {
                    imageData = try? Data(contentsOf: url)
                }
            }
            guard let imageData, let png = Self.resizedPNG(imageData, size: 256), let sha = self.assets.store(png: png) else { return }
            let updated: NowPlayingPayload? = self.lock.withLock {
                guard var current = self._nowPlaying, current.title == payload.title else { return nil }
                current.artworkSha256 = sha
                self._nowPlaying = current
                return current
            }
            if let updated { self.broadcast?(.stateNowPlaying, updated) }
        }
    }

    static func resizedPNG(_ data: Data, size: Int) -> Data? {
        guard let image = NSImage(data: data),
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }
}
