import GrooveCore
import SwiftUI

/// One putt on the drawn green: when the ball reaches the hole, stops or drops. Shared by the animation and the
/// sounds (PuttLabModel), so the sound comes when the ball arrives.
struct GreenRoll {
    static let holeR = 0.177            // ft (108 mm cup)
    static let maxRollS = 6.0           // longest roll shown (s): very long putts are sped up
    /// A ball on line drops if its roll would have ended from the cup's front edge to 17 in past it
    /// (a published putting guideline, not measured here). Display only: the score is by distance alone.
    static let holedPastFt = 17.0 / 12
    static let dropS = 0.35

    let estimateFt: Double, targetFt: Double, decelFtS2: Double

    init?(_ p: PhonePuttRow, stimpFt: Double) {
        guard let e = p.estimateFt, let t = p.targetFt else { return nil }
        estimateFt = max(e, 0); targetFt = t
        decelFtS2 = RollEstimate.deceleration(stimpFt: p.stimpAtPutt ?? stimpFt) / RollEstimate.metersPerFoot
    }

    var holed: Bool { estimateFt >= targetFt - Self.holeR && estimateFt <= targetFt + Self.holedPastFt }
    /// Time to roll out the whole estimate (even slowing), capped.
    var stopS: Double { estimateFt > 0 ? min((2 * estimateFt / decelFtS2).squareRoot(), Self.maxRollS) : 0 }
    /// Distance (ft) at time t: d = E * (1 - (1 - t/T)^2).
    func ft(at t: Double) -> Double {
        let T = stopS
        guard T > 0 else { return estimateFt }
        let u = min(max(t / T, 0), 1)
        return estimateFt * (1 - (1 - u) * (1 - u))
    }
    /// When a holed ball reaches the cup's centre (or stops, if it stops in the cup's front half).
    var reachS: Double {
        guard estimateFt > 0 else { return 0 }
        return stopS * (1 - (1 - min(targetFt / estimateFt, 1)).squareRoot())
    }
    /// When the animation (and the result sound) ends.
    var endS: Double { holed ? reachS + Self.dropS : stopS }
}

/// Milestone 11: the putting green, seen from behind the ball (golfer's view). After each scored putt the ball rolls
/// straight at the hole and stops at the ESTIMATED roll (RollEstimate at the green speed set for that putt), slowing
/// evenly as on that green. Distance only: the putt's left/right line is not measured (not validated), so the ball
/// always rolls on the target line.
struct GreenView: View {
    @ObservedObject var putt: PuttLabModel

    /// The putt being shown; its roll starts when it arrives.
    @State private var shown: PhonePuttRow?
    @State private var rollStart = Date.distantPast
    /// True only while the ball rolls: the screen is redrawn at 60 Hz then, and not at all otherwise
    /// (a busy screen was a suspect for the camera's frame drops).
    @State private var animating = false

    private static let ballR = 0.07       // ft (42.7 mm ball)
    private static let holeR = GreenRoll.holeR

    private var latest: PhonePuttRow? { putt.putts.first { $0.speedMps != nil && $0.estimateFt != nil } }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !animating)) { tl in
            Canvas { ctx, size in draw(&ctx, size, now: tl.date) }
        }
        .overlay(alignment: .topLeading) { caption }
        .background(Color(red: 0.05, green: 0.07, blue: 0.12))
        .onAppear {
            shown = latest?.targetFt == putt.targetFt ? latest : nil; rollStart = .distantPast
            #if targetEnvironment(simulator)
            // Layout check in the Simulator only (no camera there): `-greenDemo 6.8` rolls a made-up putt.
            // Never on a phone; never logged or scored.
            if let i = ProcessInfo.processInfo.arguments.firstIndex(of: "-greenDemo"),
               i + 1 < ProcessInfo.processInfo.arguments.count,
               let e = Double(ProcessInfo.processInfo.arguments[i + 1]) {
                var p = PhonePuttRow(when: Date(), timeText: "", speedText: "")
                p.speedMps = 1; p.estimateFt = e; p.targetFt = putt.targetFt; p.stimpAtPutt = putt.stimpFt
                let miss = e - putt.targetFt
                p.missFt = miss; p.tier = GrooveTier.forMiss(ft: miss)
                shown = p; rollStart = Date().addingTimeInterval(1); animating = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1 + duration(p) + 0.15) { animating = false }
            }
            #endif
        }
        .onChange(of: latest?.id) { _, _ in
            guard let p = latest else { return }
            shown = p
            rollStart = Date()
            animating = true
            let id = p.id
            DispatchQueue.main.asyncAfter(deadline: .now() + duration(p) + 0.15) {
                if shown?.id == id { animating = false }
            }
        }
        // A new target clears the green: the ball waits at the start again.
        .onChange(of: putt.targetFt) { _, _ in shown = nil; animating = false }
    }

    // MARK: roll in time (constant slowing from the start, as on a green of the putt's speed)

    private func roll(_ p: PhonePuttRow) -> GreenRoll? { GreenRoll(p, stimpFt: putt.stimpFt) }

    /// Whole animation time (roll, and the drop when holed).
    private func duration(_ p: PhonePuttRow) -> Double { roll(p)?.endS ?? 0 }

    // MARK: drawing

    private struct Camera {
        let F: Double, D: Double, H: Double, cx: Double, horizon: Double
        /// Green point (x across, z along the line from the ball, y up; ft) to the screen.
        func p(_ x: Double, _ z: Double, _ y: Double = 0) -> CGPoint {
            let d = max(z + D, 0.05)
            return CGPoint(x: cx + F * x / d, y: horizon + F * (H - y) / d)
        }
        func scale(_ z: Double) -> Double { F / max(z + D, 0.05) }
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize, now: Date) {
        let target = putt.targetFt
        let est = shown?.estimateFt ?? 0
        let far = max(target, est) + 3            // the green runs a little past the hole or the ball
        // Eye 4 ft up, 8 ft behind the ball (gentler perspective: far feet not squashed); ball near the bottom, horizon near the top.
        let w = size.width, h = size.height
        let D = 8.0, H = 4.0
        let horizon = h * 0.22
        let F = (h * 0.86 - horizon) * D / H
        let cam = Camera(F: F, D: D, H: H, cx: w * 0.62, horizon: horizon)  // line right of centre: the small camera sits bottom-left

        // Fringe (everything below the horizon), then the green, an oval around the line.
        var fringe = Path(); fringe.addRect(CGRect(x: 0, y: horizon, width: w, height: h - horizon))
        ctx.fill(fringe, with: .linearGradient(Gradient(colors: [Color(red: 0.06, green: 0.22, blue: 0.10),
                                                                 Color(red: 0.10, green: 0.36, blue: 0.16)]),
                                               startPoint: CGPoint(x: 0, y: horizon), endPoint: CGPoint(x: 0, y: h)))
        let midZ = far / 2 - 0.5, halfL = far / 2 + 2.5, halfW = max(4.5, far * 0.45)
        var green = Path()
        for i in 0...72 {
            let a = Double(i) / 72 * 2 * .pi
            let pt = cam.p(halfW * cos(a), midZ + halfL * sin(a))
            if i == 0 { green.move(to: pt) } else { green.addLine(to: pt) }
        }
        green.closeSubpath()
        ctx.fill(green, with: .color(Color(red: 0.20, green: 0.62, blue: 0.28)))

        // Mowing stripes every 2 ft, clipped to the green.
        ctx.drawLayer { l in
            l.clip(to: green)
            var z = -3.0, dark = false
            while z < far + 3 {
                if dark {
                    var s = Path()
                    s.move(to: cam.p(-30, z)); s.addLine(to: cam.p(30, z))
                    s.addLine(to: cam.p(30, z + 2)); s.addLine(to: cam.p(-30, z + 2)); s.closeSubpath()
                    l.fill(s, with: .color(.black.opacity(0.08)))
                }
                dark.toggle(); z += 2
            }
        }

        // Foot marks along the right of the line, numbered every 2 ft.
        for ft in stride(from: 1, through: Int(far), by: 1) {
            let z = Double(ft)
            var m = Path(); m.move(to: cam.p(1.8, z)); m.addLine(to: cam.p(2.2, z))
            ctx.stroke(m, with: .color(.white.opacity(0.35)), lineWidth: 1.5)
            if ft % 2 == 0 {
                ctx.draw(Text("\(ft)").font(.system(size: max(9, min(16, cam.scale(z) * 0.5)))).foregroundStyle(.white.opacity(0.6)),
                         at: cam.p(2.6, z), anchor: .leading)
            }
        }

        // Tier rings around the hole: On Beat 2 ft, In the Pocket 1 ft, Perfect Pitch 0.5 ft.
        for (r, op) in [(2.0, 0.18), (1.0, 0.26), (0.5, 0.36)] {
            ctx.stroke(ellipse(cam, z: target, r: r), with: .color(.white.opacity(op)), lineWidth: 1.5)
        }

        // Hole, then the flag.
        ctx.fill(ellipse(cam, z: target, r: Self.holeR), with: .color(Color(white: 0.06)))
        let base = cam.p(0, target), top = cam.p(0, target, 3.8)  // just under eye height: flag top near the horizon
        var pole = Path(); pole.move(to: base); pole.addLine(to: top)
        ctx.stroke(pole, with: .color(.white.opacity(0.9)), lineWidth: max(1.5, cam.scale(target) * 0.04))
        let flagLen = cam.scale(target) * 1.4, flagH = cam.scale(target) * 0.9
        var flag = Path()
        flag.move(to: top); flag.addLine(to: CGPoint(x: top.x + flagLen, y: top.y + flagH / 2))
        flag.addLine(to: CGPoint(x: top.x, y: top.y + flagH)); flag.closeSubpath()
        ctx.fill(flag, with: .color(Color(red: 1.0, green: 0.82, blue: 0.1)))

        // Ball: rolled path, shadow, ball. Before the first putt it waits at the start.
        let rl = shown.flatMap { roll($0) }
        let t = now.timeIntervalSince(rollStart)
        var z = rl?.ft(at: t) ?? 0
        // Holed: from reaching the cup, the ball slides to its centre, sinks and shrinks out of sight.
        var drop = 0.0
        if let rl, rl.holed, t >= rl.reachS {
            drop = min((t - rl.reachS) / GreenRoll.dropS, 1)
            z = z + (target - z) * drop
        }
        if z > 0.05 {
            var trail = Path(); trail.move(to: cam.p(0, 0)); trail.addLine(to: cam.p(0, z))
            ctx.stroke(trail, with: .color(.white.opacity(0.22)), style: StrokeStyle(lineWidth: 2, dash: [4, 6]))
        }
        let s = cam.scale(z)
        if drop >= 1 { return }  // in the cup
        let c = cam.p(0, z, Self.ballR * (1 - 2.2 * drop))
        if drop == 0 {
            ctx.fill(ellipse(cam, z: z + 0.03, r: Self.ballR * 1.1, x: 0.04), with: .color(.black.opacity(0.3)))
        }
        let r = max(Self.ballR * s, 3) * (1 - 0.55 * drop)
        ctx.opacity = 1 - drop * drop
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)),
                 with: .radialGradient(Gradient(colors: [.white, Color(white: 0.78)]),
                                       center: CGPoint(x: c.x - r * 0.35, y: c.y - r * 0.35), startRadius: 0, endRadius: r * 1.4))
    }

    /// A circle lying on the green, as seen from the camera.
    private func ellipse(_ cam: Camera, z: Double, r: Double, x: Double = 0) -> Path {
        var p = Path()
        for i in 0...48 {
            let a = Double(i) / 48 * 2 * .pi
            let pt = cam.p(x + r * cos(a), z + r * sin(a))
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }

    // MARK: caption

    @ViewBuilder private var caption: some View {
            VStack(spacing: 2) {
                Text(String(format: "Target %.1f ft", putt.targetFt))
                    .font(.headline.monospacedDigit())
                if let p = shown, let e = p.estimateFt, !animating {
                    if roll(p)?.holed == true {
                        Text("In the cup!").font(.headline).foregroundStyle(.white)
                    }
                    Text(p.tier?.name ?? "").font(.title.bold()).foregroundStyle(tierColor(p.tier))
                    Text(String(format: "%.1f ft · estimated roll", e)).font(.callout.monospacedDigit())
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
            .padding(10)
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
