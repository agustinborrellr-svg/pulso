import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import WhoopProtocol

/// The app's on-device database: raw per-second strap data plus every derived summary.
/// Nothing leaves the phone.
public final class PulseDatabase {
    public let sql: SQLiteConnection
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(path: String) throws {
        sql = try SQLiteConnection(path: path)
        try migrate()
    }

    /// Another connection to the same file. Background work (analysis, strap ingest, backups) uses its own, so
    /// its long transactions never hold the lock of the connection the UI reads from (WAL readers don't wait).
    public func reopen() throws -> PulseDatabase {
        try PulseDatabase(path: sql.path)
    }

    /// Default location: Application Support/Pulso/pulso.sqlite
    public static func defaultPath() throws -> String {
        let fm = FileManager.default
        let base = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let dir = base.appendingPathComponent("Pulso", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("pulso.sqlite").path
    }

    /// Schema version this build writes (`PRAGMA user_version`).
    public static let schemaVersion = 2

    /// One step of a schema change.
    public enum MigrationStep: Sendable {
        /// Plain SQL (new tables and indexes, written `IF NOT EXISTS`).
        case sql(String)
        /// A new column on an existing table: added only if it isn't there yet, so a step that ran before (or a
        /// table created with it) is left alone. `definition` is the column's type and default, e.g.
        /// "TEXT" or "INTEGER NOT NULL DEFAULT 0" (SQLite needs a default for a NOT NULL column it adds).
        case addColumn(table: String, column: String, definition: String)
    }

    /// Ordered schema changes. Append, never edit: each one runs once, in its own transaction, on databases
    /// created by older versions (and on new ones, which start from the original schema below at version 0). A new
    /// column always goes here as `.addColumn`, never only into `createBaseSchema`: there it would exist in new
    /// databases and be missing in every updated one, and inserts naming it would fail only on those.
    static let migrations: [(version: Int, steps: [MigrationStep])] = [
        (1, [.sql("CREATE INDEX IF NOT EXISTS days_updated ON days(updated); CREATE INDEX IF NOT EXISTS sleeps_end ON sleeps(end);")]),
        (2, [.sql("CREATE TABLE IF NOT EXISTS undecoded_records(id INTEGER PRIMARY KEY AUTOINCREMENT, received INTEGER NOT NULL, version INTEGER NOT NULL, frame BLOB NOT NULL UNIQUE);")]),
    ]

    /// Whether `table` has `column` (PRAGMA table_info).
    public static func columnExists(_ sql: SQLiteConnection, table: String, column: String) throws -> Bool {
        try sql.query("PRAGMA table_info(\(table));") { $0.text(1) ?? "" }.contains(column)
    }

    /// Runs the steps of every migration newer than the file's `user_version`, each migration in one transaction.
    static func apply(_ list: [(version: Int, steps: [MigrationStep])], to sql: SQLiteConnection) throws -> Int {
        var v = Int(try sql.scalarInt("PRAGMA user_version;") ?? 0)
        for m in list where m.version > v {
            _ = try sql.transaction { () -> Int in
                for step in m.steps {
                    switch step {
                    case .sql(let text):
                        try sql.execute(text)
                    case .addColumn(let table, let column, let definition):
                        if try !columnExists(sql, table: table, column: column) {
                            try sql.execute("ALTER TABLE \(table) ADD COLUMN \(column) \(definition);")
                        }
                    }
                }
                try sql.execute("PRAGMA user_version = \(m.version);")
                return m.version
            }
            v = m.version
        }
        return v
    }

    /// Version found on disk after opening (newer than `schemaVersion` if a newer build wrote it).
    public private(set) var diskSchemaVersion = 0

    private func migrate() throws {
        try createBaseSchema()
        diskSchemaVersion = try Self.apply(Self.migrations, to: sql)
    }

    private func createBaseSchema() throws {
        try sql.execute("""
        CREATE TABLE IF NOT EXISTS samples(
            ts INTEGER PRIMARY KEY,
            hr INTEGER, rr BLOB,
            gx REAL, gy REAL, gz REAL, dyn REAL,
            temp REAL, spo2 INTEGER, steps INTEGER,
            act INTEGER, sstate INTEGER, quality INTEGER,
            poor INTEGER NOT NULL DEFAULT 0, off INTEGER NOT NULL DEFAULT 0
        );
        CREATE TABLE IF NOT EXISTS live_hr(ts INTEGER PRIMARY KEY, hr INTEGER NOT NULL, rr TEXT);
        CREATE TABLE IF NOT EXISTS sleeps(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            start INTEGER NOT NULL, end INTEGER NOT NULL,
            is_nap INTEGER NOT NULL DEFAULT 0, manual INTEGER NOT NULL DEFAULT 0,
            json TEXT NOT NULL
        );
        CREATE INDEX IF NOT EXISTS sleeps_start ON sleeps(start);
        CREATE TABLE IF NOT EXISTS days(day TEXT PRIMARY KEY, json TEXT NOT NULL, updated INTEGER NOT NULL);
        CREATE TABLE IF NOT EXISTS workouts(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            start INTEGER NOT NULL, end INTEGER NOT NULL,
            source TEXT NOT NULL, json TEXT NOT NULL
        );
        CREATE INDEX IF NOT EXISTS workouts_start ON workouts(start);
        CREATE TABLE IF NOT EXISTS journal(day TEXT NOT NULL, key TEXT NOT NULL, value REAL NOT NULL, PRIMARY KEY(day, key));
        CREATE TABLE IF NOT EXISTS events(ts INTEGER NOT NULL, kind INTEGER NOT NULL, value REAL);
        CREATE INDEX IF NOT EXISTS events_ts ON events(ts);
        CREATE TABLE IF NOT EXISTS imported_days(day TEXT PRIMARY KEY, json TEXT NOT NULL);
        CREATE TABLE IF NOT EXISTS kv(key TEXT PRIMARY KEY, value TEXT NOT NULL);
        CREATE TABLE IF NOT EXISTS ecg(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            start INTEGER NOT NULL, source TEXT NOT NULL, external_id TEXT,
            rate REAL NOT NULL, samples BLOB NOT NULL, json TEXT NOT NULL
        );
        CREATE INDEX IF NOT EXISTS ecg_start ON ecg(start);
        """)
    }

    // MARK: - Raw samples

    public func insert(_ samples: [HistorySample]) throws {
        guard !samples.isEmpty else { return }
        let rows: [[SQLValue]] = samples.map { s in
            [
                .int(Int64(s.unix)),
                .from(s.heartRate.map { Int($0) }),
                s.rr.isEmpty ? .null : .blob(s.rr.flatMap { [UInt8($0 & 0xFF), UInt8($0 >> 8)] }),
                .from(s.gravity.map { Double($0.x) }),
                .from(s.gravity.map { Double($0.y) }),
                .from(s.gravity.map { Double($0.z) }),
                .from(s.dynamicAccelG.map { Double($0) }),
                .from(s.skinTempC.map { Double($0) }),
                .from(s.spo2.map { Int($0) }),
                .from(s.steps.map { Int($0) }),
                .from(s.activityClass.map { Int($0) }),
                .from(s.sleepState.map { Int($0) }),
                .from(s.signalQuality.map { Int($0) }),
                .from(s.signalPoor),
                .from(s.offWrist),
            ]
        }
        try sql.transaction {
            try sql.run("""
            INSERT INTO samples(ts,hr,rr,gx,gy,gz,dyn,temp,spo2,steps,act,sstate,quality,poor,off)
            VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
            ON CONFLICT(ts) DO UPDATE SET
                hr = COALESCE(excluded.hr, samples.hr), rr = COALESCE(excluded.rr, samples.rr),
                gx = COALESCE(excluded.gx, samples.gx), gy = COALESCE(excluded.gy, samples.gy),
                gz = COALESCE(excluded.gz, samples.gz), dyn = COALESCE(excluded.dyn, samples.dyn),
                temp = COALESCE(excluded.temp, samples.temp), spo2 = COALESCE(excluded.spo2, samples.spo2),
                steps = COALESCE(excluded.steps, samples.steps), act = COALESCE(excluded.act, samples.act),
                sstate = COALESCE(excluded.sstate, samples.sstate), quality = COALESCE(excluded.quality, samples.quality),
                poor = CASE WHEN excluded.hr IS NOT NULL THEN excluded.poor ELSE samples.poor END,
                off = CASE WHEN excluded.hr IS NOT NULL THEN excluded.off ELSE samples.off END
            """, rows)
        }
    }

    /// History records in a layout this build cannot decode, kept verbatim so a later version can
    /// decode them: they are stored before the chunk is acked, because the ack deletes them on the strap.
    public func insertUndecoded(_ frames: [Frame], received: Date = Date()) throws {
        guard !frames.isEmpty else { return }
        let t = Int64(received.timeIntervalSince1970)
        try sql.transaction {
            try sql.run("INSERT OR IGNORE INTO undecoded_records(received, version, frame) VALUES(?,?,?)",
                        frames.map { [.int(t), .int(Int64($0.version)), .blob($0.raw)] })
        }
    }

    public func undecodedRecordCount() throws -> Int {
        Int(try sql.scalarInt("SELECT COUNT(*) FROM undecoded_records;") ?? 0)
    }

    public func samples(from: Int, to: Int) throws -> [Sample] {
        try sql.query("""
        SELECT ts,hr,rr,gx,gy,gz,dyn,temp,spo2,steps,act,sstate,quality,poor,off
        FROM samples WHERE ts >= ? AND ts < ? ORDER BY ts
        """, [.int(Int64(from)), .int(Int64(to))]) { r in
            Sample(
                ts: Int(r.int(0) ?? 0),
                hr: r.int(1).map { Int($0) },
                rr: r.uint16s(2),
                gx: r.double(3), gy: r.double(4), gz: r.double(5),
                dyn: r.double(6), temp: r.double(7),
                spo2: r.int(8).map { Int($0) }, steps: r.int(9).map { Int($0) },
                activity: r.int(10).map { Int($0) }, sleepState: r.int(11).map { Int($0) },
                quality: r.int(12).map { Int($0) },
                poor: (r.int(13) ?? 0) != 0, off: (r.int(14) ?? 0) != 0
            )
        }
    }

    public func sampleBounds() throws -> (first: Int, last: Int)? {
        // MIN/MAX on the primary key are two index lookups; a COUNT(*) here scanned millions of rows.
        let rows = try sql.query("SELECT MIN(ts), MAX(ts) FROM samples") { r in (r.int(0), r.int(1)) }
        guard let row = rows.first, let a = row.0, let b = row.1 else { return nil }
        return (Int(a), Int(b))
    }

    /// Cheap existence check (no table scan).
    public func hasSamples() throws -> Bool {
        (try sql.scalarInt("SELECT EXISTS(SELECT 1 FROM samples LIMIT 1)") ?? 0) != 0
    }

    public func sampleCount() throws -> Int {
        Int(try sql.scalarInt("SELECT COUNT(*) FROM samples") ?? 0)
    }

    /// Retention limit: deletes raw seconds older than `ts` (summaries are kept), but never a second whose
    /// month has no archive in the backup folder yet (`updateArchiveCoverage`): with no coverage recorded,
    /// nothing is deleted.
    public func pruneSamples(olderThan ts: Int) throws {
        guard let covered = get(Int.self, for: Self.prunableBeforeKey) else { return }
        try dropSamples(olderThan: min(ts, covered))
    }

    /// Deletes raw seconds older than `ts` unconditionally (demo data; tests).
    public func dropSamples(olderThan ts: Int) throws {
        try sql.run("DELETE FROM samples WHERE ts < ?", [.int(Int64(ts))])
        try sql.run("DELETE FROM live_hr WHERE ts < ?", [.int(Int64(ts))])
    }

    // MARK: - Live HR

    public func insertLive(ts: Int, hr: Int, rr: [Int]) throws {
        try sql.run("INSERT OR REPLACE INTO live_hr(ts,hr,rr) VALUES(?,?,?)",
                    [.int(Int64(ts)), .int(Int64(hr)), rr.isEmpty ? .null : .text(rr.map(String.init).joined(separator: ","))])
    }

    public func liveHR(from: Int, to: Int) throws -> [(ts: Int, hr: Int, rr: [Int])] {
        try sql.query("SELECT ts,hr,rr FROM live_hr WHERE ts >= ? AND ts < ? ORDER BY ts",
                      [.int(Int64(from)), .int(Int64(to))]) { r in
            (Int(r.int(0) ?? 0), Int(r.int(1) ?? 0), (r.text(2) ?? "").split(separator: ",").compactMap { Int($0) })
        }
    }

    // MARK: - Sleeps

    public func sleeps(from: Int, to: Int) throws -> [SleepSession] {
        try sql.query("SELECT id,json FROM sleeps WHERE end > ? AND start < ? ORDER BY start",
                      [.int(Int64(from)), .int(Int64(to))]) { r -> SleepSession? in
            guard let json = r.text(1), var s = try? decoder.decode(SleepSession.self, from: Data(json.utf8)) else { return nil }
            s.id = r.int(0)
            return s
        }.compactMap { $0 }
    }

    public func sleep(id: Int64) throws -> SleepSession? {
        try sql.query("SELECT id,json FROM sleeps WHERE id = ?", [.int(id)]) { r -> SleepSession? in
            guard let json = r.text(1), var s = try? decoder.decode(SleepSession.self, from: Data(json.utf8)) else { return nil }
            s.id = r.int(0)
            return s
        }.first ?? nil
    }

    @discardableResult
    public func save(_ s: SleepSession) throws -> Int64 {
        let json = String(decoding: try encoder.encode(s), as: UTF8.self)
        if let id = s.id {
            try sql.run("UPDATE sleeps SET start=?, end=?, is_nap=?, manual=?, json=? WHERE id=?",
                        [.int(Int64(s.start)), .int(Int64(s.end)), .from(s.isNap), .from(s.manual), .text(json), .int(id)])
            return id
        }
        return try sql.transaction {
            try sql.run("INSERT INTO sleeps(start,end,is_nap,manual,json) VALUES(?,?,?,?,?)",
                        [.int(Int64(s.start)), .int(Int64(s.end)), .from(s.isNap), .from(s.manual), .text(json)])
            return try sql.scalarInt("SELECT last_insert_rowid()") ?? 0
        }
    }

    /// Removes automatically detected sleeps overlapping [from, to) (manual edits are preserved).
    public func deleteAutoSleeps(from: Int, to: Int) throws {
        try sql.run("DELETE FROM sleeps WHERE manual = 0 AND end > ? AND start < ?", [.int(Int64(from)), .int(Int64(to))])
    }

    public func deleteSleep(id: Int64) throws {
        try sql.run("DELETE FROM sleeps WHERE id = ?", [.int(id)])
    }

    // MARK: - Days

    public func save(_ d: DaySummary) throws {
        let json = String(decoding: try encoder.encode(d), as: UTF8.self)
        try sql.run("INSERT OR REPLACE INTO days(day,json,updated) VALUES(?,?,?)",
                    [.text(d.day), .text(json), .int(Int64(Date().timeIntervalSince1970))])
    }

    public func day(_ key: String) throws -> DaySummary? {
        try sql.query("SELECT json FROM days WHERE day = ?", [.text(key)]) { r in
            r.text(0).flatMap { try? decoder.decode(DaySummary.self, from: Data($0.utf8)) }
        }.first ?? nil
    }

    /// Days in [from, to] inclusive (keys are yyyy-MM-dd so string order is date order).
    public func days(from: String, to: String) throws -> [DaySummary] {
        try sql.query("SELECT json FROM days WHERE day >= ? AND day <= ? ORDER BY day", [.text(from), .text(to)]) { r in
            r.text(0).flatMap { try? decoder.decode(DaySummary.self, from: Data($0.utf8)) }
        }.compactMap { $0 }
    }

    // MARK: - Daytime sleep decisions

    static let sleepDecisionsKey = "sleep.decisions"

    public func sleepDecisions() -> [SleepDecision] {
        getList(SleepDecision.self, for: Self.sleepDecisionsKey)
    }

    /// Saves the answer for a daytime sleep, replacing an earlier answer for the same sleep. Answers are never capped.
    public func saveSleepDecision(_ d: SleepDecision) throws {
        var all = sleepDecisions().filter { SleepDecision.overlapFraction($0.start, $0.end, d.start, d.end) < 0.5 }
        all.append(d)
        try setList(all, for: Self.sleepDecisionsKey)
    }

    /// The answer given for a sleep that overlaps this one by at least half (detection moves edges a little).
    public func sleepDecision(start: Int, end: Int) -> SleepDecision? {
        sleepDecisions().last { SleepDecision.overlapFraction($0.start, $0.end, start, end) >= 0.5 }
    }

    // MARK: - Rejected automatic workouts

    static let rejectedWorkoutsKey = "workouts.rejected"

    /// Automatic workouts the user deleted: detection must not bring them back on the next recompute.
    public func rejectedWorkouts() -> [SleepDecision] {
        getList(SleepDecision.self, for: Self.rejectedWorkoutsKey)
    }

    public func rejectWorkout(start: Int, end: Int) throws {
        try setList(rejectedWorkouts() + [SleepDecision(start: start, end: end, kind: .notSleep)], for: Self.rejectedWorkoutsKey)
    }

    public func isRejectedWorkout(start: Int, end: Int) -> Bool {
        rejectedWorkouts().contains { SleepDecision.overlapFraction($0.start, $0.end, start, end) >= 0.5 }
    }

    public func deleteDay(_ day: String) throws {
        try sql.run("DELETE FROM days WHERE day = ?", [.text(day)])
    }

    public func allDays() throws -> [DaySummary] {
        try days(from: "0000-00-00", to: "9999-99-99")
    }

    // MARK: - Imported (WHOOP CSV) days, used to seed baselines

    public func saveImported(_ d: DaySummary) throws {
        let json = String(decoding: try encoder.encode(d), as: UTF8.self)
        try sql.run("INSERT OR REPLACE INTO imported_days(day,json) VALUES(?,?)", [.text(d.day), .text(json)])
    }

    public func importedDays() throws -> [DaySummary] {
        try sql.query("SELECT json FROM imported_days ORDER BY day") { r in
            r.text(0).flatMap { try? decoder.decode(DaySummary.self, from: Data($0.utf8)) }
        }.compactMap { $0 }
    }

    // MARK: - Workouts

    public func workouts(from: Int, to: Int) throws -> [Workout] {
        try sql.query("SELECT id,json FROM workouts WHERE end > ? AND start < ? ORDER BY start",
                      [.int(Int64(from)), .int(Int64(to))]) { r -> Workout? in
            guard let json = r.text(1), var w = try? decoder.decode(Workout.self, from: Data(json.utf8)) else { return nil }
            w.id = r.int(0)
            return w
        }.compactMap { $0 }
    }

    @discardableResult
    public func save(_ w: Workout) throws -> Int64 {
        let json = String(decoding: try encoder.encode(w), as: UTF8.self)
        if let id = w.id {
            try sql.run("UPDATE workouts SET start=?, end=?, source=?, json=? WHERE id=?",
                        [.int(Int64(w.start)), .int(Int64(w.end)), .text(w.source.rawValue), .text(json), .int(id)])
            return id
        }
        return try sql.transaction {
            try sql.run("INSERT INTO workouts(start,end,source,json) VALUES(?,?,?,?)",
                        [.int(Int64(w.start)), .int(Int64(w.end)), .text(w.source.rawValue), .text(json)])
            return try sql.scalarInt("SELECT last_insert_rowid()") ?? 0
        }
    }

    public func deleteWorkout(id: Int64) throws {
        try sql.run("DELETE FROM workouts WHERE id = ?", [.int(id)])
    }

    public func deleteAutoWorkouts(from: Int, to: Int) throws {
        try sql.run("DELETE FROM workouts WHERE source = 'auto' AND end > ? AND start < ?", [.int(Int64(from)), .int(Int64(to))])
    }

    /// The workout already linked to `id` in `service` (e.g. a Strava activity), if any.
    public func workout(externalID id: String, service: String) throws -> Workout? {
        let needle = "%\"\(service)\":\"\(id)\"%"
        return try sql.query("SELECT id,json FROM workouts WHERE json LIKE ?", [.text(needle)]) { r -> Workout? in
            guard let json = r.text(1), var w = try? decoder.decode(Workout.self, from: Data(json.utf8)) else { return nil }
            w.id = r.int(0)
            return w
        }.compactMap { $0 }.first { $0.externalID(service) == id }
    }

    // MARK: - ECG

    private struct ECGMeta: Codable {
        var rhythm: String?
        var avgHR: Double?
        var notes: String
    }

    @discardableResult
    public func save(_ e: ECGRecording) throws -> Int64 {
        let meta = String(decoding: try encoder.encode(ECGMeta(rhythm: e.rhythm, avgHR: e.avgHR, notes: e.notes)), as: UTF8.self)
        var blob = [UInt8]()
        blob.reserveCapacity(e.samples.count * 4)
        for v in e.samples { blob += LE.bytes(v.bitPattern) }
        if let id = e.id {
            try sql.run("UPDATE ecg SET start=?, source=?, external_id=?, rate=?, samples=?, json=? WHERE id=?",
                        [.int(Int64(e.start)), .text(e.source.rawValue), .from(e.externalID), .double(e.sampleRate),
                         .blob(blob), .text(meta), .int(id)])
            return id
        }
        return try sql.transaction {
            try sql.run("INSERT INTO ecg(start,source,external_id,rate,samples,json) VALUES(?,?,?,?,?,?)",
                        [.int(Int64(e.start)), .text(e.source.rawValue), .from(e.externalID), .double(e.sampleRate),
                         .blob(blob), .text(meta)])
            return try sql.scalarInt("SELECT last_insert_rowid()") ?? 0
        }
    }

    /// Recordings newest first. `withSamples: false` skips the waveform (cheap list view).
    public func ecgRecordings(withSamples: Bool = true) throws -> [ECGRecording] {
        try ecgRecordings(withSamples: withSamples, id: nil)
    }

    private func ecgRecordings(withSamples: Bool, id: Int64?) throws -> [ECGRecording] {
        let cols = withSamples ? "samples" : "NULL"
        let filter = id == nil ? "" : " WHERE id = ?"
        return try sql.query("SELECT id,start,source,external_id,rate,\(cols),json FROM ecg\(filter) ORDER BY start DESC",
                             id.map { [.int($0)] } ?? []) { r -> ECGRecording? in
            guard let source = ECGSource(rawValue: r.text(2) ?? "") else { return nil }
            let meta = r.text(6).flatMap { try? decoder.decode(ECGMeta.self, from: Data($0.utf8)) }
            let raw = r.bytes(5)
            var samples = [Float]()
            samples.reserveCapacity(raw.count / 4)
            var i = 0
            while i + 4 <= raw.count {
                if let bits = LE.u32(raw, i) { samples.append(Float(bitPattern: bits)) }
                i += 4
            }
            return ECGRecording(id: r.int(0), start: Int(r.int(1) ?? 0), sampleRate: r.double(4) ?? 0, samples: samples,
                                source: source, rhythm: meta?.rhythm, avgHR: meta?.avgHR, notes: meta?.notes ?? "",
                                externalID: r.text(3))
        }.compactMap { $0 }
    }

    public func ecgRecording(id: Int64) throws -> ECGRecording? {
        try ecgRecordings(withSamples: true, id: id).first
    }

    public func hasECG(externalID: String) throws -> Bool {
        (try sql.scalarInt("SELECT COUNT(*) FROM ecg WHERE external_id = ?", [.text(externalID)]) ?? 0) > 0
    }

    public func deleteECG(id: Int64) throws {
        try sql.run("DELETE FROM ecg WHERE id = ?", [.int(id)])
    }

    // MARK: - Backup

    public enum BackupError: Error, CustomStringConvertible {
        case damagedCopy
        case naming(Int32)

        public var description: String {
            switch self {
            case .damagedCopy: return "la copia recién escrita no supera la comprobación de integridad"
            case .naming(let code): return "no se pudo dar nombre a la copia (errno \(code))"
            }
        }
    }

    /// Writes a consistent, compacted copy of the whole database to `path` (replaces it).
    /// A consistent snapshot of everything (VACUUM INTO works while the database is in use).
    public func backup(to path: String) throws {
        try writeCopy(to: path) { tmp in try sql.run("VACUUM INTO ?", [.text(tmp)]) }
    }

    /// A small snapshot: every summary, sleep, workout, import, journal entry, setting and ECG, without the
    /// raw per-second data (a few MB instead of hundreds). It restores like a full one. Built table by table
    /// (`writeSlice`), so it never needs a temporary copy of the per-second data.
    public func backupLight(to path: String) throws {
        try writeSlice(.light, to: path)
    }

    /// Hidden file next to `path` where a copy is written before it gets its real name. The backup folder's
    /// listing and rotation never see it (`BackupPolicy.parse` only knows "Pulso-…sqlite").
    public static func temporaryPath(for path: String) -> String {
        let url = URL(fileURLWithPath: path)
        return url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).tmp").path
    }

    /// Lets `build` write the copy to a temporary file, checks its integrity and only then renames it to
    /// `path` (atomic), so a half-written or damaged file never carries a backup's name and whatever was at
    /// `path` before survives a failure.
    func writeCopy(to path: String, build: (String) throws -> Void) throws {
        let fm = FileManager.default
        let tmp = Self.temporaryPath(for: path)
        func clean() { for suffix in ["", "-journal", "-wal", "-shm"] { try? fm.removeItem(atPath: tmp + suffix) } }
        clean()
        do {
            try build(tmp)
            guard Self.isIntactCopy(path: tmp) else { throw BackupError.damagedCopy }
            guard rename(tmp, path) == 0 else { throw BackupError.naming(errno) }
        } catch {
            clean()
            throw error
        }
        // On Darwin closing a connection can leave the temp file's -shm behind; it belongs to nothing now.
        clean()
    }

    /// Bytes on disk of the database and its write-ahead log.
    public static func diskSize(path: String) -> Int64 {
        ["", "-wal", "-shm"].reduce(0) { total, suffix in
            let size = (try? FileManager.default.attributesOfItem(atPath: path + suffix)[.size] as? NSNumber)?.int64Value ?? 0
            return total + size
        }
    }

    /// True if `path` is a readable Pulso database (used before restoring a backup over the live one).
    public static func isValidBackup(path: String) -> Bool {
        guard isIntactCopy(path: path), let c = try? SQLiteConnection(path: path, readOnly: true) else { return false }
        let version = Int((try? c.scalarInt("PRAGMA user_version;")) ?? 0)
        return version <= schemaVersion
    }

    /// Opens, has Pulso's tables and passes `PRAGMA quick_check` (any schema version: a copy written by a
    /// build older than the data is still a good copy).
    static func isIntactCopy(path: String) -> Bool {
        guard let c = try? SQLiteConnection(path: path, readOnly: true) else { return false }
        let tables = (try? c.query("SELECT name FROM sqlite_master WHERE type='table'") { $0.text(0) ?? "" }) ?? []
        guard ["samples", "days", "sleeps", "workouts", "kv"].allSatisfy(tables.contains) else { return false }
        let check = (try? c.query("PRAGMA quick_check;") { $0.text(0) ?? "" }) ?? []
        return check == ["ok"]
    }

    // MARK: - Journal

    public func setJournal(day: String, key: String, value: Double?) throws {
        if let value {
            try sql.run("INSERT OR REPLACE INTO journal(day,key,value) VALUES(?,?,?)", [.text(day), .text(key), .double(value)])
        } else {
            try sql.run("DELETE FROM journal WHERE day = ? AND key = ?", [.text(day), .text(key)])
        }
    }

    public func journal(day: String) throws -> [String: Double] {
        let rows = try sql.query("SELECT key,value FROM journal WHERE day = ?", [.text(day)]) { r in
            (r.text(0) ?? "", r.double(1) ?? 0)
        }
        return Dictionary(rows, uniquingKeysWith: { a, _ in a })
    }

    public func allJournal() throws -> [JournalEntry] {
        try sql.query("SELECT day,key,value FROM journal ORDER BY day") { r in
            JournalEntry(day: r.text(0) ?? "", key: r.text(1) ?? "", value: r.double(2) ?? 0)
        }
    }

    // MARK: - Events

    public func insertEvent(_ e: StoredEvent) throws {
        try sql.run("INSERT INTO events(ts,kind,value) VALUES(?,?,?)", [.int(Int64(e.ts)), .int(Int64(e.kind)), .from(e.value)])
    }

    public func events(kind: Int, since: Int) throws -> [StoredEvent] {
        try sql.query("SELECT ts,kind,value FROM events WHERE kind = ? AND ts >= ? ORDER BY ts",
                      [.int(Int64(kind)), .int(Int64(since))]) { r in
            StoredEvent(ts: Int(r.int(0) ?? 0), kind: Int(r.int(1) ?? 0), value: r.double(2))
        }
    }

    // MARK: - Key/value (profile, device, sync state)

    public func set<T: Encodable>(_ value: T, for key: String) throws {
        let json = String(decoding: try encoder.encode(value), as: UTF8.self)
        try sql.run("INSERT OR REPLACE INTO kv(key,value) VALUES(?,?)", [.text(key), .text(json)])
    }

    public func get<T: Decodable>(_ type: T.Type, for key: String) -> T? {
        let rows = (try? sql.query("SELECT value FROM kv WHERE key = ?", [.text(key)]) { $0.text(0) }) ?? []
        guard let json = rows.first ?? nil else { return nil }
        return try? decoder.decode(T.self, from: Data(json.utf8))
    }

    // MARK: - Lists that never lose elements

    /// Elements of a kv list that this version of the app could not decode (written by a newer or older version).
    /// They are kept here, never deleted, and come back as soon as a version that understands them reads the list.
    static func unreadableKey(_ key: String) -> String { key + ".unreadable" }

    /// Reads a kv list element by element: one element that does not decode is set aside instead of making the
    /// whole list read as empty (and the next save overwriting it).
    public func getList<T: Decodable>(_ type: T.Type, for key: String) -> [T] {
        let raw = rawList(for: key)
        let aside = get([String].self, for: Self.unreadableKey(key)) ?? []
        if aside.isEmpty, let all = raw.whole, let list = try? decoder.decode([T].self, from: all) { return list }
        let (main, mainBad) = decodeEach(T.self, raw.elements)
        let (back, _) = decodeEach(T.self, aside)
        if !mainBad.isEmpty { try? keepUnreadable(mainBad, for: key) }
        return main + back
    }

    /// Saves a kv list. Elements set aside as unreadable stay set aside unless they decode now (then the caller got
    /// them from `getList` and they are part of `list`).
    public func setList<T: Codable>(_ list: [T], for key: String) throws {
        let raw = rawList(for: key)
        if let whole = raw.whole, (try? decoder.decode([T].self, from: whole)) == nil {
            try keepUnreadable(decodeEach(T.self, raw.elements).bad, for: key)
        }
        try set(list, for: key)
        let aside = get([String].self, for: Self.unreadableKey(key)) ?? []
        if !aside.isEmpty {
            let still = decodeEach(T.self, aside).bad
            if still.count != aside.count { try set(still, for: Self.unreadableKey(key)) }
        }
    }

    private func rawList(for key: String) -> (whole: Data?, elements: [String]) {
        let rows = (try? sql.query("SELECT value FROM kv WHERE key = ?", [.text(key)]) { $0.text(0) }) ?? []
        guard let json = rows.first ?? nil else { return (nil, []) }
        let data = Data(json.utf8)
        guard let array = (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])) as? [Any] else {
            // Not a list at all: keep the whole value aside as one element so it is not lost.
            return (data, [json])
        }
        let elements = array.compactMap { e -> String? in
            (try? JSONSerialization.data(withJSONObject: e, options: [.fragmentsAllowed])).map { String(decoding: $0, as: UTF8.self) }
        }
        return (data, elements)
    }

    private func decodeEach<T: Decodable>(_ type: T.Type, _ elements: [String]) -> (good: [T], bad: [String]) {
        var good: [T] = [], bad: [String] = []
        for e in elements {
            if let v = try? decoder.decode(T.self, from: Data(e.utf8)) { good.append(v) } else { bad.append(e) }
        }
        return (good, bad)
    }

    private func keepUnreadable(_ bad: [String], for key: String) throws {
        guard !bad.isEmpty else { return }
        var aside = get([String].self, for: Self.unreadableKey(key)) ?? []
        for b in bad where !aside.contains(b) { aside.append(b) }
        try set(aside, for: Self.unreadableKey(key))
    }

    public var profile: Profile {
        get { get(Profile.self, for: "profile") ?? Profile() }
        set { try? set(newValue, for: "profile") }
    }

    /// Wipes every table (used by "Borrar todos mis datos").
    public func eraseAll() throws {
        try sql.execute("""
        DELETE FROM samples; DELETE FROM live_hr; DELETE FROM sleeps; DELETE FROM days;
        DELETE FROM workouts; DELETE FROM journal; DELETE FROM events; DELETE FROM imported_days; DELETE FROM kv;
        DELETE FROM ecg;
        """)
        try sql.execute("VACUUM;")
    }
}
