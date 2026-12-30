import Foundation
import UIKit
import GrooveCore

/// Course mode in the app (milestone C2, 2026-12-29): runs a GrooveCore CourseRound, saves it after every change, and
/// gives the putt readout the green to roll on. The rules live in GrooveCore; this only connects them.
///
/// Two ball positions: the round's (where the ball really is now) and `viewBall` (the one the green is drawn and
/// simulated from). They differ only between a putt's end and the moment the app is ready again: the finished putt
/// and its replay are drawn in the old view; then the view moves behind the ball (`syncView`). No putt is taken until
/// they agree.
final class CourseModel: ObservableObject {
    @Published private(set) var round: CourseRound?
    @Published private(set) var viewBall: CoursePoint?
    /// What the last putt did, for the screen ("In the cup", "Off the green: +1", ...).
    @Published private(set) var lastNote: String?

    init() {
        if let d = try? Data(contentsOf: Self.saveURL), let r = try? CourseRound.decode(d) {
            round = r
            show(r)
        }
    }

    // MARK: reading

    var hole: CourseHole? { round?.hole }
    var player: Int? { round?.currentPlayer }
    /// The green as drawn and simulated now.
    var surface: GreenSurface? {
        guard let h = hole, let b = viewBall else { return nil }
        if let c = cached, c.hole == h.id, c.ball == b { return c.surface }
        let s = h.surface(from: b)
        cached = (h.id, b, s)
        return s
    }
    private var cached: (hole: String, ball: CoursePoint, surface: GreenSurface)?
    var distanceFt: Double {
        guard let h = hole, let b = viewBall else { return 0 }
        return b.distance(to: h.cup) / RollEstimate.metersPerFoot
    }
    /// Cup minus ball height, inches (+ uphill).
    var elevationIn: Double {
        guard let h = hole, let b = viewBall else { return 0 }
        return h.elevationM(from: b) / 0.0254
    }
    /// The stroke about to be played (strokes + penalties so far + 1). While the finished putt is still shown (view
    /// not moved yet) it stays the stroke that putt was, so the screen never runs ahead of the green.
    var strokeNumber: Int {
        guard let r = round, let p = player else { return shownStroke }
        let c = r.current(p)
        return synced ? c.strokes + c.penalties + 1 : shownStroke
    }
    private var shownStroke = 1
    /// The green shows where the ball really is.
    var synced: Bool {
        holeComplete || (round.map { Self.ball(of: $0) == viewBall && ($0.currentPlayer == nil || $0.currentPlayer == viewPlayer) } ?? false)
    }
    /// A putt would be taken now: the player tapped Ready and the view is behind their ball.
    var takesPutt: Bool { round?.acceptsPutt == true && synced }
    var waitingForReady: Bool { if case .nextUp = round?.step { return true }; return false }
    var holeComplete: Bool { round?.step == .holeComplete || round?.step == .finished }

    // MARK: events

    static let soloPlayer = [CoursePlayer(name: "Player 1", color: .white)]

    /// A new round of `mode` (Quick Set, practice, ...). False if that mode's holes are not shipped.
    @discardableResult
    func start(_ mode: CourseMode, players: [CoursePlayer] = soloPlayer) -> Bool {
        guard let c = try? mode.course() else { return false }
        return begin(c, players)
    }
    /// The same course and players again from hole 1.
    func playAgain() {
        guard let r = round else { return }
        begin(r.course, r.players)
    }
    @discardableResult private func begin(_ c: Course, _ players: [CoursePlayer]) -> Bool {
        guard let r = try? CourseRound(course: c, players: players) else { return false }
        round = r; show(r); lastNote = nil; shownStroke = 1
        save()
        return true
    }

    /// From the hole result to the next hole (or to the end-of-round scorecard).
    func nextHole() {
        guard var r = round, r.nextHole() else { return }
        round = r; lastNote = nil
        if r.step != .finished { show(r); shownStroke = 1 }
        save()
    }
    var finished: Bool { round?.step == .finished }

    func ready() {
        guard var r = round, r.ready() else { return }
        round = r; save()
    }

    /// A putt finished rolling (path in the putt frame of `viewBall`). Returns what it did, or nil if not taken.
    @discardableResult
    func puttFinished(path: [(Double, Double)], holed: Bool, cupEvents: [String]) -> PuttVerdict? {
        guard var r = round, let h = hole, let b = viewBall, r.acceptsPutt else { return nil }
        let o = h.outcome(path: path, holed: holed, cupEvents: cupEvents, from: b)
        shownStroke = strokeNumber
        let v = r.putt(o)
        round = r
        lastNote = v.map(Self.note)
        save()
        return v
    }

    /// Move the view behind the ball (after the finished putt has been shown).
    func syncView() {
        guard let r = round, !holeComplete else { return }       // a finished hole: the view stays where it was
        if Self.ball(of: r) != viewBall || viewPlayer != r.currentPlayer { show(r) }
        shownStroke = strokeNumber
    }

    var canUndo: Bool { round?.canUndo == true }
    func undo() {
        guard var r = round, r.undo() else { return }
        round = r; show(r); lastNote = "Last putt taken back"
        save()
    }

    func quit() {
        round = nil; viewBall = nil; viewPlayer = nil; lastNote = nil
        try? FileManager.default.removeItem(at: Self.saveURL)
    }

    // MARK: helpers

    /// Whose ball the green shows (its colour); follows `viewBall`.
    @Published private(set) var viewPlayer: Int?
    private func show(_ r: CourseRound) {
        viewBall = Self.ball(of: r)
        if let p = r.currentPlayer { viewPlayer = p }
    }
    /// The ball colour on the green: the shown player's (white outside a round).
    var ballTint: UIColor {
        guard let r = round, let p = viewPlayer, p < r.players.count else { return BallColor.white.uiColor }
        return r.players[p].color.uiColor
    }
    var multiplayer: Bool { (round?.players.count ?? 1) > 1 }

    /// The other players' balls still in play on this hole, in the shown green's putt frame (m), with their colours.
    var otherBalls: [Green3DScene.Marker] {
        guard let r = round, let s = surface else { return [] }
        return r.players.indices.compactMap { p in
            guard p != viewPlayer, !r.holeComplete(for: p) else { return nil }
            let b = r.current(p).ball, q = s.puttPoint(b.u, b.w)
            return Green3DScene.Marker(x: q.x, z: q.z, color: r.players[p].color.uiColor)
        }
    }
    /// The hole's tee pad in the shown green's putt frame (m), facing the cup.
    var teePad: Green3DScene.TeePad? {
        guard let h = hole, let s = surface else { return nil }
        let q = s.puttPoint(h.start.u, h.start.w)
        return Green3DScene.TeePad(x: q.x, z: q.z, heading: atan2(-q.x, s.holeM - q.z))
    }
    /// The current player has not putted yet on this hole (first putt is from the tee).
    var onTee: Bool {
        guard let r = round, let p = player else { return false }
        let c = r.current(p)
        return c.strokes == 0 && c.penalties == 0
    }

    /// The ball the green should show: the current player's (or the last player's when the hole is over).
    static func ball(of r: CourseRound) -> CoursePoint {
        if let p = r.currentPlayer { return r.current(p).ball }
        return r.hole.cup
    }

    static func note(_ v: PuttVerdict) -> String {
        switch v {
        case .holed: return "In the cup!"
        case .gimme: return "Gimme: in for one more"
        case .inPlay(let collar): return collar ? "In the collar: play it as it lies" : "On the green"
        case .offGreen(let p): return "Off the green: +\(p), placed 1 ft inside"
        case .pickedUp: return "Maximum reached: picked up"
        }
    }

    private static var saveURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("course_round.json")
    }

    private func save() {
        guard let r = round, let d = try? r.encoded() else { return }
        try? d.write(to: Self.saveURL, options: .atomic)
    }
}
