import XCTest
import PulseStore
@testable import PulseAnalytics

/// Night HRV against the original app, from the app's per-second CSV export (`unix,fc,rr_ms,…`, R-R separated by
/// spaces) and a nights file (`start,end,day,hrv` of the original). Skipped without both. Prints `HRVNIGHT` lines.
final class HRVReplayTests: XCTestCase {
    func testNightHRVVariants() throws {
        let env = ProcessInfo.processInfo.environment
        guard let secs = env["PULSO_SECONDS_CSV"], let nightsPath = env["PULSO_NIGHTS_CSV"] else {
            throw XCTSkip("PULSO_SECONDS_CSV / PULSO_NIGHTS_CSV not set")
        }
        var samples: [Sample] = []
        let text = try String(contentsOfFile: secs, encoding: .utf8)
        for line in text.split(whereSeparator: \.isNewline).dropFirst() {
            let c = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            guard c.count >= 15, let ts = Int(c[0]) else { continue }
            var s = Sample(ts: ts, hr: Int(c[1]), rr: c[2].split(separator: " ").compactMap { Int($0) })
            s.gx = Double(c[3]); s.gy = Double(c[4]); s.gz = Double(c[5]); s.dyn = Double(c[6]); s.temp = Double(c[7])
            s.spo2 = Double(c[8]).map { Int($0) }
            s.steps = Int(c[9]); s.activity = Int(c[10]); s.sleepState = Int(c[11]); s.quality = Int(c[12])
            s.poor = c[13] == "1"; s.off = c[14] == "1"
            samples.append(s)
        }
        let nights = try String(contentsOfFile: nightsPath, encoding: .utf8).split(whereSeparator: \.isNewline).compactMap { l -> (Int, Int, String, Double)? in
            let c = l.split(separator: ",").map(String.init)
            guard c.count == 4, let a = Int(c[0]), let b = Int(c[1]), let h = Double(c[3]) else { return nil }
            return (a, b, c[2], h)
        }
        for (start, end, day, ref) in nights {
            let s = SleepAnalyzer.analyze(samples: samples, start: start, end: end, isNap: false, manual: false)
            let inRange = Epochs.slice(samples, from: start, to: end)
            let flat = SleepAnalyzer.nightHRVWindows(inRange, stages: s.stages, start: start, end: end, deepWeight: 0, lateWeight: 0)
            let v = flat.values
            let median = Stats.median(v) ?? .nan
            let lnMean = v.isEmpty ? Double.nan : exp(v.map(log).reduce(0, +) / Double(v.count))
            func f(_ x: Double?) -> String { x.map { String(format: "%.1f", $0) } ?? "-" }
            print("HRVNIGHT \(day) ref \(f(ref)) now \(f(s.hrv)) flat \(f(flat.weighted)) median \(f(median)) lnmean \(f(lnMean)) n \(v.count)")
        }
    }
}
