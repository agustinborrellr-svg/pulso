import XCTest
@testable import PulseIntelligence

/// The thousands grouping that replaced `Int.formatted()` (missing in Foundation on Linux) writes what iOS wrote
/// in Spanish.
final class NumFormatTests: XCTestCase {
    func testGroupedMatchesSpanishWriting() {
        XCTAssertEqual(Num.grouped(0), "0")
        XCTAssertEqual(Num.grouped(950), "950")
        XCTAssertEqual(Num.grouped(1234), "1234")
        XCTAssertEqual(Num.grouped(12345), "12.345")
        XCTAssertEqual(Num.grouped(1234567), "1.234.567")
        XCTAssertEqual(Num.grouped(-12345), "-12.345")
    }
}
