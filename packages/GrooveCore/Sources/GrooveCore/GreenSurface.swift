import Foundation

/// Milestone 12 Undulation: a generated putting green, as a smooth height field. Game content, not a measurement.
/// Frame: metres, ball at the origin, x to the golfer's right, z toward the hole (hole at (0, holeM)), y up.
/// Height = an overall tilt plus a few Gaussian humps and hollows; the same seed and severity give the same green.
public struct GreenSurface: Equatable {
    public enum Severity: String, CaseIterable, Codable {
        case gentle, medium, severe
        /// (tilt % range, bump count, bump height range m, bump width range m)
        var params: (tilt: ClosedRange<Double>, count: Int, amp: ClosedRange<Double>, width: ClosedRange<Double>) {
            switch self {
            case .gentle: return (0.5...1.2, 3, 0.005...0.015, 1.2...2.5)
            case .medium: return (1.0...2.0, 4, 0.010...0.030, 1.0...2.2)
            case .severe: return (1.5...2.5, 5, 0.015...0.035, 0.9...2.0)  // steepest ~5-6%: a ball still stops at Stimp 12
            }
        }
    }

    public struct Bump: Equatable { public let x, z, amp, width: Double }

    public let seed: UInt64
    public let severity: Severity
    /// Tilt as a gradient (dh/dx, dh/dz): the green falls toward -gradient.
    public let tilt: (Double, Double)
    public let bumps: [Bump]

    public static func == (a: GreenSurface, b: GreenSurface) -> Bool { a.seed == b.seed && a.severity == b.severity }

    public init(seed: UInt64, severity: Severity) {
        self.seed = seed; self.severity = severity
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

    /// A flat green (tests; and the reference that Undulation must agree with Flat on).
    public init(flat: Void = ()) { seed = 0; severity = .gentle; tilt = (0, 0); bumps = [] }

    /// A single even slope (tests): gradient (gx, gz).
    public init(plane gx: Double, _ gz: Double) { seed = 0; severity = .gentle; tilt = (gx, gz); bumps = [] }

    public func height(_ x: Double, _ z: Double) -> Double {
        var h = tilt.0 * x + tilt.1 * z
        for b in bumps {
            let dx = x - b.x, dz = z - b.z
            h += b.amp * exp(-(dx * dx + dz * dz) / (2 * b.width * b.width))
        }
        return h
    }

    /// (dh/dx, dh/dz).
    public func gradient(_ x: Double, _ z: Double) -> (Double, Double) {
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
