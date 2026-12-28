import AVFoundation
import Combine
import GrooveCore
import SwiftUI
import UIKit

/// One finished test clip, as its .json summary says.
struct ClipRow: Identifiable {
    let summary: ClipSummary
    let folder: URL
    var id: String { summary.clipID }
    var files: [URL] {
        ["mov", "frames.csv", "json"].map { folder.appendingPathComponent("\(summary.clipID).\($0)") }
    }
}

@MainActor
final class SoundCheckModel: ObservableObject {
    let camera = CameraSession()

    @Published var devices: [AVCaptureDevice] = []
    @Published var deviceID: String? { didSet { if oldValue != deviceID { pickSize(); restartIfRunning() } } }
    @Published var size: String = ""          // "1920x1080"
    /// Defaults to the highest rate the lens offers at the chosen size (2026-12-27: 240 at 1920x1080 on the main
    /// lens, the rate the phone readout was validated at; it used to start at 60 every launch). Still pickable.
    @Published var fps: Double = 240 { didSet { if oldValue != fps { restartIfRunning() } } }
    @Published var scene = "test"
    @Published var lockFocusExposure = false { didSet { applyLock() } }

    @Published var isRunning = false
    @Published var isRecording = false
    @Published var isFinishing = false
    @Published var status = "Pick a lens, size and rate, then Start camera."
    @Published var liveFPS = 0.0
    @Published var liveDrops = 0
    @Published var dropReasons = ""          // "late 3, buffers 0, other 0"
    @Published var formatListURL: URL?
    /// Latest camera stats, for the putt log.
    private(set) var lastStats = LiveStats()
    @Published var liveLuma = 0.0
    @Published var exposureText = ""
    @Published var thermal = ""
    @Published var clips: [ClipRow] = []
    @Published var setFPS = 0.0              // what the camera is actually set to (from the device), not the picker
    @Published var recordSeconds = 0.0

    /// Mat area saved with each clip (from the calibration), so the Mac tools can re-time phone recordings.
    var matRegion: PixelRect?
    /// Camera log: one row a second while the camera runs (drops by reason, rate, heat, readout state), so a drop
    /// problem can be traced without a putt being timed. Documents/live/<stamp>_camera.csv.
    @Published var cameraLogURL: URL?
    /// Extra columns from the putt readout for the camera log (header, row).
    var readoutDiag: (() -> (String, String))?
    private var logTick = 0
    private var lastStatsShown = Date.distantPast

    /// Every log in Documents/live (camera logs and putt logs from all sessions), newest first.
    var allLogs: [URL] {
        let folder = PuttLabModel.liveFolder
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { $0.hasSuffix(".csv") }.sorted(by: >).map { folder.appendingPathComponent($0) }
    }
    /// Called before the camera starts again or stops (the putt readout turns itself off).
    var beforeCameraChange: (() -> Void)?

    private var recorder: ClipRecorder?
    private var recordStart: Date?
    private var ticker: AnyCancellable?

    static let rates: [Double] = [240, 120, 60, 30]

    var device: AVCaptureDevice? { devices.first { $0.uniqueID == deviceID } }
    var clipsFolder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("clips")
    }

    /// Sizes this lens offers (largest rate first within a size), e.g. "1920x1080 (up to 240 fps)".
    var sizes: [(key: String, label: String)] {
        guard let d = device else { return [] }
        var best: [String: (w: Int, h: Int, fps: Double)] = [:]
        for f in d.formats {
            let i = FormatInfo(f)
            let k = "\(i.width)x\(i.height)"
            if (best[k]?.fps ?? 0) < i.maxFPS { best[k] = (i.width, i.height, i.maxFPS) }
        }
        return best.sorted { ($0.value.w * $0.value.h, $0.value.fps) > ($1.value.w * $1.value.h, $1.value.fps) }
            .map { ($0.key, "\($0.key) (up to \(Int($0.value.fps.rounded())) fps)") }
    }

    /// Standard rates this lens offers at the chosen size.
    var ratesForSize: [Double] {
        guard let d = device, let (w, h) = parsedSize else { return [] }
        return Self.rates.filter { CameraCatalog.format(on: d, width: w, height: h, fps: $0) != nil }
    }

    private var parsedSize: (Int, Int)? {
        let p = size.split(separator: "x").compactMap { Int($0) }
        return p.count == 2 ? (p[0], p[1]) : nil
    }

    init() {
        // Stats come 16 times a second at 240 fps; the screen shows them twice a second (lastStats stays current).
        camera.onStats = { [weak self] s in
            DispatchQueue.main.async {
                guard let self else { return }
                self.lastStats = s
                guard Date().timeIntervalSince(self.lastStatsShown) >= 0.5 else { return }
                self.lastStatsShown = Date()
                self.liveFPS = s.recentFPS
                if self.liveDrops != s.driverDrops {
                    self.liveDrops = s.driverDrops
                    self.dropReasons = "late \(s.dropsLate), buffers \(s.dropsOutOfBuffers), other \(s.dropsOther)"
                }
                self.liveLuma = s.meanLuma
            }
        }
        ticker = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect().sink { [weak self] _ in self?.tick() }
        loadClips()
    }

    func onAppear() async {
        guard await CameraCatalog.ensureAccess() else {
            status = "Camera access is off. Allow it in Settings > Privacy & Security > Camera > In the Grooves."
            return
        }
        devices = CameraCatalog.devices().filter { $0.position == .back }
        if deviceID == nil { deviceID = devices.first { $0.deviceType == .builtInWideAngleCamera }?.uniqueID ?? devices.first?.uniqueID }
    }

    private func pickSize() {
        let keys = sizes.map(\.key)
        if !keys.contains(size) { size = keys.contains("1920x1080") ? "1920x1080" : (keys.first ?? "") }
        fps = ratesForSize.first ?? 30     // highest first (rates are listed high to low)
    }

    func sizeChanged() {
        let top = ratesForSize.first ?? 30
        if fps != top { fps = top } else { restartIfRunning() }   // a new size: its highest rate
    }

    /// A lens, size or rate change takes effect at once (first test: the rate picker changed nothing until a
    /// restart, so three "240/120/60" clips were all 60 fps, 2026-12-24).
    private func restartIfRunning() {
        if isRunning && !isRecording { startCamera() }
    }

    func startCamera() {
        guard let d = device, let (w, h) = parsedSize,
              let format = CameraCatalog.format(on: d, width: w, height: h, fps: fps) else {
            status = "This lens has no \(size) format at \(Int(fps)) fps."
            return
        }
        beforeCameraChange?()
        status = "Starting \(d.localizedName) \(size) at \(Int(fps)) fps..."
        let cam = camera, rate = fps
        Task.detached {
            do {
                try cam.start(device: d, format: format, fps: rate)
                await MainActor.run {
                    self.isRunning = true
                    UIApplication.shared.isIdleTimerDisabled = true
                    let a = cam.active
                    let now = 1.0 / d.activeVideoMinFrameDuration.seconds
                    self.setFPS = now
                    self.status = "Running: \(a?.deviceName ?? "") \(a?.width ?? 0)x\(a?.height ?? 0) \(a?.pixelFormat ?? "")"
                        + String(format: ", camera set to %.2f fps", now)
                        + (abs(now - rate) > 0.5 ? String(format: " (asked for %.0f: the camera did not take it)", rate) : "")
                    self.applyLock()
                    self.startCameraLog()
                }
            } catch {
                await MainActor.run { self.status = error.localizedDescription }
            }
        }
    }

    func stopCamera() {
        if isRecording { stopRecording() }
        beforeCameraChange?()
        let cam = camera
        Task.detached { cam.stop() }
        isRunning = false
        UIApplication.shared.isIdleTimerDisabled = false
        status = "Camera stopped."
    }

    /// Locks focus, exposure and white balance where they are now (AE/AF lock), so a picture size or brightness
    /// change during a test cannot come from the camera re-adjusting.
    private func applyLock() {
        guard let d = device, isRunning else { return }
        do {
            try d.lockForConfiguration()
            if lockFocusExposure {
                if d.isFocusModeSupported(.locked) { d.focusMode = .locked }
                if d.isExposureModeSupported(.locked) { d.exposureMode = .locked }
                if d.isWhiteBalanceModeSupported(.locked) { d.whiteBalanceMode = .locked }
            } else {
                if d.isFocusModeSupported(.continuousAutoFocus) { d.focusMode = .continuousAutoFocus }
                if d.isExposureModeSupported(.continuousAutoExposure) { d.exposureMode = .continuousAutoExposure }
                if d.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) { d.whiteBalanceMode = .continuousAutoWhiteBalance }
            }
            d.unlockForConfiguration()
        } catch {
            status = "Could not change focus/exposure: \(error.localizedDescription)"
        }
    }

    func startRecording() {
        guard let a = camera.active, isRunning, !isRecording else { return }
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "")
        let safe = String(scene.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }.prefix(30))
        let clipID = "\(stamp)_\(safe.isEmpty ? "test" : safe)"
        // 40 Mbps at 60 fps (Groove Lab), scaled with the rate, at most 160 Mbps.
        let bitRate = min(160_000_000, Int(40_000_000.0 * a.fps.rounded() / 60.0))
        do {
            let r = try ClipRecorder(clipID: clipID, folder: clipsFolder, width: a.width, height: a.height,
                                     fps: a.fps.rounded(), deviceName: a.deviceName, deviceUniqueID: a.deviceUniqueID,
                                     bitRate: bitRate)
            r.matMeanLumaAtStart = liveLuma
            r.matRegion = matRegion
            recorder = r
            camera.attach(r)
            isRecording = true
            recordStart = Date()
            status = "Recording \(clipID)"
        } catch {
            status = error.localizedDescription
        }
    }

    func stopRecording() {
        guard isRecording, let r = camera.detach() else { return }
        isRecording = false
        isFinishing = true
        recorder = nil
        status = "Finishing the clip..."
        Task {
            do {
                let s = try await r.finish()
                status = String(format: "Saved %@: %d frames, %.2f fps, %d missed, %d dropped by the camera, %d skipped by the encoder",
                                s.clipID, s.framesWritten, s.meanFPS, s.missedFramesByCount, s.driverDrops, s.framesSkippedByWriter)
            } catch {
                status = "Recording failed: \(error.localizedDescription)"
            }
            isFinishing = false
            loadClips()
        }
    }

    func loadClips() {
        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: clipsFolder.path)) ?? []
        clips = names.filter { $0.hasSuffix(".json") }.compactMap { n in
            guard let d = fm.contents(atPath: clipsFolder.appendingPathComponent(n).path),
                  let s = try? JSONDecoder().decode(ClipSummary.self, from: d) else { return nil }
            return ClipRow(summary: s, folder: clipsFolder)
        }.sorted { $0.summary.clipID > $1.summary.clipID }
    }

    func delete(_ row: ClipRow) {
        for u in row.files { try? FileManager.default.removeItem(at: u) }
        loadClips()
    }

    /// Every format of every back lens, as text: the record of what this phone really offers.
    func formatReport() -> URL {
        var t = "Sound Check format list, \(UIDevice.current.model), iOS \(UIDevice.current.systemVersion), "
            + ISO8601DateFormatter().string(from: Date()) + "\n"
        for d in devices {
            t += "\n\(d.localizedName) [\(d.deviceType.rawValue)]\n"
            for f in d.formats {
                let i = FormatInfo(f)
                t += "  \(i.width)x\(i.height) \(i.pixelFormat) rates \(i.ratesText)"
                    + (f.isVideoBinned ? " binned" : "") + String(format: " fov %.1f deg", f.videoFieldOfView) + "\n"
            }
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("soundcheck_formats.txt")
        try? t.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func startCameraLog() {
        let folder = PuttLabModel.liveFolder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "")
        let url = folder.appendingPathComponent("\(stamp)_camera.csv")
        let extra = readoutDiag?().0 ?? ""
        let header = "wall_time,lens,size,set_fps,live_fps,camera_drops,drops_late,drops_out_of_buffers,drops_other,"
            + "recording,thermal_state,light," + extra + "\n"
        try? header.write(to: url, atomically: true, encoding: .utf8)
        cameraLogURL = url
        logTick = 0
    }

    private func writeCameraLogRow() {
        guard isRunning, let url = cameraLogURL, let h = try? FileHandle(forWritingTo: url) else { return }
        let s = lastStats
        let row = [ISO8601DateFormatter().string(from: Date()), device?.localizedName ?? "", size,
                   String(format: "%.2f", setFPS), String(format: "%.2f", s.recentFPS), "\(s.driverDrops)",
                   "\(s.dropsLate)", "\(s.dropsOutOfBuffers)", "\(s.dropsOther)", isRecording ? "1" : "0",
                   "\(ProcessInfo.processInfo.thermalState.rawValue)", String(format: "%.0f", s.meanLuma),
                   readoutDiag?().1 ?? ""].joined(separator: ",")
        h.seekToEndOfFile(); h.write((row + "\n").data(using: .utf8)!); try? h.close()
    }

    private func tick() {
        logTick += 1
        if logTick % 2 == 0 { writeCameraLogRow() }
        if let s = recordStart, isRecording { recordSeconds = Date().timeIntervalSince(s) }
        if let d = device, isRunning {
            setFPS = 1.0 / d.activeVideoMinFrameDuration.seconds
            let dur = d.exposureDuration.seconds
            exposureText = dur > 0 ? String(format: "shutter 1/%.0f s, ISO %.0f", 1 / dur, d.iso) : ""
        }
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: thermal = "normal"
        case .fair: thermal = "warm"
        case .serious: thermal = "hot (may slow down)"
        case .critical: thermal = "critical"
        @unknown default: thermal = "?"
        }
    }
}
