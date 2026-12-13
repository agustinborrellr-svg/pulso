import Foundation
import PulseStore

/// Reads the data exports of other wearables' apps into imported days (never named in the UI). Each file is
/// recognised by its content (and, for JSON, its name), all are optional, and a day only takes what the
/// files bring. Formats, as checked against public exports and the importers that read them:
///
/// - Fitbit (Google Takeout `Fitbit/`): `Global Export Data/sleep-*.json` (`dateOfSleep`, `startTime`,
///   `minutesAsleep`, `levels.summary`), `resting_heart_rate-*.json` (`value.date` MM/dd/yy, `value.value`),
///   `steps-*.json` (per minute, UTC, value as text), `demographic_vo2_max-*.json`
///   (`filteredDemographicVO2Max`), and the CSVs `Daily Heart Rate Variability Summary` (`timestamp,rmssd,…`),
///   `Daily Respiratory Rate Summary` (`timestamp,daily_respiratory_rate`) and `Daily SpO2`
///   (`timestamp,average_value,…`).
/// - Oura (membership hub export): semicolon-separated CSVs with the API v2 columns — `sleepmodel.csv`
///   (`type`, `day`, `bedtime_start`, `bedtime_end`, durations in seconds, `lowest_heart_rate`, `average_hrv`,
///   `average_breath`), `dailyactivity.csv` (`day`, `steps`), `dailyspo2.csv` (`spo2_percentage` JSON).
/// - Garmin (data management export): `DI-Connect-Wellness/*sleepData.json` (`calendarDate`,
///   `sleepStartTimestampGMT`, `deepSleepSeconds`, …) and `DI-Connect-Aggregator/UDSFile_*.json`
///   (`calendarDate`, `totalSteps`, `restingHeartRate`).
///
/// HRV is only taken where the file says it is RMSSD (Fitbit, Oura): Pulse's baselines are RMSSD, and SDNN
/// is a different number.
public enum OtherExports {
    public enum Source: String, Sendable { case fitbit, oura, garmin }

    /// What a file holds, for the import screen.
    public enum Kind: String, CaseIterable, Sendable {
        case sleep, restingHR, hrv, respiration, spo2, steps, vo2max, daily

        public var label: String {
            switch self {
            case .sleep: return "Sueño"
            case .restingHR: return "FC en reposo"
            case .hrv: return "VFC"
            case .respiration: return "Respiración"
            case .spo2: return "Oxígeno en sangre"
            case .steps: return "Pasos"
            case .vo2max: return "VO₂ máx"
            case .daily: return "Resumen diario"
            }
        }
    }

    public struct Recognised: Equatable, Sendable {
        public var source: Source
        public var kinds: [Kind]
    }

    /// Whether a file inside an export is worth unpacking: the formats above plus any CSV (a previous app's
    /// own CSVs are recognised by content). Leaves out the big per-second / per-minute series nothing here
    /// reads (Fitbit's `heart_rate-*.json` alone is several MB a day).
    public static func worthReading(_ path: String) -> Bool {
        let name = (path as NSString).lastPathComponent.lowercased()
        if name.hasSuffix(".json") {
            return ["sleep-", "resting_heart_rate-", "steps-", "demographic_vo2_max-"].contains { name.hasPrefix($0) }
                || name.contains("sleepdata") || name.hasPrefix("udsfile")
        }
        guard name.hasSuffix(".csv") else { return false }
        return !["minute spo2", "heart rate variability details", "histogram", "heartrate.csv"].contains { name.contains($0) }
    }

    /// Saves imported days: a day already imported keeps the fields this import does not bring, and the
    /// new values win where both have one. Days measured by the strap are untouched (they live elsewhere).
    public static func store(_ days: [DaySummary], in db: PulseDatabase) throws -> Int {
        let known = Dictionary(try db.importedDays().map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a })
        for d in days {
            try db.saveImported(WhoopExport.merge(d, known[d.day] ?? d))
        }
        return days.count
    }

    /// Nil when the file is none of the formats read here.
    public static func recognise(name: String, text: String) -> Recognised? {
        let lower = (name as NSString).lastPathComponent.lowercased()
        let head = firstLine(text).lowercased()
        // Fitbit CSVs
        if head.hasPrefix("timestamp,rmssd") { return Recognised(source: .fitbit, kinds: [.hrv]) }
        if head.hasPrefix("timestamp,daily_respiratory_rate") { return Recognised(source: .fitbit, kinds: [.respiration]) }
        if head.hasPrefix("timestamp,average_value"), lower.contains("spo2") { return Recognised(source: .fitbit, kinds: [.spo2]) }
        // Oura CSVs (semicolon-separated)
        if head.contains(";") {
            let cols = Set(head.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) })
            if cols.contains("bedtime_start") && cols.contains("total_sleep_duration") {
                return Recognised(source: .oura, kinds: [.sleep, .restingHR, .hrv, .respiration])
            }
            if cols.contains("steps") && cols.contains("day") && cols.contains("active_calories") {
                return Recognised(source: .oura, kinds: [.steps])
            }
            if cols.contains("spo2_percentage") && cols.contains("day") { return Recognised(source: .oura, kinds: [.spo2]) }
        }
        // JSON
        guard lower.hasSuffix(".json"), let first = firstJSONObject(text) else { return nil }
        if first["dateOfSleep"] != nil && first["minutesAsleep"] != nil { return Recognised(source: .fitbit, kinds: [.sleep]) }
        if lower.hasPrefix("resting_heart_rate"), (first["value"] as? [String: Any])?["value"] != nil {
            return Recognised(source: .fitbit, kinds: [.restingHR])
        }
        if lower.hasPrefix("steps-"), first["dateTime"] != nil, first["value"] != nil { return Recognised(source: .fitbit, kinds: [.steps]) }
        if (first["value"] as? [String: Any])?["filteredDemographicVO2Max"] != nil { return Recognised(source: .fitbit, kinds: [.vo2max]) }
        if first["calendarDate"] != nil && first["sleepStartTimestampGMT"] != nil {
            return Recognised(source: .garmin, kinds: [.sleep])
        }
        if first["calendarDate"] != nil && (first["totalSteps"] != nil || first["restingHeartRate"] != nil) {
            return Recognised(source: .garmin, kinds: [.daily])
        }
        return nil
    }

    /// Reads every recognised file into imported days (one per Pulse day, fields merged across files).
    public static func read(_ files: [WhoopExport.File], calendar: Calendar = .current) -> [DaySummary] {
        var days: [String: DaySummary] = [:]
        func put(_ d: DaySummary) { days[d.day] = WhoopExport.merge(days[d.day], d) }
        func blank(_ day: String, _ src: Source) -> DaySummary {
            var d = DaySummary(day: day)
            d.source = src.rawValue
            d.calibrating = false
            return d
        }
        for f in files {
            guard let r = recognise(name: f.name, text: f.text) else { continue }
            switch (r.source, r.kinds.first) {
            case (.fitbit, .sleep?): fitbitSleep(f.text, calendar: calendar).forEach(put)
            case (.fitbit, .restingHR?):
                for o in jsonArray(f.text) {
                    guard let v = o["value"] as? [String: Any], let date = v["date"] as? String,
                          let day = usDay(date), let x = number(v["value"]), x > 20 else { continue }
                    var d = blank(day, .fitbit); d.rhr = x; put(d)
                }
            case (.fitbit, .steps?):
                var perDay: [String: Int] = [:]
                for o in jsonArray(f.text) {
                    guard let t = o["dateTime"] as? String, let n = number(o["value"]), n > 0,
                          let at = usDate(t, utc: true) else { continue }
                    perDay[DayKey.string(at, calendar: calendar), default: 0] += Int(n)
                }
                for (day, n) in perDay { var d = blank(day, .fitbit); d.steps = n; put(d) }
            case (.fitbit, .vo2max?):
                for o in jsonArray(f.text) {
                    guard let t = o["dateTime"] as? String, let day = usDay(t),
                          let x = number((o["value"] as? [String: Any])?["filteredDemographicVO2Max"]), x > 10 else { continue }
                    var d = blank(day, .fitbit); d.vo2max = x; put(d)
                }
            case (.fitbit, let k?):
                let rows = CSV.parse(f.text)
                for row in rows.dropFirst() where row.count >= 2 {
                    guard let x = Double(row[1]), x > 0 else { continue }
                    let day = String(row[0].prefix(10))
                    guard DayKey.date(day, calendar: calendar) != nil else { continue }
                    var d = blank(day, .fitbit)
                    switch k {
                    case .hrv: d.hrv = x
                    case .respiration: d.respRate = x
                    case .spo2: d.spo2 = x
                    default: continue
                    }
                    put(d)
                }
            case (.oura, .sleep?): ouraSleep(f.text, calendar: calendar).forEach(put)
            case (.oura, .steps?):
                for row in OuraCSV.rows(f.text) {
                    guard let day = row["day"].map({ String($0.prefix(10)) }), let n = row["steps"].flatMap(Double.init), n > 0 else { continue }
                    var d = blank(day, .oura); d.steps = Int(n); put(d)
                }
            case (.oura, .spo2?):
                for row in OuraCSV.rows(f.text) {
                    guard let day = row["day"].map({ String($0.prefix(10)) }), let j = row["spo2_percentage"],
                          let o = try? JSONSerialization.jsonObject(with: Data(j.utf8)) as? [String: Any],
                          let x = number(o["average"]), x > 50, x <= 100 else { continue }
                    var d = blank(day, .oura); d.spo2 = x; put(d)
                }
            case (.garmin, .sleep?): garminSleep(f.text, calendar: calendar).forEach(put)
            case (.garmin, .daily?):
                for o in jsonArray(f.text) {
                    guard let day = (o["calendarDate"] as? String).map({ String($0.prefix(10)) }) else { continue }
                    var d = blank(day, .garmin)
                    if let n = number(o["totalSteps"]), n > 0 { d.steps = Int(n) }
                    if let x = number(o["restingHeartRate"]), x > 20 { d.rhr = x }
                    guard d.steps != nil || d.rhr != nil else { continue }
                    put(d)
                }
            default: continue
            }
        }
        return days.values.filter { DayKey.date($0.day, calendar: calendar) != nil }.sorted { $0.day < $1.day }
    }

    // MARK: Sleep

    /// The longest sleep of each `dateOfSleep` is the night; the rest count as naps of that day.
    static func fitbitSleep(_ text: String, calendar: Calendar) -> [DaySummary] {
        var byDay: [String: [[String: Any]]] = [:]
        for o in jsonArray(text) {
            guard let day = o["dateOfSleep"] as? String, number(o["minutesAsleep"]) != nil else { continue }
            byDay[String(day.prefix(10)), default: []].append(o)
        }
        return byDay.compactMap { day, logs in
            let sorted = logs.sorted { (number($0["minutesAsleep"]) ?? 0) > (number($1["minutesAsleep"]) ?? 0) }
            guard let main = sorted.first else { return nil }
            var d = DaySummary(day: day)
            d.source = Source.fitbit.rawValue
            d.calibrating = false
            d.sleepMinutes = number(main["minutesAsleep"])
            d.inBedMinutes = number(main["timeInBed"])
            d.sleepEfficiency = number(main["efficiency"]).map { $0 / 100 }
            d.sleepStart = (main["startTime"] as? String).flatMap { localISO($0, calendar: calendar) }
            d.sleepEnd = (main["endTime"] as? String).flatMap { localISO($0, calendar: calendar) }
            if let s = (main["levels"] as? [String: Any])?["summary"] as? [String: Any], s["deep"] != nil {
                func m(_ k: String) -> Double? { number((s[k] as? [String: Any])?["minutes"]) }
                d.deepMinutes = m("deep"); d.lightMinutes = m("light"); d.remMinutes = m("rem"); d.awakeMinutes = m("wake")
            }
            let naps = sorted.dropFirst().compactMap { number($0["minutesAsleep"]) }.reduce(0, +)
            if naps > 0 { d.napMinutes = naps }
            return d
        }
    }

    /// `long_sleep` periods are the night (the longest one if there are several); `sleep` and `late_nap`
    /// are naps; `rest` and `deleted` are skipped. Durations come in seconds. Resting HR is the period's
    /// lowest HR (how the app shows it).
    static func ouraSleep(_ text: String, calendar: Calendar) -> [DaySummary] {
        var nights: [String: [String: String]] = [:]
        var naps: [String: Double] = [:]
        for row in OuraCSV.rows(text) {
            guard let day = row["day"].map({ String($0.prefix(10)) }), let type = row["type"]?.lowercased() else { continue }
            let asleep = row["total_sleep_duration"].flatMap(Double.init) ?? 0
            switch type {
            case "long_sleep":
                if asleep > (nights[day]?["total_sleep_duration"].flatMap(Double.init) ?? -1) { nights[day] = row }
            case "sleep", "late_nap":
                naps[day, default: 0] += asleep / 60
            default: continue
            }
        }
        var out: [DaySummary] = nights.map { day, row in
            var d = DaySummary(day: day)
            d.source = Source.oura.rawValue
            d.calibrating = false
            func minutes(_ k: String) -> Double? { row[k].flatMap(Double.init).map { $0 / 60 } }
            d.sleepMinutes = minutes("total_sleep_duration")
            d.inBedMinutes = minutes("time_in_bed")
            d.deepMinutes = minutes("deep_sleep_duration")
            d.lightMinutes = minutes("light_sleep_duration")
            d.remMinutes = minutes("rem_sleep_duration")
            d.awakeMinutes = minutes("awake_time")
            d.sleepEfficiency = row["efficiency"].flatMap(Double.init).map { $0 / 100 }
            d.rhr = row["lowest_heart_rate"].flatMap(Double.init).flatMap { $0 > 20 ? $0 : nil }
            d.hrv = row["average_hrv"].flatMap(Double.init).flatMap { $0 > 0 ? $0 : nil }
            d.respRate = row["average_breath"].flatMap(Double.init).flatMap { $0 > 0 ? $0 : nil }
            d.sleepStart = row["bedtime_start"].flatMap(offsetISO)
            d.sleepEnd = row["bedtime_end"].flatMap(offsetISO)
            if let n = naps[day], n > 0 { d.napMinutes = n }
            return d
        }
        for (day, n) in naps where nights[day] == nil && n > 0 {
            var d = DaySummary(day: day)
            d.source = Source.oura.rawValue
            d.calibrating = false
            d.napMinutes = n
            out.append(d)
        }
        return out
    }

    static func garminSleep(_ text: String, calendar: Calendar) -> [DaySummary] {
        jsonArray(text).compactMap { o in
            guard let day = (o["calendarDate"] as? String).map({ String($0.prefix(10)) }) else { return nil }
            func minutes(_ k: String) -> Double? { number(o[k]).map { $0 / 60 } }
            let deep = minutes("deepSleepSeconds"), light = minutes("lightSleepSeconds"), rem = minutes("remSleepSeconds")
            let asleep = [deep, light, rem].compactMap { $0 }.reduce(0, +)
            guard asleep > 0 else { return nil }
            var d = DaySummary(day: day)
            d.source = Source.garmin.rawValue
            d.calibrating = false
            d.sleepMinutes = asleep
            d.deepMinutes = deep; d.lightMinutes = light; d.remMinutes = rem
            d.awakeMinutes = minutes("awakeSleepSeconds")
            d.sleepStart = gmt(o["sleepStartTimestampGMT"])
            d.sleepEnd = gmt(o["sleepEndTimestampGMT"])
            if let r = number(o["averageRespiration"]), r > 4, r < 40 { d.respRate = r }
            return d
        }
    }

    // MARK: Parsing helpers

    static func firstLine(_ text: String) -> String {
        var s = Substring(text)
        if s.first == "\u{FEFF}" { s = s.dropFirst() }
        return String(s.prefix { $0 != "\n" && $0 != "\r" })
    }

    static func jsonArray(_ text: String) -> [[String: Any]] {
        (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [[String: Any]] ?? []
    }

    static func firstJSONObject(_ text: String) -> [String: Any]? {
        jsonArray(text).first
    }

    static func number(_ v: Any?) -> Double? {
        switch v {
        case let n as NSNumber: return n.doubleValue
        case let s as String: return Double(s.trimmingCharacters(in: .whitespaces))
        default: return nil
        }
    }

    private static func formatter(_ f: String, utc: Bool) -> DateFormatter {
        let d = DateFormatter()
        d.locale = Locale(identifier: "en_US_POSIX")
        d.dateFormat = f
        if utc { d.timeZone = TimeZone(identifier: "UTC") }
        return d
    }

    /// "10/09/23" or "10/09/23 00:00:00" → "2023-10-09" (the date as written, no time zone shift).
    static func usDay(_ s: String) -> String? {
        let p = s.prefix(8).split(separator: "/")
        guard p.count == 3, let m = Int(p[0]), let d = Int(p[1]), let y = Int(p[2]), (1...12).contains(m), (1...31).contains(d) else { return nil }
        return String(format: "%04d-%02d-%02d", 2000 + y, m, d)
    }

    static func usDate(_ s: String, utc: Bool) -> Date? {
        formatter("MM/dd/yy HH:mm:ss", utc: utc).date(from: s)
    }

    /// "2023-11-07T01:25:30.000" in the user's own time zone.
    static func localISO(_ s: String, calendar: Calendar) -> Int? {
        let f = formatter("yyyy-MM-dd'T'HH:mm:ss", utc: false)
        f.timeZone = calendar.timeZone
        return f.date(from: String(s.prefix(19))).map { Int($0.timeIntervalSince1970) }
    }

    /// "2024-01-02T23:10:00+01:00" (or with fractions).
    static func offsetISO(_ s: String) -> Int? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        if let d = f.date(from: s) { return Int(d.timeIntervalSince1970) }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s).map { Int($0.timeIntervalSince1970) }
    }

    /// Garmin GMT timestamps: "2023-01-01T22:30:00.0", or milliseconds.
    static func gmt(_ v: Any?) -> Int? {
        if let n = v as? NSNumber { return n.intValue / 1000 }
        guard let s = v as? String else { return nil }
        return formatter("yyyy-MM-dd'T'HH:mm:ss", utc: true).date(from: String(s.prefix(19))).map { Int($0.timeIntervalSince1970) }
    }
}

/// Oura's semicolon-separated files. Its writer is not strict CSV: a field is quoted only when it starts with
/// a quote (unquoted JSON keeps its quotes), and a whole record may come wrapped in one pair of quotes.
enum OuraCSV {
    static func rows(_ text: String) -> [[String: String]] {
        var lines = text.split(omittingEmptySubsequences: true, whereSeparator: { $0 == "\n" || $0 == "\r\n" }).map(String.init)
        guard !lines.isEmpty else { return [] }
        if lines[0].first == "\u{FEFF}" { lines[0].removeFirst() }
        let header = fields(lines[0]).map { $0.trimmingCharacters(in: .whitespaces) }
        return lines.dropFirst().compactMap { line in
            var f = fields(line.trimmingCharacters(in: CharacterSet(charactersIn: "\r")))
            if f.count == 1, header.count > 1 { f = fields(f[0]) }
            guard f.count > 1 else { return nil }
            if f.count < header.count {
                let pad = [String](repeating: "", count: header.count - f.count)
                // A short record has lost its leading id (a UUID) when the header starts with one.
                f = header.first == "id" && UUID(uuidString: f[0]) == nil ? pad + f : f + pad
            }
            var row: [String: String] = [:]
            for (i, h) in header.enumerated() where i < f.count && !f[i].isEmpty { row[h] = f[i] }
            return row
        }
    }

    static func fields(_ line: String) -> [String] {
        var out: [String] = []
        var field = ""
        var quoted = false, atStart = true
        var chars = Array(line)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if quoted {
                if c == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" { field.append("\""); i += 1 } else { quoted = false }
                } else {
                    field.append(c)
                }
            } else if c == ";" {
                out.append(field); field = ""; atStart = true; i += 1; continue
            } else if c == "\"" && atStart {
                quoted = true
            } else {
                field.append(c)
            }
            atStart = false
            i += 1
        }
        out.append(field)
        chars.removeAll()
        return out
    }
}
