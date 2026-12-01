import Foundation

/// The strap's battery readings over time: how long a charge lasts and what the live stream costs it.
public enum BatteryLog {
    public struct Point: Codable, Equatable, Sendable {
        public var t: Int
        public var pct: Double
        /// Whether the live stream was on when this reading came in (it stays so until the next one).
        public var live: Bool

        public init(t: Int, pct: Double, live: Bool) {
            self.t = t
            self.pct = pct
            self.live = live
        }
    }

    /// Readings older than this are dropped.
    public static let keep = 30 * 86_400
    /// A level this much above the lowest reading since the last charge means the strap was charged again.
    static let chargeJump = 2.0

    /// Adds a reading when the level moved by 0.5 points or more, the stream switched, or an hour went by
    /// (so a later stream change is pinned to the right time).
    public static func append(_ p: Point, to log: [Point]) -> [Point] {
        guard (0...100).contains(p.pct) else { return log }
        var out = log.filter { $0.t >= p.t - keep && $0.t < p.t }
        if let last = out.last, abs(last.pct - p.pct) < 0.5, last.live == p.live, p.t - last.t < 3600 { return out }
        out.append(p)
        return out
    }

    public struct Drain: Equatable, Sendable {
        /// Points lost per day over the discharge so far.
        public var perDay: Double
        /// Hours covered since the last charge.
        public var hours: Double
        /// Points per hour with the live stream on / off, when each has at least 2 h behind it.
        public var liveHourly: Double?
        public var idleHourly: Double?
        public var liveHours: Double

        /// Days a full charge lasts at this pace.
        public var daysPerCharge: Double { perDay > 0 ? 100 / perDay : .infinity }
    }

    /// For each consecutive pair of readings (i, i+1): whether it belongs to a charge. A charge is a rise of
    /// `chargeJump` or more over the lowest reading since the previous charge, followed up to its peak; small
    /// ups and downs of the reading (58 → 58.5 → 58) are not charges.
    public static func chargePairs(_ sorted: [Point]) -> [Bool] {
        let n = sorted.count
        guard n >= 2 else { return [] }
        var charge = [Bool](repeating: false, count: n - 1)
        var trough = 0
        var i = 1
        while i < n {
            if sorted[i].pct < sorted[trough].pct { trough = i }
            if sorted[i].pct - sorted[trough].pct >= chargeJump {
                var j = i
                while j + 1 < n, sorted[j + 1].pct > sorted[j].pct { j += 1 }
                for k in trough..<j { charge[k] = true }
                trough = j
                i = j + 1
                continue
            }
            i += 1
        }
        return charge
    }

    /// End time of each charge (its peak). Rises split by a flat reading or two, less than 3 h apart, are one charge.
    public static func charges(_ sorted: [Point]) -> [Int] {
        let charge = chargePairs(sorted)
        var out: [Int] = []
        var lastEnd: Int?
        for k in charge.indices where charge[k] {
            let startT = sorted[k].t, endT = sorted[k + 1].t
            if let e = lastEnd, startT - e < 3 * 3600, !out.isEmpty { out[out.count - 1] = endT } else { out.append(endT) }
            lastEnd = endT
        }
        return out
    }

    /// Net points lost and hours covered by the discharging pairs in `from...` (jitter up counts back).
    public static func netDrop(_ sorted: [Point], from: Int = .min) -> (drop: Double, hours: Double, liveDrop: Double, liveHours: Double) {
        let charge = chargePairs(sorted)
        var drop = 0.0, hours = 0.0, liveDrop = 0.0, liveH = 0.0
        for k in charge.indices where !charge[k] && sorted[k + 1].t > from {
            let a = sorted[k], b = sorted[k + 1]
            let h = Double(b.t - max(a.t, from)) / 3600
            let d = a.pct - b.pct
            drop += d
            hours += h
            if a.live {
                liveDrop += d
                liveH += h
            }
        }
        return (max(0, drop), hours, max(0, liveDrop), liveH)
    }

    /// The discharge since the last charge. Needs 6 h and 2 points lost, or the pace is mostly rounding.
    public static func drain(_ log: [Point]) -> Drain? {
        let sorted = log.sorted { $0.t < $1.t }
        guard sorted.count >= 2 else { return nil }
        let charge = chargePairs(sorted)
        let start = (charge.lastIndex(of: true).map { $0 + 1 }) ?? 0
        let run = Array(sorted[start...])
        guard run.count >= 2 else { return nil }
        let n = netDrop(run)
        guard n.hours >= 6, n.drop >= 2 else { return nil }
        let idleH = n.hours - n.liveHours
        return Drain(perDay: n.drop / n.hours * 24, hours: n.hours,
                     liveHourly: n.liveHours >= 2 ? n.liveDrop / n.liveHours : nil,
                     idleHourly: idleH >= 2 ? max(0, n.drop - n.liveDrop) / idleH : nil,
                     liveHours: n.liveHours)
    }
}
