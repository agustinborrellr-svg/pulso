import XCTest
import PulseStore
@testable import PulseAnalytics

/// Calibration aid for the pace of ageing: replays The Pulse week by week from an export folder of the original app
/// (`PULSO_WHOOP_DIR`) and prints `PACEWEEK` lines (age, difference, Σ recent − long years of paired habits, pace).
final class PaceReplayTests: XCTestCase {
    func testPaceByWeek() throws {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["PULSO_WHOOP_DIR"] else { throw XCTSkip("PULSO_WHOOP_DIR not set") }
        let names = try FileManager.default.contentsOfDirectory(atPath: dir).filter { $0.hasSuffix(".csv") }
        let files = try names.map { WhoopExport.File(name: $0, text: try String(contentsOfFile: dir + "/" + $0, encoding: .utf8)) }
        let bundle = WhoopExport.read(files)
        var profile = Profile()
        profile.birthYear = Int(env["PULSO_BIRTH_YEAR"] ?? "2001") ?? 2001
        profile.sex = .male
        var week = env["PULSO_FIRST_WEEK"] ?? "2026-08-30"
        let last = env["PULSO_LAST_WEEK"] ?? "2026-12-13"
        while week <= last {
            let r = PulseAge.compute(days: bundle.days, profile: profile, today: week, workouts: bundle.workouts)
            var diff = 0.0
            var parts: [String] = []
            for it in r.items {
                if let y = it.years, let ry = it.recentYears {
                    diff += ry - y
                    parts.append("\(it.key)=\(String(format: "%.2f", y))/\(String(format: "%.2f", ry))")
                }
            }
            func f(_ x: Double?) -> String { x.map { String(format: "%.3f", $0) } ?? "nan" }
            print("PACEWEEK \(week) age \(f(r.age)) pulse \(f(r.pulseAge)) diff \(f(r.difference)) paired \(f(diff)) pace \(f(r.pace)) \(parts.joined(separator: " "))")
            week = DayKey.shift(week, days: 7)
        }
    }
}
