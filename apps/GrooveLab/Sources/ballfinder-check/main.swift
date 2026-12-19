// ballfinder-check <clip.mov> --reference <python detections.csv> --segments <python segments.json> [--roi x,y,w,h]
// Runs GrooveCore's BallFinder on every frame of a recorded clip and compares it with the Python v1 output.
// Exit code 0 only when every pass criterion holds.
import AVFoundation
import Foundation
import GrooveCore

let args = Array(CommandLine.arguments.dropFirst())
func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    return args[i + 1]
}
func fail(_ m: String) -> Never { FileHandle.standardError.write(Data("error: \(m)\n".utf8)); exit(2) }
guard let clip = args.first, let refPath = option("--reference"), let segPath = option("--segments") else {
    fail("usage: ballfinder-check <clip.mov> --reference <detections.csv> --segments <segments.json> [--roi x,y,w,h]")
}
let base = String(clip.dropLast(4))

// Frame times from the camera timestamps (same as the Python runner).
let csvLines = (try? String(contentsOfFile: base + ".frames.csv", encoding: .utf8))?.split(whereSeparator: \.isNewline).dropFirst() ?? []
let times = csvLines.compactMap { line -> Double? in
    let f = line.split(separator: ",")
    return f.count >= 4 && f[1] == "1" ? Double(f[3]) : nil
}

// Mat area: --roi, else the clip's .json.
var roi: PixelRect?
if let r = option("--roi") {
    let v = r.split(separator: ",").compactMap { Int($0) }
    guard v.count == 4 else { fail("--roi needs x,y,w,h") }
    roi = PixelRect(x: v[0], y: v[1], width: v[2], height: v[3])
} else if let data = try? Data(contentsOf: URL(fileURLWithPath: base + ".json")),
          let summary = try? JSONDecoder().decode(ClipSummary.self, from: data) {
    roi = summary.matRegion
}
print("mat area:", roi.map { "\($0.x),\($0.y),\($0.width),\($0.height)" } ?? "none")

// Python reference: frame -> (x, y, diameter) or nil.
// Python's csv module ends lines with \r\n, which Swift treats as one character: split on any newline.
let refRows = (try? String(contentsOfFile: refPath, encoding: .utf8))?.split(whereSeparator: \.isNewline).dropFirst() ?? []
var reference: [Int: (Double, Double, Double)?] = [:]
for line in refRows where !line.isEmpty {
    let f = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
    guard let frame = Int(f[0]) else { continue }
    if let x = Double(f[3]), let y = Double(f[4]), let d = Double(f[5]) { reference[frame] = (x, y, d) } else { reference[frame] = .some(nil) }
}

guard !reference.isEmpty else { fail("no rows read from \(refPath)") }

// Decode every frame as 420v and run the finder.
let asset = AVURLAsset(url: URL(fileURLWithPath: clip))
let track = asset.tracks(withMediaType: .video).first ?? { fail("no video track") }()
let reader = try! AVAssetReader(asset: asset)
let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
reader.add(output)
guard reader.startReading() else { fail("cannot read \(clip)") }

var best: [BallCandidate?] = []
var bothFound = 0, bothNone = 0, onlySwift = 0, onlyPython = 0
var posErrs: [Double] = [], diaErrs: [Double] = []
let started = Date()
var i = 0
while let sb = output.copyNextSampleBuffer() {
    guard let pb = CMSampleBufferGetImageBuffer(sb), let gray = GrayImage(luma: pb) else { continue }
    let d = BallFinder.find(in: gray, roi: roi).first
    best.append(d)
    if let ref = reference[i] {
        switch (d, ref) {
        case let (s?, p?):
            bothFound += 1
            posErrs.append(((s.x - p.0) * (s.x - p.0) + (s.y - p.1) * (s.y - p.1)).squareRoot())
            diaErrs.append(abs(s.diameter - p.2))
        case (nil, nil): bothNone += 1
        case (_?, nil): onlySwift += 1
        case (nil, _?): onlyPython += 1
        }
    }
    i += 1
}
let elapsed = Date().timeIntervalSince(started)
guard times.count == best.count else { fail("decoded \(best.count) frames but frames.csv lists \(times.count)") }

let compared = bothFound + bothNone + onlySwift + onlyPython
// Positions come from the half-size image, so they move in steps of 2 full-res px (2.83 px diagonally).
for limit in [0.0, 2.0, 2.83, 4.0, 5.66, 10.0] {
    print(String(format: "  within %5.2f px: %4d of %d", limit, posErrs.filter { $0 <= limit + 1e-6 }.count, posErrs.count))
}
if args.contains("--list-big") {
    for (n, e) in posErrs.enumerated() where e > 10 { print("  big difference #\(n): \(String(format: "%.1f", e)) px") }
}
let sortedPos = posErrs.sorted()
func pct(_ v: [Double], _ q: Double) -> Double { v.isEmpty ? 0 : v[min(v.count - 1, Int(Double(v.count - 1) * q))] }
print(String(format: "Frames: %d decoded in %.1f s (%.1f ms/frame)", best.count, elapsed, elapsed * 1000 / Double(max(best.count, 1))))
print("Per frame vs Python: both found \(bothFound), both none \(bothNone), only Swift \(onlySwift), only Python \(onlyPython)")
print(String(format: "Position difference when both found: median %.2f px, p95 %.2f px, max %.2f px",
             pct(sortedPos, 0.5), pct(sortedPos, 0.95), sortedPos.last ?? 0))
print(String(format: "Diameter difference: median %.2f px, max %.2f px", pct(diaErrs.sorted(), 0.5), diaErrs.max() ?? 0))

// Rest segments vs the Python segments.
struct PySeg: Decodable { let start_s: Double; let end_s: Double; let x: Double; let y: Double; let diameter: Double; let frames: Int }
struct PyFile: Decodable { let segments: [PySeg] }
let py = (try? JSONDecoder().decode(PyFile.self, from: Data(contentsOf: URL(fileURLWithPath: segPath))))?.segments ?? []
let segs = RestFinder.segments(times: times, best: best)
print("Rest segments: Swift \(segs.count), Python \(py.count)")
for (n, s) in segs.enumerated() {
    var line = String(format: "  Swift %d: %6.2f-%6.2f s at (%7.1f, %6.1f) d %5.1f", n + 1, s.startS, s.endS, s.x, s.y, s.diameter)
    if n < py.count {
        let p = py[n]
        let dp = ((s.x - p.x) * (s.x - p.x) + (s.y - p.y) * (s.y - p.y)).squareRoot()
        let dt = max(abs(s.startS - p.start_s), abs(s.endS - p.end_s))
        line += String(format: "   vs Python: position %.1f px, times %.2f s", dp, dt)
    }
    print(line)
}

if let out = option("--write-segments") {
    let rows = segs.map { ["start_s": $0.startS, "end_s": $0.endS, "x": $0.x, "y": $0.y, "diameter": $0.diameter, "frames": Double($0.frames)] }
    let data = try! JSONSerialization.data(withJSONObject: ["segments": rows], options: [.prettyPrinted, .sortedKeys])
    try! data.write(to: URL(fileURLWithPath: out))
    print("Swift segments written to \(out)")
}

// Pass criteria. REVISED 2026-12-19 with Jonathan's approval, after the first run: the original rules
// (98% of frames within 2 px; segments within 2 px and 0.1 s) ignored that positions come from the half-size
// image and move in 2 px steps (2.83 px diagonally). Revised rules:
//   - found / not-found agrees on at least 98% of frames,
//   - at least 97% of positions (when both found) within one grid step, 2.83 px,
//   - same number of rest segments, each within 3 px and 0.15 s of Python's.
// Separately, the Swift segments must score the same as Python against lab/expected/<clip>.json (score_ballfinder.py).
let presenceAgree = Double(bothFound + bothNone) / Double(max(compared, 1))
let withinStep = Double(posErrs.filter { $0 <= 2.83 }.count) / Double(max(posErrs.count, 1))
var segmentsOK = segs.count == py.count
for (n, s) in segs.enumerated() where n < py.count {
    let p = py[n]
    let dp = ((s.x - p.x) * (s.x - p.x) + (s.y - p.y) * (s.y - p.y)).squareRoot()
    let dt = max(abs(s.startS - p.start_s), abs(s.endS - p.end_s))
    if dp > 3 || dt > 0.15 { segmentsOK = false }
}
print(String(format: "Rules: found/none agree %.1f%% (need 98), within one step %.1f%% (need 97), segments %@",
             presenceAgree * 100, withinStep * 100, segmentsOK ? "match" : "DIFFER"))
let pass = presenceAgree >= 0.98 && withinStep >= 0.97 && segmentsOK
print(pass ? "PASS" : "FAIL")
exit(pass ? 0 : 1)
