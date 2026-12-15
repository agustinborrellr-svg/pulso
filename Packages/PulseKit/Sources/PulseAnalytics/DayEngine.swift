import Foundation
import PulseStore

/// Turns raw strap seconds into nights, days, workouts and scores, and stores them.
///
/// A "day" D is a physiological cycle: it starts when the main sleep ending on D ends and runs until
/// the next main sleep starts (or now). Recovery for D comes from that main sleep; Strain accumulates
/// over the cycle.
public final class DayEngine {
    /// Version of the derived numbers (days, sleeps, workouts). Bump it whenever an algorithm changes: the app
    /// then recomputes every day from the raw seconds it still has.
    public static let derivedVersion = 21

    /// Daytime sleeps shorter than this are naps unless the user says otherwise.
    public static let napLimit = 3 * 3600
    public static let derivedVersionKey = "derived.version"
    /// Last day a full recompute for the current `derivedVersion` committed (resume point after a kill).
    public static var resumeKey: String { "derived.resume.v\(derivedVersion)" }

    /// The current cycle stays open (it is still "today" for WHOOP and for Pulso) until the next main sleep,
    /// up to this long after waking.
    static let openCycleLimit = 30 * 3600

    public let db: PulseDatabase
    public var calendar: Calendar

    /// Defaults to the autoupdating calendar: a copy of `.current` would freeze the time zone at launch, and
    /// after travelling the engine's day boundaries would disagree with the UI's (tests inject a fixed one).
    public init(db: PulseDatabase, calendar: Calendar = .autoupdatingCurrent) {
        self.db = db
        self.calendar = calendar
    }

    /// Keeps a few whole local days of raw samples in memory so consecutive day windows (which
    /// overlap by ~26 h) don't reload the same rows.
    private var chunks: [Int: [Sample]] = [:]

    private func loadSamples(from: Int, to: Int) throws -> [Sample] {
        var out: [Sample] = []
        var dayStart = Int(calendar.startOfDay(for: Date(timeIntervalSince1970: TimeInterval(from))).timeIntervalSince1970)
        var used: [Int] = []
        while dayStart < to {
            let next = Int((calendar.date(byAdding: .day, value: 1, to: Date(timeIntervalSince1970: TimeInterval(dayStart)))
                ?? Date(timeIntervalSince1970: TimeInterval(dayStart + 86400))).timeIntervalSince1970)
            if chunks[dayStart] == nil {
                chunks[dayStart] = try db.samples(from: dayStart, to: next)
            }
            out += Epochs.slice(chunks[dayStart] ?? [], from: max(from, dayStart), to: min(to, next))
            used.append(dayStart)
            dayStart = next
        }
        // Evict chunks that fall before this window (days are processed in order).
        for key in chunks.keys where key < (used.first ?? 0) { chunks[key] = nil }
        return out
    }

    /// Wall-clock `hour` of `day` (may be negative or past 24 to reach the neighbouring days), so the
    /// boundaries stay at the same local time across a DST change instead of drifting by an hour.
    private func ts(_ day: String, hour: Double) -> Int {
        let midnight = DayKey.date(day, calendar: calendar) ?? Date()
        let days = Int(floor(hour / 24))
        let h = hour - Double(days) * 24
        let base = calendar.date(byAdding: .day, value: days, to: midnight) ?? midnight
        let wall = calendar.date(bySettingHour: Int(h), minute: Int((h - floor(h)) * 60), second: 0, of: base)
        return Int((wall ?? base.addingTimeInterval(h * 3600)).timeIntervalSince1970)
    }

    /// Recomputes every day from `fromDay` (default: first day with data) through today.
    @discardableResult
    /// `checkpointKey`: after each day is committed its key is stored there, so a long pass killed midway can resume
    /// from that day (see `resumeDay`).
    public func recompute(fromDay: String? = nil, now: Date = Date(), checkpointKey: String? = nil,
                          progress: ((Double) -> Void)? = nil) throws -> [DaySummary] {
        guard let bounds = try db.sampleBounds() else { return [] }
        chunks.removeAll()
        defer { chunks.removeAll() }
        let firstDay = DayKey.string(ts: bounds.first, calendar: calendar)
        let today = DayKey.string(now, calendar: calendar)
        let profile = db.profile
        var day = max(fromDay ?? firstDay, firstDay)
        // With a retention limit the oldest day left has been cut at an arbitrary hour: recomputing it would replace
        // its saved night and workouts with partial ones. It keeps its summary and feeds the history as saved.
        if profile.rawRetentionDays > 0, day == firstDay, firstDay < today { day = DayKey.shift(day, days: 1, calendar: calendar) }
        guard day <= today else { return [] }

        var past = try history(before: day)
        let importedByDay = Dictionary(try db.importedDays().map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a })
        var results: [DaySummary] = []
        let totalDays = max(1, daysBetween(day, today) + 1)
        var done = 0

        while day <= today {
            // One transaction per day: killed midway, a day never ends up with its sleeps deleted and not rewritten.
            let current = day
            let summary = try db.sql.transaction { () -> DaySummary? in
                let s = try computeDay(current, profile: profile, past: past, now: now)
                if let s { try db.save(s) } else if current == today {
                    // Before tonight's sleep, today has no cycle of its own: drop one saved earlier.
                    try db.deleteDay(current)
                }
                return s
            }
            if let summary {
                past.append(Self.withImportedNight(summary, importedByDay[day]))
                results.append(summary)
            } else if let imported = importedByDay[day] {
                // No strap data that day but an imported one: it still carries the debt and baselines forward,
                // as the incremental path does (history(before:)).
                past.append(imported)
            }
            if let checkpointKey { try? db.set(current, for: checkpointKey) }
            done += 1
            progress?(Double(done) / Double(totalDays))
            day = DayKey.shift(day, days: 1, calendar: calendar)
        }

        // Raw-data retention: summaries are kept, raw seconds older than the window are dropped.
        let cutoff = Int(now.timeIntervalSince1970) - profile.rawRetentionDays * 86400
        if profile.rawRetentionDays > 0 { try db.pruneSamples(olderThan: cutoff) }
        return results
    }

    private func daysBetween(_ a: String, _ b: String) -> Int {
        guard let da = DayKey.date(a, calendar: calendar), let dbb = DayKey.date(b, calendar: calendar) else { return 0 }
        return calendar.dateComponents([.day], from: da, to: dbb).day ?? 0
    }

    /// Computed days before `day`, with imported WHOOP days filling gaps (they seed the baselines).
    func history(before day: String) throws -> [DaySummary] {
        var computed = try db.days(from: "0000-00-00", to: DayKey.shift(day, days: -1, calendar: calendar))
        let have = Set(computed.map { $0.day })
        let allImported = try db.importedDays().filter { $0.day < day }
        let imported = allImported.filter { !have.contains($0.day) }
        let importedByDay = Dictionary(allImported.map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a })
        for i in computed.indices { computed[i] = Self.withImportedNight(computed[i], importedByDay[computed[i].day]) }
        return (computed + imported).sorted { $0.day < $1.day }
    }

    /// A strap day without its night (the strap arrived mid-day) takes the night from the import, so the next night's
    /// debt and the baselines don't start from zero. Only for history: the saved day keeps what the strap measured.
    static func withImportedNight(_ d: DaySummary, _ imported: DaySummary?) -> DaySummary {
        guard d.sleepMinutes == nil, let im = imported, im.sleepMinutes != nil else { return d }
        var d = d
        d.sleepMinutes = im.sleepMinutes
        d.sleepNeedMinutes = im.sleepNeedMinutes
        d.sleepDebtMinutes = im.sleepDebtMinutes
        d.hrv = d.hrv ?? im.hrv
        d.rhr = d.rhr ?? im.rhr
        d.respRate = d.respRate ?? im.respRate
        return d
    }

    func heartRateModel(profile: Profile, past: [DaySummary]) -> HeartRateModel {
        // Zones use a rolling 14-day resting HR (WHOOP).
        let recent = Array(past.suffix(14))
        let rhr = Stats.median(recent.compactMap { $0.rhr }) ?? 60
        let maxHR = HeartRateModel.maxHR(override: profile.maxHROverride, age: profile.age,
                                         dailyPeaks: past.suffix(180).compactMap { $0.maxHR })
        return HeartRateModel(restingHR: rhr, maxHR: maxHR)
    }

    /// Picks the main sleep ending on `day` from detected blocks (absolute ts ranges).
    func mainSleep(for day: String, blocks: [(start: Int, end: Int)]) -> (start: Int, end: Int)? {
        let lo = ts(day, hour: 0), hi = ts(day, hour: 16)
        let candidates = blocks.filter { $0.end > lo && $0.end <= hi && $0.end - $0.start >= 60 * 60 }
        guard var main = candidates.max(by: { ($0.end - $0.start) < ($1.end - $1.start) }) else { return nil }
        // Fold in neighbouring blocks separated by a long awakening (≤ 90 min) on the same night.
        var changed = true
        while changed {
            changed = false
            for b in blocks where !(b.start == main.start && b.end == main.end) {
                let gapBefore = main.start - b.end, gapAfter = b.start - main.end
                if (gapBefore >= 0 && gapBefore <= 90 * 60 && b.end - b.start >= 20 * 60 && b.start >= lo - 14 * 3600)
                    || (gapAfter >= 0 && gapAfter <= 90 * 60 && b.end <= hi && b.end - b.start >= 20 * 60) {
                    main = (min(main.start, b.start), max(main.end, b.end))
                    changed = true
                }
            }
        }
        return main
    }

    func detectBlocks(samples: [Sample], from: Int, to: Int, sleepingHR: Double? = nil)
        -> (blocks: [(start: Int, end: Int)], stillThreshold: Double, plausibleDaytime: Set<Int>) {
        let epochs = Epochs.minutes(samples, from: from, to: to)
        let thr = SleepDetector.stillThreshold(epochs)
        // The window's own floor is a daytime value when the strap wasn't worn at night: the usual sleeping
        // resting HR is the better reference (sitting still on the sofa sits well above it).
        let windowFloor = SleepDetector.hrFloor(epochs)
        let floor = sleepingHR.map { min(windowFloor ?? $0, $0) } ?? windowFloor
        let raw = SleepDetector.blocks(epochs)
        let blocks = raw.map { b in (start: epochs[b.startIndex].ts, end: epochs[b.endIndex].ts + 60) }
        let plausible = Set(raw.filter {
            SleepDetector.daytimeSleepIsPlausible(epochs, block: $0, stillThreshold: thr, hrFloor: floor)
        }.map { epochs[$0.startIndex].ts })
        return (blocks, thr, plausible)
    }

    func computeDay(_ day: String, profile: Profile, past: [DaySummary], now: Date) throws -> DaySummary? {
        let nowTs = Int(now.timeIntervalSince1970)
        let loadFrom = ts(day, hour: -12), loadTo = min(nowTs + 60, ts(day, hour: 38))
        guard loadTo > loadFrom else { return nil }
        let samples = try loadSamples(from: loadFrom, to: loadTo)
        guard samples.count >= 600 else { return nil }

        let sleepingHR = Baseline.from(past.suffix(30).compactMap { $0.rhr }, floor: 1)?.center
        let (blocks, stillThr, plausibleDaytime) = detectBlocks(samples: samples, from: loadFrom, to: loadTo, sleepingHR: sleepingHR)

        // Main sleep: a manual edit wins over detection.
        let dayStart = ts(day, hour: 0), mainHi = ts(day, hour: 16)
        let existing = try db.sleeps(from: ts(day, hour: -12), to: ts(day, hour: 24))
        let manualMain = existing.first { $0.manual && !$0.isNap && $0.end > dayStart && $0.end <= mainHi }
        // A detected night the user deleted ("Eliminar este sueño" = not sleep) doesn't come back.
        let detectedMain = mainSleep(for: day, blocks: blocks).flatMap { m in
            db.sleepDecision(start: m.start, end: m.end)?.kind == .notSleep ? nil : m
        }
        let mainBounds: (start: Int, end: Int)? = manualMain.map { ($0.start, $0.end) } ?? detectedMain

        // Replace this day's automatic sessions (the night and any daytime sleep).
        let napLo = ts(day, hour: 10), napHi = ts(day, hour: 22), dayEnd = ts(day, hour: 24)
        try db.sql.run("DELETE FROM sleeps WHERE manual = 0 AND is_nap = 0 AND end > ? AND end <= ?",
                       [.int(Int64(dayStart)), .int(Int64(mainHi))])
        try db.sql.run("DELETE FROM sleeps WHERE manual = 0 AND is_nap = 0 AND start >= ? AND start < ? AND end <= ?",
                       [.int(Int64(napLo)), .int(Int64(napHi)), .int(Int64(dayEnd))])
        try db.sql.run("DELETE FROM sleeps WHERE manual = 0 AND is_nap = 1 AND start >= ? AND start < ?",
                       [.int(Int64(napLo)), .int(Int64(napHi))])

        var main: SleepSession?
        if let mb = mainBounds {
            var s = SleepAnalyzer.analyze(samples: samples, start: mb.start, end: mb.end, isNap: false,
                                          manual: manualMain != nil, stillThreshold: stillThr, existingID: manualMain?.id)
            s.id = try db.save(s)
            main = s
        }

        // Daytime sleep: a nap or real sleep. The user's answer wins ("no dormí" drops it); otherwise it must
        // pass the stricter daytime check and under 3 h is a nap. Blocks the user already entered or edited by
        // hand are theirs: detection never adds a second copy.
        var naps: [SleepSession] = []
        var daySleeps: [SleepSession] = []
        let manualSleeps = existing.filter(\.manual)
        // An evening doze that tomorrow's night folds in (≤ 90 min before it) belongs to that night: counting it here
        // too would add the same minutes twice (as a nap that lowers tomorrow's need, and inside tomorrow's sleep).
        let tomorrowNight = mainSleep(for: DayKey.shift(day, days: 1, calendar: calendar), blocks: blocks)
        for b in blocks where b.start >= napLo && b.start < napHi && b.end <= dayEnd {
            let len = b.end - b.start
            guard len >= 20 * 60 else { continue }
            if let m = mainBounds, b.start < m.end && b.end > m.start { continue }
            if let n = tomorrowNight, b.start < n.end && b.end > n.start { continue }
            if manualSleeps.contains(where: { b.start < $0.end && b.end > $0.start }) { continue }
            let decision = db.sleepDecision(start: b.start, end: b.end)
            if decision?.kind == .notSleep { continue }
            if decision == nil && !plausibleDaytime.contains(b.start) { continue }
            let kind = decision?.kind ?? (len < Self.napLimit ? .nap : .sleep)
            var s = SleepAnalyzer.analyze(samples: samples, start: b.start, end: b.end, isNap: kind == .nap, manual: false,
                                          stillThreshold: stillThr)
            s.kindConfirmed = decision != nil
            s.id = try db.save(s)
            if kind == .nap { naps.append(s) } else { daySleeps.append(s) }
        }
        // Naps entered or edited by hand: analysed like detected ones so their minutes count.
        for m in existing where m.manual && m.isNap && m.start >= napLo && m.start < napHi {
            var s = SleepAnalyzer.analyze(samples: samples, start: m.start, end: m.end, isNap: true, manual: true,
                                          stillThreshold: stillThr, existingID: m.id)
            s.kindConfirmed = true
            s.id = try db.save(s)
            naps.append(s)
        }
        // No night sleep (shift work, a late night): the longest daytime sleep becomes the day's sleep, but
        // only if the strap was on through the night. Without night data a daytime rest is not "last night".
        // The 09:00 cut-off goes through Calendar: compute it once, not once per second of samples.
        let nightEnd = ts(day, hour: 9)
        let nightWorn = samples.lazy.filter { $0.ts >= dayStart && $0.ts < nightEnd && $0.hr != nil }.count
        if main == nil, nightWorn >= 3 * 3600, let longest = daySleeps.max(by: { $0.inBedMinutes < $1.inBedMinutes }) {
            main = longest
            daySleeps.removeAll { $0.id == longest.id }
        }

        // Cycle bounds. A cycle runs from waking up to the next main sleep. While that sleep hasn't happened
        // the cycle stays open, so the hours after midnight still belong to yesterday (as in WHOOP) and are
        // never counted twice.
        let today = DayKey.string(now, calendar: calendar)
        let yesterday = DayKey.shift(day, days: -1, calendar: calendar)
        if main == nil, day == today, let prev = past.last(where: { $0.day == yesterday }), let ps = prev.cycleStart,
           nowTs - ps <= Self.openCycleLimit {
            return nil
        }
        let cycleStart = main?.end ?? ts(day, hour: 4)
        let nextDay = DayKey.shift(day, days: 1, calendar: calendar)
        let nextMidnight = ts(nextDay, hour: 0)
        let nextManual = try db.sleeps(from: ts(nextDay, hour: -12), to: ts(nextDay, hour: 16))
            .first { $0.manual && !$0.isNap && $0.end > nextMidnight }
        let nextMain = nextManual.map { ($0.start, $0.end) } ?? mainSleep(for: nextDay, blocks: blocks)
        var cycleEnd: Int
        if let nm = nextMain {
            cycleEnd = nm.0
        } else if nextDay >= today, nowTs - cycleStart <= Self.openCycleLimit {
            cycleEnd = nowTs
        } else {
            cycleEnd = ts(nextDay, hour: 4)
        }
        cycleEnd = min(cycleEnd, nowTs)
        guard cycleEnd > cycleStart || main != nil else { return nil }

        var d = DaySummary(day: day)
        var sufficiency: Double?
        d.cycleStart = cycleStart
        d.cycleEnd = max(cycleEnd, cycleStart)

        let model = heartRateModel(profile: profile, past: past)
        let cycleEpochs = Epochs.minutes(Epochs.slice(samples, from: cycleStart, to: d.cycleEnd!), from: cycleStart, to: d.cycleEnd!)
        let worn = cycleEpochs.filter { $0.worn }
        d.wornMinutes = Double(worn.count)

        // Strain & activity.
        let strain = Strain.compute(cycleEpochs, model: model)
        d.strain = worn.count >= 30 ? (strain.strain * 10).rounded() / 10 : nil
        d.zoneMinutes = strain.zoneMinutes
        let stepTotal = cycleEpochs.reduce(0) { $0 + $1.walkSteps }
        d.steps = stepTotal > 0 ? stepTotal : nil

        // Workouts: re-detect automatic ones, keep manual/live ones and refresh their metrics.
        try db.deleteAutoWorkouts(from: cycleStart, to: d.cycleEnd!)
        // Latest VO₂max before this day: Keytel's fitness-adjusted equation for the calories.
        let fitnessVO2 = past.last { $0.vo2max != nil }?.vo2max
        var workouts = try db.workouts(from: cycleStart, to: d.cycleEnd!)
        let userWindows = workouts.map { $0.start...$0.end }
        for bout in WorkoutDetector.detect(cycleEpochs, model: model, stillThreshold: stillThr)
        where !userWindows.contains(where: { $0.overlaps(bout.start...bout.end) }) && !db.isRejectedWorkout(start: bout.start, end: bout.end) {
            workouts.append(Workout(start: bout.start, end: bout.end, sport: bout.sport, source: .auto))
        }
        for i in workouts.indices {
            let w = workouts[i]
            let we = cycleEpochs.filter { $0.ts >= w.start && $0.ts < w.end }
            // A workout the strap barely saw (imported, manual without the band, live from the standard pulse only)
            // keeps the numbers it was saved with instead of being reset to zero.
            if w.source != .auto && Double(we.filter { $0.worn }.count) < max(5, w.durationMinutes * 0.5) {
                continue
            }
            let ws = Strain.compute(we, model: model)
            workouts[i].strain = (Strain.workoutScore(load: ws.load) * 10).rounded() / 10
            workouts[i].zoneMinutes = ws.zoneMinutes
            workouts[i].avgHR = ws.avgHR ?? 0
            workouts[i].maxHR = ws.maxHR ?? 0
            workouts[i].kcal = Calories.compute(we, profile: profile, model: model, vo2max: fitnessVO2).total
            workouts[i].id = try db.save(workouts[i])
        }
        d.workoutCount = workouts.count
        let workoutWindows = workouts.map { $0.start...$0.end }

        let energyFrom = main?.start ?? cycleStart
        let energyEpochs = Epochs.minutes(Epochs.slice(samples, from: energyFrom, to: d.cycleEnd!), from: energyFrom, to: d.cycleEnd!)
        let kcal = Calories.compute(energyEpochs, profile: profile, model: model, vo2max: fitnessVO2)
        d.kcal = kcal.total.rounded()
        d.activeKcal = kcal.active.rounded()
        // The day's average and peak heart rate over the same span as the calories: from falling asleep to the next
        // sleep, like the original strap (from waking up, the average came out ~9 lpm high).
        let wholeDay = Strain.compute(energyEpochs, model: model)
        d.avgHR = wholeDay.avgHR
        d.maxHR = wholeDay.maxHR

        // Sleep metrics.
        let pastWithSleep = past.filter { $0.sleepMinutes != nil }
        if let m = main {
            d.sleepId = m.id
            d.sleepStart = m.start
            d.sleepEnd = m.end
            // Daytime sleep the user called "sleep" counts fully; naps only lower tomorrow's need.
            let extra = daySleeps.reduce(0) { $0 + $1.asleepMinutes }
            let asleep = m.asleepMinutes + extra
            d.sleepMinutes = asleep
            d.inBedMinutes = m.inBedMinutes
            d.sleepEfficiency = m.efficiency
            d.restorativeMinutes = m.restorativeMinutes
            d.deepMinutes = m.minutesDeep
            d.remMinutes = m.minutesREM
            d.lightMinutes = m.minutesLight
            d.awakeMinutes = m.minutesAwake
            d.disturbances = m.disturbances
            d.hrv = m.hrv
            d.rhr = m.rhr
            d.respRate = m.respRate
            d.spo2 = m.spo2
            d.skinTemp = m.skinTemp

            let prevDay = past.last { $0.day == yesterday }
            // Debt carried into this night's need: last night's debt and last night's shortfall against its need
            // without debt (WHOOP's "sleep debt" is this same top-up of the need).
            var debt = 0.0
            if let p = prevDay, let pn = p.sleepNeedMinutes, let ps = p.sleepMinutes {
                let prevDebt = p.sleepDebtMinutes ?? 0
                debt = SleepCoach.debt(previousDebt: prevDebt, previousShortfall: pn - prevDebt - ps)
            }
            d.sleepDebtMinutes = debt.rounded()
            let need = SleepCoach.need(baseHours: profile.sleepNeedHours, previousStrain: prevDay?.strain,
                                       debtMinutes: debt, napMinutes: prevDay?.napMinutes ?? 0)
            d.sleepNeedMinutes = need.rounded()
            sufficiency = SleepCoach.sufficiency(asleepMinutes: asleep, needMinutes: need)
            let prevTimes = pastWithSleep.suffix(4).compactMap { p -> (onset: Double, wake: Double)? in
                guard let s = p.sleepStart, let e = p.sleepEnd else { return nil }
                return (SleepCoach.minutesAfterMidnight(ts: s, calendar: calendar), SleepCoach.minutesAfterMidnight(ts: e, calendar: calendar))
            }
            let recentSleeps = try db.sleeps(from: m.end - 6 * 86400, to: m.end).filter { $0.end <= m.end }
            d.sleepConsistency = SleepCoach.consistency(sessions: recentSleeps, wake: m.end) ?? SleepCoach.consistency(
                onsetMinutes: SleepCoach.minutesAfterMidnight(ts: m.start, calendar: calendar),
                wakeMinutes: SleepCoach.minutesAfterMidnight(ts: m.end, calendar: calendar),
                previous: prevTimes)
            d.sleepPerformance = SleepCoach.performance(sufficiency: sufficiency ?? 0, consistency: d.sleepConsistency,
                                                        efficiency: d.sleepEfficiency)
        }
        d.napMinutes = naps.isEmpty ? nil : naps.reduce(0) { $0 + $1.asleepMinutes }

        // Recovery against personal baselines (only days before this one).
        let baselines = Baselines.from(history: past)
        let rec = Recovery.compute(hrv: d.hrv, rhr: d.rhr, resp: d.respRate, skinTemp: d.skinTemp, spo2: nil,
                                   sleepSufficiency: sufficiency, baselines: baselines)
        d.recovery = main == nil ? nil : rec.score
        d.calibrating = rec.calibrating
        d.contributors = rec.contributors
        d.skinTempDeviation = rec.skinTempDeviation

        // Cardiac cost of daily life: beats above resting while awake, outside workouts and naps.
        let busy = workoutWindows + naps.map { $0.start...$0.end }
        var extra = 0.0
        var counted = 0
        for e in cycleEpochs where e.worn {
            guard let hr = e.hr, !busy.contains(where: { $0.contains(e.ts) }) else { continue }
            extra += max(0, hr - model.restingHR)
            counted += 1
        }
        d.extraBeats = counted >= 120 ? extra.rounded() : nil

        // The calm reference: heart rate and HRV of your still, awake moments (outside workouts, the recovery after
        // them and naps), over two weeks. Stress itself is per minute against it.
        let excluding = workouts.map { $0.start...($0.end + Stress.postWorkoutMinutes * 60) } + naps.map { $0.start...$0.end }
        let still = Stress.stillWindows(samples: samples, epochs: cycleEpochs, from: cycleStart, to: d.cycleEnd!,
                                        excluding: excluding, stillThreshold: stillThr)
        let todayCalm = Stress.calmReference(still)
        d.calmHR = todayCalm.hr
        d.calmHRV = todayCalm.hrv
        let calmHRs = past.suffix(14).compactMap { $0.calmHR } + [todayCalm.hr].compactMap { $0 }
        let calmHRVs = past.suffix(14).compactMap { $0.calmHRV } + [todayCalm.hrv].compactMap { $0 }
        // One day is no baseline: against a single afternoon, an ordinary evening read as "high stress".
        if past.suffix(14).compactMap({ $0.calmHR }).count >= Stress.minBaselineDays, let refHR = Stats.median(calmHRs) {
            // From going to bed: the night sits between two cycles and gets its (low, like the pulse) stress too.
            let from = min(main?.start ?? cycleStart, cycleStart)
            let origin = from - from % 60
            let epochs = from < cycleStart
                ? Epochs.minutes(Epochs.slice(samples, from: from, to: d.cycleEnd!), from: from, to: d.cycleEnd!) : cycleEpochs
            var minutes = [Double?](repeating: nil, count: max(0, (d.cycleEnd! - origin) / 60))
            for w in Stress.everyMinute(samples: samples, epochs: epochs, calmHR: refHR, calmHRV: Stats.median(calmHRVs),
                                        stillThreshold: stillThr, workouts: workouts.map { $0.start...$0.end }) {
                let i = (w.ts - origin) / 60
                if i >= 0 && i < minutes.count { minutes[i] = (w.score * 100).rounded() / 100 }
            }
            while let last = minutes.last, last == nil { minutes.removeLast() }
            if minutes.contains(where: { $0 != nil }) {
                d.stressMinutes = minutes
                d.stressOrigin = origin
            }
            // The day's numbers from those same minutes, awake and outside workouts and the 90 minutes after them,
            // with the same sessions the app reads back for the 21:00 summary (`StressSummary.split`): the workouts
            // of the cycle without breathing sessions, and the naps and daytime sleeps starting 10:00–22:00.
            let daytime = try db.sleeps(from: dayStart, to: dayStart + 86_400).filter { s in
                guard s.id != main?.id || s.isNap else { return false }
                return (10..<22).contains(calendar.component(.hour, from: Date(timeIntervalSince1970: TimeInterval(s.start))))
            }
            let daily = StressSummary.daily(minutes: minutes, origin: origin, wake: cycleStart,
                                            workouts: workouts.filter { !Breathwork.activityNames.contains($0.sport) }.map { $0.start...$0.end },
                                            naps: daytime.map { $0.start...$0.end }, calendar: calendar)
            if daily.counted > 0 {
                d.stressAvg = daily.avg
                d.stressHighMinutes = Double(daily.highMinutes)
                d.stressHourly = daily.hourly
            }
        }

        // Fitness.
        let rhrForFitness = baselines.rhr?.center ?? d.rhr
        if let r = rhrForFitness {
            d.vo2max = Fitness.passiveVO2(restingHR: r, recent: past.suffix(27) + [d], profile: profile).map { ($0 * 10).rounded() / 10 }
        }
        return d
    }
}
