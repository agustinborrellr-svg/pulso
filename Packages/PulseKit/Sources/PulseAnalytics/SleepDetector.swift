import Foundation
import PulseStore

/// Finds sleep periods in a span of minute epochs using movement, heart rate and the strap's own
/// on-device sleep flag. Pure function of its inputs.
public enum SleepDetector {
    public struct Block: Equatable {
        public var startIndex: Int
        public var endIndex: Int // inclusive
        public var length: Int { endIndex - startIndex + 1 }
    }

    public struct Config {
        public var windowMinutes = 15
        public var stillFractionForSleep = 0.75
        public var mergeGapMinutes = 25
        public var minBlockMinutes = 20
        public init() {}
    }

    /// Movement level below which a minute counts as still. Adaptive to the wearer's rest floor.
    public static func stillThreshold(_ epochs: [MinuteEpoch]) -> Double {
        let m = epochs.filter { $0.worn }.compactMap { $0.motion }
        guard let p10 = Stats.percentile(m, 10) else { return 0.03 }
        return Stats.clamp(p10 * 2.5 + 0.004, 0.012, 0.06)
    }

    /// Sleep-floor heart rate: the 5th percentile of worn 5-minute mean HR in the span.
    public static func hrFloor(_ epochs: [MinuteEpoch]) -> Double? {
        var means: [Double] = []
        var i = 0
        while i + 5 <= epochs.count {
            let hrs = epochs[i..<i + 5].compactMap { $0.worn ? $0.hr : nil }
            if hrs.count >= 4, let m = Stats.mean(hrs) { means.append(m) }
            i += 5
        }
        return Stats.percentile(means, 5)
    }

    /// Per-minute sleep-candidate flags.
    public static func candidates(_ epochs: [MinuteEpoch], config: Config = Config()) -> [Bool] {
        let n = epochs.count
        guard n > 0 else { return [] }
        let thr = stillThreshold(epochs)
        let floor = hrFloor(epochs)
        let hrLimit = floor.map { max($0 * 1.22, $0 + 12) }
        let still: [Double] = epochs.map { e in
            guard e.worn else { return -1 } // unknown
            if let m = e.motion { return m < thr ? 1 : 0 }
            return e.posture < 0.05 ? 1 : 0
        }
        let half = config.windowMinutes / 2
        var out = [Bool](repeating: false, count: n)
        for i in 0..<n {
            guard epochs[i].worn else { continue }
            let lo = max(0, i - half), hi = min(n - 1, i + half)
            var stillCount = 0.0, known = 0.0, asleepVotes = 0.0, hrs: [Double] = []
            for k in lo...hi {
                if still[k] >= 0 {
                    known += 1
                    stillCount += still[k]
                }
                asleepVotes += epochs[k].strapAsleepFraction
                if epochs[k].worn, let h = epochs[k].hr { hrs.append(h) }
            }
            guard known >= Double(hi - lo + 1) * 0.6 else { continue }
            let stillFrac = stillCount / known
            let asleepFrac = asleepVotes / Double(hi - lo + 1)
            let hrMed = Stats.median(hrs)
            let hrOK = hrLimit.map { lim in hrMed.map { $0 <= lim } ?? false } ?? true
            if asleepFrac >= 0.6 && stillFrac >= 0.5 {
                out[i] = true
            } else if stillFrac >= config.stillFractionForSleep && hrOK {
                out[i] = true
            }
        }
        return out
    }

    /// Contiguous candidate blocks, merged across short awakenings / off-wrist blips.
    public static func blocks(_ epochs: [MinuteEpoch], config: Config = Config()) -> [Block] {
        let c = candidates(epochs, config: config)
        var raw: [Block] = []
        var start: Int?
        for i in 0..<c.count {
            if c[i] {
                if start == nil { start = i }
            } else if let s = start {
                raw.append(Block(startIndex: s, endIndex: i - 1))
                start = nil
            }
        }
        if let s = start { raw.append(Block(startIndex: s, endIndex: c.count - 1)) }
        var merged: [Block] = []
        for b in raw {
            if var last = merged.last, b.startIndex - last.endIndex - 1 <= config.mergeGapMinutes {
                last.endIndex = b.endIndex
                merged[merged.count - 1] = last
            } else {
                merged.append(b)
            }
        }
        return merged.filter { $0.length >= config.minBlockMinutes }
    }

    /// The signs `daytimeSleepIsPlausible` weighs, kept apart so the Lab and the tests can see why a block
    /// was taken or left.
    public struct DaytimeEvidence: Equatable {
        /// The strap's own on-device flag says asleep for half the block or more.
        public var strapAsleep = false
        /// Median HR near the sleeping floor.
        public var hrNearFloor = false
        /// Falling asleep changes the body: HR keeps dropping inside the block, or the wrist warms.
        public var onsetChange = false
        /// Share of worn minutes below the stillness threshold.
        public var stillShare = 0.0
        public var signs: Int { [strapAsleep, hrNearFloor, onsetChange].filter { $0 }.count }
    }

    /// Minimum share of still minutes in a daytime block: lying awake in front of the TV still has small
    /// movements (the remote, the phone, shifting) every few minutes; a nap is almost all still.
    public static let daytimeStillShare = 0.85
    public static let onsetHRDrop = 4.0
    public static let onsetTempRise = 0.3

    public static func daytimeEvidence(_ epochs: [MinuteEpoch], block: Block, stillThreshold thr: Double,
                                       hrFloor: Double?) -> DaytimeEvidence {
        var e = DaytimeEvidence()
        let inBlock = epochs[block.startIndex...block.endIndex].filter { $0.worn }
        guard !inBlock.isEmpty else { return e }
        e.strapAsleep = inBlock.reduce(0) { $0 + $1.strapAsleepFraction } / Double(inBlock.count) >= 0.5
        let hrs = inBlock.compactMap(\.hr)
        if inBlock.count >= 30, let floor = hrFloor, let hr = Stats.median(hrs) {
            e.hrNearFloor = hr <= min(floor * 1.12, floor + 8)
        }
        let motions = inBlock.map { m -> Bool in
            if let v = m.motion { return v < thr }
            return m.posture < 0.05
        }
        e.stillShare = Double(motions.filter { $0 }.count) / Double(motions.count)
        // HR keeps falling after you lie still when you fall asleep; awake, it settles in a few minutes and stays.
        // First 10 minutes of the block vs its lowest later 10-minute median.
        if hrs.count >= 20, let first = Stats.median(Array(hrs.prefix(10))) {
            var lowest = Double.infinity
            var i = 10
            while i + 10 <= hrs.count {
                if let m = Stats.median(Array(hrs[i..<i + 10])) { lowest = min(lowest, m) }
                i += 5
            }
            if first - lowest >= onsetHRDrop { e.onsetChange = true }
        }
        // The wrist warms when you fall asleep: second half of the block vs the quarter hour before it
        // (skipping the 2 minutes right before, often the lying down itself).
        let preHi = block.startIndex - 2, preLo = max(0, block.startIndex - 17)
        if preHi > preLo {
            let tb = epochs[preLo..<preHi].filter { $0.worn }.compactMap(\.temp), ti = inBlock.compactMap(\.temp)
            if tb.count >= 5, ti.count >= 10, let a = Stats.median(tb), let b = Stats.median(Array(ti.suffix(ti.count / 2))),
               b - a >= onsetTempRise {
                e.onsetChange = true
            }
        }
        return e
    }

    /// Daytime blocks need more evidence than a night: lying still on the sofa or in bed watching TV looks
    /// like sleep to motion, and can bring HR close to the sleeping floor. Accept one only when it is almost
    /// all still and at least two of three sleep signs agree (strap flag, HR near the floor, the change of
    /// falling asleep). The user's answer («No dormí» / «Siesta») always wins over this.
    public static func daytimeSleepIsPlausible(_ epochs: [MinuteEpoch], block: Block, stillThreshold: Double,
                                               hrFloor: Double?) -> Bool {
        guard epochs[block.startIndex...block.endIndex].filter({ $0.worn }).count >= 20 else { return false }
        let e = daytimeEvidence(epochs, block: block, stillThreshold: stillThreshold, hrFloor: hrFloor)
        return e.stillShare >= daytimeStillShare && e.signs >= 2
    }
}
