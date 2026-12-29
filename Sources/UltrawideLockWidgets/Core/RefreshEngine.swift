import AppKit
import Foundation
import Network

public enum WidgetHealthStatus: String, Equatable {
    case ok = "OK"
    case refreshing = "Refreshing"
    case warning = "Warning"
    case error = "Error"
    case idle = "Idle"
}

public struct WidgetHealthRecord: Identifiable, Equatable {
    public var id: UUID
    public var kind: WidgetKind
    public var title: String
    public var status: WidgetHealthStatus
    public var lastUpdated: Date?
    public var lastDetail: String

    public init(id: UUID, kind: WidgetKind, title: String, status: WidgetHealthStatus, lastUpdated: Date? = nil, lastDetail: String = "") {
        self.id = id
        self.kind = kind
        self.title = title
        self.status = status
        self.lastUpdated = lastUpdated
        self.lastDetail = lastDetail
    }
}

/// Centralized refresh reliability engine:
/// - Tracks per-widget health, last refresh time, and error diagnostics for Settings -> Refresh & Health
/// - Monitors `NWPathMonitor` for Wi-Fi/Ethernet/VPN/Tailscale reconnects -> auto-triggers debounced refresh
/// - Monitors `NSWorkspace.didWakeNotification` -> auto-recovers all connections after Mac sleep
/// - Tracks per-widget refresh timestamps so custom `refreshIntervalOverrideSeconds` are honored cleanly
@MainActor
final class RefreshEngine: ObservableObject {
    @Published var healthByWidget: [UUID: WidgetHealthRecord] = [:]
    @Published var isNetworkReachable: Bool = true
    @Published var networkSummary: String = "Connected"
    @Published var lastAutoRecoveryDate: Date? = nil
    @Published var totalRefreshesCompleted: Int = 0

    var onAutoRecoveryNeeded: ((String) -> Void)?

    private var pathMonitor: NWPathMonitor?
    private let monitorQueue = DispatchQueue(label: "com.oscar.lockwidgetsstudio.netpath", qos: .utility)
    private var wakeObserver: NSObjectProtocol?
    private var lastReachableState: Bool? = nil
    private var lastRefreshByWidget: [UUID: Date] = [:]
    private var recoveryDebounceTask: Task<Void, Never>?

    func start() {
        stop()

        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let reachable = (path.status == .satisfied)
            var iface = "Online"
            if path.usesInterfaceType(.wifi) { iface = "Wi-Fi" }
            else if path.usesInterfaceType(.wiredEthernet) { iface = "Ethernet" }
            else if path.usesInterfaceType(.other) { iface = "VPN / Tunnel" }
            let summary = reachable ? iface : "Offline"

            DispatchQueue.main.async {
                guard let strongSelf = self else { return }
                let wasReachable = strongSelf.lastReachableState
                strongSelf.lastReachableState = reachable
                strongSelf.isNetworkReachable = reachable
                strongSelf.networkSummary = summary

                if reachable && wasReachable == false {
                    strongSelf.scheduleAutoRecovery(reason: "Network restored (\(summary))")
                }
            }
        }
        monitor.start(queue: monitorQueue)
        pathMonitor = monitor

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let strongSelf = self else { return }
            Task { @MainActor in
                strongSelf.scheduleAutoRecovery(reason: "System wake")
            }
        }
    }

    func stop() {
        pathMonitor?.cancel()
        pathMonitor = nil
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        recoveryDebounceTask?.cancel()
        recoveryDebounceTask = nil
    }

    private func scheduleAutoRecovery(reason: String) {
        recoveryDebounceTask?.cancel()
        recoveryDebounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled, let self else { return }
            self.lastAutoRecoveryDate = Date()
            NSLog("[RefreshEngine] Auto-recovery triggered: %@", reason)
            self.onAutoRecoveryNeeded?(reason)
        }
    }

    func shouldRefresh(widget: WidgetInstance, defaultInterval: TimeInterval, now: Date = Date()) -> Bool {
        let interval = Double(widget.refreshIntervalOverrideSeconds ?? Int(defaultInterval))
        let clamped = max(5.0, interval)
        guard let last = lastRefreshByWidget[widget.id] else { return true }
        return now.timeIntervalSince(last) >= clamped
    }

    func markRefreshed(widgetID: UUID, now: Date = Date()) {
        lastRefreshByWidget[widgetID] = now
    }

    func recordRunning(widget: WidgetInstance) {
        healthByWidget[widget.id] = WidgetHealthRecord(
            id: widget.id,
            kind: widget.kind,
            title: widget.effectiveTitle,
            status: .refreshing,
            lastUpdated: healthByWidget[widget.id]?.lastUpdated,
            lastDetail: "Updating..."
        )
    }

    func recordSuccess(widget: WidgetInstance, detail: String = "Synced") {
        let now = Date()
        lastRefreshByWidget[widget.id] = now
        totalRefreshesCompleted += 1
        healthByWidget[widget.id] = WidgetHealthRecord(
            id: widget.id,
            kind: widget.kind,
            title: widget.effectiveTitle,
            status: .ok,
            lastUpdated: now,
            lastDetail: detail
        )
    }

    func recordWarning(widget: WidgetInstance, detail: String) {
        let now = Date()
        lastRefreshByWidget[widget.id] = now
        healthByWidget[widget.id] = WidgetHealthRecord(
            id: widget.id,
            kind: widget.kind,
            title: widget.effectiveTitle,
            status: .warning,
            lastUpdated: now,
            lastDetail: detail
        )
    }

    func recordError(widget: WidgetInstance, error: String) {
        let now = Date()
        lastRefreshByWidget[widget.id] = now
        healthByWidget[widget.id] = WidgetHealthRecord(
            id: widget.id,
            kind: widget.kind,
            title: widget.effectiveTitle,
            status: .error,
            lastUpdated: now,
            lastDetail: error
        )
    }

    func prune(validIDs: Set<UUID>) {
        healthByWidget = healthByWidget.filter { validIDs.contains($0.key) }
        lastRefreshByWidget = lastRefreshByWidget.filter { validIDs.contains($0.key) }
    }
}
