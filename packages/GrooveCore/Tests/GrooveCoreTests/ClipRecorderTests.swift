import AVFoundation
import CoreMedia
import XCTest
@testable import GrooveCore

final class ClipRecorderTests: XCTestCase {
    /// Makes a 420v frame with a bright square whose position depends on `i`, so frames differ.
    func makeFrame(_ i: Int, width: Int, height: Int, fps: Int) throws -> CMSampleBuffer {
        var pb: CVPixelBuffer?
        let attrs: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [:]]
        XCTAssertEqual(CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                                           attrs as CFDictionary, &pb), kCVReturnSuccess)
        let buffer = try XCTUnwrap(pb)
        CVPixelBufferLockBaseAddress(buffer, [])
        let luma = CVPixelBufferGetBaseAddressOfPlane(buffer, 0)!.assumingMemoryBound(to: UInt8.self)
        let lumaStride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        memset(luma, 60, lumaStride * height)
        let x0 = (i * 12) % (width - 80)
        for y in 400..<480 { memset(luma + y * lumaStride + x0, 235, 80) }
        let chroma = CVPixelBufferGetBaseAddressOfPlane(buffer, 1)!
        memset(chroma, 128, CVPixelBufferGetBytesPerRowOfPlane(buffer, 1) * height / 2)
        CVPixelBufferUnlockBaseAddress(buffer, [])

        var desc: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: buffer, formatDescriptionOut: &desc)
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: CMTimeScale(fps)),
                                        presentationTimeStamp: CMTime(value: CMTimeValue(1000 + i), timescale: CMTimeScale(fps)),
                                        decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: buffer, formatDescription: try XCTUnwrap(desc),
                                                 sampleTiming: &timing, sampleBufferOut: &sample)
        return try XCTUnwrap(sample)
    }

    func testRecordsHEVCWithEveryFrameAndSidecars() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("groovecore-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let frames = 120  // 2 s at 60 fps
        let recorder = try ClipRecorder(clipID: "test-clip", folder: folder, width: 1920, height: 1080, fps: 60,
                                        deviceName: "synthetic", deviceUniqueID: "synthetic", realTime: false)
        for i in 0..<frames { recorder.append(try makeFrame(i, width: 1920, height: 1080, fps: 60), arrival: Double(i) / 60) }
        let summary = try await recorder.finish()

        XCTAssertEqual(summary.framesReceived, frames)
        XCTAssertEqual(summary.framesWritten, frames)
        XCTAssertEqual(summary.framesSkippedByWriter, 0)
        XCTAssertEqual(summary.missedFramesByCount, 0)
        XCTAssertEqual(summary.meanFPS, 60, accuracy: 0.01)
        XCTAssertEqual(summary.sha256.count, 64)

        // Read the movie back: codec, size, and every frame decodable.
        let asset = AVURLAsset(url: recorder.movieURL)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let descs = try await track.load(.formatDescriptions)
        let desc = try XCTUnwrap(descs.first)
        XCTAssertEqual(CMFormatDescriptionGetMediaSubType(desc), kCMVideoCodecType_HEVC)
        let size = try await track.load(.naturalSize)
        XCTAssertEqual(Int(size.width), 1920)
        XCTAssertEqual(Int(size.height), 1080)
        let reader = try AVAssetReader(asset: asset)
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
        reader.add(out)
        XCTAssertTrue(reader.startReading())
        var decoded = 0
        var lastTime = -1.0
        while let sb = out.copyNextSampleBuffer() {
            let t = CMSampleBufferGetPresentationTimeStamp(sb).seconds
            XCTAssertGreaterThan(t, lastTime)
            lastTime = t
            decoded += 1
        }
        XCTAssertEqual(decoded, frames)

        // Sidecar CSV: header plus one line per frame, all written.
        let csvLines = try String(contentsOf: recorder.csvURL, encoding: .utf8).split(separator: "\n")
        XCTAssertEqual(csvLines.count, frames + 1)
        XCTAssertEqual(csvLines.first, "frame,written,pts_s,t_rel_s,arrival_s")
        XCTAssertTrue(csvLines.dropFirst().allSatisfy { $0.split(separator: ",")[1] == "1" })
        XCTAssertTrue(FileManager.default.fileExists(atPath: recorder.jsonURL.path))
    }

    func testRefusesToOverwriteAClip() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("groovecore-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: folder.appendingPathComponent("taken.mov").path, contents: Data())
        XCTAssertThrowsError(try ClipRecorder(clipID: "taken", folder: folder, width: 1920, height: 1080, fps: 60,
                                              deviceName: "x", deviceUniqueID: "x"))
    }
}

final class ClipManifestTests: XCTestCase {
    func testEscapesCommasAndQuotes() {
        XCTAssertEqual(ClipManifest.escape("plain"), "plain")
        XCTAssertEqual(ClipManifest.escape("a, b"), "\"a, b\"")
        XCTAssertEqual(ClipManifest.escape("say \"hi\""), "\"say \"\"hi\"\"\"")
        XCTAssertEqual(ClipManifest.escape("two\nlines"), "two lines")
    }

    func testAppendsUnderTheExpectedHeaderOnly() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("manifest-\(UUID().uuidString).csv")
        defer { try? FileManager.default.removeItem(at: url) }
        try (ClipManifest.header + "\n").write(to: url, atomically: true, encoding: .utf8)
        let row = ManifestRow(clipID: "c1", date: "2026-12-19", camera: "OBSBOT Meet 2", resolution: "1920x1080", fps: "60",
                              mounting: "overhead", lighting: "room", ball: "white", scene: "ball at rest", set: "dev",
                              sha256: "abc", notes: "first, test")
        try ClipManifest.append(row, to: url)
        let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
        XCTAssertEqual(lines.count, 2)
        XCTAssertEqual(String(lines[1]), "c1,2026-12-19,OBSBOT Meet 2,1920x1080,60,overhead,room,white,ball at rest,dev,abc,\"first, test\"")

        try "other,columns\n".write(to: url, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try ClipManifest.append(row, to: url))
    }
}

final class LightCheckTests: XCTestCase {
    func testMeanLumaInsideRegion() throws {
        var pb: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(nil, 640, 360, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, nil, &pb), kCVReturnSuccess)
        let buffer = try XCTUnwrap(pb)
        CVPixelBufferLockBaseAddress(buffer, [])
        let y = CVPixelBufferGetBaseAddressOfPlane(buffer, 0)!.assumingMemoryBound(to: UInt8.self)
        let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        for row in 0..<360 { memset(y + row * stride, row < 180 ? 200 : 10, 640) }  // bright top half, dark bottom
        CVPixelBufferUnlockBaseAddress(buffer, [])
        // 420v is video range: raw 200 -> (200-16)*255/219 = 214.2; raw 10 is below black -> 0.
        XCTAssertEqual(meanLuma(of: buffer, in: CGRect(x: 0, y: 0, width: 1, height: 0.5)), 214.2, accuracy: 0.1)
        XCTAssertEqual(meanLuma(of: buffer, in: CGRect(x: 0, y: 0.5, width: 1, height: 0.5)), 0, accuracy: 0.01)
        XCTAssertTrue(LightCheck.isTooDark(10))
        XCTAssertFalse(LightCheck.isTooDark(73))
    }
}
