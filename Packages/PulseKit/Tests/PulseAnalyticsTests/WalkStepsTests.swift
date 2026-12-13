import XCTest
import PulseStore
@testable import PulseAnalytics

final class WalkStepsTests: XCTestCase {
    /// Counter readings: `ticks[i]` steps added at second `i`.
    private func samples(_ ticks: [Int], from start: Int = 0, counter: Int = 1000) -> [Sample] {
        var c = counter
        return ticks.enumerated().map { i, n in c += n; return Sample(ts: start + i, hr: 80, steps: c) }
    }

    func testAnArmMovementIsNotAWalk() {
        // The strap credits 6 at once and nothing follows: what it does on a lone arm movement.
        let s = samples([0, 0, 0, 6, 0, 0, 0, 0, 0, 0, 6, 1, 0, 0, 0, 0])
        XCTAssertEqual(Epochs.countedSteps(s).reduce(0) { $0 + $1.steps }, 0)
    }

    func testAWalkCountsFromItsFirstStep() {
        let s = samples([0, 6] + Array(repeating: 2, count: 25) + [0, 0, 0, 0, 0])
        XCTAssertEqual(Epochs.countedSteps(s).reduce(0) { $0 + $1.steps }, 56)
        let m = Epochs.minutes(s, from: 0, to: 60)
        XCTAssertEqual(m[0].walkSteps, 56)
        XCTAssertEqual(m[0].stepsDelta, 56, "the raw counter stays as a movement signal")
        // Pottering about: 46 steps in one go is not a walk yet.
        let short = samples([0, 6] + Array(repeating: 2, count: 20) + [0, 0, 0, 0, 0])
        XCTAssertEqual(Epochs.countedSteps(short).reduce(0) { $0 + $1.steps }, 0)
    }

    func testShortPausesKeepTheWalkTogether() {
        // 10 bursts of 6, 15 s apart (waiting at a crossing): one walk of 60. 16 s apart: ten movements of 6.
        func bursts(_ gap: Int) -> [Int] { (0..<10).flatMap { _ in [6] + Array(repeating: 0, count: gap - 1) } }
        XCTAssertEqual(Epochs.countedSteps(samples([0] + bursts(15))).reduce(0) { $0 + $1.steps }, 60)
        XCTAssertEqual(Epochs.countedSteps(samples([0] + bursts(16))).reduce(0) { $0 + $1.steps }, 0)
    }

    func testStepsAcrossAGapStillCount() {
        var s = samples([0, 0])
        s.append(Sample(ts: 600, hr: 80, steps: 1000 + 900))
        XCTAssertEqual(Epochs.countedSteps(s).reduce(0) { $0 + $1.steps }, 900, "a 10-minute walk the strap kept counting")
        s.append(Sample(ts: 601, hr: 80, steps: 1000 + 900 + 5000))
        XCTAssertEqual(Epochs.countedSteps(s).reduce(0) { $0 + $1.steps }, 900, "5 000 in a second is a reset")
    }
}
