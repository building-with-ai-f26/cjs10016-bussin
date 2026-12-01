import XCTest
@testable import Bussin

/// How full a bus is, in words (Dec 1).
final class CrowdingTests: XCTestCase {
    func testFourLevels() {
        XCTAssertEqual(Crowding(riders: 3, capacity: 64), .empty)
        XCTAssertEqual(Crowding(riders: 23, capacity: 64), .kindOfFull, "Dec 1: 23 of 64, most seats taken")
        XCTAssertEqual(Crowding(riders: 45, capacity: 64), .crowded)
        XCTAssertEqual(Crowding(riders: 60, capacity: 64), .full)
        XCTAssertEqual(Crowding(riders: 70, capacity: 64), .full, "over capacity is still just full")
    }

    func testNoCountMeansNoLabel() {
        XCTAssertNil(Crowding(riders: nil, capacity: 64))
        XCTAssertNil(Crowding(riders: 10, capacity: nil))
        XCTAssertNil(Crowding(riders: 10, capacity: 0))
    }
}
