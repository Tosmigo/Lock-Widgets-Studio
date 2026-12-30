import Darwin
import Foundation
import IOKit.ps

public struct SystemStatsSnapshot: Equatable {
    public var hasBattery: Bool = false
    public var batteryPercent: Int = 100
    public var isCharging: Bool = false
    public var isPluggedIn: Bool = false

    public var cpuPercent: Double = 0
    public var ramPercent: Double = 0
    public var ramUsedGB: Double = 0
    public var ramTotalGB: Double = 16

    public var networkConnected: Bool = false
    public var networkLabel: String = "Offline"
    public var downloadBytesPerSec: Double = 0
    public var uploadBytesPerSec: Double = 0

    public init() {}

    public func formattedRate(_ bytesPerSec: Double) -> String {
        if bytesPerSec >= 1_048_576 {
            return String(format: "%.1fM", bytesPerSec / 1_048_576.0)
        } else if bytesPerSec >= 1024 {
            return String(format: "%.0fK", bytesPerSec / 1024.0)
        } else {
            return "0K"
        }
    }

    /// True ONLY when any user-visible value in `SystemStatsWidgetView` actually changed,
    /// avoiding sub-percent / sub-KB noise redraws.
    public func hasVisibleChange(comparedTo other: SystemStatsSnapshot) -> Bool {
        hasBattery != other.hasBattery ||
        batteryPercent != other.batteryPercent ||
        isCharging != other.isCharging ||
        isPluggedIn != other.isPluggedIn ||
        Int(round(cpuPercent)) != Int(round(other.cpuPercent)) ||
        Int(round(ramPercent)) != Int(round(other.ramPercent)) ||
        Int(round(ramUsedGB * 10)) != Int(round(other.ramUsedGB * 10)) ||
        networkConnected != other.networkConnected ||
        formattedRate(downloadBytesPerSec) != other.formattedRate(other.downloadBytesPerSec) ||
        formattedRate(uploadBytesPerSec) != other.formattedRate(other.uploadBytesPerSec)
    }
}

/// Samples live macOS hardware vitals off the main thread: Battery (IOKit), CPU (Mach tick delta),
/// RAM (vm_statistics64), and Network throughput (getifaddrs — zero CoreWLAN/tccd XPC!).
final class SystemStatsProvider {
    private let queue = DispatchQueue(label: "com.oscar.ultrawidelockwidgets.sysstats", qos: .utility)
    private var prevCPUUser: UInt64 = 0
    private var prevCPUSystem: UInt64 = 0
    private var prevCPUNice: UInt64 = 0
    private var prevCPUIdle: UInt64 = 0
    private var hasPrevCPU = false

    private var prevNetIn: UInt64 = 0
    private var prevNetOut: UInt64 = 0
    private var prevNetTime: Date?

    func sampleAsync(completion: @escaping (SystemStatsSnapshot) -> Void) {
        queue.async { [weak self] in
            guard let self else { return }
            let snap = self.sample()
            DispatchQueue.main.async {
                completion(snap)
            }
        }
    }

    func sample() -> SystemStatsSnapshot {
        var snap = SystemStatsSnapshot()
        sampleBattery(into: &snap)
        snap.cpuPercent = sampleCPU()
        sampleRAM(into: &snap)
        sampleNetwork(into: &snap)
        return snap
    }

    private func sampleBattery(into snap: inout SystemStatsSnapshot) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return }

        for item in list {
            guard let desc = IOPSGetPowerSourceDescription(info, item)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            if let type = desc[kIOPSTypeKey as String] as? String, type == kIOPSInternalBatteryType as String {
                snap.hasBattery = true
                let cur = desc[kIOPSCurrentCapacityKey as String] as? Int ?? 0
                let maxCap = desc[kIOPSMaxCapacityKey as String] as? Int ?? 100
                if maxCap > 0 {
                    snap.batteryPercent = min(100, max(0, Int(round(Double(cur) / Double(maxCap) * 100.0))))
                }
                snap.isCharging = (desc[kIOPSIsChargingKey as String] as? Bool) ?? false
                let state = desc[kIOPSPowerSourceStateKey as String] as? String
                snap.isPluggedIn = (state == kIOPSACPowerValue as String)
                break
            }
        }
    }

    private func sampleCPU() -> Double {
        var numCPUs: natural_t = 0
        var cpuInfo: processor_info_array_t?
        var numCPUInfo: mach_msg_type_number_t = 0

        let res = host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &numCPUs,
            &cpuInfo,
            &numCPUInfo
        )

        guard res == KERN_SUCCESS, let info = cpuInfo else {
            return 0
        }

        defer {
            let size = vm_size_t(numCPUInfo) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), size)
        }

        var totalUser: UInt64 = 0
        var totalSystem: UInt64 = 0
        var totalNice: UInt64 = 0
        var totalIdle: UInt64 = 0

        for i in 0..<Int(numCPUs) {
            let base = i * Int(CPU_STATE_MAX)
            totalUser &+= UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]))
            totalSystem &+= UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]))
            totalNice &+= UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]))
            totalIdle &+= UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]))
        }

        defer {
            prevCPUUser = totalUser
            prevCPUSystem = totalSystem
            prevCPUNice = totalNice
            prevCPUIdle = totalIdle
            hasPrevCPU = true
        }

        guard hasPrevCPU else { return 0 }

        let dUser = totalUser >= prevCPUUser ? totalUser - prevCPUUser : 0
        let dSys = totalSystem >= prevCPUSystem ? totalSystem - prevCPUSystem : 0
        let dNice = totalNice >= prevCPUNice ? totalNice - prevCPUNice : 0
        let dIdle = totalIdle >= prevCPUIdle ? totalIdle - prevCPUIdle : 0

        let active = dUser + dSys + dNice
        let total = active + dIdle
        guard total > 0 else { return 0 }
        return min(100, max(0, Double(active) / Double(total) * 100.0))
    }

    private func sampleRAM(into snap: inout SystemStatsSnapshot) {
        let totalBytes = Double(ProcessInfo.processInfo.physicalMemory)
        snap.ramTotalGB = totalBytes / 1_073_741_824.0

        var vmStat = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let hostPort = mach_host_self()

        let kr = withUnsafeMutablePointer(to: &vmStat) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(hostPort, HOST_VM_INFO64, intPtr, &count)
            }
        }

        guard kr == KERN_SUCCESS else { return }

        var pageSize: vm_size_t = 4096
        host_page_size(hostPort, &pageSize)

        let internalPages = UInt64(vmStat.internal_page_count)
        let purgeable = UInt64(vmStat.purgeable_count)
        let appPages = internalPages > purgeable ? (internalPages - purgeable) : 0
        let wired = UInt64(vmStat.wire_count)
        let compressed = UInt64(vmStat.compressor_page_count)

        let usedBytes = Double(appPages + wired + compressed) * Double(pageSize)
        snap.ramUsedGB = usedBytes / 1_073_741_824.0
        snap.ramPercent = totalBytes > 0 ? min(100, max(0, usedBytes / totalBytes * 100.0)) : 0
    }

    private func sampleNetwork(into snap: inout SystemStatsSnapshot) {
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let first = ifaddrPtr else { return }
        defer { freeifaddrs(ifaddrPtr) }

        var totalIn: UInt64 = 0
        var totalOut: UInt64 = 0
        var anyActiveInterface = false

        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let current = ptr {
            let flags = Int32(current.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isRunning = (flags & IFF_RUNNING) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0

            if isUp && isRunning && !isLoopback,
               let namePtr = current.pointee.ifa_name,
               let addr = current.pointee.ifa_addr,
               addr.pointee.sa_family == UInt8(AF_LINK),
               let dataPtr = current.pointee.ifa_data {
                let name = String(cString: namePtr)
                if name.hasPrefix("en") || name.hasPrefix("utun") {
                    let ifData = dataPtr.assumingMemoryBound(to: if_data.self).pointee
                    if name.hasPrefix("en") {
                        totalIn &+= UInt64(ifData.ifi_ibytes)
                        totalOut &+= UInt64(ifData.ifi_obytes)
                        if ifData.ifi_ibytes > 0 || ifData.ifi_obytes > 0 {
                            anyActiveInterface = true
                        }
                    }
                }
            }
            ptr = current.pointee.ifa_next
        }

        let now = Date()
        if let prevTime = prevNetTime {
            let dt = now.timeIntervalSince(prevTime)
            if dt > 0.2 {
                let dIn = totalIn >= prevNetIn ? totalIn - prevNetIn : 0
                let dOut = totalOut >= prevNetOut ? totalOut - prevNetOut : 0
                snap.downloadBytesPerSec = Double(dIn) / dt
                snap.uploadBytesPerSec = Double(dOut) / dt
            }
        }
        prevNetIn = totalIn
        prevNetOut = totalOut
        prevNetTime = now

        // Zero-XPC connectivity check from getifaddrs (avoids calling CWWiFiClient.ssid()
        // which triggers airportd / tccd / opendirectoryd XPC on every poll!)
        snap.networkConnected = anyActiveInterface
        snap.networkLabel = anyActiveInterface ? "Online" : "Offline"
    }
}
