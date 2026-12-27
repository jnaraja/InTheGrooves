import Foundation

/// Milestone 15: what happens when the ball reaches the hole (2026-12-27). Literature values, not measured here.
///
/// Source: S. J. Hogan and M. Antali, "Mechanics of the golf lip out", Royal Society Open Science 12: 250907 (2025),
/// spin-free rim model after B. W. Holmes, Am. J. Phys. 59, 129-136 (1991). Their constants: ball radius 0.021 m,
/// hole radius 0.054 m, j = 2/5. `offset` is how far the ball's line passes from the hole's centre (m) when its
/// centre reaches the rim (centre 0.054 m from the hole's centre); `speed` its speed there (m/s).
///
/// 1. Faster than the separation speed sqrt(g r / (1 - offset^2/R^2)) the ball leaves the rim at once and flies
///    across the hole. It drops if it falls far enough before the far edge: chord / speed long enough to fall a
///    height set so that a dead-centre ball drops up to Holmes's 1.626 m/s (paper: "a golf ball must travel at
///    1.626 m/s or less to be captured"). Otherwise it rolls over (continues; any speed lost on the far edge is not
///    modelled).
/// 2. Slower, it rolls on the rim (paper eq. 4.11):
///        beta'^2 = (v^2/r^2) (1 - offset^2 / (R - r cos beta)^2) + 2 g / (r (1 + j)) (1 - sin beta)
///    If beta'^2 stays positive while the ball tips all the way in (beta from pi/2 to 0) it drops. Otherwise it
///    turns back at beta_c and lips out, having gone round the hole by
///        sweep = 2 * integral(beta_c..pi/2) alphadot / beta' dbeta,  alphadot = v offset / (R - r cos beta)^2
///    (angular momentum about the hole's axis), with the same speed and the same offset on the way out.
/// Checked against the paper (CupPhysicsTests): lip-out boundary at offset 0.94 R: 0.318 vs 0.316 m/s; separation
/// speed within 0.7% at its two published points; lip-out example (0.93 R, 0.46 m/s) sweep 1.016 vs 1.058 rad.
/// Not modelled: spin, the cup liner's own geometry beyond the rim, the green's slope at the cup, flagstick.
public enum CupPhysics {
    public static let holeR = 0.054
    public static let ballR = 0.021
    public static let j = 0.4
    public static let g = 9.81
    /// Holmes (1991), dead centre.
    public static let maxCaptureMps = 1.626
    /// Fall needed while crossing the hole to drop (m), set by the dead-centre limit.
    public static let dropNeededM = g * (2 * holeR) * (2 * holeR) / (2 * maxCaptureMps * maxCaptureMps)

    public enum Outcome: Equatable {
        case captured
        /// Flew across and carried on.
        case rollOver
        /// Rolled round the rim and out: `sweep` radians round the hole's axis, `rimTimeS` seconds on the rim.
        case lipOut(sweep: Double, rimTimeS: Double)
    }

    public static func separationSpeed(offset d: Double) -> Double {
        let q = min(abs(d) / holeR, 0.999999)
        return (g * ballR / (1 - q * q)).squareRoot()
    }

    /// Fastest a ball flying across the hole at this offset can be and still drop.
    public static func flyCaptureSpeed(offset d: Double) -> Double {
        let chord = 2 * max(holeR * holeR - d * d, 0).squareRoot()
        return chord * (g / (2 * dropNeededM)).squareRoot()
    }

    static func rimF(_ b: Double, _ v: Double, _ d: Double) -> Double {
        let rho = holeR - ballR * cos(b)
        return (v * v / (ballR * ballR)) * (1 - d * d / (rho * rho)) + 2 * g / (ballR * (1 + j)) * (1 - sin(b))
    }

    /// Where the ball turns back on the rim (radians), nil if it tips all the way in.
    static func turningBeta(_ v: Double, _ d: Double) -> Double? {
        let n = 2000
        var prev = Double.pi / 2
        for i in 1...n {
            let b = Double.pi / 2 * (1 - Double(i) / Double(n))
            if rimF(b, v, d) <= 0 {
                var lo = b, hi = prev
                for _ in 0..<60 { let m = (lo + hi) / 2; if rimF(m, v, d) > 0 { hi = m } else { lo = m } }
                return hi
            }
            prev = b
        }
        return nil
    }

    public static func outcome(speed v: Double, offset d: Double) -> Outcome {
        let d = abs(d)
        guard d < holeR else { return .rollOver }
        if v > separationSpeed(offset: d) { return v <= flyCaptureSpeed(offset: d) ? .captured : .rollOver }
        guard let bc = turningBeta(v, d) else { return .captured }
        // Integrals from beta_c to pi/2 with beta = beta_c + s^2 (removes the 1/sqrt at the turning point).
        let S = (Double.pi / 2 - bc).squareRoot(), n = 400
        var sweep = 0.0, time = 0.0
        for i in 0..<n {
            let s = (Double(i) + 0.5) / Double(n) * S, b = bc + s * s
            let rho = holeR - ballR * cos(b)
            let w = 2 * s * (S / Double(n)) / max(rimF(b, v, d), 1e-12).squareRoot()
            sweep += v * d / (rho * rho) * w
            time += w
        }
        return .lipOut(sweep: 2 * sweep, rimTimeS: 2 * time)
    }
}
