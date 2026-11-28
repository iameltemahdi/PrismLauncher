import AppKit
import SwiftUI

struct DockDragControl: View {
    let apps: [InstalledApp]
    let reveal: () -> Void
    let dragChanged: (Bool, Bool) -> Void

    var body: some View {
        Button(action: reveal) {
            Image(systemName: "square.and.arrow.up")
                .frame(width: 29, height: 29)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Drag Apps to Dock"))
        .accessibilityHint(Text("Activate to show the selected apps in Finder."))
        .help(Text("Drag to the system Dock. Click to show in Finder."))
        .overlay {
            DockFileDrag(apps: apps, reveal: reveal, dragChanged: dragChanged)
                .accessibilityHidden(true)
        }
    }
}

private struct DockFileDrag: NSViewRepresentable {
    let apps: [InstalledApp]
    let reveal: () -> Void
    let dragChanged: (Bool, Bool) -> Void

    func makeNSView(context: Context) -> DragView { DragView() }

    func updateNSView(_ view: DragView, context: Context) {
        view.urls = apps.map(\.url)
        view.reveal = reveal
        view.dragChanged = dragChanged
    }

    final class DragView: NSView, NSDraggingSource {
        var urls = [URL]()
        var reveal: (() -> Void)?
        var dragChanged: ((Bool, Bool) -> Void)?
        private var origin: NSPoint?
        private var dragging = false

        override func mouseDown(with event: NSEvent) {
            origin = convert(event.locationInWindow, from: nil)
        }

        override func mouseDragged(with event: NSEvent) {
            guard let origin, !dragging else { return }
            let point = convert(event.locationInWindow, from: nil)
            guard hypot(point.x - origin.x, point.y - origin.y) >= 5 else { return }

            let preview = NSImage(systemSymbolName: "app.fill", accessibilityDescription: nil) ?? NSImage()
            let files = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
            let items = files.enumerated().map { offset, url in
                let item = NSDraggingItem(pasteboardWriter: url as NSURL)
                let inset = CGFloat(min(offset, 4) * 2)
                item.setDraggingFrame(NSRect(x: point.x - 18 + inset, y: point.y - 18 - inset,
                                             width: 36, height: 36), contents: preview)
                return item
            }
            guard !items.isEmpty else { return }
            dragging = true
            dragChanged?(true, false)
            let session = beginDraggingSession(with: items, event: event, source: self)
            session.draggingFormation = .stack
            session.animatesToStartingPositionsOnCancelOrFail = false
        }

        override func mouseUp(with event: NSEvent) {
            defer { origin = nil }
            if !dragging, origin != nil, bounds.contains(convert(event.locationInWindow, from: nil)) {
                reveal?()
            }
        }

        func draggingSession(_ session: NSDraggingSession,
                             sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            context == .outsideApplication ? [.copy, .link] : []
        }

        func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint,
                             operation: NSDragOperation) {
            dragging = false
            origin = nil
            dragChanged?(false, operation != [])
        }
    }
}
