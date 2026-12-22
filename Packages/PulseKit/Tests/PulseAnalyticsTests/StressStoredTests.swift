import XCTest
@testable import PulseAnalytics

/// Stress minutes are stored with two decimals without moving a minute to another level.
final class StressStoredTests: XCTestCase {
    func testRoundingNeverCrossesALevelEdge() {
        XCTAssertEqual(Stress.stored(1.996), 1.99, "stays medium, not high")
        XCTAssertLessThan(Stress.stored(1.996), StressAlert.threshold)
        XCTAssertEqual(Stress.stored(0.997), 0.99, "stays low")
        XCTAssertEqual(Stress.stored(2.499), 2.49)
        XCTAssertEqual(Stress.stored(2.0), 2.0)
        XCTAssertEqual(Stress.stored(1.234), 1.23)
        XCTAssertEqual(Stress.stored(1.236), 1.24, "ordinary rounding away from the edges")
        XCTAssertEqual(Stress.stored(2.004), 2.0)
    }
}

/// The strain inverse is only defined below the top of the scale.
final class StrainDomainTests: XCTestCase {
    func testInverseSaturatesAtTheTopAndSaysSo() {
        XCTAssertEqual(Strain.load(score: 21), Strain.load(score: 30))
        XCTAssertEqual(Strain.load(score: 21), 698.4, accuracy: 0.1)
        XCTAssertTrue(Strain.isSaturated(21))
        XCTAssertFalse(Strain.isSaturated(20.9))
        XCTAssertEqual(Strain.score(load: Strain.load(score: 12)), 12, accuracy: 1e-6, "round trip inside the domain")
    }
}
