// No-paint putt timing (Milestone 7): the Swift form of lab/gates.py. Gates are distances from where the ball sat
// at rest before the putt (default 1 ft and 3 ft), in mat millimetres from the card calibration; the painted foot
// lines are not used. Distance = straight line from the rest point to the ball's contact point, so a putt may go in
// any direction; with `forward` set (the golfer's putting direction), rolls back toward the golfer are ignored.
import Foundation
import simd

public struct GateResult {
    public let firstFrame: Int, lastFrame: Int
    /// Where the ball sat before the putt (mat mm).
    public let startMm: P2
    /// Gate distances (mm) and the steady times (s, camera clock) the ball reached them.
    public let gatesMm: [Double]
    public let crossings: [Double: Double]
    /// Time from the first to the second gate (s): measured.
    public let timeBetween: Double?
    /// Speed at the first gate (m/s): measured.
    public let speedAtFirst: Double?
    /// Speed at the second gate (m/s): measured. Firm putts still slide at 1 ft; by 3 ft they roll.
    public var speedAtSecond: Double? = nil
    /// Farthest the ball got from its start while seen (mm).
    public let travelMm: Double
    /// Reached the last gate but stopped within `pastLastMm` of it: not timed (too slow there to time well).
    public let stoppedNearLast: Bool
}

/// Feeds one frame at a time (in order); reports each putt 2 s after it passes the last gate (the look-ahead the
/// steady frame times need), or after it stops, or when the run ends.
public final class GateTracker {
    public let cal: MatCalibration
    public var gatesMm: [Double] = [304.8, 914.4]
    public var forward: P2?
    public var movingMm = 2.0
    public var maxGap = 3
    /// A point farther than this per frame from the last kept point is a false pick and is dropped like a missed
    /// frame (6 m/s at 60 fps; gates.MAX_STEP_MM; added 2026-12-24 after a one-frame pick on a foot moved a 3' time ~2%).
    public var maxStepMm = 100.0
    public var minFrames = 6
    public var minTravelMm = 200.0
    public var restS = 0.5
    public var restTolMm = 4.0
    public var restMin = 5
    public var lookAheadFrames = 120
    public var fitHalfS = 0.084  // as gates.FIT_HALF_S (was 0.15 until 2026-12-26)
    public var speedMin = 8
    /// Gate time from a quadratic of distance vs time over +/- this (s), as gates.smooth_crossing.
    public var crossHalfS = 0.1
    public var crossMin = 7
    /// Timed only if the ball rolled this far past the last gate, as gates.PAST_LAST_MM.
    public var pastLastMm = 100.0
    /// How far it rolled also counts this many frames after the moving run ends, as gates.TAIL_FRAMES.
    public var tailFrames = 60
    public let clock: SteadyClock
    private var history: [(frame: Int, p: P2)] = []  // recent contact points, for the rest point
    private var run: [(frame: Int, p: P2)] = []
    private var last: (frame: Int, p: P2)?
    private var runBefore: [(frame: Int, p: P2)] = []
    private var pending: [(run: [(frame: Int, p: P2)], before: [(frame: Int, p: P2)], need: Int)] = []
    public private(set) var results: [GateResult] = []
    public var onPutt: ((GateResult) -> Void)?
    /// Early speed at the last gate (m/s) and its crossing time (s, camera clock), once per run, as soon as the fit window past it has been seen (~0.1 s
    /// after the crossing): the same crossing and fit as the putt's `speedAtSecond`, on the frame times known so far
    /// (the final result uses times 2 s later; they differ by under 0.4 ms). For display only (2026-12-27: the
    /// green's early path used a different speed and the ball slid to the scored stop when the result came).
    public var onLastGateSpeed: ((_ speedMps: Double, _ crossingS: Double) -> Void)?
    private var earlyDone = false
    private var earlyRest: P2?

    public init(cal: MatCalibration, forward: P2? = nil, clock: SteadyClock = SteadyClock(historyS: 20)) {
        self.cal = cal; self.forward = forward; self.clock = clock
    }

    /// Unit vector on the mat for "toward the right (or left) of the picture", as gates.toward_mm.
    public static func toward(_ cal: MatCalibration, right: Bool) -> P2 {
        let c = P2(Double(cal.size[0] - 1) / 2, Double(cal.size[1] - 1) / 2)
        let a = cal.pixelsToMatMm(c - P2(50, 0)), b = cal.pixelsToMatMm(c + P2(50, 0))
        let u = simd_normalize(b - a)
        return right ? u : -u
    }

    /// One frame: its index, capture stamp and the ball's image centre (nil if not found).
    public func add(frame: Int, pts: Double, ball: P2?) {
        clock.add(frame: frame, pts: pts)
        var point: P2? = ball.flatMap { cal.ballOnMatMm($0) }
        if let p = point, let l = last, frame - l.frame <= maxGap,
           simd_length(p - l.p) > maxStepMm * Double(frame - l.frame) {
            point = nil  // false pick: as if no ball was found this frame
        }
        if let p = point {
            if let l = last {
                let df = frame - l.frame
                if df <= maxGap && simd_length(p - l.p) / Double(df) > movingMm {
                    if run.isEmpty {
                        run.append(l)
                        runBefore = history.filter { $0.frame < l.frame && $0.frame >= l.frame - 120 }
                        earlyDone = false
                        earlyRest = nil
                    }
                    run.append((frame, p))
                    if onLastGateSpeed != nil, !earlyDone { earlySpeed() }
                } else {
                    closeRun()
                }
            }
            last = (frame, p)
            history.append((frame, p))
            if history.count > 400 { history.removeFirst(history.count - 400) }
        } else if let l = last, frame - l.frame > maxGap {
            closeRun()
        }
        flush(now: frame, force: false)
    }

    /// Call at the end of a clip: reports what is left with the frames held.
    public func finish(lastFrame: Int) { closeRun(); flush(now: lastFrame, force: true) }

    private func closeRun() {
        if run.count >= minFrames {
            // report 2 s past the last gate (or the run's end if it never got there); worked out once, here
            let t = clock.times(for: runBefore.map(\.frame) + [run[0].frame])
            var need = run.last!.frame
            if let p0 = restPoint(runBefore, first: run[0].frame, times: t), let g = gatesMm.last {
                for q in run where simd_length(q.p - p0) >= g { need = q.frame; break }
            }
            pending.append((run, runBefore, max(need + lookAheadFrames, run.last!.frame + tailFrames)))
        }
        run = []
    }

    private func earlySpeed() {
        guard let g = gatesMm.last, run.count >= minFrames else { return }
        if earlyRest == nil {
            let t0 = clock.times(for: runBefore.map(\.frame) + [run[0].frame])
            earlyRest = restPoint(runBefore, first: run[0].frame, times: t0)
            if earlyRest == nil { earlyDone = true; return }   // no rest point: the result will not be timed either
        }
        guard let p0 = earlyRest else { return }
        let d = run.map { simd_length($0.p - p0) }
        guard let dl = d.last, dl >= g else { return }
        let t = clock.times(for: run.map(\.frame))
        guard let tc = crossing(run, d, t, g: g), let tNow = t[run.last!.frame],
              tNow >= tc + max(fitHalfS, crossHalfS) + 0.02 else { return }
        earlyDone = true
        if let v = speedFit(run, d, t, at: tc) { onLastGateSpeed?(v, tc) }
    }

    /// Time the distance first reaches g (linear between frames, then smoothed); nil if it does not.
    private func crossing(_ r: [(frame: Int, p: P2)], _ d: [Double], _ t: [Int: Double], g: Double) -> Double? {
        for j in 0..<(d.count - 1) where d[j] < g && d[j + 1] >= g {
            guard let a = t[r[j].frame], let b = t[r[j + 1].frame] else { return nil }
            let tl = a + (g - d[j]) / (d[j + 1] - d[j]) * (b - a)
            return smoothCrossing(r, d, t, g: g, tl: tl)
        }
        return nil
    }

    /// Speed (m/s) at time tc: slope of a quadratic of distance vs time over +/- fitHalfS.
    private func speedFit(_ r: [(frame: Int, p: P2)], _ d: [Double], _ t: [Int: Double], at tc: Double) -> Double? {
        var xs: [Double] = [], ys: [Double] = []
        for (q, dq) in zip(r, d) { if let tq = t[q.frame], abs(tq - tc) <= fitHalfS { xs.append(tq - tc); ys.append(dq) } }
        guard xs.count >= speedMin, xs.min()! <= -fitHalfS * 0.8, xs.max()! >= fitHalfS * 0.8 else { return nil }
        var A = [[Double]](repeating: [0, 0, 0], count: 3), gv = [0.0, 0, 0]
        for (x, y) in zip(xs, ys) {
            let b = [1, x, x * x]
            for i in 0..<3 { gv[i] += b[i] * y; for j in 0..<3 { A[i][j] += b[i] * b[j] } }
        }
        return solveLinear(A, gv).map { $0[1] / 1000 }
    }

    private func flush(now: Int, force: Bool) {
        while let item = pending.first {
            if !force && now < item.need { return }
            pending.removeFirst()
            if let res = measure(item.run, before: item.before) {
                results.append(res)
                onPutt?(res)
            }
        }
    }

    /// Median contact point while the ball sat still in the `restS` before the putt; nil if not seen at rest.
    private func restPoint(_ before: [(frame: Int, p: P2)], first: Int, times t: [Int: Double]) -> P2? {
        guard let t1 = t[first] else { return nil }
        let P = before.filter { q in t[q.frame].map { t1 - $0 <= restS } ?? false }.map(\.p)
        if P.count < restMin { return nil }
        let m = P2(median(P.map(\.x)), median(P.map(\.y)))
        let near = P.filter { simd_length($0 - m) <= restTolMm }
        return near.count >= restMin ? P2(median(near.map(\.x)), median(near.map(\.y))) : nil
    }

    /// Time the distance reaches g from a quadratic of distance vs time over +/-crossHalfS around tl.
    private func smoothCrossing(_ r: [(frame: Int, p: P2)], _ d: [Double], _ t: [Int: Double], g: Double, tl: Double) -> Double {
        var xs: [Double] = [], ys: [Double] = []
        for (q, dq) in zip(r, d) { if let tq = t[q.frame], abs(tq - tl) <= crossHalfS { xs.append(tq - tl); ys.append(dq) } }
        guard xs.count >= crossMin, xs.min()! <= -0.5 * crossHalfS, xs.max()! >= 0.5 * crossHalfS else { return tl }
        var A = [[Double]](repeating: [0, 0, 0], count: 3), b = [0.0, 0, 0]
        for (x, y) in zip(xs, ys) {
            let u = [1, x, x * x]
            for i in 0..<3 { b[i] += u[i] * y; for j in 0..<3 { A[i][j] += u[i] * u[j] } }
        }
        guard let c = solveLinear(A, b) else { return tl }
        // c0 + c1 x + c2 x^2 = g: the real root nearest 0
        let a2 = c[2], a1 = c[1], a0 = c[0] - g
        var roots: [Double] = []
        if abs(a2) < 1e-12 {
            if abs(a1) > 1e-12 { roots = [-a0 / a1] }
        } else {
            let disc = a1 * a1 - 4 * a2 * a0
            if disc >= 0 { let s = disc.squareRoot(); roots = [(-a1 + s) / (2 * a2), (-a1 - s) / (2 * a2)] }
        }
        guard let x = roots.min(by: { abs($0) < abs($1) }), abs(x) <= crossHalfS else { return tl }
        return tl + x
    }

    private func measure(_ r: [(frame: Int, p: P2)], before: [(frame: Int, p: P2)]) -> GateResult? {
        let t = clock.times(for: before.map(\.frame) + r.map(\.frame))
        guard let p0 = restPoint(before, first: r[0].frame, times: t) else { return nil }
        let d = r.map { simd_length($0.p - p0) }
        let last = r.last!.frame
        let tail = history.filter { $0.frame > last && $0.frame <= last + tailFrames }.map { simd_length($0.p - p0) }
        guard let dRun = d.max() else { return nil }
        let dmax = max(dRun, tail.max() ?? 0)
        guard dRun >= minTravelMm else { return nil }  // as gates.putts: the moving run only
        if let f = forward, let k = d.firstIndex(of: dRun), simd_dot(r[k].p - p0, f) <= 0 { return nil }
        var cross: [Double: Double] = [:]
        for g in gatesMm { cross[g] = crossing(r, d, t, g: g) }
        func speed(at g: Double) -> Double? { cross[g].flatMap { speedFit(r, d, t, at: $0) } }
        let v1 = gatesMm.first.flatMap { speed(at: $0) }
        let nearStop = gatesMm.last.map { cross[$0] != nil && dmax < $0 + pastLastMm } ?? false
        var between: Double?
        if gatesMm.count >= 2, !nearStop, let a = cross[gatesMm[0]], let b = cross[gatesMm[1]] { between = b - a }
        // at 3 ft, where firm putts roll; only on timed putts (a ball stopping near the gate would bend the fit)
        let v2 = between != nil ? speed(at: gatesMm[1]) : nil
        return GateResult(firstFrame: r.first!.frame, lastFrame: r.last!.frame, startMm: p0, gatesMm: gatesMm,
                          crossings: cross, timeBetween: between, speedAtFirst: v1, speedAtSecond: v2, travelMm: dmax,
                          stoppedNearLast: nearStop)
    }
}
