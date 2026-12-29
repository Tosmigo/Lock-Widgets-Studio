import AppKit
import SwiftUI

/// Full-display transparent floating window hosting the Live 1:1 On-Screen Studio Customize Canvas.
/// Works hand-in-hand with independent movable `StudioFloatingPanel`s for Add Widgets & Inspector.
final class StudioOverlayWindow: NSWindow {
    private let onCloseCallback: () -> Void

    init(
        screen: NSScreen,
        store: WidgetStore,
        screenClearManager: ScreenClearManager,
        onSwitchDisplay: @escaping (String) -> Void,
        onToggleCatalog: @escaping () -> Void,
        onToggleInspector: @escaping () -> Void,
        onShowInspectorForSelection: @escaping () -> Void,
        onDraggingStateChanged: @escaping (Bool) -> Void,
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
            store: store,
            screenClearManager: screenClearManager,
            onSwitchDisplay: onSwitchDisplay,
            onToggleCatalog: onToggleCatalog,
            onToggleInspector: onToggleInspector,
            onShowInspectorForSelection: onShowInspectorForSelection,
            onDraggingStateChanged: onDraggingStateChanged,
            onDone: onClose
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
