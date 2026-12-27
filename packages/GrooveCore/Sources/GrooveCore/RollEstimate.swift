import Foundation

/// Roll distance from the speed at the 1 ft gate (Milestone 10, Dance Floor; port of lab/rollcheck.py).
/// After the gate the ball slows at a steady rate `a` (m/s^2): distance from start = gate + v1^2 / (2a).
/// A green's speed as a Stimpmeter reading S (feet): a = vStimp^2 / (2 S 0.3048), vStimp = 1.83 m/s (the published
/// Stimpmeter release speed, not measured). On a real green the result is an estimate (no skid, no slope).
public enum RollEstimate {
    public static let metersPerFoot = 0.3048
    public static let mphPerMps = 2.236936
    public static let stimpReleaseMps = 1.83
    public static let firstGateM = 0.3048

    public static func deceleration(stimpFt: Double) -> Double {
        stimpReleaseMps * stimpReleaseMps / (2 * stimpFt * metersPerFoot)
    }

    public static func stimpFt(deceleration a: Double) -> Double {
        stimpReleaseMps * stimpReleaseMps / (2 * a * metersPerFoot)
    }

    public static func distanceFromStartM(speedAtFirstMps v: Double, deceleration a: Double, firstGateM g: Double = firstGateM) -> Double {
        g + v * v / (2 * a)
    }

    public static func distanceFromStartM(speedAtFirstMps v: Double, stimpFt: Double) -> Double {
        distanceFromStartM(speedAtFirstMps: v, deceleration: deceleration(stimpFt: stimpFt))
    }

    public static let secondGateM = 0.9144

    /// m/s^2 after the 1 ft gate: above this the run stopped too soon for a free-rolling ball (a foot, a hand, a
    /// catch). As rollcheck.MAX_FREE_DECEL (real putts 0.4-0.74, false runs 3.9-7.4; 2026-12-26).
    public static let maxFreeDeceleration = 2.0

    /// False if a run with speed v1 at 1 ft stopped too soon to be a free roll. Runs that leave the view pass.
    public static func isFreeRoll(speedAtFirstMps v1: Double?, travelM: Double, firstGateM g: Double = firstGateM) -> Bool {
        guard let v1 else { return true }
        let past = travelM - g
        return past > 0 && v1 * v1 / (2 * past) <= maxFreeDeceleration
    }

    /// The estimate the Dance Floor shows: from the speed at 3 ft when measured (firm putts still slide at 1 ft and
    /// roll by 3 ft; 2026-12-26), else from the speed at 1 ft. nil if neither was measured.
    public static func distanceFromStartM(speedAtFirstMps v1: Double?, speedAtSecondMps v2: Double?, deceleration a: Double) -> Double? {
        if let v2 { return distanceFromStartM(speedAtFirstMps: v2, deceleration: a, firstGateM: secondGateM) }
        if let v1 { return distanceFromStartM(speedAtFirstMps: v1, deceleration: a) }
        return nil
    }
}
