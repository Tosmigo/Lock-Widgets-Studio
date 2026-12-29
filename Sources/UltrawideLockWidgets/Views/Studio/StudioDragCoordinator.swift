import AppKit
import Combine
import CoreGraphics
import Foundation

/// Pure value description of a connected display in AppKit global screen coordinates (bottom-left origin).
public struct StudioScreenDescriptor: Equatable {
    public let name: String
    public let frame: CGRect

    public init(name: String, frame: CGRect) {
        self.name = name
        self.frame = frame
    }
}

/// Pure, unit-testable multi-monitor drag geometry & snapping helpers.
public enum StudioDragMath {
    /// Returns the display whose frame contains `point`, or the nearest display if `point` lies on a dead corner.
    public static func screenContaining(point: CGPoint, screens: [StudioScreenDescriptor]) -> StudioScreenDescriptor? {
        if let direct = screens.first(where: { $0.frame.contains(point) }) {
            return direct
        }
        return screens.min { lhs, rhs in
            squaredDistance(from: point, to: lhs.frame) < squaredDistance(from: point, to: rhs.frame)
        }
    }

    public static func globalToLocal(globalRect: CGRect, screenFrame: CGRect) -> CGRect {
        CGRect(
            x: globalRect.origin.x - screenFrame.minX,
            y: globalRect.origin.y - screenFrame.minY,
            width: globalRect.width,
            height: globalRect.height
        )
    }

    public static func localToGlobal(localRect: CGRect, screenFrame: CGRect) -> CGRect {
        CGRect(
            x: screenFrame.minX + localRect.origin.x,
            y: screenFrame.minY + localRect.origin.y,
            width: localRect.width,
            height: localRect.height
        )
    }

    public static func clampLocalRect(_ rect: CGRect, inside screenSize: CGSize) -> CGRect {
        let maxX = max(0, screenSize.width - rect.width)
        let maxY = max(0, screenSize.height - rect.height)
        return CGRect(
            x: round(max(0, min(maxX, rect.origin.x))),
            y: round(max(0, min(maxY, rect.origin.y))),
            width: round(rect.width),
            height: round(rect.height)
        )
    }

    /// Resolves target screen + clamped local rect when dropping a widget at `globalRect` with pointer at `mouseGlobal`.
    public static func resolveDrop(
        globalRect: CGRect,
        mouseGlobal: CGPoint,
        screens: [StudioScreenDescriptor]
    ) -> (screen: StudioScreenDescriptor, localRect: CGRect)? {
        let center = CGPoint(x: globalRect.midX, y: globalRect.midY)
        guard let target = screenContaining(point: mouseGlobal, screens: screens)
            ?? screenContaining(point: center, screens: screens)
        else { return nil }

        let rawLocal = globalToLocal(globalRect: globalRect, screenFrame: target.frame)
        let clamped = clampLocalRect(rawLocal, inside: target.frame.size)
        return (target, clamped)
    }

    private static func squaredDistance(from p: CGPoint, to r: CGRect) -> CGFloat {
        let cx = max(r.minX, min(p.x, r.maxX))
        let cy = max(r.minY, min(p.y, r.maxY))
        let dx = p.x - cx
        let dy = p.y - cy
        return dx * dx + dy * dy
    }
}

/// Shared coordinator across ALL simultaneous `StudioOverlayWindow` instances so dragging a widget
/// moves it seamlessly across monitor bezels in real time at 60 FPS!
@MainActor
final class StudioDragCoordinator: ObservableObject {
    @Published var activeWidgetID: UUID? = nil
    @Published var liveGlobalRect: CGRect? = nil
    @Published var hoveredScreenName: String? = nil
    @Published var activeGuideScreenName: String? = nil
    @Published var activeGuideLocalX: CGFloat? = nil
    @Published var activeGuideLocalY: CGFloat? = nil

    private var grabOffset: CGPoint = .zero
    private var draggedSize: CGSize = .zero

    func beginDrag(widget: WidgetInstance, sourceScreenFrame: CGRect, mouseGlobal: CGPoint) {
        let startGlobal = StudioDragMath.localToGlobal(
            localRect: CGRect(x: widget.x, y: widget.y, width: widget.width, height: widget.height),
            screenFrame: sourceScreenFrame
        )
        activeWidgetID = widget.id
        draggedSize = startGlobal.size
        grabOffset = CGPoint(x: mouseGlobal.x - startGlobal.origin.x, y: mouseGlobal.y - startGlobal.origin.y)
        liveGlobalRect = startGlobal
        hoveredScreenName = widget.displayName
    }

    func updateDrag(
        mouseGlobal: CGPoint,
        widgetID: UUID,
        allWidgets: [WidgetInstance],
        screens: [StudioScreenDescriptor],
        snapToGrid: Bool,
        gridSize: Double
    ) {
        guard activeWidgetID == widgetID else { return }

        let rawGlobalOrigin = CGPoint(x: mouseGlobal.x - grabOffset.x, y: mouseGlobal.y - grabOffset.y)
        let rawGlobalRect = CGRect(origin: rawGlobalOrigin, size: draggedSize)

        guard let target = StudioDragMath.screenContaining(point: mouseGlobal, screens: screens) else {
            liveGlobalRect = rawGlobalRect
            return
        }

        hoveredScreenName = target.name

        var localX = rawGlobalOrigin.x - target.frame.minX
        var localY = rawGlobalOrigin.y - target.frame.minY

        if snapToGrid {
            let step = CGFloat(max(4, gridSize))
            localX = (localX / step).rounded() * step
            localY = (localY / step).rounded() * step
        }

        // Apply magnetic alignment guides relative to other widgets on the hovered target screen!
        let threshold: CGFloat = 8
        var bestX = localX
        var bestY = localY
        var guideX: CGFloat? = nil
        var guideY: CGFloat? = nil

        var xTargets: [CGFloat] = [28, target.frame.width - 28, target.frame.width / 2]
        var yTargets: [CGFloat] = [28, target.frame.height - 28, target.frame.height / 2]

        for other in allWidgets where other.id != widgetID {
            let sameScreen = other.displayName.localizedCaseInsensitiveContains(target.name)
                || target.name.localizedCaseInsensitiveContains(other.displayName)
            guard sameScreen else { continue }
            xTargets.append(contentsOf: [CGFloat(other.x), CGFloat(other.x + other.width), CGFloat(other.x + other.width / 2)])
            yTargets.append(contentsOf: [CGFloat(other.y), CGFloat(other.y + other.height), CGFloat(other.y + other.height / 2)])
        }

        let w = draggedSize.width
        let h = draggedSize.height

        for t in xTargets {
            if abs(localX - t) <= threshold { bestX = t; guideX = t; break }
            if abs((localX + w) - t) <= threshold { bestX = t - w; guideX = t; break }
            if abs((localX + w / 2) - t) <= threshold { bestX = t - w / 2; guideX = t; break }
        }
        for t in yTargets {
            if abs(localY - t) <= threshold { bestY = t; guideY = target.frame.height - t; break }
            if abs((localY + h) - t) <= threshold { bestY = t - h; guideY = target.frame.height - t; break }
            if abs((localY + h / 2) - t) <= threshold { bestY = t - h / 2; guideY = target.frame.height - t; break }
        }

        activeGuideScreenName = target.name
        activeGuideLocalX = guideX
        activeGuideLocalY = guideY

        liveGlobalRect = CGRect(
            x: round(target.frame.minX + bestX),
            y: round(target.frame.minY + bestY),
            width: draggedSize.width,
            height: draggedSize.height
        )
    }

    func finishDrag(mouseGlobal: CGPoint, screens: [StudioScreenDescriptor]) -> (screen: StudioScreenDescriptor, localRect: CGRect)? {
        defer { cancel() }
        guard let finalGlobal = liveGlobalRect else { return nil }
        return StudioDragMath.resolveDrop(globalRect: finalGlobal, mouseGlobal: mouseGlobal, screens: screens)
    }

    func cancel() {
        activeWidgetID = nil
        liveGlobalRect = nil
        hoveredScreenName = nil
        activeGuideScreenName = nil
        activeGuideLocalX = nil
        activeGuideLocalY = nil
    }
}
