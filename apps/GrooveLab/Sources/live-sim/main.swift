// live-sim: feeds a recorded overhead clip through LivePuttTimer (the Groove Lab putt readout) as if it came from
// the camera, to check the live path before using the camera.
//   swift run -c release live-sim <clip.mov> --cal <matcal.json> [--realtime] [--gates [--toward right|left]] [--stride N] [--skip N]
// --realtime offers frames at their recorded pace (60 fps), so skipped frames show whether it keeps up on this
// Mac; without it, frames are offered as fast as the timer takes them (no skips: same answers as putt-check
// --local --subpixel vpeak, apart from the foot lines being found from the first ~4 s instead of the whole clip).
// Times are the movie's stamps, so compare 8'->6' times, not crossing times.
import AVFoundation
import Foundation
import GrooveCore
import simd

let args = CommandLine.arguments
func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    return args[i + 1]
}
func fail(_ m: String) -> Never { FileHandle.standardError.write(Data("error: \(m)\n".utf8)); exit(2) }
guard args.count >= 2, let calPath = option("--cal") else { fail("usage: live-sim <clip.mov> --cal <matcal.json> [--realtime]") }
let clip = args[1]
let realtime = args.contains("--realtime")
let cal = try! MatCalibration.load(URL(fileURLWithPath: calPath))
struct ClipMeta: Decodable { struct R: Decodable { let x: Int; let y: Int; let width: Int; let height: Int }; let matRegion: R }
let meta = try! JSONDecoder().decode(ClipMeta.self, from: Data(contentsOf: URL(fileURLWithPath: (clip as NSString).deletingPathExtension + ".json")))
let roi = PixelRect(x: meta.matRegion.x, y: meta.matRegion.y, width: meta.matRegion.width, height: meta.matRegion.height)

let asset = AVURLAsset(url: URL(fileURLWithPath: clip))
let track = asset.tracks(withMediaType: .video).first ?? { fail("no video track") }()
let size = track.naturalSize
let reader = try! AVAssetReader(asset: asset)
let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
reader.add(output)
guard reader.startReading() else { fail("cannot read \(clip)") }

let timer = LivePuttTimer()
timer.frameStride = Int(option("--stride") ?? "1") ?? 1  // 4 for a 240 fps clip: the phone's 60 fps processing
var last = LivePuttState()
let stateLock = NSLock()
timer.onState = { s in stateLock.lock(); last = s; stateLock.unlock() }
var putts: [PuttResult] = []
timer.onPutt = { r in stateLock.lock(); putts.append(r); stateLock.unlock() }
var gatePutts: [GateResult] = []
timer.onGatePutt = { r in stateLock.lock(); gatePutts.append(r); stateLock.unlock() }
var earlySpeeds: [Double] = [], earlyCross: [Double] = []
timer.onLastGateSpeed = { v, tc in stateLock.lock(); earlySpeeds.append(v); earlyCross.append(tc); stateLock.unlock() }
// --live-ball: the phone app's live green follower (LiveBall.swift, linked from the app) on every searched frame.
var ballSamples: [(Double, P2?)] = []
if args.contains("--live-ball") { timer.onBall = { t, p in stateLock.lock(); ballSamples.append((t, p)); stateLock.unlock() } }
timer.configure(cal: cal, roi: roi, frameWidth: Int(size.width), frameHeight: Int(size.height))
if args.contains("--gates") {
    timer.startGates(towardRight: (option("--toward") ?? "right") == "right")
} else {
    timer.findLines()
}

func current() -> LivePuttState { stateLock.lock(); defer { stateLock.unlock() }; return last }

var pts0: Double?
let host0 = hostSeconds()
var n = 0
var printedLines = false
// --skip N: drop the clip's first N frames, so --stride picks a different 1-in-N phase (the phone's readout counts
// from its own start, not the recording's, so its phase is unknown: try 0..stride-1).
var toSkip = Int(option("--skip") ?? "0") ?? 0
while let sb = output.copyNextSampleBuffer() {
    if toSkip > 0 { toSkip -= 1; continue }
    let pts = CMSampleBufferGetPresentationTimeStamp(sb).seconds
    if pts0 == nil { pts0 = pts }
    if realtime {
        let wait = (pts - pts0!) - (hostSeconds() - host0)
        if wait > 0 { Thread.sleep(forTimeInterval: wait) }
    } else {
        // as fast as the timer goes: wait until it has caught up
        while timer.backlogNow > 2 { Thread.sleep(forTimeInterval: 0.001) }
    }
    timer.offer(sb)
    n += 1
    let s = current()
    if !printedLines, s.phase == .ready || { if case .failed = s.phase { return true }; return false }() {
        print("clip frame \(n): phase \(s.phase); foot lines: " + s.lines.map { String(format: "%d' x %.1f", $0.feet, $0.mark.xMid) }.joined(separator: "; "))
        printedLines = true
    }
}
while timer.backlogNow > 0 { Thread.sleep(forTimeInterval: 0.01) }
Thread.sleep(forTimeInterval: 0.2)
let s = current()
print("\(n) frames offered; timer saw \(s.stats.frames), skipped (behind) \(s.stats.skipped), not searched (no ball) \(s.stats.idle); search avg \(String(format: "%.1f", s.stats.searchMeanMs)) ms (last 2 s)")
stateLock.lock()
for (k, r) in putts.enumerated() {
    print(String(format: "putt %d: frames %d-%d  8'->6' %@ s  speed at 8' %@ m/s", k + 1, r.firstFrame, r.lastFrame,
                 r.time8to6.map { String(format: "%.4f", $0) } ?? "-", r.speedAt8.map { String(format: "%.3f", $0) } ?? "-"))
}
print("early 3' speeds (m/s): " + earlySpeeds.map { String(format: "%.4f", $0) }.joined(separator: " "))
for (k, r) in gatePutts.enumerated() {
    if let v2 = r.speedAtSecond, let tc = r.crossings[r.gatesMm.last ?? 0] {
        let j = earlyCross.indices.min(by: { abs(earlyCross[$0] - tc) < abs(earlyCross[$1] - tc) })
        let ok = j.map { abs(earlyCross[$0] - tc) < 0.02 && abs(earlySpeeds[$0] / v2 - 1) < 0.02 } ?? false
        print(String(format: "gate putt %d: 3' crossing early vs result %@ s -> score uses %@", k + 1,
                     j.map { String(format: "%+.5f", earlyCross[$0] - tc) } ?? "none", ok ? "the early roll" : "a new roll"))
    }
    print(String(format: "gate putt %d: frames %d-%d  rolled %.0f mm  cross 1' %@  1'->3' %@ s  speed at 1' %@ m/s", k + 1, r.firstFrame,
                 r.lastFrame, r.travelMm, r.crossings[304.8].map { String(format: "%.4f", $0) } ?? "-", r.timeBetween.map { String(format: "%.4f", $0) } ?? "-",
                 r.speedAtFirst.map { String(format: "%.3f", $0) } ?? "-") + "  speed at 3' " + (r.speedAtSecond.map { String(format: "%.3f", $0) } ?? "-") + " m/s" + (r.speedAtSecond.map { v in earlySpeeds.min(by: { abs($0 - v) < abs($1 - v) }).map { String(format: "  early %.4f (%+.3f%%)", $0, ($0 / v - 1) * 100) } ?? "" } ?? ""))
}
stateLock.unlock()

if args.contains("--live-ball") { MainActor.assumeIsolated {  // top-level code runs on the main thread
    let live = LiveBall()
    live.configure(cal: cal, towardRight: (option("--toward") ?? "right") == "right")
    stateLock.lock(); let samples = ballSamples; stateLock.unlock()
    var lastRoll = 0, lastEnd = 0, startT = 0.0, last3 = 0
    for (t, p) in samples {
        live.add(pts: t, pixel: p)
        if live.at3ftID != last3 {
            last3 = live.at3ftID
            print(String(format: "live roll %d: passed 3 ft at %.3f s, live speed %.4f m/s (the old preview's speed)",
                         live.rollID, t, live.speedAt3FtS * 0.3048))
        }
        if live.rollID != lastRoll { lastRoll = live.rollID; startT = t }
        if live.endID != lastEnd {
            lastEnd = live.endID
            print(String(format: "live roll %d: start %.3f s, end %.3f s, rolled %.2f ft, last speed %.2f ft/s (%.3f m/s)",
                         lastRoll, startT, t, live.endFt, live.endSpeedFtS, live.endSpeedFtS * 0.3048))
        }
    }
    if live.rolling { print(String(format: "live roll %d: still rolling at the end, %.2f ft", lastRoll, live.ft)) }

    // Ready ping (2026-12-27, GrooveCore RestWatcher): when it would ping, and whether each timed putt had a ping at
    // the spot it started from (within 10 mm of GateResult.startMm) before it started.
    var watcher = RestWatcher()
    var pings: [(t: Double, p: P2)] = []
    for (t, px) in samples {
        let mm = px.flatMap { cal.ballOnMatMm($0) }
        if watcher.add(t: t, p: mm), let r = watcher.restMm { pings.append((t, r)) }
    }
    print("ready pings: \(pings.count) at " + pings.map { String(format: "%.2f", $0.t) }.joined(separator: " ") + " s")
    var withPing = 0, timed = 0
    for (k, r) in gatePutts.enumerated() {
        guard let t1 = r.crossings[r.gatesMm.first ?? 304.8] else { continue }
        timed += 1
        let before = pings.filter { $0.t < t1 }
        if let pg = before.last {
            let d = simd_length(pg.p - r.startMm)
            if d <= 10 { withPing += 1 }
            print(String(format: "gate putt %d: last ping %.2f s before the 1' crossing, %.1f mm from the putt's start point", k + 1, t1 - pg.t, d))
        } else { print("gate putt \(k + 1): no ping before it") }
    }
    print("putts past 1 ft with a ping at their start point: \(withPing)/\(timed)")
} }
