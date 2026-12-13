import XCTest
import PulseStore
import WhoopProtocol
@testable import PulseAnalytics

final class SleepConfidenceNapTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Madrid")!
        return c
    }()

    func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Int {
        Int(cal.date(from: DateComponents(year: 2026, month: 10, day: d, hour: h, minute: m))!.timeIntervalSince1970)
    }

    /// Demo history up to the evening of the 25th, then a night 23:30–07:30 and a day on the 26th with
    /// optional daytime sleep, viewed at 22:00.
    func scenario(daySleep: ClosedRange<Int>?, poorNight: Bool = false, decision: SleepDecision.Kind? = nil,
                  sofa: ClosedRange<Int>? = nil, manualNap: ClosedRange<Int>? = nil,
                  tv: ClosedRange<Int>? = nil, tvStrapFlag: Bool = false) throws -> (PulseDatabase, [DaySummary]) {
        let db = try PulseDatabase(path: NSTemporaryDirectory() + "pulso-naps-\(UUID().uuidString).sqlite")
        let evening = cal.date(from: DateComponents(year: 2026, month: 10, day: 25, hour: 20))!
        _ = try DemoData.populate(db: db, days: 10, now: evening, calendar: cal, keepRawDays: nil)
        var strap = DemoData.Strap(rng: DemoData.RNG(state: 21))
        var out: [HistorySample] = []
        let bed = at(25, 23, 30), wake = at(26, 7, 30)
        for t in Int(evening.timeIntervalSince1970)..<at(26, 22) {
            if t >= bed && t < wake {
                let minute = (t - bed) / 60, pos = minute % 90
                let stage = minute < 10 ? 0 : (pos < 20 && minute < 270 ? 2 : (pos >= 70 ? 3 : 1))
                var s = stage == 0 ? strap.second(t, .awake(hr: 62, motion: 0.03))
                                   : strap.second(t, .sleep(stage: stage, baseHR: 52, rsa: 0.065, temp: 34.5))
                // A loose strap: 30 % of the minutes without a reading.
                if poorNight && minute % 10 < 3 && minute > 15 { s = HistorySample(unix: UInt32(t), recordIndex: UInt32(t), signalPoor: true, offWrist: true) }
                out.append(s)
            } else if let q = sofa, q.contains(t) {
                // Sitting still and awake: no strap sleep flag, HR only a little below the active day.
                var x = strap.second(t, .awake(hr: 66, motion: 0.008))
                x.sleepState = 1
                out.append(x)
            } else if let q = tv, q.contains(t) {
                // Lying in bed watching TV: HR close to the sleeping floor and flat, no warming, and a small
                // movement (the remote, the phone) 20 s of every 4th minute.
                let fidget = ((t - q.lowerBound) / 60) % 4 == 3 && (t - q.lowerBound) % 60 < 20
                var x = strap.second(t, .awake(hr: 55, motion: fidget ? 0.09 : 0.004))
                x.sleepState = tvStrapFlag ? 2 : 1
                out.append(x)
            } else if let d = daySleep, d.contains(t) {
                let minute = (t - d.lowerBound) / 60
                out.append(minute < 6 ? strap.second(t, .awake(hr: 64, motion: 0.03))
                                      : strap.second(t, .sleep(stage: minute % 90 < 25 ? 2 : 1, baseHR: 54, rsa: 0.06, temp: 34.4)))
            } else {
                out.append(strap.second(t, .awake(hr: 76, motion: 0.12)))
            }
        }
        try db.insert(out)
        if let decision, let d = daySleep {
            try db.saveSleepDecision(SleepDecision(start: d.lowerBound, end: d.upperBound, kind: decision))
        }
        if let m = manualNap {
            _ = try db.save(SleepSession(start: m.lowerBound, end: m.upperBound, isNap: true, manual: true))
        }
        let now = cal.date(from: DateComponents(year: 2026, month: 10, day: 26, hour: 22))!
        let days = try DayEngine(db: db, calendar: cal).recompute(fromDay: "2026-10-24", now: now)
        return (db, days)
    }

    func testNightHasConfidenceWithReasons() throws {
        let (db, days) = try scenario(daySleep: nil)
        let d = try XCTUnwrap(days.first { $0.day == "2026-10-26" })
        let s = try XCTUnwrap(db.sleep(id: try XCTUnwrap(d.sleepId)))
        let c = try XCTUnwrap(s.stageConfidence)
        print("CONF clean night: \(c.level) \(c.score) \(c.reasons)")
        XCTAssertGreaterThan(c.coverage, 0.9)
        XCTAssertNotEqual(c.level, .low)
        if c.level != .high { XCTAssertFalse(c.reasons.isEmpty, "anything below high says why") }

        let (db2, days2) = try scenario(daySleep: nil, poorNight: true)
        let d2 = try XCTUnwrap(days2.first { $0.day == "2026-10-26" })
        let s2 = try XCTUnwrap(try db2.sleep(id: try XCTUnwrap(d2.sleepId, "the night is still detected")))
        let c2 = try XCTUnwrap(s2.stageConfidence)
        print("CONF poor night: \(c2.level) \(c2.score) \(c2.reasons)")
        XCTAssertLessThan(c2.score, c.score)
        XCTAssertNotEqual(c2.level, .high)
        XCTAssertTrue(c2.reasons.contains { $0.contains("no leyó bien") })
    }

    func testShortDaytimeSleepIsANapAndLowersTomorrowsNeed() throws {
        let nap = at(26, 15)...at(26, 15, 45)
        let (db, days) = try scenario(daySleep: nap)
        let d = try XCTUnwrap(days.first { $0.day == "2026-10-26" })
        let naps = try db.sleeps(from: at(26, 10), to: at(26, 23)).filter { $0.isNap }
        XCTAssertEqual(naps.count, 1)
        XCTAssertFalse(naps[0].kindConfirmed, "not asked yet")
        XCTAssertGreaterThan(d.napMinutes ?? 0, 20)
        let noNap = try scenario(daySleep: nil).1.first { $0.day == "2026-10-26" }
        XCTAssertEqual(d.sleepMinutes ?? 0, noNap?.sleepMinutes ?? -1, accuracy: 1, "a nap doesn't add to the night")
    }

    func testLongDaytimeSleepCountsAsSleep() throws {
        let long = at(26, 14)...at(26, 17, 30)
        let (db, days) = try scenario(daySleep: long)
        let d = try XCTUnwrap(days.first { $0.day == "2026-10-26" })
        let base = try XCTUnwrap(try scenario(daySleep: nil).1.first { $0.day == "2026-10-26" })
        XCTAssertGreaterThan((d.sleepMinutes ?? 0) - (base.sleepMinutes ?? 0), 150, "3.5 h of daytime sleep adds to sleep")
        XCTAssertNil(d.napMinutes)
        XCTAssertTrue(try db.sleeps(from: at(26, 10), to: at(26, 23)).contains { !$0.isNap && $0.start >= at(26, 13) })
    }

    func testTheUsersAnswerWins() throws {
        // A 3.5 h daytime sleep the user calls a nap…
        let long = at(26, 14)...at(26, 17, 30)
        let (db, days) = try scenario(daySleep: long, decision: .nap)
        let d = try XCTUnwrap(days.first { $0.day == "2026-10-26" })
        XCTAssertGreaterThan(d.napMinutes ?? 0, 150)
        let nap = try XCTUnwrap(try db.sleeps(from: at(26, 10), to: at(26, 23)).first { $0.isNap })
        XCTAssertTrue(nap.kindConfirmed)
        // …and a 45-minute one the user calls sleep.
        let short = at(26, 15)...at(26, 15, 45)
        let (_, days2) = try scenario(daySleep: short, decision: .sleep)
        let d2 = try XCTUnwrap(days2.first { $0.day == "2026-10-26" })
        XCTAssertNil(d2.napMinutes)
        let base = try XCTUnwrap(try scenario(daySleep: nil).1.first { $0.day == "2026-10-26" })
        XCTAssertGreaterThan((d2.sleepMinutes ?? 0) - (base.sleepMinutes ?? 0), 25)
    }

    func testDecisionsMatchByOverlap() throws {
        let db = try PulseDatabase(path: NSTemporaryDirectory() + "pulso-dec-\(UUID().uuidString).sqlite")
        try db.saveSleepDecision(SleepDecision(start: 1000, end: 4600, kind: .sleep))
        XCTAssertEqual(db.sleepDecision(start: 1200, end: 4400)?.kind, .sleep, "edges moved a little on recompute")
        XCTAssertNil(db.sleepDecision(start: 5000, end: 6000))
        try db.saveSleepDecision(SleepDecision(start: 1100, end: 4500, kind: .nap))
        XCTAssertEqual(db.sleepDecisions().count, 1, "a new answer replaces the old one")
        XCTAssertEqual(db.sleepDecision(start: 1000, end: 4600)?.kind, .nap)
    }

    func testSittingStillOnTheSofaIsNotANap() throws {
        let (db, days) = try scenario(daySleep: nil, sofa: at(26, 16)...at(26, 17))
        let d = try XCTUnwrap(days.first { $0.day == "2026-10-26" })
        XCTAssertTrue(try db.sleeps(from: at(26, 10), to: at(26, 23)).isEmpty, "an hour still and awake is not sleep")
        XCTAssertNil(d.napMinutes)
    }

    func testLyingInBedWatchingTVIsNotANap() throws {
        let (db, _) = try scenario(daySleep: nil, tv: at(26, 16)...at(26, 17, 30))
        XCTAssertTrue(try db.sleeps(from: at(26, 10), to: at(26, 23)).isEmpty,
                      "90 min lying still with HR near the floor but awake is not a nap")
    }

    func testTVWithTheStrapFlagStillNeedsRealStillness() throws {
        let (db, _) = try scenario(daySleep: nil, tv: at(26, 16)...at(26, 17, 30), tvStrapFlag: true)
        XCTAssertTrue(try db.sleeps(from: at(26, 10), to: at(26, 23)).isEmpty,
                      "the strap's flag plus a low HR is not enough while you keep moving a little every few minutes")
    }

    func testNoDormiSuppressesTheDetectionForGood() throws {
        let nap = at(26, 15)...at(26, 15, 45)
        let (db, days) = try scenario(daySleep: nap, decision: .notSleep)
        let d = try XCTUnwrap(days.first { $0.day == "2026-10-26" })
        XCTAssertTrue(try db.sleeps(from: at(26, 10), to: at(26, 23)).isEmpty)
        XCTAssertNil(d.napMinutes)
    }

    func testAnEditedNapIsNeverDuplicatedByDetection() throws {
        let nap = at(26, 15)...at(26, 15, 45)
        let (db, days) = try scenario(daySleep: nap, manualNap: at(26, 14, 50)...at(26, 15, 50))
        let d = try XCTUnwrap(days.first { $0.day == "2026-10-26" })
        let naps = try db.sleeps(from: at(26, 10), to: at(26, 23))
        XCTAssertEqual(naps.count, 1)
        XCTAssertTrue(naps[0].manual)
        XCTAssertEqual(d.napMinutes ?? 0, naps[0].asleepMinutes, accuracy: 0.5, "counted once")
    }

    func testTwoNapsTheSameDayBothCount() throws {
        let (db, _) = try scenario(daySleep: at(26, 15)...at(26, 15, 45), manualNap: at(26, 11)...at(26, 11, 30))
        let naps = try db.sleeps(from: at(26, 10), to: at(26, 23)).filter(\.isNap)
        XCTAssertEqual(naps.count, 2)
        XCTAssertEqual(Set(naps.compactMap(\.id)).count, 2, "each nap has its own id")
    }

    /// Strap put on after waking, no night; the user called an evening rest "sleep". That rest became
    /// "last night" and gave a very low recovery while the real night (imported) was good.
    func testWithoutNightDataADaytimeRestNeverBecomesLastNight() throws {
        let db = try PulseDatabase(path: NSTemporaryDirectory() + "pulso-nonight-\(UUID().uuidString).sqlite")
        var strap = DemoData.Strap(rng: DemoData.RNG(state: 5))
        var out: [HistorySample] = []
        let rest = at(26, 18, 10)...at(26, 19, 1)
        for t in at(26, 13, 23)..<at(26, 23) {
            out.append(rest.contains(t) ? strap.second(t, .awake(hr: 70, motion: 0.008)) : strap.second(t, .awake(hr: 76, motion: 0.12)))
        }
        try db.insert(out)
        try db.saveSleepDecision(SleepDecision(start: rest.lowerBound, end: rest.upperBound, kind: .sleep))
        var imported = DaySummary(day: "2026-10-26")
        imported.source = "whoop"
        imported.recovery = 81
        imported.sleepStart = at(26, 1, 8)
        imported.sleepEnd = at(26, 8, 49)
        imported.sleepMinutes = 408
        try db.saveImported(imported)
        let now = cal.date(from: DateComponents(year: 2026, month: 10, day: 26, hour: 23))!
        let days = try DayEngine(db: db, calendar: cal).recompute(fromDay: "2026-10-26", now: now)
        let d = try XCTUnwrap(days.first { $0.day == "2026-10-26" })
        XCTAssertNil(d.recovery, "no night measured, no recovery computed from an evening rest")
        XCTAssertNil(d.sleepId)
        let merged = HistoryMerge.days(measured: days, imported: try db.importedDays(), profile: db.profile)
        let m = try XCTUnwrap(merged.first { $0.day == "2026-10-26" })
        XCTAssertEqual(m.recovery, 81)
        XCTAssertTrue(m.nightImported)
        XCTAssertNil(m.stressAvg, "one day of strap data is no stress baseline")
    }
}
