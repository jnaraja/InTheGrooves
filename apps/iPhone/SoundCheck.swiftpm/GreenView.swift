import GrooveCore
import SwiftUI

/// The drawn green's cup rule and sizes for one putt.
struct GreenRoll {
    static let holeR = 0.177            // ft (108 mm cup)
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
}

/// Milestone 11: the putting green, seen from behind the ball (golfer's view). After each scored putt the ball rolls
/// straight at the hole and stops at the ESTIMATED roll (RollEstimate at the green speed set for that putt), slowing
/// evenly as on that green. Distance only: the putt's left/right line is not measured (not validated), so the ball
/// always rolls on the target line.
struct GreenView: View {
    @ObservedObject var putt: PuttLabModel
    @ObservedObject var live: LiveBall

    /// What the drawn ball is doing.
    private enum Mode {
        case idle                                   // waiting at the start
        case live                                   // following the real ball on the mat
        case carry(z0: Double, v0: Double, t0: Date) // past the camera: rolling on at the green's slowing
        case final(Plan)                            // the timed putt: easing to its estimated stop (or the cup)
    }
    @State private var mode: Mode = .idle
    /// True only while the ball moves: the screen is redrawn at 60 Hz then, and not at all otherwise
    /// (a busy screen was a suspect for the camera's frame drops).
    @State private var animating = false

    private static let ballR = 0.07       // ft (42.7 mm ball)
    private static let holeR = GreenRoll.holeR

    private var latest: PhonePuttRow? { putt.putts.first { $0.speedMps != nil && $0.estimateFt != nil && !$0.undulation } }
    /// The green's slowing (ft/s^2) at the Stimp set.
    private var greenDecel: Double { RollEstimate.deceleration(stimpFt: putt.stimpFt) / RollEstimate.metersPerFoot }

    /// A roll with even slowing from (z0, v0) at t0; `holed` = drawn into the cup at the target.
    struct Plan {
        let row: PhonePuttRow, z0: Double, v0: Double, a: Double, t0: Date, target: Double, holed: Bool
        var stopT: Double { a > 0 ? v0 / a : 0 }
        func z(_ t: Double) -> Double { let u = min(max(t, 0), stopT); return z0 + v0 * u - a * u * u / 2 }
        var reachT: Double {
            guard holed, target > z0 else { return 0 }
            let disc = v0 * v0 - 2 * a * (target - z0)
            return disc < 0 ? stopT : (v0 - disc.squareRoot()) / a
        }
        var endT: Double { holed ? reachT + GreenRoll.dropS : stopT }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !animating)) { tl in
            Canvas { ctx, size in draw(&ctx, size, now: tl.date) }
        }
        .overlay(alignment: .topLeading) { caption }
        .background(Color(red: 0.05, green: 0.07, blue: 0.12))
        .onAppear {
            putt.greenShowing = true
            if let p = latest, p.targetFt == putt.targetFt { mode = .final(plan(p, fromZ: 0, v: 0, at: .distantPast)) }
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
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { finish(with: p) }
            }
            #endif
        }
        .onDisappear { putt.greenShowing = false }
        // The real ball started rolling: follow it.
        .onChange(of: live.rollID) { _, _ in
            mode = .live
            animating = true
        }
        // It left the camera's view (or stopped): carry it on until the timed result arrives.
        .onChange(of: live.endID) { _, _ in
            guard case .live = mode else { return }
            let t0 = Date()
            mode = .carry(z0: live.endFt, v0: live.endSpeedFtS, t0: t0)
            // No timed putt within 3 s (a foot, the ball picked up, a run that does not count): back to the start.
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                if case .carry(_, _, let t) = mode, t == t0 { mode = .idle; animating = false }
            }
        }
        .onChange(of: latest?.id) { _, _ in
            if let p = latest { finish(with: p) }
        }
        // A new target clears the green: the ball waits at the start again.
        .onChange(of: putt.targetFt) { _, _ in mode = .idle; animating = false }
    }

    // MARK: motion

    /// Where the drawn ball is (ft along the line) and how fast it moves, now.
    private func current(_ now: Date) -> (z: Double, v: Double) {
        switch mode {
        case .idle: return (0, 0)
        case .live: return (live.ft, live.speedFtS)
        case .carry(let z0, let v0, let t0):
            let a = greenDecel, t = min(now.timeIntervalSince(t0), a > 0 ? v0 / a : 0)
            return (z0 + v0 * t - a * t * t / 2, max(v0 - a * t, 0))
        case .final: return (0, 0)  // a new putt replaces an old one from the start
        }
    }

    /// The timed putt arrived: ease the drawn ball from where it is to the estimate, then the sound.
    private func finish(with p: PhonePuttRow) {
        let now = Date()
        let c = current(now)
        let pl = plan(p, fromZ: c.z, v: c.v, at: now)
        mode = .final(pl)
        animating = true
        let id = p.id
        DispatchQueue.main.asyncAfter(deadline: .now() + pl.endT + 0.05) {
            guard case .final(let q) = mode, q.row.id == id else { return }
            animating = false
            putt.playArrival(p, cup: q.holed)
        }
    }

    /// Even slowing from (z, v) to a stop at the estimate. Keeps the ball's live speed when that needs a plausible
    /// slowing (a third to three times the green's); otherwise rolls from where it is at the green's own slowing.
    /// At most 6 s.
    private func plan(_ p: PhonePuttRow, fromZ z: Double, v: Double, at t0: Date) -> Plan {
        let e = max(p.estimateFt ?? 0, 0), target = p.targetFt ?? putt.targetFt
        let aG = greenDecel, dist = e - z
        let holed = (GreenRoll(p, stimpFt: putt.stimpFt)?.holed ?? false) && z <= target + 0.05
        guard dist > 0.02 else { return Plan(row: p, z0: e, v0: 0, a: aG, t0: t0, target: target, holed: holed && e <= target + 0.05) }
        var v0 = (2 * aG * dist).squareRoot(), a = aG
        if v > 0.1 {
            let need = v * v / (2 * dist)
            if need > aG / 3, need < aG * 3 { v0 = v; a = need }
        }
        let T = 2 * dist / v0
        if T > 6 { v0 = 2 * dist / 6; a = v0 / 6 }
        return Plan(row: p, z0: z, v0: v0, a: a, t0: t0, target: target, holed: holed)
    }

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
        let far = target + 4                      // fixed per target, so the view never jumps mid-roll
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
        var z = current(now).z
        // Holed: from reaching the cup, the ball slides to its centre, sinks and shrinks out of sight.
        var drop = 0.0
        if case .final(let pl) = mode {
            let t = now.timeIntervalSince(pl.t0)
            z = pl.z(t)
            if pl.holed, t >= pl.reachT {
                drop = min((t - pl.reachT) / GreenRoll.dropS, 1)
                z = z + (target - z) * drop
            }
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
                if case .final(let pl) = mode, let e = pl.row.estimateFt, !animating {
                    let p = pl.row
                    if pl.holed {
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
