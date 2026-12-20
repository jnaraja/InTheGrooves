// Mat-wide calibration from card stops: Swift port of lab/matcal.py (Milestone 3 method, ported in Milestone 6).
//
//   pixel --(lens bending k1, k2; centre at the picture's middle; focal fPx fixed)--> straightened pixel
//         --(one homography H)--> mat plane, millimetres
//
// Unknowns: k1, k2, H (8), and each stop's position and turn on the mat (the first stop is the origin). Fitted
// together by Levenberg-Marquardt with a numeric Jacobian, the same steps and scales as the Python fit.
// The JSON written and read here uses the Python matcal.json keys, so either side can read the other's file.
import Foundation
import simd

public typealias P2 = SIMD2<Double>

/// The printed card: four AprilTag 36h11 tags. Corners in card mm, OpenCV aruco order (TL, TR, BR, BL as printed).
public struct CardGeometry {
    public let corners: [Int: [P2]]

    public init(tagSizeM: Double, tagCentresM: [Int: (Double, Double)]) {
        let s = tagSizeM * 1000 / 2
        var c: [Int: [P2]] = [:]
        for (id, (x, y)) in tagCentresM {
            let cx = x * 1000, cy = y * 1000
            c[id] = [P2(cx - s, cy - s), P2(cx + s, cy - s), P2(cx + s, cy + s), P2(cx - s, cy + s)]
        }
        corners = c
    }

    /// calibration/card-v1.json: 50 mm tags at (0, 0), (140, 0), (0, 190), (140, 190) mm.
    public static let v1 = CardGeometry(tagSizeM: 0.05, tagCentresM: [0: (0, 0), 1: (0.14, 0), 2: (0, 0.19), 3: (0.14, 0.19)])

    /// Reads a card JSON in the calibration/card-v1.json format.
    public static func load(_ url: URL) throws -> CardGeometry {
        struct Spec: Decodable { let tag_size_m: Double; let tag_centres_m: [String: [Double]] }
        let s = try JSONDecoder().decode(Spec.self, from: Data(contentsOf: url))
        var c: [Int: (Double, Double)] = [:]
        for (k, v) in s.tag_centres_m { if let id = Int(k), v.count == 2 { c[id] = (v[0], v[1]) } }
        return CardGeometry(tagSizeM: s.tag_size_m, tagCentresM: c)
    }

    public func model(_ ids: [Int]) -> [P2] { ids.flatMap { corners[$0]! } }
}

/// One still card position: tag ids (sorted) and their corners in pixels (4 per tag, in id order).
public struct CardStop {
    public let frame: Int
    public let ids: [Int]
    public let pixels: [P2]

    public init(frame: Int, ids: [Int], pixels: [P2]) { self.frame = frame; self.ids = ids; self.pixels = pixels }

    /// matcal.collect_stops' stop logic: samples (every Nth frame, all four card tags seen) whose card centre stays
    /// within stillPx of the previous sample form a stop; each stop is the per-corner median of its samples.
    public static func fromSamples(_ samples: [(frame: Int, tags: [Int: [P2]])], every: Int = 15,
                                   stillPx: Double = 2.0, minSamples: Int = 6) -> [CardStop] {
        guard !samples.isEmpty else { return [] }
        func centre(_ t: [Int: [P2]]) -> P2 {
            let cs = t.values.map { $0.reduce(P2(0, 0), +) / Double($0.count) }
            return cs.reduce(P2(0, 0), +) / Double(cs.count)
        }
        var stops: [CardStop] = []
        var run = [samples[0]]
        func close() {
            guard run.count >= minSamples else { return }
            let ids = run[0].tags.keys.sorted()
            var px: [P2] = []
            for id in ids {
                for k in 0..<4 {
                    let xs = run.map { $0.tags[id]![k].x }, ys = run.map { $0.tags[id]![k].y }
                    px.append(P2(median(xs), median(ys)))
                }
            }
            stops.append(CardStop(frame: run[run.count / 2].frame, ids: ids, pixels: px))
        }
        for s in samples.dropFirst() {
            if simd_length(centre(s.tags) - centre(run.last!.tags)) < stillPx && s.frame - run.last!.frame == every {
                run.append(s)
            } else {
                close(); run = [s]
            }
        }
        close()
        return stops
    }
}

/// numpy's median (mean of the two middle values for an even count).
func median(_ v: [Double]) -> Double {
    let s = v.sorted(), n = s.count
    return n % 2 == 1 ? s[n / 2] : (s[n / 2 - 1] + s[n / 2]) / 2
}

public struct MatCalibration: Codable {
    public var k1: Double
    public var k2: Double
    public var H: [[Double]]
    public var fPx: Double
    public var size: [Int]
    public var rmsMm: Double
    public var maxMm: Double
    public var stops: Int
    public var poses: [[Double]]
    public var sourceClip: String?
    public var cameraHeightMm: Double?
    public var belowCameraMm: [Double]?
    public var belowCameraPx: [Double]?
    public var stopPxRange: [Double]?

    enum CodingKeys: String, CodingKey {
        case k1, k2, H, size, stops, poses
        case fPx = "f_px", rmsMm = "rms_mm", maxMm = "max_mm", sourceClip = "source_clip"
        case cameraHeightMm = "camera_height_mm", belowCameraMm = "below_camera_mm"
        case belowCameraPx = "below_camera_px", stopPxRange = "stop_px_range"
    }

    public static let defaultFocalPx = 1640.0  // OBSBOT 1080p guess, as matcal.F_PX

    public static func load(_ url: URL) throws -> MatCalibration {
        try JSONDecoder().decode(MatCalibration.self, from: Data(contentsOf: url))
    }

    public func write(_ url: URL) throws {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try e.encode(self).write(to: url)
    }

    var lens: Lens { Lens(k1: k1, k2: k2, f: fPx, cx: Double(size[0] - 1) / 2, cy: Double(size[1] - 1) / 2) }
    var homography: Mat3 { Mat3(H.flatMap { $0 }) }

    /// Pixels -> mat millimetres in the fit's frame (origin and axes of the first card stop).
    public func pixelsToMatMm(_ p: P2) -> P2 { homography.apply(lens.undistort(p)) }

    // MARK: fit

    /// Levenberg-Marquardt, the same as matcal.fit (numeric forward-difference Jacobian, same step scales).
    public static func fit(stops: [CardStop], width: Int, height: Int, card: CardGeometry = .v1,
                           fPx: Double = defaultFocalPx, iters: Int = 50, bend: Bool = true) -> MatCalibration {
        precondition(stops.count >= 2, "need at least two card stops")
        let models = stops.map { card.model($0.ids) }
        let cx = Double(width - 1) / 2, cy = Double(height - 1) / 2
        // start: H from the first stop alone, poses from each stop's similarity to the first stop's frame
        let H0 = Mat3.homography(from: stops[0].pixels, to: models[0]).normalized()
        var p: [Double] = [0, 0] + Array(H0.m[0..<8])
        for (s, ref) in zip(stops.dropFirst(), models.dropFirst()) {
            let m = s.pixels.map { H0.apply($0) }
            let (t, a) = similarity(from: ref, to: m)
            p += [t.x, t.y, a]
        }
        var free = [Bool](repeating: true, count: p.count)
        if !bend { free[0] = false; free[1] = false }
        var scale = [Double](repeating: 1e-3, count: p.count)
        for i in 2..<10 { scale[i] = abs(p[i]) * 1e-4 + 1e-9 }

        func residuals(_ q: [Double]) -> [Double] {
            let lens = Lens(k1: q[0], k2: q[1], f: fPx, cx: cx, cy: cy)
            let H = Mat3(Array(q[2..<10]) + [1])
            var out: [Double] = []
            out.reserveCapacity(stops.count * 32)
            for (i, s) in stops.enumerated() {
                let (x, y, a) = i == 0 ? (0.0, 0.0, 0.0) : (q[10 + 3 * (i - 1)], q[11 + 3 * (i - 1)], q[12 + 3 * (i - 1)])
                let c = cos(a), sn = sin(a)
                for (px, m) in zip(s.pixels, models[i]) {
                    let mat = H.apply(lens.undistort(px))
                    // numpy: model = card @ [[c, s], [-s, c]] + [x, y]
                    let mx = m.x * c - m.y * sn + x, my = m.x * sn + m.y * c + y
                    out.append(mat.x - mx); out.append(mat.y - my)
                }
            }
            return out
        }
        let freeIdx = free.indices.filter { free[$0] }
        var r = residuals(p)
        var lam = 1e-3
        for _ in 0..<iters {
            let n = freeIdx.count
            var J = [[Double]](repeating: [], count: n)
            for (j, idx) in freeIdx.enumerated() {
                var q = p
                q[idx] += scale[idx]
                let rq = residuals(q)
                J[j] = zip(rq, r).map { ($0 - $1) / scale[idx] }
            }
            var A = [[Double]](repeating: [Double](repeating: 0, count: n), count: n)
            var g = [Double](repeating: 0, count: n)
            for a in 0..<n {
                g[a] = dot(J[a], r)
                for b in a..<n { let v = dot(J[a], J[b]); A[a][b] = v; A[b][a] = v }
            }
            var improved = false
            var step = [Double](repeating: 0, count: n)
            for _ in 0..<10 {
                var M = A
                for a in 0..<n { M[a][a] += lam * (A[a][a] + 1e-12) }
                guard let st = solveLinear(M, g.map { -$0 }) else { lam *= 10; continue }
                step = st
                var q = p
                for (j, idx) in freeIdx.enumerated() { q[idx] += st[j] }
                let rq = residuals(q)
                if dot(rq, rq) < dot(r, r) {
                    p = q; r = rq; lam *= 0.3; improved = true
                    break
                }
                lam *= 10
            }
            if !improved || (step.map { abs($0) }.max() ?? 0) < 1e-10 { break }
        }
        var poses: [[Double]] = [[0, 0, 0]]
        for i in 1..<stops.count { poses.append([p[10 + 3 * (i - 1)], p[11 + 3 * (i - 1)], p[12 + 3 * (i - 1)]]) }
        let H = Array(p[2..<10]) + [1]
        let rms = (dot(r, r) / Double(r.count)).squareRoot()
        let allX = stops.flatMap { $0.pixels.map(\.x) }
        return MatCalibration(k1: p[0], k2: p[1], H: [Array(H[0..<3]), Array(H[3..<6]), Array(H[6..<9])], fPx: fPx,
                              size: [width, height], rmsMm: rms, maxMm: r.map { abs($0) }.max() ?? 0,
                              stops: stops.count, poses: poses, sourceClip: nil, cameraHeightMm: nil,
                              belowCameraMm: nil, belowCameraPx: nil, stopPxRange: [allX.min()!, allX.max()!])
    }

    /// Camera height above the mat (mm) and the point straight below it, as matcal.camera_over_mat: each stop's
    /// card pose is solved (lens from this fit), the mat plane passes through the card centres' mean and faces
    /// along the cards' mean normal.
    public mutating func addCameraOverMat(stops: [CardStop], card: CardGeometry = .v1) {
        let lens = self.lens
        let all = card.corners.values.flatMap { $0 }
        let mid = all.reduce(P2(0, 0), +) / Double(all.count)
        var centres: [SIMD3<Double>] = [], normals: [SIMD3<Double>] = []
        for s in stops {
            let obj = card.model(s.ids)
            let (R, t) = Pose.solvePlanar(object: obj, pixels: s.pixels, lens: lens)
            centres.append(R * SIMD3(mid.x, mid.y, 0) + t)
            let z = SIMD3(R[2, 0], R[2, 1], R[2, 2])  // third column of R (simd is column-major: R[col, row])
            normals.append(z.z > 0 ? z : -z)
        }
        let c = centres.reduce(SIMD3<Double>(0, 0, 0), +) / Double(centres.count)
        let n = simd_normalize(normals.reduce(SIMD3<Double>(0, 0, 0), +) / Double(normals.count))
        let d = simd_dot(n, c)
        let below = lens.project(d * n)
        cameraHeightMm = abs(d)
        belowCameraPx = [below.x, below.y]
        let mm = pixelsToMatMm(below)
        belowCameraMm = [mm.x, mm.y]
    }
}

// MARK: lens and small linear algebra

struct Lens {
    let k1: Double, k2: Double, f: Double, cx: Double, cy: Double

    /// OpenCV undistortPoints with P = K (iterated to convergence; matches cv2 to 1e-6 px, checked 2026-12-20).
    func undistort(_ p: P2) -> P2 {
        let x0 = (p.x - cx) / f, y0 = (p.y - cy) / f
        var x = x0, y = y0
        for _ in 0..<20 {
            let r2 = x * x + y * y
            let ic = 1 / (1 + (k2 * r2 + k1) * r2)
            let nx = x0 * ic, ny = y0 * ic
            if abs(nx - x) < 1e-12 && abs(ny - y) < 1e-12 { x = nx; y = ny; break }
            x = nx; y = ny
        }
        return P2(x * f + cx, y * f + cy)
    }

    /// Camera-frame point -> distorted pixel (OpenCV projectPoints with k1, k2 only).
    func project(_ X: SIMD3<Double>) -> P2 {
        let x = X.x / X.z, y = X.y / X.z
        let r2 = x * x + y * y
        let d = 1 + k1 * r2 + k2 * r2 * r2
        return P2(f * x * d + cx, f * y * d + cy)
    }
}

/// Row-major 3x3.
struct Mat3 {
    var m: [Double]
    init(_ m: [Double]) { precondition(m.count == 9); self.m = m }

    func apply(_ p: P2) -> P2 {
        let w = m[6] * p.x + m[7] * p.y + m[8]
        return P2((m[0] * p.x + m[1] * p.y + m[2]) / w, (m[3] * p.x + m[4] * p.y + m[5]) / w)
    }

    func normalized() -> Mat3 { Mat3(m.map { $0 / m[8] }) }

    /// Least-squares homography src -> dst with h33 = 1, on Hartley-normalised points (a starting value only).
    static func homography(from src: [P2], to dst: [P2]) -> Mat3 {
        func norm(_ pts: [P2]) -> ([P2], Mat3) {
            let c = pts.reduce(P2(0, 0), +) / Double(pts.count)
            let d = pts.map { simd_length($0 - c) }.reduce(0, +) / Double(pts.count)
            let s = 2.0.squareRoot() / max(d, 1e-12)
            return (pts.map { ($0 - c) * s }, Mat3([s, 0, -s * c.x, 0, s, -s * c.y, 0, 0, 1]))
        }
        let (a, Ta) = norm(src), (b, Tb) = norm(dst)
        var A: [[Double]] = [], y: [Double] = []
        for (p, q) in zip(a, b) {
            A.append([p.x, p.y, 1, 0, 0, 0, -p.x * q.x, -p.y * q.x]); y.append(q.x)
            A.append([0, 0, 0, p.x, p.y, 1, -p.x * q.y, -p.y * q.y]); y.append(q.y)
        }
        let n = 8
        var N = [[Double]](repeating: [Double](repeating: 0, count: n), count: n)
        var g = [Double](repeating: 0, count: n)
        for (row, v) in zip(A, y) {
            for i in 0..<n { g[i] += row[i] * v; for j in 0..<n { N[i][j] += row[i] * row[j] } }
        }
        let h = solveLinear(N, g) ?? [1, 0, 0, 0, 1, 0, 0, 0]
        let Hn = Mat3(h + [1])
        // H = Tb^-1 * Hn * Ta
        return (Tb.inverse() * Hn * Ta).normalized()
    }

    static func * (a: Mat3, b: Mat3) -> Mat3 {
        var r = [Double](repeating: 0, count: 9)
        for i in 0..<3 { for j in 0..<3 { for k in 0..<3 { r[3 * i + j] += a.m[3 * i + k] * b.m[3 * k + j] } } }
        return Mat3(r)
    }

    func inverse() -> Mat3 {
        let a = m
        let det = a[0] * (a[4] * a[8] - a[5] * a[7]) - a[1] * (a[3] * a[8] - a[5] * a[6]) + a[2] * (a[3] * a[7] - a[4] * a[6])
        let inv = [a[4] * a[8] - a[5] * a[7], a[2] * a[7] - a[1] * a[8], a[1] * a[5] - a[2] * a[4],
                   a[5] * a[6] - a[3] * a[8], a[0] * a[8] - a[2] * a[6], a[2] * a[3] - a[0] * a[5],
                   a[3] * a[7] - a[4] * a[6], a[1] * a[6] - a[0] * a[7], a[0] * a[4] - a[1] * a[3]]
        return Mat3(inv.map { $0 / det })
    }
}

/// Least-squares similarity (shift + turn + scale) from ref to m; returns the shift and the turn, as
/// cv2.estimateAffinePartial2D gives with all points inliers (a starting value only).
func similarity(from ref: [P2], to m: [P2]) -> (P2, Double) {
    let cr = ref.reduce(P2(0, 0), +) / Double(ref.count), cm = m.reduce(P2(0, 0), +) / Double(m.count)
    var a = 0.0, b = 0.0, n = 0.0
    for (r, q) in zip(ref, m) {
        let u = r - cr, v = q - cm
        a += u.x * v.x + u.y * v.y; b += u.x * v.y - u.y * v.x; n += u.x * u.x + u.y * u.y
    }
    let A = a / n, B = b / n
    let t = cm - P2(A * cr.x - B * cr.y, B * cr.x + A * cr.y)
    return (t, atan2(B, A))
}

func dot(_ a: [Double], _ b: [Double]) -> Double {
    var s = 0.0
    for i in 0..<min(a.count, b.count) { s += a[i] * b[i] }
    return s
}

/// Gaussian elimination with partial pivoting. Nil if singular.
func solveLinear(_ A: [[Double]], _ b: [Double]) -> [Double]? {
    let n = b.count
    var M = A, y = b
    for c in 0..<n {
        var piv = c
        for r in c + 1..<n where abs(M[r][c]) > abs(M[piv][c]) { piv = r }
        if abs(M[piv][c]) < 1e-300 { return nil }
        if piv != c { M.swapAt(piv, c); y.swapAt(piv, c) }
        for r in c + 1..<n {
            let f = M[r][c] / M[c][c]
            if f == 0 { continue }
            for k in c..<n { M[r][k] -= f * M[c][k] }
            y[r] -= f * y[c]
        }
    }
    var x = [Double](repeating: 0, count: n)
    for r in stride(from: n - 1, through: 0, by: -1) {
        var s = y[r]
        for k in r + 1..<n { s -= M[r][k] * x[k] }
        x[r] = s / M[r][r]
    }
    return x
}

// MARK: planar pose

enum Pose {
    /// Pose of a flat target (z = 0) from distorted pixels: start from the homography of the undistorted points,
    /// then minimise the pixel reprojection error with the lens (as cv2 solvePnP IPPE + solvePnPRefineLM).
    /// Returns R (camera <- target) and t in target units.
    static func solvePlanar(object: [P2], pixels: [P2], lens: Lens) -> (simd_double3x3, SIMD3<Double>) {
        // normalised, undistorted image points
        let norm = pixels.map { p -> P2 in
            let u = lens.undistort(p)
            return P2((u.x - lens.cx) / lens.f, (u.y - lens.cy) / lens.f)
        }
        let H = Mat3.homography(from: object, to: norm)
        let h1 = SIMD3(H.m[0], H.m[3], H.m[6]), h2 = SIMD3(H.m[1], H.m[4], H.m[7]), h3 = SIMD3(H.m[2], H.m[5], H.m[8])
        var lam = 2 / (simd_length(h1) + simd_length(h2))
        if lam * h3.z < 0 { lam = -lam }  // target in front of the camera
        var r1 = simd_normalize(lam * h1)
        var r2 = lam * h2
        r2 = simd_normalize(r2 - simd_dot(r1, r2) * r1)
        r1 = simd_normalize(r1)
        let r3 = simd_cross(r1, r2)
        var R = simd_double3x3(columns: (r1, r2, r3))
        var t = lam * h3
        // refine: rotation vector + t, Levenberg-Marquardt on pixel reprojection error
        var p = rotationVector(R) + [t.x, t.y, t.z]
        func res(_ q: [Double]) -> [Double] {
            let Rq = rotation(SIMD3(q[0], q[1], q[2])), tq = SIMD3(q[3], q[4], q[5])
            var out: [Double] = []
            for (o, px) in zip(object, pixels) {
                let pr = lens.project(Rq * SIMD3(o.x, o.y, 0) + tq)
                out.append(pr.x - px.x); out.append(pr.y - px.y)
            }
            return out
        }
        var r = res(p)
        var lm = 1e-3
        for _ in 0..<50 {
            var J = [[Double]](repeating: [], count: 6)
            for j in 0..<6 {
                var q = p
                let h = j < 3 ? 1e-7 : 1e-4
                q[j] += h
                J[j] = zip(res(q), r).map { ($0 - $1) / h }
            }
            var A = [[Double]](repeating: [Double](repeating: 0, count: 6), count: 6)
            var g = [Double](repeating: 0, count: 6)
            for a in 0..<6 { g[a] = dot(J[a], r); for b in 0..<6 { A[a][b] = dot(J[a], J[b]) } }
            var improved = false
            for _ in 0..<10 {
                var M = A
                for a in 0..<6 { M[a][a] += lm * (A[a][a] + 1e-12) }
                guard let st = solveLinear(M, g.map { -$0 }) else { lm *= 10; continue }
                let q = zip(p, st).map { $0 + $1 }
                let rq = res(q)
                if dot(rq, rq) < dot(r, r) { p = q; r = rq; lm *= 0.3; improved = true; break }
                lm *= 10
            }
            if !improved { break }
        }
        R = rotation(SIMD3(p[0], p[1], p[2]))
        t = SIMD3(p[3], p[4], p[5])
        return (R, t)
    }

    /// Rodrigues: rotation vector -> matrix.
    static func rotation(_ v: SIMD3<Double>) -> simd_double3x3 {
        let th = simd_length(v)
        if th < 1e-15 { return matrix_identity_double3x3 }
        let k = v / th
        let K = simd_double3x3(rows: [SIMD3(0, -k.z, k.y), SIMD3(k.z, 0, -k.x), SIMD3(-k.y, k.x, 0)])
        return matrix_identity_double3x3 + sin(th) * K + (1 - cos(th)) * (K * K)
    }

    /// Matrix -> rotation vector (for well-conditioned rotations, angle < pi).
    static func rotationVector(_ R: simd_double3x3) -> [Double] {
        let tr = R[0, 0] + R[1, 1] + R[2, 2]
        let th = acos(max(-1, min(1, (tr - 1) / 2)))
        if th < 1e-12 { return [0, 0, 0] }
        // R[col, row]: element (row i, col j) is R[j, i]
        let v = SIMD3(R[1, 2] - R[2, 1], R[2, 0] - R[0, 2], R[0, 1] - R[1, 0]) / (2 * sin(th))
        return [v.x * th, v.y * th, v.z * th]
    }
}
