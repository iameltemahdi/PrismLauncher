import Foundation

struct PageScrollTracker {
    enum Phase { case none, began, changed, ended, cancelled }

    struct Event {
        let x: Double
        let y: Double
        let time: TimeInterval
        let phase: Phase
        let precise: Bool
        var momentum = false
    }

    enum Action: Equatable {
        case passThrough
        case consume
        case settle
        case track(Double, settleWhenIdle: Bool)
        case snap(Int)

        var settleWhenIdle: Bool {
            switch self {
            case .settle, .track(_, settleWhenIdle: true): return true
            default: return false
            }
        }
    }

    private enum Axis { case undecided, horizontal, vertical }
    private var axis = Axis.undecided
    private var travel = 0.0
    private var phaselessVertical = false
    private var velocity = 0.0
    private var lastMovement: TimeInterval?
    private var lastContact = -Double.infinity
    private var lastPreciseInput = -Double.infinity
    private var lastStep = -Double.infinity

    mutating func update(_ event: Event, viewportWidth: Double) -> Action {
        if event.momentum {
            return abs(event.x) > abs(event.y) || axis == .horizontal ? .consume : .passThrough
        }
        guard event.precise else {
            let delta = abs(event.x) > abs(event.y) ? event.x : event.y
            guard delta != 0 else { return .passThrough }
            guard event.time - lastStep >= 0.13 else { return .consume }
            lastStep = event.time
            return .snap(delta > 0 ? -1 : 1)
        }

        if event.phase == .cancelled {
            let wasTracking = axis == .horizontal || phaselessVertical
            reset()
            return wasTracking ? .snap(0) : .passThrough
        }
        if event.phase == .ended {
            return finish(time: event.time, viewportWidth: viewportWidth)
        }
        if event.phase == .began || (event.phase == .none && event.time - lastContact > 0.22) {
            reset()
        }
        lastContact = event.time
        lastPreciseInput = event.time

        if axis == .undecided {
            guard max(abs(event.x), abs(event.y)) >= 1.5 else { return .passThrough }
            axis = abs(event.x) > abs(event.y) ? .horizontal : .vertical
        }
        if axis == .vertical {
            // Smooth-scroll mouse drivers can send precise wheel events without a gesture phase.
            guard event.phase == .none else { return .passThrough }
            phaselessVertical = true
            travel += event.y
            return .settle
        }
        if let previous = lastMovement {
            let elapsed = max(1.0 / 240, event.time - previous)
            velocity = velocity * 0.45 + (event.x / elapsed) * 0.55
        }
        lastMovement = event.time
        travel += event.x
        return .track(travel, settleWhenIdle: event.phase == .none)
    }

    mutating func finish(time: TimeInterval, viewportWidth: Double) -> Action {
        defer { reset() }
        if phaselessVertical {
            guard abs(travel) >= 2, time - lastStep >= 0.13 else { return .consume }
            lastStep = time
            return .snap(travel > 0 ? -1 : 1)
        }
        guard axis == .horizontal else { return .passThrough }
        let threshold = max(40, min(viewportWidth * 0.19, 135))
        let recent = lastMovement.map { time - $0 <= 0.13 } ?? false
        let flicked = recent && abs(velocity) >= 580 && abs(travel) >= 24 && velocity * travel > 0
        guard abs(travel) >= threshold || flicked else { return .snap(0) }
        lastStep = time
        return .snap(travel > 0 ? -1 : 1)
    }

    mutating func discreteSwipe(_ delta: Double, time: TimeInterval) -> Action {
        guard time - lastStep >= 0.13, time - lastPreciseInput >= 0.16 else { return .consume }
        lastStep = time
        reset()
        return .snap(delta > 0 ? -1 : 1)
    }

    mutating func reset() {
        axis = .undecided
        phaselessVertical = false
        travel = 0
        velocity = 0
        lastMovement = nil
    }
}
