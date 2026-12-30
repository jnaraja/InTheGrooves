import Foundation

/// Milestone 12 Undulation: a generated putting green, as a smooth height field. Game content, not a measurement.
/// Frame: metres, ball at the origin, x to the golfer's right, z toward the hole (hole at (0, holeM)), y up.
/// The same seed, severity and hole distance give the same green on every run and device.
///
/// Two models:
/// - `.classic` (milestone 12, 2026-12-26): an overall tilt plus a few round humps and hollows near the putt.
///   Kept unchanged so old logs (green_seed, severity) still give the same greens.
/// - `.realistic` (2026-12-27, Jonathan: "make realistic undulation putting holes"): a whole green, about 26 x 20 m,
///   built from the shapes real greens are made of: a back-to-front tilt for drainage, sometimes a tier (two levels
///   joined by a steep face), long ridges and swales, and gentle rolls. The hole is cut where the ground near it is
///   fairly flat (at most `holeSlopeLimit`, within `holeAreaM` of the hole), and the putt starts on the green.
///   The shapes and sizes are design choices, not measured greens.
public struct GreenSurface: Equatable {
    public enum Model: String, Codable { case classic, realistic }

    public enum Severity: String, CaseIterable, Codable {
        case gentle, medium, severe
        /// Classic model: (tilt % range, bump count, bump height range m, bump width range m)
        var params: (tilt: ClosedRange<Double>, count: Int, amp: ClosedRange<Double>, width: ClosedRange<Double>) {
            switch self {
            case .gentle: return (0.5...1.2, 3, 0.005...0.015, 1.2...2.5)
            case .medium: return (1.0...2.0, 4, 0.010...0.030, 1.0...2.2)
            case .severe: return (1.5...2.5, 5, 0.015...0.035, 0.9...2.0)  // steepest ~5-6%: a ball still stops at Stimp 12
            }
        }

        /// Realistic model: the steepest slope allowed near the hole (fraction).
        public var holeSlopeLimit: Double {
            switch self { case .gentle: return 0.015; case .medium: return 0.020; case .severe: return 0.025 }
        }

        /// Realistic model: (back-to-front %, side %, chance of a tier, tier height m, ridges+swales, their height m,
        /// rolls, their height m)
        var shapes: (fall: ClosedRange<Double>, side: ClosedRange<Double>, tier: Double, tierH: ClosedRange<Double>,
                     ridges: Int, ridgeH: ClosedRange<Double>, rolls: Int, rollH: ClosedRange<Double>) {
            switch self {
            case .gentle: return (0.8...1.6, 0...0.6, 0.15, 0.08...0.14, 2, 0.02...0.05, 4, 0.008...0.02)
            case .medium: return (1.2...2.2, 0...1.0, 0.45, 0.12...0.22, 3, 0.04...0.09, 5, 0.012...0.03)
            case .severe: return (1.6...2.8, 0.3...1.4, 0.75, 0.18...0.30, 4, 0.06...0.13, 6, 0.018...0.04)
            }
        }
    }

    public struct Bump: Equatable { public let x, z, amp, width: Double }

    /// A realistic-model shape, in the green's own frame (u across, w from front to back, metres).
    public enum Shape: Equatable {
        /// Even slope: gradient (du, dw).
        case plane(Double, Double)
        /// Two levels: height (h/2) tanh(d / k), d = signed distance from the line nu*u + nw*w = c.
        case tier(nu: Double, nw: Double, c: Double, h: Double, k: Double)
        /// Long hump (h > 0) or hollow (h < 0): Gaussian, `long` along angle `a`, `wide` across it.
        case ridge(u: Double, w: Double, h: Double, long: Double, wide: Double, a: Double)

        func scaled(_ f: Double) -> Shape {
            switch self {
            case let .plane(a, b): return .plane(a * f, b * f)
            case let .tier(nu, nw, c, h, k): return .tier(nu: nu, nw: nw, c: c, h: h * f, k: k)
            case let .ridge(u, w, h, l, wd, a): return .ridge(u: u, w: w, h: h * f, long: l, wide: wd, a: a)
            }
        }
    }

    public static let holeAreaM = 0.6          // the ground within this of the hole must be fairly flat
    public static let greenHalfU = 10.0, greenHalfW = 13.0   // green about 20 x 26 m

    public let model: Model
    public let seed: UInt64
    public let severity: Severity
    /// Hole distance the green was placed for (realistic model; 0 for classic).
    public let holeM: Double
    /// Classic: tilt as a gradient (dh/dx, dh/dz): the green falls toward -gradient.
    public let tilt: (Double, Double)
    public let bumps: [Bump]
    /// Realistic: the shapes, the green's outline wobble, and where the hole sits in the green's frame.
    public let shapes: [Shape]
    public let outline: [(k: Int, amp: Double, phase: Double)]
    public let holeU: Double, holeW: Double, turn: Double
    /// Realistic: the green's half size across (u) and front to back (w), metres. Generated greens: 10 x 13.
    /// Course holes (2026-12-28) can set their own.
    public let halfU: Double, halfW: Double
    /// Realistic: 1 unless the green had to be softened (all heights times this) to give a flat enough hole area.
    public let relief: Double

    public static func == (a: GreenSurface, b: GreenSurface) -> Bool {
        a.model == b.model && a.seed == b.seed && a.severity == b.severity && a.holeM == b.holeM
            && a.tilt == b.tilt && a.bumps == b.bumps
            // Placement, size and shapes: equal for every generated green with the same seed, severity and hole, but
            // a course hole seen from a new ball position is the same seed with a new placement (2026-12-28).
            && a.holeU == b.holeU && a.holeW == b.holeW && a.turn == b.turn && a.halfU == b.halfU && a.halfW == b.halfW
            && a.relief == b.relief && a.shapes == b.shapes && a.outline.count == b.outline.count
            && zip(a.outline, b.outline).allSatisfy { $0.k == $1.k && $0.amp == $1.amp && $0.phase == $1.phase }
    }

    /// Classic green (milestone 12).
    public init(seed: UInt64, severity: Severity) {
        model = .classic; self.seed = seed; self.severity = severity; holeM = 0
        shapes = []; outline = []; holeU = 0; holeW = 0; turn = 0; relief = 1; halfU = Self.greenHalfU; halfW = Self.greenHalfW
        var rng = SplitMix64(seed: seed)
        let p = severity.params
        let pct = rng.uniform(p.tilt) / 100, dir = rng.uniform(0...(2 * .pi))
        tilt = (pct * cos(dir), pct * sin(dir))
        bumps = (0..<p.count).map { _ in
            let sign: Double = rng.uniform(0...1) < 0.5 ? -1 : 1
            return Bump(x: rng.uniform(-2.5...2.5), z: rng.uniform(-0.5...7.0),
                        amp: sign * rng.uniform(p.amp), width: rng.uniform(p.width))
        }
    }

    /// Realistic green with the hole `holeM` metres straight ahead of the ball.
    public init(seed: UInt64, severity: Severity, holeM: Double) {
        model = .realistic; self.seed = seed; self.severity = severity; self.holeM = holeM
        tilt = (0, 0); bumps = []; halfU = Self.greenHalfU; halfW = Self.greenHalfW
        var rng = SplitMix64(seed: seed ^ 0x6E7EE2)
        let p = severity.shapes, U = Self.greenHalfU, W = Self.greenHalfW
        var s: [Shape] = []
        // Back-to-front fall (higher at the back) and a little side tilt.
        let side = rng.uniform(p.side) / 100 * (rng.uniform(0...1) < 0.5 ? -1 : 1)
        s.append(.plane(side, rng.uniform(p.fall) / 100))
        // Tier: a line roughly across the green, somewhere in its middle part.
        if rng.uniform(0...1) < p.tier {
            let a = rng.uniform(-0.5...0.5)                  // radians off straight across
            let c = rng.uniform(-W * 0.35...W * 0.35)
            let h = rng.uniform(p.tierH) * (rng.uniform(0...1) < 0.75 ? 1 : -1)   // usually the back is higher
            s.append(.tier(nu: sin(a), nw: cos(a), c: c, h: h, k: rng.uniform(0.7...1.2)))
        }
        // Ridges and swales: long and narrow, any direction.
        for i in 0..<p.ridges {
            let h = rng.uniform(p.ridgeH) * (i % 2 == 0 ? 1 : -1)
            s.append(.ridge(u: rng.uniform(-U * 0.8...U * 0.8), w: rng.uniform(-W * 0.8...W * 0.8), h: h,
                            long: rng.uniform(3...7), wide: rng.uniform(0.9...1.8), a: rng.uniform(0...(.pi))))
        }
        // Gentle rolls: rounder and lower.
        for _ in 0..<p.rolls {
            let h = rng.uniform(p.rollH) * (rng.uniform(0...1) < 0.5 ? -1 : 1)
            let r = rng.uniform(1.2...3)
            s.append(.ridge(u: rng.uniform(-U...U), w: rng.uniform(-W...W), h: h, long: r * rng.uniform(1...1.6), wide: r,
                            a: rng.uniform(0...(.pi))))
        }
        let wob = (2...5).map { k in (k: k, amp: rng.uniform(0.02...0.07), phase: rng.uniform(0...(2 * .pi))) }
        outline = wob

        // Cut the hole: try spots and approach directions until the ground near the hole is flat enough and the
        // putt (and the area around it) is on the green. Keep the best try if none passes.
        let limit = severity.holeSlopeLimit * 0.97        // a small margin under the rule
        var best: (Double, Double, Double, Double) = (0, 0, 0, .infinity), bestWorst = 0.0
        for _ in 0..<600 {
            let hu = rng.uniform(-U * 0.6...U * 0.6), hw = rng.uniform(-W * 0.6...W * 0.6)
            let tn = rng.uniform(-0.9...0.9) + (rng.uniform(0...1) < 0.8 ? 0 : .pi)   // usually putting toward the back
            let worst = Self.steepestNear(s, hu, hw)
            // The ball, and a margin around the putt, on the green.
            let inside = [(0.0, 0.0), (-1.2, -0.6), (1.2, -0.6), (-1.2, holeM + 1.5), (1.2, holeM + 1.5), (0, holeM / 2)]
                .allSatisfy { p in
                    let l = Self.toLocal(p.0, p.1, holeM: holeM, hu: hu, hw: hw, turn: tn)
                    return Self.outlineRadius(wob, l.0, l.1) < 0.92
                }
            let score = max(worst - limit, 0) + (inside ? 0 : 1)
            if score < best.3 { best = (hu, hw, tn, score); bestWorst = worst }
            if score == 0 { break }
        }
        // No spot flat enough: soften the whole green (all heights times f) until the best spot passes.
        relief = bestWorst > limit ? limit / bestWorst : 1
        let f = relief
        if f < 1 { s = s.map { $0.scaled(f) } }
        shapes = s
        holeU = best.0; holeW = best.1; turn = best.2
    }

    /// Steepest slope (fraction) at the hole and on rings 0.3 and 0.6 m around it (16 directions).
    static func steepestNear(_ s: [Shape], _ u: Double, _ w: Double) -> Double {
        var worst = 0.0
        for r in [0.0, holeAreaM / 2, holeAreaM] {
            for i in 0..<(r == 0 ? 1 : 16) {
                let a = Double(i) / 16 * 2 * .pi
                let g = localGradient(s, u + r * cos(a), w + r * sin(a))
                worst = max(worst, (g.0 * g.0 + g.1 * g.1).squareRoot())
            }
        }
        return worst
    }

    /// A flat green (tests; and the reference that Undulation must agree with Flat on).
    public init(flat: Void = ()) {
        model = .classic; seed = 0; severity = .gentle; holeM = 0; tilt = (0, 0); bumps = []
        shapes = []; outline = []; holeU = 0; holeW = 0; turn = 0; relief = 1; halfU = Self.greenHalfU; halfW = Self.greenHalfW
    }

    /// A green made of given shapes (test scenarios), in the putt's own frame: x across (+ right), z toward the hole,
    /// hole at (0, holeM). No outline wobble.
    public init(shapes: [Shape], holeM: Double) {
        model = .realistic; seed = 0; severity = .medium; self.holeM = holeM; tilt = (0, 0); bumps = []
        self.shapes = shapes; outline = []; holeU = 0; holeW = 0; turn = 0; relief = 1; halfU = Self.greenHalfU; halfW = Self.greenHalfW
    }

    /// A single even slope (tests): gradient (gx, gz).
    public init(plane gx: Double, _ gz: Double) {
        model = .classic; seed = 0; severity = .gentle; holeM = 0; tilt = (gx, gz); bumps = []
        shapes = []; outline = []; holeU = 0; holeW = 0; turn = 0; relief = 1; halfU = Self.greenHalfU; halfW = Self.greenHalfW
    }

    /// A course hole's green (stored data, 2026-12-28): shapes and outline in the green's own frame (u across, w from
    /// front to back, metres; size `halfU` x `halfW`), seen from the ball at `ball` with the cup at `cup`. As every
    /// putt: ball at the origin, cup straight ahead at (0, distance). The next putt is the same green seen from where
    /// the ball stopped, so PuttSim, the cup model and the views need no change.
    public init(shapes: [Shape], outline: [(k: Int, amp: Double, phase: Double)], halfU: Double, halfW: Double,
                ball: (u: Double, w: Double), cup: (u: Double, w: Double)) {
        model = .realistic; seed = 0; severity = .medium; tilt = (0, 0); bumps = []; relief = 1
        self.shapes = shapes; self.outline = outline; self.halfU = halfU; self.halfW = halfW
        let du = ball.u - cup.u, dw = cup.w - ball.w
        let d = max((du * du + dw * dw).squareRoot(), 1e-6)
        holeM = d; holeU = cup.u; holeW = cup.w
        turn = atan2(du / d, dw / d)
    }

    /// Realistic model: a putt-frame point (x, z) in the green's own frame (u, w).
    public func greenPoint(_ x: Double, _ z: Double) -> (u: Double, w: Double) {
        let l = Self.toLocal(x, z, holeM: holeM, hu: holeU, hw: holeW, turn: turn)
        return (l.0, l.1)
    }

    /// Realistic model: a green-frame point (u, w) in the putt frame (x, z).
    public func puttPoint(_ u: Double, _ w: Double) -> (x: Double, z: Double) {
        let c = cos(turn), s = sin(turn), du = u - holeU, dw = w - holeW
        return (c * du + s * dw, -s * du + c * dw + holeM)
    }

    public func height(_ x: Double, _ z: Double) -> Double {
        if model == .realistic {
            let l = Self.toLocal(x, z, holeM: holeM, hu: holeU, hw: holeW, turn: turn)
            return Self.localHeight(shapes, l.0, l.1)
        }
        var h = tilt.0 * x + tilt.1 * z
        for b in bumps {
            let dx = x - b.x, dz = z - b.z
            h += b.amp * exp(-(dx * dx + dz * dz) / (2 * b.width * b.width))
        }
        return h
    }

    /// (dh/dx, dh/dz).
    public func gradient(_ x: Double, _ z: Double) -> (Double, Double) {
        if model == .realistic {
            let l = Self.toLocal(x, z, holeM: holeM, hu: holeU, hw: holeW, turn: turn)
            let g = Self.localGradient(shapes, l.0, l.1)
            // local = H + R(turn) (x, z - holeM): world gradient = R^T local gradient.
            let c = cos(turn), s = sin(turn)
            return (c * g.0 + s * g.1, -s * g.0 + c * g.1)
        }
        var gx = tilt.0, gz = tilt.1
        for b in bumps {
            let dx = x - b.x, dz = z - b.z, w2 = b.width * b.width
            let e = b.amp * exp(-(dx * dx + dz * dz) / (2 * w2))
            gx += -e * dx / w2; gz += -e * dz / w2
        }
        return (gx, gz)
    }

    /// Slope in percent.
    public func slopePercent(_ x: Double, _ z: Double) -> Double {
        let g = gradient(x, z)
        return 100 * (g.0 * g.0 + g.1 * g.1).squareRoot()
    }

    /// Realistic model: is (x, z) on the putting surface? (Classic greens have no edge of their own: always true.)
    public func onGreen(_ x: Double, _ z: Double) -> Bool { edgeFraction(x, z) <= 1 }

    /// Realistic model: 1 at the green's edge, less inside (0 at its middle). Classic: 0.
    public func edgeFraction(_ x: Double, _ z: Double) -> Double {
        guard model == .realistic else { return 0 }
        let l = Self.toLocal(x, z, holeM: holeM, hu: holeU, hw: holeW, turn: turn)
        return Self.outlineRadius(outline, l.0, l.1, halfU: halfU, halfW: halfW)
    }

    /// Realistic model: distance from (x, z) along world angle `a` (radians from +x toward +z) to the green's edge,
    /// or `beyond` metres past it (the collar). The point must be on the green.
    public func edgeDistance(fromX x: Double, z: Double, angle a: Double, beyond: Double = 0) -> Double {
        let dx = cos(a), dz = sin(a)
        var lo = 0.0, hi = 2 * (max(halfU, halfW) + 3)
        let target = 1 + beyond / halfW
        for _ in 0..<40 {
            let m = (lo + hi) / 2
            if edgeFraction(x + dx * m, z + dz * m) <= target { lo = m } else { hi = m }
        }
        return lo
    }

    // MARK: realistic model, green frame

    static func toLocal(_ x: Double, _ z: Double, holeM: Double, hu: Double, hw: Double, turn: Double) -> (Double, Double) {
        let c = cos(turn), s = sin(turn), zz = z - holeM
        return (hu + c * x - s * zz, hw + s * x + c * zz)
    }

    static func outlineRadius(_ outline: [(k: Int, amp: Double, phase: Double)], _ u: Double, _ w: Double,
                              halfU: Double = greenHalfU, halfW: Double = greenHalfW) -> Double {
        let nu = u / halfU, nw = w / halfW
        let r = (nu * nu + nw * nw).squareRoot(), th = atan2(nw, nu)
        var wobble = 1.0
        for o in outline { wobble += o.amp * sin(Double(o.k) * th + o.phase) }
        return r / wobble
    }

    static func localHeight(_ shapes: [Shape], _ u: Double, _ w: Double) -> Double {
        var h = 0.0
        for s in shapes {
            switch s {
            case let .plane(a, b): h += a * u + b * w
            case let .tier(nu, nw, c, th, k): h += th / 2 * tanh((nu * u + nw * w - c) / k)
            case let .ridge(ru, rw, rh, long, wide, a):
                let du = u - ru, dw = w - rw, p = cos(a) * du + sin(a) * dw, q = -sin(a) * du + cos(a) * dw
                h += rh * exp(-(p * p / (2 * long * long) + q * q / (2 * wide * wide)))
            }
        }
        return h
    }

    static func localGradient(_ shapes: [Shape], _ u: Double, _ w: Double) -> (Double, Double) {
        var gu = 0.0, gw = 0.0
        for s in shapes {
            switch s {
            case let .plane(a, b): gu += a; gw += b
            case let .tier(nu, nw, c, th, k):
                let t = tanh((nu * u + nw * w - c) / k), d = th / (2 * k) * (1 - t * t)
                gu += d * nu; gw += d * nw
            case let .ridge(ru, rw, rh, long, wide, a):
                let du = u - ru, dw = w - rw, ca = cos(a), sa = sin(a)
                let p = ca * du + sa * dw, q = -sa * du + ca * dw
                let e = rh * exp(-(p * p / (2 * long * long) + q * q / (2 * wide * wide)))
                let dp = -e * p / (long * long), dq = -e * q / (wide * wide)
                gu += dp * ca - dq * sa; gw += dp * sa + dq * ca
            }
        }
        return (gu, gw)
    }
}

/// Small seeded random generator (SplitMix64), so a green is the same on every run and device.
public struct SplitMix64 {
    private var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    public mutating func uniform(_ r: ClosedRange<Double>) -> Double {
        r.lowerBound + (r.upperBound - r.lowerBound) * Double(next() >> 11) / Double(1 << 53)
    }
}
