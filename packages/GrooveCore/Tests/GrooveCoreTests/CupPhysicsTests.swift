import XCTest
@testable import GrooveCore

/// Milestone 15 cup model. Rules set before running (2026-12-27):
/// (1) reproduces the source paper (Hogan & Antali 2025): lip-out boundary at offset 0.94 R within 2% of 0.316 m/s;
///     separation speed at 0.639 R and 0.748 R within 2% of 0.594 / 0.689 m/s; lip-out example (0.93 R, 0.46 m/s)
///     sweep within 5% of 1.058 rad.
/// (2) dead centre: drops at 1.62 m/s, rolls over at 1.63 m/s (Holmes 1.626).
/// (3) in PuttSim on a flat green: straight putts arriving at 0.3 / 1.0 / 1.6 m/s drop; 1.7 m/s rolls over and
///     stops past the hole; a lip-out keeps its speed (1%) and its line's offset from the hole (2 mm), and turns
///     by (sweep - straight sweep) (0.02 rad).
final class CupPhysicsTests: XCTestCase {
    let R = CupPhysics.holeR

    func testReproducesPaper() {
        var lo = 0.1, hi = 1.0
        for _ in 0..<50 {
            let m = (lo + hi) / 2
            if case .lipOut = CupPhysics.outcome(speed: m, offset: 0.94 * R) { hi = m } else { lo = m }
        }
        let s1 = CupPhysics.separationSpeed(offset: 0.639 * R), s2 = CupPhysics.separationSpeed(offset: 0.748 * R)
        guard case .lipOut(let sweep, let rimT) = CupPhysics.outcome(speed: 0.46, offset: 0.93 * R) else {
            return XCTFail("example should lip out")
        }
        print(String(format: "paper: boundary %.4f (0.316); separation %.3f (0.594), %.3f (0.689); sweep %.4f rad (1.058), %.3f s on the rim",
                     lo, s1, s2, sweep, rimT))
        XCTAssertEqual(lo, 0.316, accuracy: 0.316 * 0.02)
        XCTAssertEqual(s1, 0.594, accuracy: 0.594 * 0.02)
        XCTAssertEqual(s2, 0.689, accuracy: 0.689 * 0.02)
        XCTAssertEqual(sweep, 1.058, accuracy: 1.058 * 0.05)
    }

    func testDeadCentreLimit() {
        XCTAssertEqual(CupPhysics.outcome(speed: 1.62, offset: 0), .captured)
        XCTAssertEqual(CupPhysics.outcome(speed: 1.63, offset: 0), .rollOver)
        XCTAssertEqual(CupPhysics.outcome(speed: 0.2, offset: 0), .captured)
        XCTAssertEqual(CupPhysics.outcome(speed: 0.5, offset: R * 1.01), .rollOver)   // misses the hole
        // Print the capture map (for the record; no rule).
        var lines: [String] = []
        for q in stride(from: 0.0, through: 0.95, by: 0.1) {
            var row = String(format: "%.2f R: ", q)
            for v in stride(from: 0.2, through: 1.8, by: 0.2) {
                switch CupPhysics.outcome(speed: v, offset: q * R) {
                case .captured: row += "in  "
                case .rollOver: row += "over"
                case .lipOut: row += "lip "
                }
                row += " "
            }
            lines.append(row)
        }
        print("capture map (columns 0.2...1.8 m/s):\n" + lines.joined(separator: "\n"))
    }

    let a = RollEstimate.deceleration(stimpFt: 10)
    func arrive(_ v: Double, hole: Double) -> Double { (2 * a * (hole - R) + v * v).squareRoot() }   // launch speed

    func testInPuttSim() {
        let hole = 2.0, g = GreenSurface()
        for v in [0.3, 1.0, 1.6] {
            XCTAssertTrue(PuttSim.roll(on: g, speed: arrive(v, hole: hole), aim: 0, rollDecel: a, holeM: hole).holed, "\(v)")
        }
        let over = PuttSim.roll(on: g, speed: arrive(1.7, hole: hole), aim: 0, rollDecel: a, holeM: hole)
        print(String(format: "1.7 m/s at the cup: holed %@, stops at %.2f m (hole 2.0)", over.holed ? "yes" : "no", over.end.1))
        XCTAssertFalse(over.holed); XCTAssertGreaterThan(over.end.1, hole + 0.5)
    }

    func testLipOutInPuttSim() {
        // Aim so the line passes ~0.93 R from the centre, arriving at ~0.46 m/s.
        let hole = 2.0, g = GreenSurface(), aim = asin(0.93 * R / hole)
        let r = PuttSim.roll(on: g, speed: arrive(0.46, hole: hole), aim: aim, rollDecel: a, holeM: hole)
        XCTAssertFalse(r.holed)
        // Entry: first point within R; exit: first point after that back outside.
        let p = r.path
        guard let i = p.firstIndex(where: { hypot($0.0, $0.1 - hole) <= R + 1e-9 }),
              let k = p[(i + 1)...].firstIndex(where: { hypot($0.0, $0.1 - hole) > R * (1 + 1e-7) }) else {
            return XCTFail("no lip-out found")
        }
        let vIn = (hypot(p[i - 1].0 - p[i - 2].0, p[i - 1].1 - p[i - 2].1)) / PuttSim.dt
        let vOut = (hypot(p[k + 1].0 - p[k].0, p[k + 1].1 - p[k].1)) / PuttSim.dt
        let hIn = atan2(p[i - 1].0 - p[i - 2].0, p[i - 1].1 - p[i - 2].1), hOut = atan2(p[k + 1].0 - p[k].0, p[k + 1].1 - p[k].1)
        func offset(_ a: (Double, Double), _ b: (Double, Double)) -> Double {
            let ux = b.0 - a.0, uz = b.1 - a.1, l = hypot(ux, uz)
            return abs(a.0 * uz - (a.1 - hole) * ux) / l
        }
        let offIn = offset(p[i - 2], p[i - 1]), offOut = offset(p[k], p[k + 1])
        guard case .lipOut(let sweep, _) = CupPhysics.outcome(speed: vIn, offset: offIn) else { return XCTFail() }
        let want = sweep - 2 * acos(offIn / R)
        print(String(format: "lip-out: speed in %.3f out %.3f m/s; offset in %.4f out %.4f m; heading turned %.3f rad (model %.3f); stops at (%.3f, %.3f)",
                     vIn, vOut, offIn, offOut, abs(hOut - hIn), want, r.end.0, r.end.1))
        // Speeds are read one step before the rim and one step after it; the green slows the ball between those
        // readings for 1-2 steps outside the rim (a dt each). Corrected after the first run read -1.1%.
        XCTAssertEqual(vOut, vIn - 1.5 * a * PuttSim.dt, accuracy: 0.5 * a * PuttSim.dt + vIn * 0.002)
        XCTAssertEqual(offOut, offIn, accuracy: 0.002)
        XCTAssertEqual(abs(hOut - hIn), abs(want), accuracy: 0.02)
    }
}
