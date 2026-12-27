import Foundation

/// Milestone 14: one virtual putt at a time (Jonathan, 2026-12-27). Groove Vision only starts a putt; once it is
/// launched, Groove Physics owns the ball until it has stopped, the result has been shown and the lifecycle rearms.
/// Camera events in between (a "new roll" from a rebound, a hand or a foot; a duplicate result) are counted and
/// ignored, so they cannot reset or change the virtual putt.
///
///   ready -> detecting (camera saw the ball start rolling)
///         -> simulating (launched: the measured speed at 3 ft, or the result if that came first)
///         -> settling (the virtual ball has stopped or dropped; waiting for the scored result if not in yet)
///         -> result (shown for `resultHoldS`) -> rearming (`rearmS`) -> ready
public enum PuttPhase: String, Equatable { case ready, detecting, simulating, settling, result, rearming }

public struct PuttLifecycle {
    public private(set) var phase: PuttPhase = .ready
    /// Camera events ignored because a putt was active (for the log).
    public private(set) var ignored = 0
    /// The 3 ft crossing (camera clock, s) of the launched putt, to match its scored result.
    public private(set) var launchedCrossing: Double?
    public private(set) var launchedAt: Double?
    public private(set) var hasResult = false
    /// A false start (no launch) returns to ready after this; a launched putt whose result never comes (not a free
    /// roll) rearms this long after the ball stops.
    public var detectTimeoutS = 8.0
    public var resultWaitS = 6.0
    public var resultHoldS = 2.5
    public var rearmS = 0.5
    /// Same putt if the 3 ft crossings agree within this (s).
    public var crossingTolS = 0.02
    private var stopAt = 0.0, phaseAt = 0.0

    public init() {}

    public var active: Bool { phase == .simulating || phase == .settling || phase == .result || phase == .rearming }

    /// The camera saw the ball start rolling.
    public mutating func cameraRollStarted(now: Double) {
        switch phase {
        case .ready: set(.detecting, now)
        case .detecting: phaseAt = now              // a fresh start of the same attempt
        default: ignored += 1
        }
    }

    /// Start the virtual putt (`durationS`: its roll time to the stop or the cup). False if a putt is already active.
    @discardableResult
    public mutating func launch(crossingS: Double?, durationS: Double, now: Double) -> Bool {
        guard phase == .ready || phase == .detecting else { ignored += 1; return false }
        launchedCrossing = crossingS; launchedAt = now; hasResult = false
        stopAt = now + max(durationS, 0)
        set(.simulating, now)
        return true
    }

    public enum ResultUse: Equatable {
        /// The scored result of the launched putt: score the roll already playing.
        case sameAsLaunch
        /// No putt launched yet: launch from this result.
        case launchNow
        /// Another putt, a duplicate, or too late: log it, do not score it or touch the green.
        case ignored
    }

    /// The readout's scored result arrived (`crossingS`: its 3 ft crossing, nil if not timed there).
    public mutating func resultArrived(crossingS: Double?, now: Double) -> ResultUse {
        switch phase {
        case .ready, .detecting:
            return .launchNow
        case .simulating, .settling:
            let same: Bool
            if let a = launchedCrossing, let b = crossingS { same = abs(a - b) <= crossingTolS }
            else { same = launchedCrossing == nil && crossingS == nil }
            guard same, !hasResult else { ignored += 1; return .ignored }
            hasResult = true
            if phase == .settling { set(.result, now) }
            return .sameAsLaunch
        case .result, .rearming:
            ignored += 1
            return .ignored
        }
    }

    /// Advance timers (call every frame or so).
    public mutating func tick(now: Double) {
        switch phase {
        case .detecting:
            if now - phaseAt >= detectTimeoutS { set(.ready, now) }
        case .simulating:
            if now >= stopAt { set(hasResult ? .result : .settling, now) }
        case .settling:
            if hasResult { set(.result, now) } else if now - phaseAt >= resultWaitS { set(.rearming, now) }
        case .result:
            if now - phaseAt >= resultHoldS { set(.rearming, now) }
        case .rearming:
            if now - phaseAt >= rearmS { set(.ready, now); launchedCrossing = nil; launchedAt = nil; hasResult = false }
        case .ready: break
        }
    }

    /// Back to ready at once (the user changed the hole, green or mode).
    public mutating func reset(now: Double) {
        set(.ready, now); launchedCrossing = nil; launchedAt = nil; hasResult = false
    }

    private mutating func set(_ p: PuttPhase, _ now: Double) { phase = p; phaseAt = now }
}

extension PuttSim {
    /// The ball on a rolled path `t` seconds after launch, between the fixed 1/240 s physics steps (linear), so the
    /// picture is smooth at any frame rate and the same at every frame rate. Speed and acceleration from the steps.
    public struct Sample {
        public let x, z: Double            // m
        public let speed: Double           // m/s
        public let accel: Double           // m/s^2, along the motion (negative = slowing)
        public let distance: Double        // m rolled so far
        public let done: Bool              // stopped or in the cup
    }

    public static func sample(_ path: [(Double, Double)], at t: Double) -> Sample {
        guard path.count > 1 else { return Sample(x: path.first?.0 ?? 0, z: path.first?.1 ?? 0, speed: 0, accel: 0, distance: 0, done: true) }
        let f = max(t, 0) / dt, n = path.count - 1
        let i = min(Int(f), n), u = i < n ? f - Double(i) : 0
        let a = path[i], b = path[min(i + 1, n)]
        let x = a.0 + (b.0 - a.0) * u, z = a.1 + (b.1 - a.1) * u
        func v(_ k: Int) -> Double {
            let k = min(max(k, 0), n - 1)
            return hypot(path[k + 1].0 - path[k].0, path[k + 1].1 - path[k].1) / dt
        }
        var dist = 0.0
        for k in 0..<i { dist += hypot(path[k + 1].0 - path[k].0, path[k + 1].1 - path[k].1) }
        dist += hypot(x - a.0, z - a.1)
        let done = i >= n
        let sp = done ? 0 : v(i)
        let acc = done ? 0 : (v(i + 1) - v(i - 1)) / (2 * dt)
        return Sample(x: x, z: z, speed: sp, accel: acc, distance: dist, done: done)
    }
}
