// Mat calibration from a recorded card clip (card slid end to end along the mat, as lab/matcal.py).
// Shared by matcal-swift (Mac) and the iPhone app. Reads the clip's luma plane, finds the four card tags every
// `every` frames, groups still samples into card stops, fits the mat, then adds the camera height.
import AVFoundation
import Foundation

public enum ClipCalibration {
    public enum Failure: Error, CustomStringConvertible {
        case noVideo, cannotRead(String), tooFewStops(Int)
        public var description: String {
            switch self {
            case .noVideo: return "the clip has no video track"
            case .cannotRead(let m): return "cannot read the clip: \(m)"
            case .tooFewStops(let n): return "found \(n) still card stops; need at least 3 (hold the card still ~2 s at each stop)"
            }
        }
    }

    public struct Result {
        public var cal: MatCalibration
        public var stops: [CardStop]
        public var framesRead: Int
    }

    /// Card stops from a clip. `every` = 15 frames as lab/matcal.py (kept the same at any frame rate, so the phone
    /// and the Mac tools read the same samples from the same clip). `progress` gets (frames read, stops so far).
    public static func stops(clip: URL, every: Int = 15, card: CardGeometry = .v1,
                             progress: ((Int, Int) -> Void)? = nil) throws -> (stops: [CardStop], width: Int, height: Int, frames: Int) {
        let asset = AVURLAsset(url: clip)
        guard let track = asset.tracks(withMediaType: .video).first else { throw Failure.noVideo }
        let reader: AVAssetReader
        do { reader = try AVAssetReader(asset: asset) } catch { throw Failure.cannotRead("\(error)") }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
        output.alwaysCopiesSampleData = false
        reader.add(output)
        guard reader.startReading() else { throw Failure.cannotRead(reader.error.map { "\($0)" } ?? "unknown") }
        let det = TagDetector()
        var samples: [(frame: Int, tags: [Int: [P2]])] = []
        var width = 0, height = 0, i = 0
        while let sb = output.copyNextSampleBuffer() {
            defer { i += 1 }
            guard i % every == 0 else { continue }
            autoreleasepool {
                guard let pb = CMSampleBufferGetImageBuffer(sb), let gray = GrayImage(luma: pb) else { return }
                width = gray.width; height = gray.height
                var tags: [Int: [P2]] = [:]
                for t in det.detect(gray) where card.corners[t.id] != nil { tags[t.id] = t.corners.map { P2($0.x, $0.y) } }
                if tags.count == 4 { samples.append((i, tags)) }
            }
            if i % (every * 20) == 0 { progress?(i, CardStop.fromSamples(samples, every: every).count) }
        }
        if reader.status == .failed { throw Failure.cannotRead(reader.error.map { "\($0)" } ?? "unknown") }
        return (CardStop.fromSamples(samples, every: every), width, height, i)
    }

    /// Stops -> fit -> camera over the mat. fPx: focal length in pixels at the clip's size (see focalPx).
    public static func calibrate(clip: URL, fPx: Double, every: Int = 15, card: CardGeometry = .v1,
                                 progress: ((Int, Int) -> Void)? = nil) throws -> Result {
        let s = try stops(clip: clip, every: every, card: card, progress: progress)
        guard s.stops.count >= 3 else { throw Failure.tooFewStops(s.stops.count) }
        var cal = MatCalibration.fit(stops: s.stops, width: s.width, height: s.height, card: card, fPx: fPx)
        cal.addCameraOverMat(stops: s.stops, card: card)
        cal.sourceClip = clip.lastPathComponent
        return Result(cal: cal, stops: s.stops, framesRead: s.frames)
    }

    /// Focal length in pixels from a horizontal field of view (degrees) at a picture width.
    public static func focalPx(width: Int, horizontalFOVDeg: Double) -> Double {
        Double(width) / 2 / tan(horizontalFOVDeg / 2 * .pi / 180)
    }

    /// The mat area (full-res pixels) the card stops covered, plus a margin: a starting mat area for the readout.
    public static func matArea(stops: [CardStop], width: Int, height: Int, marginPx: Double = 60) -> PixelRect? {
        let ps = stops.flatMap(\.pixels)
        guard let x0 = ps.map(\.x).min(), let x1 = ps.map(\.x).max(),
              let y0 = ps.map(\.y).min(), let y1 = ps.map(\.y).max() else { return nil }
        let a = max(0, Int(x0 - marginPx)), b = max(0, Int(y0 - marginPx))
        let c = min(width, Int(x1 + marginPx)), d = min(height, Int(y1 + marginPx))
        return PixelRect(x: a, y: b, width: c - a, height: d - b)
    }
}
