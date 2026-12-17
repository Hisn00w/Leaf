import AudioToolbox
import Combine
import CoreAudio
import Foundation

/// Live macOS default output device volume & mute controller via CoreAudio / AudioToolbox.
@MainActor
final class SystemVolumeController: ObservableObject {
    static let shared = SystemVolumeController()

    @Published private(set) var volume: Double = 50
    @Published private(set) var isMuted: Bool = false
    @Published private(set) var isAvailable: Bool = false
    @Published private(set) var outputDeviceName: String?

    private var observedDeviceID: AudioDeviceID = kAudioObjectUnknown
    private var defaultDeviceListener: AudioObjectPropertyListenerBlock?
    private var volumeListener: AudioObjectPropertyListenerBlock?
    private var muteListener: AudioObjectPropertyListenerBlock?

    private init() {
        installDefaultDeviceListener()
        refresh()
    }

    func refresh() {
        let deviceID = Self.defaultOutputDeviceID()
        if deviceID != observedDeviceID {
            removeDeviceListeners()
            observedDeviceID = deviceID
            installDeviceListeners(for: deviceID)
        }
        guard deviceID != kAudioObjectUnknown else {
            isAvailable = false
            outputDeviceName = nil
            return
        }
        outputDeviceName = Self.deviceName(for: deviceID)
        if let scalar = Self.readVolumeScalar(for: deviceID) {
            isAvailable = true
            volume = (Double(scalar) * 100.0).rounded()
        } else {
            isAvailable = false
        }
        isMuted = Self.readMuted(for: deviceID) ?? false
    }

    func setVolume(_ pct: Double) {
        let clamped = max(0, min(100, pct))
        volume = clamped
        let deviceID = observedDeviceID != kAudioObjectUnknown ? observedDeviceID : Self.defaultOutputDeviceID()
        guard deviceID != kAudioObjectUnknown else { return }
        let scalar = Float32(clamped / 100.0)
        Self.writeVolumeScalar(scalar, for: deviceID)
        if clamped > 0 && isMuted {
            setMuted(false)
        }
    }

    func setMuted(_ muted: Bool) {
        isMuted = muted
        let deviceID = observedDeviceID != kAudioObjectUnknown ? observedDeviceID : Self.defaultOutputDeviceID()
        guard deviceID != kAudioObjectUnknown else { return }
        Self.writeMuted(muted, for: deviceID)
    }

    func toggleMute() {
        setMuted(!isMuted)
    }

    // MARK: - CoreAudio Listeners

    private func installDefaultDeviceListener() {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.refresh() }
        }
        defaultDeviceListener = block
        AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            DispatchQueue.main,
            block
        )
    }

    private func installDeviceListeners(for deviceID: AudioDeviceID) {
        guard deviceID != kAudioObjectUnknown else { return }
        var volAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        let volBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.refresh() }
        }
        volumeListener = volBlock
        AudioObjectAddPropertyListenerBlock(deviceID, &volAddr, DispatchQueue.main, volBlock)

        var muteAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        let muteBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.refresh() }
        }
        muteListener = muteBlock
        AudioObjectAddPropertyListenerBlock(deviceID, &muteAddr, DispatchQueue.main, muteBlock)
    }

    private func removeDeviceListeners() {
        guard observedDeviceID != kAudioObjectUnknown else { return }
        if let volBlock = volumeListener {
            var volAddr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(observedDeviceID, &volAddr, DispatchQueue.main, volBlock)
            volumeListener = nil
        }
        if let muteBlock = muteListener {
            var muteAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(observedDeviceID, &muteAddr, DispatchQueue.main, muteBlock)
            muteListener = nil
        }
    }

    // MARK: - CoreAudio Low-Level Accessors

    private nonisolated static func defaultOutputDeviceID() -> AudioDeviceID {
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )
        return status == noErr ? deviceID : kAudioObjectUnknown
    }

    private nonisolated static func deviceName(for deviceID: AudioDeviceID) -> String? {
        var name: CFString?
        var size = UInt32(MemoryLayout<CFString?>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = withUnsafeMutablePointer(to: &name) { ptr in
            AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, ptr)
        }
        guard status == noErr, let name else { return nil }
        return name as String
    }

    private nonisolated static func readVolumeScalar(for deviceID: AudioDeviceID) -> Float32? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(deviceID, &address) {
            var scalar: Float32 = 0
            var size = UInt32(MemoryLayout<Float32>.size)
            if AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &scalar) == noErr {
                return max(0, min(1, scalar))
            }
        }
        for channel: UInt32 in [0, 1, 2] {
            var chAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: channel
            )
            if AudioObjectHasProperty(deviceID, &chAddr) {
                var scalar: Float32 = 0
                var size = UInt32(MemoryLayout<Float32>.size)
                if AudioObjectGetPropertyData(deviceID, &chAddr, 0, nil, &size, &scalar) == noErr {
                    return max(0, min(1, scalar))
                }
            }
        }
        return nil
    }

    private nonisolated static func writeVolumeScalar(_ scalar: Float32, for deviceID: AudioDeviceID) {
        var value = max(0, min(1, scalar))
        let size = UInt32(MemoryLayout<Float32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var settable: DarwinBoolean = false
        if AudioObjectHasProperty(deviceID, &address),
           AudioObjectIsPropertySettable(deviceID, &address, &settable) == noErr,
           settable.boolValue {
            _ = AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &value)
            return
        }
        for channel: UInt32 in [0, 1, 2] {
            var chAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: channel
            )
            var chSettable: DarwinBoolean = false
            if AudioObjectHasProperty(deviceID, &chAddr),
               AudioObjectIsPropertySettable(deviceID, &chAddr, &chSettable) == noErr,
               chSettable.boolValue {
                _ = AudioObjectSetPropertyData(deviceID, &chAddr, 0, nil, size, &value)
            }
        }
    }

    private nonisolated static func readMuted(for deviceID: AudioDeviceID) -> Bool? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &address) else { return nil }
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &muted) == noErr else { return nil }
        return muted != 0
    }

    private nonisolated static func writeMuted(_ muted: Bool, for deviceID: AudioDeviceID) {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var settable: DarwinBoolean = false
        guard AudioObjectHasProperty(deviceID, &address),
              AudioObjectIsPropertySettable(deviceID, &address, &settable) == noErr,
              settable.boolValue else { return }
        var val: UInt32 = muted ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        _ = AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &val)
    }
}
