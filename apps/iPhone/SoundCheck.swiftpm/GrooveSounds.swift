import AVFoundation
import GrooveCore

/// Milestone 11: short sounds for each putt's result, synthesized in code (no audio files). Plays through its own
/// AVAudioEngine; the audio session mixes with other audio and plays with the ring/silent switch on silent.
/// No microphone: the camera session has no audio input, so recordings stay silent.
final class GrooveSounds {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let readyPlayer = AVAudioPlayerNode()     // its own node: the ping never cuts a result sound short
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    private var buffers: [GrooveTier: AVAudioPCMBuffer] = [:]
    private var streakBuffer: AVAudioPCMBuffer?
    private var cupBuffer: AVAudioPCMBuffer?
    private var readyBuffer: AVAudioPCMBuffer?
    private var started: Bool { engine.isRunning }

    init() {
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.attach(readyPlayer)
        engine.connect(readyPlayer, to: engine.mainMixerNode, format: format)
        // Notes as (MIDI note, start s, length s). C major for the good results, a low dull note for a miss.
        buffers[.perfectPitch] = make([(72, 0, 0.18), (76, 0.09, 0.18), (79, 0.18, 0.18), (84, 0.27, 0.45)])
        buffers[.inThePocket] = make([(72, 0, 0.2), (79, 0.12, 0.4)])
        buffers[.onBeat] = make([(72, 0, 0.35)])
        buffers[.offBeat] = make([(43, 0, 0.35)], bright: false)
        streakBuffer = make([(84, 0, 0.12), (88, 0.08, 0.12), (91, 0.16, 0.3)])
        cupBuffer = makeCup()
        // Ready ping: two soft high notes, a fifth apart (G6 then D7), quieter than the results.
        readyBuffer = make([(91, 0, 0.12), (98, 0.08, 0.22)], gain: 0.15)
        // iOS stops the engine on its own (audio route change such as Bluetooth glasses or headphones connecting,
        // a call, Siri, another app taking the audio). It used to stay stopped: every later sound was silent
        // (no sound on the phone, 2026-12-28). Each sound now restarts it if needed; these restart it early.
        let nc = NotificationCenter.default
        nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            self?.restart()
        }
        nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            if raw == AVAudioSession.InterruptionType.ended.rawValue { self?.restart() }
        }
        nc.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            self?.restart()
        }
    }

    /// Where sound goes right now (e.g. "Speaker", or the name of Bluetooth glasses or headphones).
    static var outputName: String {
        AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portName).joined(separator: ", ")
    }

    /// The test button: the ready ping then the Perfect Pitch chord. False if the sound engine would not start.
    @discardableResult func playTest() -> Bool {
        startIfNeeded()
        guard started else { return false }
        if let b = readyBuffer { readyPlayer.scheduleBuffer(b, at: nil, options: .interrupts) }
        if let b = buffers[.perfectPitch] { player.scheduleBuffer(b, at: nil, options: .interrupts) }
        return true
    }

    private func restart() {
        guard hasStarted else { return }      // only once something has played; the first sound starts it
        if !engine.isRunning { startIfNeeded() }
    }
    private var hasStarted = false
    /// The last reason the sound engine would not start (shown by the test button).
    private(set) var lastError: String?

    /// The ball is set and the app will take a putt.
    func playReady() {
        startIfNeeded()
        guard started, let b = readyBuffer else { return }
        readyPlayer.scheduleBuffer(b, at: nil, options: .interrupts)
    }

    /// The ball dropping into the cup (CupSound: clack, hollow cup ring, shrinking bounces, settle).
    func playCup() {
        startIfNeeded()
        guard started, let b = cupBuffer else { return }
        player.scheduleBuffer(b, at: nil, options: .interrupts)
    }

    private func makeCup() -> AVAudioPCMBuffer {
        let samples = CupSound.samples(sampleRate: format.sampleRate)
        let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))!
        buf.frameLength = AVAudioFrameCount(samples.count)
        let out = buf.floatChannelData![0]
        for i in samples.indices { out[i] = samples[i] }
        return buf
    }

    private func startIfNeeded() {
        guard !engine.isRunning else { return }
        hasStarted = true
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? s.setActive(true)
        engine.prepare()
        do { try engine.start(); player.play(); readyPlayer.play() } catch { lastError = error.localizedDescription }
    }

    /// The result sound; with `streak` >= 3 a short sparkle follows.
    func play(_ tier: GrooveTier, streak: Int, after cup: Bool = false) {
        startIfNeeded()
        guard started, let b = buffers[tier] else { return }
        player.scheduleBuffer(b, at: nil, options: cup ? [] : .interrupts)  // after the cup knock, not over it
        if streak >= 3, let s = streakBuffer { player.scheduleBuffer(s, at: nil) }
    }

    private func make(_ notes: [(Int, Double, Double)], bright: Bool = true, gain: Double = 0.25) -> AVAudioPCMBuffer {
        let sr = format.sampleRate
        let total = notes.map { $0.1 + $0.2 }.max() ?? 0.1
        let n = AVAudioFrameCount(total * sr) + 1
        let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: n)!
        buf.frameLength = n
        let out = buf.floatChannelData![0]
        for i in 0..<Int(n) { out[i] = 0 }
        for (midi, start, len) in notes {
            let f = 440 * pow(2, Double(midi - 69) / 12)
            let i0 = Int(start * sr), count = Int(len * sr)
            for k in 0..<count where i0 + k < Int(n) {
                let t = Double(k) / sr
                let env = min(1, t / 0.005) * exp(-t * 6 / len)           // quick attack, decay
                var v = sin(2 * .pi * f * t)
                if bright { v += 0.3 * sin(4 * .pi * f * t) + 0.12 * sin(6 * .pi * f * t) }
                out[i0 + k] += Float(gain * env * v)
            }
        }
        return buf
    }
}
