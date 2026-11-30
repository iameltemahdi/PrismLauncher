import Foundation

struct PagePointerDrag {
    enum Completion: Equatable { case click, ignore, snap(Int) }
    private enum Axis { case undecided, horizontal, vertical }

    private var axis = Axis.undecided
    var isPaging: Bool { axis == .horizontal }

    mutating func travel(x: Double, y: Double) -> Double? {
        if axis == .undecided, hypot(x, y) >= 6 {
            axis = abs(x) >= abs(y) ? .horizontal : .vertical
        }
        return isPaging ? x : nil
    }

    mutating func finish(x: Double, y: Double, predictedX: Double, viewportWidth: Double) -> Completion {
        _ = travel(x: x, y: y)
        defer { self = Self() }
        switch axis {
        case .undecided: return .click
        case .vertical: return .ignore
        case .horizontal:
            let distance = max(50, min(viewportWidth * 0.15, 130))
            let flicked = abs(x) >= 24 && abs(predictedX) >= distance && x * predictedX > 0
            guard abs(x) >= distance || flicked else { return .snap(0) }
            return .snap(x < 0 ? 1 : -1)
        }
    }
}
