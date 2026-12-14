import Foundation
import SwiftUI
import UIKit
import Combine
import UserNotifications
import WhoopProtocol
import PulseStore
import PulseAnalytics
import PulseFeatures
import PulseIntegrations
import PulseECG
import PulseIntelligence

struct LivePoint: Identifiable, Equatable {
    let id = UUID()
    let date: Date
    let hr: Int
}

struct LiveWorkout: Equatable {
    var start: Date
    var sport: String
    var load: Double = 0
    var kcal: Double = 0
    var maxHR: Int = 0
    var hrSum: Double = 0
    var hrCount: Int = 0
    /// Lap timestamps (unix seconds).
    var laps: [Int] = []
    /// Interval plan being followed, if any.
    var planID: String?
    /// Zone 1…5 to stay in (vibrates when you leave it), nil = off.
    var targetZone: Int?
    var lapStats: [LiveMetrics.Lap] = []
}

/// App-wide state. All published properties live on the main actor; heavy analysis runs on a
/// background queue and publishes the results back.
@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    // Strap
    @Published var strapState: StrapState = .noStrap
    /// Since when the app has been trying to reach the paired strap without success (nil = connected or not trying).
    var connectingSince: Date?
    /// The paired strap has not connected after `connectGrace` of trying: Hoy says so with a retry.
    @Published var connectStuck = false
    static let connectGrace: TimeInterval = 20
    @Published var identity = StrapIdentity()
    @Published var battery: Double?
    @Published var charging: Bool?
    @Published var lastSync: Date?
    /// Newest stored strap second; tells "night not downloaded yet" apart from "night not found".
    @Published var lastSampleTs: Int?
    @Published var log: [String] = []
    /// Since when the strap has been off the wrist (nil = on the wrist / unknown).
    @Published var offWristSince: Date?

    // Data
    @Published var days: [DaySummary] = [] { didSet { daysVersion &+= 1 } }
    /// Bumped on every change of `days`: derived values that scan all the days are cached against it, since the
    /// views redraw on any published change (each step of a download) and recomputing them made the app lag.
    private(set) var daysVersion = 0
    var vitalsCache: (key: String, value: [VitalReading])?
    var tonightPlanCache: (key: String, alarms: [AlarmConfig], profile: Profile, value: SleepPlanner.Plan?)?
    /// Coach advice and the day's stress curve per day, against `daysVersion` (+ `trainingLoadVersion` for the coach).
    var coachCache: (version: String, byDay: [String: DailyCoach.Advice]) = ("", [:])
    var stressPointsCache: (version: Int, byDay: [String: [(ts: Int, v: Double)]]) = (-1, [:])
    /// Edad Pulso and its 26-week trend, computed once per reload instead of on every redraw.
    var sleepCache: [Int64: SleepSession?] = [:]
    var daytimeSleepCache: [String: [SleepSession]] = [:]
    @Published var pulseAge: PulseAge.Result?
    @Published var ageTrend: [(day: String, age: Double)] = []
    @Published var selectedDay: String = DayKey.string(Date())
    /// The selected day follows the cycle in progress (it moves to the new day after you wake up).
    var followCurrent = true
    /// Inicio's month calendar (opened by tapping the date) is showing.
    @Published var showDayPicker = false
    @Published var profile: Profile
    @Published var analyzing = false
    /// Oldest and newest second stored by the download in progress (nil = not downloading).
    @Published var syncSpan: (first: Int, last: Int)?
    /// A download with a real backlog (more than `catchUpBacklog`) and the analysis after it: Hoy shows the loading ring.
    @Published var catchingUp = false { didSet { if catchingUp != oldValue { catchUpHidden = false } } }
    /// The user tapped «Seguir usando Pulse» on the loading screen: hidden until the next big download.
    @Published var catchUpHidden = false
    static let catchUpBacklog = 2 * 3600
    @Published var analysisProgress: Double = 0
    @Published var insights: [Insight] = []
    @Published var errorMessage: String?
    /// The real database couldn't open and the app runs on one in tmp: nothing is confirmed to the strap and no
    /// automatic copy is made (it would rotate the good ones out).
    private(set) var dbIsTemporary = false
    @Published var rawSampleCount = 0
    @Published var trainingLoad: [TrainingLoad.Point] = [] { didSet { trainingLoadVersion &+= 1 } }
    private(set) var trainingLoadVersion = 0

    // Live
    let stressAlertState = StressAlertState()
    @Published var liveHR: Int?
    @Published var liveRMSSD: Double?
    @Published var livePoints: [LivePoint] = []
    @Published var liveWorkout: LiveWorkout?
    var liveRR: [Double] = []
    var lastLiveAt: Date?
    /// Last ~6 minutes of beats (time + R-R) for the scan, Poincaré, coherence and tests.
    var liveBeats: [LiveMetrics.Beat] = []
    /// Silent sleep-onset test running (AppModel+SleepOnset) and all its beats since it started.
    @Published var onsetTrial: SleepOnsetWatch.Trial?
    var onsetBeats: [LiveMetrics.Beat] = []
    var onsetLastCheck: Double = 0
    /// Load added by the live stream since the last download (live day strain).
    var liveExtraLoad = 0.0
    var zoneGuard: LiveMetrics.ZoneGuard?
    /// Running live test or breathing session and the last outcome of each (AppModel+LiveTests).
    @Published var liveLab = LiveLab()

    // Features
    @Published var settings: FeatureSettings
    @Published var alarms: [AlarmConfig]
    @Published var alertPrefs: AlertPreferences
    /// Human-readable state of tonight's alarm ("Vigilando sueño ligero…", "Sonando", …).
    @Published var alarmStatus: String?
    @Published var alarmRinging = false
    @Published var wakeCallTest: WakeCallTest?
    @Published var intervalStatus: (step: String, remaining: Int, next: String?)?
    @Published var broadcastStatus = "Apagado"
    @Published var ecgRecordings: [ECGRecording] = []
    @Published var ecgSession: ECGSessionBuilder?
    @Published var ecgProgress: Double = 0
    @Published var importStatus: String?
    @Published var breathingGuideActive = false
    /// Derived metrics, patterns and forecast (recomputed after each analysis).
    @Published var intelligence: IntelligenceReport?
    /// Straps found by the last scan (nothing connects until one is chosen).
    @Published var discoveredStraps: [DiscoveredStrap] = []

    let db: PulseDatabase
    let strap = StrapManager()
    let health = HealthExporter()
    let strava = StravaService()
    let broadcaster = HRBroadcaster()
    let alarmBackup = AlarmBackup()
    let voice = VoiceCoach()
    let analysisQueue = DispatchQueue(label: "pulso.analysis", qos: .utility)
    lazy var engine = DayEngine(db: db)

    // Runtime (not published)
    var wakeSession: WakeSession?
    var intervalRunner: IntervalRunner?
    var hapticQueue: [(at: Date, loops: UInt8)] = []
    var ticker: Timer?
    var mgDecoder = MGECGDecoder()
    var lastAlertEvaluation: Date?
    var lastImport: Date?
    var lastActivityUpdate: Date?
    var ecgSimulatedSamples: [Float]?
    var ecgSimulatedStart: Date?
    @Published var lastFinishedECG: Int64?

    init() {
        AppModel.applyPendingRestore()
        let defaultPath = try? PulseDatabase.defaultPath()
        var temporary = defaultPath == nil
        do {
            db = try PulseDatabase(path: defaultPath ?? NSTemporaryDirectory() + "pulso.sqlite")
        } catch {
            // Last resort: an in-temp database so the app still opens.
            db = try! PulseDatabase(path: NSTemporaryDirectory() + "pulso-fallback.sqlite")
            temporary = true
        }
        profile = db.profile
        settings = db.get(FeatureSettings.self, for: "settings") ?? FeatureSettings()
        alarms = db.getList(AlarmConfig.self, for: "alarms")
        alertPrefs = db.get(AlertPreferences.self, for: "alertPrefs") ?? AlertPreferences()
        // Dec 2026: stress notices during the day were too many (six a day); only the 21:00 summary stays on.
        if !UserDefaults.standard.bool(forKey: "migration.stressQuiet") {
            UserDefaults.standard.set(true, forKey: "migration.stressQuiet")
            alertPrefs.enabled[.stress] = false
            try? db.set(alertPrefs, for: "alertPrefs")
        }
        lastSync = db.get(Date.self, for: "lastSync")
        strap.delegate = self
        let database = db
        // iOS may purge a database in tmp: with one, nothing is confirmed to the strap, which keeps its copy.
        dbIsTemporary = temporary
        if !temporary {
            strap.persist = { samples in try database.insert(samples) }
            strap.persistUndecoded = { frames in try database.insertUndecoded(frames) }
        }
        migrateLegacyAlarm()
        migrateRetentionDefault()
        migrateHealthOtherSport()
        reload()
        // After a restore, the seconds the copy lacks come back first (queued before any recompute below).
        let mergingRestore = resumeRestoreMerge()
        // Numbers computed by an older version of the algorithms are recomputed from the raw seconds
        // (imports, journal, manual sleeps and workouts are kept). The version is stamped only when that
        // full recompute succeeds (see recompute()), so an interrupted run is retried on the next launch.
        // A restored light copy has no seconds yet, but the merge queued above brings them back first.
        if db.get(Int.self, for: DayEngine.derivedVersionKey) != DayEngine.derivedVersion {
            if ((try? db.hasSamples()) == true || mergingRestore) && !AppMode.screenshots {
                recompute(fromDay: nil)
            } else {
                try? db.set(DayEngine.derivedVersion, for: DayEngine.derivedVersionKey)
            }
        }
        startTicker()
        autoBackupIfDue()
        NotificationService.shared.setup()
        watchForTermination()
        NotificationService.shared.onAction = { [weak self] action, category, id in
            self?.handleNotificationAction(action, category: category, id: id)
        }
        broadcaster.onState = { [weak self] s in self?.broadcastStatus = s }
        if settings.hrBroadcast {
            broadcaster.start()
            setLive(true, client: "broadcast")
        }
        ecgRecordings = (try? db.ecgRecordings(withSamples: false)) ?? []
        refreshIntelligence()
    }

    var hasOnboarded: Bool {
        get { UserDefaults.standard.bool(forKey: "pulso.onboarded") }
        set {
            UserDefaults.standard.set(newValue, forKey: "pulso.onboarded")
            objectWillChange.send()
        }
    }

    // MARK: - Derived

    /// The cycle in progress: today's once you've slept, yesterday's until then (as in WHOOP). The hours
    /// between midnight and going to bed belong to yesterday's cycle.
    var currentDayKey: String {
        let t = DayKey.string(Date())
        if days.contains(where: { $0.day == t }) { return t }
        let y = DayKey.shift(t, days: -1)
        return days.contains(where: { $0.day == y }) ? y : t
    }

    /// Live tests only need beats arriving: the 5.0 often refuses the vendor handshake but still streams the
    /// standard heart-rate service. Returns why a test can't start yet, or nil when it can.
    var liveToolBlocker: String? {
        if let at = lastLiveAt, liveHR != nil, Date().timeIntervalSince(at) < 6 { return nil }
        switch strapState {
        case .noStrap: return "Primero vincula tu pulsera en Más → Pulsera."
        case .bluetoothOff: return "Activa el Bluetooth del iPhone."
        case .unauthorized: return "Pulse no tiene permiso de Bluetooth: actívalo en Ajustes."
        case .scanning, .connecting, .pairing: return "Conectando con la pulsera…"
        default: return "Esperando tu pulso: ajusta la pulsera a la muñeca, con el sensor contra la piel."
        }
    }

    /// Whether last night is missing from the cycle on screen (see `NightStatus`).
    var nightStatus: NightStatus {
        NightStatus.evaluate(now: Date(), currentCycleDay: currentDayKey,
                             recentCycleStarts: days.suffix(15).compactMap(\.cycleStart), lastSampleTs: lastSampleTs)
    }

    /// The current cycle's summary.
    var today: DaySummary? { days.last { $0.day == currentDayKey } }

    /// "HOY" for the cycle in progress, "DOM., NOV. 15" for the others.
    func cycleTitle(_ key: String) -> String {
        guard key != currentDayKey else { return "HOY" }
        guard let d = DayKey.date(key) else { return Fmt.shortDay(key) }
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "EEE"
        let weekday = f.string(from: d).replacingOccurrences(of: ".", with: "").uppercased()
        return "\(weekday)., \(Fmt.shortDay(key))"
    }

    var selected: DaySummary? { days.first { $0.day == selectedDay } }

    func day(_ key: String) -> DaySummary? { days.first { $0.day == key } }

    var baselines: Baselines {
        Baselines.from(history: days.filter { $0.day < selectedDay })
    }

    var heartRateModel: HeartRateModel {
        // Same as the day engine: rolling 14-day resting HR.
        let rhr = Stats.median(days.suffix(14).compactMap { $0.rhr }) ?? 60
        let maxHR = HeartRateModel.maxHR(override: profile.maxHROverride, age: profile.age,
                                         dailyPeaks: days.suffix(180).compactMap { $0.maxHR })
        return HeartRateModel(restingHR: rhr, maxHR: maxHR)
    }

    /// Illness / vital-signs check of the selected day against the days before it.
    func healthAssessment(for day: DaySummary) -> HealthMonitor.Assessment {
        HealthMonitor.assess(day, history: days.filter { $0.day < day.day })
    }

    /// Strain target and advice for the selected day.
    func coachAdvice(for day: DaySummary) -> DailyCoach.Advice {
        // Scans every day (health check + load): cached, since Hoy and Actividad ask for it on every redraw.
        let version = "\(daysVersion)|\(trainingLoadVersion)"
        if coachCache.version != version { coachCache = (version, [:]) }
        // The day passed in may be newer than `days` (an edit not yet reloaded): only cache what matches.
        let cacheable = self.day(day.day) == day
        if cacheable, let hit = coachCache.byDay[day.day] { return hit }
        let load = trainingLoad.filter { $0.day <= day.day }
        let advice = DailyCoach.advice(recovery: day.recovery, load: load, health: healthAssessment(for: day),
                                       sleepDebtMinutes: day.sleepDebtMinutes)
        if cacheable { coachCache.byDay[day.day] = advice }
        return advice
    }

    /// Tonight's bedtime plan for the next wake time (alarm, else the usual wake time).
    var tonightPlan: SleepPlanner.Plan? {
        // Depends on the clock too (next wake time): recomputed at most once a minute.
        let key = "\(daysVersion)|\(Int(Date().timeIntervalSince1970) / 60)"
        if let c = tonightPlanCache, c.key == key, c.alarms == alarms, c.profile == profile { return c.value }
        let value: SleepPlanner.Plan? = {
            guard let wake = nextWakeDate else { return nil }
            let need = SleepPlanner.tonightNeed(profile: profile, today: today, recent: days)
            return SleepPlanner.plan(wake: wake, needMinutes: need, recent: days)
        }()
        tonightPlanCache = (key, alarms, profile, value)
        return value
    }

    var nextWakeDate: Date? {
        if let a = AlarmPlanner.next(alarms, after: Date()) { return a.latest }
        guard let m = SleepPlanner.typicalWakeMinutes(days) else { return nil }
        return Calendar.current.nextDate(after: Date(), matching: DateComponents(hour: Int(m) / 60, minute: Int(m) % 60),
                                         matchingPolicy: .nextTime)
    }

    /// Jumps to a day (the calendar on Inicio); days after today are ignored.
    func selectDay(_ key: String) {
        guard key <= currentDayKey else { return }
        followCurrent = key == currentDayKey
        selectedDay = key
    }

    func shiftSelectedDay(_ delta: Int) {
        let next = DayKey.shift(selectedDay, days: delta)
        guard next <= currentDayKey else { return }
        followCurrent = next == currentDayKey
        selectedDay = next
    }

    // MARK: - Loading

    func reload() {
        do {
            let from = DayKey.shift(DayKey.string(Date()), days: -400)
            let measured = try db.days(from: from, to: "9999-12-31")
            // Days imported from WHOOP fill the history where the strap has nothing of its own.
            let imported = try db.importedDays().filter { $0.day >= from }
            sleepCache = [:]
            daytimeSleepCache = [:]
            days = HistoryMerge.days(measured: measured, imported: imported, profile: profile,
                                         workouts: (try? db.workouts(from: Int(Date().timeIntervalSince1970) - 500 * 86400, to: Int(Date().timeIntervalSince1970) + 86400)) ?? [])
            liveExtraLoad = 0
            refreshPulseAge()
            let journal = try db.allJournal()
            insights = Insights.compute(journal: journal, days: days)
            trainingLoad = TrainingLoad.series(days, through: DayKey.string(Date()))
            // Keep showing the cycle in progress unless the user went to another day.
            if followCurrent { selectedDay = currentDayKey }
            notifySleepQuestions()
            if rawSampleCount == 0, (try? db.hasSamples()) == true { rawSampleCount = 1 }
            refreshSampleCount()
            updateWidget()
            scheduleStressSummary()
        } catch {
            errorMessage = "No se pudieron leer los datos: \(error)"
        }
    }

    func refreshPulseAge() {
        let today = currentDayKey
        let workouts = (try? db.workouts(from: Int(Date().timeIntervalSince1970) - 400 * 86400, to: Int(Date().timeIntervalSince1970) + 86400)) ?? []
        // Edad Pulso moves once a week: it is calculated as of this week's Monday.
        let monday = Self.weekStart(today)
        pulseAge = PulseAge.compute(days: days, profile: profile, today: monday, workouts: workouts)
        ageTrend = (0..<26).reversed().compactMap { w -> (day: String, age: Double)? in
            let end = DayKey.shift(monday, days: -7 * w)
            let r = PulseAge.compute(days: days.filter { $0.day <= end }, profile: profile, today: end, workouts: workouts)
            // A week only shows once most habits are measured: fewer would make the line jump as data comes and goes.
            guard r.measured >= 5 else { return nil }
            return r.pulseAge.map { (end, $0) }
        }
    }

    /// Monday of the week containing `day`.
    static func weekStart(_ day: String) -> String {
        guard let d = DayKey.date(day) else { return day }
        let weekday = Calendar(identifier: .gregorian).component(.weekday, from: d) // 1 = Sunday
        return DayKey.shift(day, days: -((weekday + 5) % 7))
    }

    /// Counting every stored second scans the table, so it runs off the main thread.
    func refreshSampleCount() {
        let db = self.db
        analysisQueue.async {
            let n = (try? db.sampleCount()) ?? 0
            let last = (try? db.sampleBounds())?.last
            Task { @MainActor in
                self.rawSampleCount = n
                self.lastSampleTs = last
            }
        }
    }

    func sleep(for day: DaySummary) -> SleepSession? {
        guard let id = day.sleepId else { return nil }
        // Screens ask on every redraw; a night (with its minute stages) is read once per reload.
        if let hit = sleepCache[id] { return hit }
        let s = try? db.sleep(id: id)
        sleepCache[id] = s
        return s
    }

    func naps(on day: String) -> [SleepSession] {
        guard let d = DayKey.date(day) else { return [] }
        let a = Int(d.timeIntervalSince1970)
        return ((try? db.sleeps(from: a, to: a + 86400)) ?? []).filter { $0.isNap }
    }

    /// Every daytime sleep of a day (naps and real sleep), excluding the night.
    func daytimeSleeps(on day: String) -> [SleepSession] {
        if let hit = daytimeSleepCache[day] { return hit }
        let list = loadDaytimeSleeps(on: day)
        daytimeSleepCache[day] = list
        return list
    }

    private func loadDaytimeSleeps(on day: String) -> [SleepSession] {
        guard let d = DayKey.date(day) else { return [] }
        let a = Int(d.timeIntervalSince1970)
        let main = self.day(day)?.sleepId
        return ((try? db.sleeps(from: a, to: a + 86400)) ?? []).filter { s in
            guard s.id != main || s.isNap else { return false }
            let hour = Calendar.current.component(.hour, from: Date(timeIntervalSince1970: TimeInterval(s.start)))
            return (10..<22).contains(hour)
        }
        .sorted { $0.start < $1.start }
    }

    func workouts(for day: DaySummary) -> [Workout] {
        guard let a = day.cycleStart, let b = day.cycleEnd else { return [] }
        return (try? db.workouts(from: a, to: b)) ?? []
    }

    func samples(from: Date, to: Date) -> [Sample] {
        (try? db.samples(from: Int(from.timeIntervalSince1970), to: Int(to.timeIntervalSince1970))) ?? []
    }

    /// Markers (double tap) and laps of a day.
    func markers(for day: DaySummary) -> [StoredEvent] {
        guard let a = day.cycleStart else { return [] }
        let b = day.cycleEnd ?? Int(Date().timeIntervalSince1970)
        let m = (try? db.events(kind: EventKind.marker, since: a)) ?? []
        let l = (try? db.events(kind: EventKind.lap, since: a)) ?? []
        return (m + l).filter { $0.ts < b }.sorted { $0.ts < $1.ts }
    }

    // MARK: - Analysis

    /// Recomputes from `fromDay` (default: two days before the oldest new data) through today.
    private var pendingRecompute: String??

    func recompute(fromDay: String? = nil) {
        guard !analyzing else {
            // Queue it: keep the earliest requested start (nil = everything).
            if let pending = pendingRecompute {
                if let a = pending, let b = fromDay { pendingRecompute = .some(min(a, b)) } else { pendingRecompute = .some(nil) }
            } else {
                pendingRecompute = .some(fromDay)
            }
            return
        }
        analyzing = true
        lastRecompute = Date()
        analysisProgress = 0
        let engine = self.engine
        analysisQueue.async {
            var failure: String?
            do {
                try engine.recompute(fromDay: fromDay, progress: { p in
                    Task { @MainActor in self.analysisProgress = p }
                })
            } catch {
                failure = "\(error)"
            }
            let message = failure
            Task { @MainActor in
                self.analyzing = false
                if self.pendingRecompute == nil, self.syncSpan == nil { self.catchingUp = false }
                if let message { self.errorMessage = "Error analizando: \(message)" }
                // Only a complete, successful pass over every day means all stored numbers come from the
                // current algorithms. A queued full run stamps it itself when it finishes.
                if fromDay == nil && message == nil {
                    try? self.db.set(DayEngine.derivedVersion, for: DayEngine.derivedVersionKey)
                }
                self.reload()
                self.refreshIntelligence()
                // Simulated days must never reach Apple Health as real samples.
                if !self.demoActive { self.exportToHealthIfEnabled() }
                self.evaluateAlerts(force: true)
                self.checkStressFromDownload()
                if let next = self.pendingRecompute {
                    self.pendingRecompute = nil
                    self.recompute(fromDay: next)
                }
            }
        }
    }

    // MARK: - Strap actions

    func connect() { strap.connect() }
    /// Lists nearby straps. Never connects by itself.
    func scanForStraps() {
        discoveredStraps = []
        strap.scan()
    }

    func stopScan() { strap.stopScan() }

    /// Pairs with the strap the user picked.
    func chooseStrap(_ s: DiscoveredStrap) {
        strap.choose(s.id)
        discoveredStraps = []
    }
    func forgetStrap() { strap.forget() }
    /// Pull to refresh: retries the connection if the strap isn't connected, then downloads.
    func syncNow() {
        if !strapState.isConnected { retryConnection() }
        strap.sync(force: true)
    }

    func retryConnection() {
        if strapState == .connecting { watchConnecting() }
        strap.retryConnection()
    }

    /// Starts (or restarts) the grace period of a connection attempt; after it, if still not connected, `connectStuck`.
    private func watchConnecting() {
        let since = Date()
        connectingSince = since
        connectStuck = false
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.connectGrace) { [weak self] in
            guard let self, self.connectingSince == since, self.strapState == .connecting else { return }
            self.connectStuck = true
        }
    }
    func buzz() { strap.buzz() }

    /// Screens that want the live stream (live view, workout, alarm window, breathing, broadcast).
    private var liveClients = Set<String>()
    /// Whether the strap was last told to stream (for the battery log).
    private(set) var liveStreamOn = false
    /// Clients that only show the pulse on screen. With the app in the background they don't count: the stream costs
    /// the strap a notification a second, and a screen left open on Live used to keep it going all day and night.
    private static let screenOnlyLiveClients: Set<String> = ["app", "view", "monitor", "scan", "poincare", "breathing", "orthostatic", "hrr", "maxhr"]

    /// When each client asked for the stream: anything but a workout, the alarm or the broadcast lets go on its own
    /// after `liveClientLimit`. A client whose "off" never came (a screen that didn't disappear, a session cut short)
    /// kept the stream on for days and the strap lasted 3-4 days instead of 2 weeks.
    private var liveClientSince: [String: Date] = [:]
    private var lastLiveEnforce: Date?
    private static let liveClientLimit: TimeInterval = 2 * 3600
    private static let unboundedLiveClients: Set<String> = ["workout", "alarm", "broadcast"]

    func setLive(_ on: Bool, client: String = "view") {
        if on {
            if liveClients.insert(client).inserted { liveClientSince[client] = Date() }
        } else {
            liveClients.remove(client)
            liveClientSince[client] = nil
        }
        applyLive()
    }

    /// Who keeps the live stream on right now (for the log and the battery screen).
    var liveReasons: [String] {
        var r = liveClients.sorted()
        if liveWorkout != nil, !r.contains("workout") { r.append("workout") }
        if settings.hrBroadcast, !r.contains("broadcast") { r.append("broadcast") }
        return r
    }

    private func expireLiveClients(now: Date = Date()) {
        for c in liveClients where !Self.unboundedLiveClients.contains(c) {
            if let t = liveClientSince[c], now.timeIntervalSince(t) > Self.liveClientLimit {
                liveClients.remove(c)
                liveClientSince[c] = nil
                appendLog("Directo: «\(c)» llevaba más de 2 h encendido, se apaga")
            }
        }
    }

    func applyLive() {
        expireLiveClients()
        let clients = UIApplication.shared.applicationState == .background ? liveClients.subtracting(Self.screenOnlyLiveClients) : liveClients
        let wanted = !clients.isEmpty || liveWorkout != nil || settings.hrBroadcast
        // The alarm re-checks every second: only a change reaches the strap (it re-sends the wish on every new link).
        guard wanted != liveStreamOn else { return }
        appendLog(wanted ? "Directo encendido por: \(liveReasons.joined(separator: ", "))" : "Directo apagado")
        strap.setLive(wanted)
        if let b = battery, charging != true { logBattery(b, live: wanted) }
        liveStreamOn = wanted
        if !wanted {
            liveHR = nil
        }
    }

    private var lastRecompute: Date?

    func appBecameActive() {
        // Asked in the foreground, once (iOS shows the prompt only the first time): otherwise the first alert asks
        // for it from the background, where the prompt can't appear, and the morning report never arrives.
        if hasOnboarded { NotificationService.shared.requestAuthorization() }
        if dbIsTemporary {
            errorMessage = "No se ha podido abrir tu base de datos (¿iPhone sin espacio?). Pulse no confirmará nada a la pulsera ni hará copias hasta que se pueda abrir: tus datos siguen en la pulsera y en las copias de seguridad. Libera espacio y vuelve a abrir la app."
        }
        autoBackupIfDue()
        strap.connect()
        // Opening the app always brings the latest seconds (sleep, stress and health monitor recompute after it).
        strap.sync(force: true)
        // With the app on screen the pulse is live (Hoy shows it at once); it stops the moment the app leaves the
        // screen ("app" is screen-only), so it costs nothing in the background.
        if hasOnboarded && !AppMode.screenshots { setLive(true, client: "app") } else { applyLive() }
        let stale = lastRecompute.map { Date().timeIntervalSince($0) > 15 * 60 } ?? true
        if rawSampleCount > 0 && stale {
            recompute(fromDay: DayKey.shift(DayKey.string(Date()), days: -1))
        }
        refreshAlarmSchedule()
        evaluateAlerts(force: true)
        importExternalIfDue()
    }

    func appEnteredBackground() {
        refreshAlarmSchedule()
        setLive(false, client: "app")
        updateWidget()
    }

    // MARK: - Ticker

    /// 1 Hz in the foreground. In the background the same work is driven by Bluetooth callbacks.
    private func startTicker() {
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    /// Advances the alarm, the interval plan and the haptic queue. Safe to call often.
    func tick() {
        let now = Date()
        alarmTick(now: now)
        intervalTick(now: now)
        drainHaptics(now: now)
        ecgTick(now: now)
        onsetTimeoutTick(now: now)
    }

    // MARK: - Live workouts

    func startWorkout(sport: String, plan: IntervalPlan? = nil) {
        guard liveWorkout == nil else { return }
        var w = LiveWorkout(start: Date(), sport: sport)
        w.planID = plan?.id
        liveWorkout = w
        if let plan { intervalRunner = IntervalRunner(plan: plan, start: Int(w.start.timeIntervalSince1970)) }
        setLive(true, client: "workout")
        startWorkoutActivity(sport: sport, start: w.start)
    }

    func stopWorkout(save: Bool) {
        guard let w = liveWorkout else { return }
        liveWorkout = nil
        zoneGuard = nil
        intervalRunner = nil
        intervalStatus = nil
        voice.finish()
        setLive(false, client: "workout")
        endWorkoutActivity()
        guard save, Date().timeIntervalSince(w.start) >= 60 else { return }
        var workout = Workout(start: Int(w.start.timeIntervalSince1970), end: Int(Date().timeIntervalSince1970),
                              sport: w.sport, source: .live,
                              strain: Strain.workoutScore(load: w.load),
                              avgHR: w.hrCount > 0 ? w.hrSum / Double(w.hrCount) : 0,
                              maxHR: Double(w.maxHR), kcal: w.kcal)
        if let p = w.planID, let plan = IntervalPlan.presets.first(where: { $0.id == p }) { workout.notes = plan.name }
        do {
            workout.id = try db.save(workout)
            for lap in w.laps { try? db.insertEvent(StoredEvent(ts: lap, kind: EventKind.lap, value: nil)) }
            afterWorkoutSaved(workout, laps: w.laps)
        } catch {
            errorMessage = "No se pudo guardar el entreno"
        }
        strap.sync(force: true)
    }

    func saveWorkout(_ w: Workout) {
        _ = try? db.save(w)
        recompute(fromDay: DayKey.shift(DayKey.string(ts: w.start), days: -1))
    }

    func deleteWorkout(_ w: Workout) {
        guard let id = w.id else { return }
        if w.source == .auto { try? db.rejectWorkout(start: w.start, end: w.end) }
        try? db.deleteWorkout(id: id)
        recompute(fromDay: DayKey.shift(DayKey.string(ts: w.start), days: -1))
    }

    // MARK: - Sleep editing

    func saveSleepEdit(_ session: SleepSession, start: Date, end: Date) {
        var s = session
        s.start = Int(start.timeIntervalSince1970)
        s.end = Int(end.timeIntervalSince1970)
        s.manual = true
        _ = try? db.save(s)
        recompute(fromDay: DayKey.shift(DayKey.string(ts: s.end), days: -1))
    }

    func addManualSleep(start: Date, end: Date, nap: Bool) {
        let s = SleepSession(start: Int(start.timeIntervalSince1970), end: Int(end.timeIntervalSince1970), isNap: nap, manual: true)
        _ = try? db.save(s)
        recompute(fromDay: DayKey.shift(DayKey.string(ts: s.end), days: -1))
    }

    func deleteSleep(_ s: SleepSession) {
        guard let id = s.id else { return }
        // A detected sleep would come back on the next recompute: remember that the user rejected it.
        if !s.manual { try? db.saveSleepDecision(SleepDecision(start: s.start, end: s.end, kind: .notSleep)) }
        try? db.deleteSleep(id: id)
        recompute(fromDay: DayKey.shift(DayKey.string(ts: s.end), days: -1))
    }

    // MARK: - Journal

    func journal(for day: String) -> [String: Double] {
        (try? db.journal(day: day)) ?? [:]
    }

    func setJournal(day: String, key: String, on: Bool) {
        try? db.setJournal(day: day, key: key, value: on ? 1 : nil)
        insights = Insights.compute(journal: (try? db.allJournal()) ?? [], days: days)
        objectWillChange.send()
    }

    // MARK: - Profile & settings

    func saveProfile(_ p: Profile) {
        let needsRecompute = p.birthYear != profile.birthYear || p.sex != profile.sex || p.weightKg != profile.weightKg
            || p.heightCm != profile.heightCm || p.maxHROverride != profile.maxHROverride || p.sleepNeedHours != profile.sleepNeedHours
        profile = p
        db.profile = p
        if needsRecompute { recompute(fromDay: DayKey.shift(DayKey.string(Date()), days: -30)) }
        if p.healthKitEnabled { health.requestAuthorization { _ in } }
    }

    func saveSettings(_ s: FeatureSettings) {
        let broadcastChanged = s.hrBroadcast != settings.hrBroadcast
        settings = s
        try? db.set(s, for: "settings")
        if broadcastChanged {
            if s.hrBroadcast {
                broadcaster.start()
            } else {
                broadcaster.stop()
            }
            setLive(s.hrBroadcast, client: "broadcast")
        }
    }

    func saveAlertPrefs(_ p: AlertPreferences) {
        alertPrefs = p
        try? db.set(p, for: "alertPrefs")
        NotificationService.shared.requestAuthorization()
        evaluateAlerts(force: true)
    }

    // MARK: - Import / export

    /// Writes the CSV exports into one .zip in a temporary folder and returns its URL (for the share sheet). The
    /// per-second CSV is tens of MB as text and about an eighth of that compressed.
    func exportFiles(rawDays: Int = 7) -> [URL] {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("PulsoExport", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let stamp = DayKey.string(Date())
        func entry(_ name: String, _ csv: String) -> ZipWriter.Entry {
            let data = Data(csv.utf8)
            return .init(name: name, data: data, deflated: try? (data as NSData).compressed(using: .zlib) as Data)
        }
        var entries = [entry("pulso_dias_\(stamp).csv", Exporter.daysCSV((try? db.allDays()) ?? days))]
        let workouts = (try? db.workouts(from: 0, to: Int(Date().timeIntervalSince1970) + 86400)) ?? []
        entries.append(entry("pulso_entrenos_\(stamp).csv", Exporter.workoutsCSV(workouts)))
        let raw = samples(from: Date().addingTimeInterval(-Double(rawDays) * 86400), to: Date())
        if !raw.isEmpty {
            entries.append(entry("pulso_segundos_\(rawDays)d_\(stamp).csv", Exporter.samplesCSV(raw)))
        }
        let url = dir.appendingPathComponent("pulso_export_\(stamp).zip")
        guard (try? ZipWriter.archive(entries).write(to: url, options: .atomic)) != nil else { return [] }
        return [url]
    }

    func eraseEverything() {
        // Every month's seconds, the current one included, go to their archives first: the full safety copy
        // below is rotated out after a few more safety copies, the archives never are.
        if !AppMode.screenshots {
            guard let dir = Self.backupsFolder,
                  (try? db.archiveAllMonths(in: dir.path, calendar: db.archiveCalendar())) != nil else {
                errorMessage = "No se pudo archivar el detalle por segundo (¿falta espacio?). No se ha borrado nada."
                return
            }
        }
        guard safetyBackup(reason: "borrar", content: .full) else {
            errorMessage = "No se pudo hacer la copia de seguridad previa (¿falta espacio?). No se ha borrado nada."
            return
        }
        // The archives' month boundaries survive the erase (a new time zone would cut months differently).
        let archiveZone = db.get(String.self, for: PulseDatabase.archiveTimeZoneKey)
        try? db.eraseAll()
        if let archiveZone { try? db.set(archiveZone, for: PulseDatabase.archiveTimeZoneKey) }
        profile = db.profile
        lastSync = nil
        alarms = []
        saveSettings(FeatureSettings()) // also stops the pulse broadcast and its live-stream client
        alertPrefs = AlertPreferences()
        ecgRecordings = []
        refreshAlarmSchedule()
        reload()
    }

    // MARK: - HealthKit

    /// Exports the last three days to Apple Health. The heavy reads run off the main thread.
    func exportToHealthIfEnabled() {
        guard profile.healthKitEnabled else { return }
        let recent = Array(days.suffix(3))
        let db = self.db
        let health = self.health
        analysisQueue.async {
            var sleeps: [SleepSession] = []
            for d in recent {
                if let id = d.sleepId, let s = try? db.sleep(id: id) { sleeps.append(s) }
            }
            let to = Int(Date().timeIntervalSince1970)
            let from = to - 3 * 86400
            let hr = (try? db.samples(from: from, to: to)) ?? []
            let workouts = (try? db.workouts(from: from, to: to)) ?? []
            health.export(days: recent, sleeps: sleeps, samples: hr, workouts: workouts)
        }
    }

    func appendLog(_ line: String) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        log.append("\(f.string(from: Date()))  \(line)")
        if log.count > 300 { log.removeFirst(log.count - 300) }
    }
}

/// Kinds used in the `events` table for app-generated events.
enum EventKind {
    static let marker = 1000
    static let lap = 1001
    static let bedtime = 1002
}

// MARK: - StrapManagerDelegate

extension AppModel: StrapManagerDelegate {
    nonisolated func strapStateChanged(_ state: StrapState) {
        MainActor.assumeIsolated {
            let wasReady = self.strapState.isConnected
            self.strapState = state
            if state == .connecting {
                if self.connectingSince == nil { self.watchConnecting() }
            } else if state != .pairing {
                self.connectingSince = nil
                self.connectStuck = false
            }
            if !state.isConnected && state != .pairing && state != .pairingRefused {
                // No link: the last beat must not keep "beating" on screen.
                self.liveHR = nil
                // A sleep-onset trial can't go on without beats: save what it saw and free the stream.
                self.finishOnsetTrial()
            }
            if state == .ready && !wasReady {
                // The strap's own alarm is one-shot: re-arm it on every new session, once the clock
                // has been set (a few seconds after "ready").
                DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.armStrapAlarm() }
            }
        }
    }

    nonisolated func strapIdentityChanged(_ identity: StrapIdentity) {
        MainActor.assumeIsolated { self.identity = identity }
    }

    nonisolated func strapBattery(percent: Double, charging: Bool?) {
        MainActor.assumeIsolated {
            self.battery = percent
            if let charging { self.charging = charging }
            if self.charging != true { self.logBattery(percent, live: self.liveStreamOn) }
            self.updateWidget()
        }
    }

    nonisolated func strapLive(heartRate: Int, rr: [Int], at date: Date) {
        MainActor.assumeIsolated { self.handleLive(heartRate: heartRate, rr: rr, at: date) }
    }

    nonisolated func strapEvent(_ event: StrapEvent) {
        MainActor.assumeIsolated {
            switch event.kind {
            case .chargingOn: self.charging = true
            case .chargingOff: self.charging = false
            case .wristOff:
                self.appendLog("Pulsera fuera de la muñeca")
                self.offWristSince = Date()
                self.evaluateAlerts(force: true)
            case .wristOn:
                self.appendLog("Pulsera en la muñeca")
                self.offWristSince = nil
                NotificationService.shared.cancelPending(prefix: "offwrist.")
            case .doubleTap:
                self.appendLog("Doble toque en la pulsera")
                self.handleDoubleTap()
            case .alarmSet:
                self.wakeCallTestEvent(executed: false)
            case .strapAlarmExecuted:
                self.appendLog("La pulsera ha hecho sonar su alarma (despierta a Pulse)")
                self.wakeCallTestEvent(executed: true)
            default: break
            }
            self.tick()
        }
    }

    nonisolated func strapSyncProgress(firstTs: Int, lastTs: Int) {
        MainActor.assumeIsolated {
            self.syncSpan = (firstTs, lastTs)
            if Int(Date().timeIntervalSince1970) - firstTs > Self.catchUpBacklog { self.catchingUp = true }
        }
    }

    nonisolated func strapSyncFinished(newRecords: Int, firstTs: Int?, lastTs: Int?, completed: Bool) {
        MainActor.assumeIsolated {
            self.syncSpan = nil
            if newRecords == 0 && !self.analyzing { self.catchingUp = false }
            if completed {
                self.lastSync = Date()
                try? self.db.set(Date(), for: "lastSync")
                NotificationService.shared.cancelPending(prefix: "stale.")
            }
            self.refreshSampleCount()
            self.alarmSyncFinished()
            if newRecords > 0 || self.today == nil {
                let from = firstTs.map { DayKey.shift(DayKey.string(ts: $0), days: -1) }
                    ?? DayKey.shift(DayKey.string(Date()), days: -1)
                self.recompute(fromDay: from)
            } else {
                self.evaluateAlerts(force: false)
            }
        }
    }

    nonisolated func strapLog(_ line: String) {
        MainActor.assumeIsolated { self.appendLog(line) }
    }

    nonisolated func strapDiscovered(_ straps: [DiscoveredStrap]) {
        MainActor.assumeIsolated { self.discoveredStraps = straps }
    }

    nonisolated func strapUnhandledFrame(_ frame: Frame) {
        DispatchQueue.main.async { self.handleECGFrame(frame) }
    }

    func handleLive(heartRate: Int, rr: [Int], at date: Date) {
        guard heartRate > 25 && heartRate < 240 else { return }
        // Once a minute: drop clients past their limit, and if nobody wants the stream but the strap keeps sending
        // it (a lost "off", or a stream left on by another app), tell it again to stop.
        if !AppMode.screenshots, lastLiveEnforce.map({ date.timeIntervalSince($0) >= 60 }) ?? true {
            lastLiveEnforce = date
            applyLive()
            if !liveStreamOn {
                appendLog("Directo llegando sin pedirlo: se vuelve a apagar")
                strap.setLive(false)
                liveHR = nil
                return
            }
        }
        liveHR = heartRate
        livePoints.append(LivePoint(date: date, hr: heartRate))
        let cutoff = date.addingTimeInterval(-600)
        if let firstKeep = livePoints.firstIndex(where: { $0.date >= cutoff }), firstKeep > 0 {
            livePoints.removeFirst(firstKeep)
        }
        appendLiveBeats(rr: rr, at: date)
        checkOnsetTrial(at: date)
        trackLive(heartRate: heartRate, dt: min(5, lastLiveAt.map { date.timeIntervalSince($0) } ?? 1))
        liveRR += rr.map(Double.init)
        if liveRR.count > 120 { liveRR.removeFirst(liveRR.count - 120) }
        let runs = HRV.clean([Array(liveRR.suffix(60))])
        liveRMSSD = HRV.rmssd(runs, minPairs: 20)
        try? db.insertLive(ts: Int(date.timeIntervalSince1970), hr: heartRate, rr: rr)
        broadcaster.send(heartRate: heartRate, rr: rr)

        if var w = liveWorkout {
            let dt = min(5, lastLiveAt.map { date.timeIntervalSince($0) } ?? 1)
            let model = heartRateModel
            w.load += Strain.weight(reserveFraction: model.reserveFraction(Double(heartRate))) * dt / 60
            w.kcal += max(Calories.bmrPerDay(profile) / 1440, Calories.keytelPerMinute(hr: Double(heartRate), profile)) * dt / 60
            w.maxHR = max(w.maxHR, heartRate)
            w.hrSum += Double(heartRate)
            w.hrCount += 1
            liveWorkout = w
            updateWorkoutActivity()
        }
        lastLiveAt = date
        checkStressAlert(at: date)
        // Live notifications arrive ~1 Hz and keep the app running in the background: drive timers from them.
        tick()
    }
}

extension AppModel {
    /// Loading ring of a big download: the download fills 80 % (how far the stored seconds have reached between the
    /// oldest one and now; assumes the history comes oldest first, as acked records free the strap from its oldest
    /// end), the analysis after it the last 20 % (its real
    /// progress).
    var catchUpProgress: Double {
        if let s = syncSpan {
            let now = Int(Date().timeIntervalSince1970)
            let covered = Double(s.last - s.first) / Double(max(now - s.first, 1))
            return 0.8 * min(max(covered, 0), 1)
        }
        return analyzing ? 0.8 + 0.2 * analysisProgress : 1
    }
}
