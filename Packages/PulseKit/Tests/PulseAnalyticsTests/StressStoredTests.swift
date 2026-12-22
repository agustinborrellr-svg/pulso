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
