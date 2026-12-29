import SwiftUI

/// Movable, resizable "+ Add Widgets" catalog hosted inside `StudioFloatingPanel`.
/// Drag its top bar anywhere — including onto your MacBook display — so the target screen stays 100% clear.
struct WidgetCatalogView: View {
    @ObservedObject var store: WidgetStore
    let onAdded: (_ keepOpen: Bool) -> Void
    let onClose: () -> Void

    @State private var query: String = ""
    @State private var selectedCategory: WidgetCategory? = nil
    @State private var keepOpenAfterAdd: Bool = true

    private var filteredKinds: [WidgetKind] {
        WidgetKind.allCases.filter { kind in
            if let cat = selectedCategory, kind.category != cat { return false }
            let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if q.isEmpty { return true }
            return kind.displayName.lowercased().contains(q)
                || kind.subtitle.lowercased().contains(q)
                || kind.category.rawValue.lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Drag Handle & Header
            HStack(spacing: 8) {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white.opacity(0.45))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Add Widgets")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text("Drag window to any monitor • \(filteredKinds.count) widgets")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                }
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(.white.opacity(0.65))
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 10)

            TextField("Search (Spotify, Bambu, Hue, F1, Minecraft, MQTT…)", text: $query)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11.5))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    categoryChip(label: "All (\(WidgetKind.allCases.count))", active: selectedCategory == nil) {
                        selectedCategory = nil
                    }
                    ForEach(WidgetCategory.allCases) { cat in
                        categoryChip(label: cat.rawValue, active: selectedCategory == cat) {
                            selectedCategory = cat
                        }
                    }
                }
            }

            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(spacing: 7) {
                    ForEach(filteredKinds) { kind in
                        Button {
                            store.addWidget(
                                kind: kind,
                                onDisplay: store.studioEditingDisplayName,
                                screenSize: store.studioCanvasSize
                            )
                            onAdded(keepOpenAfterAdd)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: kind.sfSymbol)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(.cyan)
                                    .frame(width: 30, height: 30)
                                    .background(Color.cyan.opacity(0.14))
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(kind.displayName)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    Text(kind.subtitle)
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.62))
                                        .lineLimit(2)
                                }
                                Spacer(minLength: 4)
                                Image(systemName: "plus.circle.fill")
                                    .font(.system(size: 15))
                                    .foregroundStyle(.cyan)
                            }
                            .padding(8)
                            .background(Color.white.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.trailing, 4)
            }

            HStack {
                Toggle("Keep open", isOn: $keepOpenAfterAdd)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.75))
                    .controlSize(.small)
                Spacer()
                if NSScreen.screens.count > 1 {
                    Menu {
                        ForEach(NSScreen.screens, id: \.localizedName) { scr in
                            Button("\(scr.localizedName) (\(Int(scr.frame.width))×\(Int(scr.frame.height)))") {
                                store.studioEditingDisplayName = scr.localizedName
                                store.studioCanvasSize = scr.frame.size
                            }
                        }
                    } label: {
                        Label(store.studioEditingDisplayName, systemImage: "display")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.cyan)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                } else {
                    Text("Target: \(store.studioEditingDisplayName)")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
        .padding(.top, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            ZStack {
                FrostedBackdropView(material: .hudWindow, blendingMode: .behindWindow, alpha: 0.94)
                Color.black.opacity(0.54)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
    }

    private func categoryChip(label: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundStyle(active ? .black : .white.opacity(0.84))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(active ? Color.cyan : Color.white.opacity(0.12))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
