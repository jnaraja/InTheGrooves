// frametiming-check: steady frame times in Swift (GrooveCore FrameTiming), for checking against lab/frametiming.py.
//   swift run -c release frametiming-check <clip.frames.csv> [--trail 60 --history 20 --every 30]
// Prints "frame steady_time" for every written frame (full clip). With --trail N: for every Nth frame (--every),
// the time fitted from only the frames up to N frames later and --history seconds before (the live situation),
// printed as "frame time_live".
import Foundation
import GrooveCore

let args = CommandLine.arguments
func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    return args[i + 1]
}
guard args.count >= 2, let text = try? String(contentsOfFile: args[1], encoding: .utf8) else {
    print("usage: frametiming-check <clip.frames.csv> [--trail N]"); exit(2)
}
var lines = text.split(whereSeparator: \.isNewline).map(String.init)
let header = lines.removeFirst().split(separator: ",").map(String.init)
let iw = header.firstIndex(of: "written"), ip = header.firstIndex(of: "pts_s")!
var pts: [Double] = []
for l in lines {
    let f = l.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
    if let iw, f[iw] != "1" { continue }
    pts.append(Double(f[ip])!)
}
if let trail = option("--trail").flatMap(Int.init) {
    let every = option("--every").flatMap(Int.init) ?? 30
    let history = option("--history").flatMap(Double.init) ?? 20
    let clock = SteadyClock(historyS: history)
    var next = 0
    for (k, t) in pts.enumerated() {
        clock.add(frame: k, pts: t)
        let target = k - trail
        if target >= 0 && target >= next {
            if let v = clock.times(for: [target])[target] { print(String(format: "%d %.7f", target, v)) }
            next = target + every
        }
    }
} else {
    let t0 = Date()
    let r = FrameTiming.steadyTimes(pts)
    FileHandle.standardError.write(Data(String(format: "%d frames, period %.4f ms, %.2f s\n", pts.count, r.period * 1000, Date().timeIntervalSince(t0)).utf8))
    for (k, v) in r.times.enumerated() { print(String(format: "%d %.7f", k, v)) }
}
