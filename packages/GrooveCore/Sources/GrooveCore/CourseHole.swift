import Foundation

/// Course mode (2026-12-28, milestone C1): putting courses stored as data. A hole is a green (slopes and outline in
/// its own frame), a start point, a cup point, par and green speed. Courses ship as JSON files (Courses/*.json), so
/// holes can be added or edited without touching game logic. Game content, not measurements.
///
/// Green frame: metres, u across (+ right when standing at the front), w from front to back (+ toward the back),
/// height up. Each putt is the same green seen from where the ball lies (GreenSurface course init): ball at the
/// origin, cup straight ahead, so PuttSim, the cup model and the green views are used unchanged.

/// A point on a course green (green frame, metres).
public struct CoursePoint: Codable, Equatable {
    public var u: Double, w: Double
    public init(u: Double, w: Double) { self.u = u; self.w = w }
    public func distance(to p: CoursePoint) -> Double { hypot(p.u - u, p.w - w) }
}

/// A course green: size, outline and slopes (green frame).
public struct CourseGreen: Codable, Equatable {
    /// One outline wobble: the edge's radius times (1 + amp sin(k angle + phase)).
    public struct Wobble: Codable, Equatable {
        public var k: Int, amp: Double, phase: Double
        public init(k: Int, amp: Double, phase: Double) { self.k = k; self.amp = amp; self.phase = phase }
    }
    /// Half size across (u) and front to back (w), metres: an ellipse before the wobbles.
    public var halfU: Double, halfW: Double
    public var outline: [Wobble]
    public var shapes: [GreenSurface.Shape]

    public init(halfU: Double, halfW: Double, outline: [Wobble] = [], shapes: [GreenSurface.Shape]) {
        self.halfU = halfU; self.halfW = halfW; self.outline = outline; self.shapes = shapes
    }

    var wobbles: [(k: Int, amp: Double, phase: Double)] { outline.map { ($0.k, $0.amp, $0.phase) } }
    /// 1 on the edge, less inside.
    public func edgeFraction(_ p: CoursePoint) -> Double {
        GreenSurface.outlineRadius(wobbles, p.u, p.w, halfU: halfU, halfW: halfW)
    }
    public func onGreen(_ p: CoursePoint) -> Bool { edgeFraction(p) <= 1 }
    public func height(_ p: CoursePoint) -> Double { GreenSurface.localHeight(shapes, p.u, p.w) }
    /// Steepest slope (fraction) at `p` and on rings 0.3 and 0.6 m around it.
    public func steepestNear(_ p: CoursePoint) -> Double { GreenSurface.steepestNear(shapes, p.u, p.w) }
    /// `p` moved `m` metres toward the green's middle (0, 0).
    public func toward(middle p: CoursePoint, by m: Double) -> CoursePoint {
        let d = hypot(p.u, p.w)
        guard d > 1e-9 else { return p }
        let k = max(d - m, 0) / d
        return CoursePoint(u: p.u * k, w: p.w * k)
    }
}

public struct CourseHole: Codable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var par: Int
    /// Green speed for this hole (Stimpmeter feet).
    public var stimpFt: Double
    public var start: CoursePoint
    public var cup: CoursePoint
    public var green: CourseGreen

    public init(id: String, name: String, par: Int, stimpFt: Double, start: CoursePoint, cup: CoursePoint, green: CourseGreen) {
        self.id = id; self.name = name; self.par = par; self.stimpFt = stimpFt
        self.start = start; self.cup = cup; self.green = green
    }

    /// Start to cup, straight line (m).
    public var lengthM: Double { start.distance(to: cup) }

    /// The green seen from `ball`: ball at the origin, the cup straight ahead (feed it to PuttSim and the views).
    public func surface(from ball: CoursePoint) -> GreenSurface {
        GreenSurface(shapes: green.shapes, outline: green.wobbles, halfU: green.halfU, halfW: green.halfW,
                     ball: (ball.u, ball.w), cup: (cup.u, cup.w))
    }

    /// Cup height minus ball height (m): + uphill.
    public func elevationM(from ball: CoursePoint) -> Double { green.height(cup) - green.height(ball) }

    /// Green-speed deceleration (m/s^2) for PuttSim.
    public var rollDecel: Double { RollEstimate.deceleration(stimpFt: stimpFt) }

    /// What a simulated putt from `ball` did, in the green frame: where it stopped, whether it dropped, and the last
    /// point on its path that was on the green (for the off-green rule).
    public func outcome(of sim: PuttSim.Result, from ball: CoursePoint) -> PuttOutcome {
        outcome(path: sim.path, holed: sim.holed, cupEvents: sim.cupEvents, from: ball)
    }

    /// The same from a rolled path (putt frame, metres) as the app keeps it.
    public func outcome(path: [(Double, Double)], holed: Bool, cupEvents: [String], from ball: CoursePoint) -> PuttOutcome {
        let s = surface(from: ball)
        let pts = path.map { p -> CoursePoint in let g = s.greenPoint(p.0, p.1); return CoursePoint(u: g.u, w: g.w) }
        let last = pts.last { green.onGreen($0) }
        return PuttOutcome(end: holed ? cup : (pts.last ?? ball), holed: holed, lastOnGreen: last, cupEvents: cupEvents)
    }
}

public struct Course: Codable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var holes: [CourseHole]
    public init(id: String, name: String, holes: [CourseHole]) { self.id = id; self.name = name; self.holes = holes }
    public var par: Int { holes.reduce(0) { $0 + $1.par } }

    public static func decode(_ data: Data) throws -> Course { try JSONDecoder().decode(Course.self, from: data) }

    /// A course shipped with GrooveCore (Courses/<name>.json), e.g. "practice".
    public static func bundled(_ name: String) throws -> Course {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: "Courses/\(name).json"])
        }
        return try decode(Data(contentsOf: url))
    }
}

/// Shapes in course files, written to be read and edited by hand:
///   {"type": "plane", "acrossPct": -1.0, "backPct": 1.5}            even slope, % (back higher if backPct > 0)
///   {"type": "tier", "angleDeg": 10, "offsetM": 2, "heightM": 0.15, "widthM": 1.0}
///       two levels joined by a face; the face runs across the green turned by angleDeg, offsetM toward the back;
///       heightM > 0: the back level is higher; widthM: how wide the face is
///   {"type": "ridge", "u": 1, "w": 2, "heightM": 0.08, "lengthM": 4, "widthM": 1.2, "angleDeg": 30}
///       long hump (heightM > 0) or hollow (< 0) centred at (u, w), its length turned angleDeg from the u axis
extension GreenSurface.Shape: Codable {
    private enum Key: String, CodingKey {
        case type, acrossPct, backPct, angleDeg, offsetM, heightM, widthM, u, w, lengthM
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        switch try c.decode(String.self, forKey: .type) {
        case "plane":
            self = .plane(try c.decode(Double.self, forKey: .acrossPct) / 100, try c.decode(Double.self, forKey: .backPct) / 100)
        case "tier":
            let a = try c.decode(Double.self, forKey: .angleDeg) * .pi / 180
            self = .tier(nu: sin(a), nw: cos(a), c: try c.decode(Double.self, forKey: .offsetM),
                         h: try c.decode(Double.self, forKey: .heightM), k: try c.decode(Double.self, forKey: .widthM))
        case "ridge":
            self = .ridge(u: try c.decode(Double.self, forKey: .u), w: try c.decode(Double.self, forKey: .w),
                          h: try c.decode(Double.self, forKey: .heightM), long: try c.decode(Double.self, forKey: .lengthM),
                          wide: try c.decode(Double.self, forKey: .widthM),
                          a: try c.decode(Double.self, forKey: .angleDeg) * .pi / 180)
        case let t:
            throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "unknown shape type \(t)")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        switch self {
        case let .plane(a, b):
            try c.encode("plane", forKey: .type); try c.encode(a * 100, forKey: .acrossPct); try c.encode(b * 100, forKey: .backPct)
        case let .tier(nu, nw, off, h, k):
            try c.encode("tier", forKey: .type); try c.encode(atan2(nu, nw) * 180 / .pi, forKey: .angleDeg)
            try c.encode(off, forKey: .offsetM); try c.encode(h, forKey: .heightM); try c.encode(k, forKey: .widthM)
        case let .ridge(u, w, h, l, wd, a):
            try c.encode("ridge", forKey: .type); try c.encode(u, forKey: .u); try c.encode(w, forKey: .w)
            try c.encode(h, forKey: .heightM); try c.encode(l, forKey: .lengthM); try c.encode(wd, forKey: .widthM)
            try c.encode(a * 180 / .pi, forKey: .angleDeg)
        }
    }
}
