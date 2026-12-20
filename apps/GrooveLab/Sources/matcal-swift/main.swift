// matcal-swift: the mat calibration in Swift (GrooveCore MatCalibration), for checking against lab/matcal.py.
//   swift run -c release matcal-swift --clip <card clip.mov> --out <matcal.json>
//       card tags (Swift AprilTag) every 15 frames -> still stops -> fit -> camera over the mat
//   swift run -c release matcal-swift --stops <stops.json> --out <matcal.json>
//       same fit on stops exported from Python ({"size": [w, h], "stops": [{"frame", "ids", "px"}]})
import AVFoundation
import Foundation
import GrooveCore

let args = CommandLine.arguments
func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    return args[i + 1]
}
func fail(_ m: String) -> Never { FileHandle.standardError.write(Data("error: \(m)\n".utf8)); exit(2) }
guard let out = option("--out") else { fail("--out required") }

var stops: [CardStop] = []
var width = 0, height = 0
let card = CardGeometry.v1
if let path = option("--stops") {
    struct S: Decodable { let frame: Int; let ids: [Int]; let px: [[Double]] }
    struct F: Decodable { let size: [Int]; let stops: [S] }
    let f = try! JSONDecoder().decode(F.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
    width = f.size[0]; height = f.size[1]
    stops = f.stops.map { CardStop(frame: $0.frame, ids: $0.ids, pixels: $0.px.map { P2($0[0], $0[1]) }) }
} else if let clip = option("--clip") {
    let every = 15
    let asset = AVURLAsset(url: URL(fileURLWithPath: clip))
    let track = asset.tracks(withMediaType: .video).first ?? { fail("no video track") }()
    let reader = try! AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
    reader.add(output)
    guard reader.startReading() else { fail("cannot read \(clip)") }
    let det = TagDetector()
    var samples: [(frame: Int, tags: [Int: [P2]])] = []
    var i = 0
    while let sb = output.copyNextSampleBuffer() {
        defer { i += 1 }
        guard i % every == 0, let pb = CMSampleBufferGetImageBuffer(sb), let gray = GrayImage(luma: pb) else { continue }
        width = gray.width; height = gray.height
        var tags: [Int: [P2]] = [:]
        for t in det.detect(gray) where card.corners[t.id] != nil { tags[t.id] = t.corners.map { P2($0.x, $0.y) } }
        if tags.count == 4 { samples.append((i, tags)) }
    }
    stops = CardStop.fromSamples(samples, every: every)
} else {
    fail("give --clip or --stops")
}
print("\(stops.count) still card stops, card centre x = \(stops.map { Int($0.pixels.reduce(P2(0, 0), +).x / Double($0.pixels.count)) })")
let t0 = Date()
var cal = MatCalibration.fit(stops: stops, width: width, height: height, card: card)
cal.addCameraOverMat(stops: stops, card: card)
cal.sourceClip = option("--clip").map { URL(fileURLWithPath: $0).lastPathComponent }
print(String(format: "k1 %+.4f, k2 %+.4f; card corners fit to rms %.3f mm, max %.3f mm (%.2f s)", cal.k1, cal.k2,
             cal.rmsMm, cal.maxMm, Date().timeIntervalSince(t0)))
print(String(format: "camera %.0f mm above the mat, straight above pixel (%.0f, %.0f)", cal.cameraHeightMm ?? 0,
             cal.belowCameraPx?[0] ?? 0, cal.belowCameraPx?[1] ?? 0))
try! cal.write(URL(fileURLWithPath: out))
print("wrote \(out)")
