// Steady frame times from wobbly capture timestamps: Swift port of lab/frametiming.py (Milestone 6).
//
// Finding (2026-12-19, OBSBOT 1080p60): macOS stamps frames late, never early (up to ~9.4 ms late, from USB
// delivery), on a steady beat. Best estimate of when frame k was taken: its slot on a locally fitted steady beat.
// Assumption, not measured: the camera's shutter runs on that beat.
//
// Offline: FrameTiming.steadyTimes(all stamps). Live: the same on the stamps received so far (see SteadyClock);
// a frame's time is then fitted with only the past and ~1 s of later frames.
import Foundation

public enum FrameTiming {
    /// Measured: no frame stamped more than 0.3 ms early; so a frame belongs to the last beat at or before its
    /// stamp, allowing it to be up to this share of a period early.
    static let earlyShare = 0.3

    /// Steady time for each frame (same steps as frametiming.steady_times). Returns times, slots, period.
    public static func steadyTimes(_ pts: [Double], windowS: Double = 4.0, passes: Int = 2) -> (times: [Double], slots: [Int], period: Double) {
        guard pts.count >= 3 else { return (pts, Array(0..<pts.count), pts.count == 2 ? pts[1] - pts[0] : 1) }
        var (slots, period) = assignSlots(pts)
        let half = max(2, Int((windowS / period / 2).rounded(.toNearestOrEven)))
        var out = localFit(pts, slots, half)
        for _ in 0..<passes {
            var new = zip(pts, out).enumerated().map { i, po in slots[i] + Int(floor((po.0 - po.1) / period + earlyShare)) }
            for k in 1..<new.count { new[k] = max(new[k], new[k - 1] + 1) }
            let n0 = new[0]
            new = new.map { $0 - n0 }
            if new == slots { break }
            slots = new
            out = localFit(pts, slots, half)
        }
        let (a, _) = robustLine(slots.map(Double.init), pts)
        return (out, slots, a)
    }

    /// Whole-number beat slot of each frame, so a missed frame leaves a gap instead of shifting the rest.
    static func assignSlots(_ pts: [Double], half: Int = 10) -> ([Int], Double) {
        let n = pts.count
        let diffs = zip(pts.dropFirst(), pts).map { $0 - $1 }
        let period = median(diffs)
        let r = (0..<n).map { pts[$0] - pts[0] - period * Double($0) }
        let rm = runningMedian(r, half)
        let jumps = zip(rm.dropFirst(), rm).map { $0 - $1 }
        var extra = [Int](repeating: 0, count: n - 1)
        let hot = jumps.indices.filter { jumps[$0] > 0.1 * period }
        var groups: [[Int]] = []
        for h in hot {
            if let last = groups.last?.last, h - last <= half { groups[groups.count - 1].append(h) } else { groups.append([h]) }
        }
        for g in groups {
            let before = Array(r[max(0, g[0] - half)...g[0]])
            let aLo = g.last! + 1, aHi = min(n, g.last! + 2 + half)
            guard aLo < aHi else { continue }
            let after = Array(r[aLo..<aHi])
            let size = Int(((median(after) - median(before)) / period).rounded(.toNearestOrEven))
            if size <= 0 { continue }
            let w0 = max(0, g[0] - half), w1 = min(n, g.last! + 2 + half)
            var best: (Double, Int)?
            let pLo = max(w0, g[0] - 2), pHi = min(w1 - 1, g.last! + 3)
            if pLo >= pHi { continue }
            for p in pLo..<pHi {
                let s = (w0..<w1).map { Double($0 - w0) + Double(size) * ($0 > p ? 1 : 0) }
                let y = Array(pts[w0..<w1])
                let (a, b) = lineFit(s, y)
                let cost = zip(s, y).map { abs($1 - (a * $0 + b)) }.reduce(0, +)
                if best == nil || cost < best!.0 { best = (cost, p) }
            }
            if let b = best { extra[b.1] += size }
        }
        var slots = [Int](repeating: 0, count: n)
        var acc = 0
        for i in 0..<n {
            if i > 0 { acc += extra[i - 1] }
            slots[i] = i + acc
        }
        return (slots, period)
    }

    /// numpy edge-padded running median over 2 * half + 1 values.
    static func runningMedian(_ x: [Double], _ half: Int) -> [Double] {
        let n = x.count
        return (0..<n).map { i in
            var w: [Double] = []
            w.reserveCapacity(2 * half + 1)
            for j in (i - half)...(i + half) { w.append(x[min(max(j, 0), n - 1)]) }
            return median(w)
        }
    }

    static func lineFit(_ x: [Double], _ y: [Double]) -> (Double, Double) {
        let n = Double(x.count)
        let mx = x.reduce(0, +) / n, my = y.reduce(0, +) / n
        var sxy = 0.0, sxx = 0.0
        for (a, b) in zip(x, y) { sxy += (a - mx) * (b - my); sxx += (a - mx) * (a - mx) }
        let a = sxx > 0 ? sxy / sxx : 0
        return (a, my - a * mx)
    }

    /// Least squares line, then refit dropping points beyond 3 robust sd (late USB deliveries).
    static func robustLine(_ x: [Double], _ y: [Double], iters: Int = 4) -> (Double, Double) {
        var keep = [Bool](repeating: true, count: x.count)
        var a = 0.0, b = 0.0
        for _ in 0..<iters {
            let xs = x.indices.filter { keep[$0] }
            (a, b) = lineFit(xs.map { x[$0] }, xs.map { y[$0] })
            let r = x.indices.map { y[$0] - (a * x[$0] + b) }
            var s = 1.4826 * median(xs.map { abs(r[$0]) })
            if s == 0 { s = 1e-9 }
            let new = r.map { abs($0) <= 3 * s }
            if new.filter({ $0 }).count < 3 || new == keep { break }
            keep = new
        }
        return (a, b)
    }

    /// Robust line of time against slot over frames within +/- half slots, one fit per block of frames.
    static func localFit(_ pts: [Double], _ slots: [Int], _ half: Int) -> [Double] {
        var out = [Double](repeating: 0, count: pts.count)
        let block = max(1, half / 8)
        var start = 0
        // slots rise, so the frames within +/- half of a centre are a contiguous range: find it by moving bounds
        var lo = 0, hi = 0
        while start < pts.count {
            let stop = min(pts.count, start + block)
            let centre = slots[(start + stop - 1) / 2]
            while lo < slots.count && slots[lo] < centre - half { lo += 1 }
            while hi < slots.count && slots[hi] <= centre + half { hi += 1 }
            let (a, b) = robustLine((lo..<hi).map { Double(slots[$0]) }, Array(pts[lo..<hi]))
            for i in start..<stop { out[i] = a * Double(slots[i]) + b }
            start = stop
        }
        return out
    }
}

/// Live steady times: keeps the recent stamps and answers "when was frame k taken?" from the frames so far.
public final class SteadyClock {
    public let historyS: Double
    private var frames: [Int] = []
    private var pts: [Double] = []

    public init(historyS: Double = 20) { self.historyS = historyS }

    /// Call for every frame, in order, with its index and capture stamp.
    public func add(frame: Int, pts t: Double) {
        frames.append(frame); pts.append(t)
        if let first = pts.first, t - first > historyS * 1.5 {
            let cut = pts.firstIndex { t - $0 <= historyS } ?? 0
            frames.removeFirst(cut); pts.removeFirst(cut)
        }
    }

    /// Steady times for the requested frames, fitted on the history held now. Nil for frames no longer held.
    public func times(for wanted: [Int]) -> [Int: Double] {
        guard !pts.isEmpty else { return [:] }
        let st = FrameTiming.steadyTimes(pts).times
        var idx: [Int: Int] = [:]
        for (i, f) in frames.enumerated() { idx[f] = i }
        var out: [Int: Double] = [:]
        for f in wanted { if let i = idx[f] { out[f] = st[i] } }
        return out
    }
}
