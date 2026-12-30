import SwiftUI
import UIKit

/// "Saturday Floor" made-putt celebration (approved 2026-12-29): a 70s dance floor of saturated tiles around the cup,
/// the mirror ball lowering in as a normal flag fades out. Every colour, time and size in one place, to tune.
/// Display only: tracking, ball and cup physics are untouched.
enum SaturdayFloor {
    // MARK: colours
    static let amber = UIColor(hex: 0xffb21a)
    static let orange = UIColor(hex: 0xff5a1f)
    static let magenta = UIColor(hex: 0xe0218a)
    static let purple = UIColor(hex: 0x7a2cc9)
    /// Tile colours: each tile has a slot (0...3); on every beat the slots move one colour on.
    static let tileColors = [amber, orange, magenta, purple]
    /// Cream: the flash on the ring that is lighting up, and the text.
    static let cream = UIColor(hex: 0xffe7b0)
    /// A tile not lit yet: its colour at this brightness.
    static let unlitBrightness: CGFloat = 0.18
    /// The normal flag (classic yellow) and how much the beams show.
    static let flagColor = UIColor(red: 1.0, green: 0.86, blue: 0.1, alpha: 1)
    static let beamOpacity: Float = 0.14

    // MARK: sizes (metres)
    /// Square tiles (1 ft) out to this distance from the cup; the cup's own tile is left open.
    static let tileSize = 0.3048
    static let floorRadius = 1.25
    static let tileGap = 0.012
    /// Tiles lie this far above the green (they follow its slope).
    static let tileLift = 0.004
    /// Mirror ball: where it hangs above the cup, and where it starts before lowering in.
    static let ballHangM: Float = 0.36
    static let ballStartM: Float = 1.6
    /// Celebration camera: how high it looks down (degrees), how much of the view's width the floor fills, and the
    /// share of the view's height kept free below the floor for "In the groove!".
    static let cameraElevationDeg = 48.0
    static let widthFill = 0.9
    static let textRoom = 0.2

    // MARK: timing (seconds after the ball drops)
    static let fadeIn = 0.35
    static let holdUntil = 4.1
    static let fadeOut = 0.9
    static var length: Double { holdUntil + fadeOut }
    /// The mirror ball lowers over this long.
    static let ballLowerS = 0.7
    /// Rings light outward from the cup over this long; each ring flashes cream this long as it lights.
    static let sweepS = 0.6
    static let flashS = 0.12
    /// Colour swap: once a beat (100 BPM), never faster.
    static let beatS = 0.6

    static func smooth(_ x: Double) -> Double { let t = min(max(x, 0), 1); return t * t * (3 - 2 * t) }
    /// 0 -> 1 -> 0: in over `fadeIn`, held, out over `fadeOut` from `holdUntil`.
    static func level(_ e: Double) -> Double {
        guard e >= 0 else { return 0 }
        return smooth(e / fadeIn) * (1 - smooth((e - holdUntil) / fadeOut))
    }
    /// The mirror ball: 0 up high, 1 hanging over the cup (back up during the fade out).
    static func ballLower(_ e: Double) -> Double {
        guard e >= 0 else { return 0 }
        return smooth(e / ballLowerS) * (1 - smooth((e - holdUntil) / fadeOut))
    }
    /// When ring `k` (1 = next to the cup) of `n` lights up.
    static func ringLightsAt(_ k: Int, of n: Int) -> Double { n <= 1 ? 0 : sweepS * Double(k - 1) / Double(n - 1) }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
                  blue: CGFloat(hex & 0xff) / 255, alpha: 1)
    }
    func scaled(_ k: CGFloat) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return UIColor(red: r * k, green: g * k, blue: b * k, alpha: a)
    }
}
