import Foundation
import IOBluetooth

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

/// Samples deep macOS hardware vitals: root disk usage, thermal state, battery temperature/cycles/wattage,
/// system uptime, and connected Bluetooth peripheral battery levels.
final class DeepHardwareProvider {
    private let queue = DispatchQueue(label: "com.oscar.ultrawidelockwidgets.deephw", qos: .utility)

    func sampleAsync(completion: @escaping (DeepHardwareSnapshot) -> Void) {
        queue.async {
            var snap = DeepHardwareSnapshot()

            // 1. Disk Space
            if let attrs = try? FileManager.default.attributesOfFileSystem(forPath: "/"),
               let total = attrs[.systemSize] as? NSNumber,
               let free = attrs[.systemFreeSize] as? NSNumber {
                let totalGB = total.doubleValue / 1_000_000_000.0
                let freeGB = free.doubleValue / 1_000_000_000.0
                let usedGB = max(0, totalGB - freeGB)
                snap.diskTotalGB = totalGB
                snap.diskUsedGB = usedGB
                snap.diskPercent = totalGB > 0 ? min(100, (usedGB / totalGB) * 100.0) : 0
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

            // 3. SmartBattery (temp, cycles, wattage, health) via ioreg
            if let battText = Self.runCommand("/usr/sbin/ioreg", args: ["-rw0", "-c", "AppleSmartBattery"]) {
                if let temp = Self.extractInt(key: "\"Temperature\" =", in: battText) {
                    snap.batteryTempC = Double(temp) / 100.0
                }
                snap.batteryCycles = Self.extractInt(key: "\"CycleCount\" =", in: battText)
                if let maxCap = Self.extractInt(key: "\"AppleRawMaxCapacity\" =", in: battText),
                   let designCap = Self.extractInt(key: "\"DesignCapacity\" =", in: battText),
                   designCap > 0 {
                    snap.batteryHealthPercent = min(100, Int(round(Double(maxCap) / Double(designCap) * 100.0)))
                }
                if let mV = Self.extractInt(key: "\"Voltage\" =", in: battText),
                   let mA = Self.extractSignedInt(key: "\"Amperage\" =", in: battText) {
                    snap.batteryWatts = (Double(mV) * Double(mA)) / 1_000_000.0
                }
            }

            // 4. Connected Bluetooth Peripherals + Battery %
            snap.bluetoothDevices = Self.sampleBluetoothDevices()

            DispatchQueue.main.async {
                completion(snap)
            }
        }
    }

    private static func sampleBluetoothDevices() -> [BluetoothBatteryInfo] {
        var byName: [String: BluetoothBatteryInfo] = [:]

        // Parse Apple HID Bluetooth battery levels (Magic Mouse, Keyboards, Trackpads, etc.)
        if let hidOut = runCommand("/usr/sbin/ioreg", args: ["-rn", "AppleDeviceManagementHIDEventService"]) {
            let blocks = hidOut.components(separatedBy: "+-o ")
            for block in blocks {
                guard let name = extractQuotedString(key: "\"Product\" =", in: block), !name.isEmpty,
                      let pct = extractInt(key: "\"BatteryPercent\" =", in: block)
                else { continue }
                byName[name] = BluetoothBatteryInfo(name: name, percent: pct, sfSymbol: symbolForDevice(name))
            }
        }

        // Supplement with currently connected IOBluetooth devices (AirPods, speakers, controllers)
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

    private static func extractInt(key: String, in text: String) -> Int? {
        guard let range = text.range(of: key) else { return nil }
        let tail = text[range.upperBound...].prefix(32).trimmingCharacters(in: .whitespaces)
        let digits = tail.prefix { $0.isNumber }
        return Int(digits)
    }

    private static func extractSignedInt(key: String, in text: String) -> Int? {
        guard let range = text.range(of: key) else { return nil }
        let tail = text[range.upperBound...].prefix(32).trimmingCharacters(in: .whitespaces)
        var s = ""
        for ch in tail {
            if (ch == "-" && s.isEmpty) || ch.isNumber { s.append(ch) }
            else { break }
        }
        return Int(s)
    }

    private static func extractQuotedString(key: String, in text: String) -> String? {
        guard let range = text.range(of: key) else { return nil }
        let tail = text[range.upperBound...].prefix(80)
        guard let firstQ = tail.firstIndex(of: "\"") else { return nil }
        let afterFirst = tail[tail.index(after: firstQ)...]
        guard let secondQ = afterFirst.firstIndex(of: "\"") else { return nil }
        return String(afterFirst[..<secondQ])
    }

    private static func runCommand(_ path: String, args: [String]) -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = args
        let out = Pipe()
        proc.standardOutput = out
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            return String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)
        } catch {
            return nil
        }
    }
}
