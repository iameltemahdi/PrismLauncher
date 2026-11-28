import AppKit
import SwiftUI

struct TileDragSource: ViewModifier {
    let enabled: Bool
    let start: () -> NSItemProvider

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled { content.onDrag(start) } else { content }
    }
}

struct TileDrop: ViewModifier {
    enum Target: Equatable {
        case leading, trailing, folderPending, folderReady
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
    @State private var dwell: Timer?
    @State private var id = UUID()

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content
                .onDrop(of: [LauncherDrag.type], delegate: LauncherDrop(
                    session: session, accepts: { $0 != slot }, update: update, exit: { session.clearHighlight(id) }
                ) { source, point in
                    commit(source, point.x / max(1, width), target == .folderReady && point.y <= iconSize + 12)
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
        case .folderPending, .folderReady:
            let ready = target == .folderReady
            let shape = RoundedRectangle(cornerRadius: iconSize * 0.27, style: .continuous)
            shape.fill(ready ? .white.opacity(0.22) : .white.opacity(0.07))
                .background {
                    if ready { shape.fill(.thinMaterial).opacity(0.38) }
                }
                .overlay { shape.strokeBorder(.white.opacity(ready ? 0.78 : 0.25), lineWidth: 1.5) }
                .overlay(alignment: .bottomTrailing) {
                    if ready {
                        Image(systemName: "folder.badge.plus")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(5)
                            .background(.black.opacity(0.72), in: Capsule())
                    }
                }
                .frame(width: iconSize + 12, height: iconSize + 12)
                .scaleEffect(ready ? 1 : 0.88)
                .offset(y: -4)
                .transition(.scale(scale: 0.94).combined(with: .opacity))
        case nil:
            EmptyView()
        }
    }

    private func update(_ source: Slot, _ point: CGPoint) {
        session.showHighlight(id, clear: clear)
        let fraction = point.x / max(1, width)
        let center = (0.28...0.72).contains(fraction) && point.y <= iconSize + 12
        let before = layoutDirection == .rightToLeft ? fraction >= 0.5 : fraction < 0.5
        var next: Target = before ? .leading : .trailing
        if allowsGrouping, center, source.applicationID != nil {
            switch slot {
            case .app: next = target == .folderReady ? .folderReady : .folderPending
            case .folder: next = .folderReady
            case .empty: break
            }
        }

        guard target != next else { return }
        dwell?.invalidate()
        target = next
        if next == .folderPending {
            let timer = Timer(timeInterval: 0.32, repeats: false) { _ in
                MainActor.assumeIsolated {
                    if session.source == source, target == .folderPending { target = .folderReady }
                }
            }
            dwell = timer
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    private func clear() {
        dwell?.invalidate()
        dwell = nil
        target = nil
    }
}

struct DropCell: View {
    let width: CGFloat
    let height: CGFloat
    let session: LauncherDrag
    let click: () -> Void
    let drop: (Slot) -> Bool
    @State private var hovered = false
    @State private var id = UUID()

    var body: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(hovered ? .white.opacity(0.55) : .clear, style: StrokeStyle(lineWidth: 1.5, dash: [4, 5]))
            .background(.white.opacity(hovered ? 0.08 : 0.001), in: RoundedRectangle(cornerRadius: 18))
            .frame(width: width, height: height)
            .contentShape(Rectangle())
            .onTapGesture(perform: click)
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
    let action: () -> Void
    @ViewBuilder let icon: () -> Icon
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                icon()
                    .frame(width: max(34, iconSize), height: max(34, iconSize))
                    .shadow(color: .black.opacity(0.21), radius: 4, y: 2)
                    .scaleEffect(hovered && motion.isEnabled ? 1.022 : 1)
                    .animation(motion.animation(.hover), value: hovered)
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
                if hovered || focused || selected {
                    RoundedRectangle(cornerRadius: 17)
                        .fill(selected ? Color.blue.opacity(0.30) : .white.opacity(focused ? 0.14 : 0.08))
                        .overlay {
                            if focused || selected {
                                RoundedRectangle(cornerRadius: 17)
                                    .strokeBorder(.white.opacity(focused ? 0.76 : 0.29), lineWidth: focused ? 1.5 : 1)
                            }
                        }
                        .padding(.horizontal, 5)
                }
            }
        }
        .buttonStyle(LauncherTilePress(animation: motion.animation(.press)))
        .onHover { hovered = $0 }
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
    @State private var image: NSImage?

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
        Group {
            if let rendered = image ?? icons.cachedImage(for: app) {
                Image(nsImage: rendered).resizable().interpolation(.high).scaledToFit()
            } else {
                Image(systemName: "app").resizable().scaledToFit().padding(size * 0.20)
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
        .frame(width: max(1, size), height: max(1, size))
        .accessibilityHidden(true)
        .task(id: IconRevision(app: app, generation: generation)) {
            let loaded = await icons.image(for: app)
            if !Task.isCancelled { image = loaded }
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
