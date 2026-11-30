import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class LauncherDrag {
    static let type = UTType(exportedAs: "com.elmahditebba.prismlauncher.slot")

    private(set) var source: Slot?
    private var monitor: Timer?
    private var revision = UUID()
    private var onEnd: (() -> Void)?
    private var highlight: (UUID, () -> Void)?

    func begin(_ slot: Slot, atEdge: @escaping (Int) -> Void, pointer: @escaping () -> UnitPoint,
               onEnd: @escaping () -> Void) {
        end()
        source = slot
        revision = UUID()
        self.onEnd = onEnd
        var edge = 0
        var entered = ContinuousClock.now
        // AppKit processes the native drag in an event tracking run loop.
        let timer = Timer(timeInterval: 0.035, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard self?.source != nil else {
                    timer.invalidate()
                    return
                }
                let now = ContinuousClock.now
                let x = pointer().x
                let nextEdge = x <= 0.035 ? -1 : x >= 0.965 ? 1 : 0
                if nextEdge != edge {
                    edge = nextEdge
                    entered = now
                } else if edge != 0, now - entered >= .milliseconds(460) {
                    entered = now
                    atEdge(edge)
                }
            }
        }
        monitor = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func finishNativeDrag() {
        let completed = revision
        monitor?.invalidate()
        Task { @MainActor [weak self] in
            // SwiftUI can finish committing the drop after AppKit returns from the drag.
            try? await Task.sleep(for: .milliseconds(120))
            if let self, revision == completed { end() }
        }
    }

    func showHighlight(_ id: UUID, clear: @escaping () -> Void) {
        guard highlight?.0 != id else { return }
        clearHighlight()
        highlight = (id, clear)
    }

    func clearHighlight(_ id: UUID? = nil) {
        guard let current = highlight, id == nil || current.0 == id else { return }
        highlight = nil
        current.1()
    }

    func end() {
        monitor?.invalidate()
        monitor = nil
        source = nil
        clearHighlight()
        let finish = onEnd
        onEnd = nil
        finish?()
    }
}

struct LauncherDrop: DropDelegate {
    let session: LauncherDrag
    var accepts: (Slot) -> Bool = { _ in true }
    var update: (Slot, CGPoint) -> Void = { _, _ in }
    var exit: () -> Void = {}
    let commit: (Slot, CGPoint) -> Bool

    func validateDrop(info: DropInfo) -> Bool {
        guard let source = session.source else { return false }
        return info.hasItemsConforming(to: [LauncherDrag.type]) && accepts(source)
    }

    func dropEntered(info: DropInfo) {
        if let source = session.source, accepts(source) { update(source, info.location) }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard let source = session.source, accepts(source) else { return DropProposal(operation: .forbidden) }
        update(source, info.location)
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) { exit() }

    func performDrop(info: DropInfo) -> Bool {
        guard let source = session.source, validateDrop(info: info) else { return false }
        let moved = commit(source, info.location)
        session.end()
        return moved
    }
}

extension View {
    func launcherDrop(_ session: LauncherDrag, accepts: @escaping (Slot) -> Bool = { _ in true },
                      commit: @escaping (Slot) -> Bool) -> some View {
        onDrop(of: [LauncherDrag.type], delegate: LauncherDrop(session: session, accepts: accepts) { slot, _ in
            commit(slot)
        })
    }
}
