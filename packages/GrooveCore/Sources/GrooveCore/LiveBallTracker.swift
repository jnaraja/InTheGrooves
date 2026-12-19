// Live ball finding for a preview. Runs BallFinder on its own queue and skips frames while busy, so the camera's
// frame queue (and any recording) never waits on it. Rest logic matches RestFinder.segments.
import CoreMedia
import CoreVideo
import Foundation

public struct LiveBallState {
    public var candidate: BallCandidate?
    public var frameWidth: Int
    public var frameHeight: Int
    /// True once the ball has held still (within stillTolerancePx) for stillMinSeconds.
    public var atRest: Bool
    public var restSeconds: Double
    /// Frames analysed per second (the finder cannot keep up with every frame).
    public var analysedFPS: Double
    public var lastAnalysisMs: Double
}

/// Incremental form of RestFinder.segments: feed one (time, best) at a time.
public struct RestTracker {
    public var params: BallFinderParams
    private var run: [(Double, BallCandidate)] = []

    public init(params: BallFinderParams = BallFinderParams()) { self.params = params }

    public mutating func update(time t: Double, best d: BallCandidate?) -> (atRest: Bool, seconds: Double) {
        guard let d else { run.removeAll(); return (false, 0) }
        if !run.isEmpty {
            let tail = run.suffix(15)
            let ax = RestFinder.median(tail.map { $0.1.x }), ay = RestFinder.median(tail.map { $0.1.y })
            if ((d.x - ax) * (d.x - ax) + (d.y - ay) * (d.y - ay)).squareRoot() > params.stillTolerancePx { run.removeAll() }
        }
        run.append((t, d))
        if run.count > 600 { run.removeFirst(run.count - 600) }  // only the recent tail matters
        let held = t - run.first!.0
        return (run.count >= 2 && held >= params.stillMinSeconds, held)
    }

    public mutating func reset() { run.removeAll() }
}

public final class LiveBallTracker {
    public var onUpdate: ((LiveBallState) -> Void)?
    private let queue = DispatchQueue(label: "groovecore.ballfinder", qos: .userInitiated)
    private let lock = NSLock()
    private var busy = false
    private var roi: PixelRect?
    private var enabled = true
    private var rest = RestTracker()
    private var recentTimes: [Double] = []

    public init() {}

    public func setROI(_ r: PixelRect?) { lock.lock(); roi = r; lock.unlock() }
    public func setEnabled(_ on: Bool) { lock.lock(); enabled = on; lock.unlock() }

    /// Call from the camera's frame queue for every frame; returns at once if the finder is busy.
    public func offer(_ sampleBuffer: CMSampleBuffer) {
        lock.lock()
        if busy || !enabled { lock.unlock(); return }
        busy = true
        let roiNow = roi
        lock.unlock()
        guard let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { finish(); return }
        let t = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        queue.async { [self] in
            let start = hostSeconds()
            var state: LiveBallState?
            if let gray = GrayImage(luma: pb) {
                let best = BallFinder.find(in: gray, roi: roiNow).first
                let r = rest.update(time: t, best: best)
                recentTimes.append(t)
                if recentTimes.count > 30 { recentTimes.removeFirst() }
                let span = (recentTimes.last ?? 0) - (recentTimes.first ?? 0)
                state = LiveBallState(candidate: best, frameWidth: gray.width, frameHeight: gray.height,
                                      atRest: r.atRest, restSeconds: r.seconds,
                                      analysedFPS: span > 0 ? Double(recentTimes.count - 1) / span : 0,
                                      lastAnalysisMs: (hostSeconds() - start) * 1000)
            }
            finish()
            if let state { onUpdate?(state) }
        }
    }

    public func reset() {
        queue.async { [self] in rest.reset(); recentTimes.removeAll() }
    }

    private func finish() { lock.lock(); busy = false; lock.unlock() }
}
