#if os(macOS)
import AppKit
import CoreAudio
import AudioToolbox
import CoreGraphics

/// 미디어 키(설계서 6절 미디어와 볼륨). 마지막으로 재생한 앱이 신호를 받습니다.
public enum MediaKeys {
    // IOKit hidsystem ev_keymap.h의 NX_KEYTYPE_ 값
    static let play: Int32 = 16, next: Int32 = 17, previous: Int32 = 18

    public static func send(_ command: MediaCommand) async {
        let key: Int32 = switch command {
        case .playPause: play
        case .next: next
        case .previous: previous
        }
        await post(key: key, down: true)
        try? await Task.sleep(for: .milliseconds(10))
        await post(key: key, down: false)
    }

    // 볼륨 키(NX_KEYTYPE_SOUND_UP, SOUND_DOWN, MUTE)
    static let soundUp: Int32 = 0, soundDown: Int32 = 1, mute: Int32 = 7

    /// 키보드의 볼륨 키와 같은 신호를 보냅니다. macOS 볼륨 표시가 뜨고, 출력 장치 종류와 관계없이 시스템 볼륨이 바뀝니다.
    /// 한 번 누를 때 macOS 기준 한 칸(16칸 중 1칸)씩 움직입니다.
    public static func sendVolumeKey(_ command: VolumeCommand) async {
        let key: Int32
        var presses = 1
        switch command {
        case .up(let step): key = soundUp; presses = max(1, Int((Double(step) / 6.25).rounded()))
        case .down(let step): key = soundDown; presses = max(1, Int((Double(step) / 6.25).rounded()))
        case .toggleMute: key = mute
        case .set: return
        }
        for _ in 0..<min(presses, 16) {
            await post(key: key, down: true)
            try? await Task.sleep(for: .milliseconds(10))
            await post(key: key, down: false)
            try? await Task.sleep(for: .milliseconds(30))
        }
    }

    @MainActor
    private static func post(key: Int32, down: Bool) {
        let flags = NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00)
        let data1 = Int((key << 16) | ((down ? 0xA : 0xB) << 8))
        let event = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: flags,
                                       timestamp: 0, windowNumber: 0, context: nil,
                                       subtype: 8, data1: data1, data2: -1)
        event?.cgEvent?.post(tap: .cghidEventTap)
    }
}

/// 기본 출력 장치의 볼륨과 음소거(CoreAudio)
public enum SystemAudio {
    public static func defaultOutputDevice() -> AudioDeviceID? {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return status == noErr && id != 0 ? id : nil
    }

    private static func volumeAddress() -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                   mScope: kAudioDevicePropertyScopeOutput,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private static func muteAddress() -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute,
                                   mScope: kAudioDevicePropertyScopeOutput,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    /// 0~100
    public static func volume() -> Int? {
        guard let dev = defaultOutputDevice() else { return nil }
        var addr = volumeAddress()
        guard AudioObjectHasProperty(dev, &addr) else { return nil }
        var value = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &value) == noErr else { return nil }
        return Int((value * 100).rounded())
    }

    public static func setVolume(_ percent: Int) throws(ActionFailure) {
        guard let dev = defaultOutputDevice() else { throw ActionFailure(.invalid, "출력 장치를 찾지 못했습니다.") }
        var addr = volumeAddress()
        var settable = DarwinBoolean(false)
        guard AudioObjectHasProperty(dev, &addr),
              AudioObjectIsPropertySettable(dev, &addr, &settable) == noErr, settable.boolValue else {
            throw ActionFailure(.invalid, "지금 출력 장치는 볼륨 조절을 지원하지 않습니다.")
        }
        var value = Float32(min(max(percent, 0), 100)) / 100
        let status = AudioObjectSetPropertyData(dev, &addr, 0, nil, UInt32(MemoryLayout<Float32>.size), &value)
        guard status == noErr else { throw ActionFailure(.invalid, "볼륨을 바꾸지 못했습니다(\(status)).") }
    }

    public static func isMuted() -> Bool? {
        guard let dev = defaultOutputDevice() else { return nil }
        var addr = muteAddress()
        guard AudioObjectHasProperty(dev, &addr) else { return nil }
        var value = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &value) == noErr else { return nil }
        return value != 0
    }

    public static func setMuted(_ muted: Bool) throws(ActionFailure) {
        guard let dev = defaultOutputDevice() else { throw ActionFailure(.invalid, "출력 장치를 찾지 못했습니다.") }
        var addr = muteAddress()
        var settable = DarwinBoolean(false)
        guard AudioObjectHasProperty(dev, &addr),
              AudioObjectIsPropertySettable(dev, &addr, &settable) == noErr, settable.boolValue else {
            throw ActionFailure(.invalid, "지금 출력 장치는 음소거를 지원하지 않습니다.")
        }
        var value: UInt32 = muted ? 1 : 0
        let status = AudioObjectSetPropertyData(dev, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
        guard status == noErr else { throw ActionFailure(.invalid, "음소거를 바꾸지 못했습니다(\(status)).") }
    }

    public static func apply(_ command: VolumeCommand) throws(ActionFailure) {
        switch command {
        case .toggleMute:
            try setMuted(!(isMuted() ?? false))
        case .set(let v):
            try setVolume(v)
        case .up(let step):
            try setVolume((volume() ?? 50) + step)
            if isMuted() == true { try? setMuted(false) }
        case .down(let step):
            try setVolume((volume() ?? 50) - step)
        }
    }
}

/// 화면 잠금 상태
public enum ScreenLock {
    public static var isLocked: Bool {
        guard let dict = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (dict["CGSSessionScreenIsLocked"] as? Bool) == true
            || (dict["CGSSessionScreenIsLocked"] as? Int) == 1
    }
}
#endif
