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

    /// Only runs that passed the 1 ft gate with a measured speed: retrieving the ball and false runs stay off the screen
    /// (they are still in the putt log).
    private var played: [PhonePuttRow] { putt.putts.filter { $0.speedMps != nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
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
                    .disabled(putt.readoutOn)
            }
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

            Text("Tracklist").font(.headline)
            if played.isEmpty {
                Text("No putts yet").font(.caption).foregroundStyle(.secondary)
            }
            List(played) { p in
                HStack {
                    Text(p.when, style: .time).font(.caption2).foregroundStyle(.secondary)
                    Spacer()
                    Text(rollText(p)).font(.callout.monospacedDigit().bold())
                    Text(speedText(p)).font(.caption.monospacedDigit()).frame(width: 72, alignment: .trailing)
                }
            }
            .listStyle(.plain)

            if !model.status.isEmpty && !putt.readoutOn {
                Text(model.status).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(12)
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
                if let v = p.speedMps {
                    Text(String(format: "%.1f ft", feet(p) ?? 0)).font(.system(size: 56, weight: .bold).monospacedDigit())
                    Text(String(format: "roll on a Stimp %.1f green · estimated", putt.stimpFt)).font(.caption)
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
                Text("Each putt shows its ball speed and how far it would roll on the green speed below.")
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

    private func rollText(_ p: PhonePuttRow) -> String {
        feet(p).map { String(format: "%.1f ft", $0) } ?? "–"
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
