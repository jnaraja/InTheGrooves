// putt-check: Swift putt timing on a recorded overhead clip (GrooveCore PuttTracker), for checking against Python.
//   swift run -c release putt-check <clip.mov> --cal <matcal.json> [--local] [--dump <file>] [--subpixel none|vpeak] [--gates [--toward right|left|any]]
// Reads <clip>.json (mat area) and <clip>.frames.csv (capture stamps). Finds the foot lines in a median of 40
// frames, then the ball in every frame: the full search, or with --local a small window that follows the ball
// (the live mode). Prints each putt's 8' and 6' crossings, 8'->6' time and speed at 8'.
import AVFoundation
import Foundation
import GrooveCore

let args = CommandLine.arguments
func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    return args[i + 1]
}
func fail(_ m: String) -> Never { FileHandle.standardError.write(Data("error: \(m)\n".utf8)); exit(2) }
guard args.count >= 2, let calPath = option("--cal") else { fail("usage: putt-check <clip.mov> --cal <matcal.json> [--local]") }
let clip = args[1]
let base = (clip as NSString).deletingPathExtension
let cal = try! MatCalibration.load(URL(fileURLWithPath: calPath))

struct ClipMeta: Decodable { struct R: Decodable { let x: Int; let y: Int; let width: Int; let height: Int }; let matRegion: R }
let meta = try! JSONDecoder().decode(ClipMeta.self, from: Data(contentsOf: URL(fileURLWithPath: base + ".json")))
let roi = PixelRect(x: meta.matRegion.x, y: meta.matRegion.y, width: meta.matRegion.width, height: meta.matRegion.height)

var lines = try! String(contentsOfFile: base + ".frames.csv", encoding: .utf8).split(whereSeparator: \.isNewline).map(String.init)
let header = lines.removeFirst().split(separator: ",").map(String.init)
let iw = header.firstIndex(of: "written")!, ip = header.firstIndex(of: "pts_s")!
let pts = lines.compactMap { l -> Double? in
    let f = l.split(separator: ",", omittingEmptySubsequences: false)
    return f[iw] == "1" ? Double(f[ip]) : nil
}

func frames(_ body: (Int, GrayImage) -> Void) {
    let asset = AVURLAsset(url: URL(fileURLWithPath: clip))
    let track = asset.tracks(withMediaType: .video).first ?? { fail("no video track") }()
    let reader = try! AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
    reader.add(output)
    guard reader.startReading() else { fail("cannot read \(clip)") }
    var i = 0
    while let sb = output.copyNextSampleBuffer() {
        if let pb = CMSampleBufferGetImageBuffer(sb), let g = GrayImage(luma: pb) { body(i, g) }
        i += 1
    }
}

// pass 1: clean mat from 40 frames spread over the clip (as matmarks.clean_mat)
let n = pts.count
let pick = Set((0..<40).map { Int(Double($0) * Double(n - 1) / 39) })
var picked: [GrayImage] = []
frames { i, g in if pick.contains(i) { picked.append(g) } }
let marks = FootLineFinder.find(FootLineFinder.cleanMat(picked), roi: roi)
let foot = FootLineFinder.footLines(marks, cal: cal)
print("foot lines: " + foot.map { String(format: "%d' x %.1f (top %.1f,%.1f bottom %.1f,%.1f)", $0.feet, $0.mark.xMid,
                                          $0.mark.top.x, $0.mark.top.y, $0.mark.bottom.x, $0.mark.bottom.y) }.joined(separator: "; "))
guard foot.count >= 2 else { fail("fewer than two foot lines found") }

// pass 2: the ball in every frame
let tracker = PuttTracker(cal: cal, lines: foot)
// --gates: also the no-paint timing (GateTracker, Milestone 7); --toward right|left|any (default right)
let gatesMode = args.contains("--gates")
let toward = option("--toward") ?? "right"
let gateTracker = GateTracker(cal: cal, forward: toward == "any" ? nil : GateTracker.toward(cal, right: toward == "right"))
var params = BallFinderParams()
params.subpixel = option("--subpixel") ?? "none"
var follower = BallFollower(roi: roi)
follower.params = params
let local = args.contains("--local")
var dump = ""
var ms = 0.0, count = 0
let t0 = Date()
frames { i, g in
    guard i < n else { return }
    let s = Date()
    let b = local ? follower.find(in: g) : BallFinder.find(in: g, params: params, roi: roi).first
    ms += Date().timeIntervalSince(s) * 1000; count += 1
    if let b { dump += String(format: "%d,%.1f,%.1f\n", i, b.x, b.y) }
    tracker.add(frame: i, pts: pts[i], ball: b.map { P2($0.x, $0.y) })
    if gatesMode { gateTracker.add(frame: i, pts: pts[i], ball: b.map { P2($0.x, $0.y) }) }
}
tracker.finish(lastFrame: n - 1)
if gatesMode { gateTracker.finish(lastFrame: n - 1) }
let t0clip = pts[0]
for (k, r) in tracker.results.enumerated() {
    let c8 = r.crossings[8].map { String(format: "%.4f", $0 - t0clip) } ?? "-"
    let c6 = r.crossings[6].map { String(format: "%.4f", $0 - t0clip) } ?? "-"
    let dt = r.time8to6.map { String(format: "%.4f", $0) } ?? "-"
    let v = r.speedAt8.map { String(format: "%.3f", $0) } ?? "-"
    print("putt \(k + 1): frames \(r.firstFrame)-\(r.lastFrame)  8' at \(c8) s  6' at \(c6) s  8'->6' \(dt) s  speed at 8' \(v) m/s")
}
for (k, r) in gateTracker.results.enumerated() {
    let dt = r.timeBetween.map { String(format: "%.4f", $0) } ?? "-"
    let v = r.speedAtFirst.map { String(format: "%.3f", $0) } ?? "-"
    let c1 = r.crossings[r.gatesMm[0]].map { String(format: "%.4f", $0 - t0clip) } ?? "-"
    print(String(format: "gate putt %d: frames %d-%d  rolled %.0f mm  1' at %@ s  1'->3' %@ s  speed at 1' %@ m/s  start %.2f,%.2f mm",
                 k + 1, r.firstFrame, r.lastFrame, r.travelMm, c1, dt, v, r.startMm.x, r.startMm.y))
}
print(String(format: "%d frames, ball search %.1f ms per frame (%@), %.0f s total", count, ms / Double(max(count, 1)),
             local ? "following window" : "full search", Date().timeIntervalSince(t0)))
if let d = option("--dump") { try! dump.write(toFile: d, atomically: true, encoding: .utf8) }
