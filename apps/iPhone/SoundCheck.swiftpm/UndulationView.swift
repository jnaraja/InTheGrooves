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
private struct GreenLayout {
    static let exaggeration = 6.0
    static let ftPerM = 1 / 0.3048
    let surface: GreenSurface, target: Double
    var far: Double { target + 4 }
    var midZ: Double { far / 2 - 0.5 }
    var halfL: Double { far / 2 + 2.5 }
    var halfW: Double { max(5, far * 0.45) }
    func onGreen(_ x: Double, _ z: Double) -> Bool {
        let u = x / halfW, v = (z - midZ) / halfL
        return u * u + v * v <= 1
    }
    /// Height in feet, exaggerated for drawing.
    func y(_ x: Double, _ z: Double) -> Double {
        surface.height(x / Self.ftPerM, z / Self.ftPerM) * Self.ftPerM * Self.exaggeration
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
    let stops: [(Double, (Double, Double, Double))] = [(0, (0.13, 0.50, 0.24)), (1.5, (0.42, 0.68, 0.20)),
                                                       (3, (0.88, 0.80, 0.16)), (4.5, (0.95, 0.52, 0.12)), (6, (0.85, 0.22, 0.15))]
    let p = min(max(pct, 0), 6)
    for i in 1..<stops.count where p <= stops[i].0 {
        let (p0, c0) = stops[i - 1], (p1, c1) = stops[i]
        let t = (p - p0) / (p1 - p0)
        return Color(red: c0.0 + (c1.0 - c0.0) * t, green: c0.1 + (c1.1 - c0.1) * t, blue: c0.2 + (c1.2 - c0.2) * t)
    }
    return Color(red: 0.85, green: 0.22, blue: 0.15)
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
            // Rough: longer grass in clumps of blades, colours varied.
            var rough = Path(); rough.addRect(CGRect(x: 0, y: cam.horizon, width: w, height: h - cam.horizon))
            ctx.fill(rough, with: .linearGradient(Gradient(colors: [Color(red: 0.20, green: 0.36, blue: 0.16),
                                                                    Color(red: 0.19, green: 0.42, blue: 0.15)]),
                                                  startPoint: CGPoint(x: 0, y: cam.horizon), endPoint: CGPoint(x: 0, y: h)))
            let roughW = L.halfW + 1.2, roughL = L.halfL + 1.2
            for _ in 0..<4500 {
                let sx0 = Double.random(in: 0...w, using: &rng)
                let sy0 = cam.horizon + (h - cam.horizon) * pow(Double.random(in: 0.002...1, using: &rng), 1.5)
                guard let g = cam.ground(CGPoint(x: sx0, y: sy0)) else { continue }
                let u = g.x / roughW, v = (g.z - L.midZ) / roughL
                if u * u + v * v < 1 { continue }
                let sc = cam.scale(g.z)
                let clumpTone = Double.random(in: -0.05...0.06, using: &rng)
                // A darker patch under the clump, then its blades.
                ctx.fill(Path(ellipseIn: CGRect(x: sx0 - sc * 0.12, y: sy0 - sc * 0.02, width: sc * 0.24, height: sc * 0.05)),
                         with: .color(.black.opacity(0.10)))
                for _ in 0..<4 {
                    let sx = sx0 + Double.random(in: -0.09...0.09, using: &rng) * sc
                    let len = sc * Double.random(in: 0.05...0.14, using: &rng)
                    let lean = len * Double.random(in: -0.45...0.45, using: &rng)
                    let tone = clumpTone + Double.random(in: -0.04...0.06, using: &rng)
                    var blade = Path(); blade.move(to: CGPoint(x: sx, y: sy0))
                    blade.addQuadCurve(to: CGPoint(x: sx + lean, y: sy0 - len), control: CGPoint(x: sx, y: sy0 - len * 0.6))
                    ctx.stroke(blade, with: .color(Color(red: 0.22 + tone, green: 0.45 + tone * 1.6, blue: 0.15 + tone * 0.4)),
                               lineWidth: max(0.5, sc * 0.011))
                }
            }
            // Haze near the horizon (under the green and the flag).
            ctx.fill(Path(CGRect(x: 0, y: cam.horizon, width: w, height: (h - cam.horizon) * 0.3)),
                     with: .linearGradient(Gradient(colors: [skyLow.opacity(0.4), skyLow.opacity(0)]),
                                           startPoint: CGPoint(x: 0, y: cam.horizon), endPoint: CGPoint(x: 0, y: cam.horizon + (h - cam.horizon) * 0.3)))
            // Collar (fringe): a band of slightly longer grass around the green, with grain.
            var collar = Path()
            for i in 0...96 {
                let a = Double(i) / 96 * 2 * .pi
                let ox = (L.halfW + 0.9) * cos(a), oz = L.midZ + (L.halfL + 0.9) * sin(a)
                let pt = cam.p(ox, oz, L.y(ox, oz))
                if i == 0 { collar.move(to: pt) } else { collar.addLine(to: pt) }
            }
            collar.closeSubpath()
            ctx.fill(collar, with: .color(Color(red: 0.18, green: 0.46, blue: 0.19)))
            var cctx = ctx
            cctx.clip(to: collar)
            grain(&cctx, cam, rng: &rng, in: collar.boundingRect, count: 5000, size: 0.016, alpha: 0.07)
            // The green's outline, draped; cells are clipped to it (a smooth edge, not steps).
            var outline = Path()
            for i in 0...96 {
                let a = Double(i) / 96 * 2 * .pi
                let ox = L.halfW * cos(a), oz = L.midZ + L.halfL * sin(a)
                let pt = cam.p(ox, oz, L.y(ox, oz))
                if i == 0 { outline.move(to: pt) } else { outline.addLine(to: pt) }
            }
            outline.closeSubpath()
            var gctx = ctx      // a copy: only the green and grid are clipped, not the flag above them
            gctx.clip(to: outline)
            // Green cells, far to near, 0.5 ft.
            let cell = 0.5
            var z = L.midZ + L.halfL
            while z > L.midZ - L.halfL - cell {
                var x = -L.halfW
                while x < L.halfW {
                    let cx = x + cell / 2, cz = z - cell / 2
                    if L.onGreen(cx * 0.92, (cz - L.midZ) * 0.92 + L.midZ) || L.onGreen(cx, cz) {
                        var q = Path()
                        q.move(to: cam.p(x, z - cell, L.y(x, z - cell)))
                        q.addLine(to: cam.p(x + cell, z - cell, L.y(x + cell, z - cell)))
                        q.addLine(to: cam.p(x + cell, z, L.y(x + cell, z)))
                        q.addLine(to: cam.p(x, z, L.y(x, z)))
                        q.closeSubpath()
                        // Sunlight from the upper left on the (exaggerated) slope, mowing stripes, a little grain.
                        let gr = L.surface.gradient(cx / GreenLayout.ftPerM, cz / GreenLayout.ftPerM)
                        let E = GreenLayout.exaggeration
                        let nx = -gr.0 * E, nz = -gr.1 * E, nn = (nx * nx + 1 + nz * nz).squareRoot()
                        let lx = -0.45, ly = 0.85, lz = 0.28, ln = (lx * lx + ly * ly + lz * lz).squareRoot()
                        let light = (nx * lx + ly + nz * lz) / (nn * ln) / (ly / ln)     // 1 on flat ground
                        let shade = min(max(1 + (light - 1) * 1.5, 0.75), 1.2)
                        // Mown bands across the line, 2 ft wide (on cell edges, so no stair steps).
                        let stripe = Int((cz / 2).rounded(.down)) & 1 == 0 ? 0.03 : -0.02
                        let grain = 0.0
                        let base: (Double, Double, Double)
                        if showMap {
                            let c = UIColor(slopeColor(L.slope(cx, cz)))
                            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                            c.getRed(&r, green: &g, blue: &b, alpha: &a)
                            base = (Double(r), Double(g), Double(b))
                        } else {
                            base = (0.24 + stripe * 0.6 + grain, 0.58 + stripe + grain * 1.5, 0.25 + stripe * 0.4 + grain)
                        }
                        let k = showMap ? 1 + (shade - 1) * 0.5 : shade
                        let color = Color(red: min(base.0 * k, 1), green: min(base.1 * k, 1), blue: min(base.2 * k, 1))
                        gctx.fill(q, with: .color(color))
                        gctx.stroke(q, with: .color(color), lineWidth: 0.6)  // hide hairline seams
                    }
                    x += cell
                }
                z -= cell
            }
            // Fine grain of the cut grass, and a soft sheen toward the far side (low sun).
            grain(&gctx, cam, rng: &rng, in: outline.boundingRect, count: 12000, size: 0.009, alpha: 0.045)
            gctx.fill(outline, with: .linearGradient(Gradient(colors: [.white.opacity(0.10), .white.opacity(0)]),
                                                     startPoint: CGPoint(x: 0, y: outline.boundingRect.minY),
                                                     endPoint: CGPoint(x: 0, y: outline.boundingRect.midY)))
            // Grid draped over the green, every foot.
            let grid = GraphicsContext.Shading.color(.white.opacity(showMap ? 0.28 : 0.18))
            for gx in stride(from: -Double(Int(L.halfW)), through: L.halfW, by: 1) {
                var line = Path(), started = false
                for gz in stride(from: L.midZ - L.halfL, through: L.midZ + L.halfL, by: 0.25) {
                    guard L.onGreen(gx, gz) else { started = false; continue }
                    let pt = cam.p(gx, gz, L.y(gx, gz))
                    if started { line.addLine(to: pt) } else { line.move(to: pt); started = true }
                }
                gctx.stroke(line, with: grid, lineWidth: 1)
            }
            for gz in stride(from: (L.midZ - L.halfL).rounded(.up), through: L.midZ + L.halfL, by: 1) {
                var line = Path(), started = false
                for gx in stride(from: -L.halfW, through: L.halfW, by: 0.25) {
                    guard L.onGreen(gx, gz) else { started = false; continue }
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

    /// Tiny light and dark specks, sized by distance, inside `rect` (the caller clips).
    private func grain(_ c: inout GraphicsContext, _ cam: GreenCam, rng: inout SplitMix, in rect: CGRect, count: Int,
                       size: Double, alpha: Double) {
        for _ in 0..<count {
            let sx = Double.random(in: rect.minX...rect.maxX, using: &rng)
            let sy = Double.random(in: max(rect.minY, cam.horizon + 2)...max(rect.maxY, cam.horizon + 3), using: &rng)
            guard let g = cam.ground(CGPoint(x: sx, y: sy)) else { continue }
            let r = max(0.4, cam.scale(g.z) * size * Double.random(in: 0.6...1.4, using: &rng))
            let light = Bool.random(using: &rng)
            c.fill(Path(ellipseIn: CGRect(x: sx - r, y: sy - r * 0.6, width: 2 * r, height: r * 1.2)),
                   with: .color((light ? Color(red: 0.85, green: 1, blue: 0.7) : Color.black).opacity(alpha * (light ? 1 : 1.4))))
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
private final class FlowDots {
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
            if dots[i].age > dots[i].life || !L.onGreen(dots[i].x, dots[i].z) {
                dots[i] = spawn(L, lateral: dots[i].lateral, age: 0)
            }
        }
    }

    /// A dot on a random grid line (lines every foot), at a random place along it.
    private func spawn(_ L: GreenLayout, lateral: Bool, age: Double) -> Dot {
        while true {
            var x = Double.random(in: -L.halfW...L.halfW, using: &rng)
            var z = Double.random(in: (L.midZ - L.halfL)...(L.midZ + L.halfL), using: &rng)
            if lateral { z = z.rounded() } else { x = x.rounded() }
            if L.onGreen(x, z) {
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

struct UndulationView: View {
    @ObservedObject var putt: PuttLabModel
    @ObservedObject var live: LiveBall
    @AppStorage("undulationSlopeMap") private var showMap = true
    @AppStorage("undulationFlowDots") private var showDots = true

    private enum Mode {
        case idle
        case live
        case carry(s0: Double, v0: Double, t0: Date)
        case final(row: PhonePuttRow, cum: [Double], i0: Int, t0: Date, speedup: Double, off: (Double, Double))
    }
    @State private var mode: Mode = .idle
    @State private var animating = false
    @State private var dots = FlowDots()
    @State private var route = LiveRoute()

    private static let ballR = 0.07
    private static let maxPlayS = 8.0
    private static let blendS = 0.6   // s to slide from the live route onto the simulated path

    private var latest: PhonePuttRow? { putt.putts.first { $0.speedMps != nil && $0.estimateFt != nil && $0.undulation } }
    private var greenDecel: Double { RollEstimate.deceleration(stimpFt: putt.stimpFt) / RollEstimate.metersPerFoot }
    private var layout: GreenLayout { GreenLayout(surface: putt.surface, target: putt.targetFt) }

    var body: some View {
        GeometryReader { geo in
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
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1 + ls) { finish(with: p) }
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { finish(with: p) }
                }
            }
            #endif
        }
        .onDisappear { putt.greenShowing = false }
        .onChange(of: live.rollID) { _, _ in route.reset(aim: putt.aimRad); mode = .live; animating = true }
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

    /// The timed putt arrived: play its simulated path from where the drawn ball already is (same distance rolled).
    private func finish(with p: PhonePuttRow) {
        guard p.simPath.count > 1 else { return }
        let now = Date()
        var sNow = 0.0, off = (0.0, 0.0)
        switch mode {
        case .live, .carry:
            route.advance(layout, to: straightS(now), v: straightV(now))
            sNow = straightS(now) * 0.3048   // m
        default: route.reset(aim: putt.aimRad)
        }
        var cum = [0.0]
        for i in 1..<p.simPath.count {
            let a = p.simPath[i - 1], b = p.simPath[i]
            cum.append(cum[i - 1] + hypot(b.0 - a.0, b.1 - a.1))
        }
        let i0 = cum.firstIndex { $0 >= sNow } ?? (cum.count - 1)
        if sNow > 0 {   // where the drawn ball is vs the simulated path at the same distance: faded out
            let q = p.simPath[i0]
            off = (route.x - q.0 / 0.3048, route.z - q.1 / 0.3048)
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
        var trail = Path()
        func add(_ x: Double, _ z: Double) {
            let pt = cam.p(x, z, L.y(x, z) + 0.02)
            if trail.isEmpty { trail.move(to: pt) } else { trail.addLine(to: pt) }
        }
        switch mode {
        case .live, .carry:
            for q in route.points { add(q.0, q.1) }
            add(b.x, b.z)
        case .final(let row, _, let i0, let t0, let speedup, _):
            let t = max(now.timeIntervalSince(t0), 0) * speedup  // the timeline's date can be just before t0
            let iNow = min(i0 + Int(t / PuttSim.dt), row.simPath.count - 1)
            let ft = 1 / 0.3048
            if i0 > 0, route.points.count > 1 {
                for q in route.points { add(q.0, q.1) }   // the part drawn live, then the simulated rest
            } else {
                for i in stride(from: 0, to: i0, by: 4) { add(row.simPath[i].0 * ft, row.simPath[i].1 * ft) }
            }
            if iNow > i0 { for i in stride(from: i0, through: iNow, by: 4) { add(row.simPath[i].0 * ft, row.simPath[i].1 * ft) } }
            add(b.x, b.z)
        case .idle: break
        }
        if !trail.isEmpty {
            ctx.stroke(trail, with: .color(.white.opacity(0.45)), style: StrokeStyle(lineWidth: 2, dash: [3, 5]))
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
