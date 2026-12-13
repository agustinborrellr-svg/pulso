import Foundation
import PulseStore

/// Turns what other apps keep in Apple Health (the watch, another ring, the phone) into imported days, only for
/// days the strap did not measure: the strap measures better, so Health fills the gaps and never competes.
/// Pulse's own writes to Health are left out by the caller (by source), so nothing comes back in.
///
/// HRV is not taken: Health stores SDNN, and Pulse's baselines are RMSSD (a different number).
public enum HealthDays {
    public enum SleepValue: Sendable {
        case inBed, asleep, core, deep, rem, awake
    }

    /// One sleep analysis sample, with the app or device that wrote it.
    public struct SleepPiece: Sendable {
        public var start: Int
        public var end: Int
        public var value: SleepValue
        public var source: String

        public init(start: Int, end: Int, value: SleepValue, source: String) {
            self.start = start
            self.end = end
            self.value = value
            self.source = source
        }
    }

    /// Daily values from Health's statistics (sources merged the way Health shows them).
    public struct Daily: Sendable {
        public var steps: [String: Int] = [:]
        public var restingHR: [String: Double] = [:]
        public var vo2max: [String: Double] = [:]
        public var respiration: [String: Double] = [:]
        /// Percent (Health stores a fraction; the caller multiplies by 100).
        public var spo2: [String: Double] = [:]

        public init() {}
    }

    /// Pieces of one source closer than this belong to the same sleep.
    static let sessionGap = 60 * 60

    /// The night of each day (the sleep that ends between 00:00 and 16:00), from the source that recorded the
    /// most sleep that night: two apps writing the same night would otherwise count it twice.
    public static func nights(_ pieces: [SleepPiece], calendar: Calendar = .current) -> [DaySummary] {
        struct Session { var source: String; var pieces: [SleepPiece] }
        var sessions: [Session] = []
        for (source, list) in Dictionary(grouping: pieces, by: \.source) {
            var current: [SleepPiece] = []
            var currentEnd = Int.min
            for p in list.sorted(by: { $0.start < $1.start }) {
                if !current.isEmpty && p.start - currentEnd > sessionGap {
                    sessions.append(Session(source: source, pieces: current))
                    current = []
                }
                current.append(p)
                currentEnd = max(currentEnd, p.end)
            }
            if !current.isEmpty { sessions.append(Session(source: source, pieces: current)) }
        }
        func minutes(_ s: Session, _ values: Set<SleepValue>) -> Double {
            Double(s.pieces.filter { values.contains($0.value) }.reduce(0) { $0 + max(0, $1.end - $1.start) }) / 60
        }
        let asleepValues: Set<SleepValue> = [.asleep, .core, .deep, .rem]
        var best: [String: (Session, Double)] = [:]
        for s in sessions {
            let end = s.pieces.map(\.end).max() ?? 0
            let endDate = Date(timeIntervalSince1970: TimeInterval(end))
            guard calendar.component(.hour, from: endDate) < 16 else { continue }
            let asleep = minutes(s, asleepValues)
            guard asleep >= 60 else { continue }
            let day = DayKey.string(endDate, calendar: calendar)
            if asleep > best[day]?.1 ?? 0 { best[day] = (s, asleep) }
        }
        return best.map { day, pick in
            let (s, asleep) = pick
            var d = DaySummary(day: day)
            d.source = "health"
            d.calibrating = false
            d.sleepMinutes = asleep
            let slept = s.pieces.filter { asleepValues.contains($0.value) }
            d.sleepStart = slept.map(\.start).min()
            d.sleepEnd = slept.map(\.end).max()
            let bed = s.pieces.filter { $0.value == .inBed }
            if let a = bed.map(\.start).min(), let b = bed.map(\.end).max(), b > a {
                d.inBedMinutes = Double(b - a) / 60
            } else if let a = s.pieces.map(\.start).min(), let b = s.pieces.map(\.end).max() {
                d.inBedMinutes = Double(b - a) / 60
            }
            if s.pieces.contains(where: { [.core, .deep, .rem].contains($0.value) }) {
                d.lightMinutes = minutes(s, [.core])
                d.deepMinutes = minutes(s, [.deep])
                d.remMinutes = minutes(s, [.rem])
                d.awakeMinutes = minutes(s, [.awake])
            }
            return d
        }
    }

    /// Imported days for every day with something in Health and nothing from the strap. A day already imported
    /// from a file keeps what it has (`known` wins); Health only fills its gaps.
    public static func days(nights: [DaySummary], daily: Daily, strapDays: Set<String>,
                            known: [String: DaySummary]) -> [DaySummary] {
        var out: [String: DaySummary] = [:]
        for n in nights { out[n.day] = n }
        func day(_ key: String) -> DaySummary {
            if let d = out[key] { return d }
            var d = DaySummary(day: key)
            d.source = "health"
            d.calibrating = false
            return d
        }
        for (k, v) in daily.steps where v > 0 { var d = day(k); d.steps = v; out[k] = d }
        for (k, v) in daily.restingHR where v > 20 { var d = day(k); d.rhr = v; out[k] = d }
        for (k, v) in daily.vo2max where v > 10 { var d = day(k); d.vo2max = v; out[k] = d }
        for (k, v) in daily.respiration where v > 4 && v < 40 { var d = day(k); d.respRate = v; out[k] = d }
        for (k, v) in daily.spo2 where v > 50 && v <= 100 { var d = day(k); d.spo2 = v; out[k] = d }
        return out.values
            .filter { !strapDays.contains($0.day) }
            .compactMap { d in
                guard let k = known[d.day] else { return d }
                // A day Health brought before is refreshed (today's steps grow); a file's day keeps its values.
                let merged = k.source == "health" ? WhoopExport.merge(d, k) : WhoopExport.merge(k, d)
                return merged == k ? nil : merged
            }
            .sorted { $0.day < $1.day }
    }
}
