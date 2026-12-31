import GrooveCore
import SwiftUI

/// Course mode (C2): the card over the green when the round needs a tap: "Next up" with Ready (no putt is taken
/// before it), and the hole result with Play again. Nothing shows while the player is putting.
struct CourseGate: View {
    @ObservedObject var putt: PuttLabModel
    @ObservedObject var course: CourseModel

    var body: some View {
        if course.round == nil {
            card(width: 340) { CoursePicker(putt: putt, maxFormHeight: 250) }
        } else if let r = course.round, let h = course.hole {
            if course.waitingForReady, let p = course.player {
                card {
                    GrooveLabel(text: "Next up · Hole \(r.holeIndex + 1) of \(r.course.holes.count)")
                    HStack(spacing: 10) {
                        BallDot(color: r.players[p].color, size: 22)
                        Text(r.players[p].name).font(.system(.largeTitle, design: .rounded).weight(.heavy))
                            .lineLimit(1).minimumScaleFactor(0.6)
                    }
                    if course.multiplayer && course.strokeNumber == 1 {
                        Text("Pass the phone to \(r.players[p].name)").font(.caption.weight(.bold)).foregroundStyle(Groove.warn)
                    }
                    Text("\(h.name) · Par \(h.par) · Stroke \(course.strokeNumber)").font(.subheadline.weight(.semibold))
                    Text(String(format: course.onTee ? "From the tee · %.1f ft to the cup" : "%.1f ft to the cup", course.distanceFt))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(Groove.dim)
                    bigButton("Ready", "play.fill") { putt.courseReady() }
                    Text("Putts count only after Ready.").font(.caption2).foregroundStyle(Groove.dim)
                    if putt.canCourseUndo {
                        Button("Undo last putt") { putt.courseUndo() }.font(.caption.weight(.bold)).foregroundStyle(Groove.dim)
                    }
                }
            } else if course.holeComplete && !putt.celebrating && putt.replay == nil && putt.lifecyclePhase == .ready {   // after the replay
                if course.finished {
                    ZStack {
                    Color.black.opacity(0.55).ignoresSafeArea()   // the card sits on a dimmed scene
                    card(width: 420) {
                        GrooveLabel(text: "Round complete")
                        Text(r.course.name).font(.system(.title2, design: .rounded).weight(.heavy))
                        lastHoleNames(r)
                        if r.players.count > 1, let best = r.standings.first {
                            let winners = r.standings.filter { $0.place == 1 }.map { r.players[$0.player].name }
                            Text(winners.count > 1 ? "Tie: \(winners.joined(separator: " & ")) on \(best.total)"
                                                   : "\(winners[0]) wins with \(best.total) (\(Self.toParText(best.toPar)))")
                                .font(.headline).foregroundStyle(Groove.ready)
                        }
                        CourseScorecard(round: r, holes: 0..<r.course.holes.count)
                        HStack(spacing: 8) {
                            bigButton("Play again", "arrow.counterclockwise") { putt.coursePlayAgain() }
                            bigButton("New round", "square.grid.2x2") { putt.courseQuit() }
                        }
                    }
                    }
                } else {
                    card {
                        GrooveLabel(text: "Hole \(r.holeIndex + 1) complete")
                        Text(h.name).font(.system(.title, design: .rounded).weight(.heavy))
                        ForEach(r.players.indices, id: \.self) { p in
                            if let s = r.score(player: p, hole: r.holeIndex) {
                                if let name = Self.resultName(strokes: s, par: h.par) {   // beat par: by name, above the score
                                    Text(r.players.count > 1 ? "\(name) · \(r.players[p].name)" : name)
                                        .font(.system(.title3, design: .rounded).weight(.heavy)).foregroundStyle(Groove.ready)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                HStack {
                                    BallDot(color: r.players[p].color, size: 12)
                                    Text(r.players[p].name).font(.headline).lineLimit(1)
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

    /// A score under par by name ("Birdie", "Eagle"...); nil at par or over.
    static func resultName(strokes: Int, par: Int) -> String? {
        if strokes == 1 { return "Hole in one!" }
        switch strokes - par {
        case -1: return "Birdie!"
        case -2: return "Eagle!"
        case ..<(-2): return "Albatross!"
        default: return nil
        }
    }

    /// Round complete: who beat par on the last hole, by name, above the scorecard.
    @ViewBuilder private func lastHoleNames(_ r: CourseRound) -> some View {
        let last = r.course.holes.count - 1
        ForEach(r.players.indices, id: \.self) { p in
            if let s = r.score(player: p, hole: last), let name = Self.resultName(strokes: s, par: r.course.holes[last].par) {
                Text(r.players.count > 1 ? "\(name) · \(r.players[p].name)" : name)
                    .font(.system(.title3, design: .rounded).weight(.heavy)).foregroundStyle(Groove.ready)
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

/// Choose a round: Quick Set (Set 1 / 2 / 3; only shipped sets can be picked), Groove 9, or the practice hole; then
/// 1-4 players. Shown over the green and in the panel.
struct CoursePicker: View {
    @ObservedObject var putt: PuttLabModel
    @State private var set = 1
    /// Quick Set (false) or Groove 9 (true).
    @State private var groove9 = false
    private var mode: CourseMode { groove9 ? .groove9 : .quickSet(set) }
    @State private var players = CoursePlayers.load()

    /// Over the green: the choices scroll inside this height and the Start button stays in view. nil: no limit.
    var maxFormHeight: CGFloat? = nil

    var body: some View {
        VStack(spacing: 10) {
            if let h = maxFormHeight {
                ScrollView(showsIndicators: false) { form }.frame(maxHeight: h)
            } else {
                form
            }
            Button { CoursePlayers.save(&players); putt.courseStart(mode, players: players) } label: {
                Label(groove9 ? "Start Groove 9" : "Start Set \(set)", systemImage: "flag.fill").font(.headline.weight(.heavy))
                    .frame(maxWidth: .infinity, minHeight: 48).foregroundStyle(.black)
                    .background(Groove.gradient, in: Capsule())
            }
            .buttonStyle(.plain).disabled(!mode.isAvailable)
            Button("Practice hole") { CoursePlayers.save(&players); putt.courseStart(.practice, players: players) }
                .font(.caption.weight(.bold)).foregroundStyle(Groove.dim)
        }
    }

    private var form: some View {
        VStack(spacing: 10) {
            GrooveLabel(text: "Choose a round")
            HStack(spacing: 6) {
                roundChoice("Quick Set", "5 holes", on: !groove9) { groove9 = false }
                roundChoice("Groove 9", "9 holes", on: groove9) { groove9 = true }
                    .disabled(!CourseMode.groove9.isAvailable).opacity(CourseMode.groove9.isAvailable ? 1 : 0.4)
            }
            Text(parLine).font(.caption).foregroundStyle(Groove.dim)
            if !groove9 {
            HStack(spacing: 6) {
                ForEach(1...3, id: \.self) { n in
                    let ok = CourseMode.quickSet(n).isAvailable
                    Button { set = n } label: {
                        VStack(spacing: 1) {
                            Text("Set \(n)").font(.subheadline.weight(.heavy))
                            Text(ok ? ["", "Warm-up", "More break", "Toughest"][n] : "Coming soon").font(.caption2)
                        }
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .foregroundStyle(set == n ? .black : .white)
                        .background(set == n ? AnyShapeStyle(Groove.gradient) : AnyShapeStyle(Color.white.opacity(0.08)),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain).disabled(!ok).opacity(ok ? 1 : 0.4)
                }
            }
            }
            playerSetup
        }
    }

    private var parLine: String {
        let c = try? mode.course()
        return "\(c?.holes.count ?? 5) holes · every hole par 3" + (c.map { " · par \($0.par)" } ?? "")
    }

    /// Quick Set or Groove 9.
    private func roundChoice(_ title: String, _ sub: String, on: Bool, _ pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            VStack(spacing: 1) {
                Text(title).font(.system(.headline, design: .rounded).weight(.heavy))
                Text(sub).font(.caption2)
            }
            .frame(maxWidth: .infinity, minHeight: 46)
            .foregroundStyle(on ? .black : .white)
            .background(on ? AnyShapeStyle(Groove.gradient) : AnyShapeStyle(Color.white.opacity(0.08)),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

extension CoursePicker {
    /// 1-4 players, pass-and-play: a name and a ball colour each (tap the dot for the next free colour).
    private var playerSetup: some View {
        VStack(spacing: 6) {
            HStack {
                GrooveLabel(text: "Players")
                Spacer()
                ForEach(1...4, id: \.self) { n in
                    Button("\(n)") { resize(n) }
                        .font(.subheadline.weight(.heavy)).frame(width: 34, height: 30)
                        .foregroundStyle(players.count == n ? .black : .white)
                        .background(players.count == n ? AnyShapeStyle(Groove.gradient) : AnyShapeStyle(Color.white.opacity(0.08)),
                                    in: Capsule())
                        .buttonStyle(.plain)
                }
            }
            ForEach(players.indices, id: \.self) { i in
                HStack(spacing: 8) {
                    Button { nextColor(i) } label: { BallDot(color: players[i].color, size: 20) }.buttonStyle(.plain)
                    TextField("Player \(i + 1)", text: $players[i].name)
                        .textInputAutocapitalization(.words).autocorrectionDisabled()
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .onChange(of: players[i].name) { _, v in if v.count > 14 { players[i].name = String(v.prefix(14)) } }
                }
            }
        }
    }
    private func resize(_ n: Int) {
        if n < players.count { players = Array(players.prefix(n)); return }
        while players.count < n {
            let used = Set(players.map(\.color))
            let c = CoursePlayers.palette.first { !used.contains($0) } ?? .white
            players.append(CoursePlayer(name: "Player \(players.count + 1)", color: c))
        }
    }
    private func nextColor(_ i: Int) {
        let all = BallColor.allCases, used = Set(players.enumerated().filter { $0.offset != i }.map(\.element.color))
        var k = all.firstIndex(of: players[i].color) ?? 0
        for _ in all.indices { k = (k + 1) % all.count; if !used.contains(all[k]) { break } }
        players[i].color = all[k]
    }
}

/// Saved player setup (names and colours), so a group does not type names every round.
enum CoursePlayers {
    static let palette: [BallColor] = [.white, .pink, .cyan, .yellow]
    static var defaults: [CoursePlayer] { (0..<4).map { CoursePlayer(name: "Player \($0 + 1)", color: palette[$0]) } }
    private static let key = "coursePlayerSetup"
    static func load() -> [CoursePlayer] {
        guard let d = UserDefaults.standard.data(forKey: key), let p = try? JSONDecoder().decode([CoursePlayer].self, from: d),
              (1...4).contains(p.count) else { return Array(defaults.prefix(1)) }
        return p
    }
    /// Blank names become "Player N".
    static func save(_ p: inout [CoursePlayer]) {
        for i in p.indices where p[i].name.trimmingCharacters(in: .whitespaces).isEmpty { p[i].name = "Player \(i + 1)" }
        if let d = try? JSONEncoder().encode(p) { UserDefaults.standard.set(d, forKey: key) }
    }
}

extension BallColor {
    var uiColor: UIColor {
        switch self {
        case .white: return UIColor(white: 0.96, alpha: 1)
        case .pink: return UIColor(red: 1, green: 0.35, blue: 0.7, alpha: 1)
        case .cyan: return UIColor(red: 0.25, green: 0.85, blue: 1, alpha: 1)
        case .yellow: return UIColor(red: 1, green: 0.88, blue: 0.2, alpha: 1)
        case .lime: return UIColor(red: 0.6, green: 1, blue: 0.3, alpha: 1)
        case .orange: return UIColor(red: 1, green: 0.55, blue: 0.15, alpha: 1)
        case .purple: return UIColor(red: 0.65, green: 0.4, blue: 1, alpha: 1)
        }
    }
    var color: Color { Color(uiColor: uiColor) }
}

struct BallDot: View {
    let color: BallColor
    var size: CGFloat = 14
    var body: some View {
        Circle().fill(color.color).frame(width: size, height: size)
            .overlay(Circle().stroke(Color.black.opacity(0.35), lineWidth: 1))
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
                    HStack(spacing: 4) {
                        BallDot(color: r.players[p].color, size: 9)
                        Text(r.players[p].name).font(.caption.weight(.bold)).lineLimit(1)
                    }
                    .frame(maxWidth: 110, alignment: .leading)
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
