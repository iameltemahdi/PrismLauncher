import XCTest
@testable import PrismCore

final class PageScrollTrackerTests: XCTestCase {
    func testPreciseSwipeTracksDistanceAndSnapsOnce() {
        var tracker = PageScrollTracker()
        XCTAssertEqual(tracker.update(.init(x: 0, y: 0, time: 1, phase: .began, precise: true), viewportWidth: 700),
                       .passThrough)
        XCTAssertEqual(tracker.update(.init(x: -65, y: 2, time: 1.04, phase: .changed, precise: true), viewportWidth: 700),
                       .track(-65, settleWhenIdle: false))
        XCTAssertEqual(tracker.update(.init(x: -72, y: 5, time: 1.08, phase: .changed, precise: true), viewportWidth: 700),
                       .track(-137, settleWhenIdle: false))
        XCTAssertEqual(tracker.update(.init(x: 0, y: 0, time: 1.09, phase: .ended, precise: true), viewportWidth: 700),
                       .snap(1))
        XCTAssertEqual(tracker.update(.init(x: -52, y: 0, time: 1.11, phase: .none, precise: true, momentum: true),
                                      viewportWidth: 700), .consume)
        XCTAssertEqual(tracker.discreteSwipe(-1, time: 1.12), .consume)
    }

    func testAxisLockAndCancellation() {
        var tracker = PageScrollTracker()
        XCTAssertEqual(tracker.update(.init(x: 2, y: 18, time: 1, phase: .began, precise: true), viewportWidth: 700),
                       .passThrough)
        XCTAssertEqual(tracker.update(.init(x: 53, y: 2, time: 1.07, phase: .changed, precise: true), viewportWidth: 700),
                       .passThrough)
        XCTAssertEqual(tracker.finish(time: 1.08, viewportWidth: 700), .passThrough)
        XCTAssertEqual(tracker.update(.init(x: 111, y: 0, time: 2, phase: .began, precise: true), viewportWidth: 700),
                       .track(111, settleWhenIdle: false))
        XCTAssertEqual(tracker.update(.init(x: 0, y: 0, time: 2.02, phase: .cancelled, precise: true), viewportWidth: 700),
                       .snap(0))
        XCTAssertEqual(tracker.finish(time: 2.04, viewportWidth: 700), .passThrough)
    }

    func testBothWheelAxesAndDuplicateEvents() {
        var tracker = PageScrollTracker()
        XCTAssertEqual(tracker.update(.init(x: 0, y: -1, time: 1, phase: .none, precise: false), viewportWidth: 700), .snap(1))
        XCTAssertEqual(tracker.update(.init(x: 0, y: -1, time: 1.02, phase: .none, precise: false), viewportWidth: 700), .consume)
        tracker.reset()
        XCTAssertEqual(tracker.update(.init(x: 2, y: 0, time: 1.2, phase: .none, precise: false), viewportWidth: 700), .snap(-1))
    }

    func testSmoothVerticalWheelSettlesOnceAndRetainsHorizontalGestureRouting() {
        var tracker = PageScrollTracker()
        XCTAssertEqual(tracker.update(.init(x: 1, y: -9, time: 1, phase: .none, precise: true), viewportWidth: 700), .settle)
        XCTAssertEqual(tracker.update(.init(x: 0, y: -16, time: 1.05, phase: .none, precise: true), viewportWidth: 700), .settle)
        XCTAssertEqual(tracker.finish(time: 1.15, viewportWidth: 700), .snap(1))
        XCTAssertEqual(tracker.update(.init(x: 0, y: -15, time: 1.16, phase: .none, precise: true, momentum: true),
                                      viewportWidth: 700), .passThrough)
        XCTAssertEqual(tracker.update(.init(x: 0, y: 4, time: 1.7, phase: .none, precise: true), viewportWidth: 700), .settle)
        XCTAssertEqual(tracker.finish(time: 1.8, viewportWidth: 700), .snap(-1))
    }

    func testPhaselessInputSettlesAndCanStartAnotherSwipe() {
        var tracker = PageScrollTracker()
        XCTAssertEqual(tracker.update(.init(x: -14, y: 0, time: 1, phase: .none, precise: true), viewportWidth: 700),
                       .track(-14, settleWhenIdle: true))
        XCTAssertEqual(tracker.finish(time: 1.1, viewportWidth: 700), .snap(0))
        XCTAssertEqual(tracker.update(.init(x: 12, y: 0, time: 2, phase: .none, precise: true), viewportWidth: 700),
                       .track(12, settleWhenIdle: true))
        XCTAssertEqual(tracker.update(.init(x: 24, y: 0, time: 2.02, phase: .none, precise: true), viewportWidth: 700),
                       .track(36, settleWhenIdle: true))
        XCTAssertEqual(tracker.finish(time: 2.115, viewportWidth: 700), .snap(-1))
    }
}
