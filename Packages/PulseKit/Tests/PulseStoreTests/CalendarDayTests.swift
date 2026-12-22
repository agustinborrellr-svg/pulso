import XCTest
@testable import PulseStore

/// Days and weeks of the calendar, not 86 400 s blocks: the weekends the clocks change in Madrid.
final class CalendarDayTests: XCTestCase {
    private var madrid: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Madrid")!
        return c
    }

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
        madrid.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    func testDayBoundsLastTwentyThreeAndTwentyFiveHoursWhenTheClocksChange() throws {
        let spring = try XCTUnwrap(DayKey.bounds("2026-03-29", calendar: madrid))
        XCTAssertEqual(spring.end - spring.start, 23 * 3600)
        let autumn = try XCTUnwrap(DayKey.bounds("2026-10-25", calendar: madrid))
        XCTAssertEqual(autumn.end - autumn.start, 25 * 3600)
        // 23:30 on the autumn day belongs to it (a 24 h window lost it).
        let lateEvening = Int(date(2026, 10, 25, 23).timeIntervalSince1970) + 1800
        XCTAssertTrue((autumn.start..<autumn.end).contains(lateEvening))
        // 00:30 the morning after the spring day is not part of it.
        let nextMorning = Int(date(2026, 3, 30, 0).timeIntervalSince1970) + 1800
        XCTAssertFalse((spring.start..<spring.end).contains(nextMorning))
        let normal = try XCTUnwrap(DayKey.bounds("2026-06-10", calendar: madrid))
        XCTAssertEqual(normal.end - normal.start, 86_400)
    }

    func testWeeklyMeansFollowCalendarWeeksAcrossTheSpringChange() {
        // Mon 23-mar to Sun 5-apr 2026 at noon, one value per day: 1 for the first week, 2 for the second.
        let points = (0..<14).map { i in (date: date(2026, 3, 23 + i), value: i < 7 ? 1.0 : 2.0) }
        let weeks = DayKey.weeklyMeans(points, calendar: madrid)
        XCTAssertEqual(weeks.map(\.value), [1, 2], "the 8th day (after the change) starts the second week")
        XCTAssertEqual(weeks.map { DayKey.string($0.date, calendar: madrid) }, ["2026-03-26", "2026-04-02"])
    }

    func testWeeklyMeansFollowCalendarWeeksAcrossTheAutumnChange() {
        // Starting on a Wednesday: the first bucket is that partial week, then whole Monday-to-Sunday weeks.
        let points = (0..<12).map { i in (date: date(2026, 10, 21 + i, 0), value: Double(i)) }
        let weeks = DayKey.weeklyMeans(points, calendar: madrid)
        XCTAssertEqual(weeks.count, 2)
        XCTAssertEqual(weeks[0].value, 2, "Wed 21 to Sun 25 (25 h day included): 0…4")
        XCTAssertEqual(weeks[1].value, 8, "Mon 26 to Fri 30… up to Sun 1: 5…11")
    }
}
