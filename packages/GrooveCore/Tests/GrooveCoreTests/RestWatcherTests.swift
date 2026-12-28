import XCTest
@testable import GrooveCore

/// Ready ping (2026-12-27): synthetic balls at 60 searched frames a second (240 fps, every 4th frame).
final class RestWatcherTests: XCTestCase {
    private let dt = 1.0 / 60

    /// Feeds `seconds` of frames from `t0`; returns the times it fired.
    private func run(_ w: inout RestWatcher, from t0: Double, seconds: Double, at pos: (Double) -> P2?) -> [Double] {
        var fired: [Double] = []
        var t = t0
        while t < t0 + seconds - 1e-9 {
            if w.add(t: t, p: pos(t)) { fired.append(t) }
            t += dt
        }
        return fired
    }

    func testStillBallFiresOnceAfterHalfASecond() {
        var w = RestWatcher()
        let f = run(&w, from: 0, seconds: 3) { _ in P2(100, 50) }
        XCTAssertEqual(f.count, 1)
        XCTAssertGreaterThanOrEqual(f[0], 0.4); XCTAssertLessThanOrEqual(f[0], 0.6)
        XCTAssertEqual(w.restMm, P2(100, 50))
    }

    func testJitterOfTwoMillimetresStillFires() {
        var w = RestWatcher()
        var g = SystemRandomNumberGenerator()
        let f = run(&w, from: 0, seconds: 2) { _ in P2(100 + Double.random(in: -2...2, using: &g), 50 + Double.random(in: -2...2, using: &g)) }
        XCTAssertEqual(f.count, 1)
    }

    func testCreepingBallNeverFires() {
        var w = RestWatcher()
        let f = run(&w, from: 0, seconds: 5) { t in P2(30 * t, 0) }    // 30 mm/s: a ball that is still slowing
        XCTAssertEqual(f.count, 0)
    }

    func testMovedBallFiresAgainWhenItSettles() {
        var w = RestWatcher()
        var f = run(&w, from: 0, seconds: 1) { _ in P2(0, 0) }
        f += run(&w, from: 1, seconds: 0.2) { t in P2(150 * (t - 1), 0) }   // nudged 30 mm
        f += run(&w, from: 1.2, seconds: 1) { _ in P2(30, 0) }
        XCTAssertEqual(f.count, 2)
        XCTAssertEqual(w.restID, 2)
        XCTAssertEqual(w.restMm, P2(30, 0))
    }

    func testSmallNudgeDoesNotFireAgain() {
        var w = RestWatcher()
        var f = run(&w, from: 0, seconds: 1) { _ in P2(0, 0) }
        f += run(&w, from: 1, seconds: 1) { _ in P2(10, 0) }               // 10 mm: still the same rest
        XCTAssertEqual(f.count, 1)
    }

    func testPickedUpAndPutBackFiresAgain() {
        var w = RestWatcher()
        var f = run(&w, from: 0, seconds: 1) { _ in P2(0, 0) }
        f += run(&w, from: 1, seconds: 0.6) { _ in nil }                   // hand over it / picked up
        f += run(&w, from: 1.6, seconds: 1) { _ in P2(0, 0) }
        XCTAssertEqual(f.count, 2)
    }

    func testShortDropoutKeepsTheRest() {
        var w = RestWatcher()
        var f = run(&w, from: 0, seconds: 1) { _ in P2(0, 0) }
        f += run(&w, from: 1, seconds: 0.2) { _ in nil }                   // a few missed frames
        f += run(&w, from: 1.2, seconds: 1) { _ in P2(0, 0) }
        XCTAssertEqual(f.count, 1)
    }
}
