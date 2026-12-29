import AppKit
import SwiftUI

/// Live 1:1 On-Screen Studio Customize Canvas:
/// - Zero fixed drawers obstructing widgets! Both **Add Widgets** and **Per-Box Inspector**
///   live in independent movable `StudioFloatingPanel` windows draggable onto any monitor.
/// - Auto-dims floating panels (`alpha = 0.18`, click-through) while dragging/resizing any box underneath.
/// - Uses named canvas coordinate space + local transient `@State` rects for silky 60 FPS drag/resize.
struct StudioCanvasView: View {
    @ObservedObject var store: WidgetStore
    @ObservedObject var screenClearManager: ScreenClearManager
    let onSwitchDisplay: (String) -> Void
    let onToggleCatalog: () -> Void
    let onToggleInspector: () -> Void
    let onShowInspectorForSelection: () -> Void
    let onDraggingStateChanged: (Bool) -> Void
    let onDone: () -> Void

    @State private var showGridLines: Bool = false
    @State private var activeGuideX: CGFloat? = nil
    @State private var activeGuideY: CGFloat? = nil

    // Transient drag/resize geometry kept strictly local until .onEnded
    @State private var activeGestureID: UUID? = nil
    @State private var gestureStartRect: CGRect? = nil
    @State private var liveOverrideRect: CGRect? = nil

    private var displayWidgets: [WidgetInstance] {
        store.config.activeProfile.widgets
            .filter {
                $0.displayName.localizedCaseInsensitiveContains(store.studioEditingDisplayName) ||
                store.studioEditingDisplayName.localizedCaseInsensitiveContains($0.displayName)
            }
            .sorted { $0.zIndex < $1.zIndex }
    }

    private func effectiveRect(for widget: WidgetInstance) -> CGRect {
        if activeGestureID == widget.id, let override = liveOverrideRect {
            return override
        }
        return CGRect(x: widget.x, y: widget.y, width: widget.width, height: widget.height)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                // Clickable transparent backdrop
                (screenClearManager.isScreenCleared ? Color.black.opacity(0.01) : Color.black.opacity(0.16))
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        store.selectedWidgetID = nil
                    }

                // Optional subtle snap-grid overlay
                if showGridLines && store.config.snapToGrid {
                    gridOverlay(size: geo.size, step: CGFloat(max(8, store.config.gridSize)))
                        .allowsHitTesting(false)
                }

                // Magnetic alignment guide lines
                if let gx = activeGuideX {
                    Path { p in
                        p.move(to: CGPoint(x: gx, y: 0))
                        p.addLine(to: CGPoint(x: gx, y: geo.size.height))
                    }
                    .stroke(Color.cyan.opacity(0.85), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                    .allowsHitTesting(false)
                }
                if let gy = activeGuideY {
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: gy))
                        p.addLine(to: CGPoint(x: geo.size.width, y: gy))
                    }
                    .stroke(Color.cyan.opacity(0.85), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                    .allowsHitTesting(false)
                }

                // Interactive Widget Boxes at exact 1:1 coordinates
                ForEach(displayWidgets) { widget in
                    editableWidgetBox(widget: widget, canvasSize: geo.size)
                }

                // Floating Top Studio Toolbar
                HStack {
                    Spacer()
                    studioToolbar()
                    Spacer()
                }
                .padding(.top, 18)
            }
            .coordinateSpace(name: "studioCanvas")
        }
        .environment(\.colorScheme, .dark)
    }

    // MARK: - Editable Widget Box (Canvas-Space Drag & 8-Point Resize)

    private func editableWidgetBox(widget: WidgetInstance, canvasSize: CGSize) -> some View {
        let rect = effectiveRect(for: widget)
        let isSelected = (store.selectedWidgetID == widget.id)
        let w = max(80, rect.width)
        let h = max(48, rect.height)
        let centerX = rect.origin.x + w / 2.0
        let centerY = canvasSize.height - rect.origin.y - h / 2.0
        let cornerR = CGFloat(ThemeEngine.resolvedStyle(for: widget, globalTheme: store.config.activeProfile.globalTheme).cornerRadius)

        return ZStack(alignment: .topLeading) {
            WidgetRenderer(store: store, widgetID: widget.id, isLockScreen: false, isStudioPreview: true, overrideSize: CGSize(width: w, height: h))
                .allowsHitTesting(false)

            RoundedRectangle(cornerRadius: cornerR, style: .continuous)
                .fill(Color.white.opacity(0.001))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerR, style: .continuous)
                        .strokeBorder(
                            isSelected ? Color.cyan : Color.white.opacity(0.28),
                            style: StrokeStyle(lineWidth: isSelected ? 2 : 1, dash: isSelected ? [] : [4, 4])
                        )
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    store.selectedWidgetID = widget.id
                    onShowInspectorForSelection()
                }
                .gesture(
                    DragGesture(minimumDistance: 2, coordinateSpace: .named("studioCanvas"))
                        .onChanged { value in
                            guard !widget.isLockedPosition else { return }
                            if activeGestureID != widget.id || gestureStartRect == nil {
                                activeGestureID = widget.id
                                store.selectedWidgetID = widget.id
                                gestureStartRect = CGRect(x: widget.x, y: widget.y, width: widget.width, height: widget.height)
                                onDraggingStateChanged(true)
                            }
                            guard let start = gestureStartRect else { return }

                            var nx = start.origin.x + value.translation.width
                            var ny = start.origin.y - value.translation.height

                            if store.config.snapToGrid {
                                let step = CGFloat(max(4, store.config.gridSize))
                                nx = (nx / step).rounded() * step
                                ny = (ny / step).rounded() * step
                            }

                            let snapped = applyMagneticGuides(
                                x: nx, y: ny, w: start.width, h: start.height,
                                widgetID: widget.id, canvasSize: canvasSize
                            )
                            let maxX = max(0, canvasSize.width - start.width)
                            let maxY = max(0, canvasSize.height - start.height)
                            nx = max(0, min(maxX, snapped.x))
                            ny = max(0, min(maxY, snapped.y))

                            liveOverrideRect = CGRect(x: round(nx), y: round(ny), width: start.width, height: start.height)
                        }
                        .onEnded { _ in
                            commitLiveRectIfNeeded(for: widget.id)
                            onDraggingStateChanged(false)
                        }
                )

            if isSelected {
                quickContextBar(widget: widget)
                    .offset(y: -36)

                Text("\(Int(round(w)))×\(Int(round(h)))  •  (\(Int(round(rect.origin.x))), \(Int(round(rect.origin.y))))")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.cyan)
                    .clipShape(Capsule())
                    .position(x: w / 2, y: h + 14)

                if !widget.isLockedPosition {
                    resizeHandle(widget: widget, corner: .topLeft, canvasSize: canvasSize).position(x: 0, y: 0)
                    resizeHandle(widget: widget, corner: .topRight, canvasSize: canvasSize).position(x: w, y: 0)
                    resizeHandle(widget: widget, corner: .bottomLeft, canvasSize: canvasSize).position(x: 0, y: h)
                    resizeHandle(widget: widget, corner: .bottomRight, canvasSize: canvasSize).position(x: w, y: h)
                    resizeHandle(widget: widget, corner: .right, canvasSize: canvasSize).position(x: w, y: h / 2)
                    resizeHandle(widget: widget, corner: .left, canvasSize: canvasSize).position(x: 0, y: h / 2)
                    resizeHandle(widget: widget, corner: .top, canvasSize: canvasSize).position(x: w / 2, y: 0)
                    resizeHandle(widget: widget, corner: .bottom, canvasSize: canvasSize).position(x: w / 2, y: h)
                }
            } else {
                HStack(spacing: 4) {
                    Text(widget.effectiveTitle)
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                    if widget.style.colorSource == .spotifySong || widget.style.colorSource == .spotifyAccentOnly {
                        Image(systemName: "music.note").font(.system(size: 8.5)).foregroundStyle(.green)
                    }
                    if widget.clickThrough {
                        Image(systemName: "cursorarrow.rays").font(.system(size: 8.5))
                    }
                    if widget.visibility != .both {
                        Image(systemName: widget.visibility == .lockScreenOnly ? "lock.fill" : "macwindow").font(.system(size: 8.5))
                    }
                }
                .foregroundStyle(.white.opacity(0.86))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.black.opacity(0.55))
                .clipShape(Capsule())
                .padding(6)
                .allowsHitTesting(false)
            }
        }
        .frame(width: w, height: h)
        .position(x: centerX, y: centerY)
    }

    private func commitLiveRectIfNeeded(for widgetID: UUID) {
        if activeGestureID == widgetID, let finalRect = liveOverrideRect {
            store.updateWidget(widgetID, recordUndo: true, relayout: false) {
                $0.x = Double(round(finalRect.origin.x))
                $0.y = Double(round(finalRect.origin.y))
                $0.width = Double(round(finalRect.width))
                $0.height = Double(round(finalRect.height))
            }
        }
        activeGestureID = nil
        gestureStartRect = nil
        liveOverrideRect = nil
        activeGuideX = nil
        activeGuideY = nil
    }

    private enum ResizeEdge {
        case topLeft, topRight, bottomLeft, bottomRight, top, bottom, left, right
    }

    private func resizeHandle(widget: WidgetInstance, corner: ResizeEdge, canvasSize: CGSize) -> some View {
        let isCorner = (corner == .topLeft || corner == .topRight || corner == .bottomLeft || corner == .bottomRight)
        return Circle()
            .fill(Color.white)
            .frame(width: isCorner ? 12 : 9, height: isCorner ? 12 : 9)
            .overlay(Circle().strokeBorder(Color.cyan, lineWidth: 2))
            .shadow(color: .black.opacity(0.45), radius: 2)
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .named("studioCanvas"))
                    .onChanged { value in
                        if activeGestureID != widget.id || gestureStartRect == nil {
                            activeGestureID = widget.id
                            gestureStartRect = CGRect(x: widget.x, y: widget.y, width: widget.width, height: widget.height)
                            onDraggingStateChanged(true)
                        }
                        guard let start = gestureStartRect else { return }
                        let minW = widget.kind.minimumSize.width
                        let minH = widget.kind.minimumSize.height
                        let dx = value.translation.width
                        let dy = value.translation.height

                        var nx = start.origin.x
                        var ny = start.origin.y
                        var nw = start.width
                        var nh = start.height

                        switch corner {
                        case .right:
                            nw = max(minW, start.width + dx)
                        case .left:
                            nw = max(minW, start.width - dx)
                            nx = (start.origin.x + start.width) - nw
                        case .top:
                            nh = max(minH, start.height - dy)
                        case .bottom:
                            nh = max(minH, start.height + dy)
                            ny = (start.origin.y + start.height) - nh
                        case .topRight:
                            nw = max(minW, start.width + dx)
                            nh = max(minH, start.height - dy)
                        case .bottomRight:
                            nw = max(minW, start.width + dx)
                            nh = max(minH, start.height + dy)
                            ny = (start.origin.y + start.height) - nh
                        case .topLeft:
                            nw = max(minW, start.width - dx)
                            nx = (start.origin.x + start.width) - nw
                            nh = max(minH, start.height - dy)
                        case .bottomLeft:
                            nw = max(minW, start.width - dx)
                            nx = (start.origin.x + start.width) - nw
                            nh = max(minH, start.height + dy)
                            ny = (start.origin.y + start.height) - nh
                        }

                        if store.config.snapToGrid {
                            let step = CGFloat(max(4, store.config.gridSize))
                            nw = max(minW, (nw / step).rounded() * step)
                            nh = max(minH, (nh / step).rounded() * step)
                        }

                        let maxX = max(0, canvasSize.width - minW)
                        let maxY = max(0, canvasSize.height - minH)
                        nx = max(0, min(maxX, nx))
                        ny = max(0, min(maxY, ny))
                        nw = max(minW, min(canvasSize.width - nx, nw))
                        nh = max(minH, min(canvasSize.height - ny, nh))

                        liveOverrideRect = CGRect(x: round(nx), y: round(ny), width: round(nw), height: round(nh))
                    }
                    .onEnded { _ in
                        commitLiveRectIfNeeded(for: widget.id)
                        onDraggingStateChanged(false)
                    }
            )
    }

    // MARK: - Quick Context Bar Above Selected Box

    private func quickContextBar(widget: WidgetInstance) -> some View {
        HStack(spacing: 5) {
            Text(widget.effectiveTitle)
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(.horizontal, 4)

            ctxBtn("music.note", active: widget.style.colorSource == .spotifySong, help: "Toggle Spotify Song Color for this Widget") {
                store.updateWidget(widget.id, recordUndo: true, relayout: false) {
                    $0.style.colorSource = ($0.style.colorSource == .spotifySong) ? .auto : .spotifySong
                }
            }
            ctxBtn(widget.clickThrough ? "cursorarrow.rays" : "hand.tap", active: widget.clickThrough, help: "Toggle Click-Through") {
                store.updateWidget(widget.id, recordUndo: true, relayout: false) { $0.clickThrough.toggle() }
            }
            ctxBtn(widget.isLockedPosition ? "lock.fill" : "lock.open", active: widget.isLockedPosition, help: "Lock Position") {
                store.updateWidget(widget.id, recordUndo: true, relayout: false) { $0.isLockedPosition.toggle() }
            }
            ctxBtn("slider.horizontal.3", active: store.isInspectorPanelVisible, help: "Toggle Movable Inspector") {
                onToggleInspector()
            }
            ctxBtn("plus.square.on.square", active: false, help: "Duplicate") {
                store.duplicateWidget(widget.id)
            }
            ctxBtn("trash", active: false, destructive: true, help: "Delete") {
                store.deleteWidget(widget.id)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Color.black.opacity(0.84))
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(Color.cyan.opacity(0.55), lineWidth: 1))
    }

    private func ctxBtn(_ sym: String, active: Bool, destructive: Bool = false, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: sym)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(destructive ? .red : (active ? .black : .white))
                .frame(width: 22, height: 22)
                .background(active ? Color.cyan : Color.white.opacity(0.12))
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    // MARK: - Floating Top Studio Toolbar

    private func studioToolbar() -> some View {
        HStack(spacing: 8) {
            Button {
                screenClearManager.setCleared(!screenClearManager.isScreenCleared)
            } label: {
                Label(screenClearManager.isScreenCleared ? "Restore Apps" : "Clear Screen", systemImage: screenClearManager.isScreenCleared ? "eye.fill" : "sparkles.rectangle.stack")
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .foregroundStyle(screenClearManager.isScreenCleared ? .black : .white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(screenClearManager.isScreenCleared ? Color.cyan : Color.white.opacity(0.14))
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Temporarily hide all other open apps to inspect widget placement on your wallpaper")

            Button(action: onToggleCatalog) {
                Label("Add Widget", systemImage: "plus")
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .foregroundStyle(store.isCatalogPanelVisible ? .black : .white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(store.isCatalogPanelVisible ? Color.cyan : Color.white.opacity(0.14))
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Open movable Add Widgets window (draggable to any monitor)")

            Button(action: onToggleInspector) {
                Label("Inspector", systemImage: "slider.horizontal.3")
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .foregroundStyle(store.isInspectorPanelVisible ? .black : .white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(store.isInspectorPanelVisible ? Color.cyan : Color.white.opacity(0.14))
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Open movable Inspector window (draggable to any monitor)")

            Divider().frame(height: 18)

            if NSScreen.screens.count > 1 {
                Menu {
                    ForEach(NSScreen.screens, id: \.localizedName) { scr in
                        Button("\(scr.localizedName) (\(Int(scr.frame.width))×\(Int(scr.frame.height)))") {
                            onSwitchDisplay(scr.localizedName)
                        }
                    }
                } label: {
                    Label(store.studioEditingDisplayName, systemImage: "display")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            Menu {
                ForEach(store.config.profiles) { prof in
                    Button {
                        store.switchProfile(prof.id)
                    } label: {
                        Text(prof.id == store.config.activeProfileID ? "✓ \(prof.name)" : prof.name)
                    }
                }
                Divider()
                Button("New Profile (Copy Current)") {
                    store.createProfile(name: "Profile \(store.config.profiles.count + 1)", basedOnCurrent: true)
                }
                Button("Reset Current Layout to Default") {
                    store.resetActiveProfileToDefault()
                }
            } label: {
                Label(store.config.activeProfile.name, systemImage: "rectangle.stack")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Menu {
                ForEach(ThemePreset.allPresets) { preset in
                    Button(preset.name) {
                        store.applyGlobalThemePreset(preset)
                    }
                }
            } label: {
                Label("Theme", systemImage: "paintpalette")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Divider().frame(height: 18)

            Button {
                store.config.snapToGrid.toggle()
                showGridLines = store.config.snapToGrid
                store.saveConfig()
            } label: {
                Image(systemName: "grid")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(store.config.snapToGrid ? Color.cyan : .white.opacity(0.65))
                    .frame(width: 26, height: 26)
                    .background(Color.white.opacity(0.10))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Toggle Snap-to-Grid")

            Button {
                store.undo()
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(store.canUndo ? .white : .white.opacity(0.35))
                    .frame(width: 26, height: 26)
                    .background(Color.white.opacity(0.10))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!store.canUndo)
            .help("Undo")

            Button(action: onDone) {
                Text("Done")
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Color(red: 0.25, green: 0.88, blue: 0.52))
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(
            ZStack {
                FrostedBackdropView(material: .hudWindow, blendingMode: .behindWindow, alpha: 0.92)
                Color.black.opacity(0.45)
            }
        )
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.24), lineWidth: 1))
        .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
    }

    // MARK: - Magnetic Guides & Snap Grid Helpers

    private func applyMagneticGuides(
        x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat,
        widgetID: UUID, canvasSize: CGSize
    ) -> CGPoint {
        let threshold: CGFloat = 8
        var bestX = x
        var bestY = y
        var guideX: CGFloat? = nil
        var guideY: CGFloat? = nil

        var xTargets: [CGFloat] = [28, canvasSize.width - 28, canvasSize.width / 2]
        var yTargets: [CGFloat] = [28, canvasSize.height - 28, canvasSize.height / 2]

        for other in displayWidgets where other.id != widgetID {
            xTargets.append(contentsOf: [CGFloat(other.x), CGFloat(other.x + other.width), CGFloat(other.x + other.width / 2)])
            yTargets.append(contentsOf: [CGFloat(other.y), CGFloat(other.y + other.height), CGFloat(other.y + other.height / 2)])
        }

        for t in xTargets {
            if abs(x - t) <= threshold { bestX = t; guideX = t; break }
            if abs((x + w) - t) <= threshold { bestX = t - w; guideX = t; break }
            if abs((x + w / 2) - t) <= threshold { bestX = t - w / 2; guideX = t; break }
        }

        for t in yTargets {
            if abs(y - t) <= threshold { bestY = t; guideY = canvasSize.height - t; break }
            if abs((y + h) - t) <= threshold { bestY = t - h; guideY = canvasSize.height - t; break }
            if abs((y + h / 2) - t) <= threshold { bestY = t - h / 2; guideY = canvasSize.height - t; break }
        }

        activeGuideX = guideX
        activeGuideY = guideY
        return CGPoint(x: bestX, y: bestY)
    }

    private func gridOverlay(size: CGSize, step: CGFloat) -> some View {
        Canvas { ctx, sz in
            var path = Path()
            let s = max(12, step * 2)
            var x: CGFloat = s
            while x < sz.width {
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: sz.height))
                x += s
            }
            var y: CGFloat = s
            while y < sz.height {
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: sz.width, y: y))
                y += s
            }
            ctx.stroke(path, with: .color(.white.opacity(0.08)), lineWidth: 1)
        }
        .frame(width: size.width, height: size.height)
    }
}
