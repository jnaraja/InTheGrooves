// matcal-swift: the mat calibration in Swift (GrooveCore MatCalibration), for checking against lab/matcal.py.
//   swift run -c release matcal-swift --clip <card clip.mov> --out <matcal.json>
//       card tags (Swift AprilTag) every 15 frames -> still stops -> fit -> camera over the mat [--f-px F]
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
    do {
        let r = try ClipCalibration.stops(clip: URL(fileURLWithPath: clip))
        stops = r.stops; width = r.width; height = r.height
    } catch { fail("\(error)") }
} else {
    fail("give --clip or --stops")
}
print("\(stops.count) still card stops, card centre x = \(stops.map { Int($0.pixels.reduce(P2(0, 0), +).x / Double($0.pixels.count)) })")
let t0 = Date()
// --f-px: focal length in pixels (default: the OBSBOT guess scaled to the width, as lab/matcal.py)
let fPx = option("--f-px").flatMap(Double.init) ?? MatCalibration.defaultFocalPx * Double(width) / 1920
print(String(format: "assumed focal length %.0f px", fPx))
var cal = MatCalibration.fit(stops: stops, width: width, height: height, card: card, fPx: fPx)
cal.addCameraOverMat(stops: stops, card: card)
cal.sourceClip = option("--clip").map { URL(fileURLWithPath: $0).lastPathComponent }
print(String(format: "k1 %+.4f, k2 %+.4f; card corners fit to rms %.3f mm, max %.3f mm (%.2f s)", cal.k1, cal.k2,
             cal.rmsMm, cal.maxMm, Date().timeIntervalSince(t0)))
print(String(format: "camera %.0f mm above the mat, straight above pixel (%.0f, %.0f)", cal.cameraHeightMm ?? 0,
             cal.belowCameraPx?[0] ?? 0, cal.belowCameraPx?[1] ?? 0))
try! cal.write(URL(fileURLWithPath: out))
print("wrote \(out)")
