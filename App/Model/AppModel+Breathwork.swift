import Foundation
import CoreMotion
import UserNotifications
import PulseStore
import PulseAnalytics

/// A finished guided-breathing session, kept next to the activity it was logged as.
struct BreathworkRecord: Codable, Identifiable, Equatable {
    var id: Int { summary.start }
    var summary: Breathwork.Summary
}

/// Live state of the stress alert (lives in `AppModel.stressAlertState`).
final class StressAlertState {
    var readings: [(t: Double, stress: Double, still: Bool)] = []
    var lastAlert: Double?
    var lastCheck: Double = 0
    var lastMovement: Double = 0
    var motionStarted = false
    let motion = CMMotionActivityManager()
}

extension AppModel {
    static let breathworkKey = "breathwork.sessions"
    static let breathworkSettingsKey = "breathwork.settings"
    /// The 21:00 stress summary (on by default).
    static let stressAlertKey = "pulso.stressAlert"
    /// Alerts in the moment (strap tap + notification when stress stays high). Off by default: with them on, a
    /// normal day brought six; the evening summary says the same once.
    static let stressMomentKey = "pulse.stressAlert.moments"
    static let stressAlertLastKey = "pulso.stressAlert.last"
    static let stressAlertRunKey = "pulso.stressAlert.run"

    var breathworkRecords: [BreathworkRecord] { db.getList(BreathworkRecord.self, for: Self.breathworkKey) }

    func breathworkSettings(_ kind: Breathwork.Kind) -> Breathwork.Settings {
        let all = db.get([String: Breathwork.Settings].self, for: Self.breathworkSettingsKey) ?? [:]
        return all[kind.rawValue] ?? (kind == .alert ? .init(breaths: 30, rounds: 3) : .init(minutes: kind == .sleep ? 3 : 5))
    }

    func saveBreathworkSettings(_ s: Breathwork.Settings, for kind: Breathwork.Kind) {
        var all = db.get([String: Breathwork.Settings].self, for: Self.breathworkSettingsKey) ?? [:]
        all[kind.rawValue] = s
        try? db.set(all, for: Self.breathworkSettingsKey)
    }

    /// Keeps the session and logs it as an activity of the day.
    func saveBreathwork(_ summary: Breathwork.Summary) {
        var all = breathworkRecords
        all.append(BreathworkRecord(summary: summary))
        try? db.setList(all, for: Self.breathworkKey)
        saveWorkout(Workout(start: summary.start, end: max(summary.end, summary.start + 60), sport: Breathwork.activityName(summary.kind),
                            source: .manual))
        objectWillChange.send()
    }

    func breathworkRecord(for workout: Workout) -> BreathworkRecord? {
        breathworkRecords.first { abs($0.summary.start - workout.start) <= 5 && Breathwork.activityName($0.summary.kind) == workout.sport }
    }

    /// Sessions of a kind in the 30 days before a time, for the "vs. your range" comparisons.
    func breathworkHistory(_ kind: Breathwork.Kind, before ts: Int) -> [Breathwork.Summary] {
        breathworkRecords.map(\.summary).filter { $0.kind == kind && $0.start < ts && $0.start >= ts - 30 * 86_400 }
    }

    var stressAlertEnabled: Bool { UserDefaults.standard.object(forKey: Self.stressAlertKey) as? Bool ?? true }
    var stressMomentAlerts: Bool { UserDefaults.standard.bool(forKey: Self.stressMomentKey) }

    /// Called with every live beat: every 30 s, reads your stress from the last minute of beats; still and high for
    /// five minutes, the strap taps you and a notification offers a short breathing session.
    func checkStressAlert(at date: Date) {
        guard stressMomentAlerts, liveWorkout == nil, !likelyAsleep(date) else { return }
        let s = stressAlertState
        let now = date.timeIntervalSince1970
        startMotionIfNeeded()
        guard now - s.lastCheck >= 30 else { return }
        s.lastCheck = now
        guard let stress = LiveMetrics.scan(beats(since: date.addingTimeInterval(-60)), baseline: liveBaseline)?.stress else { return }
        let still = CMMotionActivityManager.isActivityAvailable() ? now - s.lastMovement > 300 : true
        s.readings.append((now, stress, still))
        s.readings.removeAll { $0.t < now - 600 }
        guard StressAlert.shouldAlert(s.readings, now: now, lastAlert: lastStressAlert) else { return }
        sendStressAlert(at: now, since: nil)
    }

    /// After each download, the same alert from the downloaded minutes, so it also works with the live stream off
    /// (phone locked, app in the background).
    func checkStressFromDownload() {
        guard stressMomentAlerts, liveWorkout == nil, let today = day(currentDayKey), let cs = today.cycleStart,
              let newestIndex = today.stressMinutes.lastIndex(where: { $0 != nil }) else { return }
        let origin = today.stressOrigin ?? cs - cs % 60
        let now = Date().timeIntervalSince1970
        guard let start = StressAlert.recentRun(today.stressMinutes, origin: origin, now: Int(now)),
              start > UserDefaults.standard.integer(forKey: Self.stressAlertRunKey),
              now - (lastStressAlert ?? 0) >= StressAlert.quietHours * 3600 else { return }
        let newest = origin + newestIndex * 60
        guard !likelyAsleep(Date(timeIntervalSince1970: TimeInterval(newest))) else { return }
        // A pulse raised by a workout (or the 90 min after it) isn't the stress this is about.
        guard !workouts(for: today).contains(where: { $0.start <= newest && $0.end + StressSummary.afterActivity >= start }) else { return }
        UserDefaults.standard.set(start, forKey: Self.stressAlertRunKey)
        sendStressAlert(at: now, since: start)
    }

    /// Last stress alert from any path (live, download, or the hourly one of Más → Avisos), kept across launches so
    /// a relaunch in the background doesn't tap you twice.
    var lastStressAlert: Double? {
        let saved = UserDefaults.standard.double(forKey: Self.stressAlertLastKey)
        return max(stressAlertState.lastAlert ?? 0, saved) > 0 ? max(stressAlertState.lastAlert ?? 0, saved) : nil
    }

    /// Starts the quiet hour (`StressAlert.quietHours`) shared by this alert and the hourly stress notice.
    func noteStressAlert(at now: Double) {
        stressAlertState.lastAlert = now
        UserDefaults.standard.set(now, forKey: Self.stressAlertLastKey)
    }

    private func sendStressAlert(at now: Double, since: Int?) {
        guard !AppMode.demoSession else { return }
        noteStressAlert(at: now)
        strap.buzz(loops: 2)
        let content = UNMutableNotificationContent()
        content.title = "Llevas un rato con el estrés alto"
        content.body = (since.map { "Desde las \(Fmt.time($0)). " } ?? "") + "¿2 minutos de suspiro fisiológico? Abre Live y la pulsera te marca el ritmo."
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "stress-alert-\(Int(now))", content: content, trigger: nil))
    }

    /// Inside your usual sleep window (from your recent nights, 23:00–07:30 until there are three), never tap you.
    func likelyAsleep(_ date: Date) -> Bool {
        let recent = days.suffix(14)
        let window = StressSummary.sleepWindow(starts: recent.compactMap(\.sleepStart), ends: recent.compactMap(\.sleepEnd))
            ?? (23 * 60, 7 * 60 + 30)
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return StressSummary.contains(window, clock: (c.hour ?? 0) * 60 + (c.minute ?? 0))
    }

    /// The day's stress from its minutes with the same sessions the analysis used: the numbers of
    /// `DaySummary.stressAvg/stressHighMinutes/stressHourly`, plus time per level and where the high minutes were.
    func stressDaily(for day: DaySummary) -> StressSummary.Daily? {
        guard let cs = day.cycleStart, !day.stressMinutes.isEmpty else { return nil }
        return StressSummary.daily(minutes: day.stressMinutes, origin: day.stressOrigin ?? cs - cs % 60, wake: cs,
                                   workouts: workouts(for: day).filter { !Breathwork.activityNames.contains($0.sport) }.map { $0.start...$0.end },
                                   naps: daytimeSleeps(on: day.day).map { $0.start...$0.end })
    }

    /// The day's high-stress minutes split by what was going on (`counted` is the day's «estrés alto»).
    func stressSplit(for day: DaySummary) -> StressSummary.Split? {
        stressDaily(for: day)?.split
    }

    /// Leads with the same number as Salud (high stress awake, outside workouts and the 90 min after them), then
    /// says where it happened, and apart the high minutes in workouts or asleep.
    static func stressSummaryText(_ s: StressSummary.Split) -> String {
        guard s.total > 0 else { return "Hoy no has tenido ratos de estrés alto." }
        var text: String
        if s.counted == 0 {
            text = "Hoy no has tenido estrés alto sin contar entrenos ni sueño."
        } else {
            let waking = "\(Fmt.hm(Double(s.waking))) al despertar o alrededor de una siesta"
            let other = "\(Fmt.hm(Double(s.other))) sin relación con tu actividad ni tu sueño"
            let detail = s.waking > 0 && s.other > 0 ? ": \(waking) y \(other)" : (s.waking > 0 ? ", todo al despertar o alrededor de una siesta" : "")
            text = "Hoy estuviste \(Fmt.hm(Double(s.counted))) en estrés alto sin contar entrenos ni sueño\(detail)."
        }
        var apart: [String] = []
        if s.activity > 0 { apart.append("\(Fmt.hm(Double(s.activity))) en entrenos o justo después") }
        if s.asleep > 0 { apart.append("\(Fmt.hm(Double(s.asleep))) mientras dormías") }
        if !apart.isEmpty { text += " Aparte, " + apart.joined(separator: " y ") + "." }
        return text
    }

    /// The 21:00 notice, in one line: the day's high stress (the same number as Salud: awake, outside workouts and
    /// sleep) against a normal day of yours. Where it happened stays in the app, not in the notification.
    static func stressNotificationText(_ s: StressSummary.Split, usual: Int?) -> String {
        guard s.counted > 0 else { return "Hoy no has tenido ratos de estrés alto." }
        var text = "Hoy has tenido \(Fmt.hm(Double(s.counted))) de estrés alto"
        if let usual, usual > 0 {
            let diff = s.counted - usual
            let how = abs(diff) <= 15 ? "como en un día normal" : (diff > 0 ? "más que en un día normal" : "menos que en un día normal")
            text += ", \(how) (\(Fmt.hm(Double(usual))))"
        }
        return text + "."
    }

    /// Median high-stress minutes of your last 14 days (needs 5 with data).
    func usualStressMinutes(before day: String) -> Int? {
        let values = days.filter { $0.day < day }.suffix(14).compactMap { stressSplit(for: $0)?.counted }.sorted()
        guard values.count >= 5 else { return nil }
        return values[values.count / 2]
    }

    /// The evening summary at 21:00, refreshed with every analysis so it carries the day's latest numbers.
    func scheduleStressSummary() {
        // Only the calendar day's own summary: before waking, Pulse's day is still yesterday's, and scheduling it
        // then sent a second 21:00 notice with yesterday's numbers.
        let calendarDay = DayKey.string(Date())
        guard stressAlertEnabled, !AppMode.demoSession, currentDayKey == calendarDay, let today = day(calendarDay), let s = stressSplit(for: today) else { return }
        var at = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        at.hour = 21
        guard let fire = Calendar.current.date(from: at), fire > Date() else { return }
        let content = UNMutableNotificationContent()
        content.title = "Tu estrés de hoy"
        content.body = Self.stressNotificationText(s, usual: usualStressMinutes(before: calendarDay))
        let trigger = UNCalendarNotificationTrigger(dateMatching: at, repeats: false)
        let id = "stress-summary-\(calendarDay)"
        let center = UNUserNotificationCenter.current()
        // Any other summary still pending (an older day's, or one scheduled by an earlier version) goes.
        center.getPendingNotificationRequests { pending in
            let stale = pending.map(\.identifier).filter { $0.hasPrefix("stress-summary-") && $0 != id }
            center.removePendingNotificationRequests(withIdentifiers: stale)
        }
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    private func startMotionIfNeeded() {
        let s = stressAlertState
        guard !s.motionStarted, CMMotionActivityManager.isActivityAvailable() else { return }
        s.motionStarted = true
        s.motion.startActivityUpdates(to: .main) { activity in
            guard let a = activity, a.walking || a.running || a.cycling || a.automotive else { return }
            s.lastMovement = Date().timeIntervalSince1970
        }
    }
}
