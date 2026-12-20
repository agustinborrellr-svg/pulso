import Foundation

extension PulseDatabase {
    /// kv lists written by hand (or by the app on your behalf) that a restore must not lose.
    public static let mergeableListKeys = ["bp.readings", "cycle.starts", "sleep.decisions", "workouts.rejected",
                                           "live.tests", "breathwork.sessions", "sleepOnset.trials"]

    /// After a restore, what you wrote in the database the copy replaced (journal, hand-entered or live workouts,
    /// edited sleeps, ECGs, imported days, blood pressure, sleep decisions…) is added back where the restored copy
    /// lacks it. The copy wins wherever both have an entry; nothing here is ever deleted except an automatic sleep or
    /// workout that a hand-made one replaces, as the edit itself did. Returns the earliest start that changed (to
    /// recompute from), nil if nothing did.
    @discardableResult
    public func mergeUserData(from path: String) throws -> Int? {
        let alias = "user_src"
        try sql.run("ATTACH DATABASE ? AS \(alias)", [.text(path)])
        defer { try? sql.execute("DETACH DATABASE \(alias);") }
        let tables = Set(try sql.query("SELECT name FROM \(alias).sqlite_master WHERE type='table'") { $0.text(0) ?? "" })
        var earliest: Int?
        func note(_ ts: Int?) { if let ts { earliest = min(earliest ?? ts, ts) } }

        try sql.transaction {
            if tables.contains("journal") {
                try sql.execute("INSERT OR IGNORE INTO main.journal(day,key,value) SELECT day,key,value FROM \(alias).journal;")
            }
            if tables.contains("imported_days") {
                try sql.execute("INSERT OR IGNORE INTO main.imported_days(day,json) SELECT day,json FROM \(alias).imported_days;")
            }
            if tables.contains("workouts") {
                // Anything not detected automatically, unless a non-automatic one already covers that time.
                let rows = try sql.query("""
                    SELECT a.start, a.end, a.source, a.json FROM \(alias).workouts a
                    WHERE a.source <> 'auto' AND NOT EXISTS (
                        SELECT 1 FROM main.workouts m WHERE m.source <> 'auto' AND m.end > a.start AND m.start < a.end)
                    """) { r in (Int(r.int(0) ?? 0), Int(r.int(1) ?? 0), r.text(2) ?? "manual", r.text(3) ?? "{}") }
                for (start, end, source, json) in rows {
                    try sql.run("DELETE FROM workouts WHERE source = 'auto' AND end > ? AND start < ?", [.int(Int64(start)), .int(Int64(end))])
                    try sql.run("INSERT INTO workouts(start,end,source,json) VALUES(?,?,?,?)",
                                [.int(Int64(start)), .int(Int64(end)), .text(source), .text(json)])
                    note(start)
                }
            }
            if tables.contains("sleeps") {
                let rows = try sql.query("""
                    SELECT a.start, a.end, a.is_nap, a.json FROM \(alias).sleeps a
                    WHERE a.manual = 1 AND NOT EXISTS (
                        SELECT 1 FROM main.sleeps m WHERE m.manual = 1 AND m.end > a.start AND m.start < a.end)
                    """) { r in (Int(r.int(0) ?? 0), Int(r.int(1) ?? 0), r.int(2) ?? 0, r.text(3) ?? "{}") }
                for (start, end, nap, json) in rows {
                    try sql.run("DELETE FROM sleeps WHERE manual = 0 AND end > ? AND start < ?", [.int(Int64(start)), .int(Int64(end))])
                    try sql.run("INSERT INTO sleeps(start,end,is_nap,manual,json) VALUES(?,?,?,1,?)",
                                [.int(Int64(start)), .int(Int64(end)), .int(nap), .text(json)])
                    note(start)
                }
            }
            if tables.contains("ecg") {
                try sql.execute("""
                    INSERT INTO main.ecg(start,source,external_id,rate,samples,json)
                    SELECT a.start,a.source,a.external_id,a.rate,a.samples,a.json FROM \(alias).ecg a
                    WHERE NOT EXISTS (SELECT 1 FROM main.ecg m WHERE m.start = a.start AND m.source = a.source);
                    """)
            }
            if tables.contains("kv") {
                for key in Self.mergeableListKeys {
                    guard let theirs = try sql.query("SELECT value FROM \(alias).kv WHERE key = ?", [.text(key)], { $0.text(0) }).first ?? nil
                    else { continue }
                    let mine = try sql.query("SELECT value FROM main.kv WHERE key = ?", [.text(key)], { $0.text(0) }).first ?? nil
                    guard let merged = Self.mergeJSON(mine: mine, theirs: theirs), merged != mine else { continue }
                    try sql.run("INSERT OR REPLACE INTO kv(key,value) VALUES(?,?)", [.text(key), .text(merged)])
                }
            }
        }
        return earliest
    }

    /// Lists: the restored copy's elements plus those of `theirs` it lacks (same JSON = same element). Dictionaries:
    /// the copy's keys plus the ones it lacks. Anything else, or JSON that doesn't read: the copy's value stays.
    static func mergeJSON(mine: String?, theirs: String) -> String? {
        guard let mine else { return theirs }
        guard let a = try? JSONSerialization.jsonObject(with: Data(mine.utf8)),
              let b = try? JSONSerialization.jsonObject(with: Data(theirs.utf8)) else { return mine }
        func canon(_ o: Any) -> String {
            (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .fragmentsAllowed]))
                .map { String(decoding: $0, as: UTF8.self) } ?? ""
        }
        let out: Any
        if let la = a as? [Any], let lb = b as? [Any] {
            var seen = Set(la.map(canon))
            var list = la
            for e in lb where seen.insert(canon(e)).inserted { list.append(e) }
            guard list.count != la.count else { return mine }
            out = list
        } else if var da = a as? [String: Any], let db = b as? [String: Any] {
            let before = da.count
            for (k, v) in db where da[k] == nil { da[k] = v }
            guard da.count != before else { return mine }
            out = da
        } else {
            return mine
        }
        return (try? JSONSerialization.data(withJSONObject: out)).map { String(decoding: $0, as: UTF8.self) } ?? mine
    }
}
