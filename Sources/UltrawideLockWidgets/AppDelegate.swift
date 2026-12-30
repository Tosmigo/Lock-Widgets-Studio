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
        windowManager.start()
        store.start()

        let appVer = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "3.2.0"
        NSLog("[AppDelegate] Lock Widgets Studio v%@ started. SkyLight available=%d verifiedLevel=%d space=%d widgets=%d onboardingDone=%d",
              appVer,
              SkyLightOperator.shared.isAvailable ? 1 : 0,
              SkyLightOperator.shared.verifiedLevel,
              SkyLightOperator.shared.spaceID,
              store.config.activeProfile.widgets.count,
              store.config.hasCompletedOnboarding ? 1 : 0)

        // First-run (or temporary v3.2.0 untouched-legacy-default cleanup) -> launch interactive Setup Assistant!
        if !store.config.hasCompletedOnboarding {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.openSetupAssistant(isFirstRun: true)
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

        if let existing = setupAssistantWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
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
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func closeSetupAssistant() {
        setupAssistantWindow?.orderOut(nil)
        setupAssistantWindow?.close()
        setupAssistantWindow = nil
    }

    func windowWillClose(_ notification: Notification) {
        if (notification.object as? NSWindow) === settingsWindow {
            NSApp.setActivationPolicy(.accessory)
        }
    }
}
