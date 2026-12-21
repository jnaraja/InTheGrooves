// Putt timing over the painted foot lines (Milestone 6): the Swift form of the checked Python method
// (lab/iphone_check, lab/speed_at_line.py) with the rough ball-finder centre, which timed the 7 validated putts
// within 0.8% of iPhone slow motion (lab/iphone_check/rough_vs_fit.py).
//
//   ball centre (BallFinder) --(MatCalibration + ball-height correction)--> contact point on the mat (mm)
//   foot lines found in a clean picture of the mat (FootLineFinder, port of lab/matmarks.find_marks)
//   a putt = a run of frames moving > 2 mm/frame (gaps up to 3 frames) heading from 9' toward 5'
//   crossing time of each foot line from the steady frame times; speed at 8' from a quadratic over +/-0.15 s
import Foundation
import simd

public let ballRadiusMm = 42.67 / 2

extension MatCalibration {
    /// Ball image centre -> contact point on the mat (mm), as ballmm.ball_on_mat_mm.
    public func ballOnMatMm(_ px: P2) -> P2? {
        guard let h = cameraHeightMm, let b = belowCameraMm else { return nil }
        let q = pixelsToMatMm(px), below = P2(b[0], b[1])
        return below + (q - below) * ((h - ballRadiusMm) / h)
    }
}

// MARK: foot lines

public struct FootMark {
    public var xMid: Double, yMid: Double
    public var top: P2, bottom: P2
}

public struct FootLine {
    public let feet: Int
    public let mark: FootMark
    /// Ends of the line on the mat (mm): through the top and bottom tick centres.
    public let topMm: P2, bottomMm: P2
}

public enum FootLineFinder {
    /// Per-pixel median of frames (numpy median, then truncated to 8 bits as .astype(uint8)).
    public static func cleanMat(_ frames: [GrayImage]) -> GrayImage {
        let w = frames[0].width, h = frames[0].height, n = frames.count
        var out = [UInt8](repeating: 0, count: w * h)
        var v = [UInt8](repeating: 0, count: n)
        for i in 0..<(w * h) {
            for k in 0..<n { v[k] = frames[k].pixels[i] }
            v.sort()
            out[i] = n % 2 == 1 ? v[n / 2] : UInt8((Int(v[n / 2 - 1]) + Int(v[n / 2])) / 2)
        }
        return GrayImage(width: w, height: h, pixels: out)
    }

    /// Port of matmarks.find_marks: foot-mark lines inside the mat area, left to right.
    public static func find(_ gray: GrayImage, roi: PixelRect, tickShare: Double = 0.17) -> [FootMark] {
        let x0 = roi.x, y0 = roi.y, w = roi.width, h = roi.height
        let sub = gray.crop(x: x0, y: y0, width: w, height: h).pixels
        let k = max(15, Int(Double(h) * 0.15)) | 1
        let bg = dilate(erode(sub, w, h, kw: k, kh: k), w, h, kw: k, kh: k)
        var tophat = [UInt8](repeating: 0, count: w * h)
        var hist = [Int](repeating: 0, count: 256)
        for i in 0..<(w * h) { let v = sub[i] > bg[i] ? sub[i] - bg[i] : 0; tophat[i] = v; hist[Int(v)] += 1 }
        let t = otsu(hist, w * h)
        let white = tophat.map { Int($0) > t ? UInt8(255) : 0 }
        let L = max(9, Int(Double(h) * tickShare))
        let vertical = dilate(erode(white, w, h, kw: 1, kh: L), w, h, kw: 1, kh: L)
        let comps = components8(vertical, w, h)
        struct Tick { var x: Double, y: Double }
        var ticks: [Tick] = []
        for c in comps {
            let bw = c.maxX - c.minX + 1, bh = c.maxY - c.minY + 1
            if Double(bh) > Double(h) * 0.35 || Double(bw) > Double(h) * 0.04 { continue }
            var sw = 0.0, sx = 0.0, sy = 0.0
            for (px, py) in c.pixels { let wt = Double(tophat[py * w + px]); sw += wt; sx += wt * Double(px); sy += wt * Double(py) }
            if sw == 0 { continue }
            ticks.append(Tick(x: sx / sw + Double(x0), y: sy / sw + Double(y0)))
        }
        let pairPx = Double(h) * 0.1
        let midY = Double(y0) + Double(h) / 2
        let upper = ticks.filter { $0.y < midY }.sorted { $0.x < $1.x }
        let lower = ticks.filter { $0.y >= midY }.sorted { $0.x < $1.x }
        var pairs: [(Double, Int, Int)] = []
        for (i, u) in upper.enumerated() { for (j, l) in lower.enumerated() { pairs.append((abs(l.x - u.x), i, j)) } }
        pairs.sort { ($0.0, $0.1, $0.2) < ($1.0, $1.1, $1.2) }
        var usedU = Set<Int>(), usedL = Set<Int>(), chosen: [(Tick, Tick)] = []
        for (d, i, j) in pairs where d <= pairPx && !usedU.contains(i) && !usedL.contains(j) {
            usedU.insert(i); usedL.insert(j); chosen.append((upper[i], lower[j]))
        }
        return chosen.sorted { $0.0.x < $1.0.x }.map { u, l in
            let t = (midY - u.y) / (l.y - u.y)
            return FootMark(xMid: u.x + t * (l.x - u.x), yMid: midY, top: P2(u.x, u.y), bottom: P2(l.x, l.y))
        }
    }

    /// Names the marks in feet: the leftmost is 9' if it lies within 150 px of the picture's left edge, else 8'
    /// (the current mount: 9' on the left). Maps them onto the mat with the calibration.
    /// `firstFeet` names the leftmost mark directly (the live readout asks the user; the 150 px guess failed at
    /// the 2026-12-21 mount, where 9' sits at ~135-160 px).
    public static func footLines(_ marks: [FootMark], cal: MatCalibration, firstFeet: Int? = nil) -> [FootLine] {
        guard let first = marks.first else { return [] }
        let firstFt = firstFeet ?? (first.xMid < 150 ? 9 : 8)
        return marks.enumerated().map { i, m in
            FootLine(feet: firstFt - i, mark: m, topMm: cal.pixelsToMatMm(m.top), bottomMm: cal.pixelsToMatMm(m.bottom))
        }
    }

    // OpenCV morphology with a rectangular kernel; pixels outside the image are ignored (default border).
    static func erode(_ a: [UInt8], _ w: Int, _ h: Int, kw: Int, kh: Int) -> [UInt8] { minMax(a, w, h, kw, kh, isMin: true) }
    static func dilate(_ a: [UInt8], _ w: Int, _ h: Int, kw: Int, kh: Int) -> [UInt8] { minMax(a, w, h, kw, kh, isMin: false) }

    static func minMax(_ a: [UInt8], _ w: Int, _ h: Int, _ kw: Int, _ kh: Int, isMin: Bool) -> [UInt8] {
        // separable; anchor at the kernel centre
        let ax = kw / 2, ay = kh / 2
        var tmp = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                var v: UInt8 = isMin ? 255 : 0
                for xx in max(0, x - ax)...min(w - 1, x - ax + kw - 1) {
                    let p = a[y * w + xx]
                    v = isMin ? min(v, p) : max(v, p)
                }
                tmp[y * w + x] = v
            }
        }
        var out = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                var v: UInt8 = isMin ? 255 : 0
                for yy in max(0, y - ay)...min(h - 1, y - ay + kh - 1) {
                    let p = tmp[yy * w + x]
                    v = isMin ? min(v, p) : max(v, p)
                }
                out[y * w + x] = v
            }
        }
        return out
    }

    /// OpenCV's Otsu threshold on an 8-bit histogram.
    static func otsu(_ hist: [Int], _ total: Int) -> Int {
        let N = Double(total)
        var mu = 0.0
        for i in 0..<256 { mu += Double(i) * Double(hist[i]) }
        mu /= N
        var q1 = 0.0, mu1 = 0.0, maxSigma = 0.0, maxVal = 0
        let eps = Double(Float.ulpOfOne)
        for i in 0..<256 {
            let p = Double(hist[i]) / N
            mu1 *= q1
            q1 += p
            let q2 = 1 - q1
            if min(q1, q2) < eps || max(q1, q2) > 1 - eps { continue }
            mu1 = (mu1 + Double(i) * p) / q1
            let mu2 = (mu - q1 * mu1) / q2
            let sigma = q1 * q2 * (mu1 - mu2) * (mu1 - mu2)
            if sigma > maxSigma { maxSigma = sigma; maxVal = i }
        }
        return maxVal
    }

    struct Comp { var minX: Int, maxX: Int, minY: Int, maxY: Int; var pixels: [(Int, Int)] }

    /// 8-connected components of non-zero pixels.
    static func components8(_ a: [UInt8], _ w: Int, _ h: Int) -> [Comp] {
        var seen = [Bool](repeating: false, count: w * h)
        var out: [Comp] = []
        var stack: [Int] = []
        for start in 0..<(w * h) where a[start] != 0 && !seen[start] {
            var c = Comp(minX: w, maxX: -1, minY: h, maxY: -1, pixels: [])
            seen[start] = true; stack.append(start)
            while let i = stack.popLast() {
                let x = i % w, y = i / w
                c.pixels.append((x, y))
                c.minX = min(c.minX, x); c.maxX = max(c.maxX, x); c.minY = min(c.minY, y); c.maxY = max(c.maxY, y)
                for dy in -1...1 {
                    for dx in -1...1 where dx != 0 || dy != 0 {
                        let nx = x + dx, ny = y + dy
                        if nx < 0 || ny < 0 || nx >= w || ny >= h { continue }
                        let j = ny * w + nx
                        if a[j] != 0 && !seen[j] { seen[j] = true; stack.append(j) }
                    }
                }
            }
            out.append(c)
        }
        return out
    }
}

// MARK: putts

public struct PuttResult {
    public let firstFrame: Int, lastFrame: Int
    /// Steady times (s, camera clock) when the ball's contact point crossed each foot line, by feet.
    public let crossings: [Int: Double]
    /// 8'->6' travel time (s): measured (the stretch checked against iPhone slow motion).
    public let time8to6: Double?
    /// Speed as the ball crosses 8' (m/s): measured.
    public let speedAt8: Double?
}

/// Feeds one frame at a time (in order); reports each putt once it has passed 6' and 2 s more of frames exist
/// (the look-ahead the steady frame times need, frametiming_parity 2026-12-20), or when the run ends.
public final class PuttTracker {
    public let cal: MatCalibration
    public let lines: [FootLine]
    public var movingMm = 2.0
    public var maxGap = 3
    public var minFrames = 6
    public var minAlongMm = 300.0
    public var lookAheadFrames = 120
    public var fitHalfS = 0.15
    public let clock: SteadyClock
    private let along: P2
    private var run: [(frame: Int, p: P2)] = []
    private var last: (frame: Int, p: P2)?
    private var pending: [[(frame: Int, p: P2)]] = []
    public private(set) var results: [PuttResult] = []
    public var onPutt: ((PuttResult) -> Void)?

    public init(cal: MatCalibration, lines: [FootLine], clock: SteadyClock = SteadyClock(historyS: 20)) {
        self.cal = cal; self.lines = lines; self.clock = clock
        let a = (lines.last!.topMm + lines.last!.bottomMm) / 2 - (lines.first!.topMm + lines.first!.bottomMm) / 2
        along = simd_normalize(a)
    }

    /// One frame: its index, capture stamp and the ball's image centre (nil if not found).
    public func add(frame: Int, pts: Double, ball: P2?) {
        clock.add(frame: frame, pts: pts)
        if let c = ball, let p = cal.ballOnMatMm(c) {
            if let l = last {
                let df = frame - l.frame
                if df <= maxGap && simd_length(p - l.p) / Double(df) > movingMm {
                    if run.isEmpty { run.append(l) }
                    run.append((frame, p))
                } else {
                    closeRun()
                }
            }
            last = (frame, p)
        } else if let l = last, frame - l.frame > maxGap {
            closeRun()
        }
        flush(now: frame, force: false)
    }

    /// Call at the end of a clip: reports what is left with the frames held.
    public func finish(lastFrame: Int) { closeRun(); flush(now: lastFrame, force: true) }

    private func closeRun() {
        if run.count >= minFrames, simd_dot(run.last!.p - run.first!.p, along) >= minAlongMm { pending.append(run) }
        run = []
    }

    private func flush(now: Int, force: Bool) {
        while let r = pending.first {
            let cr = crossingFrames(r)
            let need = (cr[6].map { $0 + 1 } ?? r.last!.frame) + lookAheadFrames
            if !force && now < need { return }
            pending.removeFirst()
            let res = measure(r)
            results.append(res)
            onPutt?(res)
        }
    }

    private func signed(_ p: P2, _ ln: FootLine) -> Double {
        let u = simd_normalize(ln.bottomMm - ln.topMm)
        var n = P2(u.y, -u.x)
        if simd_dot(n, along) < 0 { n = -n }
        return simd_dot(p - ln.topMm, n)
    }

    /// For each foot line, the run index j where the contact point first goes from behind to on/past it.
    private func crossingIndex(_ r: [(frame: Int, p: P2)]) -> [Int: (Int, Double)] {
        var out: [Int: (Int, Double)] = [:]
        for ln in lines {
            let s = r.map { signed($0.p, ln) }
            for j in 0..<(s.count - 1) where s[j] < 0 && s[j + 1] >= 0 {
                out[ln.feet] = (j, -s[j] / (s[j + 1] - s[j])); break
            }
        }
        return out
    }

    private func crossingFrames(_ r: [(frame: Int, p: P2)]) -> [Int: Int] {
        crossingIndex(r).mapValues { r[$0.0 + 1].frame }
    }

    private func measure(_ r: [(frame: Int, p: P2)]) -> PuttResult {
        let t = clock.times(for: r.map(\.frame))
        let ci = crossingIndex(r)
        var crossings: [Int: Double] = [:]
        for (ft, (j, f)) in ci {
            guard let a = t[r[j].frame], let b = t[r[j + 1].frame] else { continue }
            crossings[ft] = a + f * (b - a)
        }
        var v8: Double?
        if let tc = crossings[8], let ln = lines.first(where: { $0.feet == 8 }) {
            var xs: [Double] = [], ys: [Double] = []
            for q in r { if let tq = t[q.frame], abs(tq - tc) <= fitHalfS { xs.append(tq - tc); ys.append(signed(q.p, ln)) } }
            if xs.count >= 10, xs.min()! <= -fitHalfS * 0.8, xs.max()! >= fitHalfS * 0.8 {
                // quadratic least squares: s = c0 + c1 t + c2 t^2; speed = c1
                var A = [[Double]](repeating: [0, 0, 0], count: 3), g = [0.0, 0, 0]
                for (x, y) in zip(xs, ys) {
                    let b = [1, x, x * x]
                    for i in 0..<3 { g[i] += b[i] * y; for j in 0..<3 { A[i][j] += b[i] * b[j] } }
                }
                if let c = solveLinear(A, g) { v8 = c[1] / 1000 }
            }
        }
        let dt = (crossings[8] != nil && crossings[6] != nil) ? crossings[6]! - crossings[8]! : nil
        return PuttResult(firstFrame: r.first!.frame, lastFrame: r.last!.frame, crossings: crossings, time8to6: dt, speedAt8: v8)
    }
}

/// Follows the ball frame to frame: a small window around where it should be, the full search when lost.
public struct BallFollower {
    public var window = 320
    public var roi: PixelRect
    public var params = BallFinderParams()
    private var last: P2?
    private var velocity = P2(0, 0)

    public init(roi: PixelRect) { self.roi = roi }

    /// True while it has a ball to follow (the next search uses the small window).
    public var isFollowing: Bool { last != nil }

    public mutating func find(in gray: GrayImage) -> BallCandidate? {
        if let l = last {
            let c = l + velocity
            // The finder crops its window plus a margin; put that crop's origin on the full search's crop origin
            // plus a multiple of 8, so its 1/2 and 1/8 grids line up with the full search's.
            let m = Int(BallFinderParams().maxDiameterPx / 2)
            let fx = max(0, roi.x - m), fy = max(0, roi.y - m)
            func aligned(_ want: Int, _ f: Int) -> Int { f + Int(floor(Double(want - m - f) / 8)) * 8 + m }
            let x0 = max(roi.x, aligned(max(roi.x, min(roi.x + roi.width - window, Int(c.x) - window / 2)), fx))
            let y0 = max(roi.y, aligned(max(roi.y, min(roi.y + roi.height - window, Int(c.y) - window / 2)), fy))
            let r = PixelRect(x: x0, y: y0, width: min(window, roi.x + roi.width - x0), height: min(window, roi.y + roi.height - y0))
            if let b = BallFinder.find(in: gray, params: params, roi: r).first {
                velocity = P2(b.x, b.y) - l; last = P2(b.x, b.y); return b
            }
        }
        let b = BallFinder.find(in: gray, params: params, roi: roi).first
        if let b { velocity = last.map { P2(b.x, b.y) - $0 } ?? P2(0, 0); last = P2(b.x, b.y) } else { last = nil; velocity = P2(0, 0) }
        return b
    }
}
