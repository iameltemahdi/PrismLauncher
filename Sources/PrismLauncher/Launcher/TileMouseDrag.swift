import AppKit
import SwiftUI

struct TileMouseDrag: NSViewRepresentable {
    let name: String
    let iconSize: CGFloat
    let click: () -> Void
    let press: (Bool) -> Void
    let lift: (Bool) -> Void
    let start: () -> Void
    let finish: () -> Void
    let dragImage: () -> NSImage?

    func makeNSView(context: Context) -> PointerView { PointerView() }

    func updateNSView(_ view: PointerView, context: Context) {
        view.toolTip = name
        view.iconSize = iconSize
        view.click = click
        view.press = press
        view.lift = lift
        view.start = start
        view.finish = finish
        view.dragImage = dragImage
    }

    final class PointerView: NSView, NSDraggingSource {
        var iconSize: CGFloat = 0
        var click: (() -> Void)?
        var press: ((Bool) -> Void)?
        var lift: ((Bool) -> Void)?
        var start: (() -> Void)?
        var finish: (() -> Void)?
        var dragImage: (() -> NSImage?)?
        private var origin: CGPoint?
        private var hold: Timer?

        override func hitTest(_ point: NSPoint) -> NSView? {
            switch NSApp.currentEvent?.type {
            case .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp, .scrollWheel:
                return nil
            case .leftMouseDown where NSApp.currentEvent?.modifierFlags.contains(.control) == true:
                return nil
            default:
                return super.hitTest(point)
            }
        }

        override func mouseDown(with event: NSEvent) {
            origin = convert(event.locationInWindow, from: nil)
            press?(true)
            hold?.invalidate()
            let timer = Timer(timeInterval: 0.23, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.press?(false)
                    self?.lift?(true)
                }
            }
            hold = timer
            RunLoop.main.add(timer, forMode: .common)
        }

        override func mouseDragged(with event: NSEvent) {
            guard let origin else { return }
            let point = convert(event.locationInWindow, from: nil)
            guard hypot(point.x - origin.x, point.y - origin.y) >= 5 else { return }
            clearPress()

            let pasteboard = NSPasteboardItem()
            pasteboard.setData(Data(UUID().uuidString.utf8), forType: NSPasteboard.PasteboardType(LauncherDrag.type.identifier))
            let item = NSDraggingItem(pasteboardWriter: pasteboard)
            let image = dragImage?() ?? NSImage(systemSymbolName: "app.fill", accessibilityDescription: nil)
            item.setDraggingFrame(NSRect(x: point.x - iconSize / 2, y: point.y - iconSize / 2,
                                         width: iconSize, height: iconSize), contents: image)
            start?()
            let drag = beginDraggingSession(with: [item], event: event, source: self)
            drag.animatesToStartingPositionsOnCancelOrFail = false
        }

        override func mouseUp(with event: NSEvent) {
            let clicked = origin != nil
                && bounds.contains(convert(event.locationInWindow, from: nil))
            clearPress()
            if clicked { click?() }
        }

        private func clearPress() {
            origin = nil
            hold?.invalidate()
            hold = nil
            press?(false)
            lift?(false)
        }

        func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
            finish?()
        }

        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            context == .withinApplication ? .move : []
        }
    }
}
