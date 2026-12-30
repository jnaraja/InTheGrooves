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
    var edgeScaleFt: Double { realistic ? surface.halfU * Self.ftPerM : halfW }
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
        // Course holes (2026-12-29) share seed 0: the placement and size make the key unique.
        let key = "\(surface.seed)-\(surface.severity.rawValue)-\(surface.holeM)-\(target)-\(surface.holeU)-\(surface.holeW)-\(surface.turn)-\(surface.halfU)-\(surface.halfW)"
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

/// The still picture: fringe, green (slope colours or plain), draped grid, hole, flagstick, rings, aim line.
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
            // Flagstick: a white rod with shading and its shadow on the green.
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
            // The disco flag is drawn with the moving things (it twinkles; it comes down after a made putt).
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

    @AppStorage("physicsDebug") private var physicsDebug = false     // milestone 14: developer readout
    @State private var dots = FlowDots()
    @State private var trail = DrawnTrail()
    @State private var trailFor = 0
    private var animating: Bool { putt.virtualPutt != nil || putt.replay != nil }

    private static let ballR = 0.07

    private var latest: PhonePuttRow? { putt.putts.first { $0.speedMps != nil && $0.estimateFt != nil && $0.undulation } }
    private var layout: GreenLayout { GreenLayout(surface: putt.surface, target: putt.puttTargetFt) }

    var body: some View {
        GeometryReader { geo in
            if use3D {
                Green3DView(surface: putt.surface, targetFt: putt.puttTargetFt, aimRad: putt.aimRad, showMap: showMap,
                            showDots: showDots, ballTint: putt.course.ballTint,
                            otherBalls: putt.inCourse ? putt.course.otherBalls : [],
                            teePad: putt.inCourse ? putt.course.teePad : nil,
                            boost: contourBoost ? 3 : 1,
                            ballAt: { ball($0) },
                            dotsAt: { now in dots.step(layout, now: now); return dots.dots },
                            zoomAt: { now in replayZoom(now) },
                            celebrationStart: celebrationStart,
                            onAim: { a in putt.aimRad = min(max(a, -.pi / 4), .pi / 4) })
            } else {
                // Made-putt replay: the picture scales up around the cup (the cup stays put on screen), then back.
                TimelineView(.animation(minimumInterval: 1 / 60, paused: celebrationStart == nil)) { tl in
                    let z = replayZoom(tl.date), h = holeOnScreen(geo.size)
                    ZStack {
                        StillGreen(surface: putt.surface, target: putt.puttTargetFt, showMap: showMap)
                            .equatable()
                        AimMark(surface: putt.surface, target: putt.puttTargetFt, aimRad: putt.aimRad)
                            .equatable()
                        TimelineView(.animation(minimumInterval: 1 / 30, paused: false)) { tl in   // the disco ball turns
                            Canvas { ctx, size in drawMoving(&ctx, size, now: tl.date) }
                        }
                        .allowsHitTesting(false)
                    }
                    .scaleEffect(1 + 1.4 * z, anchor: UnitPoint(x: h.x / max(geo.size.width, 1), y: h.y / max(geo.size.height, 1)))
                    .overlay { if let start = celebrationStart { GrooveDrop(start: start, at: h, scale: 1 + 0.4 * z, titleDY: 80) } }
                }
                .contentShape(Rectangle())
                .gesture(SpatialTapGesture().onEnded { v in aim(at: v.location, size: geo.size) })
            }
        }
        .overlay(alignment: .topLeading) {
            // The info card steps aside during the celebration (the floor fills the view), and comes back.
            TimelineView(.periodic(from: .now, by: 0.1)) { tl in
                caption.opacity(partyOn(tl.date) ? 0 : 1).animation(.easeInOut(duration: 0.3), value: partyOn(tl.date))
            }
        }
        .overlay(alignment: .bottomTrailing) {
            // The slope legend steps aside during the celebration and while the round's scorecard is open.
            if showMap || showDots {
                TimelineView(.periodic(from: .now, by: 0.1)) { tl in
                    legend.opacity(partyOn(tl.date) || roundCardOpen ? 0 : 1)
                }
            }
        }
        .background(Color(red: 0.05, green: 0.07, blue: 0.12))
        .onAppear {
            putt.greenShowing = true
            #if targetEnvironment(simulator)
            // Layout check in the Simulator only (no camera there): `-undulationDemo <flat estimate ft>` rolls a
            // made-up putt on the set green along the set aim. Never on a phone; never logged or scored.
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-undulationDemo"), i + 1 < args.count, let e = Double(args[i + 1]) {
                if let j = args.firstIndex(of: "-aimDeg"), j + 1 < args.count, let d = Double(args[j + 1]) { putt.aimRad = d * .pi / 180 }
                var rs = 2.0
                if let k = args.firstIndex(of: "-liveSeconds"), k + 1 < args.count, let ls = Double(args[k + 1]) { rs = ls }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { putt.demoPutt(estimateFt: e, resultS: rs) }
            }
            // Course flow check in the Simulator: `-courseDemo "ft:aimDeg,ft:aimDeg"` taps Ready and plays these made-up
            // putts one after another (flat-green estimate ft, aim in degrees; "u" taps Undo). Never on a phone.
            if let i = args.firstIndex(of: "-courseDemo"), i + 1 < args.count {
                let shots = args[i + 1].split(separator: ",").compactMap { p -> (Double, Double)? in
                    if p == "u" { return (.nan, 0) }
                    let q = p.split(separator: ":").compactMap { Double($0) }
                    return q.isEmpty ? nil : (q[0], q.count > 1 ? q[1] : 0)
                }
                CourseDemo.run(putt, shots)
            }
            #endif
        }
        .onDisappear { putt.greenShowing = false }
        .overlay(alignment: .bottomLeading) { if physicsDebug { debugPanel } }
        // Tap to skip the celebration (the course card follows at once).
        .overlay { if putt.liveCelebration != nil { Color.clear.contentShape(Rectangle()).onTapGesture { putt.skipCelebration() } } }
        .overlay { if putt.greenMode == .course { CourseGate(putt: putt, course: putt.course) } }
        .overlay(alignment: .top) { if let r = putt.replay { replayBadge(r) } }
        .overlay(alignment: .bottom) {
            if putt.canReplay && putt.replay == nil && putt.liveCelebration == nil {   // not over the celebration text
                Button { putt.replayLast() } label: {
                    Label("Replay", systemImage: "arrow.counterclockwise.circle.fill").font(.callout.bold())
                }
                .buttonStyle(.borderedProminent).tint(.black.opacity(0.55))
                .padding(.bottom, 12)
            }
        }
    }

    /// The made-putt celebration is on screen.
    private func partyOn(_ now: Date) -> Bool {
        celebrationStart.map { let e = now.timeIntervalSince($0); return e >= 0 && e < PuttLabModel.celebrationS } ?? false
    }
    /// Course: the Round complete card is open.
    private var roundCardOpen: Bool { putt.greenMode == .course && putt.course.finished && !putt.celebrating }

    // MARK: aim

    private func aim(at pt: CGPoint, size: CGSize) {
        guard let g = GreenCam(size: size).ground(pt), g.z > 0.5 else { return }
        let a = atan2(g.x, g.z)
        putt.aimRad = min(max(a, -.pi / 4), .pi / 4)
    }

    // MARK: motion

    /// Ball position (ft) and how far into the cup drop (0...1): the virtual putt's fixed-step roll, sampled between
    /// steps at the frame's time (Groove Render draws; it never moves the ball itself). At the start before a launch.
    private func ball(_ now: Date) -> (x: Double, z: Double, drop: Double) {
        // The replay (display only) takes the ball while it plays; otherwise the putt in play.
        let shown: (PuttLabModel.VirtualPutt, Date)? = putt.replay.map { ($0.putt, $0.startedAt) }
            ?? putt.virtualPutt.map { ($0, $0.launchedAt) }
        guard let (vp, start) = shown else { return (0, 0, 0) }
        let t = now.timeIntervalSince(start)
        let s = PuttSim.sample(vp.path, at: t)
        let drop = vp.holed ? min(max((t - vp.duration) / GreenRoll.dropS, 0), 1) : 0
        return (s.x / 0.3048, s.z / 0.3048, drop)
    }

    /// The disco flag on the flagstick, and after a made putt (replay) the dance floor: the green around the cup turns
    /// into flashing 1 ft tiles, the light dims, the flag drops down the stick and turns into a disco ball that throws turning light spots around.
    /// Display only.
    private func drawDisco(_ ctx: inout GraphicsContext, _ L: GreenLayout, _ cam: GreenCam, _ size: CGSize, now: Date) {
        let target = putt.puttTargetFt, yh = L.y(0, target), sc = cam.scale(target)
        let e = celebrationStart.map { now.timeIntervalSince($0) } ?? -1
        let party = e >= 0 ? PuttLabModel.partyLevel(e) : 0, lower = e >= 0 ? PuttLabModel.discoLower(e) : 0
        let morph = e >= 0 ? PuttLabModel.discoMorph(e) : 0
        let t = now.timeIntervalSinceReferenceDate
        let spin = t.truncatingRemainder(dividingBy: 1000) * 0.6 + max(e, 0) * 2.4 * party
        let r = max(3, sc * 0.4)
        let fl = sc * 1.4, fh = sc * 0.85                       // flag size (as the old flag)
        let topY = yh + 3.8, lowY = yh + 1.05 + 0.85 / 2       // flag top; the ball sits at the flag's middle
        let attach = cam.p(0, target, topY + (lowY - topY) * lower)
        let center = CGPoint(x: attach.x, y: attach.y + fh / 2)
        if party > 0.01 {
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.01, green: 0.01, blue: 0.05).opacity(0.72 * party)))
            // Dance floor: 1 ft tiles out to ~6 ft around the cup, the cup in the middle of the centre tile.
            let beat = Int((max(e, 0) / 0.3).rounded(.down))
            for j in -6...6 {
                for i in -6...6 where !(i == 0 && j == 0) {
                    let xc = Double(i), zc = target + Double(j)
                    guard (xc * xc + Double(j * j)).squareRoot() <= 6.2, L.onGreen(xc, zc) || !L.realistic else { continue }
                    let g = ((i % 4) + 4 + (j * 3 % 4) + 4) % 4, k = (g + beat) % 4
                    guard k != 0 else { continue }      // a quarter of the tiles dark on each beat
                    let col = DiscoBall.partyWhites[(g + beat) % DiscoBall.partyWhites.count]
                    let gap = 0.05
                    var q = Path()
                    for (n, (dx, dz)) in [(-0.5, -0.5), (0.5, -0.5), (0.5, 0.5), (-0.5, 0.5)].enumerated() {
                        let x = xc + dx * (1 - gap * 2), z = zc + dz * (1 - gap * 2)
                        let pt = cam.p(x, z, L.y(x, z))
                        if n == 0 { q.move(to: pt) } else { q.addLine(to: pt) }
                    }
                    q.closeSubpath()
                    ctx.fill(q, with: .color(col.opacity((k == 2 ? 0.75 : 0.45) * party)))   // white lights, two brightnesses
                }
            }
            // The flagstick again, over the tiles behind the cup.
            let base = cam.p(0, target, yh), pw = max(2, sc * 0.05)
            ctx.fill(Path(CGRect(x: base.x - pw / 2, y: center.y, width: pw, height: base.y - center.y)),
                     with: .color(Color(white: 0.9)))
            // Light spots turning around the cup, and faint beams from the ball to some of them.
            for i in 0..<36 {
                let rr = 0.7 + 5.2 * GrooveDrop.rand(i, 1), a = GrooveDrop.rand(i, 2) * 2 * .pi + spin * (0.5 + 0.3 * GrooveDrop.rand(i, 3))
                let x = rr * cos(a), z = target + rr * sin(a)
                let p = cam.p(x, z, L.y(x, z)), s = cam.scale(z) * (0.12 + 0.08 * GrooveDrop.rand(i, 4))
                let col = DiscoBall.partyWhites[i % DiscoBall.partyWhites.count]
                if i % 3 == 0 {
                    var beam = Path(); beam.move(to: center); beam.addLine(to: p)
                    ctx.stroke(beam, with: .color(col.opacity(0.22 * party)), lineWidth: max(1, s * 0.25))
                }
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - s, y: p.y - s * 0.4, width: 2 * s, height: s * 0.8)),
                         with: .color(col.opacity(0.9 * party)))
            }
        }
        // The flag; after a made putt, once down the stick, it twirls narrower and the disco ball grows in its place.
        let pw = max(2, sc * 0.05)
        DiscoFlag.draw(&ctx, attach: CGPoint(x: attach.x + pw / 2, y: attach.y + pw * 0.3), length: fl, height: fh,
                       time: t.truncatingRemainder(dividingBy: 1000), squash: abs(cos(morph * 2 * .pi)) * (1 - morph))
        if morph > 0.01 {
            DiscoBall.draw(&ctx, at: center, r: r * (1 + 0.5 * lower) * morph, spin: spin, party: party)
        }
    }

    /// Made-putt replay: when the Groove Drop starts (the replay ball reaching the cup), nil otherwise.
    private var celebrationStart: Date? {
        guard let r = putt.replay, r.putt.holed else { return putt.liveCelebration }   // the live make (Saturday Floor)
        return r.startedAt.addingTimeInterval(r.putt.duration)
    }

    /// Made-putt replay zoom toward the cup (0...1) now.
    private func replayZoom(_ now: Date) -> Double {
        guard let r = putt.replay else { return 0 }
        return PuttLabModel.replayZoom(r.putt, t: now.timeIntervalSince(r.startedAt))
    }

    /// The cup on screen in the 2D drawing.
    private func holeOnScreen(_ size: CGSize) -> CGPoint {
        let L = layout
        return GreenCam(size: size).p(0, putt.puttTargetFt, L.y(0, putt.puttTargetFt))
    }

    /// Replay banner: distance the ball has travelled along its path so far (simulated roll, ft), then the total.
    private func replayBadge(_ r: PuttLabModel.Replay) -> some View {
        TimelineView(.animation(minimumInterval: 1 / 20)) { tl in
            let t = tl.date.timeIntervalSince(r.startedAt)
            let s = PuttSim.sample(r.putt.path, at: t)
            let total = PuttSim.sample(r.putt.path, at: r.putt.duration).distance / 0.3048
            VStack(spacing: 2) {
                Label("REPLAY", systemImage: "play.fill").font(.caption.bold()).foregroundStyle(.yellow)
                Text(String(format: "%.1f ft", s.distance / 0.3048)).font(.title2.bold().monospacedDigit())
                Text(s.done ? String(format: "travelled on the green%@ · simulated roll", r.putt.holed ? ", into the cup" : "")
                            : String(format: "of %.1f ft", total))
                    .font(.caption).foregroundStyle(.white.opacity(0.85))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14).padding(.vertical, 6)
            .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
            .padding(.top, 10)
        }
        .allowsHitTesting(false)
    }

    /// Developer readout (milestone 14): the physics state under the ball now.
    private var debugPanel: some View {
        TimelineView(.animation(minimumInterval: 1 / 15)) { tl in
            let vp = putt.virtualPutt, a = RollEstimate.deceleration(stimpFt: putt.puttStimpFt)
            let t = vp.map { max(tl.date.timeIntervalSince($0.launchedAt), 0) } ?? 0
            let s = vp.map { PuttSim.sample($0.path, at: t) }
            let x = s?.x ?? 0, z = s?.z ?? 0, srf = putt.surface
            let g = srf.gradient(x, z)
            let slope = 100 * (g.0 * g.0 + g.1 * g.1).squareRoot()
            let elev = (srf.height(x, z) - srf.height(0, 0)) * 1000
            VStack(alignment: .leading, spacing: 1) {
                Text("Physics · \(putt.lifecyclePhase.rawValue)").bold()
                Text(String(format: "t %.2f s   dist %.2f m (%.1f ft)", min(t, vp?.duration ?? 0), s?.distance ?? 0, (s?.distance ?? 0) / 0.3048))
                Text(String(format: "speed %.2f m/s   accel %+.2f m/s²", s?.speed ?? 0, s?.accel ?? 0))
                Text(String(format: "slope %.1f%%   elevation %+.0f mm", slope, elev))
                Text(String(format: "resistance %.3f m/s² (Stimp %.1f)", a, putt.puttStimpFt))
                if let vp, !vp.cupEvents.isEmpty, t >= vp.duration {   // after the roll: no spoilers
                    Text("cup: " + vp.cupEvents.map { $0.replacingOccurrences(of: "_", with: " ") }.joined(separator: ", then "))
                }
                if let vp { Text(String(format: "from %@%@", vp.source, vp.launchDelayS.map { String(format: ", launched %.2f s after roll", $0) } ?? "")) }
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.white)
            .padding(8)
            .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
            .padding(.leading, 10).padding(.bottom, 150)
        }
        .allowsHitTesting(false)
    }

    private func drawMoving(_ ctx: inout GraphicsContext, _ size: CGSize, now: Date) {
        let L = layout, cam = GreenCam(size: size)
        drawDisco(&ctx, L, cam, size, now: now)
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
        // Path rolled so far, then the ball.
        let b = ball(now)
        // Trail: exactly where the ball has been drawn this putt (live route, early path, scored path).
        var path = Path()
        if let key = putt.replay.map({ 1_000_000 + $0.id }) ?? putt.virtualPutt?.id {   // a fresh trail per putt and replay
            if trailFor != key { trail.reset(); DispatchQueue.main.async { trailFor = key } }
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
        let inches = putt.puttTargetFt * tan(putt.aimRad) * 12
        if abs(inches) < 0.5 { return "Aim: straight at the hole" }
        return abs(inches) < 24 ? String(format: "Aim: %.0f in %@ of the hole", abs(inches), inches > 0 ? "right" : "left")
            : String(format: "Aim: %.1f ft %@ of the hole", abs(inches) / 12, inches > 0 ? "right" : "left")
    }

    @ViewBuilder private var caption: some View {
        VStack(alignment: .leading, spacing: 2) {
            if putt.inCourse, let h = putt.course.hole {
                // Course: hole, par, stroke, distance to the cup and the rise or fall to it.
                Text("\(h.name) · Par \(h.par)").font(.headline)
                if !putt.course.holeComplete {
                    let e = putt.course.elevationIn
                    Text(String(format: "Stroke %d · %.1f ft · %@", putt.course.strokeNumber, putt.course.distanceFt,
                                abs(e) < 0.5 ? "level" : String(format: "%.0f in %@", abs(e), e > 0 ? "uphill" : "downhill")))
                        .font(.callout.monospacedDigit())
                }
            } else {
                Text(String(format: "Hole %.1f ft · %@ green", putt.puttTargetFt, putt.severity.rawValue))
                    .font(.headline.monospacedDigit())
            }
            Text(aimText).font(.callout.monospacedDigit())
            if putt.lifecyclePhase == .result || putt.lifecyclePhase == .rearming, let row = latest {
                if let note = row.course {
                    Text(note).font(.title3.bold()).foregroundStyle(row.holed ? .green : .white)
                } else {
                    if row.holed { Text("In the cup!").font(.headline) }
                    Text(row.tier?.name ?? "").font(.title.bold()).foregroundStyle(tierColor(row.tier))
                }
                if !row.holed, let d = row.fromHoleFt {
                    Text(String(format: "%.1f ft from the hole · simulated roll", d)).font(.callout.monospacedDigit())
                }
            } else if putt.lifecyclePhase == .detecting {
                Text("Reading the putt…").font(.caption).foregroundStyle(.white.opacity(0.8))
            } else if putt.lifecyclePhase == .ready {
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
