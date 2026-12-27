import XCTest
@testable import GrooveCore

final class GrooveScoreTests: XCTestCase {
    func testTierBoundaries() {
        XCTAssertEqual(GrooveTier.forMiss(ft: 0.5), .perfectPitch)
        XCTAssertEqual(GrooveTier.forMiss(ft: -0.5), .perfectPitch)
        XCTAssertEqual(GrooveTier.forMiss(ft: 0.51), .inThePocket)
        XCTAssertEqual(GrooveTier.forMiss(ft: -1.0), .inThePocket)
        XCTAssertEqual(GrooveTier.forMiss(ft: 1.5), .onBeat)
        XCTAssertEqual(GrooveTier.forMiss(ft: 2.0), .onBeat)
        XCTAssertEqual(GrooveTier.forMiss(ft: -2.01), .offBeat)
    }

    func testScoreAndStreak() {
        var g = GrooveScore()
        g.add(estimateFt: 6.2, targetFt: 6)   // perfect 3
        g.add(estimateFt: 5.2, targetFt: 6)   // pocket 2
        let r = g.add(estimateFt: 7.5, targetFt: 6)  // on beat 1: streak broken
        XCTAssertEqual(r.tier, .onBeat)
        XCTAssertEqual(r.missFt, 1.5, accuracy: 1e-12)
        g.add(estimateFt: 6.0, targetFt: 6)   // perfect 3
        XCTAssertEqual(g.score, 9)
        XCTAssertEqual(g.putts, 4)
        XCTAssertEqual(g.streak, 1)
        XCTAssertEqual(g.bestStreak, 2)
    }
}
