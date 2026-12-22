import Foundation
import PulseStore
import PulseAnalytics
import PulseECG
import PulseFeatures

extension AppModel {
    var demoActive: Bool { DemoData.isActive(db) }

    /// Fills the app with three weeks of realistic simulated data (no strap needed).
    func loadDemo(days: Int = 35, completion: (() -> Void)? = nil) {
        guard !analyzing else { return }
        analyzing = true
        analysisProgress = 0
        let db = self.db
        analysisQueue.async {
            var failure: String?
            do {
                try DemoData.populate(db: db, days: days, progress: { p in
                    Task { @MainActor in self.analysisProgress = p }
                })
                // A simulated ECG and a couple of double-tap markers so those screens aren't empty.
                let ecgStart = Int(Date().addingTimeInterval(-3 * 3600).timeIntervalSince1970)
                var rec = ECGSimulator(heartRate: 62, pattern: .sinus, seed: 11).recording(start: ecgStart)
                let a = ECGAnalyzer.analyze(rec)
                rec.rhythm = a.rhythm.rawValue
                rec.avgHR = a.heartRate
                try db.save(rec)
                let now = Int(Date().timeIntervalSince1970)
                try db.insertEvent(StoredEvent(ts: now - 5 * 3600, kind: EventKind.marker, value: nil))
                try db.insertEvent(StoredEvent(ts: now - 2 * 3600, kind: EventKind.marker, value: nil))
            } catch {
                failure = Self.humanError(error)
            }
            let message = failure
            Task { @MainActor in
                self.analyzing = false
                if let message { self.errorMessage = "No se pudo crear la demo: \(message)" }
                self.ecgRecordings = (try? self.db.ecgRecordings(withSamples: false)) ?? []
                self.followCurrent = true
                self.selectedDay = self.currentDayKey
                self.reload()
                self.refreshIntelligence()
                completion?()
            }
        }
    }

    /// Removes everything (the screenshot demo lives in the same database as real data).
    func clearDemo() {
        eraseEverything()
    }

    // MARK: - Trial mode (separate database)

    /// `Pulso-demo.sqlite`, next to the real database. Only sample data ever goes in it.
    private static var demoDatabasePath: String? {
        guard let real = try? PulseDatabase.defaultPath() else { return nil }
        return URL(fileURLWithPath: real).deletingLastPathComponent().appendingPathComponent("Pulso-demo.sqlite").path
    }

    /// Opens Pulse on five weeks of sample data kept in a database of its own: the real one is closed for the
    /// app (nothing reads or writes it), the strap stays idle, nothing is confirmed to it, and no copy, alarm,
    /// notification, widget or Apple Health export uses the sample numbers. `exitDemoSession` brings the real
    /// data back exactly as it was.
    func enterDemoSession(completion: (() -> Void)? = nil) {
        guard !AppMode.demoSession, !AppMode.screenshots, !dbIsTemporary else { return }
        guard !analyzing else {
            errorMessage = "Pulse está analizando tus datos. Prueba el modo de prueba cuando termine."
            return
        }
        guard let path = Self.demoDatabasePath else { return }
        syncLive()
        // Nothing arriving from the strap from here on is saved, so nothing is confirmed: it keeps its copy.
        strap.persist = nil
        strap.persistUndecoded = nil
        AppMode.demoSession = true
        for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: path + suffix) }
        let demo: PulseDatabase
        do {
            demo = try PulseDatabase(path: path)
        } catch {
            AppMode.demoSession = false
            attachStrapStorage()
            errorMessage = "No se pudo abrir el modo de prueba: \(Self.humanError(error))"
            return
        }
        swapDatabase(to: demo)
        inDemoSession = true
        rawSampleCount = 0
        loadDemo(days: 35, completion: completion)
    }

    /// Back to the real data: the sample database is dropped and the strap reconnects.
    func exitDemoSession() {
        guard AppMode.demoSession else { return }
        guard !analyzing else {
            errorMessage = "Espera a que terminen de prepararse los datos de ejemplo."
            return
        }
        guard let path = try? PulseDatabase.defaultPath(), let real = try? PulseDatabase(path: path) else {
            errorMessage = "No se pudo volver a abrir tus datos. Cierra Pulse del todo y vuelve a abrirla: siguen intactos."
            return
        }
        syncLive()
        AppMode.demoSession = false
        swapDatabase(to: real)
        inDemoSession = false
        attachStrapStorage()
        // Whatever was changed while trying the app (settings, alerts, alarms) is the real data's again.
        alarms = db.getList(AlarmConfig.self, for: "alarms")
        alertPrefs = db.get(AlertPreferences.self, for: "alertPrefs") ?? AlertPreferences()
        saveSettings(db.get(FeatureSettings.self, for: "settings") ?? FeatureSettings())
        refreshAlarmSchedule()
        followCurrent = true
        reload()
        selectedDay = currentDayKey
        refreshSampleCount()
        refreshIntelligence()
        updateWidget()
        strap.connect()
        strap.sync(force: true)
        applyLive()
    }

    /// Every connection the app uses now points at `newDB` (the analysis gets its own, as at launch).
    private func swapDatabase(to newDB: PulseDatabase) {
        db = newDB
        workDB = AppMode.demoSession ? newDB : ((try? newDB.reopen()) ?? newDB)
        ingestDB = AppMode.demoSession ? newDB : ((try? newDB.reopen()) ?? newDB)
        readDB = AppMode.demoSession ? newDB : ((try? newDB.reopen()) ?? newDB)
        engine = DayEngine(db: workDB)
        sleepQuestionsCache = nil
        workoutsCache = [:]
        behaviorCache = nil
        profile = db.profile
        lastSync = db.get(Date.self, for: "lastSync")
        ecgRecordings = (try? db.ecgRecordings(withSamples: false)) ?? []
    }

    /// History from the strap is stored in the real database before anything is confirmed to it.
    private func attachStrapStorage() {
        guard !dbIsTemporary, !AppMode.demoSession else { return }
        let database = ingestDB
        strap.persist = { samples in try database.insert(samples) }
        strap.persistUndecoded = { frames in try database.insertUndecoded(frames) }
    }
}
