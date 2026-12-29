import AppKit
import CoreGraphics
import SwiftUI

/// NSHostingView subclass that accepts clicks on the very first click even inside
/// a non-activating panel, without bringing the app to the front.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override var mouseDownCanMoveWindow: Bool {
        false
    }
}

/// Borderless transparent panel used per individual widget instance.
/// Supports OS-level per-widget click-through (`ignoresMouseEvents`) and
/// optional Desktop-only keyboard input (never stealing Lock Screen password focus).
final class WidgetPanel: NSPanel {
    enum LayerRole {
        case desktop
        case lockScreenSkyLight400
    }

    let role: LayerRole
    var allowsDesktopKeyboardFocus: Bool = false

    init(contentRect: NSRect, role: LayerRole) {
        self.role = role
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        alphaValue = 1.0
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
        ignoresMouseEvents = false
        acceptsMouseMovedEvents = true
        isReleasedWhenClosed = false
        appearance = NSAppearance(named: .darkAqua)

        switch role {
        case .desktop:
            let desktopLevel = Int(CGWindowLevelForKey(.desktopIconWindow)) + 1
            level = NSWindow.Level(rawValue: desktopLevel)
            collectionBehavior = [
                .canJoinAllSpaces,
                .stationary,
                .ignoresCycle
            ]
            canBecomeVisibleWithoutLogin = false

        case .lockScreenSkyLight400:
            canBecomeVisibleWithoutLogin = true
            level = NSWindow.Level(rawValue: Int(SkyLightSpaceLevel.notificationCenterAtScreenLock.rawValue))
            collectionBehavior = [
                .fullScreenAuxiliary,
                .stationary,
                .canJoinAllSpaces,
                .ignoresCycle
            ]
        }
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    override var canBecomeKey: Bool {
        // NEVER become key on the SkyLight Lock Screen so macOS password typing is 100% protected.
        role == .desktop && allowsDesktopKeyboardFocus
    }

    override var canBecomeMain: Bool { false }
}

/// Manages independent Desktop and SkyLight Level-400 panels for every `WidgetInstance`
/// across all connected displays, plus seamless transition into and out of Live Studio Mode
/// with independent, movable, multi-monitor floating Catalog & Inspector panels.
@MainActor
final class WindowManager {
    private let store: WidgetStore
    private let lockMonitor: LockStateMonitor
    let screenClearManager = ScreenClearManager()

    private var desktopPanels: [UUID: WidgetPanel] = [:]
    private var lockPanels: [UUID: WidgetPanel] = [:]
    private var studioWindow: StudioOverlayWindow?
    private var catalogPanel: StudioFloatingPanel?
    private var inspectorPanel: StudioFloatingPanel?

    private var screenObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    private var isStarted = false

    init(store: WidgetStore, lockMonitor: LockStateMonitor) {
        self.store = store
        self.lockMonitor = lockMonitor

        lockMonitor.onStateChange = { [weak self] _ in
            guard let strongSelf = self else { return }
            Task { @MainActor in
                if strongSelf.lockMonitor.shouldShowLockLayer && strongSelf.store.isStudioModeActive {
                    strongSelf.exitStudioMode()
                }
                strongSelf.syncAllPanels()
            }
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let strongSelf = self else { return }
            Task { @MainActor in
                strongSelf.syncAllPanels()
                strongSelf.repositionStudioOverlayIfActive()
            }
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let strongSelf = self else { return }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 450_000_000)
                strongSelf.syncAllPanels()
            }
        }
    }

    deinit {
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
    }

    func start() {
        guard !isStarted else {
            syncAllPanels()
            return
        }
        isStarted = true
        syncAllPanels()
    }

    // MARK: - Studio Mode Lifecycle & Movable Multi-Monitor Floating Panels

    func enterStudioMode(displayName: String? = nil) {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }

        let targetName = displayName ?? store.studioEditingDisplayName
        let chosenScreen = resolveScreen(matching: targetName) ?? resolveScreen(matching: "LG ULTRAWIDE") ?? screens[0]
        store.studioEditingDisplayName = chosenScreen.localizedName
        store.studioCanvasSize = chosenScreen.frame.size
        store.isStudioModeActive = true
        store.previewLockLayer = false

        // Hide live panels while editing so the 1:1 Studio Canvas is the sole interactive surface.
        hideAllLivePanels()

        if store.config.clearScreenByDefaultInStudio {
            screenClearManager.clearScreen()
        }

        if let existing = studioWindow {
            existing.setFrame(chosenScreen.frame, display: true)
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let overlay = StudioOverlayWindow(
            screen: chosenScreen,
            store: store,
            screenClearManager: screenClearManager,
            onSwitchDisplay: { [weak self] nextScreenName in
                self?.switchStudioDisplay(to: nextScreenName)
            },
            onToggleCatalog: { [weak self] in
                self?.toggleStudioCatalog()
            },
            onToggleInspector: { [weak self] in
                self?.toggleStudioInspector()
            },
            onShowInspectorForSelection: { [weak self] in
                self?.showStudioInspector()
            },
            onDraggingStateChanged: { [weak self] isDragging in
                self?.setStudioPanelsDragDimmed(isDragging)
            },
            onClose: { [weak self] in
                self?.exitStudioMode()
            }
        )
        studioWindow = overlay
        overlay.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func switchStudioDisplay(to displayName: String) {
        guard let screen = resolveScreen(matching: displayName) else { return }
        store.studioEditingDisplayName = screen.localizedName
        store.studioCanvasSize = screen.frame.size
        store.selectedWidgetID = nil
        studioWindow?.setFrame(screen.frame, display: true)
    }

    func toggleStudioCatalog() {
        guard store.isStudioModeActive else { return }
        if let panel = catalogPanel, panel.isVisible {
            panel.orderOut(nil)
            store.isCatalogPanelVisible = false
            return
        }
        showStudioCatalog()
    }

    func showStudioCatalog() {
        guard store.isStudioModeActive else { return }
        let screen = resolveScreen(matching: store.studioEditingDisplayName) ?? NSScreen.screens.first
        let defaultFrame = NSRect(
            x: (screen?.frame.minX ?? 0) + 28,
            y: (screen?.frame.maxY ?? 800) - 660,
            width: 356,
            height: 580
        )

        let panel: StudioFloatingPanel
        if let existing = catalogPanel {
            panel = existing
        } else {
            panel = StudioFloatingPanel(
                title: "Add Widgets — Lock Widgets Studio",
                initialFrame: defaultFrame,
                minSize: NSSize(width: 310, height: 380)
            )
            if let saved = store.config.studioCatalogFrame {
                panel.restoreFrame(saved)
            }
            panel.onFrameChanged = { [weak self] savedFrame in
                guard let self else { return }
                self.store.config.studioCatalogFrame = savedFrame
                self.store.saveConfig()
            }
            panel.onPanelClosed = { [weak self] in
                self?.store.isCatalogPanelVisible = false
            }
            panel.setRootView(
                WidgetCatalogView(
                    store: store,
                    onAdded: { [weak self] keepOpen in
                        guard let self else { return }
                        if !keepOpen {
                            self.catalogPanel?.orderOut(nil)
                            self.store.isCatalogPanelVisible = false
                        }
                        self.showStudioInspector()
                    },
                    onClose: { [weak self] in
                        self?.catalogPanel?.orderOut(nil)
                        self?.store.isCatalogPanelVisible = false
                    }
                )
            )
            catalogPanel = panel
        }

        store.isCatalogPanelVisible = true
        panel.setDragDimmed(false)
        panel.makeKeyAndOrderFront(nil)
    }

    func toggleStudioInspector() {
        guard store.isStudioModeActive else { return }
        if let panel = inspectorPanel, panel.isVisible {
            panel.orderOut(nil)
            store.isInspectorPanelVisible = false
            return
        }
        showStudioInspector()
    }

    func showStudioInspector() {
        guard store.isStudioModeActive else { return }
        let screen = resolveScreen(matching: store.studioEditingDisplayName) ?? NSScreen.screens.first
        let defaultFrame = NSRect(
            x: (screen?.frame.maxX ?? 1200) - 386,
            y: (screen?.frame.maxY ?? 800) - 680,
            width: 360,
            height: 600
        )

        let panel: StudioFloatingPanel
        if let existing = inspectorPanel {
            panel = existing
        } else {
            panel = StudioFloatingPanel(
                title: "Widget Inspector — Lock Widgets Studio",
                initialFrame: defaultFrame,
                minSize: NSSize(width: 326, height: 420)
            )
            if let saved = store.config.studioInspectorFrame {
                panel.restoreFrame(saved)
            }
            panel.onFrameChanged = { [weak self] savedFrame in
                guard let self else { return }
                self.store.config.studioInspectorFrame = savedFrame
                self.store.saveConfig()
            }
            panel.onPanelClosed = { [weak self] in
                self?.store.isInspectorPanelVisible = false
            }
            panel.setRootView(
                StudioInspectorView(
                    store: store,
                    onClose: { [weak self] in
                        self?.inspectorPanel?.orderOut(nil)
                        self?.store.isInspectorPanelVisible = false
                    }
                )
            )
            inspectorPanel = panel
        }

        store.isInspectorPanelVisible = true
        panel.setDragDimmed(false)
        panel.orderFrontRegardless()
    }

    func setStudioPanelsDragDimmed(_ dimmed: Bool) {
        if let cp = catalogPanel, cp.isVisible {
            cp.setDragDimmed(dimmed)
        }
        if let ip = inspectorPanel, ip.isVisible {
            ip.setDragDimmed(dimmed)
        }
    }

    func exitStudioMode() {
        store.isStudioModeActive = false
        store.selectedWidgetID = nil
        store.isCatalogPanelVisible = false
        store.isInspectorPanelVisible = false

        catalogPanel?.orderOut(nil)
        catalogPanel = nil
        inspectorPanel?.orderOut(nil)
        inspectorPanel = nil

        studioWindow?.orderOut(nil)
        studioWindow = nil
        screenClearManager.restoreApps()
        syncAllPanels()
    }

    private func repositionStudioOverlayIfActive() {
        guard store.isStudioModeActive, let overlay = studioWindow else { return }
        if let screen = resolveScreen(matching: store.studioEditingDisplayName) ?? NSScreen.screens.first {
            store.studioEditingDisplayName = screen.localizedName
            store.studioCanvasSize = screen.frame.size
            overlay.setFrame(screen.frame, display: true)
        }
    }

    // MARK: - Live Per-Widget Panel Sync

    func syncAllPanels() {
        guard isStarted else { return }

        let screens = NSScreen.screens
        let activeWidgets = store.config.activeProfile.widgets.sorted { $0.zIndex < $1.zIndex }
        let activeIDs = Set(activeWidgets.map(\.id))

        for (id, panel) in desktopPanels where !activeIDs.contains(id) {
            panel.orderOut(nil)
            panel.close()
            desktopPanels.removeValue(forKey: id)
        }
        for (id, panel) in lockPanels where !activeIDs.contains(id) {
            panel.orderOut(nil)
            SkyLightOperator.shared.forgetWindow(panel)
            panel.close()
            lockPanels.removeValue(forKey: id)
        }

        let lgScreen = resolveScreen(matching: "LG ULTRAWIDE")
        let anyMatched = activeWidgets.contains { resolveScreen(matching: $0.displayName) != nil }
        store.isTargetDisplayConnected = (lgScreen != nil) || anyMatched
        if let lg = lgScreen {
            store.connectedDisplaySummary = "\(lg.localizedName) (\(Int(lg.frame.width))×\(Int(lg.frame.height)))"
        } else if let first = screens.first {
            store.connectedDisplaySummary = "\(first.localizedName) (LG unplugged)"
        } else {
            store.connectedDisplaySummary = "No displays"
        }

        if store.isStudioModeActive {
            hideAllLivePanels()
            store.activeLayerDescription = "Studio Customize Mode"
            return
        }

        let useLockLayer = lockMonitor.shouldShowLockLayer || store.previewLockLayer
        var visibleLockCount = 0
        var visibleDesktopCount = 0

        for widget in activeWidgets {
            guard let screen = resolveScreen(matching: widget.displayName) else {
                desktopPanels[widget.id]?.orderOut(nil)
                lockPanels[widget.id]?.orderOut(nil)
                continue
            }

            let halo: CGFloat = 12
            let frame = NSRect(
                x: round(screen.frame.minX + widget.x - halo),
                y: round(screen.frame.minY + widget.y - halo),
                width: round(widget.width + halo * 2),
                height: round(widget.height + halo * 2)
            )

            let desktop = ensurePanel(for: widget, role: .desktop, initialFrame: frame)
            let lock = ensurePanel(for: widget, role: .lockScreenSkyLight400, initialFrame: frame)

            desktop.ignoresMouseEvents = widget.clickThrough
            desktop.allowsDesktopKeyboardFocus = widget.kind.supportsDesktopKeyboardInput && !widget.clickThrough
            desktop.setFrame(frame, display: true)

            lock.ignoresMouseEvents = widget.clickThrough
            lock.allowsDesktopKeyboardFocus = false
            lock.setFrame(frame, display: true)

            if useLockLayer {
                desktop.orderOut(nil)
                let showOnLock = (widget.visibility == .both || widget.visibility == .lockScreenOnly)
                if showOnLock {
                    SkyLightOperator.shared.ensureDelegated(lock)
                    lock.orderFrontRegardless()
                    visibleLockCount += 1
                } else {
                    lock.orderOut(nil)
                }
            } else {
                lock.orderOut(nil)
                let showOnDesktop = store.config.showOnDesktopWhenUnlocked &&
                    (widget.visibility == .both || widget.visibility == .desktopOnly)
                if showOnDesktop {
                    desktop.orderFrontRegardless()
                    visibleDesktopCount += 1
                } else {
                    desktop.orderOut(nil)
                }
            }
        }

        if useLockLayer {
            if visibleLockCount > 0 {
                SkyLightOperator.shared.showSpace()
                store.activeLayerDescription = store.previewLockLayer && !lockMonitor.shouldShowLockLayer
                    ? "SkyLight Level 400 (Preview • \(visibleLockCount) boxes)"
                    : "SkyLight Level 400 (Locked • \(visibleLockCount) boxes)"
            } else {
                SkyLightOperator.shared.hideSpace()
                store.activeLayerDescription = "Lock Screen (0 widgets visible)"
            }
        } else {
            SkyLightOperator.shared.hideSpace()
            if visibleDesktopCount > 0 {
                store.activeLayerDescription = "Desktop Layer (\(visibleDesktopCount) boxes)"
            } else if !store.config.showOnDesktopWhenUnlocked {
                store.activeLayerDescription = "Hidden until Lock Screen"
            } else {
                store.activeLayerDescription = "Sleeping (target display unplugged)"
            }
        }
    }

    private func ensurePanel(for widget: WidgetInstance, role: WidgetPanel.LayerRole, initialFrame: NSRect) -> WidgetPanel {
        switch role {
        case .desktop:
            if let existing = desktopPanels[widget.id] { return existing }
            let panel = WidgetPanel(contentRect: initialFrame, role: .desktop)
            let hosting = FirstMouseHostingView(
                rootView: WidgetRenderer(store: store, widgetID: widget.id, isLockScreen: false, isStudioPreview: false)
            )
            hosting.wantsLayer = true
            hosting.layer?.backgroundColor = NSColor.clear.cgColor
            panel.contentView = hosting
            desktopPanels[widget.id] = panel
            return panel

        case .lockScreenSkyLight400:
            if let existing = lockPanels[widget.id] { return existing }
            let panel = WidgetPanel(contentRect: initialFrame, role: .lockScreenSkyLight400)
            let hosting = FirstMouseHostingView(
                rootView: WidgetRenderer(store: store, widgetID: widget.id, isLockScreen: true, isStudioPreview: false)
            )
            hosting.wantsLayer = true
            hosting.layer?.backgroundColor = NSColor.clear.cgColor
            panel.contentView = hosting
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            SkyLightOperator.shared.delegateWindow(panel)
            panel.orderOut(nil)
            panel.alphaValue = 1
            lockPanels[widget.id] = panel
            return panel
        }
    }

    func resolveScreen(matching nameFilter: String) -> NSScreen? {
        let trimmed = nameFilter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return NSScreen.screens.first { $0.localizedName.localizedCaseInsensitiveContains(trimmed) }
    }

    func hideAllLivePanels() {
        for panel in desktopPanels.values { panel.orderOut(nil) }
        for panel in lockPanels.values { panel.orderOut(nil) }
        SkyLightOperator.shared.hideSpace()
    }

    func shutdown() {
        exitStudioMode()
        hideAllLivePanels()
        SkyLightOperator.shared.destroySpace()
    }
}
