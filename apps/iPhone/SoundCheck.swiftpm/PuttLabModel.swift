import AVFoundation
import Foundation
import GrooveCore
import SwiftUI

/// One timed putt on screen.
struct PhonePuttRow: Identifiable {
    let id = UUID()
    let when: Date
    let timeText: String
    let speedText: String
    /// Measured: speed at the 1 ft gate (m/s) and 1'->3' time (s), nil if not measured.
    var speedMps: Double? = nil
    var timeS: Double? = nil
    /// Measured speed at the 3 ft gate (m/s): the roll estimate starts from it when present.
    var speed3Mps: Double? = nil
    /// Target game (Milestone 11): estimated roll (ft) at the green speed then set, the target, the result.
    var estimateFt: Double? = nil
    var targetFt: Double? = nil
    var stimpAtPutt: Double? = nil
    var tier: GrooveTier? = nil
    var missFt: Double? = nil
}

/// Milestone 9: calibrate on the phone from a card clip, then the no-paint putt readout (1'->3', speed at 1'),
/// gate timing on every 4th frame at 240 fps (60 fps processing, as on the Mac).
@MainActor
final class PuttLabModel: ObservableObject {
    @Published var cal: MatCalibration?
    @Published var matArea: PixelRect?
    @Published var calText = "No calibration yet. Record a card clip (card slid end to end along the mat), then tap Calibrate on it."
    @Published var calibrating = false
    @Published var calProgress = ""
    @Published var towardRight = UserDefaults.standard.object(forKey: "puttTowardRight") as? Bool ?? false {
        didSet {
            UserDefaults.standard.set(towardRight, forKey: "puttTowardRight")
            // Flipping during the readout takes effect at once (it used to be greyed out then, which looked
            // like a flip that did nothing). Restarting the gates drops any roll in progress.
            if readoutOn && oldValue != towardRight { timer.startGates(towardRight: towardRight) }
        }
    }
    @Published var readoutOn = false
    @Published var readoutText = ""
    @Published var ballSeen = false
    @Published var putts: [PhonePuttRow] = []
    @Published var logURL: URL?
    /// Dance Floor target game (Milestone 11).
    @Published var targetFt = UserDefaults.standard.object(forKey: "targetFt") as? Double ?? 6 {
        didSet { UserDefaults.standard.set(targetFt, forKey: "targetFt") }
    }
    @Published var game = GrooveScore()
    @Published var soundsOn = UserDefaults.standard.object(forKey: "soundsOn") as? Bool ?? true {
        didSet { UserDefaults.standard.set(soundsOn, forKey: "soundsOn") }
    }
    private lazy var sounds = GrooveSounds()

    func newTarget() { targetFt = Double(Int.random(in: 6...24)) / 2 }  // 3-12 ft in half feet
    func resetGame() { game = GrooveScore() }

    /// Dance Floor: green speed (Stimpmeter, feet) for the estimated roll distance.
    @Published var stimpFt = UserDefaults.standard.object(forKey: "stimpFt") as? Double ?? 10 {
        didSet { UserDefaults.standard.set(stimpFt, forKey: "stimpFt") }
    }

    // Below the camera's frame queue: frames and the encoder come first (first phone session dropped frames in bursts).
    private let timer = LivePuttTimer(qos: .userInitiated)
    private var state: LivePuttState?
    private var cameraStats: (() -> LiveStats?)?

    nonisolated static var docs: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }
    nonisolated static var calFolder: URL { docs.appendingPathComponent("calibration") }
    nonisolated static var liveFolder: URL { docs.appendingPathComponent("live") }

    init() {
        timer.onState = { [weak self] s in DispatchQueue.main.async { self?.show(s) } }
        timer.onGatePutt = { [weak self] r in DispatchQueue.main.async { self?.record(r) } }
        if let name = UserDefaults.standard.string(forKey: "calibrationFile") {
            load(Self.calFolder.appendingPathComponent(name))
        }
    }

    /// Focal length (px) for a clip, from the field of view of the camera format it was recorded with.
    static func focalPx(for s: ClipSummary) -> (Double, String)? {
        guard let d = AVCaptureDevice(uniqueID: s.deviceUniqueID),
              let f = CameraCatalog.format(on: d, width: s.width, height: s.height, fps: s.nominalFPS) else { return nil }
        let fov = Double(f.videoFieldOfView)
        return (ClipCalibration.focalPx(width: s.width, horizontalFOVDeg: fov), String(format: "%.1f deg", fov))
    }

    func calibrate(from row: ClipRow) {
        guard !calibrating else { return }
        guard let (fPx, fovText) = Self.focalPx(for: row.summary) else {
            calText = "Cannot find the camera format of \(row.id) on this phone, so no focal length."
            return
        }
        calibrating = true
        calProgress = "Reading \(row.id)..."
        let clip = row.folder.appendingPathComponent("\(row.id).mov")
        let id = row.id
        Task.detached(priority: .userInitiated) {
            let t0 = Date()
            do {
                let r = try ClipCalibration.calibrate(clip: clip, fPx: fPx) { frames, stops in
                    Task { @MainActor in self.calProgress = "Frame \(frames): \(stops) card stops so far" }
                }
                let area = ClipCalibration.matArea(stops: r.stops, width: r.cal.size[0], height: r.cal.size[1], marginPx: 80)
                try FileManager.default.createDirectory(at: Self.calFolder, withIntermediateDirectories: true)
                let name = "\(id)_matcal.json"
                let url = Self.calFolder.appendingPathComponent(name)
                try r.cal.write(url)
                if let area { try JSONEncoder().encode(area).write(to: url.deletingPathExtension().appendingPathExtension("area.json")) }
                let secs = Date().timeIntervalSince(t0)
                await MainActor.run {
                    UserDefaults.standard.set(name, forKey: "calibrationFile")
                    self.load(url)
                    self.calText += String(format: "\n%d stops, %d frames read in %.0f s; focal %.0f px (format fov %@).",
                                           r.stops.count, r.framesRead, secs, fPx, fovText)
                    self.calibrating = false
                    self.calProgress = ""
                }
            } catch {
                await MainActor.run {
                    self.calText = "Calibration failed: \(error)"
                    self.calibrating = false
                    self.calProgress = ""
                }
            }
        }
    }

    private func load(_ url: URL) {
        guard let c = try? MatCalibration.load(url) else { return }
        cal = c
        let areaURL = url.deletingPathExtension().appendingPathExtension("area.json")
        matArea = (try? Data(contentsOf: areaURL)).flatMap { try? JSONDecoder().decode(PixelRect.self, from: $0) }
        calibrationLensCached = readCalibrationLens()
        calText = String(format: "From %@: camera %.0f mm above the mat (check with a tape), card fit rms %.2f mm, picture %dx%d.",
                         c.sourceClip ?? url.lastPathComponent, c.cameraHeightMm ?? 0, c.rmsMm, c.size[0], c.size[1])
    }

    var calibrationFile: URL? {
        UserDefaults.standard.string(forKey: "calibrationFile").map { Self.calFolder.appendingPathComponent($0) }
    }

    /// Start the 1'->3' readout on the running camera. Needs the same picture size as the calibration.
    /// Lens the calibration's card clip was recorded with (from that clip's summary, if it is still on the phone).
    /// Cached (read once per calibration): the screen asks for it on every refresh.
    @Published private(set) var calibrationLensCached: CalLens?
    struct CalLens: Equatable { let id: String; let name: String }
    var calibrationLens: CalLens? { calibrationLensCached }

    private func readCalibrationLens() -> CalLens? {
        guard let src = cal?.sourceClip else { return nil }
        let base = (src as NSString).deletingPathExtension
        let url = Self.docs.appendingPathComponent("clips").appendingPathComponent("\(base).json")
        guard let d = try? Data(contentsOf: url), let s = try? JSONDecoder().decode(ClipSummary.self, from: d) else { return nil }
        return CalLens(id: s.deviceUniqueID, name: s.deviceName)
    }

    /// For the camera log: header and row of the readout's state.
    func diag() -> (String, String) {
        let st = state?.stats ?? LivePuttStats()
        return ("readout_on,timer_frames,skipped_behind,idle,search_mean_ms,search_max_ms,backlog,ball_seen",
                [readoutOn ? "1" : "0", "\(st.frames)", "\(st.skipped)", "\(st.idle)", String(format: "%.1f", st.searchMeanMs),
                 String(format: "%.1f", st.searchMaxMs), "\(st.backlog)", ballSeen ? "1" : "0"].joined(separator: ","))
    }

    func start(camera: CameraSession, stats: (() -> LiveStats?)? = nil) -> String? {
        cameraStats = stats
        guard let cal, let area = matArea else { return "Calibrate first." }
        guard let a = camera.active else { return "Start the camera first." }
        if let lens = calibrationLens, lens.id != a.deviceUniqueID {
            return "The calibration was made with \(lens.name), but the camera is \(a.deviceName). Pick that lens (or calibrate again)."
        }
        guard a.width == cal.size[0], a.height == cal.size[1] else {
            return "The camera is \(a.width)x\(a.height) but the calibration is \(cal.size[0])x\(cal.size[1])."
        }
        let stride = max(1, Int((a.fps / 60).rounded()))
        timer.frameStride = stride
        timer.configure(cal: cal, roi: area, frameWidth: a.width, frameHeight: a.height)
        timer.startGates(towardRight: towardRight)
        camera.puttTimer = timer
        try? FileManager.default.createDirectory(at: Self.liveFolder, withIntermediateDirectories: true)
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "")
        logURL = Self.liveFolder.appendingPathComponent("\(stamp)_gates.csv")
        try? (Self.logHeader + "\n").write(to: logURL!, atomically: true, encoding: .utf8)  // shareable from the start
        readoutOn = true
        return String(format: "Readout on: %.0f fps camera, every %d%@ frame used.", a.fps, stride,
                      stride == 1 ? "" : stride == 2 ? "nd" : stride == 3 ? "rd" : "th")
    }

    func stop(camera: CameraSession) {
        camera.puttTimer = nil
        timer.stop()
        readoutOn = false
        readoutText = ""
        ballSeen = false
    }

    private var lastShown = Date.distantPast

    /// The timer reports ~10 times a second; the screen is refreshed at most twice a second, and only on a change
    /// (each refresh redraws the whole panel; a busy screen was a suspect for the camera's frame drops).
    private func show(_ s: LivePuttState) {
        state = s
        guard readoutOn else { return }
        let seen = s.ball != nil
        if seen != ballSeen { ballSeen = seen }
        guard Date().timeIntervalSince(lastShown) >= 0.5 else { return }
        lastShown = Date()
        let st = s.stats
        let text: String
        switch s.phase {
        case .ready:
            text = String(format: "search %.1f ms avg, %.1f max; skipped (behind) %d", st.searchMeanMs, st.searchMaxMs, st.skipped)
        case .failed(let m): text = m
        default: text = "\(s.phase)"
        }
        if text != readoutText { readoutText = text }
    }

    /// The result sound when the ball arrives on the drawn green (GreenRoll): the cup knock first if it drops.
    private func playResult(_ row: PhonePuttRow, streak: Int) {
        guard let tier = row.tier else { return }
        guard let roll = GreenRoll(row, stimpFt: stimpFt) else { sounds.play(tier, streak: streak); return }
        let id = row.id
        if roll.holed {
            DispatchQueue.main.asyncAfter(deadline: .now() + roll.reachS + 0.1) { [weak self] in
                guard let self, self.putts.first?.id == id else { return }  // a newer putt took over
                self.sounds.playCup()
                self.sounds.play(tier, streak: streak, after: true)
            }
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + roll.stopS) { [weak self] in
                guard let self, self.putts.first?.id == id else { return }
                self.sounds.play(tier, streak: streak)
            }
        }
    }

    private func record(_ r: GateResult) {
        let g1 = r.gatesMm[0], g2 = r.gatesMm[1]
        let time = r.timeBetween.map { String(format: "%.3f s", $0) }
            ?? (r.stoppedNearLast ? "stopped near 3'" : r.crossings[g1] != nil ? "stopped before 3'" : "not timed")
        var row = PhonePuttRow(when: Date(), timeText: time,
                                  speedText: r.speedAtFirst.map { String(format: "%.2f m/s", $0) } ?? "not timed",
                                  speedMps: r.speedAtFirst, timeS: r.timeBetween, speed3Mps: r.speedAtSecond)
        let free = RollEstimate.isFreeRoll(speedAtFirstMps: r.speedAtFirst, travelM: r.travelMm / 1000)
        if !free { row.speedMps = nil }  // a foot or a stopped ball: kept in the log, not shown or scored
        if free, let m = RollEstimate.distanceFromStartM(speedAtFirstMps: r.speedAtFirst, speedAtSecondMps: r.speedAtSecond,
                                                   deceleration: RollEstimate.deceleration(stimpFt: stimpFt)) {
            let est = m / RollEstimate.metersPerFoot
            let res = game.add(estimateFt: est, targetFt: targetFt)
            row.estimateFt = est; row.targetFt = targetFt; row.stimpAtPutt = stimpFt; row.tier = res.tier; row.missFt = res.missFt
            if soundsOn { playResult(row, streak: game.streak) }
        }
        putts.insert(row, at: 0)
        if putts.count > 50 { putts.removeLast() }
        guard let url = logURL else { return }
        let cam = cameraStats?()
        let f = { (v: Double?) in v.map { String(format: "%.4f", $0) } ?? "" }
        let line = [ISO8601DateFormatter().string(from: Date()), "\(r.firstFrame)", "\(r.lastFrame)",
                   String(format: "%.1f", r.startMm.x), String(format: "%.1f", r.startMm.y),
                   f(r.crossings[g1]), f(r.crossings[g2]), f(r.timeBetween), f(r.speedAtFirst),
                   String(format: "%.0f", r.travelMm), towardRight ? "right" : "left",
                   calibrationFile?.lastPathComponent ?? "", "\(state?.stats.skipped ?? 0)",
                   String(format: "%.1f", state?.stats.searchMeanMs ?? 0), String(format: "%.1f", state?.stats.searchMaxMs ?? 0),
                   "\(cam?.driverDrops ?? 0)", "\(cam?.dropsLate ?? 0)", "\(cam?.dropsOutOfBuffers ?? 0)", "\(cam?.dropsOther ?? 0)",
                   "\(ProcessInfo.processInfo.thermalState.rawValue)", f(r.speedAtSecond),
                   String(format: "%.1f", stimpFt), row.targetFt.map { String(format: "%.1f", $0) } ?? "",
                   row.estimateFt.map { String(format: "%.4f", $0) } ?? "", row.tier.map { "\($0.points)" } ?? ""].joined(separator: ",")
        let header = Self.logHeader
        if !FileManager.default.fileExists(atPath: url.path) {
            try? (header + "\n").write(to: url, atomically: true, encoding: .utf8)
        }
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write((line + "\n").data(using: .utf8)!); try? h.close()
        }
    }

    static let logHeader = "wall_time,first_frame,last_frame,start_x_mm,start_y_mm,cross_1ft_s,cross_3ft_s,time_1to3_s,speed_at_1ft_mps,travel_mm,toward,calibration,skipped_so_far"
        + ",search_mean_ms,search_max_ms,camera_drops,drops_late,drops_out_of_buffers,drops_other,thermal_state,speed_at_3ft_mps,stimp_ft,target_ft,estimate_ft,points"
}
