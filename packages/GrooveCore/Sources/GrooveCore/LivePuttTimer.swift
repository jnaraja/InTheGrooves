// Live putt readout (Milestone 6): the putt-check method on camera frames as they arrive.
//
// On the camera queue, every frame: copy only the mat area plus the finder's margin (small and quick, so the
// camera buffer goes back at once and a recording never waits). On the timer's own queue, in order: ball search
// (following window, vpeak centre), steady clock, PuttTracker. If the timer falls more than `maxBacklog` frames
// behind, the ball search is skipped for new frames (the clock still gets their stamps) and they are counted:
// that count is the live answer to "can it keep up at 60 fps?".
//
// The crop starts where BallFinder.find(roi:) would crop the full frame, so the search sees exactly the same pixels
// as putt-check on a recording of the same frames.
import CoreMedia
import CoreVideo
import Foundation

public struct LivePuttStats {
    public var frames = 0
    /// Frames whose ball search was skipped because the timer was behind (should stay 0).
    public var skipped = 0
    /// Frames not searched on purpose: with no ball on the mat, only every `lostEvery`-th frame is searched.
    public var idle = 0
    /// Ball search time over the last ~2 s (ms).
    public var searchMeanMs = 0.0
    public var searchMaxMs = 0.0
    public var backlog = 0
    public init() {}
}

public struct LivePuttState {
    public enum Phase: Equatable { case idle, findingLines(Int), ready, failed(String) }
    public var phase: Phase = .idle
    public var lines: [FootLine] = []
    public var ball: BallCandidate?
    public var frameWidth = 0, frameHeight = 0
    public var stats = LivePuttStats()
    public init() {}
}

public final class LivePuttTimer {
    /// Called on the timer's queue; hop to the main thread before touching UI.
    public var onState: ((LivePuttState) -> Void)?
    public var onPutt: ((PuttResult) -> Void)?
    /// No-paint timing (Milestone 7): putts timed between distance gates from where the ball started.
    public var onGatePutt: ((GateResult) -> Void)?
    /// Early speed at the last gate (m/s), ~0.1 s after the ball passes it (GateTracker.onLastGateSpeed). Display only.
    public var onLastGateSpeed: ((_ speedMps: Double, _ crossingS: Double) -> Void)?
    /// Display only (Milestone 11 live green): every searched frame's capture time (s) and ball centre in full-frame
    /// pixels, nil if not found. Frames not searched (skipped, or idle while no ball is followed) are not reported.
    /// Called on the timer's queue. Timing does not use it.
    public var onBall: ((Double, P2?) -> Void)?
    public var maxBacklog = 8
    public var subpixel = "vpeak"
    /// With no ball to follow, search the whole mat only on every n-th frame (a full search is ~25 ms, more than
    /// a 60 fps frame); a putt always starts from a ball already found at rest, which the window then follows.
    public var lostEvery = 3
    /// Use every n-th camera frame (4 at 240 fps = 60 fps processing). Used frames are renumbered 0, 1, 2, ... so
    /// the trackers' per-frame rules (made at 60 fps) hold as on the Mac; times come from the frames' own stamps.
    public var frameStride = 1

    private let queue: DispatchQueue
    private let lock = NSLock()
    // Guarded by lock (read on the camera queue):
    private var running = false
    private var cropRect: PixelRect?
    private var backlog = 0
    private var frameIndex = 0
    private var lineFrames = 0  // >0: collecting frames for the clean mat, one every `lineEvery`
    // Timer queue only:
    private var cal: MatCalibration?
    private var localROI: PixelRect?
    private var originQ = P2(0, 0)
    private var firstFeet: Int?
    private var tracker: PuttTracker?
    private var gateTracker: GateTracker?
    private var follower: BallFollower?
    private var state = LivePuttState()
    private var picked: [GrayImage] = []
    private var wantLines = false  // timer-queue side of lineFrames: picks after the 40th are ignored
    private var recentMs: [(Double, Double)] = []
    private let lineEvery = 6, lineCount = 40

    /// qos: the timer queue's priority. The Mac keeps .userInteractive (as validated); the phone uses
    /// .userInitiated so frame delivery and the encoder come first.
    public init(qos: DispatchQoS = .userInteractive) {
        queue = DispatchQueue(label: "groovecore.putttimer", qos: qos)
    }

    /// Calibration and mat area (full-res pixels). Stops the readout; find the foot lines again afterwards.
    public func configure(cal: MatCalibration, roi: PixelRect, frameWidth: Int, frameHeight: Int) {
        let m = Int(BallFinderParams().maxDiameterPx / 2)
        let x0 = max(0, roi.x - m), y0 = max(0, roi.y - m)
        let x1 = min(frameWidth, roi.x + roi.width + m), y1 = min(frameHeight, roi.y + roi.height + m)
        lock.lock()
        running = false; lineFrames = 0
        cropRect = PixelRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
        lock.unlock()
        queue.async { [self] in
            self.cal = cal
            localROI = PixelRect(x: roi.x - x0, y: roi.y - y0, width: roi.width, height: roi.height)
            originQ = P2(Double(x0), Double(y0))
            tracker = nil; follower = nil; picked = []
            state = LivePuttState(); state.frameWidth = frameWidth; state.frameHeight = frameHeight
            publish()
        }
    }

    /// Collect a clean picture of the mat (40 frames over ~4 s; keep the mat clear) and find the foot lines.
    public func findLines(leftmostFeet: Int? = nil) {
        queue.async { [self] in firstFeet = leftmostFeet }
        lock.lock(); running = false; lineFrames = 1; lock.unlock()
        queue.async { [self] in
            picked = []; wantLines = true; tracker = nil; gateTracker = nil; follower = nil
            state.lines = []; state.phase = .findingLines(0); publish()
        }
    }

    /// No-paint timing: no foot lines needed; times putts between gates (1 ft, 3 ft) measured from where the ball
    /// started, counting only rolls toward the right (or left) of the picture.
    public func startGates(towardRight: Bool) {
        lock.lock(); running = false; lineFrames = 0; lock.unlock()
        queue.async { [self] in
            guard let cal, let roi = localROI else { return }
            wantLines = false; picked = []; tracker = nil
            let g = GateTracker(cal: cal, forward: GateTracker.toward(cal, right: towardRight))
            g.onPutt = { [weak self] r in self?.onGatePutt?(r) }
            g.onLastGateSpeed = { [weak self] v, tc in self?.onLastGateSpeed?(v, tc) }
            gateTracker = g
            var f = BallFollower(roi: roi)
            f.params.subpixel = subpixel
            follower = f
            state.lines = []
            state.phase = .ready
            state.stats = LivePuttStats()
            recentMs = []
            lock.lock(); running = true; lock.unlock()
            publish()
        }
    }

    /// Frames offered but not yet processed.
    public var backlogNow: Int { lock.lock(); defer { lock.unlock() }; return backlog }

    public func stop() {
        lock.lock(); running = false; lineFrames = 0; lock.unlock()
    }

    /// Call from the camera's frame queue for every frame.
    public func offer(_ sampleBuffer: CMSampleBuffer) {
        lock.lock()
        let raw = frameIndex; frameIndex += 1  // every camera frame gets a number, used or not
        let stride = max(1, frameStride)
        guard raw % stride == 0 else { lock.unlock(); return }
        let index = raw / stride
        let collecting = lineFrames > 0, live = running
        guard (collecting || live), let rect = cropRect else { lock.unlock(); return }
        var takeLine = false
        if collecting { takeLine = (lineFrames - 1) % lineEvery == 0; lineFrames += 1 }
        let behind = backlog >= maxBacklog
        backlog += 1
        lock.unlock()

        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        let needImage = takeLine || (live && !behind)
        let img = needImage ? CMSampleBufferGetImageBuffer(sampleBuffer).flatMap { GrayImage(luma: $0, region: rect) } : nil
        queue.async { [self] in
            if takeLine, let img { addLineFrame(img) }
            if live { track(index: index, pts: pts, image: behind ? nil : img, skipped: behind) }
            lock.lock(); backlog -= 1; let b = backlog; lock.unlock()
            state.stats.backlog = b
            if index % 6 == 0 { publish() }
        }
    }

    // MARK: timer queue

    private func addLineFrame(_ img: GrayImage) {
        guard wantLines else { return }
        picked.append(img)
        state.phase = .findingLines(picked.count)
        guard picked.count >= lineCount, let cal, let roi = localROI else { publish(); return }
        lock.lock(); lineFrames = 0; lock.unlock()
        wantLines = false
        let d = originQ
        let marks = FootLineFinder.find(FootLineFinder.cleanMat(picked), roi: roi).map { m -> FootMark in
            return FootMark(xMid: m.xMid + d.x, yMid: m.yMid + d.y, top: m.top + d, bottom: m.bottom + d)
        }
        picked = []
        let lines = FootLineFinder.footLines(marks, cal: cal, firstFeet: firstFeet)
        state.lines = lines
        let feet = Set(lines.map(\.feet))
        guard feet.contains(8), feet.contains(6) else {
            state.phase = .failed("Found \(lines.count) foot lines (\(lines.map { "\($0.feet)'" }.joined(separator: " "))); "
                                  + "need 8' and 6'. Clear the mat and check the mat area covers the lines.")
            publish(); return
        }
        let t = PuttTracker(cal: cal, lines: lines)
        t.onPutt = { [weak self] r in self?.onPutt?(r) }
        tracker = t
        var f = BallFollower(roi: roi)
        f.params.subpixel = subpixel
        follower = f
        state.phase = .ready
        state.stats = LivePuttStats()
        recentMs = []
        lock.lock(); running = true; lock.unlock()
        publish()
    }

    private func track(index: Int, pts: Double, image: GrayImage?, skipped: Bool) {
        guard tracker != nil || gateTracker != nil, follower != nil else { return }
        state.stats.frames += 1
        var ball: BallCandidate?
        var searched = false
        if skipped {
            state.stats.skipped += 1
        } else if !follower!.isFollowing && index % lostEvery != 0 {
            state.stats.idle += 1
        } else if let image {
            searched = true
            let s = hostSeconds()
            ball = follower!.find(in: image)
            let ms = (hostSeconds() - s) * 1000
            recentMs.append((pts, ms))
            recentMs.removeAll { pts - $0.0 > 2 }
            state.stats.searchMeanMs = recentMs.map(\.1).reduce(0, +) / Double(recentMs.count)
            state.stats.searchMaxMs = recentMs.map(\.1).max() ?? 0
        }
        if var b = ball {
            b.x += originQ.x; b.y += originQ.y
            ball = b
        }
        state.ball = ball
        tracker?.add(frame: index, pts: pts, ball: ball.map { P2($0.x, $0.y) })
        gateTracker?.add(frame: index, pts: pts, ball: ball.map { P2($0.x, $0.y) })
        if searched { onBall?(pts, ball.map { P2($0.x, $0.y) }) }
    }

    private func publish() { onState?(state) }
}
