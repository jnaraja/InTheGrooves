import Foundation

/// The sound of a ball dropping into a plastic cup, synthesized from how it happens (no recording):
/// - the ball falls ~4 in (cup depth) and hits the plastic bottom at ~1.4 m/s: a sharp clack;
/// - each hit rings the cup: a hollow tone from the air column (a 108 mm x 102 mm tube closed at the bottom, quarter
///   wave ~343 / (4 x (0.102 + 0.6 x 0.054)) ~ 790 Hz) and a few higher plastic shell tones;
/// - the ball bounces: each bounce keeps ~half its speed (restitution 0.5, a guess for a ball on hard plastic), so the
///   gaps shrink (0.14 s, 0.07 s, ...) and the clacks get quieter;
/// - a short, soft rattle as it settles.
/// Pure Swift (Foundation only), so the Mac can render it to a WAV for listening: lab/cup_sound_wav.sh.
enum CupSound {
    static func samples(sampleRate sr: Double = 44100) -> [Float] {
        let total = 0.7
        var out = [Float](repeating: 0, count: Int(total * sr))
        var seed: UInt32 = 0x9E3779B9
        func noise() -> Double { seed = seed &* 1664525 &+ 1013904223; return Double(seed >> 8) / Double(1 << 24) * 2 - 1 }

        // Impact times and strengths from the bounce physics.
        let g = 9.81, e = 0.5
        var v = (2 * g * 0.102).squareRoot()     // speed at the bottom after a 4 in fall
        var t = 0.0
        var hits: [(Double, Double)] = []
        while v > 0.05 && t < total - 0.1 {
            hits.append((t, v / 1.414))
            v *= e
            t += 2 * v / g
        }

        // One hit: (frequency Hz, level, decay 1/s). Deep version (Jonathan, 2026-12-26: the first was "too high pitched
        // and tinny"): a cup set in the ground is damped by the soil, so a low thunk leads; the air-column tone
        // (~790 Hz) is kept faint; the bright plastic tones above 2 kHz are gone.
        // Weighted to ~200-400 Hz: iPhone speakers play little below ~200 Hz, so a lower thunk would vanish there.
        let modes: [(Double, Double, Double)] = [(150, 0.45, 22), (220, 0.75, 26), (360, 0.40, 38),
                                                 (790, 0.12, 45), (1250, 0.05, 70)]
        for (start, strength) in hits {
            let i0 = Int(start * sr)
            let jitter = 1 + 0.02 * noise()      // each bounce lands a little differently
            var lp = 0.0                          // contact noise through a gentle low-pass (~800 Hz): a knock, not a tick
            let alpha = 1 - exp(-2 * .pi * 800 / sr)
            for k in 0..<Int(0.3 * sr) where i0 + k < out.count {
                let tt = Double(k) / sr
                var s = 0.0
                for (f, a, d) in modes { s += a * sin(2 * .pi * f * jitter * tt) * exp(-tt * d) }
                lp += alpha * (noise() - lp)
                let knock = lp * exp(-tt * 250)
                out[i0 + k] += Float(0.5 * strength * (s + 1.2 * knock))
            }
        }

        // Settle: tiny clicks at random spacing, fading out.
        let settle = (hits.last?.0 ?? 0) + 0.03
        var ts = settle
        while ts < min(settle + 0.18, total - 0.05) {
            let level = 0.06 * (1 - (ts - settle) / 0.18)
            let i0 = Int(ts * sr)
            for k in 0..<Int(0.03 * sr) where i0 + k < out.count {
                let tt = Double(k) / sr
                out[i0 + k] += Float(level * (0.4 * noise() * exp(-tt * 1200) + 0.8 * sin(2 * .pi * 240 * tt) * exp(-tt * 60)))
            }
            ts += 0.012 + 0.02 * abs(noise())
        }

        // Keep it below clipping.
        let peak = out.map { abs($0) }.max() ?? 1
        if peak > 0.9 { let k = 0.9 / peak; for i in out.indices { out[i] *= k } }
        return out
    }
}
