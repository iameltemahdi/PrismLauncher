import AppKit
import Combine
import os

@MainActor
final class LauncherModel: ObservableObject {
    @Published private(set) var state = LauncherState()
    @Published private(set) var applications = [InstalledApp]()
    @Published private(set) var installed = [String: InstalledApp]()
    @Published private(set) var running = Set<String>()
    @Published private(set) var unavailableSources = [String]()
    @Published private(set) var scanning = false
    @Published private(set) var persistenceIssue: String?
    @Published var iconGeneration = 0

    let icons = AppIcons()
    var report: ((String, String) -> Void)?
    var onPreferencesChanged: ((Preferences, Preferences) -> Void)?
    var onLaunchRequested: (() -> Void)?
    var keepLauncherOpen: (() -> Bool)?
    var onReady: (() -> Void)?
    private var searchIndex = LauncherSearch(apps: [], details: [:])
    private var searchCache: [Bool: (query: String, matches: [InstalledApp])] = [:]
    private let searchSignposter = OSSignposter(subsystem: "com.elmahditebba.PrismLauncher", category: "Search")
    private var displayedSlots: [Slot] = []
    private var scanner: Task<Void, Never>?
    private var lastScan: ContinuousClock.Instant?
    private var refreshRequest: Task<Void, Never>?
    private let watcher = AppWatcher()
    private let persistenceQueue = DispatchQueue(label: "PrismLauncher.Persistence", qos: .utility)
    private var pendingSave: DispatchWorkItem?
    private let file: StateFile
    private let startObservers: Bool
    private let baseRoots: [String]
    private var allowSave = true

    init(file: StateFile? = nil, observe: Bool = true, baseRoots: [String] = ApplicationDiscovery.defaults) {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.file = file ?? StateFile(url: support.appendingPathComponent("PrismLauncher/configuration.json"))
        self.startObservers = observe
        self.baseRoots = baseRoots
    }

    var preferences: Preferences { state.preferences }
    var roots: [String] { baseRoots + preferences.sources }
    var slots: [Slot] { displayedSlots }

    func start() {
        let file = self.file
        Task { [weak self] in
            let read = await Task.detached(priority: .userInitiated) { Result { try file.read() } }.value
            guard let self else { return }
            switch read {
            case .success(let saved): replaceState(saved)
            case .failure(let error as CocoaError) where error.code == .fileReadNoSuchFile: break
            case .failure:
                allowSave = false
                persistenceIssue = String(localized: "Your configuration could not be read. Export or restore a backup before replacing it. The original file is preserved.")
            }
            onReady?()
            refresh()
            if startObservers { restartWatcher(); observeWorkspace() }
        }
    }

    func stop() {
        watcher.stop()
        scanner?.cancel()
        refreshRequest?.cancel()
        icons.cancelPrefetch()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        let hasChanges = pendingSave != nil
        pendingSave?.cancel()
        pendingSave = nil
        if allowSave, hasChanges {
            let file = self.file
            let snapshot = state
            persistenceQueue.sync {
                do { try file.write(snapshot) }
                catch { NSLog("PrismLauncher could not save configuration: %@", error.localizedDescription) }
            }
        }
    }

    func refreshIfStale() {
        let now = ContinuousClock.now
        guard !scanning, lastScan.map({ $0.duration(to: now) >= .seconds(30) }) ?? true else { return }
        refreshSoon()
    }

    func refreshSoon() {
        refreshRequest?.cancel()
        refreshRequest = Task {
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            refresh()
        }
    }

    func refresh() {
        scanner?.cancel()
        scanning = true
        let roots = self.roots
        let ownPath = Bundle.main.bundleURL.path
        scanner = Task { [weak self] in
            let scan = await Task.detached(priority: .userInitiated) {
                ApplicationDiscovery.scan(roots: roots, excluding: ownPath)
            }.value
            guard !Task.isCancelled, let self else { return }
            let appsChanged = applications != scan.apps
            if appsChanged {
                applications = scan.apps
                installed = Dictionary(uniqueKeysWithValues: scan.apps.map { ($0.id, $0) })
            }
            var next = state
            next.organization.reconcile(scan.apps, utilitiesFolderName: String(localized: "Utilities"))
            let organizationChanged = next.organization != state.organization
            replaceState(next, discoveryChanged: appsChanged)
            if appsChanged || organizationChanged { rebuildSearch() }
            if appsChanged {
                icons.prefetch(slots.prefix(40).compactMap { $0.applicationID.flatMap { self.installed[$0] } })
            }
            if unavailableSources != scan.unavailable { unavailableSources = scan.unavailable }
            readRunning()
            lastScan = .now
            scanning = false
        }
    }

    func name(_ app: InstalledApp) -> String { state.organization.displayName(of: app) }
    func folder(_ id: UUID) -> AppFolder? { state.organization.folders.first { $0.id == id } }
    func members(_ folder: AppFolder) -> [InstalledApp] {
        folder.members.compactMap { isHidden($0) ? nil : installed[$0] }
    }
    func isHidden(_ id: String) -> Bool { state.organization.apps[id]?.hidden == true }

    func search(_ query: String, includeHidden: Bool = false) -> [InstalledApp] {
        if let cached = searchCache[includeHidden], cached.query == query { return cached.matches }
        let interval = searchSignposter.beginInterval("Filter applications")
        let matches = searchIndex.matches(query, includeHidden: includeHidden)
        searchSignposter.endInterval("Filter applications", interval)
        searchCache[includeHidden] = (query, matches)
        return matches
    }

    func preference<Value>(_ keyPath: WritableKeyPath<Preferences, Value>, _ value: Value) {
        editPreferences { $0[keyPath: keyPath] = value }
    }

    func editPreferences(_ edit: (inout Preferences) -> Void) {
        var next = state
        edit(&next.preferences)
        next.preferences.validate()
        replaceState(next)
    }

    func sort(_ mode: SortMode, ascending: Bool) {
        var next = state
        next.preferences.sort = mode
        next.preferences.ascending = ascending
        replaceState(next)
    }

    func resetPreferences() {
        var next = state
        next.preferences = Preferences()
        replaceState(next)
    }

    func resetLayout() {
        var next = state
        next.organization.order = applications.map { .app($0.id) }
        next.organization.folders = []
        for id in next.organization.apps.keys {
            next.organization.apps[id]?.hidden = false
            next.organization.apps[id]?.nameOverride = nil
        }
        next.organization.normalize()
        replaceState(next)
        rebuildSearch()
    }

    func editOrganization(_ modify: (inout Organization) -> Void) {
        var next = state
        modify(&next.organization)
        replaceState(next)
    }

    func rename(_ app: InstalledApp, _ name: String?) {
        editOrganization { $0.rename(app.id, to: name) }
        rebuildSearch()
    }

    func renameFolder(_ id: UUID, _ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        editOrganization { layout in
            if let index = layout.folders.firstIndex(where: { $0.id == id }) {
                layout.folders[index].name = trimmed
            }
        }
    }

    func hide(_ ids: [String], _ hidden: Bool) {
        editOrganization { $0.hide(ids, hidden) }
        rebuildSearch()
    }

    func move(_ ids: [String], toPage page: Int, capacity: Int) {
        var next = state
        next.organization.move(ids, to: page * capacity, installed: installed)
        next.preferences.sort = .custom
        next.preferences.ascending = true
        replaceState(next)
    }

    func editDraggedLayout(_ edit: (inout Organization) -> Void) {
        var next = state
        if next.preferences.sort != .custom {
            next.organization.adoptDisplayedOrder(slots)
            next.preferences.sort = .custom
            next.preferences.ascending = true
        }
        edit(&next.organization)
        replaceState(next)
    }

    func drop(_ source: Slot, target: Slot, after: Bool) {
        guard source != target else { return }
        editDraggedLayout { $0.reorder(source, relativeTo: target, after: after) }
    }

    func clearIcons() { icons.clear(); iconGeneration += 1 }

    func launch(_ app: InstalledApp) {
        guard FileManager.default.fileExists(atPath: app.path) else {
            report?(String(localized: "Application Missing"), RemovalProblem.missing.localizedDescription)
            refresh()
            return
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = keepLauncherOpen?() != true
        if preferences.closeOnLaunch { onLaunchRequested?() }
        NSWorkspace.shared.openApplication(at: app.url, configuration: config) { [weak self] _, error in
            Task { @MainActor in
                guard let self else { return }
                if let error {
                    self.report?(String(localized: "Could Not Open \(self.name(app))"), error.localizedDescription)
                    return
                }
                self.editOrganization { $0.apps[app.id]?.lastOpened = Date() }
            }
        }
    }

    func reveal(_ app: InstalledApp) {
        guard FileManager.default.fileExists(atPath: app.path) else {
            report?(String(localized: "Application Missing"), RemovalProblem.missing.localizedDescription)
            refresh()
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([app.url])
    }

    func addSource(_ url: URL) -> Bool {
        let url = url.resolvingSymlinksInPath().standardizedFileURL
        guard url.path != "/", !url.pathComponents.contains(where: { $0.lowercased().hasSuffix(".app") }),
              (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { return false }
        preference(\.sources, preferences.sources + [url.path])
        return true
    }

    func snapshot() -> LauncherState { state }

    func restore(_ state: LauncherState) {
        allowSave = true
        persistenceIssue = nil
        replaceState(state)
        save()
        rebuildSearch()
        refresh()
    }

    private func replaceState(_ next: LauncherState, discoveryChanged: Bool = false) {
        let previous = state.preferences
        if discoveryChanged || next.organization != state.organization || next.preferences.sort != previous.sort
            || next.preferences.ascending != previous.ascending {
            displayedSlots = next.organization.displayOrder(installed: installed, preferences: next.preferences)
        }
        guard next != state else { return }
        state = next
        if previous != next.preferences {
            onPreferencesChanged?(previous, next.preferences)
            if previous.sources != next.preferences.sources {
                if startObservers { restartWatcher() }
                refreshSoon()
            }
        }
        save()
    }

    private func save() {
        guard allowSave else { return }
        let file = self.file
        let state = self.state
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in
            do { try file.write(state) }
            catch {
                Task { @MainActor in
                    self?.persistenceIssue = String(localized: "Could not save your changes. \(error.localizedDescription)")
                }
            }
        }
        pendingSave = work
        persistenceQueue.asyncAfter(deadline: .now() + .milliseconds(180), execute: work)
    }

    private func rebuildSearch() {
        searchIndex = LauncherSearch(apps: applications, details: state.organization.apps)
        searchCache.removeAll(keepingCapacity: true)
    }

    private func restartWatcher() { watcher.start(paths: roots) { [weak self] in self?.refreshSoon() } }

    private func observeWorkspace() {
        for event in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(workspaceChanged),
                                                               name: event, object: nil)
        }
    }

    @objc private func workspaceChanged(_ notification: Notification) { readRunning() }
    private func readRunning() {
        let openPaths = Set(NSWorkspace.shared.runningApplications.compactMap {
            $0.bundleURL?.resolvingSymlinksInPath().path
        })
        if running != openPaths { running = openPaths }
    }
}
