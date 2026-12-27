import Foundation

/// The sound of a ball dropping into the cup, synthesized in code (no audio file is shipped).
/// Matched to a reference recording Jonathan supplied (data/clips, "Golf Ball Falling into Hole", 7 drops measured
/// 2026-12-26; the recording itself is not used in the app):
/// - no energy below 200 Hz; ~60% in 200-500 Hz, ~25% in 0.5-1 kHz, a little contact noise at 2-4 kHz;
/// - the same cup tones in every drop: ~365, 445, 533 Hz, and ~790 / 900 Hz;
/// - short, woody knocks: each tone dies at ~40-110 per second (gone in 10-25 ms);
/// - not a tidy bounce: 10-20 uneven hits over 0.6-1 s as the ball rattles round the cup, the first the loudest and
///   often a second about 0.05 s later at half level.
/// (Before: a modelled bounce with a 790 Hz ring, "too high pitched and tinny"; then a low 150-360 Hz thunk.)
/// Pure Swift (Foundation only), so the Mac can render it to a WAV for listening: lab/cup_sound_wav.sh.
enum CupSound {
    static func samples(sampleRate sr: Double = 44100) -> [Float] {
        let total = 1.0
        var out = [Float](repeating: 0, count: Int(total * sr))
        var seed: UInt32 = 0x9E3779B9
        func rand() -> Double { seed = seed &* 1664525 &+ 1013904223; return Double(seed >> 8) / Double(1 << 24) }
        func noise() -> Double { rand() * 2 - 1 }

        // Hits: the drop, a second knock ~0.05 s later, then an uneven rattle fading out by ~0.85 s.
        var hits: [(Double, Double)] = [(0, 1.0), (0.048, 0.5)]
        var t = 0.048
        while true {
            t += 0.03 + 0.08 * rand()
            if t > 0.85 { break }
            hits.append((t, (0.15 + 0.45 * rand()) * (1 - t / 0.95)))
        }

        // Cup tones (Hz, level, decay per second), as measured.
        let modes: [(Double, Double, Double)] = [(365, 0.8, 95), (446, 1.0, 50), (533, 0.8, 50),
                                                 (790, 0.33, 55), (900, 0.30, 55), (1250, 0.22, 70), (1700, 0.12, 80)]
        for (start, strength) in hits {
            let i0 = Int(start * sr)
            let jitter = 1 + 0.03 * noise()       // each knock lands a little differently
            // Contact noise kept to ~2-4 kHz: a high-pass then two low-passes.
            var lpA = 0.0, lpB = 0.0, lpC = 0.0
            let aHi = 1 - exp(-2 * .pi * 1800 / sr), aLo = 1 - exp(-2 * .pi * 4200 / sr)
            for k in 0..<Int(0.12 * sr) where i0 + k < out.count {
                let tt = Double(k) / sr
                var s = 0.0
                for (f, a, d) in modes { s += a * sin(2 * .pi * f * jitter * tt) * exp(-tt * d) }
                let n = noise()
                lpA += aHi * (n - lpA)            // below 1.8 kHz
                lpB += aLo * ((n - lpA) - lpB)    // what is above 1.8 kHz, then below 4.2 kHz
                lpC += aLo * (lpB - lpC)          // a second low-pass: little left above 4 kHz
                let click = lpC * exp(-tt * 120)
                out[i0 + k] += Float(0.32 * strength * (s + 2.6 * click))
            }
        }

        // Keep it below clipping.
        let peak = out.map { abs($0) }.max() ?? 1
        if peak > 0.9 { let k = 0.9 / peak; for i in out.indices { out[i] *= k } }
        return out
    }
}
