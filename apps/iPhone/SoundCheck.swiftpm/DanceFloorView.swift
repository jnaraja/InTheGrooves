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

    @AppStorage("foldGreen") private var openGreen = true
    @AppStorage("foldView") private var openView = true
    @AppStorage("foldSound") private var openSound = false
    @AppStorage("foldCamera") private var openCamera = false

    /// Only runs that passed the 1 ft gate with a measured speed: retrieving the ball and false runs stay off the screen
    /// (they are still in the putt log).
    private var played: [PhonePuttRow] { putt.putts.filter { $0.speedMps != nil } }
    private var undulation: Bool { putt.greenMode == .undulation }
    private var courseMode: Bool { putt.greenMode == .course }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                header
                session
                nowPlaying
                if courseMode { courseCard } else { scoreboard }
                if !courseMode { GrooveCard {
                    VStack(spacing: 12) {
                        ValueStepper(title: undulation ? "Hole" : "Target", value: String(format: "%.1f ft", putt.targetFt),
                                     minus: { putt.targetFt = max(3, putt.targetFt - 0.5) },
                                     plus: { putt.targetFt = min(20, putt.targetFt + 0.5) })
                        PillButton(title: undulation ? "New hole distance" : "New target", icon: "shuffle") { putt.newTarget() }
                    }
                } }
                FoldSection(title: "Green", icon: "flag.fill", open: $openGreen) { greenControls }.id("green")
                if putt.sloped { FoldSection(title: "View", icon: "eye.fill", open: $openView) { viewControls } }
                FoldSection(title: "Sound", icon: "speaker.wave.2.fill", open: $openSound) { soundControls }
                FoldSection(title: "Camera", icon: "camera.fill", open: $openCamera) { cameraControls }
                tracklist.id("tracklist")
                if !model.status.isEmpty && !putt.readoutOn {
                    Text(model.status).font(.caption2).foregroundStyle(Groove.dim)
                }
            }
            .padding(14)
        }
        .onAppear {
            // Simulator only, for screenshots (no touch there): `-panelScroll green|tracklist` scrolls the panel down.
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
        .environment(\.colorScheme, .dark)
        .onChange(of: model.isRunning) { _, running in
            guard running, startWhenCameraRuns else { return }
            startWhenCameraRuns = false
            startReadout()
        }
    }

    // MARK: parts

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "record.circle.fill").font(.title2).foregroundStyle(Groove.gradient)
            VStack(alignment: .leading, spacing: 0) {
                Text("Dance Floor").font(.system(.title2, design: .rounded).weight(.heavy))
                Text("Any setup. Same groove.").font(.caption2).foregroundStyle(Groove.dim)
            }
            Spacer()
            Button(action: openSoundCheck) {
                Label("Setup", systemImage: "slider.horizontal.3").font(.caption.weight(.bold))
                    .padding(.horizontal, 12).frame(height: 32)
                    .background(Color.white.opacity(0.1), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Sound Check: lens, calibration, recording, logs")
        }
    }

    /// Status line and the big Start / Stop button.
    private var session: some View {
        let s = status
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle().fill(s.color).frame(width: 9, height: 9)
                    .shadow(color: s.color.opacity(0.8), radius: 4)
                Text(s.text).font(.subheadline.weight(.semibold))
                Spacer()
            }
            if putt.cal == nil {
                Text("Open Setup, record a card clip and calibrate from it.").font(.caption).foregroundStyle(Groove.dim)
            }
            Button { toggle() } label: {
                Label(putt.readoutOn ? "Stop" : "Start putting", systemImage: putt.readoutOn ? "stop.fill" : "play.fill")
                    .font(.headline.weight(.heavy))
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .foregroundStyle(putt.readoutOn ? .white : .black)
                    .background {
                        Capsule().fill(putt.readoutOn ? AnyShapeStyle(Color(red: 0.9, green: 0.2, blue: 0.3))
                                       : AnyShapeStyle(Groove.gradient))
                    }
                    .opacity(startDisabled ? 0.35 : 1)
            }
            .buttonStyle(.plain)
            .disabled(startDisabled)
        }
    }

    private var startDisabled: Bool { putt.cal == nil || putt.calibrating || model.isFinishing }

    private var status: (text: String, color: Color) {
        if putt.cal == nil { return ("Not calibrated yet", Groove.warn) }
        if !putt.readoutOn { return ("Ready to start", Groove.dim) }
        if courseMode && putt.course.waitingForReady { return ("Tap Ready to putt", Groove.warn) }
        if courseMode && putt.course.holeComplete { return ("Hole complete", Groove.ready) }
        if putt.sloped, putt.lifecyclePhase != .ready, putt.lifecyclePhase != .rearming {
            return ("Putt in play", Color(red: 0.35, green: 0.9, blue: 0.95))
        }
        return putt.ballSeen ? ("Ball set · putt away", Groove.ready) : ("Looking for the ball", Groove.warn)
    }

    /// The last putt, big.
    @ViewBuilder private var nowPlaying: some View {
        GrooveCard(padding: 14) {
            if let p = played.first {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        GrooveLabel(text: "Last putt")
                        Spacer()
                        if let tier = p.tier {
                            Text(tier.name).font(.caption.weight(.heavy)).foregroundStyle(.black)
                                .padding(.horizontal, 10).padding(.vertical, 4)
                                .background(Groove.tierColor(tier), in: Capsule())
                        }
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(rollText(p)).font(.system(size: 46, weight: .heavy, design: .rounded).monospacedDigit())
                            .foregroundStyle(Groove.tierColor(p.tier))
                            .lineLimit(1).minimumScaleFactor(0.6)
                        Text(subline(p)).font(.callout.weight(.semibold).monospacedDigit()).foregroundStyle(Groove.dim)
                            .lineLimit(2)
                    }
                    HStack(spacing: 6) {
                        SourceTag(text: p.undulation ? "simulated" : "estimated")
                        Text(String(format: "on a Stimp %.1f green", p.stimpAtPutt ?? putt.stimpFt)).font(.caption2)
                            .foregroundStyle(Groove.dim)
                    }
                    Divider().overlay(Groove.line)
                    HStack(spacing: 16) {
                        if let v = p.speedMps { metric(String(format: "%.2f", v * RollEstimate.mphPerMps), "mph at 1 ft") }
                        if let t = p.timeS { metric(String(format: "%.3f s", t), "1 ft → 3 ft") }
                        Spacer()
                        SourceTag(text: p.pathFrom == "demo" ? "demo, not measured" : "measured")
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    GrooveLabel(text: "Last putt")
                    Text("Ready when you are").font(.system(.title3, design: .rounded).weight(.bold))
                    Text(undulation ? "Tap the green to aim, then putt. Closer to the hole scores more."
                         : "Set a target. Each putt is scored by how close its roll ends to it.")
                        .font(.caption).foregroundStyle(Groove.dim)
                }
            }
        }
    }

    private func metric(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.system(.headline, design: .rounded).weight(.bold).monospacedDigit())
            Text(label).font(.caption2).foregroundStyle(Groove.dim)
        }
    }

    private func subline(_ p: PhonePuttRow) -> String {
        if p.undulation {
            return p.holed ? "in the cup" : String(format: "from the hole\n%.1f ft putt", p.targetFt ?? 0)
        }
        if let m = p.missFt, let t = p.targetFt {
            return abs(m) < 0.05 ? String(format: "on the %.1f ft target", t)
                : String(format: "%.1f ft %@\nof %.1f ft", abs(m), m > 0 ? "past" : "short", t)
        }
        return ""
    }

    private var scoreboard: some View {
        HStack(spacing: 8) {
            StatTile(title: "Score", value: "\(putt.game.score)")
            StatTile(title: "Groove", value: "\(putt.game.streak)", sub: "best \(putt.game.bestStreak)")
            StatTile(title: "Putts", value: "\(putt.game.putts)")
            Button { putt.resetGame() } label: {
                Image(systemName: "arrow.counterclockwise").font(.subheadline.weight(.bold))
                    .frame(width: 36, height: 36).background(Color.white.opacity(0.1), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Reset score")
        }
    }

    private var greenControls: some View {
        VStack(spacing: 10) {
            GrooveSegments(options: [(GreenMode.flat, "Flat"), (GreenMode.undulation, "Undulation"), (GreenMode.course, "Course")],
                           selection: $putt.greenMode)
            if courseMode {
                Text(String(format: "Green speed: Stimp %.1f (set by the hole)", putt.puttStimpFt))
                    .font(.caption).foregroundStyle(Groove.dim).frame(maxWidth: .infinity, alignment: .leading)
            }
            if undulation {
                GrooveSegments(options: [(GreenSurface.Severity.gentle, "Gentle"), (.medium, "Medium"), (.severe, "Severe")],
                               selection: $putt.severity)
                PillButton(title: "New green", icon: "wand.and.stars") { putt.newGreen() }
            }
            if !courseMode {
                ValueStepper(title: "Green speed", value: String(format: "Stimp %.1f", putt.stimpFt),
                             minus: { putt.stimpFt = max(6, putt.stimpFt - 0.5) },
                             plus: { putt.stimpFt = min(15, putt.stimpFt + 0.5) })
            }
        }
    }

    /// Course mode (C2): the hole, the stroke, distance and rise to the cup, aim fine-tuning, Ready and Undo.
    @ViewBuilder private var courseCard: some View {
        let c = putt.course
        GrooveCard(padding: 14) {
            if let r = c.round, let h = c.hole {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        GrooveLabel(text: "\(r.course.name) · Hole \(r.holeIndex + 1) of \(r.course.holes.count)")
                        Spacer()
                        Text("Par \(h.par)").font(.caption.weight(.heavy)).foregroundStyle(.black)
                            .padding(.horizontal, 10).padding(.vertical, 4).background(Groove.gradient, in: Capsule())
                    }
                    Text(h.name).font(.system(.title2, design: .rounded).weight(.heavy))
                    if c.multiplayer {
                        if let p = c.player, !c.holeComplete {
                            HStack(spacing: 6) {
                                BallDot(color: r.players[p].color, size: 12)
                                Text("\(r.players[p].name) to putt").font(.subheadline.weight(.bold))
                            }
                        }
                        // Standings over finished holes: place, name, total, against par.
                        VStack(spacing: 4) {
                            ForEach(r.standings, id: \.player) { st in
                                HStack(spacing: 6) {
                                    Text(st.tied ? "T\(st.place)" : "\(st.place)").font(.caption.weight(.heavy).monospacedDigit())
                                        .foregroundStyle(Groove.dim).frame(width: 24, alignment: .leading)
                                    BallDot(color: r.players[st.player].color, size: 10)
                                    Text(r.players[st.player].name).font(.caption.weight(.semibold)).lineLimit(1)
                                    Spacer()
                                    Text(r.completedHoles == 0 ? "–" : "\(st.total)  \(CourseGate.toParText(st.toPar))")
                                        .font(.caption.weight(.bold).monospacedDigit())
                                }
                            }
                        }
                        .padding(8)
                        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    if !c.holeComplete {
                        HStack(spacing: 8) {
                            StatTile(title: "Stroke", value: "\(c.strokeNumber)")
                            StatTile(title: "To the cup", value: String(format: "%.1f ft", c.distanceFt))
                            StatTile(title: c.elevationIn >= 0 ? "Uphill" : "Downhill", value: String(format: "%.0f in", abs(c.elevationIn)))
                        }
                    }
                    if let n = c.lastNote { Text(n).font(.subheadline.weight(.semibold)) }
                    if c.waitingForReady {
                        Button { putt.courseReady() } label: {
                            Label("Ready", systemImage: "play.fill").font(.headline.weight(.heavy))
                                .frame(maxWidth: .infinity, minHeight: 46).foregroundStyle(.black)
                                .background(Groove.gradient, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    } else if !c.holeComplete {
                        aimTuner
                    }
                    HStack(spacing: 8) {
                        PillButton(title: "Undo last putt", icon: "arrow.uturn.backward") { putt.courseUndo() }
                            .disabled(!putt.canCourseUndo).opacity(putt.canCourseUndo ? 1 : 0.4)
                        PillButton(title: "New round", icon: "square.grid.2x2") { confirmNewRound = true }
                    }
                    Text("Putt straight down your mat; the aim on screen sets the start line on the green.")
                        .font(.caption2).foregroundStyle(Groove.dim)
                }
            } else {
                CoursePicker(putt: putt)
            }
        }
        .confirmationDialog("End this round and choose a new one?", isPresented: $confirmNewRound, titleVisibility: .visible) {
            Button("End round", role: .destructive) { putt.courseQuit() }
        }
    }

    @State private var confirmNewRound = false

    /// Aim: tap the green, or nudge here (0.5 degrees a tap), or back to straight at the cup.
    private var aimTuner: some View {
        HStack(spacing: 8) {
            nudge("chevron.left") { putt.aimRad = max(putt.aimRad - 0.5 * .pi / 180, -.pi / 4) }
            VStack(spacing: 0) {
                GrooveLabel(text: "Aim")
                Text(aimLabel).font(.system(.subheadline, design: .rounded).weight(.bold).monospacedDigit())
            }
            .frame(maxWidth: .infinity)
            .onTapGesture { putt.aimRad = 0 }
            nudge("chevron.right") { putt.aimRad = min(putt.aimRad + 0.5 * .pi / 180, .pi / 4) }
        }
    }

    private var aimLabel: String {
        let deg = putt.aimRad * 180 / .pi
        if abs(deg) < 0.25 { return "at the cup" }
        let inches = putt.puttTargetFt * tan(putt.aimRad) * 12
        return String(format: "%.1f° · %.0f in %@", abs(deg), abs(inches), deg > 0 ? "right" : "left")
    }

    private func nudge(_ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.subheadline.weight(.heavy)).frame(width: 40, height: 40)
                .foregroundStyle(.white).background(Color.white.opacity(0.1), in: Circle())
        }
        .buttonStyle(.plain)
    }

    private var viewControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ChipToggle(title: "Slope colours", icon: "paintpalette.fill", isOn: $showMap)
                ChipToggle(title: "Rolling dots", icon: "circle.dotted", isOn: $showDots)
                ChipToggle(title: "3D green", icon: "cube.fill", isOn: $use3D)
                if use3D { ChipToggle(title: "Contours ×3", icon: "mountain.2.fill", isOn: $contourBoost) }
                ChipToggle(title: "Physics debug", icon: "waveform.path.ecg", isOn: $physicsDebug)
            }
            Text("The ball starts on your aim: the camera measures speed, not the start line." + (use3D ? " Contours ×3 is display only." : ""))
                .font(.caption2).foregroundStyle(Groove.dim)
        }
    }

    private var soundControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ChipToggle(title: "Sounds", icon: "music.note", isOn: $putt.soundsOn)
                ChipToggle(title: "Ready ping", icon: "bell.fill", isOn: $putt.readySoundOn)
                    .disabled(!putt.soundsOn).opacity(putt.soundsOn ? 1 : 0.4)
            }
            PillButton(title: "Test sound", icon: "speaker.wave.3.fill") { putt.testSound() }
            if !putt.soundTestText.isEmpty {
                Text(putt.soundTestText).font(.caption2).foregroundStyle(Groove.dim)
            }
            Text("Ready ping: a soft chime when the ball is set and the app will take your putt.")
                .font(.caption2).foregroundStyle(Groove.dim)
        }
    }

    private var cameraControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                PillButton(title: "Flip direction", icon: "arrow.left.arrow.right") { putt.towardRight.toggle() }
                PillButton(title: "Turn view", icon: "rotate.right") { previewRotation = (previewRotation + 90) % 360 }
            }
            Text("Putt the way the yellow arrow on the camera view points; flip it if it points against your putts. Turn the view until your feet are at the bottom.")
                .font(.caption2).foregroundStyle(Groove.dim)
        }
    }

    private var tracklist: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "music.note.list").font(.footnote.weight(.bold)).foregroundStyle(Groove.gradient).frame(width: 18)
                GrooveLabel(text: "Tracklist")
                Spacer()
                if !played.isEmpty { Text(played.count == 1 ? "1 putt" : "\(played.count) putts").font(.caption2).foregroundStyle(Groove.dim) }
            }
            if played.isEmpty {
                Text("Your putts show up here, newest first.").font(.caption).foregroundStyle(Groove.dim)
            }
            ForEach(Array(played.enumerated()), id: \.element.id) { i, p in
                HStack(spacing: 10) {
                    Text("\(played.count - i)").font(.caption.monospacedDigit().weight(.bold)).foregroundStyle(Groove.dim)
                        .frame(width: 22, alignment: .trailing)
                    RoundedRectangle(cornerRadius: 2).fill(Groove.tierColor(p.tier)).frame(width: 4, height: 30)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(p.tier?.name ?? "–").font(.subheadline.weight(.semibold))
                        Text(p.when, style: .time).font(.caption2).foregroundStyle(Groove.dim)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(rollText(p)).font(.system(.subheadline, design: .rounded).weight(.bold).monospacedDigit())
                        Text(speedText(p)).font(.caption2.monospacedDigit()).foregroundStyle(Groove.dim)
                    }
                }
                .padding(.vertical, 6).padding(.horizontal, 8)
                .background(i == 0 ? Color.white.opacity(0.06) : .clear, in: RoundedRectangle(cornerRadius: 10))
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
