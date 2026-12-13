import XCTest
import PulseStore
@testable import PulseAnalytics

/// Synthetic files with the names, keys and columns of real exports (see `OtherExports`); the values are invented.
final class OtherExportsTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Madrid")!
        return c
    }()

    func f(_ name: String, _ text: String) -> WhoopExport.File { WhoopExport.File(name: name, text: text) }

    func testFitbitTakeout() throws {
        let sleep = f("sleep-2023-10-08.json", """
        [{"logId":1,"dateOfSleep":"2023-11-07","startTime":"2023-11-07T01:25:30.000","endTime":"2023-11-07T08:00:30.000",
          "duration":23700000,"minutesAsleep":364,"minutesAwake":31,"timeInBed":395,"efficiency":96,"type":"stages",
          "levels":{"summary":{"deep":{"count":2,"minutes":35},"wake":{"count":28,"minutes":31},"light":{"count":26,"minutes":228},"rem":{"count":9,"minutes":101}}}},
         {"logId":2,"dateOfSleep":"2023-11-07","startTime":"2023-11-07T16:00:00.000","endTime":"2023-11-07T16:40:00.000",
          "duration":2400000,"minutesAsleep":35,"minutesAwake":5,"timeInBed":40,"efficiency":88,"type":"classic"}]
        """)
        let rhr = f("resting_heart_rate-2023-10-08.json", """
        [{"dateTime":"11/06/23 00:00:00","value":{"date":null,"value":0.0,"error":0.0}},
         {"dateTime":"11/07/23 00:00:00","value":{"date":"11/07/23","value":61.32,"error":13.8}}]
        """)
        // Per-minute steps in UTC: 23:30 UTC on the 6th is 00:30 on the 7th in Madrid.
        let steps = f("steps-2023-10-08.json", """
        [{"dateTime":"11/06/23 23:30:00","value":"20"},{"dateTime":"11/07/23 10:00:00","value":"100"},{"dateTime":"11/07/23 10:01:00","value":"0"}]
        """)
        let vo2 = f("demographic_vo2_max-2023-10-08.json", """
        [{"dateTime":"11/07/23 00:00:00","value":{"demographicVO2Max":52.28,"demographicVO2MaxError":3.0,"filteredDemographicVO2Max":51.4,"filteredDemographicVO2MaxError":1.5}}]
        """)
        let hrv = f("Daily Heart Rate Variability Summary - 2023-11-(1).csv", "timestamp,rmssd,nremhr,entropy\n2023-11-07T00:00:00,74.865,55.758,2.973\n")
        let resp = f("Daily Respiratory Rate Summary - 2023-11-07.csv", "timestamp,daily_respiratory_rate\n2023-11-07T00:00:00,14.6\n")
        let spo2 = f("Daily SpO2 - 2023-10-09-2023-12-02.csv", "timestamp,average_value,lower_bound,upper_bound\n2023-11-07T00:00:00Z,96.1,92.6,100.0\n")
        for x in [sleep, rhr, steps, vo2, hrv, resp, spo2] {
            XCTAssertEqual(OtherExports.recognise(name: x.name, text: x.text)?.source, .fitbit, x.name)
        }
        let days = OtherExports.read([sleep, rhr, steps, vo2, hrv, resp, spo2], calendar: cal)
        XCTAssertEqual(days.map(\.day), ["2023-11-07"], "the empty resting HR of the 6th is not a day")
        let d = try XCTUnwrap(days.first)
        XCTAssertEqual(d.source, "fitbit")
        XCTAssertEqual(d.sleepMinutes, 364)
        XCTAssertEqual(d.deepMinutes, 35)
        XCTAssertEqual(d.remMinutes, 101)
        XCTAssertEqual(d.napMinutes, 35, "the shorter sleep of the same date is a nap")
        XCTAssertEqual(d.sleepEfficiency ?? 0, 0.96, accuracy: 1e-9)
        XCTAssertEqual(d.sleepStart, Int(cal.date(from: DateComponents(year: 2023, month: 11, day: 7, hour: 1, minute: 25, second: 30))!.timeIntervalSince1970))
        XCTAssertEqual(d.rhr ?? 0, 61.32, accuracy: 1e-9)
        XCTAssertEqual(d.steps, 120)
        XCTAssertEqual(d.vo2max, 51.4)
        XCTAssertEqual(d.hrv ?? 0, 74.865, accuracy: 1e-9)
        XCTAssertEqual(d.respRate, 14.6)
        XCTAssertEqual(d.spo2, 96.1)
    }

    func testOuraExport() throws {
        let sleep = f("sleepmodel.csv", """
        id;average_breath;average_heart_rate;average_hrv;awake_time;bedtime_end;bedtime_start;day;deep_sleep_duration;efficiency;latency;light_sleep_duration;lowest_heart_rate;rem_sleep_duration;time_in_bed;total_sleep_duration;type
        2b1c0000-0000-4000-8000-000000000001;14.5;56.2;48;1800;2024-01-02T07:10:00+01:00;2024-01-01T23:20:00+01:00;2024-01-02;4800;87;600;14400;49;6000;28200;25200;long_sleep
        2b1c0000-0000-4000-8000-000000000002;15;60;40;300;2024-01-02T16:30:00+01:00;2024-01-02T16:00:00+01:00;2024-01-02;0;80;300;1500;55;0;1800;1500;sleep
        2b1c0000-0000-4000-8000-000000000003;15;60;40;300;2024-01-02T13:30:00+01:00;2024-01-02T13:00:00+01:00;2024-01-02;0;80;300;1500;55;0;1800;1500;rest
        """)
        let activity = f("dailyactivity.csv", "id;active_calories;day;steps\n2b1c0000-0000-4000-8000-000000000009;420;2024-01-02;9120\n")
        let oxygen = f("dailyspo2.csv", "id;day;spo2_percentage\n2b1c0000-0000-4000-8000-00000000000a;2024-01-02;{\"average\": 96.4}\n")
        for x in [sleep, activity, oxygen] {
            XCTAssertEqual(OtherExports.recognise(name: x.name, text: x.text)?.source, .oura, x.name)
        }
        let days = OtherExports.read([sleep, activity, oxygen], calendar: cal)
        let d = try XCTUnwrap(days.first { $0.day == "2024-01-02" })
        XCTAssertEqual(d.sleepMinutes, 420)
        XCTAssertEqual(d.deepMinutes, 80)
        XCTAssertEqual(d.inBedMinutes, 470)
        XCTAssertEqual(d.rhr, 49, "resting HR is the night's lowest")
        XCTAssertEqual(d.hrv, 48)
        XCTAssertEqual(d.respRate, 14.5)
        XCTAssertEqual(d.napMinutes, 25, "a `sleep` period is a nap; `rest` is not sleep")
        XCTAssertEqual(d.steps, 9120)
        XCTAssertEqual(d.spo2, 96.4)
        XCTAssertEqual(d.sleepStart, Int(ISO8601DateFormatter().date(from: "2024-01-01T22:20:00Z")!.timeIntervalSince1970))
    }

    func testOuraRecordWrappedInQuotes() {
        let rows = OuraCSV.rows("day;steps;active_calories\n\"2024-01-02;9120;400\"\n")
        XCTAssertEqual(rows.first?["steps"], "9120")
    }

    func testGarminExport() throws {
        let sleep = f("2024-01-01_2024-04-10_12345_sleepData.json", """
        [{"sleepStartTimestampGMT":"2024-01-01T22:30:00.0","sleepEndTimestampGMT":"2024-01-02T06:30:00.0","calendarDate":"2024-01-02",
          "deepSleepSeconds":5400,"lightSleepSeconds":16200,"remSleepSeconds":5400,"awakeSleepSeconds":1800,"averageRespiration":14.0}]
        """)
        let uds = f("UDSFile_2024-01-01_2024-04-10.json", """
        [{"calendarDate":"2024-01-02","totalSteps":10342,"restingHeartRate":52,"minHeartRate":47}]
        """)
        XCTAssertEqual(OtherExports.recognise(name: sleep.name, text: sleep.text)?.source, .garmin)
        XCTAssertEqual(OtherExports.recognise(name: uds.name, text: uds.text)?.source, .garmin)
        let d = try XCTUnwrap(OtherExports.read([sleep, uds], calendar: cal).first)
        XCTAssertEqual(d.day, "2024-01-02")
        XCTAssertEqual(d.sleepMinutes, 450)
        XCTAssertEqual(d.awakeMinutes, 30)
        XCTAssertEqual(d.respRate, 14)
        XCTAssertEqual(d.steps, 10342)
        XCTAssertEqual(d.rhr, 52)
        XCTAssertNil(d.hrv, "no HRV is taken where the file does not say it is RMSSD")
        XCTAssertEqual(d.sleepStart, Int(ISO8601DateFormatter().date(from: "2024-01-01T22:30:00Z")!.timeIntervalSince1970))
    }

    func testStoreFillsAnEarlierImportWithoutLosingIt() throws {
        let db = try PulseDatabase(path: NSTemporaryDirectory() + "pulso-other-\(UUID().uuidString).sqlite")
        var old = DaySummary(day: "2024-01-02")
        old.source = "whoop"; old.hrv = 60; old.rhr = 50
        try db.saveImported(old)
        var new = DaySummary(day: "2024-01-02")
        new.source = "fitbit"; new.steps = 9000; new.rhr = 52
        XCTAssertEqual(try OtherExports.store([new], in: db), 1)
        let d = try XCTUnwrap(try db.importedDays().first)
        XCTAssertEqual(d.hrv, 60, "what the new import does not bring is kept")
        XCTAssertEqual(d.steps, 9000)
        XCTAssertEqual(d.rhr, 52, "the new import wins where both have a value")
    }

    func testOnlyUsefulFilesAreUnpacked() {
        XCTAssertTrue(OtherExports.worthReading("Takeout/Fitbit/Global Export Data/sleep-2023-10-08.json"))
        XCTAssertFalse(OtherExports.worthReading("Takeout/Fitbit/Global Export Data/heart_rate-2023-10-08.json"))
        XCTAssertFalse(OtherExports.worthReading("Takeout/Fitbit/Oxygen Saturation (SpO2)/Minute SpO2 - 2023-10-09.csv"))
        XCTAssertTrue(OtherExports.worthReading("DI_CONNECT/DI-Connect-Wellness/2024-01-01_2024-04-10_1_sleepData.json"))
        XCTAssertTrue(OtherExports.worthReading("physiological_cycles.csv"))
        XCTAssertFalse(OtherExports.worthReading("README.txt"))
    }

    func testUnrelatedFilesAreNotRecognised() {
        XCTAssertNil(OtherExports.recognise(name: "notes.csv", text: "a,b\n1,2\n"))
        XCTAssertNil(OtherExports.recognise(name: "badge.json", text: "[{\"badgeType\":\"DAILY_STEPS\"}]"))
        XCTAssertNil(OtherExports.recognise(name: "physiological_cycles.csv",
                                            text: "Cycle start time,Cycle end time,Recovery score %\n"))
    }
}

/// The daytime rule on its own, minute by minute: why lying awake in bed is not taken and a real nap is.
final class DaytimeNapRuleTests: XCTestCase {
    func minute(_ i: Int, hr: Double, moving: Bool, temp: Double, flag: Bool) -> MinuteEpoch {
        MinuteEpoch(ts: i * 60, hr: hr, hrSD: 1, motion: moving ? 0.05 : 0.004, posture: 0, wornFraction: 1, poorFraction: 0,
                    strapAsleepFraction: flag ? 1 : 0, strapWakeFraction: 0, temp: temp, spo2: [], stepsDelta: 0,
                    activityClass: nil, secondsWithData: 60)
    }

    /// 20 minutes up and about, then 90 minutes lying down.
    func span(_ lying: (Int) -> MinuteEpoch) -> [MinuteEpoch] {
        (0..<20).map { minute($0, hr: 75, moving: true, temp: 33.0, flag: false) } + (20..<110).map(lying)
    }

    func testWatchingTVWithLowHeartRateIsRejected() {
        // HR near the floor but flat, small movements every 4th minute, no warming, strap says awake.
        let e = span { i in self.minute(i, hr: 55, moving: i % 4 == 3, temp: 33.0, flag: false) }
        let block = SleepDetector.Block(startIndex: 20, endIndex: 109)
        let ev = SleepDetector.daytimeEvidence(e, block: block, stillThreshold: 0.02, hrFloor: 52)
        XCTAssertTrue(ev.hrNearFloor)
        XCTAssertFalse(ev.onsetChange)
        XCTAssertLessThan(ev.stillShare, SleepDetector.daytimeStillShare)
        XCTAssertFalse(SleepDetector.daytimeSleepIsPlausible(e, block: block, stillThreshold: 0.02, hrFloor: 52),
                       "the old rule took it: HR near the floor was enough")
        // Even perfectly still, one sign alone is not enough.
        let still = span { i in self.minute(i, hr: 55, moving: false, temp: 33.0, flag: false) }
        XCTAssertFalse(SleepDetector.daytimeSleepIsPlausible(still, block: block, stillThreshold: 0.02, hrFloor: 52))
    }

    func testARealNapIsTaken() {
        // HR keeps falling 62 → 53 over the first half hour and the wrist warms by 0.8 °C.
        let e = span { i in
            let k = Double(min(i - 20, 30)) / 30
            return self.minute(i, hr: 62 - 9 * k, moving: false, temp: 33.0 + 0.8 * k, flag: false)
        }
        let block = SleepDetector.Block(startIndex: 20, endIndex: 109)
        let ev = SleepDetector.daytimeEvidence(e, block: block, stillThreshold: 0.02, hrFloor: 52)
        XCTAssertTrue(ev.onsetChange)
        XCTAssertTrue(ev.hrNearFloor)
        XCTAssertTrue(SleepDetector.daytimeSleepIsPlausible(e, block: block, stillThreshold: 0.02, hrFloor: 52))
    }
}
