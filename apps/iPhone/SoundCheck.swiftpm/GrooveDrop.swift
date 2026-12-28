import SwiftUI

/// "Groove Drop" (2026-12-27): the made-putt celebration on the replay, drawn at the cup's screen point. Sound-wave /
/// record-groove rings ripple out across the green (flattened like the green in perspective), music notes burst up out
/// of the cup and drift away, and "IN THE GROOVE!" pops in above it. Display only; driven by the time since the drop.
struct GrooveDrop: View {
    let start: Date
    let at: CGPoint          // the cup on screen
    let scale: Double        // grows the drawing with the zoom (1 = normal)

    static let notes = ["♪", "♫", "♬", "♩", "♪", "♫"]
    static let colors: [Color] = [.yellow, .pink, .cyan, .mint, .orange, .purple]

    /// Fixed "random" numbers so every replay of the same putt looks the same.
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
                    c.translateBy(x: at.x, y: above > 150 ? above : at.y + 80 * s)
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
