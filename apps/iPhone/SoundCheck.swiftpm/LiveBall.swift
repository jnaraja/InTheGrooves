import Foundation
import GrooveCore
import simd

/// Milestone 11 live green: follows the real ball on the mat so the drawn ball moves with it. Display only: timing
/// and scoring still come from GateTracker. Fed on the main thread with each searched frame (LivePuttTimer.onBall).
///
/// - waiting: finds the rest point (ball still within 5 mm for 0.3 s);
/// - rolling: once the ball is 150 mm past the rest point along the putting direction (setting the ball moves it
///   ~90 mm: replay of 040158Z), `ft` is the live distance rolled (ft, never decreasing) and `speedFtS` the speed
///   over the last 0.1 s;
/// - the roll ends when the ball is lost for 0.2 s (left the view) or slows below 0.15 ft/s: `endID` changes;
///   `endFt` is the last distance and `endSpeedFtS` the top speed of the last 0.3 s (a ball stopped by something at
///   the mat's end loses its speed at once; the green carries it on at the speed it had).
@MainActor
final class LiveBall: ObservableObject {
    @Published private(set) var rollID = 0
    @Published private(set) var endID = 0
    /// Changes once per roll when the ball first passes 3 ft with a speed: the green then starts the putt's
    /// simulated path right away (2026-12-27: the drawn ball used to follow the mat's distance past the hole).
    @Published private(set) var at3ftID = 0
    private(set) var speedAt3FtS = 0.0
    private var passed3 = false
    private(set) var rolling = false
    private(set) var ft = 0.0
    private(set) var speedFtS = 0.0
    private(set) var endFt = 0.0
    private(set) var endSpeedFtS = 0.0

    private var cal: MatCalibration?
    private var forward = P2(1, 0)
    private var samples: [(t: Double, p: P2)] = []     // recent mat positions (mm)
    private var rest: P2?
    private var lastSeen = 0.0
    private var rollStartT = 0.0
    private var along: [(t: Double, d: Double)] = []   // this roll: distance along the putting direction (mm)
    private var speeds: [(t: Double, v: Double)] = []  // this roll: recent speeds (ft/s)

    private static let mmPerFt = 304.8

    func configure(cal: MatCalibration, towardRight: Bool) {
        self.cal = cal
        forward = GateTracker.toward(cal, right: towardRight)
        reset()
    }

    func reset() {
        samples = []; rest = nil; along = []; speeds = []; rolling = false; ft = 0; speedFtS = 0
    }

    func add(pts: Double, pixel: P2?) {
        guard let cal else { return }
        guard let px = pixel, let p = cal.ballOnMatMm(px) else {
            if rolling, pts - lastSeen > 0.2 { end() }
            return
        }
        lastSeen = pts
        samples.append((pts, p))
        samples.removeAll { pts - $0.t > 0.5 }

        if !rolling {
            // Rest point: the last 0.3 s all within 5 mm of their mean.
            let recent = samples.filter { pts - $0.t <= 0.3 }
            if recent.count >= 8 {
                let m = recent.map(\.p).reduce(P2(0, 0), +) / Double(recent.count)
                if recent.allSatisfy({ simd_length($0.p - m) <= 5 }) { rest = m }
            }
            if let r = rest, simd_dot(p - r, forward) > 150 {
                rolling = true
                rollStartT = pts
                speeds = []
                along = [(pts, simd_dot(p - r, forward))]
                ft = along[0].d / Self.mmPerFt
                passed3 = false
                rollID += 1
            }
            return
        }

        guard let r = rest else { return }
        let d = simd_dot(p - r, forward)
        along.append((pts, d))
        along.removeAll { pts - $0.t > 0.3 }
        ft = max(ft, d / Self.mmPerFt)
        // Speed: straight-line fit of distance over the last 0.1 s.
        let w = along.filter { pts - $0.t <= 0.1 }
        if w.count >= 3 {
            let mt = w.map(\.t).reduce(0, +) / Double(w.count), md = w.map(\.d).reduce(0, +) / Double(w.count)
            let num = w.map { ($0.t - mt) * ($0.d - md) }.reduce(0, +)
            let den = w.map { ($0.t - mt) * ($0.t - mt) }.reduce(0, +)
            if den > 0 {
                speedFtS = max(num / den, 0) / Self.mmPerFt
                speeds.append((pts, speedFtS))
                speeds.removeAll { pts - $0.t > 0.3 }
            }
            if !passed3, ft >= 3, speedFtS > 0.15 {
                passed3 = true
                speedAt3FtS = speedFtS
                at3ftID += 1
            }
            if speedFtS < 0.15, pts - rollStartT > 0.25 { end() }
        }
    }

    private func end() {
        guard rolling else { return }
        rolling = false
        endFt = ft
        endSpeedFtS = speeds.map(\.v).max() ?? speedFtS
        rest = nil
        samples = []
        endID += 1
    }
}
