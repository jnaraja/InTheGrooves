// tag-check: run the Swift AprilTag detector and print each tag's corners (OpenCV aruco order and pixel convention).
//   swift run -c release tag-check <file.gray> <width> <height> [--raw]
//   swift run -c release tag-check --clip <clip.mov> [--every 15] [--raw]
// --raw prints AprilTag's own corner order and pixel convention (no conversion), for checking the conversion.
// Clip mode prints one line per tag: frame id x0,y0 x1,y1 x2,y2 x3,y3 (every Nth frame, the luma plane).
import AVFoundation
import Foundation
import GrooveCore

let args = CommandLine.arguments
func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    return args[i + 1]
}
func fail(_ m: String) -> Never { FileHandle.standardError.write(Data("error: \(m)\n".utf8)); exit(2) }
if args.contains("--raw") { TagDetector.cornerMap = [0, 1, 2, 3]; TagDetector.pixelOffset = 0 }
let det = TagDetector()

func line(_ t: TagDetection) -> String {
    t.corners.map { String(format: "%.3f,%.3f", $0.x, $0.y) }.joined(separator: " ")
}

if let clip = option("--clip") {
    let every = Int(option("--every") ?? "15") ?? 15
    let asset = AVURLAsset(url: URL(fileURLWithPath: clip))
    let track = asset.tracks(withMediaType: .video).first ?? { fail("no video track") }()
    let reader = try! AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
    reader.add(output)
    guard reader.startReading() else { fail("cannot read \(clip)") }
    var i = 0, ms = 0.0, n = 0
    while let sb = output.copyNextSampleBuffer() {
        defer { i += 1 }
        guard i % every == 0, let pb = CMSampleBufferGetImageBuffer(sb), let gray = GrayImage(luma: pb) else { continue }
        let t0 = Date()
        let tags = det.detect(gray)
        ms += Date().timeIntervalSince(t0) * 1000; n += 1
        for t in tags { print("\(i) \(t.id) \(line(t))") }
    }
    FileHandle.standardError.write(Data(String(format: "%d frames read, %d analysed, %.1f ms each\n", i, n, ms / Double(max(n, 1))).utf8))
    exit(0)
}

guard args.count >= 4, let w = Int(args[1] == "--raw" ? args[2] : args[2]), let h = Int(args[3]) else {
    fail("usage: tag-check <file.gray> <width> <height> [--raw] | --clip <clip.mov> [--every N]")
}
let data = try Data(contentsOf: URL(fileURLWithPath: args[1]))
guard data.count == w * h else { fail("size mismatch: \(data.count) bytes for \(w)x\(h)") }
let img = GrayImage(width: w, height: h, pixels: [UInt8](data))
let t0 = Date()
let tags = det.detect(img)
let ms = Date().timeIntervalSince(t0) * 1000
for t in tags { print("\(t.id) \(line(t)) hamming \(t.hamming) margin \(String(format: "%.1f", t.decisionMargin))") }
print(String(format: "%d tags in %.1f ms", tags.count, ms))
