import AppKit
import SwiftUI

/// Per-display transparent floating window hosting the Live 1:1 Studio Customize Canvas.
/// One `StudioOverlayWindow` runs simultaneously on EVERY connected monitor so you can edit
/// all displays at once and drag widgets directly across monitor edges!
final class StudioOverlayWindow: NSWindow {
    private let onCloseCallback: () -> Void

    init(
        screen: NSScreen,
        store: WidgetStore,
        screenClearManager: ScreenClearManager,
        dragCoordinator: StudioDragCoordinator,
        onFocusDisplay: @escaping (String) -> Void,
        onToggleCatalog: @escaping () -> Void,
        onToggleInspector: @escaping () -> Void,
        onShowInspectorForSelection: @escaping () -> Void,
        onDraggingStateChanged: @escaping (Bool) -> Void,
        onBringStudioFront: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.onCloseCallback = onClose
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        appearance = NSAppearance(named: .darkAqua)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let rootView = StudioCanvasView(
            screenName: screen.localizedName,
            screenFrame: screen.frame,
            store: store,
            screenClearManager: screenClearManager,
            dragCoordinator: dragCoordinator,
            onFocusDisplay: onFocusDisplay,
            onToggleCatalog: onToggleCatalog,
            onToggleInspector: onToggleInspector,
            onShowInspectorForSelection: onShowInspectorForSelection,
            onDraggingStateChanged: onDraggingStateChanged,
            onBringStudioFront: onBringStudioFront,
            onClose: onClose
        )
        let hosting = NSHostingView(rootView: rootView)
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        contentView = hosting
        setFrame(screen.frame, display: true)
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        onCloseCallback()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onCloseCallback()
            return
        }
        super.keyDown(with: event)
    }
}
