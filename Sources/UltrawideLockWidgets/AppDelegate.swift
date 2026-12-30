import AppKit
import SwiftUI

public enum UltrawideStudioEntry {
    public static func run() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate {
    private var store: WidgetStore!
    private var lockMonitor: LockStateMonitor!
    private var windowManager: WindowManager!

    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var settingsWindow: NSWindow?
    private var setupAssistantWindow: SetupAssistantWindow?

    nonisolated override init() {
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let bundleID = Bundle.main.bundleIdentifier {
            let existing = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            if existing.count > 1 {
                NSLog("[AppDelegate] Another instance is already running; terminating duplicate.")
                NSApp.terminate(nil)
                return
            }
        }

        // Load custom Lock Widgets Studio app icon
        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let iconImg = NSImage(contentsOf: iconURL) {
            NSApp.applicationIconImage = iconImg
        } else if let logoURL = Bundle.main.url(forResource: "Logo", withExtension: "png"),
                  let logoImg = NSImage(contentsOf: logoURL) {
            NSApp.applicationIconImage = logoImg
        }

        // Menu-bar-first app (temporarily switches to .regular only while Control Center window is open!)
        NSApp.setActivationPolicy(.accessory)

        store = WidgetStore()
        lockMonitor = LockStateMonitor()
        windowManager = WindowManager(store: store, lockMonitor: lockMonitor)

        store.onLayoutOrVisibilityChanged = { [weak self] in
            self?.windowManager.syncAllPanels()
        }
        store.onEnterStudioMode = { [weak self] displayName in
            self?.popover?.performClose(nil)
            self?.settingsWindow?.orderOut(nil)
            NSApp.setActivationPolicy(.accessory)
            self?.windowManager.enterStudioMode(displayName: displayName)
        }
        store.onExitStudioMode = { [weak self] in
            self?.windowManager.exitStudioMode()
        }

        GlobalHotkeyManager.shared.onToggleStudioMode = { [weak self] in
            guard let self else { return }
            if self.store.isStudioModeActive {
                self.windowManager.exitStudioMode()
            } else {
                self.popover?.performClose(nil)
                self.windowManager.enterStudioMode()
            }
        }
        GlobalHotkeyManager.shared.onToggleLockPreview = { [weak self] in
            guard let self else { return }
            if self.store.isStudioModeActive {
                self.windowManager.exitStudioMode()
            }
            self.store.previewLockLayer.toggle()
        }
        GlobalHotkeyManager.shared.registerDefaults()

        setupMenuBar()
        store.autoUpdater.onAvailableUpdateChanged = { [weak self] release in
            self?.updateStatusItemBadge(availableRelease: release)
        }
        windowManager.start()
        store.start()

        let appVer = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "3.3.1"
        NSLog("[AppDelegate] Lock Widgets Studio v%@ started. SkyLight available=%d verifiedLevel=%d space=%d widgets=%d onboardingDone=%d",
              appVer,
              SkyLightOperator.shared.isAvailable ? 1 : 0,
              SkyLightOperator.shared.verifiedLevel,
              SkyLightOperator.shared.spaceID,
              store.config.activeProfile.widgets.count,
              store.config.hasCompletedOnboarding ? 1 : 0)

        // Brand-new installation (or unfinished onboarding) -> launch interactive Setup Assistant reliably on top!
        if !store.config.hasCompletedOnboarding {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                self?.openSetupAssistant(isFirstRun: true)
            }
            // Safety re-front after Gatekeeper / Finder launch handoff finishes
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) { [weak self] in
                guard let self, let win = self.setupAssistantWindow else { return }
                NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
                NSApp.activate(ignoringOtherApps: true)
                win.orderFrontRegardless()
                win.makeKeyAndOrderFront(nil)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        GlobalHotkeyManager.shared.unregister()
        store?.shutdown()
        windowManager?.shutdown()
    }

    private func setupMenuBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let img = NSImage(systemSymbolName: "rectangle.inset.bottomleft.filled", accessibilityDescription: "Lock Widgets Studio")
                ?? NSImage(systemSymbolName: "display", accessibilityDescription: "Lock Widgets Studio")
            img?.isTemplate = true
            button.image = img
            button.action = #selector(togglePopover(_:))
            button.target = self
            button.toolTip = "Lock Widgets Studio (⌥⌘E to Customize)"
        }
        statusItem = item

        let pop = NSPopover()
        pop.behavior = .transient
        pop.animates = true
        pop.delegate = self
        pop.contentViewController = NSHostingController(
            rootView: MenuBarPopoverView(
                store: store,
                caffeine: store.caffeineManager,
                updater: store.autoUpdater,
                onEnterStudio: { [weak self] in
                    guard let self else { return }
                    self.popover?.performClose(nil)
                    if self.store.isStudioModeActive {
                        self.windowManager.exitStudioMode()
                    } else {
                        self.windowManager.enterStudioMode()
                    }
                },
                onOpenSettings: { [weak self] in
                    self?.popover?.performClose(nil)
                    self?.openSettingsWindow()
                },
                onOpenSetupAssistant: { [weak self] in
                    self?.popover?.performClose(nil)
                    self?.openSetupAssistant(isFirstRun: false)
                },
                onQuit: {
                    NSApp.terminate(nil)
                }
            )
        )
        popover = pop
    }

    private func updateStatusItemBadge(availableRelease: GitHubReleaseInfo?) {
        guard let button = statusItem?.button else { return }
        if let rel = availableRelease {
            let img = NSImage(systemSymbolName: "arrow.down.circle.fill", accessibilityDescription: "Update Available")
            img?.isTemplate = true
            button.image = img
            button.toolTip = "Lock Widgets Studio — Update v\(rel.version.description) Available!"
        } else {
            let img = NSImage(systemSymbolName: "rectangle.inset.bottomleft.filled", accessibilityDescription: "Lock Widgets Studio")
                ?? NSImage(systemSymbolName: "display", accessibilityDescription: "Lock Widgets Studio")
            img?.isTemplate = true
            button.image = img
            button.toolTip = "Lock Widgets Studio (⌥⌘E to Customize)"
        }
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        guard let button = statusItem?.button, let popover else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func openSettingsWindow() {
        // Temporarily switch to .regular so the Left-Sidebar Control Center gets proper Cmd+Tab & menu focus
        NSApp.setActivationPolicy(.regular)

        if let existing = settingsWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 980, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = "Lock Widgets Studio"
        win.minSize = NSSize(width: 860, height: 580)
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.center()
        win.contentViewController = NSHostingController(
            rootView: SettingsView(
                store: store,
                spotifyWebAuth: store.spotifyWebAuth,
                ollamaProvider: store.ollamaProvider,
                refreshEngine: store.refreshEngine,
                webhookServer: store.webhookServer,
                autoUpdater: store.autoUpdater,
                onLaunchStudio: { [weak self] in
                    self?.settingsWindow?.orderOut(nil)
                    NSApp.setActivationPolicy(.accessory)
                    self?.windowManager.enterStudioMode()
                },
                onLaunchSetupAssistant: { [weak self] in
                    self?.settingsWindow?.orderOut(nil)
                    NSApp.setActivationPolicy(.accessory)
                    self?.openSetupAssistant(isFirstRun: false)
                }
            )
        )
        settingsWindow = win

        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func openSetupAssistant(isFirstRun: Bool) {
        if store.isStudioModeActive {
            windowManager.exitStudioMode()
        }
        popover?.performClose(nil)
        settingsWindow?.orderOut(nil)

        // Promote to .regular while Setup Assistant is open so macOS GUARANTEES it appears front-and-center
        // on first launch (even right after Gatekeeper / Finder double-click) with full keyboard focus!
        NSApp.setActivationPolicy(.regular)

        if let existing = setupAssistantWindow {
            NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
            NSApp.activate(ignoringOtherApps: true)
            existing.orderFrontRegardless()
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let panel = SetupAssistantWindow(
            store: store,
            screenClearManager: windowManager.screenClearManager,
            isFirstRun: isFirstRun,
            onFinishLive: { [weak self] in
                self?.closeSetupAssistant()
                self?.windowManager.syncAllPanels()
            },
            onFinishEnterStudio: { [weak self] in
                self?.closeSetupAssistant()
                self?.windowManager.syncAllPanels()
                self?.windowManager.enterStudioMode()
            },
            onCancel: { [weak self] in
                self?.closeSetupAssistant()
                self?.windowManager.syncAllPanels()
            }
        )
        setupAssistantWindow = panel
        NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
        NSApp.activate(ignoringOtherApps: true)
        panel.orderFrontRegardless()
        panel.makeKeyAndOrderFront(nil)
        NSLog("[AppDelegate] Opened Setup Assistant window (isFirstRun=%d, visible=%d)", isFirstRun ? 1 : 0, panel.isVisible ? 1 : 0)
    }

    private func closeSetupAssistant() {
        setupAssistantWindow?.orderOut(nil)
        setupAssistantWindow?.close()
        setupAssistantWindow = nil
        if settingsWindow?.isVisible != true {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    func windowWillClose(_ notification: Notification) {
        if (notification.object as? NSWindow) === settingsWindow {
            NSApp.setActivationPolicy(.accessory)
        }
    }
}
