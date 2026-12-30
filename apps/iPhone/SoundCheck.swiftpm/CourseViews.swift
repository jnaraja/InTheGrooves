import GrooveCore
import SwiftUI

/// Course mode (C2): the card over the green when the round needs a tap: "Next up" with Ready (no putt is taken
/// before it), and the hole result with Play again. Nothing shows while the player is putting.
struct CourseGate: View {
    @ObservedObject var putt: PuttLabModel
    @ObservedObject var course: CourseModel

    var body: some View {
        if course.round == nil {
            card { CoursePicker(putt: putt) }
        } else if let r = course.round, let h = course.hole {
            if course.waitingForReady, let p = course.player {
                card {
                    GrooveLabel(text: "Next up · Hole \(r.holeIndex + 1) of \(r.course.holes.count)")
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
                if course.finished {
                    card(width: 420) {
                        GrooveLabel(text: "Round complete")
                        Text(r.course.name).font(.system(.title2, design: .rounded).weight(.heavy))
                        CourseScorecard(round: r, holes: 0..<r.course.holes.count)
                        HStack(spacing: 8) {
                            bigButton("Play again", "arrow.counterclockwise") { putt.coursePlayAgain() }
                            bigButton("New round", "square.grid.2x2") { putt.courseQuit() }
                        }
                    }
                } else {
                    card {
                        GrooveLabel(text: "Hole \(r.holeIndex + 1) complete")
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
                                let t = r.sectionTotal(player: p, section: r.course.section(ofHole: r.holeIndex))
                                Text("\(r.course.sections.count > 1 ? r.course.sections[r.course.section(ofHole: r.holeIndex)].name : "Round") so far: \(t.strokes) (\(Self.toParText(t.toPar)))").font(.caption.monospacedDigit())
                                    .foregroundStyle(Groove.dim).frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        let last = r.holeIndex + 1 == r.course.holes.count
                        bigButton(last ? "See the scorecard" : "Next hole", last ? "list.number" : "arrow.right") { putt.courseNextHole() }
                        if putt.canCourseUndo {
                            Button("Undo last putt") { putt.courseUndo() }.font(.caption.weight(.bold)).foregroundStyle(Groove.dim)
                        }
                    }
                }
            }
        }
    }

    /// "E", "+2", "-1".
    static func toParText(_ d: Int) -> String { d == 0 ? "E" : d > 0 ? "+\(d)" : "\(d)" }

    static func parText(_ d: Int) -> String {
        switch d {
        case ..<(-1): return "\(-d) under"
        case -1: return "birdie"
        case 0: return "par"
        case 1: return "bogey"
        default: return "+\(d)"
        }
    }

    private func card<C: View>(width: CGFloat = 300, @ViewBuilder _ c: () -> C) -> some View {
        VStack(spacing: 8) { c() }
            .foregroundStyle(.white)
            .padding(20)
            .frame(width: width)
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

/// Choose a round: Quick Set (Set 1 / 2 / 3; only shipped sets can be picked) or the practice hole. One player for
/// now (multiplayer is the next milestone). Shown over the green and in the panel.
struct CoursePicker: View {
    @ObservedObject var putt: PuttLabModel
    @State private var set = 1

    var body: some View {
        VStack(spacing: 10) {
            GrooveLabel(text: "Choose a round")
            Text("Quick Set").font(.system(.title, design: .rounded).weight(.heavy))
            Text("5 holes · every hole par 3").font(.subheadline).foregroundStyle(Groove.dim)
            HStack(spacing: 6) {
                ForEach(1...3, id: \.self) { n in
                    let ok = CourseMode.quickSet(n).isAvailable
                    Button { set = n } label: {
                        VStack(spacing: 1) {
                            Text("Set \(n)").font(.subheadline.weight(.heavy))
                            Text(ok ? ["", "Warm-up", "More break", "Toughest"][n] : "Coming soon").font(.caption2)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(set == n ? .black : .white)
                        .background(set == n ? AnyShapeStyle(Groove.gradient) : AnyShapeStyle(Color.white.opacity(0.08)),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain).disabled(!ok).opacity(ok ? 1 : 0.4)
                }
            }
            if let c = try? CourseMode.quickSet(set).course() {
                Text("Par \(c.par)").font(.caption.weight(.bold)).foregroundStyle(Groove.dim)
            }
            Button { putt.courseStart(.quickSet(set)) } label: {
                Label("Start Set \(set)", systemImage: "flag.fill").font(.headline.weight(.heavy))
                    .frame(maxWidth: .infinity, minHeight: 48).foregroundStyle(.black)
                    .background(Groove.gradient, in: Capsule())
            }
            .buttonStyle(.plain).disabled(!CourseMode.quickSet(set).isAvailable)
            Button("Practice hole") { putt.courseStart(.practice) }.font(.caption.weight(.bold)).foregroundStyle(Groove.dim)
        }
    }
}

/// Scorecard: one column per hole (number, par, each player's score), then the total and the score against par.
struct CourseScorecard: View {
    let round: CourseRound
    let holes: Range<Int>

    var body: some View {
        let r = round
        Grid(horizontalSpacing: 4, verticalSpacing: 6) {
            GridRow {
                Text("Hole").gridColumnAlignment(.leading)
                ForEach(holes, id: \.self) { h in Text("\(h + 1)") }
                Text("Tot"); Text("")
            }
            .font(.caption2.weight(.heavy)).foregroundStyle(Groove.dim)
            GridRow {
                Text("Par")
                ForEach(holes, id: \.self) { h in Text("\(r.course.holes[h].par)") }
                Text("\(holes.reduce(0) { $0 + r.course.holes[$1].par })"); Text("")
            }
            .font(.caption.monospacedDigit()).foregroundStyle(Groove.dim)
            ForEach(r.players.indices, id: \.self) { p in
                GridRow {
                    Text(r.players[p].name).font(.caption.weight(.bold)).lineLimit(1)
                    ForEach(holes, id: \.self) { h in
                        let s = r.score(player: p, hole: h)
                        Text(s.map { "\($0)" } ?? "–")
                            .font(.subheadline.weight(.heavy).monospacedDigit())
                            .foregroundStyle(s.map { $0 < r.course.holes[h].par ? Groove.ready : $0 > r.course.holes[h].par ? Groove.warn : .white } ?? Groove.dim)
                    }
                    let t = holes.reduce((0, 0)) { a, h in
                        r.score(player: p, hole: h).map { (a.0 + $0, a.1 + $0 - r.course.holes[h].par) } ?? a
                    }
                    Text("\(t.0)").font(.subheadline.weight(.heavy).monospacedDigit())
                    Text(CourseGate.toParText(t.1)).font(.caption.weight(.bold).monospacedDigit())
                }
            }
        }
        .padding(10)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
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
            if putt.course.holeComplete, !putt.course.finished, !left.isEmpty, putt.replay == nil, putt.lifecyclePhase == .ready {
                putt.courseNextHole(); waitUntil = Date().addingTimeInterval(1.5)   // the hole card, then the next hole
            } else if let s = left.first, s.0.isNaN, putt.lifecyclePhase == .ready, putt.replay == nil {   // "u": Undo
                left.removeFirst(); putt.courseUndo(); waitUntil = Date().addingTimeInterval(2.5)
            } else if putt.course.waitingForReady {
                putt.courseReady(); waitUntil = Date().addingTimeInterval(1.2)
            } else if putt.course.takesPutt, putt.lifecyclePhase == .ready, let s = left.first {
                left.removeFirst()
                putt.aimRad = s.1 * .pi / 180
                putt.demoPutt(estimateFt: s.0, resultS: 2)
                waitUntil = Date().addingTimeInterval(3)
            } else if left.isEmpty && !putt.course.takesPutt && putt.course.holeComplete && putt.replay == nil {
                if !putt.course.finished { putt.courseNextHole() }   // last shot holed: on to the scorecard
                t.invalidate()
            }
        }
    }
}
#endif
