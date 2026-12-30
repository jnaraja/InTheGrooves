import GrooveCore
import SwiftUI

/// Setup (Sound Check): camera, calibration from a card clip, clips, readout test, logs. Same controls as the old form,
/// in the Dance Floor's look (2026-12-28, Jonathan: "apply the same to the setup page").
struct SetupPanel: View {
    @ObservedObject var model: SoundCheckModel
    @ObservedObject var putt: PuttLabModel
    let back: () -> Void
    @AppStorage("foldSetupReadout") private var openReadout = false
    @AppStorage("foldSetupLogs") private var openLogs = false
    @AppStorage("foldSetupAbout") private var openAbout = false
    @State private var clipToDelete: ClipRow?

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                header
                camera
                calibration.id("calibration")
                clips.id("clips")
                FoldSection(title: "Readout test", icon: "stopwatch.fill", open: $openReadout) { readoutTest }
                FoldSection(title: "Status & logs", icon: "doc.text.fill", open: $openLogs) { logs }
                FoldSection(title: "About", icon: "info.circle.fill", open: $openAbout) {
                    Text("Card reading uses the AprilTag library (v3.4.5, BSD 2-Clause), APRIL Robotics Laboratory, University of Michigan.")
                        .font(.caption2).foregroundStyle(Groove.dim)
                }
            }
            .padding(14)
        }
        .onAppear {
            // Simulator only, for screenshots: `-panelScroll calibration|clips` scrolls the page down.
            #if targetEnvironment(simulator)
            if let id = UserDefaults.standard.string(forKey: "panelScroll") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { proxy.scrollTo(id, anchor: .top) }
            }
            #endif
        }
        }
        .frame(width: 360)
        .background(Groove.bg)
        .foregroundStyle(.white)
        .tint(Color(red: 1, green: 0.7, blue: 0.25))
        .environment(\.colorScheme, .dark)
        .confirmationDialog("Delete this clip?", isPresented: Binding(get: { clipToDelete != nil }, set: { if !$0 { clipToDelete = nil } }),
                            titleVisibility: .visible, presenting: clipToDelete) { c in
            Button("Delete \(c.summary.clipID)", role: .destructive) { model.delete(c) }
        }
    }

    // MARK: parts

    private var header: some View {
        HStack(spacing: 8) {
            Button(action: back) {
                Label("Dance Floor", systemImage: "chevron.left").font(.caption.weight(.bold))
                    .padding(.horizontal, 12).frame(height: 32)
                    .background(Color.white.opacity(0.1), in: Capsule())
            }
            .buttonStyle(.plain)
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                Text("Setup").font(.system(.title2, design: .rounded).weight(.heavy))
                Text("Sound Check").font(.caption2).foregroundStyle(Groove.dim)
            }
            Image(systemName: "slider.horizontal.3").font(.title2).foregroundStyle(Groove.gradient)
        }
    }

    private var camera: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("Camera", "camera.fill")
            GrooveCard {
                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Circle().fill(model.isRunning ? Groove.ready : Groove.dim).frame(width: 9, height: 9)
                            .shadow(color: model.isRunning ? Groove.ready.opacity(0.8) : .clear, radius: 4)
                        Text(model.isRunning ? String(format: "Running · %.0f fps", model.liveFPS) : "Camera off")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                        Spacer()
                    }
                    menuRow("Lens") {
                        Picker("Lens", selection: $model.deviceID) {
                            ForEach(model.devices, id: \.uniqueID) { d in Text(d.localizedName).tag(Optional(d.uniqueID)) }
                        }
                    }
                    menuRow("Size") {
                        Picker("Size", selection: $model.size) {
                            ForEach(model.sizes, id: \.key) { s in Text(s.label).tag(s.key) }
                        }
                        .onChange(of: model.size) { _, _ in model.sizeChanged() }
                    }
                    menuRow("Rate") {
                        Picker("Rate", selection: $model.fps) {
                            ForEach(model.ratesForSize, id: \.self) { r in Text("\(Int(r)) fps").tag(r) }
                        }
                    }
                    HStack(spacing: 8) {
                        bigButton(model.isRunning ? "Restart" : "Start camera", model.isRunning ? "arrow.clockwise" : "play.fill",
                                  gradient: !model.isRunning) { model.startCamera() }
                        if model.isRunning {
                            bigButton("Stop", "stop.fill", gradient: false) { model.stopCamera() }
                        }
                    }
                    ChipToggle(title: "Lock focus & exposure", icon: "lock.fill", isOn: $model.lockFocusExposure)
                        .disabled(!model.isRunning).opacity(model.isRunning ? 1 : 0.4)
                    if let u = model.formatListURL {
                        ShareLink(item: u) { pill("Share format list", "list.bullet") }.buttonStyle(.plain)
                    } else {
                        PillButton(title: "Make format list", icon: "list.bullet") { model.formatListURL = model.formatReport() }
                            .disabled(model.devices.isEmpty)
                    }
                }
            }
            .disabled(model.isRecording)
        }
    }

    private var calibration: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("Calibration", "viewfinder")
            GrooveCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Circle().fill(putt.cal == nil ? Groove.warn : Groove.ready).frame(width: 9, height: 9)
                        Text(putt.cal == nil ? "Not calibrated" : "Calibrated").font(.subheadline.weight(.semibold))
                        Spacer()
                        if let lens = putt.calibrationLens {
                            Text(lens.name).font(.caption2.weight(.bold))
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .foregroundStyle(lens.id == model.deviceID ? Groove.ready : Color.red)
                                .overlay(Capsule().stroke(lens.id == model.deviceID ? Groove.ready : Color.red, lineWidth: 1))
                        }
                    }
                    Text(putt.calText).font(.caption).foregroundStyle(Groove.dim)
                    if !putt.calProgress.isEmpty {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text(putt.calProgress).font(.caption.monospacedDigit())
                        }
                    }
                    Divider().overlay(Groove.line)
                    step(1, "Start the camera at the rate you will putt at.")
                    step(2, "Record a card clip: slide the card end to end along the mat.")
                    step(3, "Tap Calibrate on that clip below.")
                    TextField("Clip name (e.g. card)", text: $model.scene)
                        .textInputAutocapitalization(.never)
                        .padding(.horizontal, 12).frame(height: 38)
                        .background(Color.white.opacity(0.08), in: Capsule())
                        .disabled(model.isRecording)
                    Button { model.isRecording ? model.stopRecording() : model.startRecording() } label: {
                        Label(model.isRecording ? String(format: "Stop recording · %.0f s", model.recordSeconds) : "Record clip",
                              systemImage: model.isRecording ? "stop.fill" : "record.circle")
                            .font(.headline.weight(.heavy)).frame(maxWidth: .infinity, minHeight: 46)
                            .foregroundStyle(.white)
                            .background(Color(red: 0.9, green: 0.2, blue: 0.3).opacity(model.isRecording ? 1 : 0.85), in: Capsule())
                            .opacity(!model.isRunning || model.isFinishing ? 0.35 : 1)
                    }
                    .buttonStyle(.plain)
                    .disabled(!model.isRunning || model.isFinishing)
                    Text("Phone temperature: \(model.thermal)").font(.caption2).foregroundStyle(Groove.dim)
                }
            }
        }
    }

    private var clips: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                sectionTitle("Clips", "film.stack.fill")
                Spacer()
                Text("AirDrop to the Mac's data/clips").font(.caption2).foregroundStyle(Groove.dim)
            }
            if model.clips.isEmpty {
                Text("No clips yet.").font(.caption).foregroundStyle(Groove.dim)
            }
            ForEach(model.clips) { c in
                GrooveCard(padding: 10) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(c.summary.clipID).font(.caption.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
                            Spacer()
                            Button { clipToDelete = c } label: {
                                Image(systemName: "trash").font(.caption.weight(.bold)).foregroundStyle(Groove.dim)
                                    .frame(width: 28, height: 28)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Delete clip")
                        }
                        Text(String(format: "%dx%d · %.2f fps (set %.0f) · %d frames · %.0f MB",
                                    c.summary.width, c.summary.height, c.summary.meanFPS, c.summary.nominalFPS,
                                    c.summary.framesWritten, Double(c.summary.fileBytes) / 1e6))
                            .font(.caption2.monospacedDigit()).foregroundStyle(Groove.dim)
                        let bad = c.summary.missedFramesByCount + c.summary.driverDrops + c.summary.framesSkippedByWriter
                        Text(String(format: "%d missed · %d camera drops · %d encoder skips", c.summary.missedFramesByCount,
                                    c.summary.driverDrops, c.summary.framesSkippedByWriter))
                            .font(.caption2.monospacedDigit()).foregroundStyle(bad == 0 ? Groove.ready : Groove.warn)
                        HStack(spacing: 8) {
                            ShareLink(items: c.files) { pill("Share", "square.and.arrow.up") }.buttonStyle(.plain)
                            Button { putt.calibrate(from: c) } label: {
                                Label("Calibrate", systemImage: "viewfinder").font(.caption.weight(.bold))
                                    .frame(maxWidth: .infinity, minHeight: 34).foregroundStyle(.black)
                                    .background(Groove.gradient, in: Capsule())
                                    .opacity(putt.calibrating || model.isRecording ? 0.35 : 1)
                            }
                            .buttonStyle(.plain)
                            .disabled(putt.calibrating || model.isRecording)
                        }
                    }
                }
            }
        }
    }

    private var readoutTest: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Putt the way the yellow arrow on the camera view points. If it points against your putts, flip it.")
                .font(.caption2).foregroundStyle(Groove.dim)
            HStack(spacing: 8) {
                PillButton(title: "Flip direction", icon: "arrow.left.arrow.right") { putt.towardRight.toggle() }
                    .disabled(putt.readoutOn).opacity(putt.readoutOn ? 0.4 : 1)
                bigButton(putt.readoutOn ? "Stop readout" : "Start readout", putt.readoutOn ? "stop.fill" : "stopwatch",
                          gradient: !putt.readoutOn) {
                    if putt.readoutOn { putt.stop(camera: model.camera) }
                    else if let m = putt.start(camera: model.camera, stats: { [weak model] in model?.lastStats }) { model.status = m }
                }
                .disabled(!model.isRunning || putt.cal == nil || putt.calibrating)
                .opacity(!model.isRunning || putt.cal == nil || putt.calibrating ? 0.35 : 1)
            }
            if putt.readoutOn && !putt.readoutText.isEmpty {
                Text(putt.readoutText).font(.caption2.monospacedDigit()).foregroundStyle(Groove.dim)
            }
            ForEach(putt.putts) { p in
                HStack {
                    Text(p.when, style: .time).font(.caption2).foregroundStyle(Groove.dim)
                    Spacer()
                    Text("\(p.timeText)  \(p.speedText)").font(.caption.monospacedDigit())
                }
            }
            HStack(spacing: 8) {
                if let u = putt.logURL, FileManager.default.fileExists(atPath: u.path) {
                    ShareLink(item: u) { pill("Putt log", "square.and.arrow.up") }.buttonStyle(.plain)
                }
                if let u = putt.calibrationFile, FileManager.default.fileExists(atPath: u.path) {
                    ShareLink(item: u) { pill("Calibration", "square.and.arrow.up") }.buttonStyle(.plain)
                }
            }
        }
    }

    private var logs: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !model.status.isEmpty { Text(model.status).font(.caption).foregroundStyle(Groove.dim) }
            HStack(spacing: 8) {
                if let u = model.cameraLogURL {
                    ShareLink(item: u) { pill("Camera log", "square.and.arrow.up") }.buttonStyle(.plain)
                }
                ShareLink(items: model.allLogs) { pill("All logs", "square.and.arrow.up") }.buttonStyle(.plain)
            }
        }
    }

    // MARK: pieces

    private func sectionTitle(_ t: String, _ icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.footnote.weight(.bold)).foregroundStyle(Groove.gradient).frame(width: 18)
            GrooveLabel(text: t)
        }
    }

    private func menuRow<P: View>(_ title: String, @ViewBuilder _ picker: () -> P) -> some View {
        HStack {
            GrooveLabel(text: title)
            Spacer()
            if model.devices.isEmpty {
                Text("no camera found").font(.caption).foregroundStyle(Groove.dim).padding(.trailing, 10)
            } else {
                picker().pickerStyle(.menu).labelsHidden()
            }
        }
        .padding(.leading, 12).padding(.trailing, 4).frame(minHeight: 38)
        .background(Color.white.opacity(0.06), in: Capsule())
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(n)").font(.caption2.weight(.heavy)).foregroundStyle(.black)
                .frame(width: 18, height: 18).background(Groove.gradient, in: Circle())
            Text(text).font(.caption)
        }
    }

    private func pill(_ title: String, _ icon: String) -> some View {
        Label(title, systemImage: icon).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 34)
            .foregroundStyle(.white)
            .background(Color.white.opacity(0.1), in: Capsule())
    }

    private func bigButton(_ title: String, _ icon: String, gradient: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.subheadline.weight(.heavy))
                .frame(maxWidth: .infinity, minHeight: 40)
                .foregroundStyle(gradient ? .black : .white)
                .background {
                    Capsule().fill(gradient ? AnyShapeStyle(Groove.gradient) : AnyShapeStyle(Color.white.opacity(0.12)))
                }
        }
        .buttonStyle(.plain)
    }
}
