// Ready-to-putt check (2026-12-27): says once when a ball on the mat has come to rest the way GateTracker needs it
// before it will time a putt (median contact point of the last `stillS`, at least `minPoints` of them within `tolMm`).
// Two extra rules keep it from firing on a ball that only slows: the points must span most of `stillS`, and most of
// them (`nearShare`) must sit near the median. It re-arms when the ball moves `moveMm` from where it settled or is not
// seen for `lostS` (picked up). Mat millimetres from the card calibration; times in seconds (frame times).
import simd

public struct RestWatcher {
    public var stillS = 0.5         // as GateTracker.restS
    public var tolMm = 4.0          // as GateTracker.restTolMm
    public var minPoints = 5        // as GateTracker.restMin
    public var nearShare = 0.8
    public var spanShare = 0.8
    public var moveMm = 20.0
    public var lostS = 0.5

    /// Where the ball settled, while it stays there; nil while it moves or is missing.
    public private(set) var restMm: P2?
    /// Counts rests: changes once each time the ball settles.
    public private(set) var restID = 0

    private var pts: [(t: Double, p: P2)] = []
    private var lastSeen: Double?

    public init() {}

    /// One searched frame. `p` is the ball's contact point (mm) or nil if no ball was found. Returns true on the frame
    /// the ball settles.
    @discardableResult
    public mutating func add(t: Double, p: P2?) -> Bool {
        guard let p else {
            if let s = lastSeen, t - s > lostS { pts = []; restMm = nil }
            return false
        }
        lastSeen = t
        if let r = restMm {
            if simd_length(p - r) > moveMm { restMm = nil; pts = [] } else { return false }
        }
        pts.append((t, p))
        pts.removeAll { t - $0.t > stillS }
        guard pts.count >= minPoints, let first = pts.first, t - first.t >= spanShare * stillS else { return false }
        let m = P2(median(pts.map(\.p.x)), median(pts.map(\.p.y)))
        let near = pts.filter { simd_length($0.p - m) <= tolMm }.count
        guard near >= minPoints, Double(near) >= nearShare * Double(pts.count) else { return false }
        restMm = m
        restID += 1
        return true
    }

    public mutating func reset() { pts = []; restMm = nil; lastSeen = nil }
}
