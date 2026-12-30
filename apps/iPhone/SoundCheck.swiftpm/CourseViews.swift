import GrooveCore
import SwiftUI

/// Course mode (C2): the card over the green when the round needs a tap: "Next up" with Ready (no putt is taken
/// before it), and the hole result with Play again. Nothing shows while the player is putting.
struct CourseGate: View {
    @ObservedObject var putt: PuttLabModel
    @ObservedObject var course: CourseModel

    var body: some View {
        if let r = course.round, let h = course.hole {
            if course.waitingForReady, let p = course.player {
                card {
                    GrooveLabel(text: "Next up")
                    Text(r.players[p].name).font(.system(.largeTitle, design: .rounded).weight(.heavy))
                    Text("\(h.name) · Par \(h.par) · Stroke \(course.strokeNumber)").font(.subheadline.weight(.semibold))
                    Text(String(format: "%.1f ft to the cup", course.distanceFt)).font(.subheadline.monospacedDigit())
                        .foregroundStyle(Groove.dim)
                    bigButton("Ready", "play.fill") { putt.courseReady() }
                    Text("Putts count only after Ready.").font(.caption2).foregroundStyle(Groove.dim)
                    if putt.canCourseUndo {
                        Button("Undo last putt") { putt.courseUndo() }.font(.caption.weight(.bold)).foregroundStyle(Groove.dim)
                    }
                }
            } else if course.holeComplete && putt.replay == nil && putt.lifecyclePhase == .ready {   // after the replay
                card {
                    GrooveLabel(text: "Hole complete")
                    Text(h.name).font(.system(.title, design: .rounded).weight(.heavy))
                    ForEach(r.players.indices, id: \.self) { p in
                        if let s = r.score(player: p, hole: r.holeIndex) {
                            HStack {
                                Text(r.players[p].name).font(.headline)
                                Spacer()
                                Text("\(s)").font(.system(.title2, design: .rounded).weight(.heavy).monospacedDigit())
                                Text(Self.parText(s - h.par)).font(.caption.weight(.bold)).foregroundStyle(Groove.dim)
                                    .frame(width: 70, alignment: .leading)
                            }
                        }
                    }
                    bigButton("Play again", "arrow.counterclockwise") { putt.courseStart() }
                    if putt.canCourseUndo {
                        Button("Undo last putt") { putt.courseUndo() }.font(.caption.weight(.bold)).foregroundStyle(Groove.dim)
                    }
                }
            }
        }
    }

    static func parText(_ d: Int) -> String {
        switch d {
        case ..<(-1): return "\(-d) under"
        case -1: return "birdie"
        case 0: return "par"
        case 1: return "bogey"
        default: return "+\(d)"
        }
    }

    private func card<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack(spacing: 8) { c() }
            .foregroundStyle(.white)
            .padding(20)
            .frame(width: 300)
            .background(Groove.bg.opacity(0.92), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Groove.line, lineWidth: 1))
            .shadow(color: .black.opacity(0.4), radius: 20)
    }

    private func bigButton(_ t: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(t, systemImage: icon).font(.headline.weight(.heavy))
                .frame(maxWidth: .infinity, minHeight: 48).foregroundStyle(.black)
                .background(Groove.gradient, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

#if targetEnvironment(simulator)
/// Simulator only (no camera): taps Ready and plays made-up putts (flat estimate ft, aim degrees) one after
/// another, each once the app would take a putt. For checking the course flow and screenshots.
enum CourseDemo {
    static func run(_ putt: PuttLabModel, _ shots: [(Double, Double)]) {
        var left = shots
        var waitUntil = Date().addingTimeInterval(1.5)
        Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { t in
            guard Date() > waitUntil else { return }
            if let s = left.first, s.0.isNaN, putt.lifecyclePhase == .ready, putt.replay == nil {   // "u": Undo
                left.removeFirst(); putt.courseUndo(); waitUntil = Date().addingTimeInterval(2.5)
            } else if putt.course.waitingForReady {
                putt.courseReady(); waitUntil = Date().addingTimeInterval(1.2)
            } else if putt.course.takesPutt, putt.lifecyclePhase == .ready, let s = left.first {
                left.removeFirst()
                putt.aimRad = s.1 * .pi / 180
                putt.demoPutt(estimateFt: s.0, resultS: 2)
                waitUntil = Date().addingTimeInterval(3)
            } else if left.isEmpty && !putt.course.takesPutt && putt.course.holeComplete {
                t.invalidate()
            }
        }
    }
}
#endif
