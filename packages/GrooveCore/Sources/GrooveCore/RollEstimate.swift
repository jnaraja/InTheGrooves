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
}
