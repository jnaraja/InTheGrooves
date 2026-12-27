import Foundation

/// Milestone 12 Undulation: a putt rolled on a GreenSurface. Game simulation, not a measurement.
///
/// The ball rolls without slipping: slope pulls it downhill at (5/7) g x slope (a rolling sphere), and the green
/// slows it at the Stimp deceleration `rollDecel` (RollEstimate.deceleration) against its motion. On a flat green
/// this is exactly the Flat mode's roll: launched at sqrt(2 a E) it stops at E.
/// The launch direction is the golfer's chosen aim: the camera does not measure the putt's start line (not validated).
///
/// Cup: the ball drops if its centre passes within the cup's radius while slow enough: at most 1.3 m/s dead centre,
/// less off centre (x sqrt(1 - (d/R)^2)). A rule of thumb for this game, not measured.
public enum PuttSim {
    public static let g = 9.81
    public static let cupRadiusM = 0.054          // 108 mm cup
    public static let captureMps = 1.3
    public static let dt = 1.0 / 240

    public struct Result {
        /// Positions (x, z) in metres every `dt`, from the launch to the stop (or the cup).
        public let path: [(Double, Double)]
        public let holed: Bool
        public var end: (Double, Double) { path.last ?? (0, 0) }
        /// Seconds from launch to the stop (or reaching the cup).
        public var duration: Double { Double(max(path.count - 1, 0)) * PuttSim.dt }
    }

    /// Rolls a putt from the origin. `aim` in radians from straight at the hole (+ = right); `speed` m/s.
    public static func roll(on green: GreenSurface, speed: Double, aim: Double, rollDecel a: Double,
                            holeM: Double, maxSeconds: Double = 30) -> Result {
        var x = 0.0, z = 0.0
        var vx = speed * sin(aim), vz = speed * cos(aim)
        var path: [(Double, Double)] = [(x, z)]
        let k = 5.0 / 7.0 * g
        let steps = Int(maxSeconds / dt)
        for _ in 0..<steps {
            let gr = green.gradient(x, z)
            let sx = -k * gr.0, sz = -k * gr.1           // slope pull (m/s^2)
            let v = (vx * vx + vz * vz).squareRoot()
            let ovx = vx, ovz = vz
            if v < 1e-3 {
                // At rest: it stays unless the slope beats the green's resistance.
                if (sx * sx + sz * sz).squareRoot() <= a { break }
                vx += sx * dt; vz += sz * dt
            } else {
                var nvx = vx + (sx - a * vx / v) * dt
                var nvz = vz + (sz - a * vz / v) * dt
                // Resistance never reverses the motion within a step: it stops the ball instead.
                if nvx * vx + nvz * vz < 0, (sx * sx + sz * sz).squareRoot() <= a { nvx = 0; nvz = 0 }
                vx = nvx; vz = nvz
            }
            // Position from the step's mean velocity: exact for even slowing (Flat mode's model).
            let nx = x + (ovx + vx) / 2 * dt, nz = z + (ovz + vz) / 2 * dt
            // Cup: closest approach of this step's segment to the cup centre.
            let (d, at) = closest((x, z), (nx, nz), (0, holeM))
            let sp = (vx * vx + vz * vz).squareRoot()
            if d <= cupRadiusM, sp <= captureMps * (1 - (d / cupRadiusM) * (d / cupRadiusM)).squareRoot() {
                path.append((x + (nx - x) * at, z + (nz - z) * at))
                return Result(path: path, holed: true)
            }
            x = nx; z = nz
            path.append((x, z))
            if vx == 0 && vz == 0 { break }
        }
        return Result(path: path, holed: false)
    }

    /// Distance from c to segment a-b, and where along it (0...1).
    static func closest(_ a: (Double, Double), _ b: (Double, Double), _ c: (Double, Double)) -> (Double, Double) {
        let dx = b.0 - a.0, dz = b.1 - a.1
        let l2 = dx * dx + dz * dz
        let t = l2 > 0 ? min(max(((c.0 - a.0) * dx + (c.1 - a.1) * dz) / l2, 0), 1) : 0
        let px = a.0 + dx * t - c.0, pz = a.1 + dz * t - c.1
        return ((px * px + pz * pz).squareRoot(), t)
    }
}
