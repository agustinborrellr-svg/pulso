import XCTest
import PulseStore
@testable import PulseAnalytics

/// Replays a real backup (`PULSO_REAL_DB=/path/copy.sqlite`) through the current engine and prints what it finds.
/// Skipped without the variable: the data is personal and never lives in the repo.
final class RealDataReplayTests: XCTestCase {
    func testReplayRealBackup() throws {
        guard let src = ProcessInfo.processInfo.environment["PULSO_REAL_DB"] else { throw XCTSkip("PULSO_REAL_DB not set") }
        let path = NSTemporaryDirectory() + "pulso-replay-\(UUID().uuidString).sqlite"
        try FileManager.default.copyItem(atPath: src, toPath: path)
        let db = try PulseDatabase(path: path)
        guard let bounds = try db.sampleBounds() else { return XCTFail("no samples") }
        let now = Date(timeIntervalSince1970: TimeInterval(bounds.last + 60))
        let days = try DayEngine(db: db).recompute(fromDay: nil, now: now)
        let clock = DateFormatter()
        clock.dateFormat = "HH:mm"
        func t(_ ts: Int?) -> String { ts.map { clock.string(from: Date(timeIntervalSince1970: TimeInterval($0))) } ?? "–" }
        for d in days {
            print("DAY \(d.day) cycle \(t(d.cycleStart))→\(t(d.cycleEnd)) recovery \(d.recovery.map { "\($0)" } ?? "nil") strain \(d.strain ?? -1) steps \(d.steps ?? -1) kcal \(Int(d.kcal ?? -1)) sleep \(d.sleepMinutes ?? -1) naps \(d.napMinutes ?? 0) stressAvg \(d.stressAvg ?? -1) high \(d.stressHighMinutes ?? -1) maxHR \(d.maxHR ?? -1)")
            func f(_ v: Double?) -> String { v.map { String(format: "%.1f", $0) } ?? "–" }
            print("NIGHT \(d.day) \(t(d.sleepStart))→\(t(d.sleepEnd)) hrv \(f(d.hrv)) rhr \(f(d.rhr)) resp \(f(d.respRate)) "
                  + "asleep \(f(d.sleepMinutes)) inBed \(f(d.inBedMinutes)) deep \(f(d.deepMinutes)) rem \(f(d.remMinutes)) "
                  + "need \(f(d.sleepNeedMinutes)) debt \(f(d.sleepDebtMinutes)) perf \(f(d.sleepPerformance.map { $0 * 100 })) "
                  + "consistency \(f(d.sleepConsistency)) eff \(f(d.sleepEfficiency.map { $0 * 100 }))")
            print("STRESS \(d.stressHourly.enumerated().compactMap { i, v in v.map { "\(i)h:\(String(format: "%.2f", $0))" } }.joined(separator: " "))")
            let sm = d.stressMinutes.compactMap { $0 }
            print("STRESSMIN \(d.day) minutes \(sm.count)/\(d.stressMinutes.count) mean \(f(Stats.mean(sm))) high \(sm.filter { $0 >= 2 }.count) "
                  + (0..<24).map { h in f(Stats.mean(d.stressMinutes.dropFirst(h * 60).prefix(60).compactMap { $0 })) }.joined(separator: " "))
            let steps = zip(d.stressMinutes, d.stressMinutes.dropFirst()).compactMap { a, b in a.flatMap { x in b.map { abs($0 - x) } } }
            print("STRESSJUMP \(d.day) meanStep \(String(format: "%.3f", Stats.mean(steps) ?? 0)) over0.5 \(steps.filter { $0 > 0.5 }.count)/\(steps.count)")
            print("SMDUMP \(d.day) \(d.stressOrigin ?? 0) " + d.stressMinutes.map { $0.map { String(format: "%.2f", $0) } ?? "" }.joined(separator: ","))
        }
        for s in try db.sleeps(from: bounds.first - 86400, to: bounds.last + 86400) {
            print("SLEEP \(t(s.start))–\(t(s.end)) nap=\(s.isNap) manual=\(s.manual) asleep=\(Int(s.asleepMinutes)) confirmed=\(s.kindConfirmed)")
            print("STAGES \(s.start) \(s.stages.map { String($0.rawValue) }.joined())")
        }
        for w in try db.workouts(from: bounds.first, to: bounds.last + 60) {
            print("WORKOUT \(t(w.start))–\(t(w.end)) \(w.sport) \(w.source) strain \(w.strain ?? -1)")
        }
        let merged = HistoryMerge.days(measured: days, imported: try db.importedDays(), profile: db.profile)
        print("VO2 " + merged.suffix(10).map { "\($0.day.suffix(5)):\($0.vo2max.map { String(format: "%.1f", $0) } ?? "–")" }.joined(separator: " "))
        if let last = merged.last { print("MERGED \(last.day) recovery \(last.recovery ?? -1) nightImported \(last.nightImported) sleep \(last.sleepMinutes ?? -1)") }
        for (label, hour) in [("next 07:00", 7), ("next 10:00", 10)] {
            let morning = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: now.addingTimeInterval(86400))!
            print("NIGHTSTATUS \(label): \(NightStatus.evaluate(now: morning, currentCycleDay: days.last?.day ?? "", recentCycleStarts: days.compactMap(\.cycleStart), lastSampleTs: bounds.last))")
        }
    }
}
