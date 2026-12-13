import XCTest
import PulseStore
@testable import PulseAnalytics

final class HealthDaysTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Madrid")!
        return c
    }()

    func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Int {
        Int(cal.date(from: DateComponents(year: 2026, month: 3, day: d, hour: h, minute: m))!.timeIntervalSince1970)
    }

    func testTheNightComesFromOneSourceOnly() throws {
        // The watch records stages; the phone writes a coarse "asleep" over the same night.
        let watch: [HealthDays.SleepPiece] = [
            .init(start: at(1, 23), end: at(2, 1), value: .core, source: "watch"),
            .init(start: at(2, 1), end: at(2, 2), value: .deep, source: "watch"),
            .init(start: at(2, 2), end: at(2, 2, 10), value: .awake, source: "watch"),
            .init(start: at(2, 2, 10), end: at(2, 4), value: .rem, source: "watch"),
            .init(start: at(2, 4), end: at(2, 7), value: .core, source: "watch"),
        ]
        let phone: [HealthDays.SleepPiece] = [.init(start: at(1, 23, 30), end: at(2, 6), value: .asleep, source: "phone")]
        let nights = HealthDays.nights(watch + phone, calendar: cal)
        XCTAssertEqual(nights.count, 1)
        let n = try XCTUnwrap(nights.first)
        XCTAssertEqual(n.day, "2026-03-02")
        XCTAssertEqual(n.sleepMinutes, 470, "the watch's 7 h 50 min asleep, not the watch plus the phone")
        XCTAssertEqual(n.deepMinutes, 60)
        XCTAssertEqual(n.remMinutes, 110)
        XCTAssertEqual(n.awakeMinutes, 10)
        XCTAssertEqual(n.sleepStart, at(1, 23))
    }

    func testAfternoonSleepIsNotANight() {
        let nap: [HealthDays.SleepPiece] = [.init(start: at(2, 15), end: at(2, 17), value: .asleep, source: "watch")]
        XCTAssertTrue(HealthDays.nights(nap, calendar: cal).isEmpty)
    }

    func testOnlyDaysWithoutTheStrap() throws {
        var daily = HealthDays.Daily()
        daily.steps = ["2026-03-02": 8000, "2026-03-03": 9000, "2026-03-04": 7000]
        daily.restingHR = ["2026-03-02": 55]
        var fromFile = DaySummary(day: "2026-03-04")
        fromFile.source = "fitbit"; fromFile.steps = 6500; fromFile.rhr = 58
        var earlierHealth = DaySummary(day: "2026-03-02")
        earlierHealth.source = "health"; earlierHealth.steps = 3000
        let out = HealthDays.days(nights: [], daily: daily, strapDays: ["2026-03-03"],
                                  known: ["2026-03-04": fromFile, "2026-03-02": earlierHealth])
        XCTAssertEqual(out.map(\.day), ["2026-03-02"], "a strap day is skipped and a file's day already has steps")
        XCTAssertEqual(out.first?.steps, 8000, "Health refreshes what it brought before")
        XCTAssertEqual(out.first?.rhr, 55)
    }
}
