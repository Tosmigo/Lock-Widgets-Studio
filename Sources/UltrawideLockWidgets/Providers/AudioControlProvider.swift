import AppKit
import CoreAudio
import Foundation

struct AudioOutputDevice: Identifiable, Equatable {
    let id: AudioDeviceID
    let name: String
    let isDefault: Bool
}

/// Event-driven CoreAudio system volume, mute, and output-device switcher.
/// Uses native CoreAudio property listener blocks (`AudioObjectAddPropertyListenerBlock`)
/// instead of 2-second polling, and uses in-process `NSAppleScript` fallback (zero `osascript` spawns!).
@MainActor
final class AudioControlProvider: ObservableObject {
    @Published var volume: Float = 0.5
    @Published var isMuted: Bool = false
    @Published var outputDevices: [AudioOutputDevice] = []
    @Published var activeDeviceName: String = "Speakers"

    private let audioQueue = DispatchQueue(label: "com.oscar.ultrawidelockwidgets.coreaudio", qos: .utility)
    private var isListeningSystem = false
    private var watchedDeviceID: AudioDeviceID = 0
    private var systemListenerBlock: AudioObjectPropertyListenerBlock?
    private var deviceListenerBlock: AudioObjectPropertyListenerBlock?

    func startObserving() {
        guard !isListeningSystem else { return }
        isListeningSystem = true

        let sysBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in self?.refresh() }
        }
        systemListenerBlock = sysBlock

        for selector in [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDevices] {
            var addr = AudioObjectPropertyAddress(
                mSelector: selector,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, audioQueue, sysBlock)
        }
        refresh()
    }

    func stopObserving() {
        guard isListeningSystem else { return }
        isListeningSystem = false
        if let sysBlock = systemListenerBlock {
            for selector in [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDevices] {
                var addr = AudioObjectPropertyAddress(
                    mSelector: selector,
                    mScope: kAudioObjectPropertyScopeGlobal,
                    mElement: kAudioObjectPropertyElementMain
                )
                AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, audioQueue, sysBlock)
            }
            systemListenerBlock = nil
        }
        detachDeviceListeners()
    }

    private func attachDeviceListeners(for devID: AudioDeviceID) {
        guard devID != 0, devID != watchedDeviceID else { return }
        detachDeviceListeners()
        watchedDeviceID = devID

        let devBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in self?.refresh() }
        }
        deviceListenerBlock = devBlock

        for selector in [kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyMute] {
            for elem in [kAudioObjectPropertyElementMain, 1, 2] {
                var addr = AudioObjectPropertyAddress(
                    mSelector: selector,
                    mScope: kAudioObjectPropertyScopeOutput,
                    mElement: elem
                )
                if AudioObjectHasProperty(devID, &addr) {
                    AudioObjectAddPropertyListenerBlock(devID, &addr, audioQueue, devBlock)
                }
            }
        }
    }

    private func detachDeviceListeners() {
        guard watchedDeviceID != 0, let devBlock = deviceListenerBlock else { return }
        for selector in [kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyMute] {
            for elem in [kAudioObjectPropertyElementMain, 1, 2] {
                var addr = AudioObjectPropertyAddress(
                    mSelector: selector,
                    mScope: kAudioObjectPropertyScopeOutput,
                    mElement: elem
                )
                AudioObjectRemovePropertyListenerBlock(watchedDeviceID, &addr, audioQueue, devBlock)
            }
        }
        watchedDeviceID = 0
        deviceListenerBlock = nil
    }

    func refresh() {
        audioQueue.async { [weak self] in
            let defaultID = Self.defaultOutputDeviceID()
            let devices = Self.listOutputDevices(defaultID: defaultID)
            let name = devices.first(where: \.isDefault)?.name ?? "Audio Output"
            let vol = Self.getVolume(deviceID: defaultID)
            let muted = Self.getMute(deviceID: defaultID)

            let ref = self
            DispatchQueue.main.async {
                guard let strongSelf = ref else { return }
                if strongSelf.isListeningSystem {
                    strongSelf.attachDeviceListeners(for: defaultID)
                }
                // Only publish changes when values actually differ (zero redundant SwiftUI redraws!)
                if strongSelf.outputDevices != devices { strongSelf.outputDevices = devices }
                if strongSelf.activeDeviceName != name { strongSelf.activeDeviceName = name }
                if let vol, abs(strongSelf.volume - vol) > 0.005 { strongSelf.volume = vol }
                if strongSelf.isMuted != muted { strongSelf.isMuted = muted }
            }
        }
    }

    func setVolume(_ newVolume: Float) {
        let clamped = max(0, min(1, newVolume))
        if abs(volume - clamped) > 0.002 { volume = clamped }
        audioQueue.async {
            let devID = Self.defaultOutputDeviceID()
            if !Self.setCoreAudioVolume(clamped, deviceID: devID) {
                let pct = Int(round(clamped * 100))
                var err: NSDictionary?
                _ = NSAppleScript(source: "set volume output volume \(pct)")?.executeAndReturnError(&err)
            }
        }
    }

    func toggleMute() {
        let next = !isMuted
        isMuted = next
        audioQueue.async {
            let devID = Self.defaultOutputDeviceID()
            if !Self.setCoreAudioMute(next, deviceID: devID) {
                var err: NSDictionary?
                _ = NSAppleScript(source: "set volume output muted \(next ? "true" : "false")")?.executeAndReturnError(&err)
            }
        }
    }

    func selectOutputDevice(_ deviceID: AudioDeviceID) {
        audioQueue.async { [weak self] in
            var dev = deviceID
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            let size = UInt32(MemoryLayout<AudioDeviceID>.size)
            _ = AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, size, &dev)
            let ref = self
            DispatchQueue.main.async {
                ref?.refresh()
            }
        }
    }

    // MARK: - CoreAudio C Helpers

    nonisolated private static func defaultOutputDeviceID() -> AudioDeviceID {
        var devID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &devID)
        return devID
    }

    nonisolated private static func listOutputDevices(defaultID: AudioDeviceID) -> [AudioOutputDevice] {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &dataSize) == noErr,
              dataSize > 0
        else { return [] }

        let count = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        var ids = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &dataSize, &ids) == noErr else {
            return []
        }

        var results: [AudioOutputDevice] = []
        for id in ids where hasOutputStreams(deviceID: id) {
            let name = deviceName(id)
            if !name.isEmpty {
                results.append(AudioOutputDevice(id: id, name: name, isDefault: id == defaultID))
            }
        }
        return results
    }

    nonisolated private static func hasOutputStreams(deviceID: AudioDeviceID) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        let status = AudioObjectGetPropertyDataSize(deviceID, &addr, 0, nil, &size)
        return status == noErr && size > 0
    }

    nonisolated private static func deviceName(_ deviceID: AudioDeviceID) -> String {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var cfName: CFString = "" as CFString
        var size = UInt32(MemoryLayout<CFString>.size)
        let status = withUnsafeMutablePointer(to: &cfName) { ptr in
            AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, ptr)
        }
        return status == noErr ? (cfName as String) : ""
    }

    nonisolated private static func getVolume(deviceID: AudioDeviceID) -> Float? {
        for element in [kAudioObjectPropertyElementMain, 1, 2] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioObjectPropertyScopeOutput,
                mElement: element
            )
            if AudioObjectHasProperty(deviceID, &addr) {
                var vol: Float32 = 0
                var size = UInt32(MemoryLayout<Float32>.size)
                if AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &vol) == noErr {
                    return vol
                }
            }
        }
        return nil
    }

    nonisolated private static func setCoreAudioVolume(_ vol: Float, deviceID: AudioDeviceID) -> Bool {
        var success = false
        for element in [kAudioObjectPropertyElementMain, 1, 2] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioObjectPropertyScopeOutput,
                mElement: element
            )
            var isSettable: DarwinBoolean = false
            if AudioObjectHasProperty(deviceID, &addr),
               AudioObjectIsPropertySettable(deviceID, &addr, &isSettable) == noErr,
               isSettable.boolValue {
                var v = Float32(vol)
                let size = UInt32(MemoryLayout<Float32>.size)
                if AudioObjectSetPropertyData(deviceID, &addr, 0, nil, size, &v) == noErr {
                    success = true
                }
            }
        }
        return success
    }

    nonisolated private static func getMute(deviceID: AudioDeviceID) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &addr) else { return false }
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        if AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &muted) == noErr {
            return muted != 0
        }
        return false
    }

    nonisolated private static func setCoreAudioMute(_ muted: Bool, deviceID: AudioDeviceID) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var isSettable: DarwinBoolean = false
        guard AudioObjectHasProperty(deviceID, &addr),
              AudioObjectIsPropertySettable(deviceID, &addr, &isSettable) == noErr,
              isSettable.boolValue
        else { return false }
        var val: UInt32 = muted ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectSetPropertyData(deviceID, &addr, 0, nil, size, &val) == noErr
    }
}
