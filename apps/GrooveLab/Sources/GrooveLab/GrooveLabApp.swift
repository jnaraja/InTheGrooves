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

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspect
        layer.backgroundColor = NSColor.black.cgColor
        view.layer = layer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

struct LabView: View {
    @ObservedObject var model: LabModel
    @State private var now = Date()
    private let tick = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                CameraPreview(session: model.camera.session)
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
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
            if stalled { Text("No frames for 0.5 s").foregroundStyle(.red).bold() }
        }
        .font(.callout.monospacedDigit())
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
            Section("Next clip") {
                TextField("Lighting", text: $model.lighting)
                TextField("Ball", text: $model.ball)
                TextField("Scene", text: $model.scene)
                Picker("Set", selection: $model.set) {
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
                .disabled(!model.isRunning || model.isFinishing)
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
