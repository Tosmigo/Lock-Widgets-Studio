import Foundation
import IOBluetooth
import IOKit

struct BluetoothBatteryInfo: Identifiable, Equatable {
    var id: String { name }
    var name: String
    var percent: Int?
    var sfSymbol: String
}

struct DeepHardwareSnapshot: Equatable {
    var diskUsedGB: Double = 0
    var diskTotalGB: Double = 1
    var diskPercent: Double = 0
    var thermalLabel: String = "Nominal"
    var batteryTempC: Double? = nil
    var batteryCycles: Int? = nil
    var batteryHealthPercent: Int? = nil
    var batteryWatts: Double? = nil
    var bluetoothDevices: [BluetoothBatteryInfo] = []
    var uptimeText: String = ""
}

/// Zero-subprocess native IOKit hardware monitor: reads disk space, thermal state, SmartBattery
/// temperature/cycles/wattage/health, uptime, and Bluetooth HID batteries directly via IOKit
/// C APIs (`IOServiceGetMatchingServices` + `IORegistryEntryCreateCFProperties`) — NEVER spawns `ioreg`!
final class DeepHardwareProvider {
    private let queue = DispatchQueue(label: "com.oscar.ultrawidelockwidgets.deephw", qos: .utility)

    func sampleAsync(completion: @escaping (DeepHardwareSnapshot) -> Void) {
        queue.async {
            var snap = DeepHardwareSnapshot()

            // 1. Disk Space (rounded to whole GB to avoid noisy redraws)
            if let attrs = try? FileManager.default.attributesOfFileSystem(forPath: "/"),
               let total = attrs[.systemSize] as? NSNumber,
               let free = attrs[.systemFreeSize] as? NSNumber {
                let totalGB = round(total.doubleValue / 1_000_000_000.0)
                let freeGB = free.doubleValue / 1_000_000_000.0
                let usedGB = round(max(0, totalGB - freeGB))
                snap.diskTotalGB = totalGB
                snap.diskUsedGB = usedGB
                snap.diskPercent = totalGB > 0 ? round(min(100, (usedGB / totalGB) * 100.0)) : 0
            }

            // 2. Thermal State & Uptime
            switch ProcessInfo.processInfo.thermalState {
            case .nominal: snap.thermalLabel = "Cool"
            case .fair: snap.thermalLabel = "Warm"
            case .serious: snap.thermalLabel = "Hot"
            case .critical: snap.thermalLabel = "Critical"
            @unknown default: snap.thermalLabel = "Normal"
            }

            let upSec = Int(ProcessInfo.processInfo.systemUptime)
            let days = upSec / 86400
            let hrs = (upSec % 86400) / 3600
            let mins = (upSec % 3600) / 60
            snap.uptimeText = days > 0 ? "\(days)d \(hrs)h" : "\(hrs)h \(mins)m"

            // 3. SmartBattery (temp, cycles, wattage, health) via in-process IOKit (zero subprocesses!)
            Self.readSmartBatteryIOKit(into: &snap)

            // 4. Connected Bluetooth Peripherals + Battery % via in-process IOKit + IOBluetooth
            snap.bluetoothDevices = Self.sampleBluetoothDevices()

            DispatchQueue.main.async {
                completion(snap)
            }
        }
    }

    private static func readSmartBatteryIOKit(into snap: inout DeepHardwareSnapshot) {
        let matching = IOServiceMatching("AppleSmartBattery")
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }

        var unmanagedProps: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &unmanagedProps, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let props = unmanagedProps?.takeRetainedValue() as? [String: Any]
        else { return }

        if let temp = (props["Temperature"] as? NSNumber)?.intValue {
            snap.batteryTempC = round((Double(temp) / 100.0) * 10.0) / 10.0
        }
        if let cycles = (props["CycleCount"] as? NSNumber)?.intValue {
            snap.batteryCycles = cycles
        }
        if let maxCap = (props["AppleRawMaxCapacity"] as? NSNumber)?.intValue,
           let designCap = (props["DesignCapacity"] as? NSNumber)?.intValue,
           designCap > 0 {
            snap.batteryHealthPercent = min(100, Int(round(Double(maxCap) / Double(designCap) * 100.0)))
        }
        if let mV = (props["Voltage"] as? NSNumber)?.intValue,
           let mA = (props["Amperage"] as? NSNumber)?.intValue {
            let watts = (Double(mV) * Double(mA)) / 1_000_000.0
            snap.batteryWatts = round(watts * 10.0) / 10.0
        }
    }

    private static func sampleBluetoothDevices() -> [BluetoothBatteryInfo] {
        var byName: [String: BluetoothBatteryInfo] = [:]

        // Native in-process IOKit traversal of AppleDeviceManagementHIDEventService (Magic Mouse, Keyboards, Trackpads)
        if let matching = IOServiceMatching("AppleDeviceManagementHIDEventService") {
            var iterator: io_iterator_t = 0
            if IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS {
                defer { IOObjectRelease(iterator) }
                var entry = IOIteratorNext(iterator)
                while entry != 0 {
                    defer {
                        IOObjectRelease(entry)
                        entry = IOIteratorNext(iterator)
                    }
                    var unmanagedProps: Unmanaged<CFMutableDictionary>?
                    if IORegistryEntryCreateCFProperties(entry, &unmanagedProps, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                       let props = unmanagedProps?.takeRetainedValue() as? [String: Any],
                       let name = props["Product"] as? String, !name.isEmpty,
                       let pct = (props["BatteryPercent"] as? NSNumber)?.intValue {
                        byName[name] = BluetoothBatteryInfo(name: name, percent: pct, sfSymbol: symbolForDevice(name))
                    }
                }
            }
        }

        if let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] {
            for dev in paired where dev.isConnected() {
                let name = dev.name ?? "Bluetooth Device"
                if byName[name] == nil {
                    byName[name] = BluetoothBatteryInfo(name: name, percent: nil, sfSymbol: symbolForDevice(name))
                }
            }
        }

        return byName.values.sorted { lhs, rhs in
            if (lhs.percent != nil) != (rhs.percent != nil) { return lhs.percent != nil }
            return lhs.name < rhs.name
        }
    }

    private static func symbolForDevice(_ name: String) -> String {
        let lower = name.lowercased()
        if lower.contains("airpod") { return "airpodspro" }
        if lower.contains("head") || lower.contains("bose") || lower.contains("sony") || lower.contains("buds") { return "headphones" }
        if lower.contains("mouse") || lower.contains("mx ") { return "computermouse.fill" }
        if lower.contains("keyboard") || lower.contains("keychron") { return "keyboard.fill" }
        if lower.contains("trackpad") { return "rectangle.and.hand.point.up.left.filled" }
        if lower.contains("controller") || lower.contains("xbox") || lower.contains("dualsense") { return "gamecontroller.fill" }
        return "dot.radiowaves.left.and.right"
    }
}
