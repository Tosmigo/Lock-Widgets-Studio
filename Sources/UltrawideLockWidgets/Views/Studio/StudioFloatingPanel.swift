import AppKit
import SwiftUI

/// True movable, resizable macOS floating utility panel used in Studio Customize Mode
/// for both the **Add Widgets** catalog and the **Per-Box Inspector**.
///
/// Key capabilities:
/// - Draggable freely across ANY connected monitor (including dragging from LG ULTRAWIDE onto the MacBook screen)
/// - Remembers its exact last frame across Studio sessions (`SavedWindowFrame`)
/// - Auto-dims to 20% opacity and becomes click-through while dragging/resizing a widget underneath
final class StudioFloatingPanel: NSPanel, NSWindowDelegate {
    var onFrameChanged: ((SavedWindowFrame) -> Void)?
    var onPanelClosed: (() -> Void)?

    private var isProgrammaticFrameUpdate = false

    init(
        title: String,
        initialFrame: NSRect,
        minSize: NSSize
    ) {
        super.init(
            contentRect: initialFrame,
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .utilityWindow],
            backing: .buffered,
            defer: false
        )

        self.title = title
        self.titleVisibility = .hidden
        self.titlebarAppearsTransparent = true
        self.isFloatingPanel = true
        self.becomesKeyOnlyIfNeeded = false
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.isMovableByWindowBackground = true
        self.hidesOnDeactivate = false
        self.isReleasedWhenClosed = false
        self.minSize = minSize
        self.appearance = NSAppearance(named: .darkAqua)
        // Sit one layer above the StudioOverlayWindow (.floating) so panels never hide behind the canvas.
        self.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.delegate = self
    }

    /// Never clamp frame back onto one display — allow smooth dragging across multi-monitor edges!
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    func setRootView<Content: View>(_ view: Content) {
        let hosting = NSHostingView(rootView: view.environment(\.colorScheme, .dark))
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        contentView = hosting
    }

    func restoreFrame(_ saved: SavedWindowFrame) {
        let rect = NSRect(x: saved.x, y: saved.y, width: max(minSize.width, saved.width), height: max(minSize.height, saved.height))
        // Ensure at least a portion of the saved frame intersects a currently connected screen
        let visibleOnSomeScreen = NSScreen.screens.contains { $0.frame.intersects(rect) }
        guard visibleOnSomeScreen else { return }
        isProgrammaticFrameUpdate = true
        setFrame(rect, display: true)
        isProgrammaticFrameUpdate = false
    }

    func setDragDimmed(_ dimmed: Bool) {
        ignoresMouseEvents = dimmed
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            animator().alphaValue = dimmed ? 0.18 : 1.0
        }
    }

    // MARK: - NSWindowDelegate

    func windowDidMove(_ notification: Notification) {
        persistFrameIfUserInitiated()
    }

    func windowDidResize(_ notification: Notification) {
        persistFrameIfUserInitiated()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        orderOut(nil)
        onPanelClosed?()
        return false
    }

    private func persistFrameIfUserInitiated() {
        guard !isProgrammaticFrameUpdate else { return }
        let f = frame
        onFrameChanged?(SavedWindowFrame(x: Double(f.origin.x), y: Double(f.origin.y), width: Double(f.size.width), height: Double(f.size.height)))
    }
}
