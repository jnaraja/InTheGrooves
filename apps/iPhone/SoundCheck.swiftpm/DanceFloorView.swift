import GrooveCore
import SwiftUI

/// Milestone 10: Dance Floor, the putting screen. Shows each putt's measured ball speed (at the 1 ft gate) and an
/// estimated roll distance on a green of the chosen speed (GrooveCore RollEstimate), plus the Tracklist.
/// Uses the Milestone 9 readout unchanged; setup (lens, calibration, recording) stays in Sound Check.
struct DanceFloorPanel: View {
    @ObservedObject var model: SoundCheckModel
    @ObservedObject var putt: PuttLabModel
    let openSoundCheck: () -> Void
    @State private var startWhenCameraRuns = false
    /// Camera view turn (degrees), display only: shared with the preview (ContentView).
    @AppStorage("previewRotation") private var previewRotation = 0
    @AppStorage("undulationSlopeMap") private var showMap = true
    @AppStorage("undulationFlowDots") private var showDots = true
    @AppStorage("green3D") private var use3D = false
    @AppStorage("contourBoost") private var contourBoost = false
    @AppStorage("physicsDebug") private var physicsDebug = false

    /// Only runs that passed the 1 ft gate with a measured speed: retrieving the ball and false runs stay off the screen
    /// (they are still in the putt log).
    private var played: [PhonePuttRow] { putt.putts.filter { $0.speedMps != nil } }

    var body: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Dance Floor").font(.title2.bold())
                Spacer()
                Button("Sound Check", action: openSoundCheck).font(.callout)
            }

            lastPutt
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))

            HStack {
                Button(putt.readoutOn ? "Stop" : "Start") { toggle() }
                    .buttonStyle(.borderedProminent)
                    .tint(putt.readoutOn ? .red : .accentColor)
                    .disabled(putt.cal == nil || putt.calibrating || model.isFinishing)
                Spacer()
                Button("Flip direction") { putt.towardRight.toggle() }
                    .buttonStyle(.bordered)
            }
            Button {
                previewRotation = (previewRotation + 90) % 360
            } label: {
                Label("Turn camera view (until your feet are at the bottom)", systemImage: "rotate.right")
                    .font(.callout)
            }
            .buttonStyle(.bordered)
            if putt.cal == nil {
                Text("Not calibrated yet: open Sound Check, record a card clip and calibrate from it.")
                    .font(.caption).foregroundStyle(.orange)
            } else if !putt.readoutOn {
                Text("Putt the way the yellow arrow points. Flip it if it points against your putts.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text(putt.ballSeen ? "Ball seen" : "No ball").font(.caption.bold())
                    .foregroundStyle(putt.ballSeen ? .green : .orange)
            }

            Stepper(value: $putt.stimpFt, in: 6...15, step: 0.5) {
                Text(String(format: "Green speed: Stimp %.1f", putt.stimpFt))
            }
            Picker("Mode", selection: $putt.greenMode) {
                Text("Flat").tag(GreenMode.flat)
                Text("Undulation").tag(GreenMode.undulation)
            }
            .pickerStyle(.segmented)
            if putt.greenMode == .undulation {
                HStack {
                    Picker("Slopes", selection: $putt.severity) {
                        Text("Gentle").tag(GreenSurface.Severity.gentle)
                        Text("Medium").tag(GreenSurface.Severity.medium)
                        Text("Severe").tag(GreenSurface.Severity.severe)
                    }
                    .pickerStyle(.segmented)
                    Button("New green") { putt.newGreen() }.buttonStyle(.bordered)
                }
                HStack {
                    Toggle("Slope colours", isOn: $showMap)
                    Toggle("Rolling dots", isOn: $showDots)
                    Toggle("3D green (test)", isOn: $use3D)
                    if use3D { Toggle("Exaggerate contours ×3 (display only)", isOn: $contourBoost) }
                    Toggle("Physics debug", isOn: $physicsDebug)
                }
                .font(.callout)
                Text("Tap the green to aim. The ball starts on your aim (the camera measures speed, not the start line).")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Stepper(value: $putt.targetFt, in: 3...20, step: 0.5) {
                    Text(String(format: putt.greenMode == .undulation ? "Hole: %.1f ft" : "Target: %.1f ft", putt.targetFt)).bold()
                }
                Button("New") { putt.newTarget() }.buttonStyle(.bordered)
            }
            HStack {
                Text("Score \(putt.game.score)").bold()
                Text("· \(putt.game.putts) putts").foregroundStyle(.secondary)
                Spacer()
                Text("Groove \(putt.game.streak) (best \(putt.game.bestStreak))")
                Button("Reset") { putt.resetGame() }.font(.caption)
            }
            .font(.callout.monospacedDigit())
            HStack {
                Toggle("Sounds", isOn: $putt.soundsOn).font(.callout)
                Button("Test sound") { putt.testSound() }.font(.caption).buttonStyle(.bordered)
            }
            if !putt.soundTestText.isEmpty {
                Text(putt.soundTestText).font(.caption2).foregroundStyle(.secondary)
            }
            Toggle("Ready ping (ball set, ready to putt)", isOn: $putt.readySoundOn).font(.callout)
                .disabled(!putt.soundsOn)

            Text("Tracklist").font(.headline)
            if played.isEmpty {
                Text("No putts yet").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(played) { p in
                HStack {
                    Text(p.when, style: .time).font(.caption2).foregroundStyle(.secondary)
                    Spacer()
                    Text(p.tier?.name ?? "").font(.caption).foregroundStyle(color(p.tier))
                    Text(rollText(p)).font(.callout.monospacedDigit().bold())
                    Text(speedText(p)).font(.caption.monospacedDigit()).frame(width: 68, alignment: .trailing)
                }
                Divider()
            }

            if !model.status.isEmpty && !putt.readoutOn {
                Text(model.status).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        }
        .frame(width: 360)
        .onChange(of: model.isRunning) { _, running in
            guard running, startWhenCameraRuns else { return }
            startWhenCameraRuns = false
            startReadout()
        }
    }

    @ViewBuilder private var lastPutt: some View {
        if let p = played.first {
            VStack(alignment: .leading, spacing: 4) {
                if let tier = p.tier {
                    Text(tier.name).font(.title.bold()).foregroundStyle(color(tier))
                }
                if let v = p.speedMps {
                    HStack(alignment: .firstTextBaseline) {
                        Text(rollText(p)).font(.system(size: 48, weight: .bold).monospacedDigit())
                        if p.undulation {
                            Text(p.holed ? "in the cup" : String(format: "from the hole (%.1f ft putt)", p.targetFt ?? 0))
                                .font(.callout.monospacedDigit())
                        } else if let m = p.missFt, let t = p.targetFt {
                            Text(abs(m) < 0.05 ? String(format: "on the %.1f ft target", t)
                                 : String(format: "%.1f ft %@ of %.1f", abs(m), m > 0 ? "past" : "short", t))
                                .font(.callout.monospacedDigit())
                        }
                    }
                    Text(p.undulation ? String(format: "simulated on a Stimp %.1f sloped green, from the measured speed", p.stimpAtPutt ?? putt.stimpFt)
                         : String(format: "roll on a Stimp %.1f green · estimated", p.stimpAtPutt ?? putt.stimpFt)).font(.caption)
                    Text(String(format: "%.2f mph ball speed at 1 ft · measured", v * RollEstimate.mphPerMps))
                        .font(.title3.monospacedDigit())
                }
                if let t = p.timeS {
                    Text(String(format: "1'→3' %.3f s · measured", t)).font(.caption.monospacedDigit())
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text("Ready when you are").font(.title3.bold())
                Text("Set a target. Each putt is scored by how close its estimated roll ends to it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// Estimated roll from the start (ft): from the speed at 3 ft when measured, else at 1 ft (RollEstimate).
    private func feet(_ p: PhonePuttRow) -> Double? {
        RollEstimate.distanceFromStartM(speedAtFirstMps: p.speedMps, speedAtSecondMps: p.speed3Mps,
                                        deceleration: RollEstimate.deceleration(stimpFt: putt.stimpFt))
            .map { $0 / RollEstimate.metersPerFoot }
    }

    /// The estimate made when the putt was scored (green speed then set), so the screen matches the score.
    private func rollText(_ p: PhonePuttRow) -> String {
        if p.undulation { return p.holed ? "Holed" : p.fromHoleFt.map { String(format: "%.1f ft", $0) } ?? "–" }
        return (p.estimateFt ?? feet(p)).map { String(format: "%.1f ft", $0) } ?? "–"
    }

    private func color(_ t: GrooveTier?) -> Color {
        switch t {
        case .perfectPitch: return .green
        case .inThePocket: return .mint
        case .onBeat: return .yellow
        case .offBeat: return .orange
        case nil: return .secondary
        }
    }

    private func speedText(_ p: PhonePuttRow) -> String {
        p.speedMps.map { String(format: "%.2f mph", $0 * RollEstimate.mphPerMps) } ?? ""
    }

    private func toggle() {
        if putt.readoutOn {
            putt.stop(camera: model.camera)
        } else if model.isRunning {
            startReadout()
        } else {
            startWhenCameraRuns = true
            model.startCamera()
        }
    }

    private func startReadout() {
        if let m = putt.start(camera: model.camera, stats: { [weak model] in model?.lastStats }) { model.status = m }
    }
}
