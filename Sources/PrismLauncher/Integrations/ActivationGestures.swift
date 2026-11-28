import AppKit

@MainActor
final class ActivationGestures {
    private var pinchMonitor: Any?
    private var cornerMonitor: Any?
    private var dwell: Task<Void, Never>?
    private var candidate: NSPoint?
    private var pinchAmount: CGFloat = 0
    private var pinchFired = false
    private var selectedCorner = HotCorner.off
    var activate: (() -> Void)?
    var canActivate: (() -> Bool)?
    var globalPinchRegistered: Bool { pinchMonitor != nil }
    var cornerRegistered: Bool { cornerMonitor != nil }

    func configure(pinch: Pinch, corner: HotCorner) {
        stop()
        selectedCorner = corner
        if pinch == .globalModified {
            pinchMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.magnify]) { [weak self] event in
                MainActor.assumeIsolated { self?.handlePinch(event) }
            }
        }
        if corner != .off {
            cornerMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged]) { [weak self] _ in
                MainActor.assumeIsolated { self?.handlePointer() }
            }
        }
    }

    func stop() {
        for monitor in [pinchMonitor, cornerMonitor].compactMap({ $0 }) { NSEvent.removeMonitor(monitor) }
        pinchMonitor = nil
        cornerMonitor = nil
        dwell?.cancel()
        dwell = nil
        candidate = nil
        pinchAmount = 0
        pinchFired = false
    }

    private func handlePinch(_ event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.option, .shift, .command, .control])
        if event.phase == .began || event.phase == .ended || event.phase == .cancelled || modifiers != [.option, .shift] {
            pinchFired = false
            pinchAmount = 0
        }
        guard modifiers == [.option, .shift], !pinchFired,
              event.phase != .ended, event.phase != .cancelled else { return }
        pinchAmount += event.magnification
        if pinchAmount < -0.25, canActivate?() == true {
            pinchFired = true
            activate?()
        }
    }

    private func handlePointer() {
        let point = NSEvent.mouseLocation
        let corner = cornerPoint(at: point)
        guard corner != candidate else { return }
        candidate = corner
        dwell?.cancel()
        guard let corner, canActivate?() == true else { return }
        dwell = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(520))
            guard !Task.isCancelled, let self, cornerPoint(at: NSEvent.mouseLocation) == corner,
                  canActivate?() == true else { return }
            activate?()
        }
    }

    private func cornerPoint(at point: NSPoint) -> NSPoint? {
        guard let screen = NSScreen.screens.first(where: { $0.frame.insetBy(dx: -1, dy: -1).contains(point) })
        else { return nil }
        let frame = screen.frame
        let corner: NSPoint
        switch selectedCorner {
        case .off: return nil
        case .topLeft: corner = NSPoint(x: frame.minX, y: frame.maxY)
        case .topRight: corner = NSPoint(x: frame.maxX, y: frame.maxY)
        case .bottomLeft: corner = NSPoint(x: frame.minX, y: frame.minY)
        case .bottomRight: corner = NSPoint(x: frame.maxX, y: frame.minY)
        }
        return abs(corner.x - point.x) <= 3 && abs(corner.y - point.y) <= 3 ? corner : nil
    }
}

extension Pinch {
    var title: String {
        switch self {
        case .off: String(localized: "Off")
        case .insideLauncher: String(localized: "Pinch in Launcher")
        case .globalModified: String(localized: "Option–Shift Pinch to Open")
        }
    }
}

extension HotCorner {
    var title: String {
        switch self {
        case .off: String(localized: "Off")
        case .topLeft: String(localized: "Top Left")
        case .topRight: String(localized: "Top Right")
        case .bottomLeft: String(localized: "Bottom Left")
        case .bottomRight: String(localized: "Bottom Right")
        }
    }
}
