import CoreAudio
import CoreMediaIO
import CoreWLAN
import Foundation
import ZeroDeckKit

/// 켜짐 상태 버튼(마이크 음소거, 카메라 사용, 와이파이)을 읽고 바꿉니다.
/// 방해 금지(집중 모드)는 전체 디스크 접근 권한이 필요하고, 블루투스는 비공개 API만 있어 넣지 않았습니다.
enum MacToggles {
    static func current() -> LiveToggles {
        LiveToggles(micMuted: MicMute.isMuted(), cameraInUse: CameraUsage.isAnyRunning(), wifiOn: WiFiPower.isOn())
    }

    /// 켜짐 상태를 바꿉니다. 실패하면 아이패드에 보여 줄 문구를 던집니다.
    static func toggle(_ kind: ToggleKind) throws(ActionFailure) {
        switch kind {
        case .micMute:
            guard let muted = MicMute.isMuted() else { throw ActionFailure(.invalid, "기본 입력 장치(마이크)를 찾지 못했습니다.") }
            try MicMute.setMuted(!muted)
        case .wifi:
            guard let on = WiFiPower.isOn() else { throw ActionFailure(.invalid, "와이파이 장치를 찾지 못했습니다.") }
            try WiFiPower.setOn(!on)
        case .camera:
            break
        }
    }
}

// MARK: 마이크 음소거(CoreAudio 기본 입력 장치)

enum MicMute {
    /// 음소거 속성이 없는 장치에서 입력 음량 0으로 대신할 때 되돌릴 음량
    nonisolated(unsafe) private static var savedVolume: Float32?
    private static let lock = NSLock()

    static func defaultInputDevice() -> AudioDeviceID? {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return status == noErr && id != 0 ? id : nil
    }

    private static func address(_ selector: AudioObjectPropertySelector, element: UInt32 = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioDevicePropertyScopeInput, mElement: element)
    }

    private static func settable(_ dev: AudioDeviceID, _ addr: AudioObjectPropertyAddress) -> Bool {
        var a = addr
        var settable = DarwinBoolean(false)
        return AudioObjectHasProperty(dev, &a) && AudioObjectIsPropertySettable(dev, &a, &settable) == noErr && settable.boolValue
    }

    /// 음량을 바꿀 수 있는 요소(전체, 없으면 채널 1, 2)
    private static func volumeElements(_ dev: AudioDeviceID) -> [UInt32] {
        if settable(dev, address(kAudioDevicePropertyVolumeScalar)) { return [kAudioObjectPropertyElementMain] }
        return [1, 2].filter { settable(dev, address(kAudioDevicePropertyVolumeScalar, element: $0)) }
    }

    static func isMuted() -> Bool? {
        guard let dev = defaultInputDevice() else { return nil }
        var addr = address(kAudioDevicePropertyMute)
        if AudioObjectHasProperty(dev, &addr) {
            var value = UInt32(0)
            var size = UInt32(MemoryLayout<UInt32>.size)
            if AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &value) == noErr { return value != 0 }
        }
        guard let element = volumeElements(dev).first else { return nil }
        var vaddr = address(kAudioDevicePropertyVolumeScalar, element: element)
        var volume = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(dev, &vaddr, 0, nil, &size, &volume) == noErr else { return nil }
        return volume <= 0.001
    }

    static func setMuted(_ muted: Bool) throws(ActionFailure) {
        guard let dev = defaultInputDevice() else { throw ActionFailure(.invalid, "기본 입력 장치(마이크)를 찾지 못했습니다.") }
        var addr = address(kAudioDevicePropertyMute)
        if settable(dev, addr) {
            var value = UInt32(muted ? 1 : 0)
            guard AudioObjectSetPropertyData(dev, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value) == noErr else {
                throw ActionFailure(.invalid, "마이크 음소거를 바꾸지 못했습니다.")
            }
            return
        }
        // 음소거 속성이 없는 장치: 입력 음량을 0으로 두고, 풀 때 이전 음량으로 되돌립니다.
        let elements = volumeElements(dev)
        guard !elements.isEmpty else { throw ActionFailure(.invalid, "이 마이크는 음소거와 입력 음량 조절을 지원하지 않습니다.") }
        var target: Float32 = 0
        if muted {
            var current = Float32(0)
            var size = UInt32(MemoryLayout<Float32>.size)
            var vaddr = address(kAudioDevicePropertyVolumeScalar, element: elements[0])
            if AudioObjectGetPropertyData(dev, &vaddr, 0, nil, &size, &current) == noErr, current > 0.001 {
                lock.withLock { savedVolume = current }
            }
        } else {
            target = lock.withLock { savedVolume } ?? 0.75
        }
        for element in elements {
            var vaddr = address(kAudioDevicePropertyVolumeScalar, element: element)
            var value = target
            guard AudioObjectSetPropertyData(dev, &vaddr, 0, nil, UInt32(MemoryLayout<Float32>.size), &value) == noErr else {
                throw ActionFailure(.invalid, "마이크 입력 음량을 바꾸지 못했습니다.")
            }
        }
    }
}

// MARK: 카메라 사용 중(CoreMediaIO, 읽기만)

enum CameraUsage {
    /// 어떤 앱이든 카메라를 쓰고 있는지(영상 장치 가운데 하나라도 실행 중)
    static func isAnyRunning() -> Bool? {
        var addr = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
                                             mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                             mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &addr, 0, nil, &size) == noErr else { return nil }
        let count = Int(size) / MemoryLayout<CMIOObjectID>.size
        guard count > 0 else { return false }
        var devices = [CMIOObjectID](repeating: 0, count: count)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &addr, 0, nil, size, &used, &devices) == noErr else { return nil }
        for device in devices {
            var running = UInt32(0)
            var runAddr = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                                                    mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeWildcard),
                                                    mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementWildcard))
            var got: UInt32 = 0
            if CMIOObjectHasProperty(device, &runAddr),
               CMIOObjectGetPropertyData(device, &runAddr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &got, &running) == noErr,
               running != 0 {
                return true
            }
        }
        return false
    }
}

// MARK: 와이파이(CoreWLAN)

enum WiFiPower {
    static func isOn() -> Bool? {
        guard let interface = CWWiFiClient.shared().interface() else { return nil }
        return interface.powerOn()
    }

    static func setOn(_ on: Bool) throws(ActionFailure) {
        guard let interface = CWWiFiClient.shared().interface() else { throw ActionFailure(.invalid, "와이파이 장치를 찾지 못했습니다.") }
        do {
            try interface.setPower(on)
        } catch {
            throw ActionFailure(.invalid, "와이파이를 \(on ? "켜지" : "끄지") 못했습니다: \(error.localizedDescription)")
        }
    }
}
