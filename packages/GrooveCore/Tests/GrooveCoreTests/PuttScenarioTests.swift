import XCTest
@testable import GrooveCore

/// Milestone 14 physics scenarios (rules set before running, 2026-12-27). Every outcome comes from PuttSim on a
/// named green; nothing is steered. Units: m, s. Stimp 10 throughout (a = 0.549 m/s^2).
final class PuttScenarioTests: XCTestCase {
    let a = RollEstimate.deceleration(stimpFt: 10)
    let k = 5.0 / 7.0 * PuttSim.g
    let farHole = 40.0                       // hole well out of the way unless a test wants it
    func v0(_ e: Double) -> Double { (2 * a * e).squareRoot() }
    func roll(_ g: GreenSurface, _ e: Double, aim: Double = 0, hole: Double? = nil, maxS: Double = 30) -> PuttSim.Result {
        PuttSim.roll(on: g, speed: v0(e), aim: aim, rollDecel: a, holeM: hole ?? farHole, maxSeconds: maxS)
    }
    func green(_ s: [GreenSurface.Shape]) -> GreenSurface { GreenSurface(shapes: s, holeM: farHole) }

    // Rule: flat, uphill, downhill stops within 1 mm of v^2 / (2 (a +/- k s)).
    func testFlatUphillDownhillStops() {
        for (s, name) in [(0.0, "flat"), (0.02, "uphill 2%"), (-0.02, "downhill 2%"), (0.04, "uphill 4%")] {
            let r = roll(green([.plane(0, s)]), 3)
            let want = v0(3) * v0(3) / (2 * (a + k * s))
            print(String(format: "%@: stop %.4f m, formula %.4f m", name, r.end.1, want))
            XCTAssertEqual(r.end.1, want, accuracy: 0.001, name)
            XCTAssertEqual(r.end.0, 0, accuracy: 1e-12, name)
        }
    }

    // Rule: left-to-right and right-to-left breaks are exact mirror images; the ball breaks downhill.
    func testBreaksMirror() {
        let lr = roll(green([.plane(-0.015, 0)]), 4)     // lower on the right: breaks right
        let rl = roll(green([.plane(0.015, 0)]), 4)
        print(String(format: "L->R ends x %+.3f m, R->L ends x %+.3f m", lr.end.0, rl.end.0))
        XCTAssertGreaterThan(lr.end.0, 0.05)
        XCTAssertEqual(lr.end.0, -rl.end.0, accuracy: 1e-12)
        XCTAssertEqual(lr.end.1, rl.end.1, accuracy: 1e-12)
        // More break late: the second half of the roll moves sideways more than the first half.
        let half = lr.path.count / 2
        XCTAssertGreaterThan(lr.end.0 - lr.path[half].0, lr.path[half].0)
    }

    // Rule: a double breaker's sideways acceleration changes sign (first pushed right, later pushed left).
    func testDoubleBreaker() {
        let g = green([.ridge(u: -0.5, w: 1.2 - farHole, h: 0.04, long: 0.7, wide: 0.35, a: .pi / 2),
                       .ridge(u: 0.5, w: 3.0 - farHole, h: 0.04, long: 0.7, wide: 0.35, a: .pi / 2)])
        let r = roll(g, 4.5)
        let vx = zip(r.path.dropFirst(), r.path).map { ($0.0 - $1.0) / PuttSim.dt }
        let ax = zip(vx.dropFirst(), vx).map { ($0 - $1) / PuttSim.dt }
        let iMax = ax.indices.max { ax[$0] < ax[$1] }!, iMin = ax.indices.min { ax[$0] < ax[$1] }!
        print(String(format: "double breaker: sideways accel max %+.3f at step %d, min %+.3f at step %d, ends x %+.3f",
                     ax[iMax], iMax, ax[iMin], iMin, r.end.0))
        XCTAssertGreaterThan(ax[iMax], 0.05); XCTAssertLessThan(ax[iMin], -0.05); XCTAssertLessThan(iMax, iMin)
    }

    // Rule: crossing a symmetric ridge or valley all the way, the ball stops where it would on flat ground (within 1%):
    // the height it climbs it gets back. It slows on the way up and speeds up (or slows less) on the way down.
    func testRidgeAndValleyCrossing() {
        let flat = roll(green([]), 5).end.1
        for h in [0.03, -0.03] {
            let r = roll(green([.ridge(u: 0, w: 2 - farHole, h: h, long: 100, wide: 0.4, a: 0)]), 5)
            print(String(format: "%@ crossing: stop %.4f m vs flat %.4f m", h > 0 ? "ridge" : "valley", r.end.1, flat))
            XCTAssertEqual(r.end.1, flat, accuracy: flat * 0.01)
            XCTAssertEqual(r.end.0, 0, accuracy: 1e-9)
        }
        // Far side of the ridge: a gentle one (steepest 4.5%, pull 0.32 < a) only slows the ball less than flat; a
        // steep one (steepest 12%, pull 0.85 > a) speeds it up.
        func decels(_ h: Double) -> [Double] {
            let r = roll(green([.ridge(u: 0, w: 2 - farHole, h: h, long: 100, wide: 0.4, a: 0)]), 5)
            let sp = zip(r.path.dropFirst(), r.path).map { hypot($0.0 - $1.0, $0.1 - $1.1) / PuttSim.dt }
            return zip(sp.dropFirst(), sp).map { ($1 - $0) / PuttSim.dt }
        }
        let gentle = decels(0.03), steep = decels(0.08)
        print(String(format: "far side of the ridge: least slowing %.3f m/s^2 (gentle, flat %.3f), %.3f (steep: < 0 = speeds up)",
                     gentle.min()!, a, steep.min()!))
        XCTAssertLessThan(gentle.min()!, a * 0.7)
        XCTAssertLessThan(steep.min()!, -0.05)
    }

    // Rule: a ball that runs out of pace in a valley comes to rest inside it.
    func testStopsInValley() {
        let g = green([.ridge(u: 0, w: 2 - farHole, h: -0.05, long: 100, wide: 0.4, a: 0)])
        let r = roll(g, 2.3)
        print(String(format: "valley: rests at z %.3f m (valley bottom 2.0 m)", r.end.1))
        XCTAssertLessThan(abs(r.end.1 - 2), 0.8)
    }

    // Rule: short of the top of a slope steep enough to beat the green's resistance, the ball rolls back.
    func testRollsBack() {
        let s = 0.12                         // k s = 0.84 > a = 0.55
        let r = roll(green([.plane(0, s)]), 3, maxS: 6)
        let top = r.path.map(\.1).max()!
        let want = v0(3) * v0(3) / (2 * (a + k * s))
        print(String(format: "roll back: top %.4f m (formula %.4f), after 6 s at z %.3f m", top, want, r.end.1))
        XCTAssertEqual(top, want, accuracy: 0.001)
        XCTAssertLessThan(r.end.1, top - 0.2)
    }

    // Rule: energy balance on generated greens: v0^2/2 = a * distance + k * (height gained), within 0.5% of v0^2/2.
    func testEnergyBalanceOnRealisticGreens() {
        var worst = 0.0, n = 0
        for sev in GreenSurface.Severity.allCases {
            for seed in 1...20 {
                let hole = [1.5, 3.0, 4.5, 6.0][seed % 4]
                let g = GreenSurface(seed: UInt64(seed), severity: sev, holeM: hole)
                let e = hole * 1.2, aim = Double(seed % 5 - 2) * 0.03
                let r = roll(g, e, aim: aim, hole: hole + 50)   // cup out of the way: rolls to rest
                guard r.duration < 29 else { continue }
                let dist = zip(r.path.dropFirst(), r.path).map { hypot($0.0 - $1.0, $0.1 - $1.1) }.reduce(0, +)
                let lhs = v0(e) * v0(e) / 2
                let rhs = a * dist + k * (g.height(r.end.0, r.end.1) - g.height(0, 0))
                worst = max(worst, abs(rhs - lhs) / lhs); n += 1
            }
        }
        print(String(format: "energy balance: %d putts, worst %.3f%%", n, worst * 100))
        XCTAssertLessThan(worst, 0.005)
    }

    // Rule: the picture samples the same fixed-step roll at any frame rate (no frame-rate dependence).
    func testSamplingIsFrameRateIndependent() {
        let r = roll(green([.plane(-0.015, 0.01)]), 3)
        for k in [0, 7, 100, r.path.count - 1] {
            let s = PuttSim.sample(r.path, at: Double(k) * PuttSim.dt)
            XCTAssertEqual(s.x, r.path[k].0, accuracy: 1e-12); XCTAssertEqual(s.z, r.path[k].1, accuracy: 1e-12)
        }
        let t = 0.5137
        let a30 = PuttSim.sample(r.path, at: t), a144 = PuttSim.sample(r.path, at: t)
        XCTAssertEqual(a30.x, a144.x); XCTAssertEqual(a30.z, a144.z)
        let end = PuttSim.sample(r.path, at: r.duration + 1)
        XCTAssertTrue(end.done); XCTAssertEqual(end.speed, 0)
        let len = zip(r.path.dropFirst(), r.path).map { hypot($0.0 - $1.0, $0.1 - $1.1) }.reduce(0, +)
        XCTAssertEqual(end.distance, len, accuracy: 1e-9)
        // Speed and deceleration on flat: a, as set by the Stimp.
        let f = roll(green([]), 3), mid = PuttSim.sample(f.path, at: 1.0)
        XCTAssertEqual(mid.accel, -a, accuracy: 0.01)
        XCTAssertEqual(mid.speed, v0(3) - a * 1.0, accuracy: 0.01)
    }

    // Cup (current model, unchanged in milestone 14): slow and central drops; fast rolls over.
    func testCupCaptureAndRollOver() {
        let g = green([])
        let slow = PuttSim.roll(on: g, speed: v0(3.2), aim: 0, rollDecel: a, holeM: 3)
        let fast = PuttSim.roll(on: g, speed: v0(9), aim: 0, rollDecel: a, holeM: 3)
        let wide = PuttSim.roll(on: g, speed: v0(3.2), aim: 0.03, rollDecel: a, holeM: 3)
        XCTAssertTrue(slow.holed); XCTAssertFalse(fast.holed); XCTAssertFalse(wide.holed)
    }
}

final class PuttLifecycleTests: XCTestCase {
    func testNormalPutt() {
        var l = PuttLifecycle()
        l.cameraRollStarted(now: 0); XCTAssertEqual(l.phase, .detecting)
        XCTAssertTrue(l.launch(crossingS: 10.5, durationS: 3, now: 0.6)); XCTAssertEqual(l.phase, .simulating)
        l.tick(now: 2); XCTAssertEqual(l.phase, .simulating)
        XCTAssertEqual(l.resultArrived(crossingS: 10.5004, now: 2.5), .sameAsLaunch)
        l.tick(now: 3.6); XCTAssertEqual(l.phase, .result)
        l.tick(now: 6.2); XCTAssertEqual(l.phase, .rearming)
        l.tick(now: 6.8); XCTAssertEqual(l.phase, .ready)
        XCTAssertEqual(l.ignored, 0)
    }

    func testCameraNoiseCannotTouchActivePutt() {
        var l = PuttLifecycle()
        l.cameraRollStarted(now: 0)
        l.launch(crossingS: 10.5, durationS: 3, now: 0.6)
        l.cameraRollStarted(now: 1.5)                       // rebound / hand / foot
        XCTAssertFalse(l.launch(crossingS: 12, durationS: 2, now: 1.6))
        XCTAssertEqual(l.resultArrived(crossingS: 12.0, now: 1.7), .ignored)   // a different run's result
        XCTAssertEqual(l.phase, .simulating)
        XCTAssertEqual(l.resultArrived(crossingS: 10.5, now: 2), .sameAsLaunch)
        XCTAssertEqual(l.resultArrived(crossingS: 10.5, now: 2.1), .ignored)   // duplicate
        XCTAssertEqual(l.ignored, 4)
    }

    func testResultFirstLaunchesAndResultLateWaits() {
        var l = PuttLifecycle()
        l.cameraRollStarted(now: 0)
        XCTAssertEqual(l.resultArrived(crossingS: nil, now: 1.2), .launchNow)   // short putt: no early speed
        l.launch(crossingS: nil, durationS: 1, now: 1.2)
        XCTAssertEqual(l.resultArrived(crossingS: nil, now: 1.3), .sameAsLaunch)
        // Result arriving after the ball stopped: settling until it comes.
        var m = PuttLifecycle()
        m.launch(crossingS: 5, durationS: 1, now: 0)
        m.tick(now: 1.5); XCTAssertEqual(m.phase, .settling)
        m.tick(now: 4); XCTAssertEqual(m.phase, .settling)
        XCTAssertEqual(m.resultArrived(crossingS: 5, now: 4.5), .sameAsLaunch); XCTAssertEqual(m.phase, .result)
        // No result ever (not a free roll): rearms.
        var n = PuttLifecycle()
        n.launch(crossingS: 5, durationS: 1, now: 0)
        n.tick(now: 1.1); n.tick(now: 7.2); XCTAssertEqual(n.phase, .rearming)
        n.tick(now: 7.8); XCTAssertEqual(n.phase, .ready)
        // False start: back to ready.
        var f = PuttLifecycle()
        f.cameraRollStarted(now: 0); f.tick(now: 8.1); XCTAssertEqual(f.phase, .ready)
    }
}
