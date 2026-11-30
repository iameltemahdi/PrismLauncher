import XCTest
@testable import PrismCore

final class PagePointerDragTests: XCTestCase {
    func testSmallClickAndVerticalMovementNeverPage() {
        var drag = PagePointerDrag()
        XCTAssertNil(drag.travel(x: 2, y: 3))
        XCTAssertEqual(drag.finish(x: 2, y: 3, predictedX: 140, viewportWidth: 900), .click)

        XCTAssertNil(drag.travel(x: 1, y: 14))
        XCTAssertNil(drag.travel(x: -200, y: 20))
        XCTAssertEqual(drag.finish(x: -200, y: 20, predictedX: -240, viewportWidth: 900), .ignore)
    }

    func testHorizontalDragTracksAndSnapsExactlyOnePage() {
        var drag = PagePointerDrag()
        XCTAssertEqual(drag.travel(x: -22, y: 6), -22)
        XCTAssertEqual(drag.travel(x: -210, y: 200), -210)
        XCTAssertEqual(drag.finish(x: -210, y: 200, predictedX: -800, viewportWidth: 900), .snap(1))
        XCTAssertFalse(drag.isPaging)
        XCTAssertEqual(drag.finish(x: 170, y: 0, predictedX: 180, viewportWidth: 900), .snap(-1))
    }

    func testShortHorizontalDragCannotBecomeAClick() {
        var drag = PagePointerDrag()
        XCTAssertEqual(drag.travel(x: 30, y: 0), 30)
        XCTAssertEqual(drag.finish(x: 1, y: 1, predictedX: 2, viewportWidth: 900), .snap(0))
        XCTAssertEqual(drag.finish(x: -42, y: 2, predictedX: -150, viewportWidth: 900), .snap(1))
        XCTAssertEqual(drag.finish(x: 45, y: 2, predictedX: -150, viewportWidth: 900), .snap(0))
    }
}
