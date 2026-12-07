import AppKit
import SwiftUI

struct TileDrop: ViewModifier {
    enum Target: Equatable {
        case leading, trailing, group
    }

    let enabled: Bool
    let session: LauncherDrag
    let slot: Slot
    let width: CGFloat
    let iconSize: CGFloat
    let allowsGrouping: Bool
    let animation: Animation?
    let commit: (Slot, CGFloat, Bool) -> Bool
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var target: Target?
    @State private var id = UUID()

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content
                .onDrop(of: [LauncherDrag.type], delegate: LauncherDrop(
                    session: session, accepts: { $0 != slot }, update: update, exit: { session.clearHighlight(id) }
                ) { source, point in
                    commit(source, fraction(at: point), target(for: source, at: point) == .group)
                })
                .overlay(alignment: .top) { indicator.allowsHitTesting(false) }
                .animation(animation, value: target)
                .onDisappear { session.clearHighlight(id) }
        } else {
            content
        }
    }

    @ViewBuilder
    private var indicator: some View {
        switch target {
        case .leading, .trailing:
            Capsule().fill(.white.opacity(0.85))
                .frame(width: 3, height: iconSize)
                .frame(maxWidth: .infinity, alignment: target == .leading ? .leading : .trailing)
                .padding(.horizontal, 2)
                .transition(.opacity)
        case .group:
            let shape = RoundedRectangle(cornerRadius: iconSize * 0.27, style: .continuous)
            shape.fill(.thinMaterial)
                .opacity(0.4)
                .overlay { shape.strokeBorder(.white.opacity(0.78), lineWidth: 1.5) }
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(5)
                        .background(.black.opacity(0.72), in: Capsule())
                }
                .frame(width: iconSize + 12, height: iconSize + 12)
                .offset(y: -4)
                .transition(.scale(scale: 0.86).combined(with: .opacity))
        case nil:
            EmptyView()
        }
    }

    private func fraction(at point: CGPoint) -> CGFloat { point.x / max(1, width) }

    private func target(for source: Slot, at point: CGPoint) -> Target {
        let fraction = fraction(at: point)
        let centerWidth = min(iconSize * 0.39, width * 0.27)
        if allowsGrouping, source.applicationID != nil,
           abs(point.x - width / 2) <= centerWidth, (0...iconSize + 8).contains(point.y) {
            return .group
        }
        let before = layoutDirection == .rightToLeft ? fraction >= 0.5 : fraction < 0.5
        return before ? .leading : .trailing
    }

    private func update(_ source: Slot, _ point: CGPoint) {
        session.showHighlight(id, clear: clear)
        let next = target(for: source, at: point)
        if target != next { target = next }
    }

    private func clear() { target = nil }

}

struct DropCell: View {
    let width: CGFloat
    let height: CGFloat
    let session: LauncherDrag
    let drop: (Slot) -> Bool
    @State private var hovered = false
    @State private var id = UUID()

    var body: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(hovered ? .white.opacity(0.55) : .clear, style: StrokeStyle(lineWidth: 1.5, dash: [4, 5]))
            .background(.white.opacity(hovered ? 0.08 : 0.001), in: RoundedRectangle(cornerRadius: 18))
            .frame(width: width, height: height)
            .contentShape(Rectangle())
            .onDrop(of: [LauncherDrag.type], delegate: LauncherDrop(session: session, update: { _, _ in
                session.showHighlight(id) { hovered = false }
                if !hovered { hovered = true }
            }, exit: { session.clearHighlight(id) }) { slot, _ in drop(slot) })
            .onDisappear { session.clearHighlight(id) }
            .accessibilityHidden(true)
    }
}

struct TileButton<Icon: View>: View {
    let name: String
    let showLabel: Bool
    let labelSize: CGFloat
    let selected: Bool
    let focused: Bool
    let iconSize: CGFloat
    let hitWidth: CGFloat
    let running: Bool
    let motion: LauncherMotion
    var drag: (() -> Void)?
    var finishDrag: (() -> Void)?
    var dragImage: (() -> NSImage?)?
    let action: () -> Void
    @ViewBuilder let icon: () -> Icon
    @State private var hovered = false
    @State private var pressed = false
    @State private var lifted = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                icon()
                    .frame(width: iconSize, height: iconSize)
                    .scaleEffect(motion.isEnabled ? (lifted ? 1.06 : pressed ? 0.95 : hovered ? 1.02 : 1) : 1)
                    .animation(motion.animation(.press), value: pressed)
                    .animation(motion.animation(.press), value: lifted)
                    .animation(motion.animation(.hover), value: hovered)
                    .shadow(color: .black.opacity(0.21), radius: 4, y: 2)
                    .overlay(alignment: .topTrailing) {
                        if selected {
                            Image(systemName: "checkmark.circle.fill")
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, Color(red: 0.16, green: 0.41, blue: 0.91))
                                .font(.system(size: 15, weight: .semibold))
                                .padding(1)
                                .accessibilityHidden(true)
                        }
                    }
                if showLabel {
                    Text(name).font(.system(size: labelSize, weight: .medium))
                        .lineLimit(1).truncationMode(.tail)
                        .shadow(color: .black.opacity(0.84), radius: 2, y: 1)
                }
            }
            .padding(.horizontal, 5).padding(.top, 1).padding(.bottom, 3)
            .frame(width: hitWidth)
            .foregroundStyle(.white)
            .contentShape(Rectangle())
            .background {
                RoundedRectangle(cornerRadius: 17)
                    .fill(selected ? Color.blue.opacity(0.30) : .white.opacity(focused ? 0.14 : 0.08))
                    .opacity(lifted || hovered || focused || selected ? 1 : 0)
                    .animation(motion.animation(.hover), value: hovered)
                    .overlay {
                        if focused || selected {
                            RoundedRectangle(cornerRadius: 17)
                                .strokeBorder(.white.opacity(focused ? 0.76 : 0.29), lineWidth: focused ? 1.5 : 1)
                        }
                    }
                    .padding(.horizontal, 5)
            }
        }
        .buttonStyle(LauncherTilePress(animation: motion.animation(.press)))
        .onHover { hovered = $0 }
        .overlay {
            if let drag, let finishDrag {
                TileMouseDrag(name: name, iconSize: iconSize, click: action, press: { pressed = $0 }, lift: { lifted = $0 },
                              start: drag, finish: finishDrag, dragImage: dragImage ?? { nil })
                    .accessibilityHidden(true)
            }
        }
        .help(name)
        .accessibilityLabel(Text(name))
        .accessibilityValue(running ? Text("Running") : Text(""))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct LauncherTilePress: ButtonStyle {
    let animation: Animation?

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(animation != nil && configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.79 : 1)
            .animation(animation, value: configuration.isPressed)
    }
}

struct ApplicationIcon: View, Equatable {
    let icons: AppIcons
    let app: InstalledApp
    let size: CGFloat
    let generation: Int
    @State private var loaded: (revision: IconRevision, image: NSImage)?

    init(model: LauncherModel, app: InstalledApp, size: CGFloat) {
        self.init(icons: model.icons, app: app, size: size, generation: model.iconGeneration)
    }

    init(icons: AppIcons, app: InstalledApp, size: CGFloat, generation: Int) {
        self.icons = icons
        self.app = app
        self.size = size
        self.generation = generation
    }

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.icons === rhs.icons && lhs.app == rhs.app && lhs.size == rhs.size && lhs.generation == rhs.generation
    }

    var body: some View {
        let revision = IconRevision(app: app, generation: generation)
        let rendered = loaded?.revision == revision ? loaded?.image : icons.cachedImage(for: app)
        Group {
            if let rendered {
                Image(nsImage: rendered).resizable().interpolation(.high).scaledToFit()
            } else {
                Image(systemName: "app").resizable().scaledToFit().padding(size * 0.20)
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
        .frame(width: max(1, size), height: max(1, size))
        .accessibilityHidden(true)
        .task(id: rendered == nil ? revision : nil) {
            guard rendered == nil else { return }
            let image = await icons.image(for: app)
            if !Task.isCancelled { loaded = (revision, image) }
        }
    }

    private struct IconRevision: Equatable {
        let app: InstalledApp
        let generation: Int
    }
}

struct FolderIcon: View, Equatable {
    let icons: AppIcons
    let items: [InstalledApp]
    let generation: Int
    let size: CGFloat

    init(model: LauncherModel, folder: AppFolder, size: CGFloat) {
        icons = model.icons
        items = Array(model.members(folder).prefix(9))
        generation = model.iconGeneration
        self.size = size
    }

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.icons === rhs.icons && lhs.items == rhs.items && lhs.size == rhs.size && lhs.generation == rhs.generation
    }

    var body: some View {
        let miniature = size * 0.20
        RoundedRectangle(cornerRadius: size * 0.23)
            .fill(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.09)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay {
                RoundedRectangle(cornerRadius: size * 0.23)
                    .strokeBorder(.white.opacity(0.26), lineWidth: 1)
            }
            .overlay {
                if items.isEmpty {
                    Image(systemName: "folder").font(.system(size: size * 0.35, weight: .light))
                        .foregroundStyle(.white.opacity(0.65))
                } else {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(miniature), spacing: 2), count: 3),
                              spacing: 2) {
                        ForEach(items) { app in
                            ApplicationIcon(icons: icons, app: app, size: miniature, generation: generation).equatable()
                        }
                    }.frame(width: miniature * 3 + 4)
                }
            }
            .frame(width: size * 0.82, height: size * 0.82)
            .accessibilityHidden(true)
    }
}

struct GlassButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white.opacity(configuration.isPressed ? 0.68 : 0.90))
            .background(.white.opacity(configuration.isPressed ? 0.22 : 0.09), in: Circle())
            .overlay { Circle().strokeBorder(.white.opacity(0.12), lineWidth: 1) }
    }
}
