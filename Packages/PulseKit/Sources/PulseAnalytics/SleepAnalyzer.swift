import Foundation
import PulseStore

/// Computes every per-night metric for a sleep period: stages, HRV, resting HR, respiration,
/// SpO₂, skin temperature, latency, disturbances and an overnight trend.
public enum SleepAnalyzer {
    /// The strap's raw night skin temperature on the original band's scale. Against 42 nights of both (2026-12-13
    /// export) the raw median read 1.2 °C low and swung about twice as much night to night (16 nights 0.5 °C off the
    /// usual against 9); 18.96 + 0.471·raw is off by 0.21 °C (leaving each night out), the offset alone by 0.32.
    public static func skinTempCalibrated(_ raw: Double) -> Double { 18.96 + 0.471 * raw }

    public static func analyze(samples: [Sample], start: Int, end: Int, isNap: Bool, manual: Bool,
                               stillThreshold: Double? = nil, existingID: Int64? = nil) -> SleepSession {
        let inRange = Epochs.slice(samples, from: start, to: end)
        let epochs = Epochs.minutes(inRange, from: start, to: end)
        let thr = stillThreshold ?? SleepDetector.stillThreshold(epochs)

        // Centred 5-minute RMSSD per minute for the stager.
        let allRuns = HRV.clean(Epochs.rrRuns(inRange, from: start, to: end))
        let rmssdPerMinute: [Double?] = epochs.map { e in
            let runs = HRV.clean(Epochs.rrRuns(Epochs.slice(inRange, from: e.ts - 120, to: e.ts + 180), from: e.ts - 120, to: e.ts + 180))
            return HRV.rmssd(runs, minPairs: 30)
        }
        let (stages, confidence) = SleepStager.stageWithConfidence(epochs, rmssdPerMinute: rmssdPerMinute, stillThreshold: thr)

        var s = SleepSession(id: existingID, start: start, end: end, isNap: isNap, manual: manual, stages: stages,
                             stageConfidence: confidence)
        s.minutesAwake = Double(stages.filter { $0 == .awake }.count)
        s.minutesLight = Double(stages.filter { $0 == .light }.count)
        s.minutesDeep = Double(stages.filter { $0 == .deep }.count)
        s.minutesREM = Double(stages.filter { $0 == .rem }.count)

        // Latency: minutes until the first 10 consecutive asleep minutes. A night that never
        // consolidates counts as all latency (no onset), not as latency 0.
        var run = 0
        s.latencyMinutes = Double(stages.count)
        for (i, st) in stages.enumerated() {
            run = st == .awake ? 0 : run + 1
            if run >= 10 {
                s.latencyMinutes = Double(i - 9)
                break
            }
        }
        // Disturbances: awake bouts ≥ 2 min after onset.
        var bouts = 0, awakeRun = 0
        let onset = Int(s.latencyMinutes)
        if onset < stages.count {
            for st in stages[onset...] {
                if st == .awake {
                    awakeRun += 1
                    if awakeRun == 2 { bouts += 1 }
                } else {
                    awakeRun = 0
                }
            }
        }
        s.disturbances = bouts

        // 5-minute buckets: HR and RMSSD, tagged with the dominant stage.
        struct Bucket { var ts: Int; var hr: Double?; var rmssd: Double?; var pairs: Int; var deep: Bool; var asleep: Bool; var nrem: Bool }
        var buckets: [Bucket] = []
        var b = start
        while b < end {
            let e = min(end, b + 300)
            let window = Epochs.slice(inRange, from: b, to: e)
            let bs = window.filter { $0.worn }
            let runs = HRV.clean(Epochs.rrRuns(window, from: b, to: e))
            let i0 = (b - start) / 60, i1 = min(stages.count, (e - start + 59) / 60)
            let st = i0 < i1 ? Array(stages[i0..<i1]) : []
            let deepCount = st.filter { $0 == .deep }.count
            let asleepCount = st.filter { $0 != .awake }.count
            let remCount = st.filter { $0 == .rem }.count
            buckets.append(Bucket(
                ts: b,
                hr: bs.count >= 120 ? Stats.mean(bs.compactMap { $0.hr }.map(Double.init)) : nil,
                rmssd: HRV.rmssd(runs, minPairs: 60),
                pairs: HRV.pairCount(runs),
                deep: !st.isEmpty && Double(deepCount) / Double(st.count) >= 0.6,
                asleep: !st.isEmpty && Double(asleepCount) / Double(st.count) >= 0.8,
                nrem: !st.isEmpty && Double(asleepCount) / Double(st.count) >= 0.8 && Double(remCount) / Double(st.count) < 0.2
            ))
            b = e
        }
        s.trend = buckets.map { TrendPoint(ts: $0.ts, hr: $0.hr, hrv: $0.rmssd) }

        // Nightly HRV: overlapping 5-minute windows every 30 s across the whole sleep, wake windows removed, and
        // their median. The weighted mean (more weight on deep sleep and the end of the night, the direction the
        // original describes) ran 7 ms high against it on 7 nights of December (median: 3.9 ms), and much higher on
        // bad nights (13 dic: 62 vs 41; median 47): a few calm windows pulled the whole night up.
        s.hrv = Stats.median(nightHRVWindows(inRange, stages: stages, start: start, end: end, deepWeight: 0, lateWeight: 0).values)

        // RHR: deep-sleep windows; fall back to the calmest asleep windows of the second half of the night.
        var hrvWindows = buckets.filter { $0.deep && $0.rmssd != nil }
        if hrvWindows.count < 2 {
            let asleep = buckets.filter { $0.asleep && $0.rmssd != nil && $0.hr != nil }
            let secondHalf = asleep.filter { $0.ts >= start + (end - start) / 2 }
            let pool = secondHalf.count >= 3 ? secondHalf : asleep
            hrvWindows = Array(pool.sorted { ($0.hr ?? 999) < ($1.hr ?? 999) }.prefix(max(2, pool.count / 3)))
        }
        if s.hrv == nil { s.hrv = Stats.mean(hrvWindows.compactMap { $0.rmssd }) }
        let hrvHRs = hrvWindows.compactMap { $0.hr }
        let asleepHR = buckets.filter { $0.asleep }.compactMap { $0.hr }
        s.rhr = Stats.mean(hrvHRs) ?? Stats.percentile(asleepHR, 10)
        s.avgHR = Stats.mean(asleepHR)
        s.minHR = asleepHR.min()
        let asleepRuns = buckets.filter { $0.asleep }.flatMap { bucket -> [RRRun] in
            HRV.clean(Epochs.rrRuns(Epochs.slice(inRange, from: bucket.ts, to: bucket.ts + 300), from: bucket.ts, to: bucket.ts + 300))
        }
        s.hrvSDNN = HRV.sdnn(asleepRuns, minBeats: 300)
        // Breathing from respiratory sinus arrhythmia only in non-REM sleep: in REM breathing is irregular and the
        // arrhythmia weaker (Natarajan et al., npj Digit Med 2021, validated against polysomnography that way).
        let nremRuns = buckets.filter { $0.nrem }.flatMap { bucket -> [RRRun] in
            HRV.clean(Epochs.rrRuns(Epochs.slice(inRange, from: bucket.ts, to: bucket.ts + 300), from: bucket.ts, to: bucket.ts + 300))
        }
        s.respRate = HRV.respiratoryRate(nremRuns) ?? HRV.respiratoryRate(asleepRuns.isEmpty ? allRuns : asleepRuns)

        // SpO₂ and skin temperature are computed on the strap; average them over asleep minutes.
        let asleepEpochs = zip(epochs, stages).filter { $0.1 != .awake }.map { $0.0 }
        let spo2 = asleepEpochs.flatMap { $0.spo2 }
        s.spo2 = spo2.count >= 10 ? Stats.median(spo2) : nil
        let temps = asleepEpochs.compactMap { $0.temp }
        s.skinTemp = temps.count >= 30 ? Stats.median(temps).map(skinTempCalibrated) : nil
        return s
    }

    /// 5-minute RMSSD windows stepped every 30 s; a window counts when at most one of its minutes is awake.
    /// Weight = (1 + deepWeight × deep share) × (1 + lateWeight × position in the night); the night's HRV is the
    /// windows' median, the weights stay for comparisons.
    static func nightHRVWindows(_ samples: [Sample], stages: [SleepStage], start: Int, end: Int,
                                deepWeight: Double, lateWeight: Double) -> (weighted: Double?, values: [Double]) {
        var values: [Double] = []
        guard end - start >= 600, !stages.isEmpty else { return (nil, []) }
        var sum = 0.0, wsum = 0.0
        var t = start
        while t + 300 <= end {
            defer { t += 30 }
            let i0 = (t - start) / 60, i1 = min(stages.count, (t + 300 - start + 59) / 60)
            guard i0 < i1 else { continue }
            let st = stages[i0..<i1]
            guard st.filter({ $0 == .awake }).count <= 1 else { continue }
            let runs = HRV.clean(Epochs.rrRuns(Epochs.slice(samples, from: t, to: t + 300), from: t, to: t + 300))
            guard let r = HRV.rmssd(runs, minPairs: 60) else { continue }
            let deep = Double(st.filter { $0 == .deep }.count) / Double(st.count)
            let late = Double(t - start) / Double(max(1, end - start - 300))
            let w = (1 + deepWeight * deep) * (1 + lateWeight * late)
            sum += w * r
            wsum += w
            values.append(r)
        }
        return (wsum > 0 ? sum / wsum : nil, values)
    }
}
