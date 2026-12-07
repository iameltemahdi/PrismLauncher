import AppKit
import SwiftUI

enum LauncherKey {
    case escape, open, search, selectAll, step(Int, Int, Bool), page(Int), type(String)
    case pageDrag(Double), pageSnap(Int), pageHorizontal(Int)
    #if DEBUG
    case revealFolder(UUID)
    #endif
}

struct LauncherView: View {
    @ObservedObject var model: LauncherModel
    @ObservedObject var surface: LauncherSurface
    let controller: AppController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection
    @FocusState private var searchFocused: Bool
    @State private var query = ""
    @State private var page = 0
    @State private var pagePosition = PagePosition()
    @State private var pageAnimationRevision = 0
    @State private var transitionPages: Set<Int>?
    @State private var focus: Slot?
    @State private var selection = AppSelection()
    @State private var openFolder: UUID?
    @State private var folderOrigin = UnitPoint.center
    @State private var dragSession = LauncherDrag()
    @State private var dragOriginPage: Int?

    private var searching: Bool { query.contains { !$0.isWhitespace } }
    private var prefs: Preferences { model.preferences }
    private var motion: LauncherMotion { LauncherMotion(preferences: prefs, reduceMotion: reduceMotion) }
    private var usesMotion: Bool { motion.isEnabled }
    private var folderMotion: Animation? { motion.animation(.folder) }
    private var pageMotion: Animation? { motion.animation(.page) }

    private var canPage: Bool { prefs.browsing == .paged && !searching && openFolder == nil }

    private var emptySpaceGesture: EmptySpaceGesture {
        EmptySpaceGesture(paged: canPage, controller: controller, click: handleEmptyClick)
    }

    private var emptySurface: some View {
        Color.clear
            .contentShape(Rectangle())
            .modifier(emptySpaceGesture)
            .accessibilityHidden(true)
    }

    var body: some View {
        GeometryReader { bounds in
            let compact = bounds.size.height < 650
            let headerHeight = (compact ? 70.0 : 96.0) + surface.topInset
            let bottomInset: CGFloat = compact ? 8 : 12
            let occupied = headerHeight + 30 + bottomInset
            let width = max(1, min(1_620, bounds.size.width * (bounds.size.width < 1_000 ? 0.92 : 0.81)))
            let height = max(1, bounds.size.height - occupied)
            let metrics = LauncherGridMetrics(width: width, height: height, preferences: prefs)
            let geometry = metrics.geometry
            let slots = searching ? model.search(query).map { Slot.app($0.id) } : model.slots
            let maxPage = geometry.pageCount(for: slots.count) - 1
            let activePage = min(page, maxPage)

            ZStack {
                LauncherBackground(preferences: prefs, wallpaper: surface.wallpaper)
                    .modifier(LauncherPresentationLayer(presentation: surface.presentation))
                emptySurface
                ZStack {
                    VStack(spacing: 0) {
                        searchBar.padding(.top, surface.topInset + (compact ? 9 : 16))
                            .frame(height: headerHeight, alignment: .top)
                        grid(slots: slots, metrics: metrics, activePage: activePage,
                             gridRegionWidth: width, viewportWidth: bounds.size.width)
                            .frame(width: bounds.size.width, height: height)
                            .animation(motion.animation(.search), value: searching)
                        footer(slots: slots, geometry: geometry, activePage: activePage, displayWidth: bounds.size.width)
                        Spacer(minLength: 0)
                    }
                    .accessibilityHidden(openFolder != nil)
                    if let id = openFolder, let folder = model.folder(id) {
                        folderBackdrop(folder)
                            .transition(usesMotion ? .opacity : .identity)
                            .zIndex(1)
                        folderOverlay(folder, geometry: geometry, bounds: bounds.size)
                            .transition(folderTransition(in: bounds.size))
                            .zIndex(2)
                    }
                }
                .modifier(LauncherPresentationLayer(presentation: surface.presentation, hiddenScale: usesMotion ? 0.955 : 1))
            }
            .onReceive(controller.navigation) { key in
                handle(key, slots: slots, geometry: geometry, activePage: activePage, viewportWidth: bounds.size.width)
            }
            .onReceive(controller.didPresent) {
                resetPresentation()
                searchFocused = false
            }
            .onChange(of: canPage ? bounds.size.width : nil, initial: true) {
                controller.configurePaging(width: canPage ? bounds.size.width : nil)
            }
            .onReceive(controller.didDismiss) { dragSession.end() }
            .onChange(of: slots.count) {
                if !searching, page > maxPage { resetPage(to: maxPage) }
                if let focus, !slots.contains(focus), openFolder == nil { self.focus = nil }
            }
            .onChange(of: geometry) {
                if !searching, page > maxPage { resetPage(to: maxPage) }
            }
            .onChange(of: prefs.browsing) { resetPage(to: 0); focus = nil }
            .onChange(of: prefs.sort) { focus = nil }
        }
        .preferredColorScheme(prefs.appearance == .system ? nil : prefs.appearance == .dark ? .dark : .light)
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.white.opacity(0.72))
                .accessibilityHidden(true)
            TextField("", text: Binding(get: { query }, set: updateQuery),
                      prompt: Text("Search Applications").foregroundStyle(.white.opacity(0.72)))
                .textFieldStyle(.plain)
                .foregroundStyle(.white)
                .focused($searchFocused)
                .accessibilityLabel(Text("Search Applications"))
                .onSubmit { controller.navigation.send(.open) }
            Button { updateQuery(""); searchFocused = true } label: {
                Image(systemName: "xmark.circle.fill").frame(width: 19, height: 28)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white.opacity(0.72))
            .accessibilityLabel(Text("Clear Search"))
            .accessibilityHidden(query.isEmpty)
            .opacity(query.isEmpty ? 0 : 1)
            .disabled(query.isEmpty)
            quickActions
        }
        .font(.system(size: 14))
        .padding(.horizontal, 13)
        .frame(width: 308, height: 40)
        .modifier(LauncherSearchSurface(focused: searchFocused))
    }

    private var quickActions: some View {
        Menu {
            Button("Settings…", systemImage: "gearshape") { controller.showSettings() }
            Divider()
            Menu("Sort By") {
                Button {
                    model.sort(.custom, ascending: true)
                } label: {
                    Label("Custom", systemImage: prefs.sort == .custom ? "checkmark" : "arrow.up.arrow.down")
                }
                ForEach([SortMode.name, .added, .opened], id: \.self) { mode in
                    Menu(mode.title) {
                        sortChoice(mode, ascending: true)
                        sortChoice(mode, ascending: false)
                    }
                }
            }
            Picker("Background", selection: model.binding(\.backdrop)) {
                ForEach(Backdrop.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Picker("Browsing Style", selection: model.binding(\.browsing)) {
                ForEach(Browsing.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Divider()
            Button("Reorganize Layout…", systemImage: "square.grid.3x3") { controller.reorganizeLayout() }
            Button("Check for Updates…", systemImage: "arrow.clockwise") { controller.checkForUpdates() }
            Divider()
            Button("Quit PrismLauncher", systemImage: "power") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 16, weight: .medium))
                .frame(width: 22, height: 28)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .foregroundStyle(.white.opacity(0.84))
        .accessibilityLabel(Text("Launcher Options"))
        .help(Text("Launcher Options"))
    }

    private func sortChoice(_ mode: SortMode, ascending: Bool) -> some View {
        let title = mode == .name
            ? (ascending ? String(localized: "A to Z") : String(localized: "Z to A"))
            : (ascending ? String(localized: "Oldest First") : String(localized: "Newest First"))
        let active = prefs.sort == mode && prefs.ascending == ascending
        return Button {
            model.sort(mode, ascending: ascending)
        } label: {
            Label(title, systemImage: active ? "checkmark" : (ascending ? "arrow.up" : "arrow.down"))
        }
    }

    @ViewBuilder
    private func grid(slots: [Slot], metrics: LauncherGridMetrics, activePage: Int,
                      gridRegionWidth: CGFloat, viewportWidth: CGFloat) -> some View {
        let geometry = metrics.geometry
        let alignment: Alignment = prefs.gridAlignment == .start ? .topLeading : .top
        let paged = prefs.browsing == .paged && !searching

        if slots.isEmpty, searching || !model.scanning {
            VStack(spacing: 12) {
                Image(systemName: searching ? "magnifyingglass" : "square.grid.3x3")
                    .font(.system(size: 32, weight: .light)).accessibilityHidden(true)
                Text(searching ? "No Applications Found" : "No Applications to Show")
                    .font(.title3.weight(.medium))
                Button(searching ? "Clear Search" : "Manage Applications") {
                    if searching { updateQuery("") } else { controller.showSettings(tab: .apps) }
                }
                .buttonStyle(.bordered)
            }.foregroundStyle(.white)
        } else if slots.isEmpty {
            ProgressView().controlSize(.large).accessibilityLabel(Text("Finding Applications"))
        } else if paged {
            let count = geometry.pageCount(for: slots.count)
            PageViewport(position: pagePosition, page: activePage, pages: renderedPages(around: activePage, count: count),
                         width: viewportWidth, height: metrics.height, rtl: layoutDirection == .rightToLeft) { index in
                let range = geometry.range(of: index, count: slots.count)
                LauncherPageGrid(metrics: metrics) {
                    ForEach(slots[range]) { slot in
                        tile(slot, iconSize: metrics.iconSize, width: metrics.cellWidth, height: metrics.cellHeight,
                             geometry: geometry, visible: slots)
                    }
                    ForEach(0..<(geometry.capacity - range.count), id: \.self) { offset in
                        DropCell(width: metrics.cellWidth, height: metrics.cellHeight, session: dragSession) { slot in
                            moveDrag(slot, to: range.upperBound + offset)
                            return true
                        }
                        .modifier(emptySpaceGesture)
                    }
                }
                .frame(width: gridRegionWidth, alignment: alignment)
            }
        } else {
            let columns = Array(repeating: GridItem(.fixed(metrics.cellWidth), spacing: metrics.horizontalSpacing,
                                                    alignment: .top), count: geometry.columns)
            let allowsDrag = !searching
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: columns, spacing: metrics.verticalSpacing) {
                        ForEach(slots) { slot in
                            tile(slot, iconSize: metrics.iconSize, width: metrics.cellWidth, height: metrics.cellHeight,
                                 geometry: geometry, visible: slots, allowsDrag: allowsDrag)
                        }
                    }
                    .frame(width: metrics.width)
                    .frame(width: gridRegionWidth, alignment: alignment)
                    .frame(width: viewportWidth)
                    .padding(.bottom, 10)
                    .frame(minHeight: metrics.height, alignment: .top)
                    .background { emptySurface }
                }
                .scrollIndicators(.automatic)
                .onChange(of: focus) {
                    if let focus { proxy.scrollTo(focus) }
                }
            }
        }
    }

    @ViewBuilder
    private func tile(_ slot: Slot, iconSize: CGFloat, width: CGFloat, height: CGFloat,
                      geometry: GridGeometry, visible: [Slot], folderID: UUID? = nil,
                      allowsDrag: Bool = true) -> some View {
        let hitWidth = min(width, max(iconSize + 16, prefs.labelSize * 8))
        switch slot {
        case .app(let id):
            if let app = model.installed[id] {
                TileButton(name: model.name(app), showLabel: prefs.showLabels || folderID != nil, labelSize: prefs.labelSize,
                           selected: selection.ids.contains(id), focused: focus == slot, iconSize: iconSize,
                           hitWidth: hitWidth, running: model.running.contains(app.path), motion: motion,
                           drag: allowsDrag ? { beginDrag(slot) } : nil, finishDrag: dragSession.finishNativeDrag,
                           dragImage: { model.icons.cachedImage(for: app) }) {
                    activate(slot, visible: visible, mouse: true)
                } icon: {
                    ApplicationIcon(model: model, app: app, size: iconSize).equatable()
                }
                .contextMenu {
                    if selection.ids.contains(id), selection.ids.count > 1 {
                        batchMenu(geometry: geometry)
                    } else {
                        appMenu(app, geometry: geometry)
                    }
                }
                .frame(width: width, height: height, alignment: .top)
                .modifier(TileDrop(enabled: allowsDrag, session: dragSession, slot: slot, width: width,
                                   iconSize: iconSize, allowsGrouping: folderID == nil, animation: motion.animation(.hover)) {
                    drop($0, onto: slot, fraction: $1, grouping: $2, folderID: folderID)
                })
            }
        case .folder(let id):
            if let folder = model.folder(id) {
                TileButton(name: folder.name, showLabel: prefs.showLabels, labelSize: prefs.labelSize,
                           selected: false, focused: focus == slot, iconSize: iconSize, hitWidth: hitWidth,
                           running: false, motion: motion, drag: allowsDrag ? { beginDrag(slot) } : nil, finishDrag: dragSession.finishNativeDrag,
                           dragImage: { NSImage(systemSymbolName: "folder.fill", accessibilityDescription: nil) }) {
                    activate(slot, visible: visible, mouse: true)
                } icon: {
                    FolderIcon(model: model, folder: folder, size: iconSize).equatable()
                }
                .contextMenu {
                    Button("Open") { showFolder(id) }
                    Button("Rename") { controller.promptRename(folder) }
                    Button("Ungroup") {
                        withAnimation(folderMotion) { model.editOrganization { $0.ungroup(id) } }
                    }
                }
                .frame(width: width, height: height, alignment: .top)
                .modifier(TileDrop(enabled: allowsDrag, session: dragSession, slot: slot, width: width,
                                   iconSize: iconSize, allowsGrouping: true, animation: motion.animation(.hover)) {
                    drop($0, onto: slot, fraction: $1, grouping: $2, folderID: nil)
                })
            }
        case .empty:
            if allowsDrag {
                DropCell(width: width, height: height, session: dragSession) { source in
                    withAnimation(pageMotion) { model.drop(source, target: slot, after: false) }
                    return true
                }
                .modifier(emptySpaceGesture)
            } else {
                Color.clear.frame(width: width, height: height)
            }
        }
    }

    private func beginDrag(_ slot: Slot) {
        dragSession.begin(slot, atEdge: controller.turnPageAtDragEdge,
                                         pointer: controller.launcherPointerAnchor) {
            dragOriginPage = nil
        }
        dragOriginPage = canPage ? page : nil
    }

    private func footer(slots: [Slot], geometry: GridGeometry, activePage: Int, displayWidth: CGFloat) -> some View {
        VStack(spacing: 4) {
            ZStack {
                if !searching && prefs.browsing == .paged && geometry.pageCount(for: slots.count) > 1 {
                    HStack(spacing: 3) {
                        let count = geometry.pageCount(for: slots.count)
                        let maxDots = selection.ids.isEmpty ? 17 : max(1, min(14, Int((displayWidth - 290) / 24)))
                        if count <= maxDots {
                            ForEach(0..<count, id: \.self) { destination in
                                Button { changePage(destination, count: slots.count, geometry: geometry) } label: {
                                    Capsule().fill(.white.opacity(destination == activePage ? 0.95 : 0.40))
                                        .frame(width: destination == activePage ? 14 : 5, height: 5)
                                        .frame(width: 21, height: 26)
                                        .contentShape(Rectangle())
                                }
                                .accessibilityLabel(Text("Page \(destination + 1)"))
                                .accessibilityAddTraits(destination == activePage ? .isSelected : [])
                                .launcherDrop(dragSession) { source in
                                    moveDrag(source, to: destination * geometry.capacity)
                                    changePage(destination, count: model.slots.count, geometry: geometry)
                                    return true
                                }
                            }
                        } else {
                            Menu {
                                ForEach(0..<count, id: \.self) { destination in
                                    Button("Page \(destination + 1)") {
                                        changePage(destination, count: slots.count, geometry: geometry)
                                    }
                                }
                            } label: { Text("\(activePage + 1) of \(count)") }
                            .menuStyle(.borderlessButton).fixedSize()
                        }
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white.opacity(0.82))
                    .frame(maxWidth: .infinity, alignment: selection.ids.isEmpty ? .center : .leading)
                    .padding(.leading, selection.ids.isEmpty ? 0 : 18)
                }
                if !selection.ids.isEmpty {
                    batchBar(geometry: geometry)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.trailing, 18)
                }
            }.frame(height: 30)
        }
    }

    private func folderWidth(for displayWidth: CGFloat) -> CGFloat {
        max(240, min(680, displayWidth - 64))
    }

    private func folderColumns(for displayWidth: CGFloat) -> Int {
        min(6, max(2, Int(folderWidth(for: displayWidth) / 100)))
    }

    private func folderTransition(in bounds: CGSize) -> AnyTransition {
        guard usesMotion else { return .identity }
        return .scale(scale: 0.87)
            .combined(with: .offset(x: (folderOrigin.x - 0.5) * bounds.width * 0.25,
                                    y: (folderOrigin.y - 0.5) * bounds.height * 0.25))
            .combined(with: .opacity)
    }

    private func folderOverlay(_ folder: AppFolder, geometry: GridGeometry, bounds: CGSize) -> some View {
        let apps = model.members(folder)
        let slots = apps.map { Slot.app($0.id) }
        let width = folderWidth(for: bounds.width)
        let columns = folderColumns(for: bounds.width)
        let cellWidth = (width - 52) / Double(columns)
        return VStack(spacing: 0) {
            ZStack {
                Button { controller.promptRename(folder) } label: {
                    Text(folder.name).font(.system(size: 22, weight: .semibold)).lineLimit(1)
                }
                .buttonStyle(.plain)
                .help(Text("Rename Folder"))
                .padding(.horizontal, 84)
                HStack {
                    Spacer()
                    Button { closeFolder() } label: {
                        Image(systemName: "xmark").font(.system(size: 12, weight: .medium))
                            .frame(width: 29, height: 29)
                    }
                    .buttonStyle(GlassButton())
                    .accessibilityLabel(Text("Close Folder"))
                }
            }
            .padding(.horizontal, 20).padding(.top, 19).padding(.bottom, 8)
            if apps.isEmpty {
                Text("Drag applications here to add them.")
                    .font(.callout).foregroundStyle(.white.opacity(0.70))
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(cellWidth), spacing: 0), count: columns),
                                  spacing: 7) {
                            ForEach(slots) { slot in
                                tile(slot, iconSize: 62, width: cellWidth, height: 89, geometry: geometry,
                                     visible: slots, folderID: folder.id)
                            }
                        }.padding(.vertical, 14)
                    }.onChange(of: focus) { if let focus { proxy.scrollTo(focus) } }
                }
                .frame(height: min(bounds.height * 0.60, CGFloat((apps.count + columns - 1) / columns) * 96 + 23))
            }
            Group {
                if selection.ids.isEmpty {
                    Color.clear.accessibilityHidden(true)
                } else {
                    batchBar(geometry: geometry)
                }
            }
            .frame(height: 48)
            .padding(.bottom, 8)
        }
        .frame(width: width)
        .background {
            GlassPanel(cornerRadius: 28)
            Color.clear
                .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .onTapGesture {}
                .accessibilityHidden(true)
        }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.35), radius: 26, y: 12)
        .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .launcherDrop(dragSession, accepts: { slot in
            slot.applicationID.map { !folder.members.contains($0) } ?? false
        }) { slot in
            guard let id = slot.applicationID else { return false }
            withAnimation(folderMotion) { model.editOrganization { $0.move([id], into: folder.id) } }
            return true
        }
    }

    private func folderBackdrop(_ folder: AppFolder) -> some View {
        Button { closeFolder() } label: { Rectangle().fill(.black.opacity(0.37)) }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
            .launcherDrop(dragSession, accepts: { slot in
                slot.applicationID.map { folder.members.contains($0) } ?? false
            }) { slot in
                guard let id = slot.applicationID else { return false }
                withAnimation(folderMotion) {
                    model.editOrganization { $0.move([id], to: model.slots.count, installed: model.installed) }
                    closeFolder()
                }
                return true
            }
    }

    @ViewBuilder
    private func appMenu(_ app: InstalledApp, geometry: GridGeometry) -> some View {
        Button("Open") { model.launch(app) }
        Button("Show in Finder") { model.reveal(app) }
        Button("Show in Finder to Add to Dock…") { controller.revealForDock([app]) }
        Button("New Folder…") {
            let selection = orderedSelection()
            controller.promptNewFolder(members: selection.contains(app.id) ? selection : [app.id])
        }
        Menu("Move to") {
            if model.state.organization.folder(containing: app.id) != nil {
                Button("Main Launcher") {
                    model.editOrganization { $0.move([app.id], to: model.slots.count, installed: model.installed) }
                }
            }
            if !model.state.organization.folders.isEmpty {
                Divider()
                ForEach(model.state.organization.folders) { folder in
                    Button(folder.name) { model.editOrganization { $0.move([app.id], into: folder.id) } }
                        .disabled(folder.members.contains(app.id))
                }
            }
            Divider()
            pageMenu([app.id], geometry: geometry)
        }
        Button("Hide") { model.hide([app.id], true) }
        Button("Rename…") { controller.promptRename(app) }
        Divider()
        Button("Copy Application Path") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(app.path, forType: .string)
        }
        Button("Application Information") { controller.showInfo(app) }
        if !app.path.hasPrefix("/System/") {
            Button("Review for Removal…", role: .destructive) { controller.showRemoval([app]) }
        }
    }

    @ViewBuilder
    private func pageMenu(_ ids: [String], geometry: GridGeometry, onMove: @escaping () -> Void = {}) -> some View {
        let count = geometry.pageCount(for: model.slots.count)
        ForEach(0..<count, id: \.self) { destination in
            Button("Page \(destination + 1)") {
                model.move(ids, toPage: destination, capacity: geometry.capacity)
                changePage(destination, count: model.slots.count, geometry: geometry)
                onMove()
            }
        }
        Button("New Page") {
            model.move(ids, toPage: count, capacity: geometry.capacity)
            changePage(count, count: model.slots.count, geometry: geometry)
            onMove()
        }
    }

    private func batchBar(geometry: GridGeometry) -> some View {
        let ids = orderedSelection()
        let apps = ids.compactMap { model.installed[$0] }
        return HStack(spacing: 6) {
            Text("\(apps.count) selected")
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .padding(.leading, 4)
            Menu {
                moveSelectionMenu(ids, geometry: geometry)
            } label: {
                Text("Move")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            Button { model.hide(ids, true); selection.clear() } label: {
                Image(systemName: "eye.slash").frame(width: 29, height: 29)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Hide Selected Applications"))
            .help(Text("Hide Selected Applications"))
            DockDragControl(apps: apps, reveal: { controller.revealForDock(apps) },
                            dragChanged: controller.dockDragChanged)
            Button { controller.showRemoval(apps) } label: {
                Image(systemName: "trash").frame(width: 29, height: 29)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Review Selected for Removal…"))
            .help(Text("Review Selected for Removal…"))
            Button { selection.clear() } label: {
                Image(systemName: "xmark").font(.caption.weight(.semibold)).frame(width: 29, height: 29)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Clear Selection"))
            .help(Text("Clear Selection"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 3)
        .foregroundStyle(.white)
        .modifier(LauncherSearchSurface(focused: false))
    }

    @ViewBuilder
    private func moveSelectionMenu(_ ids: [String], geometry: GridGeometry) -> some View {
        Button("New Folder from Selection") {
            controller.promptNewFolder(members: ids) { selection.clear() }
        }
        if let openFolder {
            Button("Move to Main Launcher") {
                model.editOrganization { $0.move(ids, to: model.slots.count, installed: model.installed) }
                selection.clear()
            }
            .disabled(model.folder(openFolder) == nil)
        }
        let folders = model.state.organization.folders.filter { $0.id != openFolder }
        if !folders.isEmpty {
            Menu("Move Selected to Folder") {
                ForEach(folders) { folder in
                    Button(folder.name) {
                        model.editOrganization { $0.move(ids, into: folder.id) }
                        selection.clear()
                    }
                }
            }
        }
        Menu("Move Selected to Page") {
            pageMenu(ids, geometry: geometry) {
                if openFolder != nil { closeFolder(); focus = nil }
                selection.clear()
            }
        }
    }

    @ViewBuilder
    private func batchMenu(geometry: GridGeometry) -> some View {
        let ids = orderedSelection()
        let apps = ids.compactMap { model.installed[$0] }
        moveSelectionMenu(ids, geometry: geometry)
        Divider()
        Button("Hide Selected Applications") { model.hide(ids, true); selection.clear() }
        Button("Show in Finder to Add to Dock…") { controller.revealForDock(apps) }
        Button("Review Selected for Removal…", role: .destructive) { controller.showRemoval(apps) }
        Button("Clear Selection") { selection.clear() }
    }
}

private extension LauncherView {
    func activate(_ slot: Slot, visible: [Slot], mouse: Bool) {
        switch slot {
        case .app(let id):
            let flags = mouse ? NSEvent.modifierFlags : []
            if flags.contains(.shift) {
                focus = slot
                selection.extend(to: id, in: visible)
            } else if flags.contains(.command) {
                focus = slot
                selection.toggle(id)
            } else if let app = model.installed[id] {
                if mouse { focus = nil }
                selection.clear(anchor: id)
                model.launch(app)
            }
        case .folder(let id): showFolder(id, fromPointer: mouse)
        case .empty: break
        }
    }

    func orderedSelection() -> [String] {
        let order = model.state.organization.order.flatMap { slot -> [String] in
            if case .folder(let id) = slot { return model.folder(id)?.members ?? [] }
            return slot.applicationID.map { [$0] } ?? []
        }
        return order.filter { selection.ids.contains($0) && model.installed[$0] != nil && !model.isHidden($0) }
    }

    func showFolder(_ id: UUID, fromPointer: Bool = true) {
        folderOrigin = fromPointer ? controller.launcherPointerAnchor() : .center
        searchFocused = false
        selection.clear()
        withAnimation(folderMotion) { openFolder = id; focus = nil }
    }

    func closeFolder() {
        if let openFolder { focus = .folder(openFolder) }
        withAnimation(folderMotion) { openFolder = nil }
        selection.clear()
    }

    func handleEmptyClick() {
        if openFolder != nil {
            closeFolder()
        } else if !selection.ids.isEmpty {
            selection.clear()
            focus = nil
        } else if !query.isEmpty {
            updateQuery("")
            searchFocused = false
        } else {
            controller.dismiss()
        }
    }

    func updateQuery(_ value: String) {
        guard query != value else { return }
        query = value
        focus = nil
        selection.clear()
    }

    func resetPresentation() {
        dragSession.end()
        openFolder = nil
        query = ""
        focus = nil
        selection.clear()
        resetPage(to: page)
    }

    func resetPage(to destination: Int) {
        pageAnimationRevision += 1
        withAnimation(nil) {
            transitionPages = nil
            page = destination
            pagePosition.progress = CGFloat(destination)
        }
    }

    func neighboringPages(around page: Int, count: Int) -> Set<Int> {
        Set([page - 1, page, page + 1].filter { (0..<count).contains($0) })
    }

    func renderedPages(around page: Int, count: Int) -> [Int] {
        var indices = transitionPages ?? neighboringPages(around: page, count: count)
        indices.insert(page)
        if let dragOriginPage { indices.insert(dragOriginPage) }
        return indices.filter { (0..<count).contains($0) }.sorted()
    }

    func changePage(_ next: Int, count: Int, geometry: GridGeometry, resetFocus: Bool = true) {
        let pageCount = geometry.pageCount(for: count)
        let destination = min(max(0, next), pageCount - 1)
        controller.cancelPageScroll()
        guard destination != page || pagePosition.progress != CGFloat(destination) else { return }
        if destination != page, resetFocus { focus = nil }
        let delta = abs(destination - page)
        if delta <= 1, let pageMotion {
            // Keep the visible pages mounted and prepare the next neighbor after settling.
            var indices = transitionPages ?? neighboringPages(around: page, count: pageCount)
            indices.insert(destination)
            transitionPages = indices
            page = destination
            pageAnimationRevision += 1
            let revision = pageAnimationRevision
            withAnimation(pageMotion, completionCriteria: .removed) {
                pagePosition.progress = CGFloat(destination)
            } completion: {
                if revision == pageAnimationRevision { transitionPages = nil }
            }
        } else {
            resetPage(to: destination)
        }
    }

    func handle(_ command: LauncherKey, slots: [Slot], geometry: GridGeometry, activePage: Int, viewportWidth: CGFloat) {
        let folder = openFolder.flatMap(model.folder)
        let visible = folder.map { model.members($0).map { Slot.app($0.id) } } ?? slots
        let isPaged = folder == nil && !searching && prefs.browsing == .paged
        switch command {
        #if DEBUG
        case .revealFolder(let id): showFolder(id, fromPointer: false)
        #endif
        case .escape:
            if !selection.ids.isEmpty { selection.clear() }
            else if folder != nil { closeFolder() }
            else if !query.isEmpty { updateQuery(""); searchFocused = true }
            else { controller.dismiss() }
        case .search:
            if folder != nil { closeFolder() }
            searchFocused = true
        case .type(let value):
            if folder != nil { closeFolder() }
            updateQuery(query + value)
            searchFocused = true
        case .open:
            let range = isPaged ? geometry.range(of: activePage, count: visible.count) : visible.indices
            if let current = focus.flatMap({ visible.contains($0) ? $0 : nil })
                ?? visible[range].first(where: { if case .empty = $0 { return false }; return true }) {
                activate(current, visible: visible, mouse: false)
            }
        case .selectAll:
            selection.selectAll(in: visible)
        case .page(let amount):
            if isPaged { changePage(activePage + amount, count: visible.count, geometry: geometry) }
        case .pageHorizontal(let amount), .pageSnap(let amount):
            if isPaged {
                changePage(activePage + (layoutDirection == .rightToLeft ? -amount : amount),
                           count: visible.count, geometry: geometry)
            }
        case .pageDrag(let points):
            guard isPaged, viewportWidth > 0 else { return }
            let logical = layoutDirection == .rightToLeft ? -points : points
            let pageCount = geometry.pageCount(for: visible.count)
            let atEdge = (logical > 0 && activePage == 0)
                || (logical < 0 && activePage + 1 == pageCount)
            let fraction = min(max(logical / viewportWidth, -1), 1) * (atEdge ? 0.22 : 1)
            let progress = CGFloat(activePage) - fraction
            guard pagePosition.progress != progress else { return }
            if let indices = transitionPages {
                let neighbor = activePage + (fraction > 0 ? -1 : 1)
                if fraction != 0, (0..<pageCount).contains(neighbor), !indices.contains(neighbor) {
                    transitionPages?.insert(neighbor)
                }
            }
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                pagePosition.progress = progress
            }
        case .step(let x, let y, let extend):
            guard !visible.isEmpty else { return }
            let columnCount = folder == nil ? geometry.columns : folderColumns(for: controller.launcherWidth)
            let horizontal = layoutDirection == .rightToLeft ? -x : x
            let offset = horizontal + y * columnCount
            let previous = focus.flatMap { visible.firstIndex(of: $0) }
            if isPaged, previous == nil, x != 0, y == 0, !extend {
                changePage(activePage + horizontal, count: visible.count, geometry: geometry)
                return
            }
            let start = previous ?? (isPaged ? activePage * geometry.capacity : 0)
            var index = min(max(0, start + (previous == nil ? 0 : offset)), visible.count - 1)
            while case .empty = visible[index] {
                let next = index + (offset < 0 ? -1 : 1)
                guard visible.indices.contains(next) else { return }
                index = next
            }
            if isPaged { changePage(index / geometry.capacity, count: visible.count, geometry: geometry, resetFocus: false) }
            if extend, let id = visible[index].applicationID {
                selection.extend(to: id, in: visible, startingAt: visible[start].applicationID)
            } else {
                selection.clear(anchor: visible[index].applicationID)
            }
            focus = visible[index]
        }
    }

    func drop(_ source: Slot, onto destination: Slot, fraction: CGFloat, grouping: Bool, folderID: UUID?) -> Bool {
        guard source != destination else { return false }
        let after = layoutDirection == .rightToLeft ? fraction < 0.5 : fraction >= 0.5
        return withAnimation(folderID == nil ? pageMotion : folderMotion) {
            if let folderID {
                guard let sourceID = source.applicationID, let target = destination.applicationID else { return false }
                model.editOrganization { $0.reorderMember(sourceID, before: target, in: folderID, after: after) }
            } else if grouping, let sourceID = source.applicationID {
                switch destination {
                case .folder(let id):
                    model.editOrganization { $0.move([sourceID], into: id) }
                case .app(let target):
                    model.editDraggedLayout {
                        $0.createFolder(name: String(localized: "New Folder"), members: [target, sourceID], at: destination)
                    }
                case .empty:
                    model.drop(source, target: destination, after: after)
                }
            } else {
                model.drop(source, target: destination, after: after)
            }
            return true
        }
    }

    func moveDrag(_ slot: Slot, to index: Int) {
        withAnimation(pageMotion) {
            model.editDraggedLayout { $0.moveSlot(slot, to: index, installed: model.installed) }
        }
    }
}
