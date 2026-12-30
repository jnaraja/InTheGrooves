import SwiftUI

/// "Groove Drop" (2026-12-27): the made-putt celebration on the replay, drawn at the cup's screen point. Sound-wave /
/// record-groove rings ripple out across the green (flattened like the green in perspective), music notes burst up out
/// of the cup and drift away, and "IN THE GROOVE!" pops in above it. Display only; driven by the time since the drop.
struct GrooveDrop: View {
    let start: Date
    let at: CGPoint          // the cup on screen
    let scale: Double        // grows the drawing with the zoom (1 = normal)
    /// Where the title goes, in points from the cup (before `scale`); nil: above the cup, below it if the cup is high.
    var titleDY: Double? = nil

    static let notes = ["♪", "♫", "♬", "♩", "♪", "♫"]
    static let colors: [Color] = [.yellow, .pink, .cyan, .mint, .orange, .purple]

    /// Fixed "random" numbers so every replay of the same putt looks the same.
    static func rand(_ i: Int, _ k: Int) -> Double { r(i, k) }
    private static func r(_ i: Int, _ k: Int) -> Double {
        let x = sin(Double(i * 127 + k * 311) * 12.9898) * 43758.5453
        return x - floor(x)
    }

    var body: some View {
        TimelineView(.animation) { tl in
            Canvas { ctx, _ in
                let e = tl.date.timeIntervalSince(start)
                guard e >= 0, e <= PuttLabModel.celebrationS else { return }
                let s = scale
                // Rings: four grooves, one after another, spreading and fading.
                for i in 0..<4 {
                    let p = (e - Double(i) * 0.18) / 1.3
                    guard p > 0, p < 1 else { continue }
                    let rx = (14 + 170 * p) * s, ry = rx * 0.38
                    let rect = CGRect(x: at.x - rx, y: at.y - ry, width: 2 * rx, height: 2 * ry)
                    ctx.stroke(Path(ellipseIn: rect), with: .color(Self.colors[i].opacity(0.85 * (1 - p))),
                               lineWidth: (4 - 2.5 * p) * s)
                }
                // Notes: up out of the cup, outward, a little sway; pop in, fade near the end.
                for i in 0..<14 {
                    let t0 = Self.r(i, 1) * 0.35
                    let u = e - t0
                    guard u > 0 else { continue }
                    let ang = (Self.r(i, 2) - 0.5) * 2.4                    // spread around straight up
                    let v = (120 + 110 * Self.r(i, 3)) * s
                    let x = at.x + sin(ang) * v * u + sin(u * 6 + Double(i)) * 6 * s
                    let y = at.y - cos(ang) * v * u + 40 * u * u * s      // up, slowing
                    let pop = min(u / 0.18, 1)
                    let fade = max(0, min(1, (PuttLabModel.celebrationS - 0.6 - e) / 0.8))
                    guard fade > 0 else { continue }
                    var c = ctx
                    c.opacity = fade
                    c.translateBy(x: x, y: y)
                    c.rotate(by: .degrees(sin(u * 4 + Double(i)) * 18))
                    c.scaleBy(x: pop, y: pop)
                    let size = (24 + 16 * Self.r(i, 4)) * s
                    c.draw(Text(Self.notes[i % Self.notes.count]).font(.system(size: size, weight: .bold))
                            .foregroundStyle(Self.colors[i % Self.colors.count]), at: .zero)
                }
                // Title: springs in, then fades at the end.
                let ti = e - 0.25
                if ti > 0 {
                    let spring = 1 + 0.25 * exp(-ti * 6) * sin(ti * 18)
                    let k = min(ti / 0.25, 1) * spring
                    var c = ctx
                    c.opacity = max(0, min(1, (PuttLabModel.celebrationS - e) / 0.5))
                    // Above the cup, or below it when the cup is high on screen (under the replay banner).
                    let above = at.y - 95 * s
                    c.translateBy(x: at.x, y: titleDY.map { at.y + $0 * s } ?? (above > 150 ? above : at.y + 80 * s))
                    c.scaleBy(x: k, y: k)
                    let title = Text("IN THE GROOVE!").font(.system(size: 34, weight: .black, design: .rounded))
                    c.draw(title.foregroundStyle(.black.opacity(0.35)), at: CGPoint(x: 2, y: 3))
                    c.draw(title.foregroundStyle(LinearGradient(colors: [.yellow, .orange, .pink],
                                                                startPoint: .leading, endPoint: .trailing)), at: .zero)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// The disco ball that stands in for the flag (2026-12-28, Jonathan: "turn the flag into a disco ball"), drawn in 2D:
/// mirror tiles on a sphere, lit from the upper left, a few tiles catching the light, turning with `spin` (radians).
enum DiscoBall {
    /// Party lights (2026-12-28, Jonathan: white lights, not colours): bright, warm and cool white.
    static let partyWhites: [Color] = [.white, Color(red: 1, green: 0.95, blue: 0.82), Color(red: 0.86, green: 0.93, blue: 1)]
    static let partyColors: [Color] = [Color(red: 1, green: 0.2, blue: 0.75), Color(red: 0.2, green: 0.9, blue: 1),
                                       Color(red: 1, green: 0.85, blue: 0.2), Color(red: 0.65, green: 0.35, blue: 1),
                                       Color(red: 1, green: 0.5, blue: 0.15), Color(red: 0.4, green: 1, blue: 0.45)]

    static func draw(_ ctx: inout GraphicsContext, at c: CGPoint, r: Double, spin: Double, party: Double = 0) {
        guard r > 1 else { return }
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)),
                 with: .radialGradient(Gradient(colors: [Color(white: 0.42), Color(white: 0.16)]),
                                       center: CGPoint(x: c.x - r * 0.3, y: c.y - r * 0.35), startRadius: 0, endRadius: r * 1.2))
        let ln = (0.25 + 0.36 + 0.64).squareRoot(), lx = -0.5 / ln, ly = 0.6 / ln, lz = 0.8 / ln
        let bands = r < 8 ? 5 : 9
        for j in 0..<bands {
            let la0 = -Double.pi / 2 + Double.pi * Double(j) / Double(bands), la1 = la0 + Double.pi / Double(bands)
            let lm = (la0 + la1) / 2, n = max(6, Int((Double(bands) * 4 * cos(lm)).rounded()))
            for i in 0..<n {
                let w = 2 * Double.pi / Double(n)
                let lo0 = spin + Double(i) * w, lo1 = lo0 + w, lom = (lo0 + lo1) / 2
                let nz = cos(lm) * cos(lom)
                guard nz > 0.05 else { continue }
                func pt(_ la: Double, _ lo: Double) -> CGPoint {
                    let x = r * cos(la) * sin(lo), y = -r * sin(la), cx = r * cos(lm) * sin(lom), cy = -r * sin(lm)
                    return CGPoint(x: c.x + cx + (x - cx) * 0.84, y: c.y + cy + (y - cy) * 0.84)
                }
                var q = Path()
                q.move(to: pt(la0, lo0)); q.addLine(to: pt(la0, lo1)); q.addLine(to: pt(la1, lo1)); q.addLine(to: pt(la1, lo0))
                q.closeSubpath()
                let nx = cos(lm) * sin(lom), ny = sin(lm)
                let d = max(0, nx * lx + ny * ly + nz * lz)
                let h = hash(j, i)
                var col = Color(white: min(1, 0.35 + 0.5 * d + 0.25 * (h - 0.5)))
                if pow(d, 8) > 0.6 || h > 0.93 { col = .white }                        // tiles catching the light
                if party > 0, hash(j, i + 97) > 0.75 { col = .white }                    // more tiles flashing at the party
                ctx.fill(q, with: .color(col))
            }
        }
        // Glint: a small four-point star on the lit side.
        let g = CGPoint(x: c.x - r * 0.38, y: c.y - r * 0.42), gs = r * (0.55 + 0.25 * sin(spin * 5))
        var star = Path()
        star.move(to: CGPoint(x: g.x - gs, y: g.y)); star.addLine(to: CGPoint(x: g.x + gs, y: g.y))
        star.move(to: CGPoint(x: g.x, y: g.y - gs)); star.addLine(to: CGPoint(x: g.x, y: g.y + gs))
        ctx.stroke(star, with: .color(.white.opacity(0.9)), lineWidth: max(1, r * 0.08))
    }

    private static func hash(_ i: Int, _ j: Int) -> Double {
        let x = sin(Double(i * 113 + j * 271) * 12.9898) * 43758.5453
        return x - floor(x)
    }
}
