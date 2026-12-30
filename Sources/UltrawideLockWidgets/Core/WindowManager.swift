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
    var allowsLockScreenKeyboardFocus: Bool = false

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
        // Only allow Lock Screen key focus when explicitly typing the macOS password into the Privacy Mode unlock prompt.
        (role == .desktop && allowsDesktopKeyboardFocus) || (role == .lockScreenSkyLight400 && allowsLockScreenKeyboardFocus)
    }

    override var canBecomeMain: Bool { false }
}

/// Manages independent Desktop and SkyLight Level-400 panels for every `WidgetInstance`
/// across ALL connected displays, plus Simultaneous Multi-Monitor Studio Mode with
/// cross-monitor widget dragging and movable floating Catalog & Inspector panels.
@MainActor
final class WindowManager {
    private let store: WidgetStore
    private let lockMonitor: LockStateMonitor
    let screenClearManager = ScreenClearManager()
    let studioDragCoordinator = StudioDragCoordinator()

    private var desktopPanels: [UUID: WidgetPanel] = [:]
    private var lockPanels: [UUID: WidgetPanel] = [:]
    private var studioWindows: [String: StudioOverlayWindow] = [:]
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
                strongSelf.store.isActuallyScreenLocked = strongSelf.lockMonitor.isLocked
                if !strongSelf.lockMonitor.isLocked && strongSelf.store.privacyModeManager.showLockScreenPasswordPrompt {
                    strongSelf.store.privacyModeManager.cancelInlinePasswordPrompt()
                }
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
                strongSelf.rebuildStudioOverlaysIfActive()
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

    // MARK: - Simultaneous Multi-Monitor Studio Mode Lifecycle

    func enterStudioMode(displayName: String? = nil) {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }

        let targetName = displayName ?? store.studioEditingDisplayName
        let primaryScreen = resolveScreen(matching: targetName) ?? resolveScreen(matching: "LG ULTRAWIDE") ?? screens[0]
        store.studioEditingDisplayName = primaryScreen.localizedName
        store.studioCanvasSize = primaryScreen.frame.size
        store.isStudioModeActive = true
        store.previewLockLayer = false

        // Hide live panels while editing so all connected screens become live 1:1 Studio Canvases simultaneously.
        hideAllLivePanels()

        // Create/update one StudioOverlayWindow per connected display so you can edit ALL screens at once
        // and drag widgets seamlessly across monitor boundaries!
        syncStudioOverlayWindows(screens: screens)

        bringAllStudioWindowsFront(focusScreenName: primaryScreen.localizedName)

        if store.config.clearScreenByDefaultInStudio {
            screenClearManager.clearScreen()
        }
    }

    func focusStudioDisplay(_ displayName: String) {
        guard let screen = resolveScreen(matching: displayName) else { return }
        store.studioEditingDisplayName = screen.localizedName
        store.studioCanvasSize = screen.frame.size
        studioWindows[screen.localizedName]?.makeKeyAndOrderFront(nil)
    }

    private func syncStudioOverlayWindows(screens: [NSScreen]) {
        let validNames = Set(screens.map(\.localizedName))
        for (name, win) in studioWindows where !validNames.contains(name) {
            win.orderOut(nil)
            studioWindows.removeValue(forKey: name)
        }

        for screen in screens {
            let name = screen.localizedName
            if let existing = studioWindows[name] {
                existing.setFrame(screen.frame, display: true)
            } else {
                let overlay = StudioOverlayWindow(
                    screen: screen,
                    store: store,
                    screenClearManager: screenClearManager,
                    dragCoordinator: studioDragCoordinator,
                    onFocusDisplay: { [weak self] nextScreenName in
                        self?.focusStudioDisplay(nextScreenName)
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
                    onBringStudioFront: { [weak self] in
                        guard let self else { return }
                        self.bringAllStudioWindowsFront(focusScreenName: self.store.studioEditingDisplayName)
                    },
                    onClose: { [weak self] in
                        self?.exitStudioMode()
                    }
                )
                studioWindows[name] = overlay
            }
        }
    }

    func bringAllStudioWindowsFront(focusScreenName: String? = nil) {
        guard store.isStudioModeActive else { return }
        for (name, win) in studioWindows {
            if name == focusScreenName {
                win.makeKeyAndOrderFront(nil)
            } else {
                win.orderFrontRegardless()
            }
        }
        if let cp = catalogPanel, store.isCatalogPanelVisible {
            cp.orderFrontRegardless()
        }
        if let ip = inspectorPanel, store.isInspectorPanelVisible {
            ip.orderFrontRegardless()
        }
        NSApp.activate(ignoringOtherApps: true)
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
        studioDragCoordinator.cancel()
        store.isStudioModeActive = false
        store.selectedWidgetID = nil
        store.isCatalogPanelVisible = false
        store.isInspectorPanelVisible = false

        catalogPanel?.orderOut(nil)
        catalogPanel = nil
        inspectorPanel?.orderOut(nil)
        inspectorPanel = nil

        for win in studioWindows.values {
            win.orderOut(nil)
        }
        studioWindows.removeAll()

        // Restore all hidden apps cleanly in exact back-to-front Z-order (leaving user's frontmost app active!)
        screenClearManager.restoreApps(keepStudioInFront: false, shouldRevertActivationPolicy: true)
        syncAllPanels()
    }

    private func rebuildStudioOverlaysIfActive() {
        guard store.isStudioModeActive else { return }
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }
        if resolveScreen(matching: store.studioEditingDisplayName) == nil {
            store.studioEditingDisplayName = screens[0].localizedName
            store.studioCanvasSize = screens[0].frame.size
        }
        syncStudioOverlayWindows(screens: screens)
        bringAllStudioWindowsFront(focusScreenName: store.studioEditingDisplayName)
    }

    // MARK: - Live Per-Widget Panel Sync

    func syncAllPanels() {
        guard isStarted else { return }

        let screens = NSScreen.screens
        let activeWidgets = store.config.activeProfile.widgets.sorted { $0.zIndex < $1.zIndex }
        let useLockLayer = lockMonitor.shouldShowLockLayer || store.previewLockLayer

        store.isActuallyScreenLocked = lockMonitor.isLocked
        store.setActiveLayer(isLockLayer: useLockLayer)

        let lgScreen = resolveScreen(matching: "LG ULTRAWIDE")
        let anyMatched = activeWidgets.contains { resolveScreen(matching: $0.displayName) != nil }
        store.isTargetDisplayConnected = (lgScreen != nil) || anyMatched
        if let lg = lgScreen {
            store.connectedDisplaySummary = "\(lg.localizedName) (\(Int(lg.frame.width))×\(Int(lg.frame.height)))"
        } else if let first = screens.first {
            store.connectedDisplaySummary = "\(first.localizedName)"
        } else {
            store.connectedDisplaySummary = "No displays"
        }

        if store.isStudioModeActive {
            hideAllLivePanels()
            store.activeLayerDescription = "Studio Customize Mode (\(screens.count) display\(screens.count == 1 ? "" : "s"))"
            return
        }

        // Single-Active-Layer Architecture:
        // NEVER mount hidden Lock panels while Unlocked (or Desktop panels while Locked)!
        // Tears down inactive layer panels completely so ZERO hidden NSVisualEffectViews or
        // TimelineViews burn WindowServer / GPU / CPU in the background.
        if useLockLayer {
            tearDownDesktopPanels()
        } else {
            tearDownLockPanels()
        }

        let desiredIDs = Set(activeWidgets.compactMap { w -> UUID? in
            let shouldShow = WidgetLayerPolicy.shouldMount(
                visibility: w.visibility,
                forLockLayer: useLockLayer,
                isLockLayerActive: useLockLayer,
                showOnDesktopWhenUnlocked: store.config.showOnDesktopWhenUnlocked
            )
            return (shouldShow && resolveScreen(matching: w.displayName) != nil) ? w.id : nil
        })

        if useLockLayer {
            for (id, panel) in lockPanels where !desiredIDs.contains(id) {
                panel.orderOut(nil)
                SkyLightOperator.shared.forgetWindow(panel)
                panel.contentView = nil
                panel.close()
                lockPanels.removeValue(forKey: id)
            }
        } else {
            for (id, panel) in desktopPanels where !desiredIDs.contains(id) {
                panel.orderOut(nil)
                panel.contentView = nil
                panel.close()
                desktopPanels.removeValue(forKey: id)
            }
        }

        var visibleLockCount = 0
        var visibleDesktopCount = 0

        for widget in activeWidgets where desiredIDs.contains(widget.id) {
            guard let screen = resolveScreen(matching: widget.displayName) else { continue }

            let halo: CGFloat = 12
            let frame = NSRect(
                x: round(screen.frame.minX + widget.x - halo),
                y: round(screen.frame.minY + widget.y - halo),
                width: round(widget.width + halo * 2),
                height: round(widget.height + halo * 2)
            )

            if useLockLayer {
                let lock = ensurePanel(for: widget, role: .lockScreenSkyLight400, initialFrame: frame)
                let needsLockPrivacyInput = (widget.kind == .privacyMode) && store.privacyModeManager.showLockScreenPasswordPrompt && !widget.clickThrough
                if lock.ignoresMouseEvents != widget.clickThrough { lock.ignoresMouseEvents = widget.clickThrough }
                lock.allowsDesktopKeyboardFocus = false
                lock.allowsLockScreenKeyboardFocus = needsLockPrivacyInput
                if !lock.frame.equalTo(frame) {
                    lock.setFrame(frame, display: true)
                }
                SkyLightOperator.shared.ensureDelegated(lock)
                if needsLockPrivacyInput {
                    lock.makeKeyAndOrderFront(nil)
                } else if !lock.isVisible {
                    lock.orderFrontRegardless()
                }
                visibleLockCount += 1
            } else {
                let desktop = ensurePanel(for: widget, role: .desktop, initialFrame: frame)
                if desktop.ignoresMouseEvents != widget.clickThrough { desktop.ignoresMouseEvents = widget.clickThrough }
                desktop.allowsDesktopKeyboardFocus = widget.kind.supportsDesktopKeyboardInput && !widget.clickThrough
                if !desktop.frame.equalTo(frame) {
                    desktop.setFrame(frame, display: true)
                }
                if !desktop.isVisible {
                    desktop.orderFrontRegardless()
                }
                visibleDesktopCount += 1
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

    private func tearDownDesktopPanels() {
        guard !desktopPanels.isEmpty else { return }
        for panel in desktopPanels.values {
            panel.orderOut(nil)
            panel.contentView = nil
            panel.close()
        }
        desktopPanels.removeAll()
    }

    private func tearDownLockPanels() {
        guard !lockPanels.isEmpty else { return }
        for panel in lockPanels.values {
            panel.orderOut(nil)
            SkyLightOperator.shared.forgetWindow(panel)
            panel.contentView = nil
            panel.close()
        }
        lockPanels.removeAll()
    }

    func hideAllLivePanels() {
        tearDownDesktopPanels()
        tearDownLockPanels()
        SkyLightOperator.shared.hideSpace()
    }

    func shutdown() {
        exitStudioMode()
        hideAllLivePanels()
        SkyLightOperator.shared.destroySpace()
    }
}
