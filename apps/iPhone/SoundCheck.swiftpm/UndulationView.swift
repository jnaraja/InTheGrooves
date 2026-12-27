import GrooveCore
import SwiftUI

/// Milestone 12: Undulation, the sloped green (golfer's view). Tap the green to aim; after a putt the ball rolls on
/// the green (PuttSim) from the measured speed along the chosen aim. Game simulation: the camera does not measure the
/// putt's start line, so the ball always starts on the aim.
/// Reading aids (Jonathan's choice): a colour slope map, a grid draped over the green (heights exaggerated), and dots
/// that roll downhill.

/// Golfer's-view projection, in feet: x right, z toward the hole, y up (heights exaggerated by the caller).
struct GreenCam {
    let F: Double, D: Double, H: Double, cx: Double, horizon: Double
    init(size: CGSize) {
        D = 8; H = 4
        horizon = size.height * 0.22
        F = (size.height * 0.86 - horizon) * D / H
        cx = size.width * 0.62   // line right of centre: the small camera sits bottom-left
    }
    func p(_ x: Double, _ z: Double, _ y: Double = 0) -> CGPoint {
        let d = max(z + D, 0.05)
        return CGPoint(x: cx + F * x / d, y: horizon + F * (H - y) / d)
    }
    func scale(_ z: Double) -> Double { F / max(z + D, 0.05) }
    /// Screen point to the green (ground level), nil above the horizon.
    func ground(_ s: CGPoint) -> (x: Double, z: Double)? {
        guard s.y > horizon + 2 else { return nil }
        let d = F * H / (s.y - horizon)
        return ((s.x - cx) * d / F, d - D)
    }
}

/// The parts of the green that only change with the green, the hole, the aim or the size.
struct GreenLayout {
    static let ftPerM = 1 / 0.3048
    /// Collar width (ft).
    static let collarFt = 0.9
    let surface: GreenSurface, target: Double
    /// Realistic greens (whole green, its own outline) or classic (an ellipse around the putt).
    var realistic: Bool { surface.model == .realistic }
    /// Height exaggeration for the 2D drawing: classic greens are low, realistic ones up to ~1 m.
    var exaggeration: Double { realistic ? 2 : 6 }
    var far: Double { target + 4 }
    /// The box the green is drawn in (ft): x from -halfW to halfW, z from midZ - halfL to midZ + halfL.
    var midZ: Double { realistic ? box.midZ : far / 2 - 0.5 }
    var halfL: Double { realistic ? box.halfL : far / 2 + 2.5 }
    var halfW: Double { realistic ? box.halfW : max(5, far * 0.45) }
    /// Feet per unit of `edge` near the edge (for anti-aliasing the outline).
    var edgeScaleFt: Double { realistic ? GreenSurface.greenHalfU * Self.ftPerM : halfW }
    /// 1 on the green's edge, less inside.
    func edge(_ x: Double, _ z: Double) -> Double {
        if realistic { return surface.edgeFraction(x / Self.ftPerM, z / Self.ftPerM) }
        let u = x / halfW, v = (z - midZ) / halfL
        return (u * u + v * v).squareRoot()
    }
    /// 1 on the collar's outer edge.
    func collarEdge(_ x: Double, _ z: Double) -> Double {
        if realistic { return edge(x, z) / (1 + Self.collarFt / edgeScaleFt) }
        let u = x / (halfW + Self.collarFt), v = (z - midZ) / (halfL + Self.collarFt)
        return (u * u + v * v).squareRoot()
    }
    func onGreen(_ x: Double, _ z: Double) -> Bool { edge(x, z) <= 1 }
    /// The area around the putt (the classic ellipse): flow dots stay here, where the ball rolls.
    var puttMidZ: Double { far / 2 - 0.5 }
    var puttHalfL: Double { far / 2 + 2.5 }
    var puttHalfW: Double { max(5, far * 0.45) }
    func inPuttArea(_ x: Double, _ z: Double) -> Bool {
        let u = x / puttHalfW, v = (z - puttMidZ) / puttHalfL
        return u * u + v * v <= 1
    }
    /// A point on the green's edge (ft), angle `a` around the hole (classic: around the ellipse's middle).
    func outlinePoint(_ a: Double, beyondFt: Double = 0) -> (Double, Double) {
        if realistic {
            let d = surface.edgeDistance(fromX: 0, z: target / Self.ftPerM, angle: a, beyond: beyondFt / Self.ftPerM)
            return (d * cos(a) * Self.ftPerM, target + d * sin(a) * Self.ftPerM)
        }
        return ((halfW + beyondFt) * cos(a), midZ + (halfL + beyondFt) * sin(a))
    }
    private struct Box { let halfW, midZ, halfL: Double }
    private static var boxes: [String: Box] = [:]
    private static let lock = NSLock()
    /// Realistic: the box around the green's outline (+ collar), found once per green and hole.
    private var box: Box {
        let key = "\(surface.seed)-\(surface.severity.rawValue)-\(surface.holeM)-\(target)"
        Self.lock.lock(); defer { Self.lock.unlock() }
        if let b = Self.boxes[key] { return b }
        var x1 = 0.0, z0 = Double.infinity, z1 = -Double.infinity
        for i in 0..<128 {
            let a = Double(i) / 128 * 2 * .pi, d = surface.edgeDistance(fromX: 0, z: target / Self.ftPerM, angle: a)
            let x = d * cos(a) * Self.ftPerM, z = target + d * sin(a) * Self.ftPerM
            x1 = max(x1, abs(x)); z0 = min(z0, z); z1 = max(z1, z)
        }
        let c = Self.collarFt + 0.5
        let b = Box(halfW: x1 + c, midZ: (z0 + z1) / 2, halfL: (z1 - z0) / 2 + c)
        Self.boxes[key] = b
        return b
    }
    /// Height in feet, exaggerated for drawing.
    func y(_ x: Double, _ z: Double) -> Double {
        surface.height(x / Self.ftPerM, z / Self.ftPerM) * Self.ftPerM * exaggeration
    }
    func slope(_ x: Double, _ z: Double) -> Double { surface.slopePercent(x / Self.ftPerM, z / Self.ftPerM) }
    /// Downhill direction (unit, in x/z) and slope %.
    func downhill(_ x: Double, _ z: Double) -> (Double, Double, Double) {
        let g = surface.gradient(x / Self.ftPerM, z / Self.ftPerM)
        let n = (g.0 * g.0 + g.1 * g.1).squareRoot()
        return n > 1e-9 ? (-g.0 / n, -g.1 / n, 100 * n) : (0, 0, 0)
    }
}

/// Small seeded generator for drawing textures (same picture each redraw).
private struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

/// Slope colours, flat to steep: green, yellow-green, yellow, orange, red (0, 1.5, 3, 4.5, 6 %).
private func slopeColor(_ pct: Double) -> Color {
    let c = slopeRGB(pct)
    return Color(red: c.0, green: c.1, blue: c.2)
}

func slopeRGB(_ pct: Double) -> (Double, Double, Double) {
    let stops: [(Double, (Double, Double, Double))] = [(0, (0.13, 0.50, 0.24)), (1.5, (0.42, 0.68, 0.20)),
                                                       (3, (0.88, 0.80, 0.16)), (4.5, (0.95, 0.52, 0.12)), (6, (0.85, 0.22, 0.15))]
    let p = min(max(pct, 0), 6)
    for i in 1..<stops.count where p <= stops[i].0 {
        let (p0, c0) = stops[i - 1], (p1, c1) = stops[i]
        let t = (p - p0) / (p1 - p0)
        return (c0.0 + (c1.0 - c0.0) * t, c0.1 + (c1.1 - c0.1) * t, c0.2 + (c1.2 - c0.2) * t)
    }
    return (0.85, 0.22, 0.15)
}

/// The ground as one picture, computed pixel by pixel (Jonathan, 2026-12-27: "more realistic grass"). Each pixel is
/// traced back to the ground (the green's heights included), then given grass: fine cut grass with soft mowing bands
/// on the green, coarser collar, streaky long rough; light from the slope; haze far away. Heights fade to flat a
/// little outside the collar, so the green sits in level ground. Same heights as everything drawn on top (L.y).
private enum GroundImage {
    static func render(_ L: GreenLayout, size: CGSize, scale px: Double, showMap: Bool) -> CGImage? {
        let cam = GreenCam(size: size)
        let W = Int(size.width * px), Hpx = Int(size.height * px)
        guard W > 8, Hpx > 8 else { return nil }
        // Drawn heights (ft, exaggerated) and slope % on a 0.2 ft lattice.
        // Classic: heights fade to flat out to 2.1 x the collar; realistic greens are big: fade within ~5 ft.
        let ext = L.realistic ? 1.35 : 2.4, fade = L.realistic ? 5 / L.edgeScaleFt : 1.1
        let step = 0.2, x0 = -L.halfW * ext, z0 = L.midZ - L.halfL * ext
        let nx = Int(L.halfW * 2 * ext / step) + 2, nz = Int(L.halfL * 2 * ext / step) + 2
        let n = nx * nz
        let hgt = UnsafeMutablePointer<Double>.allocate(capacity: n), slp = UnsafeMutablePointer<Double>.allocate(capacity: n)
        let edg = UnsafeMutablePointer<Double>.allocate(capacity: n), col = UnsafeMutablePointer<Double>.allocate(capacity: n)
        defer { hgt.deallocate(); slp.deallocate(); edg.deallocate(); col.deallocate() }
        hgt.initialize(repeating: 0, count: n); slp.initialize(repeating: 0, count: n)
        DispatchQueue.concurrentPerform(iterations: nz) { j in
            for i in 0..<nx {
                let x = x0 + Double(i) * step, z = z0 + Double(j) * step, k = j * nx + i
                let e = L.edge(x, z), rc = L.collarEdge(x, z)
                edg[k] = e; col[k] = rc
                let t = min(max((rc - 1) / fade, 0), 1), wgt = 1 - t * t * (3 - 2 * t)
                if wgt > 0 { hgt[k] = L.y(x, z) * wgt }
                if showMap, e < 1.05 { slp[k] = L.slope(x, z) }
            }
        }
        @inline(__always) func lattice(_ a: UnsafeMutablePointer<Double>, _ x: Double, _ z: Double, outside: Double = 0) -> Double {
            let fx = (x - x0) / step, fz = (z - z0) / step
            guard fx >= 0, fz >= 0, fx < Double(nx - 1), fz < Double(nz - 1) else { return outside }
            let i = Int(fx), j = Int(fz), tx = fx - Double(i), tz = fz - Double(j), k = j * nx + i
            return (a[k] * (1 - tx) + a[k + 1] * tx) * (1 - tz) + (a[k + nx] * (1 - tx) + a[k + nx + 1] * tx) * tz
        }
        let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: W * Hpx * 4)
        defer { buf.deallocate() }
        buf.initialize(repeating: 0, count: W * Hpx * 4)
        let lx = -0.45, ly = 0.85, lz = 0.28, ln = (lx * lx + ly * ly + lz * lz).squareRoot()
        DispatchQueue.concurrentPerform(iterations: Hpx) { jj in
            let sy = (Double(jj) + 0.5) / px
            guard sy > cam.horizon + 0.3 else { return }
            for ii in 0..<W {
                let sx = (Double(ii) + 0.5) / px
                var d = cam.F * cam.H / (sy - cam.horizon)
                var x = (sx - cam.cx) * d / cam.F, z = d - cam.D
                for _ in 0..<3 {   // trace back onto the raised or lowered green
                    let y = lattice(hgt, x, z)
                    if y == 0 { break }
                    d = cam.F * (cam.H - y) / (sy - cam.horizon); z = d - cam.D; x = (sx - cam.cx) * d / cam.F
                }
                let fp = d / cam.F / px    // ft per pixel here
                func oct(_ lam: Double, _ amp: Double, _ seed: UInt32, ax: Double = 1) -> Double {
                    let wgt = min(max((lam / fp - 2) / 2, 0), 1)
                    return wgt > 0 ? amp * wgt * vnoise(x / (lam * ax), z / lam, seed) : 0
                }
                // Regions: green, collar (ragged edge), rough.
                let re = lattice(edg, x, z, outside: 9)
                let rc = lattice(col, x, z, outside: 9) + oct(0.3, 0.015, 9)
                let eg = 0.004 + fp / L.edgeScaleFt, ec = 0.006 + fp / (L.edgeScaleFt + GreenLayout.collarFt)
                let gW = 1 - smooth(1 - eg, 1 + eg, re), cW = 1 - smooth(1 - ec, 1 + ec, rc)
                // Grass colours.
                let band = tanh(sin(.pi * z / 2.5) * 3) * 0.035            // mowing bands across the line
                let nG = oct(0.04, 0.05, 1) + oct(0.1, 0.04, 2) + oct(0.3, 0.03, 3) + oct(1.2, 0.025, 4) + oct(4, 0.03, 5)
                var green = (0.25 * (1 + nG) + band * 0.5, 0.57 * (1 + nG) + band, 0.23 * (1 + nG) + band * 0.3)
                if showMap {
                    let m = slopeRGB(lattice(slp, x, z))
                    green = (m.0 * (1 + nG * 0.8 + band), m.1 * (1 + nG * 0.8 + band), m.2 * (1 + nG * 0.8 + band))
                }
                let nC = oct(0.06, 0.07, 6) + oct(0.15, 0.05, 7) + oct(0.5, 0.03, 8) + oct(2, 0.03, 10)
                let collar = (0.20 * (1 + nC), 0.47 * (1 + nC), 0.18 * (1 + nC))
                let streak = oct(0.05, 0.10, 11, ax: 0.25) + oct(0.15, 0.06, 12, ax: 0.35)  // blades: long in depth
                let patch = oct(3, 0.06, 13) + oct(10, 0.05, 14)
                let dry = max(oct(6, 1, 15), 0) * 0.5                       // a little yellowing in patches
                let rough = ((0.19 + dry * 0.08) * (1 + streak + patch), (0.38 + dry * 0.04) * (1 + streak + patch),
                             0.14 * (1 + streak + patch))
                var c = (rough.0 + (collar.0 - rough.0) * cW, rough.1 + (collar.1 - rough.1) * cW, rough.2 + (collar.2 - rough.2) * cW)
                c = (c.0 + (green.0 - c.0) * gW, c.1 + (green.1 - c.1) * gW, c.2 + (green.2 - c.2) * gW)
                // Light from the slope (heights as drawn).
                let gx = (lattice(hgt, x + step, z) - lattice(hgt, x - step, z)) / (2 * step)
                let gz = (lattice(hgt, x, z + step) - lattice(hgt, x, z - step)) / (2 * step)
                let nn = (gx * gx + 1 + gz * gz).squareRoot()
                let light = (-gx * lx + ly - gz * lz) / (nn * ln) / (ly / ln)
                var shade = min(max(1 + (light - 1) * 1.5, 0.7), 1.25)
                if showMap { shade = 1 + (shade - 1) * (1 - gW * 0.5) }
                shade = 1 + (shade - 1) * (0.45 + 0.55 * max(gW, cW))   // gentle outside the green: no false banks
                // Haze toward the horizon.
                let f = 0.5 * pow(min(max((z - 8) / 120, 0), 1), 0.7)
                let r = (c.0 * shade) * (1 - f) + 0.80 * f, g = (c.1 * shade) * (1 - f) + 0.88 * f, b = (c.2 * shade) * (1 - f) + 0.93 * f
                let k = (jj * W + ii) * 4
                buf[k] = UInt8(min(max(r, 0), 1) * 255); buf[k + 1] = UInt8(min(max(g, 0), 1) * 255)
                buf[k + 2] = UInt8(min(max(b, 0), 1) * 255); buf[k + 3] = 255
            }
        }
        guard let cg = CGContext(data: buf, width: W, height: Hpx, bitsPerComponent: 8, bytesPerRow: W * 4,
                                 space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        return cg.makeImage()
    }

    @inline(__always) private static func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = min(max((x - a) / (b - a), 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// Value noise in -1...1, smooth between whole-number lattice points.
    @inline(__always) private static func vnoise(_ x: Double, _ y: Double, _ seed: UInt32) -> Double {
        let xf = x.rounded(.down), yf = y.rounded(.down)
        let i = Int32(truncatingIfNeeded: Int(max(min(xf, 1e9), -1e9))), j = Int32(truncatingIfNeeded: Int(max(min(yf, 1e9), -1e9)))
        let tx = x - xf, ty = y - yf, ux = tx * tx * (3 - 2 * tx), uy = ty * ty * (3 - 2 * ty)
        let a = hash(i, j, seed), b = hash(i &+ 1, j, seed), c = hash(i, j &+ 1, seed), d = hash(i &+ 1, j &+ 1, seed)
        return (a + (b - a) * ux) * (1 - uy) + (c + (d - c) * ux) * uy
    }

    @inline(__always) private static func hash(_ i: Int32, _ j: Int32, _ s: UInt32) -> Double {
        var h = UInt32(bitPattern: i) &* 374_761_393 &+ UInt32(bitPattern: j) &* 668_265_263 &+ s &* 2_246_822_519
        h = (h ^ (h >> 13)) &* 1_274_126_177
        h ^= h >> 16
        return Double(h & 0xFFFF) / 32767.5 - 1
    }
}

/// The aim line and marker (a separate light layer, so tapping to aim does not redraw the scenery).
private struct AimMark: View, Equatable {
    let surface: GreenSurface, target: Double, aimRad: Double

    var body: some View {
        Canvas { ctx, size in
            let L = GreenLayout(surface: surface, target: target), cam = GreenCam(size: size)
            // Aim: straight start line out to the hole's distance, and a marker.
            let ax = target * sin(aimRad), az = target * cos(aimRad)
            var aim = Path()
            for i in 0...40 {
                let t = Double(i) / 40
                let pt = cam.p(ax * t, az * t, L.y(ax * t, az * t) + 0.02)
                if i == 0 { aim.move(to: pt) } else { aim.addLine(to: pt) }
            }
            ctx.stroke(aim, with: .color(.white.opacity(0.85)), style: StrokeStyle(lineWidth: 2, dash: [6, 6]))
            let m = cam.p(ax, az, L.y(ax, az)), mr = max(5, cam.scale(az) * 0.25)
            ctx.stroke(Path(ellipseIn: CGRect(x: m.x - mr, y: m.y - mr * 0.45, width: 2 * mr, height: mr * 0.9)),
                       with: .color(.white), lineWidth: 2)
        }
    }
}

/// The still picture: fringe, green (slope colours or plain), draped grid, hole, flag, rings, aim line.
/// Equatable, so it is redrawn only when one of these inputs changes (not on every readout update).
private struct StillGreen: View, Equatable {
    let surface: GreenSurface, target: Double, showMap: Bool

    var body: some View {
        Canvas { ctx, size in
            let L = GreenLayout(surface: surface, target: target), cam = GreenCam(size: size)
            let w = size.width, h = size.height
            var rng = SplitMix(seed: 0x9E37 &+ UInt64(surface.seed & 0xFFFF))  // same texture for the same green
            let skyLow = Color(red: 0.80, green: 0.88, blue: 0.93)
            // Sky with soft clouds.
            ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: cam.horizon + 1)),
                     with: .linearGradient(Gradient(colors: [Color(red: 0.30, green: 0.52, blue: 0.80), skyLow]),
                                           startPoint: .zero, endPoint: CGPoint(x: 0, y: cam.horizon)))
            var clouds = ctx
            clouds.addFilter(.blur(radius: h * 0.02))
            for _ in 0..<7 {
                let cx0 = Double.random(in: 0...w, using: &rng), cy0 = Double.random(in: 0.15...0.7, using: &rng) * cam.horizon
                for _ in 0..<5 {
                    let r = Double.random(in: 0.03...0.07, using: &rng) * w
                    let ox = Double.random(in: -1.4...1.4, using: &rng) * r, oy = Double.random(in: -0.25...0.2, using: &rng) * r
                    clouds.fill(Path(ellipseIn: CGRect(x: cx0 + ox - r, y: cy0 + oy - r * 0.32, width: 2 * r, height: r * 0.64)),
                                with: .color(.white.opacity(0.35)))
                }
            }
            // Tree line: three rows of crowns, the far ones hazier and softer, sunlit on the upper left.
            let rows: [(height: Double, col: (Double, Double, Double), haze: Double, blur: Double)] = [
                (0.10, (0.20, 0.34, 0.26), 0.55, 1.6), (0.075, (0.11, 0.25, 0.13), 0.28, 0.8), (0.05, (0.07, 0.19, 0.08), 0.1, 0)]
            for row in rows {
                var t = ctx
                if row.blur > 0 { t.addFilter(.blur(radius: row.blur)) }
                func mix(_ c: (Double, Double, Double), _ lift: Double) -> Color {
                    let k = row.haze
                    return Color(red: (c.0 + lift) * (1 - k) + 0.80 * k, green: (c.1 + lift) * (1 - k) + 0.88 * k,
                                 blue: (c.2 + lift * 0.5) * (1 - k) + 0.93 * k)
                }
                t.fill(Path(CGRect(x: 0, y: cam.horizon - row.height * h * 0.35, width: w, height: row.height * h * 0.35 + 1)),
                       with: .color(mix(row.col, 0)))
                var x = -10.0
                while x < w + 10 {
                    let th = row.height * h * Double.random(in: 0.6...1.15, using: &rng)
                    let tw = th * Double.random(in: 0.5...0.8, using: &rng)
                    for k in 0..<6 {
                        let r = tw * Double.random(in: 0.28...0.45, using: &rng)
                        let px = x + Double.random(in: -0.35...0.35, using: &rng) * tw
                        let py = cam.horizon - th * (0.25 + 0.6 * Double(k) / 5) * Double.random(in: 0.9...1.1, using: &rng)
                        t.fill(Path(ellipseIn: CGRect(x: px - r, y: py - r, width: 2 * r, height: 2 * r)), with: .color(mix(row.col, 0)))
                        t.fill(Path(ellipseIn: CGRect(x: px - r * 0.85, y: py - r * 0.95, width: r * 1.3, height: r * 1.2)),
                               with: .color(mix(row.col, 0.06).opacity(0.8)))
                    }
                    x += tw * Double.random(in: 0.45...0.8, using: &rng)
                }
            }
            // Ground: grass computed per pixel (green, collar, rough; light from the slopes; haze far away).
            let t0 = Date()
            let ground = GroundImage.render(L, size: size, scale: 2, showMap: showMap)
            #if targetEnvironment(simulator)
            print(String(format: "ground image %.0f ms", Date().timeIntervalSince(t0) * 1000))
            #endif
            if let img = ground {
                ctx.draw(Image(decorative: img, scale: 2), in: CGRect(origin: .zero, size: size))
            }
            // Near rough: a few clumps of blades standing up (depth the flat picture lacks).
            for _ in 0..<1600 {
                let sx0 = Double.random(in: 0...w, using: &rng)
                let sy0 = cam.horizon + (h - cam.horizon) * (0.3 + 0.7 * Double.random(in: 0...1, using: &rng))
                guard let g = cam.ground(CGPoint(x: sx0, y: sy0)) else { continue }
                if L.collarEdge(g.x, g.z) < (L.realistic ? 1 + 3 / L.edgeScaleFt : 1.3) { continue }
                let sc = cam.scale(g.z), tone0 = Double.random(in: -0.05...0.05, using: &rng)
                for _ in 0..<5 {
                    let sx = sx0 + Double.random(in: -0.08...0.08, using: &rng) * sc
                    let len = sc * Double.random(in: 0.05...0.13, using: &rng)
                    let lean = len * Double.random(in: -0.5...0.5, using: &rng)
                    let tone = tone0 + Double.random(in: -0.04...0.06, using: &rng)
                    var blade = Path(); blade.move(to: CGPoint(x: sx, y: sy0))
                    blade.addQuadCurve(to: CGPoint(x: sx + lean, y: sy0 - len), control: CGPoint(x: sx, y: sy0 - len * 0.6))
                    ctx.stroke(blade, with: .color(Color(red: 0.20 + tone, green: 0.40 + tone * 1.6, blue: 0.13 + tone * 0.4)
                                                    .opacity(0.85)), lineWidth: max(0.5, sc * 0.01))
                }
            }
            // The green's outline, draped: the grid is clipped to it.
            var outline = Path()
            for i in 0...96 {
                let a = Double(i) / 96 * 2 * .pi
                let (ox, oz) = L.outlinePoint(a)
                let pt = cam.p(ox, oz, L.y(ox, oz))
                if i == 0 { outline.move(to: pt) } else { outline.addLine(to: pt) }
            }
            outline.closeSubpath()
            var gctx = ctx      // a copy: only the grid is clipped, not the flag above it
            gctx.clip(to: outline)
            // Grid draped over the green, every foot.
            let grid = GraphicsContext.Shading.color(.white.opacity(showMap ? 0.28 : 0.18))
            for gx in stride(from: -Double(Int(L.puttHalfW)), through: L.puttHalfW, by: 1) {
                var line = Path(), started = false
                for gz in stride(from: L.puttMidZ - L.puttHalfL, through: L.puttMidZ + L.puttHalfL, by: 0.25) {
                    guard L.onGreen(gx, gz), L.inPuttArea(gx, gz) else { started = false; continue }
                    let pt = cam.p(gx, gz, L.y(gx, gz))
                    if started { line.addLine(to: pt) } else { line.move(to: pt); started = true }
                }
                gctx.stroke(line, with: grid, lineWidth: 1)
            }
            for gz in stride(from: (L.puttMidZ - L.puttHalfL).rounded(.up), through: L.puttMidZ + L.puttHalfL, by: 1) {
                var line = Path(), started = false
                for gx in stride(from: -L.puttHalfW, through: L.puttHalfW, by: 0.25) {
                    guard L.onGreen(gx, gz), L.inPuttArea(gx, gz) else { started = false; continue }
                    let pt = cam.p(gx, gz, L.y(gx, gz))
                    if started { line.addLine(to: pt) } else { line.move(to: pt); started = true }
                }
                gctx.stroke(line, with: grid, lineWidth: 1)
            }
            // Tier rings, hole, flag.
            for (r, op) in [(2.0, 0.35), (1.0, 0.45), (0.5, 0.55)] {
                ctx.stroke(draped(L, cam, z: target, r: r), with: .color(.white.opacity(op)), lineWidth: 1.5)
            }
            // Cup: you see the far inside wall (white liner, lit) fading into the dark.
            let hole = draped(L, cam, z: target, r: GreenRoll.holeR), hb = hole.boundingRect
            ctx.fill(hole, with: .linearGradient(Gradient(stops: [.init(color: Color(white: 0.72), location: 0),
                                                                  .init(color: Color(white: 0.35), location: 0.35),
                                                                  .init(color: Color(white: 0.03), location: 0.6)]),
                                                 startPoint: CGPoint(x: hb.midX, y: hb.minY), endPoint: CGPoint(x: hb.midX, y: hb.maxY)))
            ctx.stroke(hole, with: .color(Color(red: 0.08, green: 0.25, blue: 0.10).opacity(0.8)), lineWidth: 1)
            // Flagstick: a white rod with shading, its shadow on the green, a waving flag.
            let yh = L.y(0, target), sc = cam.scale(target)
            let base = cam.p(0, target, yh), top = cam.p(0, target, yh + 3.8)
            let pw = max(2, sc * 0.05)
            var shadow = Path(); shadow.move(to: base)
            for i in 1...12 {   // cast toward the back right, along the ground
                let t = Double(i) / 12, sx = 1.6 * t, sz = target - 1.0 * t   // away from the sun (upper left, far)
                shadow.addLine(to: cam.p(sx, sz, L.y(sx, sz)))
            }
            ctx.stroke(shadow, with: .color(.black.opacity(0.22)), style: StrokeStyle(lineWidth: pw * 0.8, lineCap: .round))
            let rod = Path(CGRect(x: base.x - pw / 2, y: top.y, width: pw, height: base.y - top.y))
            ctx.fill(rod, with: .linearGradient(Gradient(colors: [Color(white: 0.62), .white, Color(white: 0.95), Color(white: 0.55)]),
                                                startPoint: CGPoint(x: base.x - pw / 2, y: 0), endPoint: CGPoint(x: base.x + pw / 2, y: 0)))
            ctx.fill(Path(ellipseIn: CGRect(x: top.x - pw * 0.7, y: top.y - pw * 0.9, width: pw * 1.4, height: pw * 1.4)),
                     with: .radialGradient(Gradient(colors: [.white, Color(white: 0.6)]), center: CGPoint(x: top.x - pw * 0.2, y: top.y - pw * 0.4),
                                           startRadius: 0, endRadius: pw))
            let fl = sc * 1.4, fh = sc * 0.85, fx = top.x + pw / 2, fy = top.y + pw * 0.3
            var flag = Path()   // cloth: wavy top and bottom edges, the free end hanging a little lower
            flag.move(to: CGPoint(x: fx, y: fy))
            flag.addCurve(to: CGPoint(x: fx + fl, y: fy + fh * 0.12),
                          control1: CGPoint(x: fx + fl * 0.33, y: fy - fh * 0.14), control2: CGPoint(x: fx + fl * 0.66, y: fy + fh * 0.22))
            flag.addCurve(to: CGPoint(x: fx + fl * 0.98, y: fy + fh * 1.02),
                          control1: CGPoint(x: fx + fl * 1.04, y: fy + fh * 0.45), control2: CGPoint(x: fx + fl * 0.95, y: fy + fh * 0.75))
            flag.addCurve(to: CGPoint(x: fx, y: fy + fh),
                          control1: CGPoint(x: fx + fl * 0.66, y: fy + fh * 1.1), control2: CGPoint(x: fx + fl * 0.33, y: fy + fh * 0.76))
            flag.closeSubpath()
            let yel = Color(red: 1.0, green: 0.82, blue: 0.10), fold = Color(red: 0.80, green: 0.58, blue: 0.04)
            ctx.fill(flag, with: .linearGradient(Gradient(stops: [.init(color: fold, location: 0), .init(color: yel, location: 0.18),
                                                                  .init(color: fold, location: 0.48), .init(color: yel, location: 0.75),
                                                                  .init(color: Color(red: 0.92, green: 0.70, blue: 0.07), location: 1)]),
                                                 startPoint: CGPoint(x: fx, y: 0), endPoint: CGPoint(x: fx + fl, y: 0)))
            // Soft vignette.
            ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: h)),
                     with: .radialGradient(Gradient(colors: [.clear, .clear, .black.opacity(0.28)]),
                                           center: CGPoint(x: w * 0.55, y: h * 0.55), startRadius: 0, endRadius: max(w, h) * 0.75))
        }
    }

    private func draped(_ L: GreenLayout, _ cam: GreenCam, z: Double, r: Double) -> Path {
        var p = Path()
        for i in 0...48 {
            let a = Double(i) / 48 * 2 * .pi
            let x = r * cos(a), zz = z + r * sin(a)
            let pt = cam.p(x, zz, L.y(x, zz))
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}

/// Dots that ride the grid lines (Jonathan, 2026-12-27): on the left-right lines they slide left or right with the
/// side slope (the break), on the forward-back lines toward or away from the golfer with the up/down slope; faster
/// where that part of the slope is steeper (2 ft/s at 4 %). A reading aid, not a ball simulation.
final class FlowDots {
    struct Dot { var x, z, age, life: Double; let lateral: Bool }  // lateral: on a left-right line (fixed z)
    var dots: [Dot] = []
    var lastT: Date?
    var key = ""
    private var rng = SystemRandomNumberGenerator()

    func step(_ L: GreenLayout, now: Date) {
        let k = "\(L.surface.seed)-\(L.surface.severity)-\(L.target)"
        if k != key { key = k; dots = []; lastT = nil }
        let dt = min(lastT.map { now.timeIntervalSince($0) } ?? 0, 0.1)
        lastT = now
        while dots.count < 110 { dots.append(spawn(L, lateral: dots.count % 2 == 0, age: Double.random(in: 0...3, using: &rng))) }
        for i in dots.indices {
            let g = L.surface.gradient(dots[i].x / GreenLayout.ftPerM, dots[i].z / GreenLayout.ftPerM)
            let comp = dots[i].lateral ? -g.0 : -g.1          // downhill part along this line
            let v = max(min(comp * 100 / 4 * 2, 3), -3)       // ft/s
            if dots[i].lateral { dots[i].x += v * dt } else { dots[i].z += v * dt }
            dots[i].age += dt
            if dots[i].age > dots[i].life || !L.onGreen(dots[i].x, dots[i].z) || !L.inPuttArea(dots[i].x, dots[i].z) {
                dots[i] = spawn(L, lateral: dots[i].lateral, age: 0)
            }
        }
    }

    /// A dot on a random grid line (lines every foot), at a random place along it.
    private func spawn(_ L: GreenLayout, lateral: Bool, age: Double) -> Dot {
        while true {
            var x = Double.random(in: -L.puttHalfW...L.puttHalfW, using: &rng)
            var z = Double.random(in: (L.puttMidZ - L.puttHalfL)...(L.puttMidZ + L.puttHalfL), using: &rng)
            if lateral { z = z.rounded() } else { x = x.rounded() }
            if L.onGreen(x, z), L.inPuttArea(x, z) {
                return Dot(x: x, z: z, age: age, life: Double.random(in: 2...4, using: &rng), lateral: lateral)
            }
        }
    }
}

/// The drawn ball's route while the real ball is still rolling (Jonathan, 2026-12-27: "travel the route it takes
/// instead of a straight line"). Distance and speed come from the live ball; the green's slope bends the heading:
/// sideways pull of a rolling ball (5/7) g dh across the line, curvature = pull / speed^2. Display only; the scored
/// result is still PuttSim's path, which the ball blends onto when the putt is timed.
private final class LiveRoute {
    private(set) var x = 0.0, z = 0.0      // ft
    private(set) var points: [(Double, Double)] = [(0, 0)]
    private var heading = 0.0, s = 0.0

    func reset(aim: Double) { x = 0; z = 0; heading = aim; s = 0; points = [(0, 0)] }

    /// Move along to distance `to` (ft) at speed `v` (ft/s).
    func advance(_ L: GreenLayout, to: Double, v: Double) {
        let g = 9.81 / 0.3048, vv = max(v, 0.5)     // ft/s^2; floor keeps a near-stopped reading from spinning it
        while s < to - 1e-9 {
            let ds = min(0.05, to - s)
            let grad = L.surface.gradient(x / GreenLayout.ftPerM, z / GreenLayout.ftPerM)
            // Unit side direction (d heading moves the ball this way): (cos, -sin).
            let pull = -(5.0 / 7.0) * g * (grad.0 * cos(heading) - grad.1 * sin(heading))
            heading += pull / (vv * vv) * ds
            x += sin(heading) * ds; z += cos(heading) * ds; s += ds
            if let last = points.last, hypot(x - last.0, z - last.1) > 0.1 { points.append((x, z)) }
        }
    }
}

/// Positions the ball was drawn at during one putt (ft), for the dashed trail.
private final class DrawnTrail {
    private(set) var points: [(Double, Double)] = []
    func reset() { points = [] }
    func add(_ x: Double, _ z: Double) {
        if let l = points.last, hypot(x - l.0, z - l.1) < 0.05 { return }
        points.append((x, z))
    }
}

struct UndulationView: View {
    @ObservedObject var putt: PuttLabModel
    @ObservedObject var live: LiveBall
    @AppStorage("undulationSlopeMap") private var showMap = true
    @AppStorage("undulationFlowDots") private var showDots = true
    @AppStorage("green3D") private var use3D = false                 // milestone 13 (test)
    @AppStorage("contourBoost") private var contourBoost = false     // 3D only: heights x3, display only

    private enum Mode {
        case idle
        case live
        case carry(s0: Double, v0: Double, t0: Date)
        /// The putt's simulated path, started from the live speed at 3 ft before the scored result arrives.
        case preview(path: [(Double, Double)], cum: [Double], i0: Int, t0: Date, off: (Double, Double))
        case final(row: PhonePuttRow, cum: [Double], i0: Int, t0: Date, speedup: Double, off: (Double, Double))
    }
    @State private var mode: Mode = .idle
    @State private var animating = false
    @State private var dots = FlowDots()
    @State private var route = LiveRoute()
    @State private var trail = DrawnTrail()

    private static let ballR = 0.07
    private static let maxPlayS = 8.0
    private static let blendS = 0.6   // s to slide from the live route onto the simulated path

    private var latest: PhonePuttRow? { putt.putts.first { $0.speedMps != nil && $0.estimateFt != nil && $0.undulation } }
    private var greenDecel: Double { RollEstimate.deceleration(stimpFt: putt.stimpFt) / RollEstimate.metersPerFoot }
    private var layout: GreenLayout { GreenLayout(surface: putt.surface, target: putt.targetFt) }

    var body: some View {
        GeometryReader { geo in
            if use3D {
                Green3DView(surface: putt.surface, targetFt: putt.targetFt, aimRad: putt.aimRad, showMap: showMap,
                            showDots: showDots, boost: contourBoost ? 3 : 1,
                            ballAt: { ball($0) },
                            dotsAt: { now in dots.step(layout, now: now); return dots.dots },
                            onAim: { a in putt.aimRad = min(max(a, -.pi / 4), .pi / 4) })
            } else {
                ZStack {
                    StillGreen(surface: putt.surface, target: putt.targetFt, showMap: showMap)
                        .equatable()
                    AimMark(surface: putt.surface, target: putt.targetFt, aimRad: putt.aimRad)
                        .equatable()
                    TimelineView(.animation(minimumInterval: 1 / 30, paused: !(animating || showDots))) { tl in
                        Canvas { ctx, size in drawMoving(&ctx, size, now: tl.date) }
                    }
                    .allowsHitTesting(false)
                }
                .contentShape(Rectangle())
                .gesture(SpatialTapGesture().onEnded { v in aim(at: v.location, size: geo.size) })
            }
        }
        .overlay(alignment: .topLeading) { caption }
        .overlay(alignment: .bottomTrailing) { if showMap || showDots { legend } }
        .background(Color(red: 0.05, green: 0.07, blue: 0.12))
        .onAppear {
            putt.greenShowing = true
            #if targetEnvironment(simulator)
            // Layout check in the Simulator only (no camera there): `-undulationDemo <flat estimate ft>` rolls a
            // made-up putt on the set green along the set aim. Never on a phone; never logged or scored.
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-undulationDemo"), i + 1 < args.count, let e = Double(args[i + 1]) {
                if let j = args.firstIndex(of: "-aimDeg"), j + 1 < args.count, let d = Double(args[j + 1]) { putt.aimRad = d * .pi / 180 }
                let a = RollEstimate.deceleration(stimpFt: putt.stimpFt), holeM = putt.targetFt * 0.3048
                let sim = PuttSim.roll(on: putt.surface, speed: (2 * a * e * 0.3048).squareRoot(), aim: putt.aimRad,
                                       rollDecel: a, holeM: holeM)
                var p = PhonePuttRow(when: Date(), timeText: "", speedText: "")
                p.speedMps = 1; p.estimateFt = e; p.targetFt = putt.targetFt; p.undulation = true; p.simPath = sim.path
                p.holed = sim.holed; p.fromHoleFt = sim.holed ? 0 : hypot(sim.end.0, sim.end.1 - holeM) / 0.3048
                p.tier = GrooveTier.forMiss(ft: p.fromHoleFt ?? 0)
                if let k = args.firstIndex(of: "-liveSeconds"), k + 1 < args.count, let ls = Double(args[k + 1]) {
                    // Also play the rolling part first, as if the live ball were carried, then the timed result.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        route.reset(aim: putt.aimRad); animating = true
                        mode = .carry(s0: 0, v0: (2 * greenDecel * e).squareRoot(), t0: Date())
                    }
                    if args.contains("-preview3ft") {   // the early path at 3 ft, as the live ball does on the phone
                        let v0 = (2 * greenDecel * e).squareRoot(), a = greenDecel
                        let t3 = (v0 - (max(v0 * v0 - 2 * a * 3, 0)).squareRoot()) / a
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1 + t3) { startPreview(ft: 3, speedAt3Mps: (v0 - a * t3) * 0.3048) }
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1 + ls) { finish(with: p) }
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { finish(with: p) }
                }
            }
            #endif
        }
        .onDisappear { putt.greenShowing = false }
        .onChange(of: live.rollID) { _, _ in route.reset(aim: putt.aimRad); trail.reset(); mode = .live; animating = true }
        .onChange(of: putt.speedAt3ID) { _, _ in startPreview(ft: live.ft, speedAt3Mps: putt.speedAt3Mps) }
        .onChange(of: live.endID) { _, _ in
            guard case .live = mode else { return }
            let t0 = Date()
            mode = .carry(s0: live.endFt, v0: live.endSpeedFtS, t0: t0)
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                if case .carry(_, _, let t) = mode, t == t0 { mode = .idle; animating = false }
            }
        }
        .onChange(of: latest?.id) { _, _ in
            if let p = latest, p.undulation { finish(with: p) }
        }
        .onChange(of: putt.targetFt) { _, _ in mode = .idle; animating = false }
        .onChange(of: putt.greenSeed) { _, _ in mode = .idle; animating = false }
        .onChange(of: putt.severity) { _, _ in mode = .idle; animating = false }
    }

    // MARK: aim

    private func aim(at pt: CGPoint, size: CGSize) {
        guard let g = GreenCam(size: size).ground(pt), g.z > 0.5 else { return }
        let a = atan2(g.x, g.z)
        putt.aimRad = min(max(a, -.pi / 4), .pi / 4)
    }

    // MARK: motion

    /// Speed (ft/s) behind `straightS`.
    private func straightV(_ now: Date) -> Double {
        switch mode {
        case .live: return live.speedFtS
        case .carry(_, let v0, let t0): return max(v0 - greenDecel * max(now.timeIntervalSince(t0), 0), 0)
        default: return 0
        }
    }

    /// Distance rolled before the timed result (live, then carried at the green's slowing).
    private func straightS(_ now: Date) -> Double {
        switch mode {
        case .live: return live.ft
        case .carry(let s0, let v0, let t0):
            let a = greenDecel, t = min(now.timeIntervalSince(t0), a > 0 ? v0 / a : 0)
            return s0 + v0 * t - a * t * t / 2
        default: return 0
        }
    }

    /// The live ball passed 3 ft: roll the putt now on the set green, from the live speed there, the same way the
    /// scored result will (flat estimate from the speed at 3 ft, launch speed that rolls it, PuttSim along the aim),
    /// and play that path from where the ball is. The scored result then only corrects it slightly.
    /// `ft`: how far the drawn ball has rolled now; `speedAt3Mps`: the readout's speed at 3 ft. The estimate is worked
    /// out exactly as the scored one (RollEstimate from the 3 ft speed), so the result only confirms this path.
    private func startPreview(ft: Double, speedAt3Mps: Double) {
        switch mode { case .live, .carry: break; default: return }
        let now = Date()
        let cur = ball(now)
        let a = RollEstimate.deceleration(stimpFt: putt.stimpFt), m = 0.3048
        let sNowM = max(ft, 3) * m
        guard let estM = RollEstimate.distanceFromStartM(speedAtFirstMps: nil, speedAtSecondMps: speedAt3Mps, deceleration: a)
        else { return }
        let sim = PuttSim.roll(on: putt.surface, speed: (2 * a * estM).squareRoot(), aim: putt.aimRad, rollDecel: a,
                               holeM: putt.targetFt * m)
        guard sim.path.count > 1 else { return }
        var cum = [0.0]
        for i in 1..<sim.path.count {
            cum.append(cum[i - 1] + hypot(sim.path[i].0 - sim.path[i - 1].0, sim.path[i].1 - sim.path[i - 1].1))
        }
        let i0 = cum.firstIndex { $0 >= sNowM } ?? (cum.count - 1)
        let q = sim.path[i0]
        mode = .preview(path: sim.path, cum: cum, i0: i0, t0: now, off: (cur.x - q.0 / m, cur.z - q.1 / m))
        animating = true
        // No scored result (e.g. not a free roll): settle after the path and 3 s.
        let wait = Double(sim.path.count - i0) * PuttSim.dt + 3
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
            if case .preview(_, _, _, let t, _) = mode, t == now { mode = .idle; animating = false }
        }
    }

    /// The timed putt arrived: play its simulated path from where the drawn ball already is (same distance rolled).
    private func finish(with p: PhonePuttRow) {
        guard p.simPath.count > 1 else { return }
        let now = Date()
        let cur = ball(now)                 // where the ball is drawn now (ft)
        var sNow = 0.0, off = (0.0, 0.0)
        switch mode {
        case .live, .carry:
            sNow = straightS(now) * 0.3048   // m
        case .preview(let path, let cum, let j0, let t0, _):
            sNow = cum[min(j0 + Int(max(now.timeIntervalSince(t0), 0) / PuttSim.dt), path.count - 1)]
        default: route.reset(aim: putt.aimRad); trail.reset()
        }
        var cum = [0.0]
        for i in 1..<p.simPath.count {
            let a = p.simPath[i - 1], b = p.simPath[i]
            cum.append(cum[i - 1] + hypot(b.0 - a.0, b.1 - a.1))
        }
        let i0 = cum.firstIndex { $0 >= sNow } ?? (cum.count - 1)
        if sNow > 0 {   // where the drawn ball is vs the simulated path at the same distance: faded out
            let q = p.simPath[i0]
            off = (cur.x - q.0 / 0.3048, cur.z - q.1 / 0.3048)
        }
        let remaining = Double(cum.count - 1 - i0) * PuttSim.dt
        let speedup = max(1, remaining / Self.maxPlayS)
        mode = .final(row: p, cum: cum, i0: i0, t0: now, speedup: speedup, off: off)
        animating = true
        let end = remaining / speedup + (p.holed ? GreenRoll.dropS : 0)
        let id = p.id
        DispatchQueue.main.asyncAfter(deadline: .now() + end + 0.05) {
            guard case .final(let q, _, _, _, _, _) = mode, q.id == id else { return }
            animating = false
            putt.playArrival(p, cup: p.holed)
        }
    }

    /// Ball position (ft) and how far into the cup drop (0...1).
    private func ball(_ now: Date) -> (x: Double, z: Double, drop: Double) {
        switch mode {
        case .idle: return (0, 0, 0)
        case .live, .carry:
            route.advance(layout, to: straightS(now), v: straightV(now))
            return (route.x, route.z, 0)
        case .preview(let path, _, let i0, let t0, let off):
            let real = max(now.timeIntervalSince(t0), 0)
            let i = min(i0 + Int(real / PuttSim.dt), path.count - 1)
            let k = max(1 - real / Self.blendS, 0)
            return (path[i].0 / 0.3048 + off.0 * k, path[i].1 / 0.3048 + off.1 * k, 0)
        case .final(let row, _, let i0, let t0, let speedup, let off):
            let real = max(now.timeIntervalSince(t0), 0)  // the timeline's date can be just before t0
            let t = real * speedup
            let k = max(1 - real / Self.blendS, 0)
            let i = min(i0 + Int(t / PuttSim.dt), row.simPath.count - 1)
            let p = row.simPath[i]
            var drop = 0.0
            if row.holed, i == row.simPath.count - 1 {
                let tEnd = Double(row.simPath.count - 1 - i0) * PuttSim.dt
                drop = min(max((t - tEnd) / speedup / GreenRoll.dropS, 0), 1)
            }
            let ft = 1 / 0.3048
            return (p.0 * ft + off.0 * k, p.1 * ft + off.1 * k, drop)
        }
    }

    private func drawMoving(_ ctx: inout GraphicsContext, _ size: CGSize, now: Date) {
        let L = layout, cam = GreenCam(size: size)
        if showDots {
            dots.step(L, now: now)
            for d in dots.dots {
                let fade = min(d.age / 0.4, 1) * min((d.life - d.age) / 0.6, 1)
                let pt = cam.p(d.x, d.z, L.y(d.x, d.z) + 0.03)
                let r = max(1.5, cam.scale(d.z) * 0.045)
                let tint: Color = d.lateral ? .white : Color(red: 0.55, green: 0.85, blue: 1.0)
                ctx.fill(Path(ellipseIn: CGRect(x: pt.x - r, y: pt.y - r, width: 2 * r, height: 2 * r)),
                         with: .color(tint.opacity(0.75 * max(fade, 0))))
            }
        }
        // Path rolled so far (final mode), then the ball.
        let b = ball(now)
        // Trail: exactly where the ball has been drawn this putt (live route, early path, scored path).
        var path = Path()
        if case .idle = mode {} else {
            trail.add(b.x, b.z)
            for (i, q) in trail.points.enumerated() {
                let pt = cam.p(q.0, q.1, L.y(q.0, q.1) + 0.02)
                if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
        }
        if !path.isEmpty {
            ctx.stroke(path, with: .color(.white.opacity(0.45)), style: StrokeStyle(lineWidth: 2, dash: [3, 5]))
        }
        if b.drop >= 1 { return }
        let s = cam.scale(b.z)
        let c = cam.p(b.x, b.z, L.y(b.x, b.z) + Self.ballR * (1 - 2.2 * b.drop))
        let r = max(Self.ballR * s, 3) * (1 - 0.55 * b.drop)
        ctx.opacity = 1 - b.drop * b.drop
        if b.drop == 0 {   // shadow on the grass, away from the sun (right, toward the golfer)
            let g = cam.p(b.x + Self.ballR * 0.8, b.z - Self.ballR * 0.5, L.y(b.x, b.z))
            ctx.fill(Path(ellipseIn: CGRect(x: g.x - r * 1.3, y: g.y - r * 0.45, width: r * 2.6, height: r * 0.9)),
                     with: .radialGradient(Gradient(colors: [.black.opacity(0.4), .black.opacity(0)]),
                                           center: g, startRadius: 0, endRadius: r * 1.3))
        }
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)),
                 with: .radialGradient(Gradient(colors: [.white, Color(white: 0.78)]),
                                       center: CGPoint(x: c.x - r * 0.35, y: c.y - r * 0.35), startRadius: 0, endRadius: r * 1.4))
    }

    // MARK: caption

    /// Key for the slope colours.
    private var legend: some View {
        VStack(alignment: .leading, spacing: 3) {
            if showMap {
                Text("Slope").font(.caption2.bold())
                LinearGradient(colors: [0, 1.5, 3, 4.5, 6].map { slopeColor($0) }, startPoint: .leading, endPoint: .trailing)
                    .frame(width: 150, height: 10).clipShape(Capsule())
                HStack { Text("0%"); Spacer(); Text("3%"); Spacer(); Text("6%") }.font(.caption2.monospacedDigit()).frame(width: 150)
            }
            if showDots {
                HStack(spacing: 4) { Circle().fill(.white).frame(width: 7, height: 7); Text("left / right (break)") }
                    .font(.caption2)
                HStack(spacing: 4) {
                    Circle().fill(Color(red: 0.55, green: 0.85, blue: 1.0)).frame(width: 7, height: 7)
                    Text("uphill / downhill")
                }
                .font(.caption2)
            }
        }
        .foregroundStyle(.white)
        .padding(8)
        .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
        .padding(10)
        .allowsHitTesting(false)
    }

    private var aimText: String {
        let inches = putt.targetFt * tan(putt.aimRad) * 12
        if abs(inches) < 0.5 { return "Aim: straight at the hole" }
        return abs(inches) < 24 ? String(format: "Aim: %.0f in %@ of the hole", abs(inches), inches > 0 ? "right" : "left")
            : String(format: "Aim: %.1f ft %@ of the hole", abs(inches) / 12, inches > 0 ? "right" : "left")
    }

    @ViewBuilder private var caption: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(String(format: "Hole %.1f ft · %@ green", putt.targetFt, putt.severity.rawValue))
                .font(.headline.monospacedDigit())
            Text(aimText).font(.callout.monospacedDigit())
            if case .final(let row, _, _, _, _, _) = mode, !animating {
                if row.holed { Text("In the cup!").font(.headline) }
                Text(row.tier?.name ?? "").font(.title.bold()).foregroundStyle(tierColor(row.tier))
                if !row.holed, let d = row.fromHoleFt {
                    Text(String(format: "%.1f ft from the hole · simulated roll", d)).font(.callout.monospacedDigit())
                }
            } else if case .idle = mode {
                Text("Tap the green to aim").font(.caption).foregroundStyle(.white.opacity(0.8))
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
        .padding(10)
        .allowsHitTesting(false)
    }

    private func tierColor(_ t: GrooveTier?) -> Color {
        switch t {
        case .perfectPitch: return .green
        case .inThePocket: return .mint
        case .onBeat: return .yellow
        case .offBeat: return .orange
        case nil: return .secondary
        }
    }
}
