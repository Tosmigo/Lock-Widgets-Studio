import CoreAudio
import Foundation

struct AudioOutputDevice: Identifiable, Equatable {
    let id: AudioDeviceID
    let name: String
    let isDefault: Bool
}

/// CoreAudio system volume, mute, and output-device switcher (Built-in Speakers, Focusrite, AirPods, HDMI, etc.).
@MainActor
final class AudioControlProvider: ObservableObject {
    @Published var volume: Float = 0.5
    @Published var isMuted: Bool = false
    @Published var outputDevices: [AudioOutputDevice] = []
    @Published var activeDeviceName: String = "Speakers"

    private let audioQueue = DispatchQueue(label: "com.oscar.ultrawidelockwidgets.coreaudio", qos: .utility)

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
                strongSelf.outputDevices = devices
                strongSelf.activeDeviceName = name
                if let vol { strongSelf.volume = vol }
                strongSelf.isMuted = muted
            }
        }
    }

    func setVolume(_ newVolume: Float) {
        let clamped = max(0, min(1, newVolume))
        volume = clamped
        audioQueue.async {
            let devID = Self.defaultOutputDeviceID()
            if !Self.setCoreAudioVolume(clamped, deviceID: devID) {
                let pct = Int(round(clamped * 100))
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                p.arguments = ["-e", "set volume output volume \(pct)"]
                try? p.run()
            }
        }
    }

    func toggleMute() {
        let next = !isMuted
        isMuted = next
        audioQueue.async {
            let devID = Self.defaultOutputDeviceID()
            if !Self.setCoreAudioMute(next, deviceID: devID) {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                p.arguments = ["-e", "set volume output muted \(next ? "true" : "false")"]
                try? p.run()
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
                mScope: kAudioDevicePropertyScopeOutput,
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
                mScope: kAudioDevicePropertyScopeOutput,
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
            mScope: kAudioDevicePropertyScopeOutput,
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
            mScope: kAudioDevicePropertyScopeOutput,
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
