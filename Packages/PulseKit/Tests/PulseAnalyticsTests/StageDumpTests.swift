import XCTest
import PulseStore
@testable import PulseAnalytics

/// Calibration aid for the sleep stager: dumps, minute by minute, the features `SleepStager` decodes from, for nights
/// of the app's per-second CSV export (`PULSO_SECONDS_CSV`, several paths separated by `;`) and a nights file
/// (`PULSO_STAGE_NIGHTS`: `start,end,day,…` per line). Prints `STAGEMIN` and `STAGENIGHT` lines; skipped without both.
final class StageDumpTests: XCTestCase {
    func testDumpStageFeatures() throws {
        let env = ProcessInfo.processInfo.environment
        guard let secs = env["PULSO_SECONDS_CSV"], let nightsPath = env["PULSO_STAGE_NIGHTS"] else {
            throw XCTSkip("PULSO_SECONDS_CSV / PULSO_STAGE_NIGHTS not set")
        }
        var samples: [Sample] = []
        for path in secs.split(separator: ";") {
            let text = try String(contentsOfFile: String(path), encoding: .utf8)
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
        }
        samples.sort { $0.ts < $1.ts }
        let nights = try String(contentsOfFile: nightsPath, encoding: .utf8).split(whereSeparator: \.isNewline).compactMap { l -> (Int, Int, String)? in
            let c = l.split(separator: ",").map(String.init)
            guard c.count >= 3, let a = Int(c[0]), let b = Int(c[1]) else { return nil }
            return (a, b, c[2])
        }
        func f(_ x: Double?) -> String { x.map { String(format: "%.4f", $0) } ?? "nan" }
        for (start, end, day) in nights {
            let inRange = Epochs.slice(samples, from: start, to: end)
            let epochs = Epochs.minutes(inRange, from: start, to: end)
            guard !epochs.isEmpty else { continue }
            let thr = SleepDetector.stillThreshold(epochs)
            let rmssd: [Double?] = epochs.map { e in
                let runs = HRV.clean(Epochs.rrRuns(Epochs.slice(inRange, from: e.ts - 120, to: e.ts + 180), from: e.ts - 120, to: e.ts + 180))
                return HRV.rmssd(runs, minPairs: 30)
            }
            let n = epochs.count
            let hrRaw = epochs.map { $0.hr }
            let hrSmooth: [Double?] = (0..<n).map { i in Stats.mean((max(0, i - 1)...min(n - 1, i + 1)).compactMap { hrRaw[$0] }) }
            let fHR = SleepStager.zscores(SleepStager.detrended(hrSmooth))
            let fVar = SleepStager.zscores(epochs.map { $0.hrSD })
            let fRM = SleepStager.zscores(SleepStager.detrended(rmssd.map { $0.map { log(max($0, 1)) } }))
            let fMot = SleepStager.zscores(epochs.map { e in e.motion.map { log(max($0, 0.002)) } })
            for (i, e) in epochs.enumerated() {
                var v = 0.0
                if let m = e.motion, m > thr * 2.5 { v += 1.6 } else if let m = e.motion, m > thr * 1.4 { v += 0.6 }
                if e.posture > 0.25 { v += 1.0 }
                v += 0.8 * e.strapWakeFraction
                if !e.worn { v += 0.5 }
                print("STAGEMIN \(day) \(i) \(f(fHR[i])) \(f(fVar[i])) \(f(fRM[i])) \(f(fMot[i])) \(f(v)) \(f(e.worn ? e.hr : nil)) \(f(e.motion)) \(f(e.strapWakeFraction)) \(f(thr)) \(f(e.hr)) \(f(rmssd[i])) \(f(e.temp))")
            }
            let s = SleepAnalyzer.analyze(samples: samples, start: start, end: end, isNap: false, manual: false)
            print("STAGENIGHT \(day) \(Int(s.minutesAwake)) \(Int(s.minutesLight)) \(Int(s.minutesDeep)) \(Int(s.minutesREM))")
        }
    }
}
