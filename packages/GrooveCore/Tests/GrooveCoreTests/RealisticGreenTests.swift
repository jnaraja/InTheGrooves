import XCTest
@testable import GrooveCore

/// Realistic undulation greens (2026-12-27). Rules set before the generator was tuned:
/// (1) the slope within 0.6 m of every hole is at most 1.5 / 2 / 2.5 % (gentle / medium / severe);
/// (2) the ball and the putt are on the green;
/// (3) gradient = derivative of height (the ball and the picture use the same surface);
/// (4) every hole can be holed with some aim (within 45 deg) and speed.
final class RealisticGreenTests: XCTestCase {
    private let holes = [0.9144, 1.83, 3.05, 4.57, 6.1]     // 3, 6, 10, 15, 20 ft

    func testHoleAreaIsFlatEnoughAndPuttIsOnTheGreen() {
        for sev in GreenSurface.Severity.allCases {
            var fails = 0, worstSeen = 0.0, tiers = 0, softened = 0, relief: [Double] = [], lineMax: [Double] = []
            for seed in 1...200 {
                let hole = holes[seed % holes.count]
                let g = GreenSurface(seed: UInt64(seed), severity: sev, holeM: hole)
                if g.relief < 1 { softened += 1 }
                var worst = 0.0
                for i in 0..<16 {
                    let a = Double(i) / 16 * 2 * .pi
                    for r in [0, 0.3, 0.6] { worst = max(worst, g.slopePercent(r * cos(a), hole + r * sin(a)) / 100) }
                }
                worstSeen = max(worstSeen, worst)
                if worst > sev.holeSlopeLimit + 1e-9 { fails += 1 }
                XCTAssertTrue(g.onGreen(0, 0), "ball off the green: \(sev) seed \(seed)")
                XCTAssertTrue(g.onGreen(0, hole + 1), "hole area off the green: \(sev) seed \(seed)")
                if g.shapes.contains(where: { if case .tier = $0 { return true }; return false }) { tiers += 1 }
                // Relief over the green and the steepest slope along the straight putt.
                var lo = Double.infinity, hi = -Double.infinity
                for u in stride(from: -10.0, through: 10, by: 1) {
                    for w in stride(from: -13.0, through: 13, by: 1) where GreenSurface.outlineRadius(g.outline, u, w) <= 1 {
                        let h = GreenSurface.localHeight(g.shapes, u, w); lo = min(lo, h); hi = max(hi, h)
                    }
                }
                relief.append(hi - lo)
                lineMax.append(stride(from: 0, through: hole, by: 0.05).map { g.slopePercent(0, $0) }.max() ?? 0)
            }
            relief.sort(); lineMax.sort()
            print(String(format: "%@: hole-area fails %d/200 (worst %.2f%%), softened %d, tiers %d/200, relief median %.2f m (max %.2f), "
                         + "steepest on the putt line median %.1f%% (90th %.1f%%)",
                         sev.rawValue, fails, worstSeen * 100, softened, tiers, relief[100], relief[199], lineMax[100], lineMax[180]))
            XCTAssertEqual(fails, 0, "\(sev): hole areas steeper than \(sev.holeSlopeLimit * 100)%")
        }
    }

    func testGradientIsTheDerivativeOfHeight() {
        for seed in [3, 17, 99] {
            let g = GreenSurface(seed: UInt64(seed), severity: .severe, holeM: 3)
            for (x, z) in [(0.0, 0.0), (1.3, 2.2), (-2.0, 4.5), (0.4, 3.1)] {
                let e = 1e-5
                let fx = (g.height(x + e, z) - g.height(x - e, z)) / (2 * e)
                let fz = (g.height(x, z + e) - g.height(x, z - e)) / (2 * e)
                let a = g.gradient(x, z)
                XCTAssertEqual(a.0, fx, accuracy: 1e-7); XCTAssertEqual(a.1, fz, accuracy: 1e-7)
            }
        }
    }

    func testSameInputsSameGreen() {
        let a = GreenSurface(seed: 5, severity: .medium, holeM: 2), b = GreenSurface(seed: 5, severity: .medium, holeM: 2)
        XCTAssertEqual(a.height(0.7, 1.1), b.height(0.7, 1.1))
        XCTAssertEqual(a, b)
        XCTAssertNotEqual(a, GreenSurface(seed: 5, severity: .medium, holeM: 3))
        // The classic model is unchanged (old logs replay the same greens).
        XCTAssertEqual(GreenSurface(seed: 12, severity: .severe).model, .classic)
    }

    func testEveryHoleCanBeHoled() {
        let a = RollEstimate.deceleration(stimpFt: 10)
        var notHoled: [String] = []
        for sev in GreenSurface.Severity.allCases {
            for seed in 1...12 {
                let hole = holes[seed % holes.count]
                let g = GreenSurface(seed: UInt64(seed), severity: sev, holeM: hole)
                var done = false
                search: for deg in stride(from: 0.0, through: 45, by: 0.5) {
                    for sgn in [1.0, -1.0] {
                        for extra in stride(from: -0.3, through: 6.0, by: 0.05) {
                            let est = max(hole + extra, 0.2)
                            if PuttSim.roll(on: g, speed: (2 * a * est).squareRoot(), aim: sgn * deg * .pi / 180,
                                            rollDecel: a, holeM: hole, maxSeconds: 20).holed { done = true; break search }
                        }
                    }
                }
                if !done { notHoled.append("\(sev) seed \(seed)") }
            }
        }
        XCTAssertEqual(notHoled, [], "greens with no holing putt")
    }
}
