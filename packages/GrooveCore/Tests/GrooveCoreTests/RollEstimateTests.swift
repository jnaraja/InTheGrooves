import XCTest
@testable import GrooveCore

/// Expected values from lab/rollcheck.py (2026-12-26).
final class RollEstimateTests: XCTestCase {
    func testMatchesPython() {
        XCTAssertEqual(RollEstimate.deceleration(stimpFt: 10), 0.5493602362204725, accuracy: 1e-12)
        XCTAssertEqual(RollEstimate.stimpFt(deceleration: 0.4418), 12.434591132197202, accuracy: 1e-9)
        XCTAssertEqual(RollEstimate.distanceFromStartM(speedAtFirstMps: 1.0, stimpFt: 10), 1.214949601361641, accuracy: 1e-12)
        XCTAssertEqual(RollEstimate.distanceFromStartM(speedAtFirstMps: 0.613, deceleration: 0.4418), 0.7300704843820733, accuracy: 1e-12)
    }

    func testEstimateUsesThreeFootSpeedWhenPresent() {
        XCTAssertEqual(RollEstimate.distanceFromStartM(speedAtFirstMps: 1.5, speedAtSecondMps: 1.2, deceleration: 0.4418)!,
                       2.544096695337257, accuracy: 1e-12)
        XCTAssertEqual(RollEstimate.distanceFromStartM(speedAtFirstMps: 0.6, speedAtSecondMps: nil, deceleration: 0.4418)!,
                       0.7122241738343141, accuracy: 1e-12)
        XCTAssertNil(RollEstimate.distanceFromStartM(speedAtFirstMps: nil, speedAtSecondMps: nil, deceleration: 0.4418))
    }

    func testFreeRoll() {
        // phone log 042040Z: a false run (2.1284 m/s, stopped at 612 mm) and a real putt (1.0592 m/s, left the view)
        XCTAssertFalse(RollEstimate.isFreeRoll(speedAtFirstMps: 2.1284, travelM: 0.612))
        XCTAssertTrue(RollEstimate.isFreeRoll(speedAtFirstMps: 1.0592, travelM: 1.421))
        XCTAssertTrue(RollEstimate.isFreeRoll(speedAtFirstMps: 0.8129, travelM: 1.014))  // soft putt, stopped in view
        XCTAssertTrue(RollEstimate.isFreeRoll(speedAtFirstMps: nil, travelM: 0.3))
    }

    func testStimpDefinitionRoundTrip() {
        // A ball at the Stimpmeter's release speed rolls S feet (measured from where it has that speed).
        let a = RollEstimate.deceleration(stimpFt: 11)
        let d = RollEstimate.distanceFromStartM(speedAtFirstMps: RollEstimate.stimpReleaseMps, deceleration: a, firstGateM: 0)
        XCTAssertEqual(d / RollEstimate.metersPerFoot, 11, accuracy: 1e-9)
    }
}
