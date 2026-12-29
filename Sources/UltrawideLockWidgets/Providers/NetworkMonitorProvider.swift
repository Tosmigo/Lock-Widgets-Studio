import Darwin
import Foundation

struct NetworkMonitorSnapshot: Equatable {
    var localIP: String = "--"
    var tailscaleActive: Bool = false
    var tailscaleIP: String? = nil
    var vpnActive: Bool = false
    var pingHost: String = "1.1.1.1"
    var pingMs: Double? = nil
    var pingHistory: [Double] = []
}

/// Inspects local LAN IP, Tailscale CGNAT (`100.64.0.0/10`) tunnel IP, VPN `utun` status,
/// and live round-trip ping latency in milliseconds.
final class NetworkMonitorProvider {
    private let queue = DispatchQueue(label: "com.oscar.ultrawidelockwidgets.netmon", qos: .utility)
    private var history: [Double] = []

    func sampleAsync(pingHost: String, completion: @escaping (NetworkMonitorSnapshot) -> Void) {
        let target = pingHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "1.1.1.1" : pingHost

        queue.async { [weak self] in
            var snap = NetworkMonitorSnapshot(pingHost: target)
            let (lanIP, tsIP, vpnOn) = Self.inspectInterfaces()
            snap.localIP = lanIP ?? "Offline"
            snap.tailscaleIP = tsIP
            snap.tailscaleActive = (tsIP != nil)
            snap.vpnActive = vpnOn

            if let ms = Self.measurePingMs(host: target) {
                snap.pingMs = ms
                if let self {
                    self.history.append(ms)
                    if self.history.count > 20 { self.history.removeFirst() }
                    snap.pingHistory = self.history
                }
            } else if let self {
                snap.pingHistory = self.history
            }

            DispatchQueue.main.async {
                completion(snap)
            }
        }
    }

    private static func inspectInterfaces() -> (lanIP: String?, tailscaleIP: String?, vpnActive: Bool) {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return (nil, nil, false) }
        defer { freeifaddrs(ifaddr) }

        var lanIP: String?
        var tailscaleIP: String?
        var vpnActive = false

        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let cur = ptr {
            let flags = Int32(cur.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isRunning = (flags & IFF_RUNNING) != 0
            let isLoop = (flags & IFF_LOOPBACK) != 0

            if isUp && isRunning && !isLoop,
               let namePtr = cur.pointee.ifa_name,
               let addr = cur.pointee.ifa_addr,
               addr.pointee.sa_family == UInt8(AF_INET) {
                let name = String(cString: namePtr)
                var hostBuf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &hostBuf, socklen_t(hostBuf.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: hostBuf)
                    if name.hasPrefix("en") && lanIP == nil {
                        lanIP = ip
                    } else if name.hasPrefix("utun") {
                        if ip.hasPrefix("100.") {
                            tailscaleIP = ip
                        } else if !ip.hasPrefix("169.254.") {
                            vpnActive = true
                        }
                    }
                }
            }
            ptr = cur.pointee.ifa_next
        }
        return (lanIP, tailscaleIP, vpnActive)
    }

    private static func measurePingMs(host: String) -> Double? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/sbin/ping")
        proc.arguments = ["-c", "1", "-W", "1500", host]
        let out = Pipe()
        proc.standardOutput = out
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else { return nil }
            let text = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            if let range = text.range(of: "time=") {
                let tail = text[range.upperBound...].prefix(16)
                let numStr = tail.prefix { $0.isNumber || $0 == "." }
                return Double(numStr)
            }
        } catch {
            return nil
        }
        return nil
    }
}
