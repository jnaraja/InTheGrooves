// The app's state: which camera and format, live stats, and the record / stop flow.
import AVFoundation
import Foundation
import GrooveCore

@MainActor
final class LabModel: ObservableObject {
    struct CameraChoice: Identifiable, Hashable {
        let id: String  // uniqueID: device numbers shift between runs, ids do not
        let name: String
    }
    struct FormatChoice: Identifiable, Hashable {
        let id: Int  // index into device.formats
        let label: String
        let maxFPS: Double
    }

    let camera = CameraSession()
    let ballTracker = LiveBallTracker()
    @Published var liveBall: LiveBallState?
    @Published var showBall = true { didSet { ballTracker.setEnabled(showBall); if !showBall { liveBall = nil } } }

    // Putt readout (Milestone 6)
    struct PuttRow: Identifiable {
        let id = UUID()
        let when: Date
        let result: PuttResult
    }
    let puttTimer = LivePuttTimer()
    @Published var puttState: LivePuttState?
    @Published var putts: [PuttRow] = []
    @Published var calibration: MatCalibration?
    @Published var calibrationURL: URL?
    @Published var puttActive = false
    /// Which foot line is leftmost in the picture (9 or 8); 0 = guess (unreliable at some mounts).
    @Published var leftmostFeet = (UserDefaults.standard.object(forKey: "leftmostFeet") as? Int) ?? 9 {
        didSet { UserDefaults.standard.set(leftmostFeet, forKey: "leftmostFeet") }
    }
    private var puttLogURL: URL?

    @Published var cameras: [CameraChoice] = []
    @Published var cameraID = "" { didSet { if oldValue != cameraID { loadFormats(); loadMatRegion() } } }
    @Published var formats: [FormatChoice] = []
    @Published var formatID = 0
    @Published var fps = 60.0

    @Published var isStarting = false
    @Published var isRunning = false
    @Published var activeText = "Camera off"
    @Published var stats = LiveStats()
    @Published var status = ""

    @Published var isRecording = false
    @Published var recordStart: Date?
    @Published var lastClip: ClipSummary?
    @Published var isFinishing = false

    // Manifest fields for the next clip. Lighting and Set are cleared after every clip so a stale value
    // cannot be saved by accident (it happened once: a dim clip saved as room/dev).
    @Published var lighting = ""
    @Published var ball = "white"
    @Published var scene = "ball at rest"
    @Published var set = ""
    @Published var notes = ""

    /// Mat area, normalized 0-1 with origin top-left, drawn over the preview. Saved per camera.
    @Published var matRegion: CGRect? {
        didSet {
            camera.setMeterRegion(matRegion)
            if puttActive { stopPuttReadout() }
            updateTrackerROI()
            let key = "matRegion.\(cameraID)"
            if let r = matRegion {
                UserDefaults.standard.set([r.minX, r.minY, r.width, r.height].map { Double($0) }, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
    }

    var tooDark: Bool { isRunning && stats.framesTotal > 30 && LightCheck.isTooDark(stats.meanLuma) }

    /// Why Record is unavailable, or nil when it is.
    var recordBlocker: String? {
        if !isRunning { return "Start the camera first." }
        if isFinishing { return "Finishing the last clip..." }
        if matRegion == nil { return "Draw the mat area on the preview first." }
        if lighting.trimmingCharacters(in: .whitespaces).isEmpty { return "Fill in Lighting." }
        if set.isEmpty { return "Choose a Set." }
        return nil
    }

    let repoRoot: URL?
    let clipsFolder: URL
    private var recorder: ClipRecorder?

    init() {
        repoRoot = ClipManifest.findRepoRoot(from: URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
        clipsFolder = repoRoot?.appendingPathComponent("data/clips")
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Movies/GrooveLab")
        camera.onStats = { [weak self] s in
            DispatchQueue.main.async { self?.stats = s }
        }
        camera.ballTracker = ballTracker
        camera.puttTimer = puttTimer
        puttTimer.onState = { [weak self] st in
            DispatchQueue.main.async { if self?.puttActive == true { self?.puttState = st } }
        }
        puttTimer.onPutt = { [weak self] r in
            DispatchQueue.main.async { self?.recordPutt(r) }
        }
        if let path = UserDefaults.standard.string(forKey: "calibrationPath") {
            loadCalibration(URL(fileURLWithPath: path), quiet: true)
        }
        ballTracker.onUpdate = { [weak self] state in
            DispatchQueue.main.async { if self?.showBall == true { self?.liveBall = state } }
        }
        refreshCameras()
    }

    func refreshCameras() {
        let devices = CameraCatalog.devices()
        cameras = devices.map { CameraChoice(id: $0.uniqueID, name: $0.localizedName) }
        if !cameras.contains(where: { $0.id == cameraID }) {
            cameraID = (devices.first { $0.localizedName.lowercased().contains("obsbot") } ?? devices.first)?.uniqueID ?? ""
        }
    }

    /// The finder searches only the mat area, in the camera's full-resolution pixels.
    private func updateTrackerROI() {
        guard let m = matRegion, let a = camera.active else { ballTracker.setROI(nil); return }
        ballTracker.setROI(PixelRect(x: Int(m.minX * CGFloat(a.width)), y: Int(m.minY * CGFloat(a.height)),
                                     width: Int(m.width * CGFloat(a.width)), height: Int(m.height * CGFloat(a.height))))
        ballTracker.reset()
    }

    private func loadMatRegion() {
        if let v = UserDefaults.standard.array(forKey: "matRegion.\(cameraID)") as? [Double], v.count == 4 {
            matRegion = CGRect(x: v[0], y: v[1], width: v[2], height: v[3])
        } else {
            matRegion = nil
        }
    }

    private var device: AVCaptureDevice? { CameraCatalog.devices().first { $0.uniqueID == cameraID } }

    private func loadFormats() {
        guard let device else { formats = []; return }
        formats = device.formats.enumerated().map { i, f in
            let info = FormatInfo(f)
            return FormatChoice(id: i, label: info.label, maxFPS: info.maxFPS)
        }
        // Default: the tested setup, 1920x1080 at 60 fps, else the largest-fps 1080p, else the first.
        if let f = CameraCatalog.format(on: device, width: 1920, height: 1080, fps: 60),
           let i = device.formats.firstIndex(of: f) {
            formatID = i
            fps = 60
        } else if let first = formats.first {
            formatID = first.id
            fps = first.maxFPS.rounded()
        }
    }

    var fpsOptions: [Double] {
        guard let device, formatID < device.formats.count else { return [] }
        let f = device.formats[formatID]
        return [120, 60, 50, 30, 25, 24].filter { CameraCatalog.supports(f, fps: $0) }
    }

    func startCamera() {
        guard let device, formatID < device.formats.count else { status = "Pick a camera and format."; return }
        let format = device.formats[formatID]
        let fps = self.fps
        isStarting = true
        status = "Starting \(device.localizedName)... (the OBSBOT takes about 2 s)"
        let camera = self.camera
        Task.detached {
            let allowed = await CameraCatalog.ensureAccess()
            let errorText: String?
            if allowed {
                do {
                    try camera.start(device: device, format: format, fps: fps)
                    errorText = nil
                } catch { errorText = error.localizedDescription }
            } else {
                errorText = GrooveError.cameraAccessDenied.localizedDescription
            }
            let active = camera.active
            await MainActor.run {
                self.isStarting = false
                if let errorText {
                    self.status = errorText
                    self.isRunning = false
                    return
                }
                self.isRunning = true
                self.status = ""
                self.updateTrackerROI()
                if let a = active {
                    self.activeText = String(format: "%@: %dx%d %@ at %.2f fps (read back from camera)",
                                             a.deviceName, a.width, a.height, a.pixelFormat, a.fps)
                }
            }
        }
    }

    // MARK: putt readout

    /// A matcal.json from lab/matcal.py or matcal-swift, made from a card clip at the current camera position.
    func loadCalibration(_ url: URL, quiet: Bool = false) {
        do {
            let c = try MatCalibration.load(url)
            guard c.cameraHeightMm != nil, c.belowCameraMm != nil else {
                if !quiet { status = "That calibration has no camera height (needed for the ball-height correction)." }
                return
            }
            calibration = c
            calibrationURL = url
            UserDefaults.standard.set(url.path, forKey: "calibrationPath")
            if !quiet { status = "Calibration loaded: \(url.deletingLastPathComponent().lastPathComponent)" }
            stopPuttReadout()
        } catch {
            if !quiet { status = "Could not read the calibration: \(error.localizedDescription)" }
        }
    }

    /// Why the putt readout cannot start, or nil.
    var puttBlocker: String? {
        if !isRunning { return "Start the camera first." }
        guard let c = calibration else { return "Load a calibration (matcal.json) first." }
        guard let a = camera.active else { return "Start the camera first." }
        if c.size != [a.width, a.height] {
            return "Calibration is for \(c.size[0])x\(c.size[1]); the camera is \(a.width)x\(a.height)."
        }
        if matRegion == nil { return "Draw the mat area first." }
        return nil
    }

    /// Finds the foot lines (mat must be clear for ~4 s), then times every putt.
    func startPuttReadout() {
        guard puttBlocker == nil, let c = calibration, let a = camera.active, let m = matRegion else { return }
        showBall = false  // one ball search at a time
        let roi = PixelRect(x: Int(m.minX * CGFloat(a.width)), y: Int(m.minY * CGFloat(a.height)),
                            width: Int(m.width * CGFloat(a.width)), height: Int(m.height * CGFloat(a.height)))
        puttActive = true
        puttTimer.configure(cal: c, roi: roi, frameWidth: a.width, frameHeight: a.height)
        puttTimer.findLines(leftmostFeet: leftmostFeet == 0 ? nil : leftmostFeet)
        if let root = repoRoot {
            let folder = root.appendingPathComponent("data/live")
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "")
            puttLogURL = folder.appendingPathComponent("\(stamp)_putts.csv")
        }
    }

    func stopPuttReadout() {
        puttTimer.stop()
        puttActive = false
        puttState = nil
    }

    private func recordPutt(_ r: PuttResult) {
        putts.insert(PuttRow(when: Date(), result: r), at: 0)
        if putts.count > 20 { putts.removeLast() }
        guard let url = puttLogURL else { return }
        let f = { (v: Double?) in v.map { String(format: "%.4f", $0) } ?? "" }
        let crossings = r.crossings.keys.sorted(by: >).map { "\($0)ft=\(String(format: "%.4f", r.crossings[$0]!))" }
            .joined(separator: " ")
        let row = [ISO8601DateFormatter().string(from: Date()), "\(r.firstFrame)", "\(r.lastFrame)",
                   f(r.crossings[8]), f(r.crossings[6]), f(r.time8to6), f(r.speedAt8), crossings,
                   calibrationURL?.path ?? "", "\(puttState?.stats.skipped ?? 0)"].joined(separator: ",")
        let header = "wall_time,first_frame,last_frame,cross_8ft_s,cross_6ft_s,time_8to6_s,speed_at_8ft_mps,all_crossings_s,calibration,skipped_so_far\n"
        if !FileManager.default.fileExists(atPath: url.path) {
            try? header.write(to: url, atomically: true, encoding: .utf8)
        }
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write((row + "\n").data(using: .utf8)!); try? h.close()
        }
    }

    func stopCamera() {
        stopPuttReadout()
        if isRecording { stopRecording() }
        camera.stop()
        liveBall = nil
        isRunning = false
        activeText = "Camera off"
    }

    func startRecording() {
        guard let a = camera.active, isRunning, !isRecording else { return }
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "")
        let tag = notes.isEmpty ? scene : notes
        let safe = String(tag.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }.prefix(30))
        let clipID = "\(stamp)_\(safe)"
        do {
            let r = try ClipRecorder(clipID: clipID, folder: clipsFolder, width: a.width, height: a.height, fps: a.fps.rounded(),
                                     deviceName: a.deviceName, deviceUniqueID: a.deviceUniqueID)
            if let m = matRegion {
                r.matRegion = PixelRect(x: Int(m.minX * CGFloat(a.width)), y: Int(m.minY * CGFloat(a.height)),
                                        width: Int(m.width * CGFloat(a.width)), height: Int(m.height * CGFloat(a.height)))
            }
            r.matMeanLumaAtStart = stats.meanLuma
            recorder = r
            camera.attach(r)
            isRecording = true
            recordStart = Date()
            status = "Recording \(clipID).mov"
        } catch {
            status = error.localizedDescription
        }
    }

    func stopRecording() {
        guard isRecording, let r = camera.detach() else { return }
        isRecording = false
        isFinishing = true
        recorder = nil
        status = "Finishing clip..."
        let row = ManifestRow(clipID: r.clipID, date: String(ISO8601DateFormatter().string(from: Date()).prefix(10)),
                              camera: camera.active?.deviceName ?? "", resolution: "", fps: "",
                              mounting: "overhead", lighting: lighting, ball: ball, scene: scene, set: set,
                              sha256: "", notes: notes)
        let manifestURL = repoRoot?.appendingPathComponent("data/manifest.csv")
        Task {
            do {
                let summary = try await r.finish()
                var full = row
                full.resolution = "\(summary.width)x\(summary.height)"
                full.fps = String(format: "%.0f", summary.nominalFPS)
                full.sha256 = summary.sha256
                var manifestNote = "manifest not updated (no repo found)"
                if let manifestURL {
                    try ClipManifest.append(full, to: manifestURL)
                    manifestNote = "added to data/manifest.csv"
                }
                self.lastClip = summary
                self.status = "Saved \(r.movieURL.lastPathComponent); \(manifestNote). Lighting and Set cleared for the next clip."
                self.lighting = ""
                self.set = ""
            } catch {
                self.status = error.localizedDescription
            }
            self.isFinishing = false
        }
    }
}
