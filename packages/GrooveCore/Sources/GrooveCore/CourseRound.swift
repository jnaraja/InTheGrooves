import Foundation

/// Course mode (2026-12-28, milestone C1): one round of a putting course for 1 to 4 players, pass-and-play. Game
/// rules only: no camera, no screens. The round changes only through its events (ready, putt, undo, pick up, next
/// hole), so it can be saved, tested, and later synced between phones for online play.
///
/// Turn rules (changed 2026-12-29, Jonathan): everyone putts from the tee first, in the hole's order (hole 1 as the
/// players were entered, then the lowest score on the previous hole first, ties keeping the previous order); after
/// that the ball farthest from the cup is played next (ties: the earlier player in the order). A player whose ball is
/// still the farthest keeps putting without tapping Ready again; a new player must tap Ready before their putt counts.
/// Balls do not hit each other (as if marked).

/// The round's rules (proposed and approved 2026-12-28).
public struct CourseRules: Codable, Equatable {
    /// Maximum score on a hole: par times this (2 = double par). The player picks up there.
    public var maxScoreTimesPar = 2
    /// Gimme: a ball left within this many feet of the cup counts one more stroke and is holed. nil = off.
    public var gimmeFt: Double? = nil
    /// Off the green but within this of its edge (m): played as it lies.
    public var collarM = 0.3048
    /// Farther off: this many penalty strokes, and the next putt from where it left the green, `dropInsideM` inside.
    public var offGreenPenalty = 1
    public var dropInsideM = 0.3048

    public init(maxScoreTimesPar: Int = 2, gimmeFt: Double? = nil) {
        self.maxScoreTimesPar = maxScoreTimesPar; self.gimmeFt = gimmeFt
    }
    public func maxScore(par: Int) -> Int { par * maxScoreTimesPar }
}

/// Ball colours on screen (real balls are all white).
public enum BallColor: String, Codable, CaseIterable { case white, pink, cyan, yellow, lime, orange, purple }

public struct CoursePlayer: Codable, Equatable {
    public var name: String
    public var color: BallColor
    public init(name: String, color: BallColor) { self.name = name; self.color = color }
}

/// A finished putt, in the green frame (from CourseHole.outcome).
public struct PuttOutcome: Codable, Equatable {
    public var end: CoursePoint
    public var holed: Bool
    /// The last point of the roll that was on the green (nil if none).
    public var lastOnGreen: CoursePoint?
    public var cupEvents: [String]
    public init(end: CoursePoint, holed: Bool, lastOnGreen: CoursePoint? = nil, cupEvents: [String] = []) {
        self.end = end; self.holed = holed; self.lastOnGreen = lastOnGreen; self.cupEvents = cupEvents
    }
}

/// One player on one hole.
public struct HolePlay: Codable, Equatable {
    public var ball: CoursePoint
    public var strokes = 0
    public var penalties = 0
    public var holed = false
    public var gimme = false
    /// Reached the maximum without holing.
    public var pickedUp = false
    public var done: Bool { holed || pickedUp }
    public init(ball: CoursePoint) { self.ball = ball }
}

public enum RoundStep: Codable, Equatable {
    /// "Next up: <player>": waiting for that player to tap Ready.
    case nextUp(player: Int)
    /// That player's putts are being taken.
    case putting(player: Int)
    /// Everyone has finished the hole: the scorecard.
    case holeComplete
    case finished
}

/// What a putt did, for the screen.
public enum PuttVerdict: Equatable {
    case holed, gimme
    /// Stopped on the green or in the collar.
    case inPlay(collar: Bool)
    /// Off the green: penalty strokes, replaced inside the edge.
    case offGreen(penalty: Int)
    /// Not holed and at the maximum: picked up.
    case pickedUp
}

public struct CourseRound: Codable, Equatable {
    public private(set) var course: Course
    public private(set) var players: [CoursePlayer]
    public private(set) var rules: CourseRules
    public private(set) var holeIndex = 0
    /// Player numbers (indexes into `players`) in playing order for this hole.
    public private(set) var order: [Int]
    public private(set) var step: RoundStep
    /// play[hole][player]
    public private(set) var play: [[HolePlay]]
    /// Undo: the state before each putt of the current turn chain; cleared when a player taps Ready or the next hole
    /// starts, so a putt can be taken back until the next player is ready.
    private var undoStack: [Snapshot] = []

    private struct Snapshot: Codable, Equatable {
        let holeIndex: Int, order: [Int], step: RoundStep, play: [[HolePlay]]
    }

    public enum SetupError: Error, Equatable { case players(Int), noHoles }

    public init(course: Course, players: [CoursePlayer], rules: CourseRules = CourseRules()) throws {
        guard (1...4).contains(players.count) else { throw SetupError.players(players.count) }
        guard !course.holes.isEmpty else { throw SetupError.noHoles }
        self.course = course; self.players = players; self.rules = rules
        order = Array(players.indices)
        step = .nextUp(player: 0)
        play = course.holes.map { h in players.map { _ in HolePlay(ball: h.start) } }
    }

    // MARK: reading

    public var hole: CourseHole { course.holes[holeIndex] }
    /// The player whose turn it is (Next up or putting), nil between holes.
    public var currentPlayer: Int? {
        switch step {
        case .nextUp(let p), .putting(let p): return p
        default: return nil
        }
    }
    /// A putt would be taken now (the player has tapped Ready).
    public var acceptsPutt: Bool { if case .putting = step { return true }; return false }
    public var canUndo: Bool { !undoStack.isEmpty }
    public func current(_ player: Int) -> HolePlay { play[holeIndex][player] }
    /// That player has finished the current hole (holed or picked up).
    public func holeComplete(for player: Int) -> Bool { play[holeIndex][player].done }

    /// A player's score on a hole once they have finished it (capped at the maximum), else nil.
    public func score(player: Int, hole h: Int) -> Int? {
        let p = play[h][player]
        guard p.done else { return nil }
        return min(p.strokes + p.penalties, rules.maxScore(par: course.holes[h].par))
    }
    /// Holes every player has finished.
    public var completedHoles: Int {
        (0..<course.holes.count).prefix { h in players.indices.allSatisfy { score(player: $0, hole: h) != nil } }.count
    }
    public func total(player: Int) -> Int {
        (0..<completedHoles).reduce(0) { $0 + (score(player: player, hole: $1) ?? 0) }
    }
    public func toPar(player: Int) -> Int {
        total(player: player) - course.holes.prefix(completedHoles).reduce(0) { $0 + $1.par }
    }

    /// The current hole is the last of its section (a set's scorecard follows it).
    public var endsSection: Bool { holeIndex == course.holes(inSection: course.section(ofHole: holeIndex)).upperBound - 1 }
    /// A player's total over section `s` (holes they have finished), and that against those holes' par.
    public func sectionTotal(player: Int, section s: Int) -> (strokes: Int, toPar: Int) {
        var t = 0, p = 0
        for h in course.holes(inSection: s) { if let sc = score(player: player, hole: h) { t += sc; p += course.holes[h].par } }
        return (t, t - p)
    }

    public struct Standing: Equatable {
        public let player: Int, total: Int, toPar: Int
        /// 1 for the lowest total; equal totals share a place (1, 2, 2, 4).
        public let place: Int
        public let tied: Bool
    }
    /// Lowest total first; equal totals share the place (no countback), in the order the players were entered.
    public var standings: [Standing] {
        let t = players.indices.map { total(player: $0) }
        return players.indices.sorted { (t[$0], $0) < (t[$1], $1) }.map { p in
            Standing(player: p, total: t[p], toPar: toPar(player: p), place: 1 + t.filter { $0 < t[p] }.count,
                     tied: t.filter { $0 == t[p] }.count > 1)
        }
    }

    /// Playing order for a hole after the first: lowest score on the previous hole first; ties keep the previous order.
    public static func nextOrder(previous: [Int], scores: [Int: Int]) -> [Int] {
        previous.enumerated().sorted { a, b in
            let sa = scores[a.element] ?? .max, sb = scores[b.element] ?? .max
            return sa != sb ? sa < sb : a.offset < b.offset
        }.map(\.element)
    }

    // MARK: events

    /// The next-up player tapped Ready. False if nobody is waiting.
    @discardableResult public mutating func ready() -> Bool {
        guard case .nextUp(let p) = step else { return false }
        undoStack.removeAll()
        step = .putting(player: p)
        return true
    }

    /// A putt by the current player finished. nil (and nothing changes) unless that player has tapped Ready.
    @discardableResult public mutating func putt(_ o: PuttOutcome) -> PuttVerdict? {
        guard case .putting(let p) = step else { return nil }
        undoStack.append(snapshot)
        let h = hole
        var hp = play[holeIndex][p]
        hp.strokes += 1
        var verdict: PuttVerdict
        if o.holed {
            hp.holed = true; hp.ball = h.cup; verdict = .holed
        } else {
            var end = o.end
            verdict = .inPlay(collar: false)
            if !h.green.onGreen(end) {
                if h.green.onGreen(h.green.toward(middle: end, by: rules.collarM)) {
                    verdict = .inPlay(collar: true)
                } else {
                    hp.penalties += rules.offGreenPenalty
                    end = Self.drop(h.green, from: o.lastOnGreen ?? hp.ball, inside: rules.dropInsideM)
                    verdict = .offGreen(penalty: rules.offGreenPenalty)
                }
            }
            hp.ball = end
            if case .inPlay = verdict, let g = rules.gimmeFt, end.distance(to: h.cup) <= g * RollEstimate.metersPerFoot {
                hp.strokes += 1; hp.holed = true; hp.gimme = true; hp.ball = h.cup; verdict = .gimme
            }
        }
        if !hp.holed && hp.strokes + hp.penalties >= rules.maxScore(par: h.par) {
            hp.pickedUp = true; verdict = .pickedUp
        }
        play[holeIndex][p] = hp
        advance(from: p)
        return verdict
    }

    /// Takes back the last putt (ball, strokes, penalty, a finished turn or hole), until the next player taps Ready.
    @discardableResult public mutating func undo() -> Bool {
        guard let s = undoStack.popLast() else { return false }
        holeIndex = s.holeIndex; order = s.order; step = s.step; play = s.play
        return true
    }

    /// From the scorecard to the next hole (or the end of the round).
    @discardableResult public mutating func nextHole() -> Bool {
        guard step == .holeComplete else { return false }
        undoStack.removeAll()
        guard holeIndex + 1 < course.holes.count else { step = .finished; return true }
        var scores: [Int: Int] = [:]
        for p in players.indices { scores[p] = score(player: p, hole: holeIndex) }
        order = Self.nextOrder(previous: order, scores: scores)
        holeIndex += 1
        step = .nextUp(player: order[0])
        return true
    }

    // MARK: helpers

    private var snapshot: Snapshot { Snapshot(holeIndex: holeIndex, order: order, step: step, play: play) }

    /// Who plays next: anyone still on the tee (in order), else the ball farthest from the cup.
    public var nextPlayer: Int? {
        let left = order.filter { !play[holeIndex][$0].done }
        if let tee = left.first(where: { play[holeIndex][$0].strokes == 0 && play[holeIndex][$0].penalties == 0 }) { return tee }
        let cup = hole.cup
        return left.enumerated().max { a, b in
            let da = play[holeIndex][a.element].ball.distance(to: cup), db = play[holeIndex][b.element].ball.distance(to: cup)
            return da != db ? da < db : a.offset > b.offset          // equal: the earlier one in the order wins
        }?.element
    }

    private mutating func advance(from p: Int) {
        guard let next = nextPlayer else { step = .holeComplete; return }
        step = next == p ? .putting(player: p) : .nextUp(player: next)
    }

    /// Where an off-green ball is replaced: from where it left the green, `inside` metres toward the middle (and
    /// on the green).
    static func drop(_ g: CourseGreen, from p: CoursePoint, inside: Double) -> CoursePoint {
        var q = g.toward(middle: p, by: inside)
        var n = 0
        while !g.onGreen(q) && n < 100 { q = g.toward(middle: q, by: 0.1); n += 1 }
        return q
    }

    // MARK: saving

    public func encoded() throws -> Data { try JSONEncoder().encode(self) }
    public static func decode(_ data: Data) throws -> CourseRound { try JSONDecoder().decode(CourseRound.self, from: data) }
}
