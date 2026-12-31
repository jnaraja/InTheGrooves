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
    /// The small camera window steps aside during the celebration and while the round picker or the Round complete
    /// card is open (it covered their buttons).
    private var previewSteppedAside: Bool {
        putt.celebrating || (putt.greenMode == .course && (putt.course.finished || putt.course.round == nil))
    }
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
                    if putt.sloped { UndulationView(putt: putt, live: putt.live) }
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
                    // The small window also steps aside during the made-putt celebration (it covered the text);
                    // only its opacity changes, so the camera's preview layer stays as it is.
                    .opacity(smallPreview && (hidePreview || previewSteppedAside) ? 0 : 1)
                    .animation(.easeInOut(duration: 0.3), value: previewSteppedAside)
                    .allowsHitTesting(!(smallPreview && (hidePreview || previewSteppedAside)))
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
                    .padding(10)
                    .background(Groove.bg.opacity(0.8), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Groove.line, lineWidth: 1))
                    .foregroundStyle(.white).padding(10)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topTrailing) {
                if danceFloor && !putt.celebrating {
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
                    // During the made-putt celebration the panel slides away so the floor fills the screen, then comes
                    // back as it was. It stays in the view tree (only moved), so nothing in it is reset.
                    DanceFloorPanel(model: model, putt: putt) { danceFloor = false }
                        .frame(width: putt.celebrating ? 0 : nil, alignment: .leading)
                        .offset(x: putt.celebrating ? 400 : 0)
                        .animation(.easeInOut(duration: 0.35), value: putt.celebrating)
                        .transition(.move(edge: .trailing))
                }
            } else {
            SetupPanel(model: model, putt: putt) { danceFloor = true }
            }
        }
        .ignoresSafeArea(edges: .vertical)
        .background(Groove.bg.ignoresSafeArea())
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
