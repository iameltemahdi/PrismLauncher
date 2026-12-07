import AppKit
import Combine
import CoreServices
import os
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers
#if DEBUG
import ScreenCaptureKit
#endif

@main
@MainActor
struct PrismLauncher {
    static func main() {
        let application = NSApplication.shared
        let delegate = AppController()
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }
}

final class LauncherWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        // AppKit's standard constraint uses the usable area and can leave the Dock uncovered.
        frameRect
    }
}

@MainActor
final class LauncherPresentation: ObservableObject {
    @Published var isPresented = false
}

@MainActor
final class LauncherSurface: ObservableObject {
    let presentation = LauncherPresentation()
    @Published var wallpaper: URL?
    @Published var topInset: CGFloat = 0

    var isPresented: Bool {
        get { presentation.isPresented }
        set { presentation.isPresented = newValue }
    }
}

@MainActor
final class AppController: NSObject, NSApplicationDelegate, NSWindowDelegate, ObservableObject {
    let model: LauncherModel
    let navigation = PassthroughSubject<LauncherKey, Never>()
    let didPresent = PassthroughSubject<Void, Never>()
    let didDismiss = PassthroughSubject<Void, Never>()
    let surface = LauncherSurface()
    @Published private(set) var brandImage = NSImage()
    @Published private(set) var hotkeyStatus = ""
    @Published private(set) var f4Status = ""
    @Published private(set) var gestureStatus = ""
    @Published private(set) var cornerStatus = ""
    @Published private(set) var loginStatus = SMAppService.Status.notRegistered
    @Published private(set) var recording = false
    @Published private(set) var recordingError: String?
    @Published private(set) var updateStatus = ""
    @Published private(set) var checkingUpdates = false
    @Published var settingsTab = SettingsTab.general

    private let launcher = LauncherWindow(contentRect: .zero, styleMask: [.borderless],
                                          backing: .buffered, defer: false)
    private var settingsWindow: NSWindow?
    private var removalWindow: NSWindow?
    var statusItem: NSStatusItem?
    private var eventMonitor: Any?
    private var outsideClickMonitor: Any?
    private var draggingToDock = false
    private var lastApplication: NSRunningApplication?
    private var lastExternalApplication: NSRunningApplication?
    private var awaitingActivation = false
    private var activationTimeout: Task<Void, Never>?
    private var opensOnReady = false
    private let presentationLog = OSSignposter(subsystem: "com.elmahditebba.PrismLauncher", category: "Presentation")
    private let shortcuts = GlobalShortcuts()
    private let gestures = ActivationGestures()
    // Stay above the Dock and menu bar while leaving native pop-up menus on top.
    private let overlayLevel = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1)
    private var pageScroll = PageScrollTracker()
    private var pointerDrag = PagePointerDrag()
    private var pointerRegion: UUID?
    private var pageScrollIdle: Task<Void, Never>?
    private var pageScrollDeadline: ContinuousClock.Instant?
    private var pageScrollEndTime: TimeInterval = 0
    private var pagingWidth: CGFloat?
    private var pinchTravel: CGFloat = 0
    private var presentationRevision = 0
    private var closingLauncher = false
    private var ready = false
    private var validationDirectory: URL?
    #if DEBUG
    private var capturingPreviews = false
    #endif

    var launcherWidth: CGFloat { launcher.frame.width }
    var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "3.0.1" }
    var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "10" }
    var repository: String {
        if !model.preferences.releaseRepository.isEmpty { return model.preferences.releaseRepository }
        return Bundle.main.object(forInfoDictionaryKey: "PrismReleaseRepository") as? String ?? ""
    }

    override init() {
        var validation: URL?
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let option = arguments.firstIndex(of: "--validate"), arguments.indices.contains(option + 1) {
            validation = URL(fileURLWithPath: arguments[option + 1], isDirectory: true)
        } else if let directory = Bundle.main.object(forInfoDictionaryKey: "PrismValidationDirectory") as? String,
                  directory.hasPrefix("/") {
            validation = URL(fileURLWithPath: directory, isDirectory: true)
        }
        #endif
        self.validationDirectory = validation
        self.model = LauncherModel(file: validation.map { StateFile(url: $0.appendingPathComponent("test-config.json")) },
                                   observe: validation == nil,
                                   baseRoots: validation == nil ? ApplicationDiscovery.defaults : ["/System/Applications"])
        super.init()
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        let loginLaunch = event?.paramDescriptor(forKeyword: AEKeyword(keyAELaunchedAsLogInItem)) != nil
            || event?.paramDescriptor(forKeyword: AEKeyword(keyAELaunchedAsServiceItem)) != nil
            || event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
        opensOnReady = !loginLaunch && validationDirectory == nil
        rememberFrontmostApplication()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        launcher.delegate = self
        launcher.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        launcher.level = overlayLevel
        launcher.animationBehavior = .none
        launcher.isMovable = false
        launcher.ignoresMouseEvents = true
        launcher.isOpaque = false
        launcher.backgroundColor = .clear
        launcher.hasShadow = false
        launcher.isReleasedWhenClosed = false
        launcher.tabbingMode = .disallowed
        launcher.contentView = NSHostingView(rootView: LauncherView(model: model, surface: surface, controller: self))
        configureMenu()

        model.report = { [weak self] title, details in self?.message(title, details: details) }
        model.onPreferencesChanged = { [weak self] previous, current in self?.preferencesChanged(previous, current) }
        model.onLaunchRequested = { [weak self] in self?.dismiss(restore: false) }
        model.keepLauncherOpen = { [weak self] in self?.launcher.isVisible == true && self?.model.preferences.closeOnLaunch == false }
        model.onReady = { [weak self] in self?.startPresentation() }
        shortcuts.onPress = { [weak self] in self?.toggleLauncher() }
        gestures.activate = { [weak self] in self?.present() }
        gestures.canActivate = { [weak self] in
            guard let self else { return false }
            return !launcher.isVisible && settingsWindow?.isKeyWindow != true && removalWindow == nil
        }
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .scrollWheel, .magnify, .swipe]) { [weak self] event in
            guard let self else { return event }
            return self.handle(event)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(displaysChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(settingsClosed),
                                               name: NSWindow.willCloseNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(frontmostChanged(_:)),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)
        model.start()
    }

    private func startPresentation() {
        ready = true
        applyAppearance()
        updateStatusItem()
        refreshLoginStatus()
        configureShortcuts()
        configureGestures()
        if opensOnReady {
            opensOnReady = false
            present()
        }
        #if DEBUG
        if let validationDirectory {
            if Bundle.main.object(forInfoDictionaryKey: "PrismInteractiveValidation") as? Bool == true {
                capturingPreviews = true
                present()
            } else {
                runValidation(in: validationDirectory)
            }
        }
        #endif
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if ready { toggleLauncher() } else { opensOnReady = true }
        return false
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        if awaitingActivation, launcher.isVisible, !closingLauncher {
            stopAwaitingActivation()
            launcher.makeKeyAndOrderFront(nil)
        }
        if ready { refreshLoginStatus() }
    }

    func applicationDidResignActive(_ notification: Notification) {
        yieldLauncher()
    }

    func windowDidResignKey(_ notification: Notification) {
        guard notification.object as? NSWindow === launcher else { return }
        // AppKit can briefly remove key status while a native menu or sheet opens.
        Task { @MainActor [weak self] in
            guard let self, !launcher.isKeyWindow else { return }
            if !NSApp.isActive || NSApp.keyWindow?.isSheet == false && NSApp.keyWindow !== launcher {
                yieldLauncher()
            }
        }
    }

    @objc private func frontmostChanged(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        lastExternalApplication = app
        Task { @MainActor [weak self] in
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else { return }
            self?.yieldLauncher()
        }
    }

    private func rememberFrontmostApplication() {
        if let front = NSWorkspace.shared.frontmostApplication,
           front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            lastExternalApplication = front
        }
    }

    private func stopAwaitingActivation() {
        awaitingActivation = false
        activationTimeout?.cancel()
        activationTimeout = nil
    }

    private func yieldLauncher() {
        #if DEBUG
        if capturingPreviews { return }
        #endif
        guard launcher.isVisible, !awaitingActivation, launcher.attachedSheet == nil,
              removalWindow == nil, !draggingToDock else { return }
        dismiss(restore: false, animated: false)
    }

    private func watchOutsideClicks() {
        guard outsideClickMonitor == nil else { return }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let point = NSEvent.mouseLocation
                guard !self.launcher.frame.contains(point) else { return }
                if let button = self.statusItem?.button, let window = button.window,
                   window.convertToScreen(button.convert(button.bounds, to: nil)).contains(point) { return }
                self.yieldLauncher()
            }
        }
    }

    private func stopWatchingOutsideClicks() {
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        outsideClickMonitor = nil
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let eventMonitor { NSEvent.removeMonitor(eventMonitor) }
        stopWatchingOutsideClicks()
        stopAwaitingActivation()
        pageScrollIdle?.cancel()
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        shortcuts.stop()
        gestures.stop()
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        model.stop()
    }

    func present() {
        guard ready, removalWindow == nil,
              let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main
        else { return }
        let trace = presentationLog.beginInterval("Order launcher")
        defer { presentationLog.endInterval("Order launcher", trace) }

        if !launcher.isVisible {
            rememberFrontmostApplication()
            lastApplication = lastExternalApplication
            didPresent.send()
            model.refreshIfStale()
        }
        presentationRevision += 1
        closingLauncher = false
        updateFrame(on: screen)
        launcher.level = overlayLevel
        launcher.ignoresMouseEvents = false
        launcher.orderFrontRegardless()
        if !NSApp.isActive {
            stopAwaitingActivation()
            awaitingActivation = true
            // Launch requests come from explicit triggers even when the frontmost app cannot yield.
            NSApp.activate(ignoringOtherApps: true)
            activationTimeout = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(280))
                guard let self, !Task.isCancelled, awaitingActivation else { return }
                stopAwaitingActivation()
                if NSApp.isActive { launcher.makeKeyAndOrderFront(nil) }
                else { dismiss(restore: false, animated: false) }
            }
        }
        launcher.makeKeyAndOrderFront(nil)
        watchOutsideClicks()
        withAnimation(motion.animation(.presentation)) { surface.isPresented = true }
    }

    func dismiss(restore: Bool = true, animated: Bool = true) {
        guard launcher.isVisible else { return }
        stopAwaitingActivation()
        pointerDrag = PagePointerDrag()
        pointerRegion = nil
        cancelPageScroll()
        closingLauncher = true
        launcher.ignoresMouseEvents = true
        didDismiss.send()
        stopWatchingOutsideClicks()
        presentationRevision += 1
        let revision = presentationRevision
        let finish = { [weak self] in
            guard let self, presentationRevision == revision else { return }
            launcher.orderOut(nil)
            closingLauncher = false
            let previous = lastApplication
            lastApplication = nil
            if restore, NSApp.isActive, NSApp.keyWindow == nil, let previous, !previous.isTerminated {
                NSApp.yieldActivation(to: previous)
                previous.activate()
            }
        }

        if animated, let animation = motion.animation(.dismissal) {
            withAnimation(animation, completionCriteria: .logicallyComplete) {
                surface.isPresented = false
            } completion: {
                finish()
            }
        } else {
            withAnimation(nil) { surface.isPresented = false }
            finish()
        }
    }

    private var motion: LauncherMotion {
        LauncherMotion(preferences: model.preferences, reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    private func updateFrame(on screen: NSScreen) {
        let frame = screen.frame
        if frame != launcher.frame { launcher.setFrame(frame, display: false) }
        let topInset = screen.safeAreaInsets.top
        if surface.topInset != topInset { surface.topInset = topInset }
        let currentWallpaper = validationDirectory == nil ? NSWorkspace.shared.desktopImageURL(for: screen) : nil
        if surface.wallpaper != currentWallpaper { surface.wallpaper = currentWallpaper }
    }

    @objc private func displaysChanged() {
        if launcher.isVisible, let screen = launcher.screen ?? NSScreen.main { updateFrame(on: screen) }
    }

    func launcherPointerAnchor() -> UnitPoint {
        let point = NSEvent.mouseLocation
        let frame = launcher.frame
        guard frame.width > 0, frame.height > 0, frame.contains(point) else { return .center }
        return UnitPoint(x: (point.x - frame.minX) / frame.width, y: (frame.maxY - point.y) / frame.height)
    }

    func toggleLauncher() {
        guard launcher.attachedSheet == nil, removalWindow == nil else { return }
        if launcher.isVisible && !closingLauncher { dismiss() } else { present() }
    }

    func showSettings(tab: SettingsTab? = nil) {
        if let tab { settingsTab = tab }
        if launcher.isVisible { dismiss(restore: false, animated: false) }
        if settingsWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 565),
                                  styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            window.title = String(localized: "PrismLauncher Settings")
            window.minSize = NSSize(width: 540, height: 465)
            window.isReleasedWhenClosed = false
            window.tabbingMode = .disallowed
            window.contentViewController = NSHostingController(rootView: SettingsView(model: model, controller: self))
            window.center()
            settingsWindow = window
        }
        refreshLoginStatus()
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func settingsClosed(_ notification: Notification) {
        if let window = notification.object as? NSWindow, window === settingsWindow, recording {
            cancelRecording()
        }
    }

    func message(_ title: String, details: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = details
        alert.addButton(withTitle: String(localized: "OK"))
        present(alert)
    }

    func confirmation(_ title: String, details: String, verb: String, action: @escaping () -> Void) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = details
        alert.addButton(withTitle: verb)
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.buttons[0].keyEquivalent = ""
        alert.buttons[1].keyEquivalent = "\r"
        present(alert) { response in if response == .alertFirstButtonReturn { action() } }
    }

    private func present(_ alert: NSAlert, completion: ((NSApplication.ModalResponse) -> Void)? = nil) {
        if let window = NSApp.keyWindow, window.attachedSheet == nil, window !== alert.window {
            alert.beginSheetModal(for: window) { response in completion?(response) }
        } else {
            NSApp.activate()
            let response = alert.runModal()
            completion?(response)
        }
    }

    func promptNewFolder(members: [String], onCreated: (() -> Void)? = nil) {
        prompt(title: String(localized: "New Folder"), name: String(localized: "New Folder"), reset: false) { name in
            guard let name else { return }
            self.model.editOrganization { _ = $0.createFolder(name: name, members: members) }
            onCreated?()
        }
    }

    func revealForDock(_ apps: [InstalledApp]) {
        let paths = apps.map(\.url).filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !paths.isEmpty else {
            message(String(localized: "Applications Missing"), details: RemovalProblem.missing.localizedDescription)
            model.refresh()
            return
        }
        dismiss(restore: false, animated: false)
        NSWorkspace.shared.activateFileViewerSelecting(paths)
    }

    func dockDragChanged(_ dragging: Bool, performedDrop: Bool) {
        draggingToDock = dragging
        if dragging {
            launcher.level = .normal
        } else if performedDrop || !NSApp.isActive {
            yieldLauncher()
        } else {
            launcher.level = overlayLevel
        }
    }

    func reorganizeLayout() {
        confirmation(String(localized: "Reorganize Layout?"),
                     details: String(localized: "This fills empty slots and keeps your current app and folder order."),
                     verb: String(localized: "Reorganize")) {
            self.model.editOrganization { $0.compact() }
        }
    }

    func promptRename(_ app: InstalledApp) {
        prompt(title: String(localized: "Rename Application"), name: model.name(app),
               reset: model.state.organization.apps[app.id]?.nameOverride != nil) { self.model.rename(app, $0) }
    }

    func promptRename(_ folder: AppFolder) {
        prompt(title: String(localized: "Rename Folder"), name: folder.name, reset: false) {
            if let name = $0 { self.model.renameFolder(folder.id, name) }
        }
    }

    private func prompt(title: String, name: String, reset: Bool, apply: @escaping (String?) -> Void) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = String(localized: "Choose a name to display in PrismLauncher.")
        alert.addButton(withTitle: String(localized: "Save"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        if reset { alert.addButton(withTitle: String(localized: "Reset Name")) }
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 290, height: 24))
        field.stringValue = name
        field.placeholderString = String(localized: "Display Name")
        alert.accessoryView = field
        alert.layout()
        alert.window.initialFirstResponder = field
        present(alert) { [weak self] response in
            if response == .alertThirdButtonReturn && reset { apply(nil); return }
            guard response == .alertFirstButtonReturn else { return }
            let value = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty else {
                self?.message(String(localized: "Name Required"), details: String(localized: "Enter a display name to save this change."))
                return
            }
            apply(value)
        }
    }

    func showInfo(_ app: InstalledApp) {
        let details = [app.name, app.path, app.bundleID, app.version.map { String(localized: "Version \($0)") }]
            .compactMap { $0 }.joined(separator: "\n")
        message(model.name(app), details: details)
    }

    func showRemoval(_ apps: [InstalledApp]) {
        guard !apps.isEmpty, removalWindow == nil else { return }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 568, height: 408),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.title = String(localized: "Review Applications for Removal")
        window.isReleasedWhenClosed = false
        let parent = NSApp.keyWindow
        removalWindow = window
        let removal = RemovalSession(apps: apps, roots: model.roots)
        window.contentViewController = NSHostingController(rootView: RemovalView(session: removal, controller: self) {
            if let parent, window.sheetParent === parent { parent.endSheet(window) }
            window.orderOut(nil)
            self.removalWindow = nil
            self.model.refresh()
        })
        if let parent, parent.attachedSheet == nil { parent.beginSheet(window) }
        else { window.center(); window.makeKeyAndOrderFront(nil) }
    }

    func refreshLoginStatus() { loginStatus = SMAppService.mainApp.status }

    func setLoginItem(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            refreshLoginStatus()
            if loginStatus == .requiresApproval {
                message(String(localized: "Login Item Approval Required"),
                        details: String(localized: "Allow PrismLauncher under Login Items in System Settings."))
            }
        } catch {
            refreshLoginStatus()
            message(String(localized: "Could Not Change Start at Login"), details: error.localizedDescription)
        }
    }

    func beginRecording() {
        if recording { cancelRecording(); return }
        shortcuts.unregister()
        recordingError = nil
        recording = true
    }

    func cancelRecording() {
        recording = false
        configureShortcuts()
    }

    func clearShortcut() {
        recording = false
        recordingError = nil
        model.preference(\.shortcut, nil)
        configureShortcuts()
    }

    private func record(_ event: NSEvent) {
        if event.keyCode == 53 { cancelRecording(); return }
        guard !event.isARepeat else { return }
        guard let shortcut = Shortcut(event: event) else {
            recordingError = String(localized: "Use Command, Option, or Control with a key, or choose a function key.")
            return
        }
        if shortcut == .f4, model.preferences.enableF4 {
            recordingError = String(localized: "F4 is already assigned to the System F4 Key toggle.")
            return
        }
        let status = shortcuts.register(shortcut, slot: 1)
        guard status == 0 else {
            recordingError = String(localized: "This shortcut is unavailable (macOS error \(status)). Try another combination.")
            return
        }
        recording = false
        recordingError = nil
        model.preference(\.shortcut, shortcut)
        configureShortcuts()
    }

    private func configureShortcuts() {
        guard !recording, validationDirectory == nil else { return }
        shortcuts.unregister()
        if let shortcut = model.preferences.shortcut {
            let status = shortcuts.register(shortcut, slot: 1)
            hotkeyStatus = status == 0 ? String(localized: "Registered")
                : String(localized: "Unavailable (macOS error \(status))")
        } else { hotkeyStatus = String(localized: "Off") }
        if model.preferences.enableF4 {
            let status = model.preferences.shortcut == .f4 ? OSStatus(-1) : shortcuts.register(.f4, slot: 2)
            f4Status = status == 0 ? String(localized: "Registered. The hardware key may require Fn–F4.")
                : String(localized: "F4 could not be registered.")
        } else { f4Status = String(localized: "Off") }
    }

    private func configureGestures() {
        guard validationDirectory == nil else { return }
        let corner = model.preferences.hotCorner ?? .off
        gestures.configure(pinch: model.preferences.pinch, corner: corner)
        gestureStatus = model.preferences.pinch == .globalModified
            ? (gestures.globalPinchRegistered ? String(localized: "Listening for public pinch events delivered by macOS. The foreground app can also receive the gesture.")
               : String(localized: "macOS could not start the global gesture monitor."))
            : String(localized: "Pinch gestures are optional. macOS reserves the system four- or five-finger gesture.")
        cornerStatus = corner == .off ? String(localized: "Off")
            : gestures.cornerRegistered ? String(localized: "Active in PrismLauncher while the app is running.")
            : String(localized: "macOS could not start the pointer monitor.")
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        if recording, event.type == .keyDown, settingsWindow?.isKeyWindow == true {
            record(event)
            return nil
        }
        guard launcher.isKeyWindow, launcher.attachedSheet == nil, removalWindow == nil, !draggingToDock else { return event }
        switch event.type {
        case .keyDown: return handleKey(event)
        case .scrollWheel:
            if pointerDrag.isPaging { return nil }
            if let pagingWidth, routePageScroll(event, width: pagingWidth) { return nil }
        case .swipe:
            if pointerDrag.isPaging { return nil }
            if pagingWidth != nil, abs(event.deltaX) > abs(event.deltaY) {
                sendPageScroll(pageScroll.discreteSwipe(event.deltaX, time: event.timestamp))
                return nil
            }
        case .magnify:
            if model.preferences.pinch != .off {
                if event.phase == .began || event.phase == .ended || event.phase == .cancelled { pinchTravel = 0 }
                pinchTravel += event.magnification
                if pinchTravel > 0.35 { pinchTravel = 0; navigation.send(.escape) }
            }
        default: break
        }
        return event
    }

    func configurePaging(width: CGFloat?) {
        guard pagingWidth != width else { return }
        pagingWidth = width
        pointerDrag = PagePointerDrag()
        pointerRegion = nil
        cancelPageScroll()
        navigation.send(.pageDrag(0))
    }

    func trackEmptySpace(_ translation: CGSize, region: UUID) {
        guard pagingWidth != nil, launcher.isKeyWindow, surface.isPresented else { return }
        if pointerRegion == nil { pointerRegion = region }
        guard pointerRegion == region else { return }
        let wasPaging = pointerDrag.isPaging
        if let points = pointerDrag.travel(x: translation.width, y: translation.height) {
            if !wasPaging { cancelPageScroll() }
            navigation.send(.pageDrag(points))
        }
    }

    func finishEmptySpace(_ translation: CGSize, predicted: CGSize, region: UUID) -> Bool {
        guard let pagingWidth, surface.isPresented, pointerRegion == nil || pointerRegion == region else { return false }
        pointerRegion = nil
        switch pointerDrag.finish(x: translation.width, y: translation.height,
                                  predictedX: predicted.width, viewportWidth: pagingWidth) {
        case .click: return true
        case .ignore: return false
        case .snap(let direction):
            navigation.send(.pageSnap(direction))
            return false
        }
    }

    func cancelEmptySpace(region: UUID) {
        guard pointerRegion == region else { return }
        pointerRegion = nil
        if pointerDrag.isPaging { navigation.send(.pageSnap(0)) }
        pointerDrag = PagePointerDrag()
    }

    func turnPageAtDragEdge(_ direction: Int) {
        guard pagingWidth != nil, surface.isPresented else { return }
        navigation.send(.pageHorizontal(direction))
    }

    func cancelPageScroll() {
        pageScrollIdle?.cancel()
        pageScrollIdle = nil
        pageScrollDeadline = nil
        pageScroll.reset()
    }

    private func routePageScroll(_ event: NSEvent, width: CGFloat) -> Bool {
        let phase: PageScrollTracker.Phase
        if event.phase.contains(.cancelled) { phase = .cancelled }
        else if event.phase.contains(.ended) { phase = .ended }
        else if event.phase.contains(.began) { phase = .began }
        else if event.phase.contains(.changed) { phase = .changed }
        else if event.phase.contains(.mayBegin) { return false }
        else { phase = .none }

        let input = PageScrollTracker.Event(x: event.scrollingDeltaX, y: event.scrollingDeltaY,
                                             time: event.timestamp, phase: phase,
                                             precise: event.hasPreciseScrollingDeltas,
                                             momentum: !event.momentumPhase.isEmpty)
        let action = pageScroll.update(input, viewportWidth: width)
        if action.settleWhenIdle {
            schedulePageScrollSettle(time: input.time, width: width)
        }
        sendPageScroll(action)
        return action != .passThrough
    }

    private func schedulePageScrollSettle(time: TimeInterval, width: CGFloat) {
        let clock = ContinuousClock()
        pageScrollDeadline = clock.now.advanced(by: .milliseconds(94))
        pageScrollEndTime = time + 0.094
        // A phaseless mouse wheel burst only needs one pending timer.
        guard pageScrollIdle == nil else { return }
        pageScrollIdle = Task { @MainActor [weak self] in
            while let deadline = self?.pageScrollDeadline {
                try? await clock.sleep(until: deadline)
                guard let self, !Task.isCancelled else { return }
                guard deadline == pageScrollDeadline else { continue }
                pageScrollIdle = nil
                pageScrollDeadline = nil
                sendPageScroll(pageScroll.finish(time: pageScrollEndTime, viewportWidth: width))
                return
            }
        }
    }

    private func sendPageScroll(_ action: PageScrollTracker.Action) {
        switch action {
        case .track(let points, _): navigation.send(.pageDrag(points))
        case .snap(let delta): navigation.send(.pageSnap(delta))
        case .passThrough, .consume, .settle: break
        }
    }

    private func handleKey(_ event: NSEvent) -> NSEvent? {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let editor = launcher.firstResponder as? NSTextView
        if editor?.hasMarkedText() == true { return event }
        let command: LauncherKey?
        if flags == .command, event.charactersIgnoringModifiers == "," {
            showSettings()
            return nil
        }
        if flags == .command, editor == nil, pagingWidth != nil, event.keyCode == 123 || event.keyCode == 124 {
            navigation.send(.pageHorizontal(event.keyCode == 123 ? -1 : 1))
            return nil
        }
        if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "f" { command = .search }
        else if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "a", editor == nil { command = .selectAll }
        else if !flags.intersection([.command, .option, .control]).isEmpty { return event }
        else {
            switch event.keyCode {
            case 53: command = .escape
            case 36, 76: command = .open
            case 123 where editor == nil: command = .step(-1, 0, flags.contains(.shift))
            case 124 where editor == nil: command = .step(1, 0, flags.contains(.shift))
            case 125: command = .step(0, 1, flags.contains(.shift))
            case 126: command = .step(0, -1, flags.contains(.shift))
            case 116 where editor == nil: command = .page(-1)
            case 121 where editor == nil: command = .page(1)
            default:
                if editor == nil, let characters = event.characters, !characters.isEmpty,
                   characters.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) && !(0xF700...0xF8FF).contains($0.value) }) {
                    command = .type(characters)
                } else {
                    command = nil
                }
            }
        }
        guard let command else { return event }
        navigation.send(command)
        return nil
    }

    func checkForUpdates() {
        guard !checkingUpdates else { return }
        let repository = self.repository
        guard !repository.isEmpty else {
            updateStatus = UpdateFailure.invalidRepository.localizedDescription
            message(String(localized: "Update Checks Unavailable"), details: updateStatus)
            return
        }
        checkingUpdates = true
        updateStatus = String(localized: "Checking GitHub…")
        Task {
            defer { checkingUpdates = false }
            do {
                let release = try await Updates.latest(repository: repository,
                                                       includePrereleases: ReleaseVersion(version)?.prerelease.isEmpty == false)
                if let latest = ReleaseVersion(release.tag_name), let current = ReleaseVersion(version), latest > current {
                    updateStatus = String(localized: "Version \(release.tag_name) is available.")
                    let alert = NSAlert()
                    alert.messageText = updateStatus
                    alert.informativeText = String(localized: "Open GitHub to review the release notes and download the update.")
                    alert.addButton(withTitle: String(localized: "Open GitHub Release"))
                    alert.addButton(withTitle: String(localized: "Close"))
                    present(alert) { if $0 == .alertFirstButtonReturn { NSWorkspace.shared.open(release.html_url) } }
                } else {
                    updateStatus = String(localized: "PrismLauncher is up to date.")
                    message(String(localized: "No Update Available"), details: updateStatus)
                }
            } catch {
                updateStatus = error.localizedDescription
                message(String(localized: "Could Not Check for Updates"), details: updateStatus)
            }
        }
    }

    private func preferencesChanged(_ old: Preferences, _ new: Preferences) {
        guard ready else { return }
        if old.iconStyle != new.iconStyle || old.appearance != new.appearance { applyAppearance() }
        if old.showMenuBar != new.showMenuBar { updateStatusItem() }
        if old.shortcut != new.shortcut || old.enableF4 != new.enableF4 { configureShortcuts() }
        if old.pinch != new.pinch || old.hotCorner != new.hotCorner { configureGestures() }
    }

    private func applyAppearance() {
        let style = model.preferences.iconStyle
        brandImage = NSImage(named: style.asset) ?? NSImage(systemSymbolName: "triangle", accessibilityDescription: nil) ?? NSImage()
        NSApp.applicationIconImage = brandImage
        let tile = NSApp.dockTile
        let iconView = tile.contentView as? NSImageView ?? NSImageView(frame: NSRect(origin: .zero, size: tile.size))
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.image = brandImage
        if tile.contentView !== iconView { tile.contentView = iconView }
        tile.display()
        switch model.preferences.appearance {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

#if DEBUG
private extension AppController {
    func runValidation(in directory: URL) {
        Task {
            var results = [String]()
            func check(_ label: String, _ passed: Bool) {
                results.append("\(passed ? "PASS" : "FAIL") \(label)")
            }
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                for _ in 0..<80 {
                    if !model.scanning && !model.applications.isEmpty { break }
                    try await Task.sleep(for: .milliseconds(100))
                }
                check("launcher starts closed", !launcher.isVisible)
                let previousIcon = model.preferences.iconStyle
                var artwork = Set<Data>()
                for choice in IconStyle.allCases {
                    model.preference(\.iconStyle, choice)
                    let image = NSImage(named: choice.asset)
                    let dockImage = (NSApp.dockTile.contentView as? NSImageView)?.image
                    let applied = brandImage === dockImage && brandImage.tiffRepresentation == image?.tiffRepresentation
                    check("Dock and app icon apply \(choice.title)", image?.isValid == true && applied)
                    if let data = image?.tiffRepresentation { artwork.insert(data) }
                }
                check("four distinct icon assets", artwork.count == 4)
                model.preference(\.iconStyle, previousIcon)
                check("running as a regular Dock application", NSApp.activationPolicy() == .regular)
                _ = applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
                check("Dock reopen presents launcher", launcher.isVisible)
                check("Dock reopen covers its entire display", launcher.frame == launcher.screen?.frame)
                _ = applicationShouldHandleReopen(NSApp, hasVisibleWindows: true)
                check("second Dock reopen dismisses launcher", !surface.isPresented)
                dismiss(restore: false, animated: false)
                model.editPreferences {
                    $0.backdrop = .wallpaper
                    $0.blurWallpaper = false
                    $0.appearance = .dark
                }
                check("menu-bar button has a direct action", statusItem?.button?.action != nil && statusItem?.menu == nil)
                statusItem?.button?.performClick(nil)
                check("native launcher window", launcher.isVisible && launcher.contentView != nil)
                check("launcher sits above the menu bar and Dock", launcher.level > .statusBar
                      && launcher.level.rawValue > Int(CGWindowLevelForKey(.dockWindow)))
                check("launcher covers its entire display including the Dock", launcher.screen?.frame == launcher.frame)
                check("launcher joins Spaces", launcher.collectionBehavior.contains(.canJoinAllSpaces))
                try await Task.sleep(for: .milliseconds(400))
                check("launcher remains visible and accepts keyboard input", launcher.isVisible && launcher.isKeyWindow)
                // The capture can run under a background test host that does not yield desktop focus.
                capturingPreviews = true
                if !surface.isPresented {
                    stopAwaitingActivation()
                    if let screen = NSScreen.main { updateFrame(on: screen) }
                    launcher.orderFrontRegardless()
                    withAnimation(nil) { surface.isPresented = true }
                    try await Task.sleep(for: .milliseconds(180))
                }
                for test in validateWheelEvents() { check(test.name, test.passed) }
                let count = model.applications.count
                check("discovered installed applications", count > 0)
                if let app = model.applications.first {
                    check("case-insensitive application search", model.search(app.name.uppercased()).contains(app))
                    check("missing search result", model.search("zzqkv-absent-pv000").isEmpty)
                    let image = await model.icons.image(for: app)
                    check("application icon", image.isValid)
                }
                let unique = Shortcut(keyCode: 80, modifiers: 0x1900, key: "F19")
                let registration = shortcuts.register(unique, slot: 42)
                check("global shortcut registration (OSStatus \(registration))", registration == 0)
                shortcuts.unregister()
                for app in model.applications { _ = await model.icons.image(for: app) }
                try await Task.sleep(for: .milliseconds(230))
                await saveWindowPreview(launcher, to: directory.appendingPathComponent("Launcher.png"))

                if let folder = model.state.organization.folders.first {
                    navigation.send(.revealFolder(folder.id))
                    try await Task.sleep(for: .milliseconds(420))
                    await saveWindowPreview(launcher, to: directory.appendingPathComponent("Folder.png"))
                    navigation.send(.escape)
                }

                navigation.send(.type("photo"))
                try await Task.sleep(for: .milliseconds(350))
                await saveWindowPreview(launcher, to: directory.appendingPathComponent("Search.png"))
                navigation.send(.escape)
                model.preference(\.showMenuBar, false)
                check("optional menu-bar icon can be hidden", statusItem == nil)
                model.preference(\.showMenuBar, true)
                check("optional menu-bar icon can be restored", statusItem != nil)
                for tab in SettingsTab.allCases {
                    showSettings(tab: tab)
                    try await Task.sleep(for: .milliseconds(250))
                    check("\(tab.rawValue) settings", settingsWindow?.isVisible == true && settingsTab == tab)
                    if tab == .interface || tab == .general || tab == .apps, let settingsWindow {
                        await saveWindowPreview(settingsWindow, to: directory.appendingPathComponent("Settings-\(tab.rawValue).png"))
                    }
                }

                if let app = model.applications.first {
                    showRemoval([app])
                    try await Task.sleep(for: .milliseconds(400))
                    check("removal review displayed", removalWindow?.isVisible == true)
                    if let removalWindow {
                        await saveWindowPreview(removalWindow, to: directory.appendingPathComponent("Removal.png"))
                        removalWindow.sheetParent?.endSheet(removalWindow)
                        removalWindow.orderOut(nil)
                        self.removalWindow = nil
                    }
                }
                model.stop()
                let text = "Discovered apps: \(count)\n" + results.joined(separator: "\n") + "\n"
                try text.write(to: directory.appendingPathComponent("results.txt"), atomically: true, encoding: .utf8)
                print(text)
            } catch {
                let text = "FAIL validation: \(error.localizedDescription)\n"
                try? text.write(to: directory.appendingPathComponent("results.txt"), atomically: true, encoding: .utf8)
                print(text)
            }
            NSApp.terminate(nil)
        }
    }

    func validateWheelEvents() -> [(name: String, passed: Bool)] {
        guard let pagingWidth else { return [("wheel event routing available", false)] }
        var steps = [Int]()
        let listener = navigation.sink { key in
            if case .pageSnap(let direction) = key { steps.append(direction) }
        }
        defer { listener.cancel() }

        // Convert native wheel packets to AppKit events without posting desktop input.
        func route(horizontal: Int32, vertical: Int32, at timestamp: UInt64) -> Bool {
            guard let packet = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2,
                                       wheel1: vertical, wheel2: horizontal, wheel3: 0) else { return false }
            packet.timestamp = timestamp
            guard let event = NSEvent(cgEvent: packet) else { return false }
            return routePageScroll(event, width: pagingWidth)
        }

        let time = UInt64(ProcessInfo.processInfo.systemUptime * 1_000_000_000)
        let horizontal = route(horizontal: -3, vertical: 0, at: time) && steps == [1]
        let duplicate = route(horizontal: -1, vertical: 0, at: time + 20_000_000) && steps == [1]
        let vertical = route(horizontal: 0, vertical: 3, at: time + 240_000_000) && steps == [1, -1]
        return [("horizontal AppKit wheel moves exactly one page", horizontal),
                ("wheel debounce suppresses the duplicate packet", duplicate),
                ("vertical AppKit wheel moves exactly one page", vertical)]
    }

    func saveWindowPreview(_ window: NSWindow, to url: URL) async {
        if #available(macOS 14.4, *) {
            do {
                let content = try await SCShareableContent.currentProcess
                if let target = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) {
                    let filter = SCContentFilter(desktopIndependentWindow: target)
                    let configuration = SCStreamConfiguration()
                    configuration.width = Int(window.frame.width * window.backingScaleFactor)
                    configuration.height = Int(window.frame.height * window.backingScaleFactor)
                    configuration.ignoreShadowsSingleWindow = true
                    let capture = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
                    try NSBitmapImageRep(cgImage: capture).representation(using: .png, properties: [:])?.write(to: url)
                    return
                }
            } catch {
                NSLog("PrismLauncher window capture fell back to view rendering: %@", error.localizedDescription)
            }
        }
        guard let view = window.contentView, view.bounds.width > 0, view.bounds.height > 0 else { return }
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
    }
}
#endif
