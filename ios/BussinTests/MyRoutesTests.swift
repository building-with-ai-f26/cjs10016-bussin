import XCTest
@testable import Bussin

/// Turning off routes you don't ride (Dec 1).
final class MyRoutesTests: XCTestCase {
    func testTogglingTurnsALetterOffThenBackOn() {
        var stored = ""
        stored = MyRoutes.toggled("W", in: stored)
        stored = MyRoutes.toggled("C", in: stored)
        XCTAssertEqual(stored, "C,W")
        XCTAssertEqual(MyRoutes.off(stored), ["C", "W"])
        stored = MyRoutes.toggled("W", in: stored)
        XCTAssertEqual(MyRoutes.off(stored), ["C"])
        XCTAssertEqual(MyRoutes.off(""), [], "nothing stored: every route is on")
    }
}
