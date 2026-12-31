import AVFoundation
import Combine
import Foundation
import GrooveCore
import simd
import SwiftUI

/// One timed putt on screen.
struct PhonePuttRow: Identifiable {
    let id = UUID()
    let when: Date
    let timeText: String
    let speedText: String
    /// Measured: speed at the 1 ft gate (m/s) and 1'->3' time (s), nil if not measured.
    var speedMps: Double? = nil
    var timeS: Double? = nil
    /// Measured speed at the 3 ft gate (m/s): the roll estimate starts from it when present.
    var speed3Mps: Double? = nil
    /// Undulation: which roll the score used ("early_3ft": the one the ball played from the early 3 ft speed;
    /// "result": rolled again from the result) and that early speed (m/s), for the log.
    var pathFrom: String? = nil
    var earlySpeed3Mps: Double? = nil
    /// Milestone 14: seconds from the camera seeing the roll start to the virtual launch; camera events ignored so far.
    var launchDelayS: Double? = nil
    var ignoredEvents: Int? = nil
    /// Milestone 15: the cup's events on this putt, e.g. "lip_out" or "roll_over+captured"; "" if it never reached it.
    var cupEvents: String? = nil
    /// Ready ping (2026-12-27): seconds from the last ping to this putt's 1 ft crossing, and how far (mm) the ball
    /// sat from where it pinged; nil if no ping came since the last putt.
    var pingBefore1ftS: Double? = nil
    var pingOffsetMm: Double? = nil
    /// Target game (Milestone 11): estimated roll (ft) at the green speed then set, the target, the result.
    var estimateFt: Double? = nil
    var targetFt: Double? = nil
    var stimpAtPutt: Double? = nil
    var tier: GrooveTier? = nil
    var missFt: Double? = nil
    /// Undulation (Milestone 12): the simulated roll on the green that was set (game simulation from the measured
    /// speed and the chosen aim; the start line is not measured). Path in metres, ball at the origin, hole at (0, hole).
    var undulation = false
    var aimRad: Double? = nil
    var simPath: [(Double, Double)] = []
    var holed = false
    var fromHoleFt: Double? = nil
    /// Course mode (C2): the hole, the stroke this putt was, and what it did ("In the cup!", "Off the green: +1", ...).
    var courseHole: String? = nil
    var courseStroke: Int? = nil
    var coursePlayer: String? = nil
    var course: String? = nil
}

/// Dance Floor modes: Flat (distance control) and Undulation (sloped greens, aim by tapping).
enum GreenMode: String, CaseIterable { case flat, undulation, course }

/// Milestone 9: calibrate on the phone from a card clip, then the no-paint putt readout (1'->3', speed at 1'),
/// gate timing on every 4th frame at 240 fps (60 fps processing, as on the Mac).
@MainActor
final class PuttLabModel: ObservableObject {
    @Published var cal: MatCalibration?
    @Published var matArea: PixelRect?
    @Published var calText = "No calibration yet. Record a card clip (card slid end to end along the mat), then tap Calibrate on it."
    @Published var calibrating = false
    @Published var calProgress = ""
    @Published var towardRight = UserDefaults.standard.object(forKey: "puttTowardRight") as? Bool ?? false {
        didSet {
            UserDefaults.standard.set(towardRight, forKey: "puttTowardRight")
            // Flipping during the readout takes effect at once (it used to be greyed out then, which looked
            // like a flip that did nothing). Restarting the gates drops any roll in progress.
            if readoutOn && oldValue != towardRight {
                timer.startGates(towardRight: towardRight)
                if let cal { live.configure(cal: cal, towardRight: towardRight) }
            }
        }
    }
    @Published var readoutOn = false
    @Published var readoutText = ""
    @Published var ballSeen = false
    @Published var putts: [PhonePuttRow] = []
    @Published var logURL: URL?
    /// Dance Floor target game (Milestone 11).
    @Published var targetFt = UserDefaults.standard.object(forKey: "targetFt") as? Double ?? 6 {
        didSet { UserDefaults.standard.set(targetFt, forKey: "targetFt"); aimRad = 0; resetPutt() }  // a new hole: aim straight again
    }
    /// Undulation (Milestone 12): mode, the green (seed + severity) and the aim (radians from the hole, + = right).
    @Published var greenMode = GreenMode(rawValue: UserDefaults.standard.string(forKey: "greenMode") ?? "") ?? .flat {
        didSet {
            UserDefaults.standard.set(greenMode.rawValue, forKey: "greenMode"); resetPutt()
        }
    }
    @Published var severity = GreenSurface.Severity(rawValue: UserDefaults.standard.string(forKey: "greenSeverity") ?? "") ?? .medium {
        didSet { UserDefaults.standard.set(severity.rawValue, forKey: "greenSeverity"); aimRad = 0; resetPutt() }
    }
    @Published var greenSeed = UInt64(UserDefaults.standard.integer(forKey: "greenSeed")) {
        didSet { UserDefaults.standard.set(Int(truncatingIfNeeded: greenSeed), forKey: "greenSeed"); aimRad = 0; resetPutt() }
    }
    @Published var aimRad = 0.0
    /// Sloped modes (Undulation, Course): the milestone 14 putt pipeline (lifecycle, PuttSim from the aim, cup model).
    var sloped: Bool { greenMode != .flat }
    /// Course mode (C2, 2026-12-29): the round, its green and its rules (CourseModel, GrooveCore CourseRound).
    let course = CourseModel()
    private var courseSink: AnyCancellable?
    var inCourse: Bool { greenMode == .course && course.round != nil }
    /// Hole distance (ft) the putt and the green use: the course ball to its cup, else the Dance Floor setting.
    var puttTargetFt: Double { inCourse ? course.distanceFt : targetFt }
    /// Green speed for the putt: the course hole's, else the setting.
    var puttStimpFt: Double { inCourse ? (course.hole?.stimpFt ?? stimpFt) : stimpFt }
    /// Milestone 14 (Jonathan, 2026-12-27): one virtual putt at a time. Groove Vision starts it (the readout's speed
    /// at 3 ft, ~0.1 s after the ball passes 3 ft, or the scored result if that comes first); Groove Physics (PuttSim)
    /// rolls it from the start line; the green only draws it. Camera events during it are ignored (PuttLifecycle).
    struct VirtualPutt: Equatable {
        let id: Int
        let path: [(Double, Double)]      // m, every PuttSim.dt from the launch
        let holed: Bool
        let cupEvents: [String]           // milestone 15: what the cup did ("lip_out", "roll_over", "captured")
        let launchedAt: Date
        let launchDelayS: Double?         // from the camera seeing the roll start to the launch
        let source: String                // "early_3ft" or "result"
        let speed3Mps: Double?
        var duration: Double { Double(max(path.count - 1, 0)) * PuttSim.dt }
        static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    }
    @Published private(set) var virtualPutt: VirtualPutt?
    @Published private(set) var lifecyclePhase: PuttPhase = .ready {
        didSet {   // the replay, a moment after the result shows (however the phase got there)
            // Made putts celebrate live (Saturday Floor), so they get no automatic replay (the Replay button still works).
            // Course: no automatic replay either: the ball stays where it stopped and the view moves behind it.
            guard lifecyclePhase == .result, oldValue != .result, let vp = virtualPutt, !vp.holed, !inCourse else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.replayDelayS) { [weak self] in
                guard let self, self.canReplay, self.lastPutt?.id == vp.id, self.replay == nil else { return }
                self.replayLast()
            }
        }
    }
    private var lifecycle = PuttLifecycle()
    private var virtualCount = 0
    private var cameraRollAt: Date?
    private var lastLiveRoll = 0
    private var lifecycleTimer: Timer?
    private var pendingArrival: PhonePuttRow?
    private static func clock(_ d: Date = Date()) -> Double { d.timeIntervalSinceReferenceDate }

    /// Back to ready (new hole, green, severity or mode): no putt in flight.
    func resetPutt() {
        lifecycle.reset(now: Self.clock()); virtualPutt = nil; pendingArrival = nil; lifecyclePhase = .ready
        replay = nil; lastPutt = nil; liveCelebration = nil
    }

    private func tickLifecycle() {
        endReplayIfDone()
        let before = lifecycle.phase
        lifecycle.tick(now: Self.clock())
        guard lifecycle.phase != before else { return }
        lifecyclePhase = lifecycle.phase
        if lifecycle.phase == .result, let row = pendingArrival {      // ball stopped (or in the cup) and scored
            pendingArrival = nil
            if greenShowing { playArrival(row, cup: row.holed) }
        }
        if lifecycle.phase == .ready { virtualPutt = nil; checkReadyPing(); syncCourseView() }   // rearmed: ball back at the start
    }

    /// The ready ping: once per rest, when the ball sits still (RestWatcher: GateTracker's rest rule) and the app will
    /// take a putt (Undulation: lifecycle ready; Flat: the live ball not rolling). A rest that began while a putt was
    /// still in play pings when the app rearms.
    private func checkReadyPing() {
        guard readoutOn, let mm = restWatcher.restMm, restWatcher.restID != pingedRest else { return }
        guard appTakesPutt else { return }
        pingedRest = restWatcher.restID
        lastPing = (lastBallPts, mm)
        readyPingID += 1
        if soundsOn && readySoundOn { sounds.playReady() }
    }
    private var lastBallPts = 0.0
    /// The app will take a putt now (Undulation: lifecycle ready; Flat: the live ball not rolling).
    private var appTakesPutt: Bool {
        sloped ? lifecycle.phase == .ready && (greenMode != .course || course.takesPutt) : !live.rolling
    }

    // MARK: course mode (C2)

    /// After a course putt has been shown (rearmed, replay over): the view moves behind the ball, aim straight.
    private func syncCourseView() {
        guard inCourse, !course.synced, replay == nil, liveCelebration == nil, lifecycle.phase == .ready else { return }
        course.syncView(); aimRad = 0; lastPutt = nil; virtualPutt = nil
        checkReadyPing()
    }
    /// Score a course putt in the round (before the round moves on: the stroke it was).
    private func courseFinished(_ vp: VirtualPutt, _ row: inout PhonePuttRow) {
        row.courseHole = course.hole?.id; row.courseStroke = course.strokeNumber
        row.coursePlayer = course.player.flatMap { p in course.round?.players[p].name }
        let v = course.puttFinished(path: vp.path, holed: vp.holed, cupEvents: vp.cupEvents)
        row.course = v.map(CourseModel.note) ?? "not taken"
    }
    func courseStart(_ mode: CourseMode, players: [CoursePlayer] = CourseModel.soloPlayer) {
        course.start(mode, players: players); resetPutt(); aimRad = 0
    }
    func coursePlayAgain() { course.playAgain(); resetPutt(); aimRad = 0 }
    func courseNextHole() { course.nextHole(); resetPutt(); aimRad = 0 }
    func courseReady() { course.ready(); checkReadyPing() }
    var canCourseUndo: Bool {
        inCourse && course.canUndo && [.ready, .detecting, .result, .rearming].contains(lifecyclePhase)
    }
    /// Take back the last putt (a false or missed camera reading).
    func courseUndo() {
        guard canCourseUndo else { return }
        resetPutt(); course.undo(); aimRad = 0
    }
    func courseQuit() { course.quit(); resetPutt(); aimRad = 0 }


    /// Launch the virtual putt from a speed at 3 ft (m/s). Returns it, or nil if a putt is already active.
    private func launch(speed3Mps v: Double?, estimateM m: Double, crossingS: Double?, source: String) -> VirtualPutt? {
        if greenMode == .course && !course.takesPutt { return nil }   // course: only in a round, after Ready, from the ball's real spot
        let a = RollEstimate.deceleration(stimpFt: puttStimpFt), holeM = puttTargetFt * RollEstimate.metersPerFoot
        let sim = PuttSim.roll(on: surface, speed: (2 * a * m).squareRoot(), aim: aimRad, rollDecel: a, holeM: holeM)
        let now = Date()
        guard lifecycle.launch(crossingS: crossingS, durationS: sim.duration, now: Self.clock(now)) else { return nil }
        virtualCount += 1
        let vp = VirtualPutt(id: virtualCount, path: sim.path, holed: sim.holed, cupEvents: sim.cupEvents, launchedAt: now,
                             launchDelayS: cameraRollAt.map { now.timeIntervalSince($0) }, source: source, speed3Mps: v)
        virtualPutt = vp
        lastPutt = vp
        replay = nil                       // a new putt: any replay stops
        liveCelebration = nil              // ... and any celebration
        if vp.holed { celebrateLive(vp) }
        lifecyclePhase = lifecycle.phase
        return vp
    }

    #if targetEnvironment(simulator)
    /// Simulator only (no camera): launch a made-up putt of flat estimate `ft`, scored like a real one after `resultS`.
    /// Never on a phone; not logged.
    func demoPutt(estimateFt ft: Double, resultS: Double) {
        let m = ft * RollEstimate.metersPerFoot
        cameraRollStarted(); cameraRollAt = Date()
        guard let vp = launch(speed3Mps: nil, estimateM: m, crossingS: nil, source: "demo") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + resultS) { [self] in
            guard lifecycle.resultArrived(crossingS: nil, now: Self.clock()) == .sameAsLaunch else { return }
            let holeM = puttTargetFt * RollEstimate.metersPerFoot, end = vp.path.last ?? (0, 0)
            var row = PhonePuttRow(when: Date(), timeText: "demo", speedText: "demo")
            row.speedMps = 1; row.estimateFt = ft; row.targetFt = puttTargetFt; row.undulation = true; row.simPath = vp.path
            row.holed = vp.holed; row.fromHoleFt = vp.holed ? 0 : hypot(end.0, end.1 - holeM) / RollEstimate.metersPerFoot
            row.pathFrom = "demo"; row.stimpAtPutt = puttStimpFt
            if inCourse { courseFinished(vp, &row) } else { row.tier = GrooveTier.forMiss(ft: row.fromHoleFt ?? 0) }
            putts.insert(row, at: 0)
            lifecyclePhase = lifecycle.phase
        }
    }
    #endif

    private func cameraRollStarted() {
        guard sloped else { return }
        let wasReady = lifecycle.phase == .ready || lifecycle.phase == .detecting
        lifecycle.cameraRollStarted(now: Self.clock())
        if wasReady { cameraRollAt = Date() }
        lifecyclePhase = lifecycle.phase
    }

    /// Realistic greens (2026-12-27): the whole green; the hole is cut for this putt's distance (same seed = same
    /// green, a new distance cuts a new hole). Cached: placing the hole takes a few hundred tries.
    var surface: GreenSurface {
        if inCourse, let s = course.surface { return s }
        let holeM = targetFt * RollEstimate.metersPerFoot
        if let s = cachedSurface, s.seed == greenSeed, s.severity == severity, s.holeM == holeM { return s }
        let s = GreenSurface(seed: greenSeed, severity: severity, holeM: holeM)
        cachedSurface = s
        return s
    }
    private var cachedSurface: GreenSurface?
    func newGreen() { greenSeed = UInt64.random(in: 1...UInt64(Int32.max)) }
    @Published var game = GrooveScore()
    @Published var soundsOn = UserDefaults.standard.object(forKey: "soundsOn") as? Bool ?? true {
        didSet { UserDefaults.standard.set(soundsOn, forKey: "soundsOn") }
    }
    private lazy var sounds = GrooveSounds()
    /// What the "Test sound" button found: where the sound went, or why it did not play.
    @Published var soundTestText = ""
    func testSound() {
        let ok = sounds.playTest()
        soundTestText = ok ? "Playing through: \(GrooveSounds.outputName). Not hearing it? Check the volume (side buttons)."
                           : "Sound would not start: \(sounds.lastError ?? "unknown reason")."
    }
    /// Ready ping (2026-12-27): a short sound when the ball has settled on the mat and the app will take a putt.
    @Published var readySoundOn = UserDefaults.standard.object(forKey: "readySoundOn") as? Bool ?? true {
        didSet { UserDefaults.standard.set(readySoundOn, forKey: "readySoundOn") }
    }
    private var restWatcher = RestWatcher()
    /// Ball spotlight on the camera view (2026-12-27); nil-free, idle while the readout is off.
    let ballSpot = BallSpot()
    private var pingedRest = 0
    private var lastPing: (pts: Double, mm: P2)?
    /// Changes on each ping (the screen may flash "Ready").
    @Published private(set) var readyPingID = 0

    /// Replay (2026-12-27): the last putt's simulated roll drawn again from the start (display only: never scored or
    /// logged). Starts by itself once the result shows; `replayLast()` plays it again.
    struct Replay: Equatable {
        let putt: VirtualPutt
        let startedAt: Date
        let id: Int
    }
    @Published private(set) var replay: Replay?
    @Published private(set) var lastPutt: VirtualPutt?
    private var replayCount = 0
    static let replayDelayS = 1.0
    /// Made putts: the Saturday Floor celebration at the cup lasts this long after the drop (SaturdayFloor.swift).
    static let celebrationS = SaturdayFloor.length
    /// The party after a made putt, at `e` s after the ball reaches the cup: 0...1 (fades in, holds, fades out).
    static func partyLevel(_ e: Double) -> Double { SaturdayFloor.level(e) }
    /// The disco flag turning into the disco ball once it is down (0 flag, 1 ball), and back before it goes up.
    static func discoMorph(_ e: Double) -> Double {
        func smooth(_ u: Double) -> Double { let c = min(max(u, 0), 1); return c * c * (3 - 2 * c) }
        return smooth((e - 0.6) / 0.4) * (1 - smooth((e - (celebrationS - 1.3)) / 0.4))
    }
    /// How far the disco flag (then ball) has come down the flagstick toward the cup (0 at the top, 1 hanging over the cup).
    static func discoLower(_ e: Double) -> Double { SaturdayFloor.ballLower(e) }

    // MARK: live celebration (Saturday Floor, 2026-12-29)

    /// When the live (just putted) ball dropped, while its celebration plays; nil otherwise. Same celebration as a replay.
    @Published private(set) var liveCelebration: Date?
    /// A celebration is on screen or about to start (live or a holed replay): the course waits for it.
    var celebrating: Bool { liveCelebration != nil || replay?.putt.holed == true }

    private func celebrateLive(_ vp: VirtualPutt) {
        DispatchQueue.main.asyncAfter(deadline: .now() + vp.duration) { [weak self] in
            guard let self, self.lastPutt?.id == vp.id, self.replay == nil else { return }
            let start = Date()
            self.liveCelebration = start
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.celebrationS) { [weak self] in
                guard let self, self.liveCelebration == start else { return }
                self.liveCelebration = nil
                self.logCelebration("live")
                self.syncCourseView()
            }
        }
    }

    /// The player tapped the celebration: end it now (the course card then shows). Logged as "live_skipped" (its
    /// frame-rate numbers then also cover a little of the time before the drop).
    func skipCelebration() {
        guard liveCelebration != nil else { return }
        liveCelebration = nil
        logCelebration("live_skipped")
        syncCourseView()
    }

    /// Phone measurement: render frame rate and memory over the celebration just shown (Documents/live/celebrations.csv).
    private func logCelebration(_ source: String) {
        guard greenShowing else { return }
        let stats = RenderStats.shared.summary(lastSeconds: Self.celebrationS)
        let url = Self.liveFolder.appendingPathComponent("celebrations.csv")
        try? FileManager.default.createDirectory(at: Self.liveFolder, withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            try? "wall_time,source,green_view,render_fps_median,render_fps_low,memory_mb,thermal_state,reduce_motion,celebration_s\n"
                .write(to: url, atomically: true, encoding: .utf8)
        }
        let f = { (v: Double?) in v.map { String(format: "%.1f", $0) } ?? "" }
        let thermal = ["nominal", "fair", "serious", "critical"][min(ProcessInfo.processInfo.thermalState.rawValue, 3)]
        let line = [ISO8601DateFormatter().string(from: Date()), source,
                    UserDefaults.standard.bool(forKey: "green3D") ? "3d" : "2d",
                    f(stats?.median), f(stats?.low), f(RenderStats.memoryMB()), thermal,
                    UIAccessibility.isReduceMotionEnabled ? "yes" : "no", String(format: "%.1f", Self.celebrationS)]
            .joined(separator: ",")
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write((line + "\n").data(using: .utf8)!); try? h.close() }
    }
    /// Replay time (s from its start) when it ends.
    static func replayEndS(_ vp: VirtualPutt) -> Double {
        vp.holed ? vp.duration + GreenRoll.dropS + celebrationS : vp.duration + 2.5
    }
    /// Holed replays: how far the view has zoomed toward the cup (0...1) at replay time `t`: in over the last 1.3 s of
    /// the roll, held through the drop and the celebration, out over the last 0.6 s.
    static func replayZoom(_ vp: VirtualPutt, t: Double) -> Double {
        guard vp.holed else { return 0 }
        func smooth(_ u: Double) -> Double { let c = min(max(u, 0), 1); return c * c * (3 - 2 * c) }
        let end = replayEndS(vp)
        return min(smooth((t - (vp.duration - 1.3)) / 1.1), 1 - smooth((t - (end - 0.6)) / 0.6))
    }
    /// Whether the replay button can be used: a putt to show and none in play.
    var canReplay: Bool { lastPutt != nil && (lifecyclePhase == .ready || lifecyclePhase == .result || lifecyclePhase == .rearming) }

    func replayLast() {
        guard canReplay, let vp = lastPutt else { return }
        replayCount += 1
        let r = Replay(putt: vp, startedAt: Date(), id: replayCount)
        replay = r
        liveCelebration = nil
        if vp.holed {   // the cup knock and the Perfect Pitch chord again as the replay ball drops
            DispatchQueue.main.asyncAfter(deadline: .now() + vp.duration) { [weak self] in
                guard let self, self.replay?.id == r.id, self.soundsOn else { return }
                self.sounds.playCup(); self.sounds.play(.perfectPitch, streak: 0, after: true)
            }
        }
    }

    private func endReplayIfDone() {
        guard let r = replay else { return }
        if Date().timeIntervalSince(r.startedAt) > Self.replayEndS(r.putt) {
            replay = nil
            if r.putt.holed { logCelebration("replay") }
            syncCourseView()
        }
    }
    /// Live green (Milestone 11): the real ball's position on the mat, for display only.
    let live = LiveBall()
    /// True while the green is on screen: it then plays each result's sound when the drawn ball arrives.
    var greenShowing = false

    /// New target (Flat: 3-12 ft) or new hole (Undulation: 3-20 ft), in half feet.
    func newTarget() { targetFt = Double(Int.random(in: greenMode == .undulation ? 6...40 : 6...24)) / 2 }
    func resetGame() { game = GrooveScore() }

    /// Dance Floor: green speed (Stimpmeter, feet) for the estimated roll distance.
    @Published var stimpFt = UserDefaults.standard.object(forKey: "stimpFt") as? Double ?? 10 {
        didSet { UserDefaults.standard.set(stimpFt, forKey: "stimpFt") }
    }

    // Below the camera's frame queue: frames and the encoder come first (first phone session dropped frames in bursts).
    private let timer = LivePuttTimer(qos: .userInitiated)
    private var state: LivePuttState?
    private var cameraStats: (() -> LiveStats?)?

    nonisolated static var docs: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }
    nonisolated static var calFolder: URL { docs.appendingPathComponent("calibration") }
    nonisolated static var liveFolder: URL { docs.appendingPathComponent("live") }

    init() {
        courseSink = course.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        #if targetEnvironment(simulator)
        if UserDefaults.standard.bool(forKey: "courseFresh") { course.quit() }   // Simulator checks: a new round each run
        // `-courseRound quick1|groove9|practice`: start that round at once (no picker), for flow checks.
        if let m = UserDefaults.standard.string(forKey: "courseRound"), course.round == nil {
            let n = max(1, min(4, UserDefaults.standard.integer(forKey: "coursePlayers")))   // `-coursePlayers 2`
            course.start(m == "practice" ? .practice : m == "groove9" ? .groove9 : .quickSet(Int(m.dropFirst(5)) ?? 1),
                         players: Array(CoursePlayers.defaults.prefix(n)))
        }
        #endif
        timer.onState = { [weak self] s in DispatchQueue.main.async { self?.show(s) } }
        timer.onGatePutt = { [weak self] r in DispatchQueue.main.async { self?.record(r) } }
        timer.onLastGateSpeed = { [weak self] v, tc in
            DispatchQueue.main.async { self?.startEarlyRoll(speedMps: v, crossingS: tc) }
        }
        timer.onBall = { [weak self] pts, px in
            DispatchQueue.main.async {
                guard let self else { return }
                self.live.add(pts: pts, pixel: px)
                self.lastBallPts = pts
                self.restWatcher.add(t: pts, p: px.flatMap { self.cal?.ballOnMatMm($0) })
                self.checkReadyPing()
                self.ballSpot.pixel = px.map { CGPoint(x: $0.x, y: $0.y) }
                if px != nil { self.ballSpot.seenAt = Date() }
                self.ballSpot.ready = self.readoutOn && self.restWatcher.restMm != nil && self.appTakesPutt
                if self.live.rollID != self.lastLiveRoll { self.lastLiveRoll = self.live.rollID; self.cameraRollStarted() }
            }
        }
        lifecycle.resultHoldS = 5          // the ball sits where it stopped this long before rearming
        lifecycleTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tickLifecycle() }
        }
        if let name = UserDefaults.standard.string(forKey: "calibrationFile") {
            load(Self.calFolder.appendingPathComponent(name))
        }
    }

    /// Focal length (px) for a clip, from the field of view of the camera format it was recorded with.
    static func focalPx(for s: ClipSummary) -> (Double, String)? {
        guard let d = AVCaptureDevice(uniqueID: s.deviceUniqueID),
              let f = CameraCatalog.format(on: d, width: s.width, height: s.height, fps: s.nominalFPS) else { return nil }
        let fov = Double(f.videoFieldOfView)
        return (ClipCalibration.focalPx(width: s.width, horizontalFOVDeg: fov), String(format: "%.1f deg", fov))
    }

    func calibrate(from row: ClipRow) {
        guard !calibrating else { return }
        guard let (fPx, fovText) = Self.focalPx(for: row.summary) else {
            calText = "Cannot find the camera format of \(row.id) on this phone, so no focal length."
            return
        }
        calibrating = true
        calProgress = "Reading \(row.id)..."
        let clip = row.folder.appendingPathComponent("\(row.id).mov")
        let id = row.id
        Task.detached(priority: .userInitiated) {
            let t0 = Date()
            do {
                let r = try ClipCalibration.calibrate(clip: clip, fPx: fPx) { frames, stops in
                    Task { @MainActor in self.calProgress = "Frame \(frames): \(stops) card stops so far" }
                }
                let area = ClipCalibration.matArea(stops: r.stops, width: r.cal.size[0], height: r.cal.size[1], marginPx: 80)
                try FileManager.default.createDirectory(at: Self.calFolder, withIntermediateDirectories: true)
                let name = "\(id)_matcal.json"
                let url = Self.calFolder.appendingPathComponent(name)
                try r.cal.write(url)
                if let area { try JSONEncoder().encode(area).write(to: url.deletingPathExtension().appendingPathExtension("area.json")) }
                let secs = Date().timeIntervalSince(t0)
                await MainActor.run {
                    UserDefaults.standard.set(name, forKey: "calibrationFile")
                    self.load(url)
                    self.calText += String(format: "\n%d stops, %d frames read in %.0f s; focal %.0f px (format fov %@).",
                                           r.stops.count, r.framesRead, secs, fPx, fovText)
                    self.calibrating = false
                    self.calProgress = ""
                }
            } catch {
                await MainActor.run {
                    self.calText = "Calibration failed: \(error)"
                    self.calibrating = false
                    self.calProgress = ""
                }
            }
        }
    }

    private func load(_ url: URL) {
        guard let c = try? MatCalibration.load(url) else { return }
        cal = c
        let areaURL = url.deletingPathExtension().appendingPathExtension("area.json")
        matArea = (try? Data(contentsOf: areaURL)).flatMap { try? JSONDecoder().decode(PixelRect.self, from: $0) }
        calibrationLensCached = readCalibrationLens()
        calText = String(format: "From %@: camera %.0f mm above the mat (check with a tape), card fit rms %.2f mm, picture %dx%d.",
                         c.sourceClip ?? url.lastPathComponent, c.cameraHeightMm ?? 0, c.rmsMm, c.size[0], c.size[1])
    }

    var calibrationFile: URL? {
        UserDefaults.standard.string(forKey: "calibrationFile").map { Self.calFolder.appendingPathComponent($0) }
    }

    /// Start the 1'->3' readout on the running camera. Needs the same picture size as the calibration.
    /// Lens the calibration's card clip was recorded with (from that clip's summary, if it is still on the phone).
    /// Cached (read once per calibration): the screen asks for it on every refresh.
    @Published private(set) var calibrationLensCached: CalLens?
    struct CalLens: Equatable { let id: String; let name: String }
    var calibrationLens: CalLens? { calibrationLensCached }

    private func readCalibrationLens() -> CalLens? {
        guard let src = cal?.sourceClip else { return nil }
        let base = (src as NSString).deletingPathExtension
        let url = Self.docs.appendingPathComponent("clips").appendingPathComponent("\(base).json")
        guard let d = try? Data(contentsOf: url), let s = try? JSONDecoder().decode(ClipSummary.self, from: d) else { return nil }
        return CalLens(id: s.deviceUniqueID, name: s.deviceName)
    }

    /// For the camera log: header and row of the readout's state.
    func diag() -> (String, String) {
        let st = state?.stats ?? LivePuttStats()
        return ("readout_on,timer_frames,skipped_behind,idle,search_mean_ms,search_max_ms,backlog,ball_seen",
                [readoutOn ? "1" : "0", "\(st.frames)", "\(st.skipped)", "\(st.idle)", String(format: "%.1f", st.searchMeanMs),
                 String(format: "%.1f", st.searchMaxMs), "\(st.backlog)", ballSeen ? "1" : "0"].joined(separator: ","))
    }

    func start(camera: CameraSession, stats: (() -> LiveStats?)? = nil) -> String? {
        cameraStats = stats
        guard let cal, let area = matArea else { return "Calibrate first." }
        guard let a = camera.active else { return "Start the camera first." }
        if let lens = calibrationLens, lens.id != a.deviceUniqueID {
            return "The calibration was made with \(lens.name), but the camera is \(a.deviceName). Pick that lens (or calibrate again)."
        }
        guard a.width == cal.size[0], a.height == cal.size[1] else {
            return "The camera is \(a.width)x\(a.height) but the calibration is \(cal.size[0])x\(cal.size[1])."
        }
        let stride = max(1, Int((a.fps / 60).rounded()))
        timer.frameStride = stride
        timer.configure(cal: cal, roi: area, frameWidth: a.width, frameHeight: a.height)
        timer.startGates(towardRight: towardRight)
        live.configure(cal: cal, towardRight: towardRight)
        restWatcher.reset(); lastPing = nil
        ballSpot.frameSize = CGSize(width: a.width, height: a.height); ballSpot.pixel = nil; ballSpot.ready = false
        camera.puttTimer = timer
        try? FileManager.default.createDirectory(at: Self.liveFolder, withIntermediateDirectories: true)
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "")
        logURL = Self.liveFolder.appendingPathComponent("\(stamp)_gates.csv")
        try? (Self.logHeader + "\n").write(to: logURL!, atomically: true, encoding: .utf8)  // shareable from the start
        readoutOn = true
        return String(format: "Readout on: %.0f fps camera, every %d%@ frame used.", a.fps, stride,
                      stride == 1 ? "" : stride == 2 ? "nd" : stride == 3 ? "rd" : "th")
    }

    func stop(camera: CameraSession) {
        camera.puttTimer = nil
        timer.stop()
        readoutOn = false
        ballSpot.pixel = nil; ballSpot.ready = false
        readoutText = ""
        ballSeen = false
    }

    private var lastShown = Date.distantPast

    /// The timer reports ~10 times a second; the screen is refreshed at most twice a second, and only on a change
    /// (each refresh redraws the whole panel; a busy screen was a suspect for the camera's frame drops).
    private func show(_ s: LivePuttState) {
        state = s
        guard readoutOn else { return }
        let seen = s.ball != nil
        if seen != ballSeen { ballSeen = seen }
        guard Date().timeIntervalSince(lastShown) >= 0.5 else { return }
        lastShown = Date()
        let st = s.stats
        let text: String
        switch s.phase {
        case .ready:
            text = String(format: "search %.1f ms avg, %.1f max; skipped (behind) %d", st.searchMeanMs, st.searchMaxMs, st.skipped)
        case .failed(let m): text = m
        default: text = "\(s.phase)"
        }
        if text != readoutText { readoutText = text }
    }

    /// Called by the green when the drawn ball stops or drops: the cup knock first if it drops, then the result.
    func playArrival(_ row: PhonePuttRow, cup: Bool) {
        guard soundsOn else { return }
        if row.course != nil {                       // course: the cup knock and the Perfect Pitch chord when it drops
            if cup { sounds.playCup(); sounds.play(.perfectPitch, streak: 0, after: true) }
            return
        }
        guard let tier = row.tier else { return }
        if cup { sounds.playCup() }
        sounds.play(tier, streak: game.streak, after: cup)
    }

    private func startEarlyRoll(speedMps v: Double, crossingS tc: Double) {
        guard sloped,
              let m = RollEstimate.distanceFromStartM(speedAtFirstMps: nil, speedAtSecondMps: v,
                                                      deceleration: RollEstimate.deceleration(stimpFt: puttStimpFt)) else { return }
        _ = launch(speed3Mps: v, estimateM: m, crossingS: tc, source: "early_3ft")
    }

    private func record(_ r: GateResult) {
        let g1 = r.gatesMm[0], g2 = r.gatesMm[1]
        let time = r.timeBetween.map { String(format: "%.3f s", $0) }
            ?? (r.stoppedNearLast ? "stopped near 3'" : r.crossings[g1] != nil ? "stopped before 3'" : "not timed")
        var row = PhonePuttRow(when: Date(), timeText: time,
                                  speedText: r.speedAtFirst.map { String(format: "%.2f m/s", $0) } ?? "not timed",
                                  speedMps: r.speedAtFirst, timeS: r.timeBetween, speed3Mps: r.speedAtSecond)
        if let pg = lastPing, let t1 = r.crossings[g1], pg.pts < t1 {
            row.pingBefore1ftS = t1 - pg.pts; row.pingOffsetMm = simd_length(pg.mm - r.startMm)
        }
        if r.crossings[g1] != nil { lastPing = nil }        // one ping per putt
        let free = RollEstimate.isFreeRoll(speedAtFirstMps: r.speedAtFirst, travelM: r.travelMm / 1000)
        if !free { row.speedMps = nil }  // a foot or a stopped ball: kept in the log, not shown or scored
        if free, let m = RollEstimate.distanceFromStartM(speedAtFirstMps: r.speedAtFirst, speedAtSecondMps: r.speedAtSecond,
                                                   deceleration: RollEstimate.deceleration(stimpFt: puttStimpFt)) {
            let est = m / RollEstimate.metersPerFoot
            row.estimateFt = est; row.targetFt = puttTargetFt; row.stimpAtPutt = puttStimpFt
            if sloped {
                // The putt the ball is rolling (launched at 3 ft), or launch it now (no 3 ft speed came first).
                // Another run's result during a putt is logged but neither scored nor shown (PuttLifecycle).
                let holeM = puttTargetFt * RollEstimate.metersPerFoot
                let use = lifecycle.resultArrived(crossingS: r.crossings[g2], now: Self.clock())
                var vp: VirtualPutt?
                switch use {
                case .sameAsLaunch: vp = virtualPutt
                case .launchNow: vp = launch(speed3Mps: r.speedAtSecond, estimateM: m, crossingS: r.crossings[g2], source: "result")
                case .ignored: vp = nil
                }
                lifecyclePhase = lifecycle.phase
                if let vp {
                    let end = vp.path.last ?? (0, 0)
                    let d = vp.holed ? 0 : hypot(end.0, end.1 - holeM) / RollEstimate.metersPerFoot
                    row.undulation = true; row.aimRad = aimRad; row.simPath = vp.path; row.holed = vp.holed
                    row.fromHoleFt = d; row.pathFrom = vp.source; row.earlySpeed3Mps = vp.source == "early_3ft" ? vp.speed3Mps : nil
                    row.launchDelayS = vp.launchDelayS; row.cupEvents = vp.cupEvents.joined(separator: "+")
                    if inCourse { courseFinished(vp, &row) } else { row.tier = game.add(distanceFromHoleFt: d) }
                    if lifecycle.phase == .result { if greenShowing { playArrival(row, cup: row.holed) } }
                    else { pendingArrival = row }
                } else {
                    row.pathFrom = "ignored"; row.speedMps = nil          // not shown, not scored
                }
                row.ignoredEvents = lifecycle.ignored
            } else {
                let res = game.add(estimateFt: est, targetFt: targetFt)
                row.tier = res.tier; row.missFt = res.missFt
            }
            if soundsOn && !greenShowing, let tier = row.tier { sounds.play(tier, streak: game.streak) }
        }
        putts.insert(row, at: 0)
        if putts.count > 50 { putts.removeLast() }
        guard let url = logURL else { return }
        let cam = cameraStats?()
        let f = { (v: Double?) in v.map { String(format: "%.4f", $0) } ?? "" }
        var cols: [String] = [ISO8601DateFormatter().string(from: Date()), "\(r.firstFrame)", "\(r.lastFrame)",
                   String(format: "%.1f", r.startMm.x), String(format: "%.1f", r.startMm.y),
                   f(r.crossings[g1]), f(r.crossings[g2]), f(r.timeBetween), f(r.speedAtFirst),
                   String(format: "%.0f", r.travelMm), towardRight ? "right" : "left",
                   calibrationFile?.lastPathComponent ?? "", "\(state?.stats.skipped ?? 0)",
                   String(format: "%.1f", state?.stats.searchMeanMs ?? 0), String(format: "%.1f", state?.stats.searchMaxMs ?? 0),
                   "\(cam?.driverDrops ?? 0)", "\(cam?.dropsLate ?? 0)", "\(cam?.dropsOutOfBuffers ?? 0)", "\(cam?.dropsOther ?? 0)",
                   "\(ProcessInfo.processInfo.thermalState.rawValue)", f(r.speedAtSecond),
                   String(format: "%.1f", row.stimpAtPutt ?? stimpFt), row.targetFt.map { String(format: "%.1f", $0) } ?? "",
                   row.estimateFt.map { String(format: "%.4f", $0) } ?? "", row.tier.map { "\($0.points)" } ?? ""]
        let endFt = row.simPath.last.map { (String(format: "%.4f", $0.0 / RollEstimate.metersPerFoot),
                                            String(format: "%.4f", $0.1 / RollEstimate.metersPerFoot)) }
        let undCols: [String] = [row.course != nil ? "course" : row.tier == nil ? "" : (row.undulation ? "undulation" : "flat"),
                   row.undulation ? "\(greenSeed)" : "", row.undulation ? severity.rawValue : "",
                   row.aimRad.map { String(format: "%.2f", $0 * 180 / .pi) } ?? "",
                   endFt?.0 ?? "", endFt?.1 ?? "",
                   row.undulation ? (row.holed ? "1" : "0") : "",
                   row.fromHoleFt.map { String(format: "%.4f", $0) } ?? ""]
        cols += undCols
        // Milestone 13: which green was showing, its frame rate over the last 6 s (median, lowest 0.5 s) and memory.
        let stats = RenderStats.shared.summary(lastSeconds: 6)
        cols += [UserDefaults.standard.bool(forKey: "green3D") && sloped ? "3d" : "2d",
                 stats.map { String(format: "%.1f", $0.median) } ?? "", stats.map { String(format: "%.1f", $0.low) } ?? "",
                 RenderStats.memoryMB().map { String(format: "%.0f", $0) } ?? "",
                 row.undulation ? "realistic" : "", row.pathFrom ?? "", f(row.earlySpeed3Mps),
                 f(row.launchDelayS), row.ignoredEvents.map { "\($0)" } ?? "",
                 row.undulation ? "rim2025" : "", row.cupEvents ?? "",
                 f(row.pingBefore1ftS), row.pingOffsetMm.map { String(format: "%.1f", $0) } ?? "",
                 row.courseHole ?? "", row.courseStroke.map { "\($0)" } ?? "",
                 (row.course ?? "").replacingOccurrences(of: ",", with: ";"),
                 (row.coursePlayer ?? "").replacingOccurrences(of: ",", with: ";")]
        let line = cols.joined(separator: ",")
        let header = Self.logHeader
        if !FileManager.default.fileExists(atPath: url.path) {
            try? (header + "\n").write(to: url, atomically: true, encoding: .utf8)
        }
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write((line + "\n").data(using: .utf8)!); try? h.close()
        }
    }

    static let logHeader = "wall_time,first_frame,last_frame,start_x_mm,start_y_mm,cross_1ft_s,cross_3ft_s,time_1to3_s,speed_at_1ft_mps,travel_mm,toward,calibration,skipped_so_far"
        + ",search_mean_ms,search_max_ms,camera_drops,drops_late,drops_out_of_buffers,drops_other,thermal_state,speed_at_3ft_mps,stimp_ft,target_ft,estimate_ft,points"
        + ",mode,green_seed,severity,aim_deg,end_x_ft,end_z_ft,holed,from_hole_ft"
        + ",green_view,render_fps_median,render_fps_low,memory_mb,green_model,path_from,early_speed_3ft_mps,launch_delay_s,ignored_events,cup_model,cup_events"
        + ",ready_ping_before_1ft_s,ready_ping_offset_mm"
        + ",course_hole,course_stroke,course_result,course_player"
}
