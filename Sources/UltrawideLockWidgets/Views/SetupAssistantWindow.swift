import AppKit
import SwiftUI

/// Sleek, draggable floating Setup Assistant window (`NSWindow`, NOT a fragile `isFloatingPanel` NSPanel!)
/// that stays reliably visible on first launch even when launched from Finder/Gatekeeper, floating above
/// your live desktop widgets so you watch your screen update in real time.
final class SetupAssistantWindow: NSWindow, NSWindowDelegate {
    var onCancelRequested: (() -> Void)?

    init(
        store: WidgetStore,
        screenClearManager: ScreenClearManager,
        isFirstRun: Bool,
        onFinishLive: @escaping () -> Void,
        onFinishEnterStudio: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.onCancelRequested = onCancel

        // Pick the screen under the mouse cursor first, then main, then first available screen
        let mouse = NSEvent.mouseLocation
        let targetScreen = NSScreen.screens.first(where: { $0.frame.contains(mouse) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let mainFrame = targetScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let w: CGFloat = min(720, max(620, mainFrame.width - 80))
        let h: CGFloat = min(610, max(500, mainFrame.height - 80))
        let rect = NSRect(
            x: round(mainFrame.midX - w / 2),
            y: round(mainFrame.midY - h / 2),
            width: w,
            height: h
        )

        super.init(
            contentRect: rect,
            styleMask: [.titled, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        self.title = "Lock Widgets Studio — Setup Assistant"
        self.titleVisibility = .hidden
        self.titlebarAppearsTransparent = true
        self.standardWindowButton(.closeButton)?.isHidden = true
        self.standardWindowButton(.miniaturizeButton)?.isHidden = true
        self.standardWindowButton(.zoomButton)?.isHidden = true
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.isMovableByWindowBackground = true
        self.hidesOnDeactivate = false
        self.isReleasedWhenClosed = false
        self.minSize = NSSize(width: 620, height: 500)
        self.appearance = NSAppearance(named: .darkAqua)
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.delegate = self

        let root = SetupAssistantView(
            store: store,
            screenClearManager: screenClearManager,
            spotifyWebAuth: store.spotifyWebAuth,
            ollamaProvider: store.ollamaProvider,
            isFirstRun: isFirstRun,
            onFinishLive: onFinishLive,
            onFinishEnterStudio: onFinishEnterStudio,
            onCancel: onCancel
        )
        let hosting = NSHostingView(rootView: root.environment(\.colorScheme, .dark))
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        self.contentView = hosting
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        onCancelRequested?()
        return false
    }
}
