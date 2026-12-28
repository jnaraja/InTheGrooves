import AVFoundation
import GrooveCore
import SwiftUI

@main
struct SoundCheckApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

struct ContentView: View {
    @StateObject private var model = SoundCheckModel()
    @StateObject private var putt = PuttLabModel()
    @AppStorage("showDanceFloor") private var danceFloor = true
    /// Dance Floor: the camera fills the big area instead of the green (tap the small preview to swap).
    @State private var cameraBig = false
    /// Dance Floor: the right-hand panel hidden, so the green fills the screen (remembered).
    @AppStorage("danceFloorPanelHidden") private var panelHidden = false
    /// Camera view turn (degrees) and mirror, display only: set once so the golfer's feet are at the bottom.
    @AppStorage("previewRotation") private var previewRotation = 0
    @AppStorage("previewMirrored") private var previewMirrored = false

    private var smallPreview: Bool { danceFloor && !cameraBig }
    /// A quarter-turned view is taller than wide: the small window follows.
    private var previewTall: Bool { previewRotation % 180 == 90 }
    /// Simulator only (no camera there; the small preview is an empty black box): `-hideCameraPreview YES` hides it
    /// for screen recordings. Always false on a phone.
    #if targetEnvironment(simulator)
    private let hidePreview = UserDefaults.standard.bool(forKey: "hideCameraPreview")
    #else
    private let hidePreview = false
    #endif

    var body: some View {
        HStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                if danceFloor {
                    if putt.greenMode == .undulation { UndulationView(putt: putt, live: putt.live) }
                    else { GreenView(putt: putt, live: putt.live) }
                }
                // One preview, always at this place in the view tree (only its size changes), so the camera's
                // preview layer is never rebuilt.
                CameraPreview(session: model.camera.session, device: model.device,
                              arrowTowardRight: putt.cal == nil ? nil : putt.towardRight,
                              arrowY: putt.matArea.map { CGFloat(Double($0.y) + Double($0.height) / 2) / 1080 } ?? 0.5,
                              rotation: previewRotation, mirrored: previewMirrored,
                              spot: putt.readoutOn ? putt.ballSpot : nil)
                    .background(Color.black)
                    .frame(maxWidth: smallPreview ? (previewTall ? 108 : 192) : .infinity,
                           maxHeight: smallPreview ? (previewTall ? 192 : 108) : .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: smallPreview ? 8 : 0))
                    .overlay { if smallPreview { RoundedRectangle(cornerRadius: 8).stroke(.white.opacity(0.6), lineWidth: 1) } }
                    // Big camera view: its buttons go bottom right, clear of "Hide panel" (top right of this area).
                    .overlay(alignment: smallPreview ? .topTrailing : .bottomTrailing) {
                        HStack(spacing: 6) {
                            if !smallPreview {
                                // Turn and mirror the view until your feet are at the bottom (display only).
                                Button { previewRotation = (previewRotation + 90) % 360 } label: {
                                    Label("Rotate", systemImage: "rotate.right").font(.caption.bold())
                                }
                                Button { previewMirrored.toggle() } label: {
                                    Label("Mirror", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                                        .font(.caption.bold())
                                }
                            }
                            if danceFloor {
                                Button { cameraBig.toggle() } label: {
                                    Label(cameraBig ? "Green" : "Camera", systemImage: cameraBig ? "flag.fill" : "camera.fill")
                                        .font(.caption.bold())
                                }
                            }
                        }
                        .buttonStyle(.borderedProminent).tint(.black.opacity(0.55))
                        .padding(6)
                    }
                    .padding(smallPreview ? 10 : 0)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .opacity(hidePreview && smallPreview ? 0 : 1)
                    .allowsHitTesting(!(hidePreview && smallPreview))
                if model.isRunning && !danceFloor {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(String(format: "%.2f fps", model.liveFPS)).font(.title3.monospacedDigit().bold())
                        Text(String(format: "camera set to %.0f fps", model.setFPS))
                            .font(.caption.bold()).foregroundStyle(abs(model.setFPS - model.fps) > 0.5 ? .red : .green)
                        Text("camera drops \(model.liveDrops)  light \(Int(model.liveLuma))").font(.caption.monospacedDigit())
                        if model.liveDrops > 0 { Text("drops: \(model.dropReasons)").font(.caption.monospacedDigit()) }
                        if putt.readoutOn && !putt.readoutText.isEmpty { Text(putt.readoutText).font(.caption2.monospacedDigit()) }
                        if !model.exposureText.isEmpty { Text(model.exposureText).font(.caption.monospacedDigit()) }
                        if model.isRecording {
                            Text(String(format: "REC %.0f s", model.recordSeconds)).font(.caption.bold()).foregroundStyle(.red)
                        }
                        if putt.readoutOn {
                            Text(putt.ballSeen ? "ball seen" : "no ball").font(.caption.bold())
                                .foregroundStyle(putt.ballSeen ? .green : .orange)
                            if let p = putt.putts.first {
                                Text("1'→3' \(p.timeText)").font(.title2.monospacedDigit().bold())
                                Text("speed at 1' \(p.speedText)  (measured)").font(.caption.monospacedDigit())
                            }
                        }
                    }
                    .padding(6).background(.black.opacity(0.6)).foregroundStyle(.white).padding(8)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topTrailing) {
                if danceFloor {
                    Button {
                        withAnimation(.easeInOut(duration: 0.25)) { panelHidden.toggle() }
                    } label: {
                        Label(panelHidden ? "Show panel" : "Hide panel",
                              systemImage: panelHidden ? "sidebar.right" : "arrow.up.left.and.arrow.down.right")
                            .font(.caption.bold())
                    }
                    .buttonStyle(.borderedProminent).tint(.black.opacity(0.55))
                    .padding(10)
                }
            }

            if danceFloor {
                if !panelHidden {
                    DanceFloorPanel(model: model, putt: putt) { danceFloor = false }
                        .transition(.move(edge: .trailing))
                }
            } else {
            Form {
                Button("← Dance Floor") { danceFloor = true }
                Section("Camera") {
                    Picker("Lens", selection: $model.deviceID) {
                        ForEach(model.devices, id: \.uniqueID) { d in Text(d.localizedName).tag(Optional(d.uniqueID)) }
                    }
                    Picker("Size", selection: $model.size) {
                        ForEach(model.sizes, id: \.key) { s in Text(s.label).tag(s.key) }
                    }
                    .onChange(of: model.size) { _, _ in model.sizeChanged() }
                    Picker("Rate", selection: $model.fps) {
                        ForEach(model.ratesForSize, id: \.self) { r in Text("\(Int(r)) fps").tag(r) }
                    }
                    HStack {
                        Button(model.isRunning ? "Restart camera" : "Start camera") { model.startCamera() }
                        Spacer()
                        Button("Stop", role: .destructive) { model.stopCamera() }.disabled(!model.isRunning)
                    }
                    .buttonStyle(.borderless)
                    Toggle("Lock focus & exposure", isOn: $model.lockFocusExposure).disabled(!model.isRunning)
                    if let u = model.formatListURL {
                        ShareLink(item: u) { Label("Share format list", systemImage: "list.bullet") }
                    } else {
                        Button("Make format list") { model.formatListURL = model.formatReport() }
                            .disabled(model.devices.isEmpty)
                    }
                }
                .disabled(model.isRecording)

                Section("Test clip") {
                    TextField("Scene name", text: $model.scene).textInputAutocapitalization(.never).disabled(model.isRecording)
                    Button(model.isRecording ? "Stop recording" : "Record") {
                        model.isRecording ? model.stopRecording() : model.startRecording()
                    }
                    .disabled(!model.isRunning || model.isFinishing)
                    .foregroundStyle(model.isRecording ? .red : .accentColor)
                    Text("Phone temperature: \(model.thermal)").font(.caption).foregroundStyle(.secondary)
                }

                Section("Putt readout (1'→3')") {
                    Text(putt.calText).font(.caption)
                    if let lens = putt.calibrationLens {
                        Text("Calibrated on: \(lens.name)").font(.caption.bold())
                            .foregroundStyle(lens.id == model.deviceID ? .green : .red)
                    }
                    if !putt.calProgress.isEmpty { Text(putt.calProgress).font(.caption.monospacedDigit()) }
                    Button("Flip direction") { putt.towardRight.toggle() }
                    Text("Putt the way the yellow arrow on the preview points. If it points against your putts, tap Flip direction.")
                        .font(.caption)
                    .disabled(putt.readoutOn)
                    Button(putt.readoutOn ? "Stop readout" : "Start readout") {
                        if putt.readoutOn { putt.stop(camera: model.camera) }
                        else if let m = putt.start(camera: model.camera, stats: { [weak model] in model?.lastStats }) { model.status = m }
                    }
                    .disabled(!model.isRunning || putt.cal == nil || putt.calibrating)
                    if putt.readoutOn && !putt.readoutText.isEmpty { Text(putt.readoutText).font(.caption2.monospacedDigit()) }
                    ForEach(putt.putts) { p in
                        HStack {
                            Text(p.when, style: .time).font(.caption2)
                            Spacer()
                            Text("\(p.timeText)  \(p.speedText)").font(.caption.monospacedDigit())
                        }
                    }
                    if let u = putt.logURL, FileManager.default.fileExists(atPath: u.path) {
                        ShareLink(item: u) { Label("Share putt log", systemImage: "square.and.arrow.up") }.font(.caption)
                    }
                    if let u = putt.calibrationFile, FileManager.default.fileExists(atPath: u.path) {
                        ShareLink(item: u) { Label("Share calibration", systemImage: "square.and.arrow.up") }.font(.caption)
                    }
                }

                Section("Status") {
                    Text(model.status).font(.caption)
                    if let u = model.cameraLogURL {
                        ShareLink(item: u) { Label("Share camera log", systemImage: "square.and.arrow.up") }.font(.caption)
                    }
                    ShareLink(items: model.allLogs) { Label("Share all logs (every session)", systemImage: "square.and.arrow.up") }
                        .font(.caption)
                }

                Section("Clips (send to the Mac's data/clips)") {
                    if model.clips.isEmpty { Text("None yet").foregroundStyle(.secondary) }
                    ForEach(model.clips) { c in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.summary.clipID).font(.caption.bold())
                            Text(String(format: "%dx%d, %.2f fps (set %.0f), %d frames, %d missed, %d camera drops, %d encoder skips, %.0f MB",
                                        c.summary.width, c.summary.height, c.summary.meanFPS, c.summary.nominalFPS,
                                        c.summary.framesWritten, c.summary.missedFramesByCount, c.summary.driverDrops,
                                        c.summary.framesSkippedByWriter, Double(c.summary.fileBytes) / 1e6))
                                .font(.caption2.monospacedDigit())
                            HStack {
                                ShareLink(items: c.files) { Label("Share (AirDrop)", systemImage: "square.and.arrow.up") }
                                Spacer()
                                Button("Calibrate from this card clip") { putt.calibrate(from: c) }
                                    .disabled(putt.calibrating || model.isRecording)
                            }
                            .font(.caption).buttonStyle(.borderless)
                        }
                        .swipeActions { Button("Delete", role: .destructive) { model.delete(c) } }
                    }
                }

                Section("About") {
                    Text("Card reading uses the AprilTag library (v3.4.5, BSD 2-Clause), APRIL Robotics Laboratory, University of Michigan.")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(width: 360)
            }
        }
        .ignoresSafeArea(edges: .vertical)
        .task {
            model.readoutDiag = { [weak putt] in putt?.diag() ?? ("", "") }
            model.beforeCameraChange = { [weak putt, weak model] in
                guard let putt, let model, putt.readoutOn else { return }
                putt.stop(camera: model.camera)
            }
            await model.onAppear()
        }
        .onReceive(putt.$matArea) { model.matRegion = $0 }
    }
}
