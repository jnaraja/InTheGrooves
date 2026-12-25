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

    var body: some View {
        HStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                CameraPreview(session: model.camera.session, device: model.device)
                    .background(Color.black)
                if model.isRunning {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(String(format: "%.2f fps", model.liveFPS)).font(.title3.monospacedDigit().bold())
                        Text(String(format: "camera set to %.0f fps", model.setFPS))
                            .font(.caption.bold()).foregroundStyle(abs(model.setFPS - model.fps) > 0.5 ? .red : .green)
                        Text("camera drops \(model.liveDrops)  light \(Int(model.liveLuma))").font(.caption.monospacedDigit())
                        if !model.exposureText.isEmpty { Text(model.exposureText).font(.caption.monospacedDigit()) }
                        if model.isRecording {
                            Text(String(format: "REC %.0f s", model.recordSeconds)).font(.caption.bold()).foregroundStyle(.red)
                        }
                    }
                    .padding(6).background(.black.opacity(0.6)).foregroundStyle(.white).padding(8)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Form {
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
                    ShareLink(item: model.formatReport()) { Label("Share format list", systemImage: "list.bullet") }
                        .disabled(model.devices.isEmpty)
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

                Section("Status") {
                    Text(model.status).font(.caption)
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
                            ShareLink(items: c.files) { Label("Share (AirDrop)", systemImage: "square.and.arrow.up") }
                                .font(.caption)
                        }
                        .swipeActions { Button("Delete", role: .destructive) { model.delete(c) } }
                    }
                }
            }
            .frame(width: 360)
        }
        .ignoresSafeArea(edges: .vertical)
        .task { await model.onAppear() }
    }
}
