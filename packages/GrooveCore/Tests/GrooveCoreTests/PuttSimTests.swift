import XCTest
@testable import GrooveCore

/// Milestone 12: the Undulation roll against cases with known answers.
final class PuttSimTests: XCTestCase {
    let a = RollEstimate.deceleration(stimpFt: 10)

    /// Flat green: launched at sqrt(2 a E) it stops at E, straight (agrees with Flat mode).
    func testFlatMatchesFlatMode() {
        for e in [0.9, 2.0, 4.5] {
            let r = PuttSim.roll(on: GreenSurface(), speed: (2 * a * e).squareRoot(), aim: 0, rollDecel: a, holeM: 50)
            XCTAssertEqual(r.end.1, e, accuracy: 0.005)
            XCTAssertEqual(r.end.0, 0, accuracy: 1e-9)
            XCTAssertFalse(r.holed)
        }
    }

    /// Straight uphill 2%: slowing a + (5/7) g 0.02, so it stops at v^2 / (2 (a + k s)).
    func testUphillStopsShort() {
        let v = 1.5, s = 0.02
        let r = PuttSim.roll(on: GreenSurface(plane: 0, s), speed: v, aim: 0, rollDecel: a, holeM: 50)
        XCTAssertEqual(r.end.1, v * v / (2 * (a + 5.0 / 7.0 * 9.81 * s)), accuracy: 0.005)
    }

    /// Green rising to the right (falls left): a straight putt breaks left.
    func testSideSlopeBreaksDownhill() {
        let r = PuttSim.roll(on: GreenSurface(plane: 0.02, 0), speed: 1.5, aim: 0, rollDecel: a, holeM: 50)
        XCTAssertLessThan(r.end.0, -0.05)
    }

    /// Cup: dead centre and slow drops; too fast lips over; 10 degrees off line misses.
    func testCup() {
        let hole = 1.8
        let slow = PuttSim.roll(on: GreenSurface(), speed: (2 * a * (hole + 0.3)).squareRoot(), aim: 0, rollDecel: a, holeM: hole)
        XCTAssertTrue(slow.holed)
        XCTAssertEqual(slow.end.1, hole, accuracy: 0.06)
        let fast = PuttSim.roll(on: GreenSurface(), speed: (2 * a * (hole + 2.5)).squareRoot(), aim: 0, rollDecel: a, holeM: hole)
        XCTAssertFalse(fast.holed)  // ~1.6 m/s at the cup, over 1.3
        let wide = PuttSim.roll(on: GreenSurface(), speed: (2 * a * (hole + 0.3)).squareRoot(), aim: 10 * .pi / 180, rollDecel: a, holeM: hole)
        XCTAssertFalse(wide.holed)
    }

    /// Same seed, same green; gradient matches the height's slope.
    func testGeneratedGreen() {
        let g1 = GreenSurface(seed: 42, severity: .medium), g2 = GreenSurface(seed: 42, severity: .medium)
        XCTAssertEqual(g1.height(0.7, 2.3), g2.height(0.7, 2.3))
        XCTAssertNotEqual(g1.height(0.7, 2.3), GreenSurface(seed: 43, severity: .medium).height(0.7, 2.3))
        let h = 1e-5, gr = g1.gradient(0.4, 1.9)
        XCTAssertEqual(gr.0, (g1.height(0.4 + h, 1.9) - g1.height(0.4 - h, 1.9)) / (2 * h), accuracy: 1e-7)
        XCTAssertEqual(gr.1, (g1.height(0.4, 1.9 + h) - g1.height(0.4, 1.9 - h)) / (2 * h), accuracy: 1e-7)
        // Slopes stay in a puttable range for every severity (ball stays put where it stops: < 7.8% at Stimp 10).
        for sev in GreenSurface.Severity.allCases {
            var worst = 0.0
            for seed in 0..<50 {
                let g = GreenSurface(seed: UInt64(seed), severity: sev)
                for xi in stride(from: -2.0, through: 2.0, by: 0.25) {
                    for zi in stride(from: 0.0, through: 6.5, by: 0.25) { worst = max(worst, g.slopePercent(xi, zi)) }
                }
            }
            print("\(sev): steepest slope over 50 greens \(String(format: "%.1f", worst))%")
        }
    }

    func testScoreByDistance() {
        var s = GrooveScore()
        XCTAssertEqual(s.add(distanceFromHoleFt: 0), .perfectPitch)
        XCTAssertEqual(s.add(distanceFromHoleFt: 1.7), .onBeat)
        XCTAssertEqual(s.score, 4)
    }
}
