import Foundation
import PulseStore

/// Heart-rate reserve helpers (Karvonen).
public struct HeartRateModel: Equatable {
    public var restingHR: Double
    public var maxHR: Double

    public init(restingHR: Double, maxHR: Double) {
        self.restingHR = restingHR
        self.maxHR = max(maxHR, restingHR + 40)
    }

    /// Tanaka (2001): 208 − 0.7 × age.
    public static func tanakaMax(age: Int) -> Double { 208 - 0.7 * Double(age) }

    /// Observed maximum that a single bad reading can't set: the second-highest daily peak of the window
    /// (a real maximum shows up on more than one hard day; one spurious minute anchored zones, strain and
    /// VO₂ máx for six months).
    public static func robustObservedMax(_ dailyPeaks: [Double]) -> Double? {
        let peaks = dailyPeaks.filter { $0 > 0 && $0 <= 230 }.sorted(by: >)
        return peaks.count >= 2 ? peaks[1] : nil
    }

    /// Max HR used everywhere: your override, else the larger of the age formula and the robust observed peak.
    public static func maxHR(override: Int?, age: Int, dailyPeaks: [Double]) -> Double {
        if let o = override { return Double(o) }
        return max(tanakaMax(age: age), robustObservedMax(dailyPeaks) ?? 0).rounded(.down)
    }

    public func reserveFraction(_ hr: Double) -> Double {
        (hr - restingHR) / (maxHR - restingHR)
    }

    /// Zone 1…5 for 40–60 / 60–70 / 70–80 / 80–90 / 90–100 % HRR (WHOOP's 2025 Healthspan white paper);
    /// 0 below 40 %.
    public func zone(_ hr: Double) -> Int {
        let p = reserveFraction(hr)
        if p < 0.4 { return 0 }
        if p < 0.6 { return 1 }
        return min(5, Int((p - 0.6) * 10) + 2)
    }

    /// Lower HR bound of zone `z` (1…5).
    public func zoneFloor(_ z: Int) -> Double {
        restingHR + (z <= 1 ? 0.4 : 0.4 + 0.1 * Double(z)) * (maxHR - restingHR)
    }
}

/// Cardiovascular load → Strain on a 0–21 logarithmic scale.
public enum Strain {
    /// Per-minute load weight. Everyday heart rate (15–40 % HRR) adds a little (up to 0.08/min) so a
    /// rest day still lands around 5–8, like moving about all day does; from 40 % HRR it rises by 1
    /// per 10 % HRR (Edwards-style, continuous).
    public static func weight(reserveFraction p: Double) -> Double {
        if p < 0.15 { return 0 }
        if p < 0.4 { return 0.08 * (p - 0.15) / 0.25 }
        return Stats.clamp(0.08 + (p - 0.4) * 10, 0, 6)
    }

    /// Day strain = `dayScale` · ln(1 + load / `dayKnee`), 0–21. Fitted to the original band's day strain on the
    /// user's export (2026-12-13, 29 days with matching data): the old 21·ln(1 + load)/ln(4001) read long active days
    /// 3–4 points low (12-dic 13,8 vs 17,6) and quiet ones ~1 high; error 1,26 → 0,91 (0,98 leaving each day out).
    public static let dayScale = 3.934
    public static let dayKnee = 3.372
    /// The load at which day strain reaches 21.
    public static var ceilingLoad: Double { dayKnee * (exp(21 / dayScale) - 1) }

    public static func score(load: Double) -> Double {
        guard load > 0 else { return 0 }
        return Stats.clamp(dayScale * log(1 + load / dayKnee), 0, 21)
    }

    /// A workout's own strain. The original band scores any workout from about 4,4 and then grows almost linearly
    /// with its load (52 workouts measured by both bands, 2026 export): 4,33 + 9,23·ln(1 + load/100) is off by 0,37
    /// (0,39 leaving each out) against 1,4 with the day curve.
    public static func workoutScore(load: Double) -> Double {
        guard load > 0 else { return 0 }
        return Stats.clamp(4.33 + 9.232 * log(1 + load / 100), 0, 21)
    }

    public struct Result: Equatable {
        public var load: Double
        public var strain: Double
        public var zoneMinutes: [Double]
        public var avgHR: Double?
        public var maxHR: Double?
    }

    /// Accumulates load over worn minutes of `epochs`.
    public static func compute(_ epochs: [MinuteEpoch], model: HeartRateModel) -> Result {
        var load = 0.0
        var zones = [Double](repeating: 0, count: 5)
        var hrs: [Double] = []
        var peak: Double?
        for e in epochs where e.worn {
            guard let hr = e.hr else { continue }
            hrs.append(hr)
            peak = max(peak ?? 0, e.hrPeak ?? hr)
            let p = model.reserveFraction(hr)
            load += weight(reserveFraction: p)
            let z = model.zone(hr)
            if z > 0 { zones[z - 1] += 1 }
        }
        // Peak = highest 3-second median (the original strap reports its per-second peak; a minute's mean
        // flattened it by 10–15 lpm).
        return Result(load: load, strain: score(load: load), zoneMinutes: zones,
                      avgHR: Stats.mean(hrs), maxHR: peak)
    }
}

/// Energy expenditure: Mifflin-St Jeor BMR at rest, Keytel (2005) HR equation when active.
public enum Calories {
    public static func bmrPerDay(_ p: Profile) -> Double {
        let base = 10 * p.weightKg + 6.25 * p.heightCm - 5 * p.decimalAge()
        switch p.sex {
        case .male: return base + 5
        case .female: return base - 161
        case .other: return base - 78
        }
    }

    /// kcal/min from HR (Keytel et al. 2005, J Sports Sci 23:289–297). With a VO₂max the fitness-adjusted equations
    /// of the same paper are used (they explain more of the variance): kJ/min, divided by 4.184 for kcal.
    public static func keytelPerMinute(hr: Double, _ p: Profile, vo2max: Double? = nil) -> Double {
        let w = p.weightKg, a = p.decimalAge()
        var male = (-55.0969 + 0.6309 * hr + 0.1988 * w + 0.2017 * a) / 4.184
        var female = (-20.4022 + 0.4472 * hr - 0.1263 * w + 0.074 * a) / 4.184
        if let v = vo2max, (20...90).contains(v) {
            male = (-95.7735 + 0.634 * hr + 0.404 * v + 0.394 * w + 0.271 * a) / 4.184
            female = (-59.3954 + 0.45 * hr + 0.380 * v + 0.103 * w + 0.274 * a) / 4.184
        }
        switch p.sex {
        case .male: return max(0, male)
        case .female: return max(0, female)
        case .other: return max(0, (male + female) / 2)
        }
    }

    /// Resting expenditure over BMR: digestion and small movements (fitted, see `keytelWeight`). 1.05 read days
    /// ~90 kcal under the original band on 29 days of the 2026-12-13 export; 1.10 takes the error 103 → 72 kcal.
    public static let restingFactor = 1.10

    /// How much of Keytel's estimate above resting a minute at `p` of heart-rate reserve gets. Keytel was fitted on
    /// exercise and overshoots at everyday heart rates: the original strap's own workouts (270, 2026 export) gave
    /// 36 % of Keytel at ~92 lpm rising to ~88 % at ~140 lpm. The curve 1 − e^(−(p − 0.26)/0.3), applied minute by
    /// minute with a resting floor of 1.05 × BMR, matched its day totals within ~60 kcal (was 100–980) and its
    /// workouts within ~12 kcal (was ~80 over) on four days of per-second data. Same curve in and out of workouts.
    public static func keytelWeight(reserveFraction p: Double) -> Double {
        p <= 0.26 ? 0 : 1 - exp(-(p - 0.26) / 0.3)
    }

    /// kcal/min at one heart rate, the same curve `compute` applies minute by minute (live workouts use it so their
    /// total matches what the day's recompute gives the same workout).
    public static func perMinute(hr: Double, profile: Profile, model: HeartRateModel, vo2max: Double? = nil) -> Double {
        let restMin = bmrPerDay(profile) * restingFactor / 1440
        let w = keytelWeight(reserveFraction: model.reserveFraction(hr))
        return restMin + w * max(0, keytelPerMinute(hr: hr, profile, vo2max: vo2max) - restMin)
    }

    /// Total and active kcal over the epochs; minutes with no data are billed at the resting rate.
    public static func compute(_ epochs: [MinuteEpoch], profile: Profile, model: HeartRateModel,
                               vo2max: Double? = nil) -> (total: Double, active: Double) {
        let restMin = bmrPerDay(profile) * restingFactor / 1440
        var total = 0.0, active = 0.0
        for e in epochs {
            guard e.worn, let hr = e.hr else {
                total += restMin
                continue
            }
            let w = keytelWeight(reserveFraction: model.reserveFraction(hr))
            let extra = w * max(0, keytelPerMinute(hr: hr, profile, vo2max: vo2max) - restMin)
            total += restMin + extra
            active += extra
        }
        return (total, active)
    }
}

/// Automatic workout detection from sustained elevated heart rate (+ motion when available).
public enum WorkoutDetector {
    public struct Bout: Equatable {
        public var start: Int
        public var end: Int
        public var sport: String
    }

    public static func detect(_ epochs: [MinuteEpoch], model: HeartRateModel, stillThreshold: Double,
                              minMinutes: Int = 12) -> [Bout] {
        var active = [Bool](repeating: false, count: epochs.count)
        for (i, e) in epochs.enumerated() where e.worn {
            guard let hr = e.hr else { continue }
            let p = model.reserveFraction(hr)
            let moving = (e.motion ?? 0) > stillThreshold * 2 || (e.activityClass ?? 0) > 0 || e.stepsDelta > 20
            active[i] = p >= 0.55 || (p >= 0.40 && moving)
        }
        var bouts: [Bout] = []
        var i = 0
        while i < epochs.count {
            guard active[i] else { i += 1; continue }
            var j = i
            var gap = 0
            var k = i
            while k < epochs.count {
                if active[k] {
                    j = k
                    gap = 0
                } else {
                    gap += 1
                    if gap > 3 { break }
                }
                k += 1
            }
            let len = j - i + 1
            if len >= minMinutes {
                let window = Array(epochs[i...j])
                let hrs = window.compactMap { $0.hr }
                let meanP = Stats.mean(hrs.map { model.reserveFraction($0) }) ?? 0
                if meanP >= 0.42 {
                    bouts.append(Bout(start: epochs[i].ts, end: epochs[j].ts + 60, sport: guessSport(window)))
                }
            }
            i = j + 1
        }
        return bouts
    }

    static func guessSport(_ w: [MinuteEpoch]) -> String {
        let classes = w.compactMap { $0.activityClass }
        let steps = w.reduce(0) { $0 + $1.stepsDelta }
        let cadence = Double(steps) / Double(max(1, w.count))
        // Only name a sport when two signals agree; otherwise "Actividad", which the user can correct.
        // Elevated HR with little wrist motion used to read as cycling, but driving or stress look the same.
        let running = classes.filter { $0 == 2 }.count > classes.count / 2
        let walking = classes.filter { $0 == 1 }.count > classes.count / 2
        if cadence > 130 && (running || classes.isEmpty) || running && cadence > 100 { return "Carrera" }
        if cadence > 70 && (walking || classes.isEmpty) || walking && cadence > 50 { return "Caminata" }
        return "Actividad"
    }
}

/// Energy / cardiovascular fitness estimates.
public enum Fitness {
    /// Uth et al. (2004): VO₂max ≈ 15.3 × HRmax / HRrest (ml/kg/min). Validated on trained men with an awake supine
    /// resting HR; with the lower sleeping HR it runs ~15 ml/kg/min high (58 vs 43 from the original band on the
    /// same wrist), so it is no longer used for the daily estimate.
    public static func vo2max(maxHR: Double, restingHR: Double) -> Double? {
        guard restingHR > 25 else { return nil }
        let v = 15.3 * maxHR / restingHR
        return (15...90).contains(v) ? v : nil
    }

    /// Jurca et al. (2005, Am J Prev Med 29:185–193), non-exercise model validated against treadmill tests in
    /// ~46,000 adults (ACLS, NHANES III, ADNFS, AFS; SEE ≈ 1.5 MET): METs = 2.77·male − 0.10·age − 0.17·BMI −
    /// 0.03·resting HR + activity points + 18.07, and VO₂max = 3.5 × METs. Like the original band's passive model, it
    /// rests on sex, age, height, weight and what the strap measures. `male`: 1 man, 0 woman, 0.5 unknown.
    public static func vo2maxNonExercise(male: Double, age: Int, bmi: Double, restingHR: Double, activity: Double) -> Double? {
        guard restingHR > 25, bmi > 12 else { return nil }
        let v = 3.5 * (2.77 * male - 0.10 * Double(age) - 0.17 * bmi - 0.03 * restingHR + activity + 18.07)
        return (15...90).contains(v) ? v : nil
    }

    /// Jurca's activity points from the strap instead of the questionnaire: weekly minutes at 60 %+ of heart-rate
    /// reserve (zones 2–5) count as aerobic exercise (20–60 min 1.06, 1–3 h 1.76, over 3 h 3.03); under 20, regular
    /// light activity (50+ minutes a week in zone 1, or 5,000+ steps a day) earns 0.32, and nothing else 0.
    public static func activityPoints(aerobicPerWeek: Double, lightPerWeek: Double, stepsPerDay: Double?) -> Double {
        if aerobicPerWeek > 180 { return 3.03 }
        if aerobicPerWeek >= 60 { return 1.76 }
        if aerobicPerWeek >= 20 { return 1.06 }
        return lightPerWeek >= 50 || (stepsPerDay ?? 0) >= 5000 ? 0.32 : 0
    }

    /// The daily estimate: Jurca's model with the resting HR given and the activity of `recent` days (the last four
    /// weeks). Needs a week of days at least: with none it used to give ~42 from the profile alone, and with three
    /// days of 60 min the week was stretched from them (`max(1, n) / 7`) to the top activity points.
    public static let passiveMinDays = 7

    public static func passiveVO2(restingHR: Double, recent: [DaySummary], profile: Profile) -> Double? {
        guard recent.count >= passiveMinDays else { return nil }
        let weeks = Double(recent.count) / 7
        let aerobic = recent.reduce(0) { $0 + $1.zoneMinutes.dropFirst().reduce(0, +) } / weeks
        let light = recent.reduce(0) { $0 + ($1.zoneMinutes.first ?? 0) } / weeks
        let steps = Stats.mean(recent.compactMap(\.steps).map(Double.init))
        let male = profile.sex == .male ? 1.0 : (profile.sex == .female ? 0 : 0.5)
        let bmi = profile.weightKg / pow(profile.heightCm / 100, 2)
        return vo2maxNonExercise(male: male, age: profile.age, bmi: bmi, restingHR: restingHR,
                                 activity: activityPoints(aerobicPerWeek: aerobic, lightPerWeek: light, stepsPerDay: steps))
    }

    /// Sports whose distance and time give a running speed.
    public static let runningSports: Set<String> = ["Carrera", "Cinta de correr", "Atletismo"]

    /// VO₂max from one run. The ACSM running equation gives the oxygen cost of the average speed
    /// (VO₂ = 0.2 × speed + 3.5 ml/kg/min, speed in m/min, flat ground; valid above 134 m/min = 8 km/h), and the
    /// heart-rate reserve used equals the fraction of VO₂ reserve used (Swain & Leutholtz 1997, MSSE 29:410–414):
    /// VO₂max = 3.5 + (VO₂ − 3.5) / %HRR. Only runs of 12+ minutes at 50–95 % of heart-rate reserve qualify.
    public static func vo2maxFromRun(distanceMeters: Double, seconds: Double, avgHR: Double, restingHR: Double, maxHR: Double) -> Double? {
        let minutes = seconds / 60
        guard minutes >= 12, maxHR > restingHR + 20 else { return nil }
        let speed = distanceMeters / minutes
        guard (134...400).contains(speed) else { return nil }
        let hrr = (avgHR - restingHR) / (maxHR - restingHR)
        guard (0.5...0.95).contains(hrr) else { return nil }
        let v = 3.5 + (0.2 * speed + 3.5 - 3.5) / hrr
        return (20...90).contains(v) ? v : nil
    }

    /// Median of the run estimates in the 90 days up to `ts` (at least three runs); nil otherwise.
    public static func vo2maxFromRuns(_ runs: [(ts: Int, vo2: Double)], through ts: Int) -> Double? {
        let recent = runs.filter { $0.ts <= ts && $0.ts > ts - 90 * 86400 }.map(\.vo2)
        return recent.count >= 3 ? Stats.median(recent) : nil
    }

    /// Age at which a population-average person has this VO₂max. Rough linear approximation of published
    /// normative tables (≈ 47 / 39 ml/kg/min at 20, −0.4 per year); an estimate, not a validated norm.
    public static func fitnessAge(vo2max: Double, sex: Sex) -> Int {
        let base = sex == .female ? 39.0 : (sex == .male ? 47.0 : 43.0)
        let age = 20 + (base - vo2max) / 0.4
        return Int(Stats.clamp(age, 18, 90).rounded())
    }
}
