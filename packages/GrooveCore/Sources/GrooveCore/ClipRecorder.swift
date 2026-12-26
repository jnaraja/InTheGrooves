// Records frames to an HEVC .mov, plus a per-frame timestamp CSV and a JSON summary beside it.
// The CSV keeps the camera's own timestamps, so later analysis never has to trust the video container's timing.
import AVFoundation
import CoreMedia
import CryptoKit
import Foundation

/// The mat area in full-resolution pixels (origin top-left), drawn by hand in Groove Lab.
public struct PixelRect: Codable, Equatable {
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int
    public init(x: Int, y: Int, width: Int, height: Int) { self.x = x; self.y = y; self.width = width; self.height = height }
}

public struct ClipSummary: Codable {
    public var clipID: String
    public var startedAt: String
    public var deviceName: String
    public var deviceUniqueID: String
    public var width: Int
    public var height: Int
    public var nominalFPS: Double
    public var codec: String
    public var averageBitRate: Int
    public var framesReceived: Int
    public var framesWritten: Int
    /// Frames the encoder was not ready for. Should be 0; anything else means the clip has holes.
    public var framesSkippedByWriter: Int
    public var driverDrops: Int
    public var durationSeconds: Double
    public var meanFPS: Double
    public var missedFramesByCount: Int
    public var fileBytes: Int
    public var sha256: String
    /// Optional context, set by the app before recording.
    public var matRegion: PixelRect?
    public var matMeanLumaAtStart: Double?
    /// Why the camera dropped frames during the clip (added 2026-12-25; absent in older summaries).
    public var dropsLate: Int?
    public var dropsOutOfBuffers: Int?
    public var dropsOther: Int?
}

public final class ClipRecorder {
    public let clipID: String
    public let movieURL: URL
    public var csvURL: URL { movieURL.deletingPathExtension().appendingPathExtension("frames.csv") }
    public var jsonURL: URL { movieURL.deletingPathExtension().appendingPathExtension("json") }

    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let width: Int
    private let height: Int
    private let fps: Double
    private let bitRate: Int
    private let deviceName: String
    private let deviceUniqueID: String
    private let realTime: Bool
    private let startedAt = ISO8601DateFormatter().string(from: Date())
    /// Set before frames arrive; written into the summary.
    public var matRegion: PixelRect?
    public var matMeanLumaAtStart: Double?

    // Touched only from the thread that calls append (the camera's frame queue).
    private var firstPTS: Double?
    private var lastPTS = 0.0
    private var received = 0
    private var written = 0
    private var skipped = 0
    private var driverDrops = 0
    private var dropsLate = 0, dropsOutOfBuffers = 0, dropsOther = 0
    private var csv = "frame,written,pts_s,t_rel_s,arrival_s\n"

    /// - Parameters:
    ///   - bitRate: average bits per second. 40 Mbps at 1080p60 is about 50 MB per 10 s.
    ///   - realTime: true for a live camera (a frame the encoder cannot take is skipped and counted);
    ///     false for tests that feed frames faster than real time (waits for the encoder instead).
    public init(clipID: String, folder: URL, width: Int, height: Int, fps: Double,
                deviceName: String, deviceUniqueID: String,
                bitRate: Int = 40_000_000, realTime: Bool = true) throws {
        self.clipID = clipID
        self.width = width
        self.height = height
        self.fps = fps
        self.bitRate = bitRate
        self.deviceName = deviceName
        self.deviceUniqueID = deviceUniqueID
        self.realTime = realTime
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        movieURL = folder.appendingPathComponent("\(clipID).mov")
        if FileManager.default.fileExists(atPath: movieURL.path) {
            throw GrooveError.recordingFailed("\(movieURL.lastPathComponent) already exists")
        }
        do { writer = try AVAssetWriter(outputURL: movieURL, fileType: .mov) } catch {
            throw GrooveError.recordingFailed(error.localizedDescription)
        }
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: bitRate,
                AVVideoExpectedSourceFrameRateKey: Int(fps.rounded()),
                AVVideoMaxKeyFrameIntervalKey: max(1, Int((fps / 2).rounded())),  // a keyframe every 0.5 s eases frame seeking
                AVVideoAllowFrameReorderingKey: false,
            ],
        ]
        input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = realTime
        guard writer.canAdd(input) else { throw GrooveError.recordingFailed("encoder rejected the HEVC settings") }
        writer.add(input)
    }

    public func append(_ sampleBuffer: CMSampleBuffer, arrival: Double) {
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        if firstPTS == nil {
            guard writer.startWriting() else { skipped += 1; return }
            writer.startSession(atSourceTime: pts)
            firstPTS = pts.seconds
        }
        if !realTime {
            while !input.isReadyForMoreMediaData && writer.status == .writing { usleep(1000) }
        }
        var ok = false
        if writer.status == .writing && input.isReadyForMoreMediaData {
            ok = input.append(sampleBuffer)
        }
        if ok { written += 1 } else { skipped += 1 }
        lastPTS = pts.seconds
        csv += String(format: "%d,%d,%.6f,%.6f,%.6f\n", received, ok ? 1 : 0, pts.seconds, pts.seconds - (firstPTS ?? 0), arrival)
        received += 1
    }

    public enum DropReason { case late, outOfBuffers, other }
    public func noteDriverDrop(_ reason: DropReason = .other) {
        driverDrops += 1
        switch reason {
        case .late: dropsLate += 1
        case .outOfBuffers: dropsOutOfBuffers += 1
        case .other: dropsOther += 1
        }
    }

    /// Call after the recorder is detached from the camera. Writes the movie, CSV and JSON.
    public func finish() async throws -> ClipSummary {
        guard received > 0, writer.status == .writing else {
            writer.cancelWriting()
            throw GrooveError.recordingFailed(writer.error?.localizedDescription ?? "no frames arrived")
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else {
            throw GrooveError.recordingFailed(writer.error?.localizedDescription ?? "writer status \(writer.status.rawValue)")
        }
        let span = lastPTS - (firstPTS ?? lastPTS)
        let expected = Int((span * fps).rounded()) + 1
        let bytes = (try? FileManager.default.attributesOfItem(atPath: movieURL.path)[.size] as? Int) ?? 0
        let summary = ClipSummary(
            clipID: clipID, startedAt: startedAt, deviceName: deviceName, deviceUniqueID: deviceUniqueID,
            width: width, height: height, nominalFPS: fps, codec: "hevc", averageBitRate: bitRate,
            framesReceived: received, framesWritten: written, framesSkippedByWriter: skipped, driverDrops: driverDrops,
            durationSeconds: span, meanFPS: span > 0 ? Double(received - 1) / span : 0,
            missedFramesByCount: max(0, expected - received),
            fileBytes: bytes, sha256: try sha256Hex(of: movieURL),
            matRegion: matRegion, matMeanLumaAtStart: matMeanLumaAtStart,
            dropsLate: dropsLate, dropsOutOfBuffers: dropsOutOfBuffers, dropsOther: dropsOther)
        try csv.write(to: csvURL, atomically: true, encoding: .utf8)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(summary).write(to: jsonURL)
        return summary
    }
}

public func sha256Hex(of url: URL) throws -> String {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    var hasher = SHA256()
    while let chunk = try handle.read(upToCount: 4 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
    return hasher.finalize().map { String(format: "%02x", $0) }.joined()
}
