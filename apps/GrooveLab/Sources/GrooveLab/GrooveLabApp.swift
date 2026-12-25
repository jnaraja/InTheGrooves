// Groove Lab window: live preview on the left, camera and recording controls on the right.
import AppKit
import AVFoundation
import GrooveCore
import SwiftUI

@main
struct GrooveLabApp: App {
    @StateObject private var model = LabModel()

    init() {
        // Launched with `swift run` there is no app bundle, so ask AppKit for a normal window and Dock icon.
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    var body: some Scene {
        WindowGroup("Groove Lab") {
            LabView(model: model)
                .frame(minWidth: 1100, minHeight: 640)
                .onDisappear { model.stopCamera() }
        }
    }
}

struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession
    var mirrored = false

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspect
        layer.backgroundColor = NSColor.black.cgColor
        view.layer = layer
        view.wantsLayer = true
        Self.setMirror(layer, mirrored)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if let layer = nsView.layer as? AVCaptureVideoPreviewLayer { Self.setMirror(layer, mirrored) }
    }

    /// Mirroring is chosen by the user ("Mirror preview", display only: recordings and timing use the camera's
    /// own picture), never left to macOS (2026-12-24).
    static func setMirror(_ layer: AVCaptureVideoPreviewLayer, _ on: Bool) {
        guard let c = layer.connection, c.isVideoMirroringSupported else { return }
        c.automaticallyAdjustsVideoMirroring = false
        if c.isVideoMirrored != on { c.isVideoMirrored = on }
    }
}

/// Drag to draw the mat rectangle over the preview; shows the saved one.
struct MatRegionOverlay: View {
    @Binding var region: CGRect?
    let drawing: Bool
    var mirrored = false
    let onDone: () -> Void
    @State private var dragStart: CGPoint?
    @State private var dragNow: CGPoint?

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack(alignment: .topLeading) {
                Color.clear.contentShape(Rectangle())
                if let r = liveRect(in: size) ?? region.map({ denorm(flip($0), size) }) {
                    Rectangle()
                        .path(in: r)
                        .stroke(drawing ? Color.yellow : Color.green, style: StrokeStyle(lineWidth: 2, dash: drawing ? [6, 4] : []))
                    Text(drawing ? "Drag over the mat" : "Mat area")
                        .font(.caption).padding(3).background(.black.opacity(0.6)).foregroundStyle(.white)
                        .position(x: r.minX + 44, y: max(10, r.minY - 10))
                } else if drawing {
                    Text("Drag a rectangle over the mat").padding(6).background(.black.opacity(0.6)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .gesture(drawing ? DragGesture(minimumDistance: 2)
                .onChanged { v in
                    if dragStart == nil { dragStart = v.startLocation }
                    dragNow = v.location
                }
                .onEnded { _ in
                    if let r = liveRect(in: size), r.width > 20, r.height > 20 {
                        region = flip(CGRect(x: r.minX / size.width, y: r.minY / size.height,
                                             width: r.width / size.width, height: r.height / size.height))
                    }
                    dragStart = nil
                    dragNow = nil
                    onDone()
                } : nil)
        }
    }

    private func liveRect(in size: CGSize) -> CGRect? {
        guard let a = dragStart, let b = dragNow else { return nil }
        let x0 = min(max(min(a.x, b.x), 0), size.width), x1 = min(max(max(a.x, b.x), 0), size.width)
        let y0 = min(max(min(a.y, b.y), 0), size.height), y1 = min(max(max(a.y, b.y), 0), size.height)
        return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    /// Saved region (camera picture, 0-1) <-> as shown (mirrored preview): the same flip both ways.
    private func flip(_ r: CGRect) -> CGRect {
        mirrored ? CGRect(x: 1 - r.maxX, y: r.minY, width: r.width, height: r.height) : r
    }

    private func denorm(_ r: CGRect, _ size: CGSize) -> CGRect {
        CGRect(x: r.minX * size.width, y: r.minY * size.height, width: r.width * size.width, height: r.height * size.height)
    }
}

/// Circle on the ball found by GrooveCore's BallFinder: yellow while moving or just placed, green once at rest.
struct BallOverlay: View {
    let state: LiveBallState?
    var mirrored = false

    var body: some View {
        GeometryReader { geo in
            if let s = state, let c = s.candidate, s.frameWidth > 0 {
                let k = geo.size.width / CGFloat(s.frameWidth)
                let X = { (x: Double) in mirrored ? geo.size.width - CGFloat(x) * k : CGFloat(x) * k }
                let d = CGFloat(c.diameter) * k + 12
                let color: Color = s.atRest ? .green : .yellow
                Circle().stroke(color, lineWidth: 3)
                    .frame(width: d, height: d)
                    .position(x: X(Double(c.x)), y: CGFloat(c.y) * k)
                Text(s.atRest ? String(format: "at rest %.1f s", s.restSeconds) : "ball")
                    .font(.caption.bold()).padding(3)
                    .background(.black.opacity(0.6)).foregroundStyle(color)
                    .position(x: X(Double(c.x)), y: max(10, CGFloat(c.y) * k - d / 2 - 12))
            }
        }
        .allowsHitTesting(false)
    }
}

/// Foot lines the putt readout found (labelled in feet) and the ball it is following.
struct PuttOverlay: View {
    let state: LivePuttState?
    var mirrored = false

    var body: some View {
        GeometryReader { geo in
            if let s = state, s.frameWidth > 0 {
                let k = geo.size.width / CGFloat(s.frameWidth)
                let X = { (x: Double) in mirrored ? geo.size.width - CGFloat(x) * k : CGFloat(x) * k }
                ForEach(s.lines, id: \.feet) { ln in
                    Path { p in
                        p.move(to: CGPoint(x: X(Double(ln.mark.top.x)), y: ln.mark.top.y * k))
                        p.addLine(to: CGPoint(x: X(Double(ln.mark.bottom.x)), y: ln.mark.bottom.y * k))
                    }
                    .stroke(ln.feet == 8 || ln.feet == 6 ? Color.cyan : Color.cyan.opacity(0.5), lineWidth: 2)
                    Text("\(ln.feet)'").font(.caption.bold()).padding(2)
                        .background(.black.opacity(0.6)).foregroundStyle(.cyan)
                        .position(x: X(Double(ln.mark.top.x)), y: max(10, ln.mark.top.y * k - 14))
                }
                if let c = s.ball {
                    let d = CGFloat(c.diameter) * k + 10
                    Circle().stroke(Color.orange, lineWidth: 2).frame(width: d, height: d)
                        .position(x: X(Double(c.x)), y: CGFloat(c.y) * k)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// The last putt in large type: 8'->6' time and speed at 8', both measured.
struct PuttReadout: View {
    let row: LabModel.PuttRow?
    let phase: LivePuttState.Phase?
    let gates: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            switch phase {
            case .findingLines(let n)?:
                Text("Finding foot lines \(n)/40: keep the mat clear").font(.headline)
            case .failed(let why)?:
                Text(why).font(.headline).foregroundStyle(.red)
            default:
                if let r = row {
                    HStack(alignment: .firstTextBaseline, spacing: 18) {
                        value(r.timeLabel, r.timeText)
                        value(r.speedLabel, r.speedText)
                    }
                    Text("measured").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(gates ? "Ready: putt from a ball at rest, at least 3 ft" : "Ready: putt from behind 8' past 6'")
                        .font(.headline)
                }
            }
        }
        .padding(10)
        .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 8))
        .foregroundStyle(.white)
        .padding(10)
    }

    private func value(_ name: String, _ v: String) -> some View {
        VStack(alignment: .leading) {
            Text(name).font(.caption).foregroundStyle(.white.opacity(0.7))
            Text(v).font(.system(size: 30, weight: .bold).monospacedDigit())
        }
    }
}

struct LabView: View {
    @ObservedObject var model: LabModel
    @State private var now = Date()
    @State private var drawingMat = false
    private let tick = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                CameraPreview(session: model.camera.session, mirrored: model.mirrorPreview)
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .overlay { MatRegionOverlay(region: $model.matRegion, drawing: drawingMat, mirrored: model.mirrorPreview) { drawingMat = false } }
                    .overlay { if model.showBall { BallOverlay(state: model.liveBall, mirrored: model.mirrorPreview) } }
                    .overlay { if model.puttActive { PuttOverlay(state: model.puttState, mirrored: model.mirrorPreview) } }
                    .overlay(alignment: .bottomLeading) {
                        if model.puttActive { PuttReadout(row: model.putts.first, phase: model.puttState?.phase, gates: model.timingMode == .gates) }
                    }
                    .overlay(alignment: .topLeading) {
                        if model.isRecording {
                            Label("REC \(elapsed)", systemImage: "record.circle.fill")
                                .foregroundStyle(.white).padding(6)
                                .background(.red, in: RoundedRectangle(cornerRadius: 6)).padding(10)
                        }
                    }
                Text(model.activeText).font(.callout).foregroundStyle(.secondary)
                statsRow
                Spacer(minLength: 0)
            }
            .padding()
            Divider()
            controls.frame(width: 320).padding()
        }
        .onReceive(tick) { now = $0 }
    }

    private var elapsed: String {
        guard let start = model.recordStart else { return "0.0 s" }
        return String(format: "%.1f s", now.timeIntervalSince(start))
    }

    private var stalled: Bool {
        model.isRunning && model.stats.lastFrameHostTime > 0 && hostSeconds() - model.stats.lastFrameHostTime > 0.5
    }

    private var statsRow: some View {
        HStack(spacing: 18) {
            stat("Live rate", model.isRunning ? String(format: "%.2f fps", model.stats.recentFPS) : "-")
            stat("Interval std", model.isRunning ? String(format: "%.2f ms", model.stats.recentIntervalStdMs) : "-")
            stat("Frames", "\(model.stats.framesTotal)")
            stat("Driver drops", "\(model.stats.driverDrops)")
            stat(model.matRegion == nil ? "Light (whole frame)" : "Mat light",
                 model.isRunning ? String(format: "%.0f / 255", model.stats.meanLuma) : "-")
            if model.showBall {
                stat("Ball finder", model.liveBall.map { String(format: "%.0f fps, %.0f ms", $0.analysedFPS, $0.lastAnalysisMs) } ?? "-")
            }
            if model.puttActive, let st = model.puttState?.stats {
                stat("Putt timer", String(format: "%.1f ms avg, %.0f max", st.searchMeanMs, st.searchMaxMs))
                stat("Skipped (behind)", "\(st.skipped) of \(st.frames)")
            }
            if model.tooDark {
                Text(String(format: "Too dark: needs at least %.0f", LightCheck.minimumMatLuma)).foregroundStyle(.red).bold()
            }
            if stalled { Text("No frames for 0.5 s").foregroundStyle(.red).bold() }
        }
        .font(.callout.monospacedDigit())
    }

    private func pickCalibration() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.canChooseDirectories = false
        if let root = model.repoRoot { panel.directoryURL = root.appendingPathComponent("lab/out") }
        if panel.runModal() == .OK, let url = panel.url { model.loadCalibration(url) }
    }

    private func stat(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading) {
            Text(name).font(.caption).foregroundStyle(.secondary)
            Text(value)
        }
    }

    private var controls: some View {
        Form {
            Section("Camera") {
                Picker("Camera", selection: $model.cameraID) {
                    ForEach(model.cameras) { Text($0.name).tag($0.id) }
                }
                Picker("Format", selection: $model.formatID) {
                    ForEach(model.formats) { Text("\($0.id): \($0.label)").tag($0.id) }
                }
                Picker("Frame rate", selection: $model.fps) {
                    ForEach(model.fpsOptions, id: \.self) { Text("\(Int($0)) fps").tag($0) }
                }
                HStack {
                    Button(model.isRunning ? "Restart camera" : "Start camera") { model.startCamera() }
                        .disabled(model.isStarting || model.isRecording)
                    Button("Stop") { model.stopCamera() }.disabled(!model.isRunning)
                    Button("Rescan") { model.refreshCameras() }.disabled(model.isRunning)
                }
            }
            Section("Preview") {
                Toggle("Mirror preview", isOn: $model.mirrorPreview)
                Text("Flips the picture on screen only, e.g. to match your stance. Recordings and timing are not flipped.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Ball finder") {
                Toggle("Show ball live", isOn: $model.showBall)
                Text("Checks some frames, not all (about 26 ms each in a release build). Run with `swift run -c release GrooveLab`; a debug build is much slower.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Putt readout") {
                Button("Load calibration...") { pickCalibration() }
                Text(model.calibrationURL.map { "Calibration: \($0.deletingLastPathComponent().lastPathComponent)" }
                     ?? "No calibration loaded. Use the matcal.json from a card clip at this camera position.")
                    .font(.caption).foregroundStyle(.secondary)
                Picker("Timing", selection: $model.timingMode) {
                    Text("Painted lines (8'→6')").tag(LabModel.TimingMode.paintedLines)
                    Text("Distance from start (1'→3')").tag(LabModel.TimingMode.gates)
                }
                .disabled(model.puttActive)
                if model.timingMode == .gates {
                    Picker("Ball rolls (in the preview)", selection: Binding(
                        get: { model.puttTowardRight != model.mirrorPreview },
                        set: { model.puttTowardRight = $0 != model.mirrorPreview })) {
                        Text("Left to right \u{2192}").tag(true)
                        Text("\u{2190} Right to left").tag(false)
                    }
                    .disabled(model.puttActive)
                    Text("As it moves on screen.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Picker("Leftmost foot line", selection: $model.leftmostFeet) {
                        Text("9'").tag(9)
                        Text("8'").tag(8)
                        Text("Guess").tag(0)
                    }
                }
                HStack {
                    Button(model.puttActive ? (model.timingMode == .gates ? "Restart" : "Find lines again")
                                            : "Start putt readout") { model.startPuttReadout() }
                        .disabled(model.puttBlocker != nil || model.isFinishing)
                    Button("Stop") { model.stopPuttReadout() }.disabled(!model.puttActive)
                }
                if let why = model.puttBlocker {
                    Text(why).font(.caption).foregroundStyle(.orange)
                } else {
                    Text(model.timingMode == .gates
                         ? "Times each putt from a ball at rest: 1 ft to 3 ft from where it started, any line, no paint. "
                           + "Shown 2 s after it passes 3 ft. Putts are also saved to data/live."
                         : "Start finds the foot lines (keep the mat clear ~4 s), then times each putt 2 s after it passes 6'. "
                           + "Putts are also saved to data/live.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(model.putts.prefix(8)) { p in
                    Text("\(p.when.formatted(date: .omitted, time: .standard))   \(p.timeLabel) \(p.timeText)   "
                         + "\(p.speedLabel.lowercased()) \(p.speedText)")
                        .font(.caption.monospacedDigit())
                }
            }
            Section("Mat area") {
                HStack {
                    Button(drawingMat ? "Cancel" : (model.matRegion == nil ? "Draw mat area" : "Redraw mat area")) {
                        drawingMat.toggle()
                    }
                    .disabled(!model.isRunning || model.isRecording)
                    Button("Clear") { model.matRegion = nil }.disabled(model.matRegion == nil || model.isRecording)
                }
                Text(model.matRegion == nil ? "Not set. The ball finder searches only inside this area."
                                            : "Saved for this camera. Redraw if the camera or mat moves.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Next clip") {
                TextField("Lighting", text: $model.lighting, prompt: Text("required, e.g. room"))
                TextField("Ball", text: $model.ball)
                TextField("Scene", text: $model.scene)
                Picker("Set", selection: $model.set) {
                    Text("Choose...").tag("")
                    Text("dev (build and tune)").tag("dev")
                    Text("validation (held back)").tag("validation")
                }
                TextField("Notes", text: $model.notes)
                Button {
                    model.isRecording ? model.stopRecording() : model.startRecording()
                } label: {
                    Label(model.isRecording ? "Stop recording" : "Record", systemImage: model.isRecording ? "stop.fill" : "record.circle")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .tint(model.isRecording ? .gray : .red)
                .buttonStyle(.borderedProminent)
                .disabled(!model.isRecording && model.recordBlocker != nil)
                if !model.isRecording, let why = model.recordBlocker {
                    Text(why).font(.caption).foregroundStyle(.orange)
                }
                Text("Clips go to \(model.clipsFolder.path)").font(.caption).foregroundStyle(.secondary)
            }
            if let c = model.lastClip {
                Section("Last clip") {
                    Text(c.clipID).font(.caption)
                    Text(String(format: "%d frames, %.2f s, %.2f fps", c.framesReceived, c.durationSeconds, c.meanFPS))
                    Text("Missed (by count): \(c.missedFramesByCount)   Skipped by encoder: \(c.framesSkippedByWriter)")
                        .foregroundStyle(c.missedFramesByCount + c.framesSkippedByWriter > 0 ? .red : .primary)
                    Text(String(format: "File: %.1f MB HEVC", Double(c.fileBytes) / 1_000_000))
                }
            }
            if !model.status.isEmpty {
                Text(model.status).font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
