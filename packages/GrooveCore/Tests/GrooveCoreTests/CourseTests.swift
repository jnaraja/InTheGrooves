import XCTest
@testable import GrooveCore

/// Course mode milestone C1 (2026-12-28): hole data, green placement from any ball position, rules, turns, undo, saving.
final class CourseTests: XCTestCase {
    let ft = RollEstimate.metersPerFoot

    // A flat green 10 x 16 m, start 5 m in front of the middle, cup 3 m behind it (8 m putt).
    func flatHole(id: String = "flat", par: Int = 3) -> CourseHole {
        CourseHole(id: id, name: id, par: par, stimpFt: 11, start: CoursePoint(u: 0, w: -5), cup: CoursePoint(u: 0, w: 3),
                   green: CourseGreen(halfU: 5, halfW: 8, shapes: []))
    }
    func course(_ n: Int) -> Course { Course(id: "t", name: "Test", holes: (0..<n).map { flatHole(id: "h\($0)") }) }
    func players(_ n: Int) -> [CoursePlayer] { (0..<n).map { CoursePlayer(name: "P\($0)", color: BallColor.allCases[$0]) } }
    /// A miss that stops on the green, `d` m short of the cup.
    func miss(_ h: CourseHole, short d: Double = 1) -> PuttOutcome {
        let p = CoursePoint(u: h.cup.u, w: h.cup.w - d)
        return PuttOutcome(end: p, holed: false, lastOnGreen: p)
    }
    let holed = PuttOutcome(end: CoursePoint(u: 0, w: 3), holed: true)

    // MARK: green placement

    func testPlacementPutsBallAtOriginAndCupStraightAhead() throws {
        let h = try Course.bundled("practice").holes[0]
        for ball in [h.start, CoursePoint(u: -2, w: 3), CoursePoint(u: 2.5, w: -1)] {
            let s = h.surface(from: ball)
            let d = ball.distance(to: h.cup)
            XCTAssertEqual(s.holeM, d, accuracy: 1e-9)
            let o = s.greenPoint(0, 0), c = s.puttPoint(h.cup.u, h.cup.w)
            XCTAssertEqual(o.u, ball.u, accuracy: 1e-9); XCTAssertEqual(o.w, ball.w, accuracy: 1e-9)
            XCTAssertEqual(c.x, 0, accuracy: 1e-9); XCTAssertEqual(c.z, d, accuracy: 1e-9)
            XCTAssertEqual(s.height(0, 0), h.green.height(ball), accuracy: 1e-12)
            XCTAssertEqual(h.elevationM(from: ball), s.height(0, d) - s.height(0, 0), accuracy: 1e-9)
        }
    }

    func testEveryPlacementSeesTheSameGround() throws {
        let h = try Course.bundled("practice").holes[0]
        let a = h.surface(from: h.start), b = h.surface(from: CoursePoint(u: 2, w: 0.5))
        for p in [CoursePoint(u: 0, w: 0), CoursePoint(u: 1.3, w: -2.2), CoursePoint(u: -3, w: 4)] {
            let pa = a.puttPoint(p.u, p.w), pb = b.puttPoint(p.u, p.w)
            XCTAssertEqual(a.height(pa.x, pa.z), b.height(pb.x, pb.z), accuracy: 1e-12)
            XCTAssertEqual(a.slopePercent(pa.x, pa.z), b.slopePercent(pb.x, pb.z), accuracy: 1e-9)
            XCTAssertEqual(a.onGreen(pa.x, pa.z), h.green.onGreen(p))
        }
        XCTAssertNotEqual(a, b, "a new ball position is a new placement (the 3D view must rebuild)")
    }

    func testGradientMatchesHeights() throws {
        let h = try Course.bundled("practice").holes[0]
        let s = h.surface(from: CoursePoint(u: 1.5, w: -2))
        let e = 1e-5
        for (x, z) in [(0.0, 0.0), (0.4, 2.1), (-1.0, 3.3)] {
            let g = s.gradient(x, z)
            XCTAssertEqual(g.0, (s.height(x + e, z) - s.height(x - e, z)) / (2 * e), accuracy: 1e-6)
            XCTAssertEqual(g.1, (s.height(x, z + e) - s.height(x, z - e)) / (2 * e), accuracy: 1e-6)
        }
    }

    func testGeneratedGreensKeepTheirSizeAndEquality() {
        let a = GreenSurface(seed: 7, severity: .medium, holeM: 3), b = GreenSurface(seed: 7, severity: .medium, holeM: 3)
        XCTAssertEqual(a, b)
        XCTAssertEqual(a.halfU, GreenSurface.greenHalfU); XCTAssertEqual(a.halfW, GreenSurface.greenHalfW)
        XCTAssertNotEqual(a, GreenSurface(seed: 8, severity: .medium, holeM: 3))
    }

    // MARK: physics from a course placement (PuttSim unchanged)

    func testStraightPuttOnFlatCourseGreenDrops() {
        let h = flatHole(), s = h.surface(from: h.start), a = h.rollDecel
        let sim = PuttSim.roll(on: s, speed: (2 * a * (s.holeM + 0.3)).squareRoot(), aim: 0, rollDecel: a, holeM: s.holeM)
        XCTAssertTrue(sim.holed)
        let o = h.outcome(of: sim, from: h.start)
        XCTAssertTrue(o.holed); XCTAssertEqual(o.end, h.cup)
    }

    func testMissEndsWhereTheRollStops() {
        let h = flatHole(), ball = CoursePoint(u: 1, w: -4), s = h.surface(from: ball), a = h.rollDecel
        let L = 3.0, aim = 0.2
        let sim = PuttSim.roll(on: s, speed: (2 * a * L).squareRoot(), aim: aim, rollDecel: a, holeM: s.holeM)
        XCTAssertFalse(sim.holed)
        let o = h.outcome(of: sim, from: ball)
        XCTAssertEqual(ball.distance(to: o.end), L, accuracy: 0.01)
        // The end, back in the putt frame, is L along the aim.
        let p = s.puttPoint(o.end.u, o.end.w)
        XCTAssertEqual(p.x, L * sin(aim), accuracy: 0.01); XCTAssertEqual(p.z, L * cos(aim), accuracy: 0.01)
        XCTAssertEqual(o.lastOnGreen, o.end)
    }

    /// The app keeps only the rolled path (putt frame); its outcome must match the green: the last on-green point
    /// for the drop, the cup when holed (milestone C2).
    func testOutcomeFromAKeptPath() {
        let h = flatHole(), ball = h.start
        let path = stride(from: 0.0, through: 15.0, by: 0.5).map { (0.0, $0) }     // straight at the cup, 15 m: off the back
        let o = h.outcome(path: path, holed: false, cupEvents: [], from: ball)
        XCTAssertFalse(h.green.onGreen(o.end))
        XCTAssertEqual(o.end.w, 10, accuracy: 1e-9)                                 // start w -5 plus 15 m
        let last = try! XCTUnwrap(o.lastOnGreen)
        XCTAssertTrue(h.green.onGreen(last)); XCTAssertEqual(last.w, 8, accuracy: 0.5)
        let made = h.outcome(path: [(0, 0), (0, 8)], holed: true, cupEvents: ["drop"], from: ball)
        XCTAssertEqual(made.end, h.cup); XCTAssertEqual(made.cupEvents, ["drop"])
    }

    // MARK: course files

    func testShapesRoundTripThroughJSON() throws {
        let shapes: [GreenSurface.Shape] = [.plane(0.012, -0.02), .tier(nu: sin(0.3), nw: cos(0.3), c: 1.5, h: 0.12, k: 0.9),
                                            .ridge(u: 1, w: -2, h: -0.06, long: 4, wide: 1.2, a: 0.7)]
        let back = try JSONDecoder().decode([GreenSurface.Shape].self, from: JSONEncoder().encode(shapes))
        for (x, y) in zip(shapes, back) {
            for (u, w) in [(0.0, 0.0), (1.2, -0.7), (-2.0, 3.1)] {
                XCTAssertEqual(GreenSurface.localHeight([x], u, w), GreenSurface.localHeight([y], u, w), accuracy: 1e-12)
            }
        }
        let json = #"{"type": "plane", "acrossPct": 2, "backPct": -1}"#
        XCTAssertEqual(try JSONDecoder().decode(GreenSurface.Shape.self, from: Data(json.utf8)), .plane(0.02, -0.01))
        XCTAssertThrowsError(try JSONDecoder().decode(GreenSurface.Shape.self, from: Data(#"{"type": "volcano"}"#.utf8)))
    }

    /// Every hole in every shipped course: start and cup on the green, a fair cup area, a putt length that suits par
    /// 3, and at least one simulated putt from the start that drops.
    func testShippedHolesArePlayable() throws {
        for name in ["practice", "set1", "groove9"] {
            let c = try Course.bundled(name)
            XCTAssertFalse(c.holes.isEmpty)
            for h in c.holes {
                XCTAssertEqual(h.par, 3, h.name)
                XCTAssertTrue(h.green.onGreen(h.start), "\(h.name): start off the green")
                XCTAssertTrue(h.green.onGreen(h.cup), "\(h.name): cup off the green")
                XCTAssertLessThanOrEqual(h.green.steepestNear(h.cup), 0.03, "\(h.name): cup area too steep")
                XCTAssertGreaterThanOrEqual(h.lengthM / ft, 12, h.name); XCTAssertLessThanOrEqual(h.lengthM / ft, 35, h.name)
                XCTAssertTrue(holeable(h), "\(h.name): no simulated putt from the start drops")
            }
        }
    }

    // MARK: sets and modes (2026-12-29 plan)

    /// Set 1 is the warm-up. Rule set before the holes were designed: 5 par-3 holes on Stimp 11, 12-20 ft, the cup
    /// area at most 1.5 % steep, nowhere steeper than 2 % along the straight line from the start to the cup.
    func testSet1IsAWarmUp() throws {
        let c = try Course.bundled("set1")
        XCTAssertEqual(c.holes.count, 5)
        XCTAssertEqual(c.par, 15)
        XCTAssertEqual(Set(c.holes.map(\.id)).count, 5)
        for h in c.holes {
            XCTAssertEqual(h.stimpFt, 11, h.name)
            XCTAssertGreaterThanOrEqual(h.lengthM / ft, 12, h.name); XCTAssertLessThanOrEqual(h.lengthM / ft, 20, h.name)
            XCTAssertLessThanOrEqual(h.green.steepestNear(h.cup), 0.015, "\(h.name): cup area")
            var worst = 0.0
            for i in 0...40 {
                let t = Double(i) / 40
                let p = CoursePoint(u: h.start.u + (h.cup.u - h.start.u) * t, w: h.start.w + (h.cup.w - h.start.w) * t)
                worst = max(worst, h.green.steepestNear(p))
            }
            XCTAssertLessThanOrEqual(worst, 0.02, "\(h.name): line")
        }
    }

    /// Groove 9 is its own round. Rules set before the holes were designed (2026-12-30): 9 par-3 holes (par 27) on
    /// Stimp 11, 12-30 ft, getting longer on the whole (the back four average longer than the front four); the cup
    /// area at most 2 % steep; at least two holes with a tier and three with a ridge or hollow; breaks both ways
    /// (at least two holes break each way across the start-to-cup line); and every hole holeable (checked above).
    func testGroove9IsAFullRound() throws {
        let c = try CourseMode.groove9.course()
        XCTAssertEqual(c.holes.count, 9)
        XCTAssertEqual(c.par, 27)
        XCTAssertEqual(Set(c.holes.map(\.id)).count, 9)
        XCTAssertEqual(c.sections, [CourseSection(name: "Groove 9", holeCount: 9)])
        let ft = (c.holes.map(\.lengthM)).map { $0 / self.ft }
        for (h, l) in zip(c.holes, ft) {
            XCTAssertEqual(h.stimpFt, 11, h.name)
            XCTAssertGreaterThanOrEqual(l, 12, h.name); XCTAssertLessThanOrEqual(l, 30, h.name)
            XCTAssertLessThanOrEqual(h.green.steepestNear(h.cup), 0.02, "\(h.name): cup area")
        }
        XCTAssertGreaterThan(ft.suffix(4).reduce(0, +) / 4, ft.prefix(4).reduce(0, +) / 4, "longer toward the end")
        let tiers = c.holes.filter { $0.green.shapes.contains { if case .tier = $0 { return true } else { return false } } }
        let ridges = c.holes.filter { $0.green.shapes.contains { if case .ridge = $0 { return true } else { return false } } }
        XCTAssertGreaterThanOrEqual(tiers.count, 2); XCTAssertGreaterThanOrEqual(ridges.count, 3)
        // Break: the slope across the line halfway from start to cup, sign = which way the ball falls.
        var left = 0, right = 0
        for h in c.holes {
            let mid = CoursePoint(u: (h.start.u + h.cup.u) / 2, w: (h.start.w + h.cup.w) / 2)
            let s = h.surface(from: h.start), p = s.puttPoint(mid.u, mid.w)
            let e = 0.05, across = s.height(p.x + e, p.z) - s.height(p.x - e, p.z)
            if across > 0.0005 { left += 1 } else if across < -0.0005 { right += 1 }
        }
        XCTAssertGreaterThanOrEqual(left, 2, "holes breaking left"); XCTAssertGreaterThanOrEqual(right, 2, "holes breaking right")
    }

    /// Sets are stored once: Quick Set plays one, The 45 joins them in order with one section each; par is added up.
    func testModesShareTheSets() throws {
        let q = try CourseMode.quickSet(1).course()
        XCTAssertEqual(q.holes, try Course.bundled("set1").holes)
        XCTAssertEqual(q.sections, [CourseSection(name: "Set 1", holeCount: 5)])
        XCTAssertEqual(q.par, 15)
        XCTAssertNoThrow(try CourseMode.practice.course())
        // Not shipped yet: Sets 2 and 3 (and so The 45). Groove 9 shipped 2026-12-30.
        XCTAssertFalse(CourseMode.quickSet(2).isAvailable)
        XCTAssertFalse(CourseMode.the45.isAvailable)
        XCTAssertTrue(CourseMode.groove9.isAvailable)
        // Joining: holes in order, sections and par per section.
        let a = course(2), b = course(3)
        let j = Course.joined(id: "j", name: "J", [a, b])
        XCTAssertEqual(j.holes.count, 5); XCTAssertEqual(j.par, 15)
        XCTAssertEqual(j.holes(inSection: 1), 2..<5)
        XCTAssertEqual(j.section(ofHole: 1), 0); XCTAssertEqual(j.section(ofHole: 2), 1)
        XCTAssertEqual(j.par(ofSection: 0), 6)
        // A course file without sections is one section; sections survive saving.
        XCTAssertEqual(try Course.decode(JSONEncoder().encode(j)), j)
    }

    /// Set scorecards: the round knows when a set ends and adds up each set.
    func testSetTotals() throws {
        var r = try CourseRound(course: Course.joined(id: "j", name: "J", [course(2), course(2)]), players: players(1))
        func hole(_ putts: Int) {
            r.ready()
            for _ in 1..<putts { r.putt(miss(r.hole)); if case .nextUp = r.step { r.ready() } }
            r.putt(holed)
        }
        hole(2); XCTAssertFalse(r.endsSection); r.nextHole()
        hole(3); XCTAssertTrue(r.endsSection)
        XCTAssertEqual(r.sectionTotal(player: 0, section: 0).strokes, 5)
        XCTAssertEqual(r.sectionTotal(player: 0, section: 0).toPar, -1)
        r.nextHole(); hole(4); r.nextHole(); hole(3)
        XCTAssertTrue(r.endsSection)
        XCTAssertEqual(r.sectionTotal(player: 0, section: 1).toPar, 1)
        XCTAssertEqual(r.total(player: 0), 12); XCTAssertEqual(r.toPar(player: 0), 0)
        r.nextHole(); XCTAssertEqual(r.step, .finished)
    }

    func holeable(_ h: CourseHole) -> Bool {
        let s = h.surface(from: h.start), a = h.rollDecel
        for aimDeg in stride(from: -30.0, through: 30, by: 0.5) {
            for v in stride(from: 0.8, through: 4.0, by: 0.05) {
                if PuttSim.roll(on: s, speed: v, aim: aimDeg * .pi / 180, rollDecel: a, holeM: s.holeM).holed { return true }
            }
        }
        return false
    }

    // MARK: rules

    func testSetupNeedsOneToFourPlayers() {
        XCTAssertThrowsError(try CourseRound(course: course(1), players: []))
        XCTAssertThrowsError(try CourseRound(course: course(1), players: players(5)))
        XCTAssertNoThrow(try CourseRound(course: course(1), players: players(4)))
    }

    func testNoPuttBeforeReady() throws {
        var r = try CourseRound(course: course(1), players: players(1))
        XCTAssertEqual(r.step, .nextUp(player: 0))
        XCTAssertFalse(r.acceptsPutt)
        XCTAssertNil(r.putt(holed))
        XCTAssertEqual(r.current(0).strokes, 0)
        XCTAssertTrue(r.ready())
        XCTAssertTrue(r.acceptsPutt)
        XCTAssertFalse(r.ready(), "already putting")
    }

    func testSinglePlayerTwoPuttThenFinish() throws {
        var r = try CourseRound(course: course(1), players: players(1))
        r.ready()
        XCTAssertEqual(r.putt(miss(r.hole, short: 0.8)), .inPlay(collar: false))
        XCTAssertEqual(r.current(0).ball, CoursePoint(u: 0, w: 2.2), "next putt from where it stopped")
        XCTAssertEqual(r.putt(holed), .holed)
        XCTAssertEqual(r.score(player: 0, hole: 0), 2)
        XCTAssertEqual(r.step, .holeComplete)
        XCTAssertNil(r.putt(holed), "no putts on the scorecard")
        XCTAssertTrue(r.nextHole())
        XCTAssertEqual(r.step, .finished)
        XCTAssertEqual(r.total(player: 0), 2); XCTAssertEqual(r.toPar(player: 0), -1)
    }

    func testMaximumIsDoublePar() throws {
        var r = try CourseRound(course: course(1), players: players(1))
        r.ready()
        for i in 1...5 { XCTAssertEqual(r.putt(miss(r.hole, short: 2)), .inPlay(collar: false), "putt \(i)") }
        XCTAssertEqual(r.putt(miss(r.hole, short: 2)), .pickedUp)
        XCTAssertTrue(r.current(0).pickedUp)
        XCTAssertEqual(r.score(player: 0, hole: 0), 6)
        XCTAssertEqual(r.step, .holeComplete)
    }

    func testGimmeOffAndOn() throws {
        var off = try CourseRound(course: course(1), players: players(1))
        off.ready()
        XCTAssertEqual(off.putt(miss(off.hole, short: 0.2)), .inPlay(collar: false))
        var on = try CourseRound(course: course(1), players: players(1), rules: CourseRules(gimmeFt: 1))
        on.ready()
        XCTAssertEqual(on.putt(miss(on.hole, short: 0.2)), .gimme, "0.2 m is within 1 ft")
        XCTAssertEqual(on.score(player: 0, hole: 0), 2, "the gimme counts one stroke")
        var far = try CourseRound(course: course(1), players: players(1), rules: CourseRules(gimmeFt: 1))
        far.ready()
        XCTAssertEqual(far.putt(miss(far.hole, short: 0.5)), .inPlay(collar: false), "0.5 m is beyond 1 ft")
    }

    func testCollarPlaysAsItLies() throws {
        var r = try CourseRound(course: course(1), players: players(1))
        r.ready()
        let edge = CoursePoint(u: 0, w: 8), out = CoursePoint(u: 0, w: 8.2)     // 0.2 m past the back edge
        XCTAssertEqual(r.putt(PuttOutcome(end: out, holed: false, lastOnGreen: edge)), .inPlay(collar: true))
        XCTAssertEqual(r.current(0).ball, out); XCTAssertEqual(r.current(0).penalties, 0)
    }

    func testOffGreenPenaltyAndDrop() throws {
        var r = try CourseRound(course: course(1), players: players(1))
        r.ready()
        let edge = CoursePoint(u: 0, w: 7.98), out = CoursePoint(u: 0, w: 10)
        XCTAssertEqual(r.putt(PuttOutcome(end: out, holed: false, lastOnGreen: edge)), .offGreen(penalty: 1))
        let p = r.current(0)
        XCTAssertEqual(p.penalties, 1); XCTAssertEqual(p.strokes, 1)
        XCTAssertTrue(r.hole.green.onGreen(p.ball))
        XCTAssertEqual(p.ball.w, 7.98 - 0.3048, accuracy: 1e-6, "1 ft inside where it left the green")
        r.putt(holed)
        XCTAssertEqual(r.score(player: 0, hole: 0), 3, "two putts + one penalty")
    }

    /// Turn rule (2026-12-29): everyone from the tee in order, then the farthest ball; the same player keeps putting
    /// without Ready while still the farthest; each hole after the first starts with the lowest score.
    func testTeeFirstThenFarthest() throws {
        var r = try CourseRound(course: course(2), players: players(3))
        XCTAssertEqual(r.order, [0, 1, 2])
        r.ready(); r.putt(miss(r.hole, short: 1))                            // P0 1 m away
        XCTAssertEqual(r.step, .nextUp(player: 1), "P1 still on the tee")
        XCTAssertNil(r.putt(holed), "P1 has not tapped Ready")
        r.ready(); r.putt(miss(r.hole, short: 3))                            // P1 3 m
        XCTAssertEqual(r.step, .nextUp(player: 2))
        r.ready(); r.putt(miss(r.hole, short: 2))                            // P2 2 m
        XCTAssertEqual(r.step, .nextUp(player: 1), "P1 farthest")
        r.ready(); r.putt(miss(r.hole, short: 2.5))                          // P1 2.5 m: still the farthest
        XCTAssertEqual(r.step, .putting(player: 1), "still the farthest: keeps putting, no Ready")
        r.putt(miss(r.hole, short: 0.5))                                     // P1 0.5 m
        XCTAssertEqual(r.step, .nextUp(player: 2))
        r.ready(); r.putt(holed)                                             // P2: 2
        XCTAssertEqual(r.step, .nextUp(player: 0), "P0 (1 m) farther than P1 (0.5 m)")
        r.ready(); r.putt(holed)                                             // P0: 2
        XCTAssertEqual(r.step, .nextUp(player: 1))
        r.ready(); r.putt(holed)                                             // P1: 4
        XCTAssertEqual(r.step, .holeComplete)
        r.nextHole()
        XCTAssertEqual(r.order, [0, 2, 1], "lowest first; P0 and P2 tied keep their order")
        XCTAssertEqual(r.step, .nextUp(player: 0))
        XCTAssertEqual(r.current(1).ball, r.hole.start, "each hole starts at the tee")
    }

    /// Equal distances: the earlier player in the order putts first.
    func testFarthestTieKeepsOrder() throws {
        var r = try CourseRound(course: course(1), players: players(2))
        r.ready(); r.putt(miss(r.hole, short: 1))
        r.ready(); r.putt(miss(r.hole, short: 1))
        XCTAssertEqual(r.step, .nextUp(player: 0))
    }

    /// Plays the current hole to the end with these scores (ready whenever asked; misses short by more for higher
    /// scores, so the order changes as it would on a green).
    func playHole(_ r: inout CourseRound, scores: [Int]) {
        var n = 0
        while r.step != .holeComplete && n < 100 {
            n += 1
            if case .nextUp = r.step { r.ready() }
            guard let p = r.currentPlayer else { break }
            let c = r.current(p)
            if c.strokes + 1 >= scores[p] { r.putt(holed) } else { r.putt(miss(r.hole, short: 0.3 * Double(scores[p] - c.strokes))) }
        }
    }

    func testNextOrderTies() {
        XCTAssertEqual(CourseRound.nextOrder(previous: [2, 0, 1, 3], scores: [0: 3, 1: 3, 2: 3, 3: 2]), [3, 2, 0, 1])
        XCTAssertEqual(CourseRound.nextOrder(previous: [1, 0], scores: [0: 2, 1: 2]), [1, 0])
    }

    func testUndo() throws {
        var r = try CourseRound(course: course(2), players: players(2))
        XCTAssertFalse(r.undo())
        r.ready()
        r.putt(PuttOutcome(end: CoursePoint(u: 0, w: 10), holed: false, lastOnGreen: CoursePoint(u: 0, w: 7.98)))
        XCTAssertEqual(r.current(0).penalties, 1)
        XCTAssertTrue(r.undo(), "false camera reading: take it back")
        XCTAssertEqual(r.current(0), HolePlay(ball: r.hole.start)); XCTAssertEqual(r.step, .putting(player: 0))
        r.putt(holed)
        XCTAssertEqual(r.step, .nextUp(player: 1))
        XCTAssertTrue(r.undo(), "undo before the next player is ready reopens the turn")
        XCTAssertEqual(r.step, .putting(player: 0)); XCTAssertFalse(r.current(0).holed)
        r.putt(holed); r.ready()
        XCTAssertFalse(r.undo(), "the next player tapped Ready")
        r.putt(holed)
        XCTAssertEqual(r.step, .holeComplete)
        XCTAssertTrue(r.undo(), "a finished hole reopens until Next hole")
        XCTAssertEqual(r.step, .putting(player: 1))
        r.putt(holed); r.nextHole()
        XCTAssertFalse(r.undo())
    }

    func testStandingsShareTies() throws {
        var r = try CourseRound(course: course(1), players: players(3))
        playHole(&r, scores: [2, 4, 2])
        let s = r.standings
        XCTAssertEqual(s.map(\.player), [0, 2, 1])
        XCTAssertEqual(s.map(\.place), [1, 1, 3])
        XCTAssertEqual(s.map(\.tied), [true, true, false])
        XCTAssertEqual(s.map(\.toPar), [-1, -1, 1])
    }

    func testTotalsCountOnlyHolesEveryoneFinished() throws {
        var r = try CourseRound(course: course(2), players: players(2))
        r.ready(); r.putt(holed)
        XCTAssertEqual(r.completedHoles, 0)
        XCTAssertEqual(r.total(player: 0), 0, "hole 1 not finished by everyone yet")
        r.ready(); r.putt(miss(r.hole)); r.putt(holed)
        XCTAssertEqual(r.completedHoles, 1)
        XCTAssertEqual(r.total(player: 0), 1); XCTAssertEqual(r.total(player: 1), 2)
    }

    func testSaveAndResumeMidRound() throws {
        var r = try CourseRound(course: course(2), players: players(2), rules: CourseRules(gimmeFt: 2))
        r.ready(); r.putt(miss(r.hole, short: 2))
        let back = try CourseRound.decode(r.encoded())
        XCTAssertEqual(back, r)
        var b = back
        XCTAssertTrue(b.undo(), "the undo history survives the app closing")
        XCTAssertEqual(b.current(0).strokes, 0)
        var c = back
        XCTAssertEqual(c.step, .nextUp(player: 1), "P1 still on the tee")
        c.ready()
        XCTAssertEqual(c.putt(holed), .holed)
        XCTAssertEqual(c.step, .nextUp(player: 0))
    }
}
