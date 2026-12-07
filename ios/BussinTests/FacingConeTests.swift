import XCTest
@testable import Bussin

final class FacingConeTests: XCTestCase {
    // MARK: Turning the short way round

    func testTurnGoesTheShortWayAcrossNorth() {
        XCTAssertEqual(FacingCone.turn(from: 350, to: 10), 20, accuracy: 0.001)
        XCTAssertEqual(FacingCone.turn(from: 10, to: 350), -20, accuracy: 0.001)
        XCTAssertEqual(FacingCone.turn(from: 90, to: 270), -180, accuracy: 0.001)
    }

    func testTurnWorksFromAnAngleThatHasGoneRoundSeveralTimes() {
        // The cone's angle keeps counting past 360 so the animation never spins the long way.
        XCTAssertEqual(FacingCone.turn(from: 725, to: 0), -5, accuracy: 0.001)
    }

    // MARK: Following the compass

    func testFirstReadingIsUsedAsIs() {
        XCTAssertEqual(FacingCone.next(shown: nil, reading: 123), 123)
    }

    func testSmallWobblesAreIgnored() {
        XCTAssertEqual(FacingCone.next(shown: 100, reading: 102), 100)
        XCTAssertEqual(FacingCone.next(shown: 100, reading: 98.5), 100)
    }

    func testARealTurnIsFollowedAllTheWay() {
        // Following all the way matters: iOS sends nothing more once you stop turning,
        // so a cone that only moved part of the way would stay pointing wrong.
        XCTAssertEqual(FacingCone.next(shown: 100, reading: 130), 130, accuracy: 0.001)
    }

    func testCrossingNorthKeepsCounting() {
        // 350 → 10 becomes 370, which draws the same as 10 but animates 20° instead of 340°.
        XCTAssertEqual(FacingCone.next(shown: 350, reading: 10), 370, accuracy: 0.001)
        XCTAssertEqual(FacingCone.next(shown: 10, reading: 350), -10, accuracy: 0.001)
    }

    // MARK: How sure the compass is

    func testAGoodCompassGetsTheNarrowCone() {
        XCTAssertEqual(FacingCone.spread(accuracy: 0), 45)
        XCTAssertEqual(FacingCone.spread(accuracy: 15), 45)
    }

    func testAnUnsureCompassGetsAWiderCone() {
        XCTAssertEqual(FacingCone.spread(accuracy: 30), 60)
        XCTAssertEqual(FacingCone.spread(accuracy: 50), 100)
    }

    func testAVeryUnsureCompassHidesTheCone() {
        XCTAssertNil(FacingCone.spread(accuracy: 51))
        XCTAssertNil(FacingCone.spread(accuracy: 180))
    }

    func testACompassThatNeedsCalibratingHidesTheCone() {
        // iOS reports a negative accuracy when the reading can't be trusted at all.
        XCTAssertNil(FacingCone.spread(accuracy: -1))
    }

    func testWidthMovesInStepsSoSmallChangesDoNotRedraw() {
        XCTAssertEqual(FacingCone.spread(accuracy: 31), FacingCone.spread(accuracy: 32))
    }

    // MARK: North on the compass, or north on the map

    func testTrueNorthIsPreferredWhenKnown() {
        XCTAssertEqual(FacingCone.reading(trueHeading: 12, magneticHeading: 25), 12)
        XCTAssertEqual(FacingCone.reading(trueHeading: -1, magneticHeading: 25), 25)
    }
}
