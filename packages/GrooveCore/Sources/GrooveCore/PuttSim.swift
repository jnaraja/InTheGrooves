import Foundation

/// Milestone 12 Undulation: a putt rolled on a GreenSurface. Game simulation, not a measurement.
///
/// The ball rolls without slipping: slope pulls it downhill at (5/7) g x slope (a rolling sphere), and the green
/// slows it at the Stimp deceleration `rollDecel` (RollEstimate.deceleration) against its motion. On a flat green
/// this is exactly the Flat mode's roll: launched at sqrt(2 a E) it stops at E.
/// The launch direction is the golfer's chosen aim: the camera does not measure the putt's start line (not validated).
///
/// Cup (Milestone 15, default `.rim`): CupPhysics decides when the ball's centre reaches the rim: it drops, flies
/// over, or rolls round the rim and lips out (same speed and offset, curled round the hole). Literature model, not
/// measured. `.speedLimit` is the Milestone 12 rule of thumb (drops if the centre passes within the cup's radius at
/// up to 1.3 m/s dead centre, less off centre), kept so older logs replay.
public enum PuttSim {
    public enum CupModel { case speedLimit, rim }
    public static let g = 9.81
    public static let cupRadiusM = 0.054          // 108 mm cup
    public static let captureMps = 1.3
    public static let dt = 1.0 / 240

    public struct Result {
        /// Positions (x, z) in metres every `dt`, from the launch to the stop (or the cup).
        public let path: [(Double, Double)]
        public let holed: Bool
        /// What the cup did, in order ("lip_out", "roll_over", "captured"); empty if the ball never reached it.
        public var cupEvents: [String] = []
        public var end: (Double, Double) { path.last ?? (0, 0) }
        /// Seconds from launch to the stop (or reaching the cup).
        public var duration: Double { Double(max(path.count - 1, 0)) * PuttSim.dt }
    }

    /// Rolls a putt from the origin. `aim` in radians from straight at the hole (+ = right); `speed` m/s.
    public static func roll(on green: GreenSurface, speed: Double, aim: Double, rollDecel a: Double,
                            holeM: Double, maxSeconds: Double = 30, cup: CupModel = .rim) -> Result {
        var x = 0.0, z = 0.0
        let R = CupPhysics.holeR
        var overCup = hypot(x, z - holeM) < R      // crossing the hole after a fly-over: no second look
        var events: [String] = []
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
            if cup == .speedLimit {
                if d <= cupRadiusM, sp <= captureMps * (1 - (d / cupRadiusM) * (d / cupRadiusM)).squareRoot() {
                    path.append((x + (nx - x) * at, z + (nz - z) * at))
                    return Result(path: path, holed: true)
                }
            } else if !overCup, d < R, sp > 0, let te = entry((x, z), (nx, nz), (0, holeM), R) {
                let ex = x + (nx - x) * te, ez = z + (nz - z) * te
                let ux = vx / sp, uz = vz / sp
                let rx = ex, rz = ez - holeM                      // hole centre to the ball
                let off = abs(rx * uz - rz * ux)                  // the line's offset from the centre
                let sense: Double = rx * uz - rz * ux >= 0 ? 1 : -1   // which way round the hole it goes
                switch CupPhysics.outcome(speed: sp, offset: off) {
                case .captured:
                    path.append((ex, ez))
                    return Result(path: path, holed: true, cupEvents: events + ["captured"])
                case .rollOver:
                    overCup = true; events.append("roll_over")
                case .lipOut(let sweep, let rimT):
                    events.append("lip_out")
                    // Round the rim (drawn on the rim circle), then out with the same speed and offset: the straight
                    // exit, turned about the hole by how much farther round it went than a straight line would.
                    path.append((ex, ez))
                    let th0 = atan2(rz, rx), n = max(Int(rimT / dt), 1)
                    for i in 1...n {
                        let th = th0 + sense * sweep * Double(i) / Double(n)
                        path.append((R * cos(th), holeM + R * sin(th)))
                    }
                    let chord = 2 * max(R * R - off * off, 0).squareRoot()
                    let extra = sense * (sweep - 2 * acos(min(off / R, 1)))
                    let c = cos(extra), s = sin(extra)
                    let sx = rx + ux * chord, sz = rz + uz * chord    // straight exit, from the hole centre
                    let k = 1 + 1e-6                                   // just outside the rim
                    x = (sx * c - sz * s) * k; z = holeM + (sx * s + sz * c) * k
                    vx = sp * (ux * c - uz * s); vz = sp * (ux * s + uz * c)
                    path[path.count - 1] = (x, z)
                    continue
                }
            }
            if overCup, hypot(nx, nz - holeM) > R { overCup = false }   // past the hole: it can meet it again later
            x = nx; z = nz
            path.append((x, z))
            if vx == 0 && vz == 0 { break }
        }
        return Result(path: path, holed: false, cupEvents: events)
    }

    /// Where along segment a-b (0...1) it first comes within radius R of c, if it starts outside.
    static func entry(_ a: (Double, Double), _ b: (Double, Double), _ c: (Double, Double), _ R: Double) -> Double? {
        let dx = b.0 - a.0, dz = b.1 - a.1, fx = a.0 - c.0, fz = a.1 - c.1
        let A = dx * dx + dz * dz, B = 2 * (fx * dx + fz * dz), C = fx * fx + fz * fz - R * R
        guard A > 0, C > 0 else { return nil }
        let disc = B * B - 4 * A * C
        guard disc >= 0 else { return nil }
        let t = (-B - disc.squareRoot()) / (2 * A)
        return t >= 0 && t <= 1 ? t : nil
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
