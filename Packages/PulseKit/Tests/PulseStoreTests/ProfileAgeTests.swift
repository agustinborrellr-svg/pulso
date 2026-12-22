import XCTest
@testable import PulseStore

/// One age: whole years are the decimal age rounded down, with the birthday taken as mid-year.
final class ProfileAgeTests: XCTestCase {
    private let cal = Calendar(identifier: .gregorian)

    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: 12))! }

    func testWholeYearsFollowTheDecimalAgeNotTheFirstOfJanuary() {
        XCTAssertEqual(Profile.decimalAge(birthYear: 2001, on: date(2026, 11, 16)), 25.38, accuracy: 0.01)
        XCTAssertEqual(Profile.decimalAge(birthYear: 2001, on: date(2026, 1, 2)), 24.5, accuracy: 0.01,
                       "on 2 January the year has barely started: 24, not 25")
        XCTAssertEqual(Profile.decimalAge(birthYear: 2001, on: date(2026, 7, 2)), 25.0, accuracy: 0.01)
        var p = Profile()
        p.birthYear = 1990
        XCTAssertEqual(p.age, Int(p.decimalAge().rounded(.down)))
        p.birthYear = 2030
        XCTAssertEqual(p.decimalAge(on: date(2026, 6, 1)), 12, "clamped like before")
    }
}
