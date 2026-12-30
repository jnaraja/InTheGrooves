import SwiftUI
import UIKit

/// "Saturday Floor" made-putt celebration (approved 2026-12-29; restyled 2026-12-30 to Jonathan's picture: a big
/// glowing floor in a dark burgundy room): a 70s dance floor of saturated tiles around the cup,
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
    static let beamOpacity: Float = 0.06

    /// Tile centres: each tile colour mixed this far toward cream (the soft glow in the middle of a tile).
    static let glowMix: CGFloat = 0.45
    /// The dark scene: sky from the top down to the horizon, then the ground and the gaps between tiles.
    static let skyTop = UIColor(hex: 0x2a0d18)
    static let skyHorizon = UIColor(hex: 0x6b1c2c)
    static let groundColor = UIColor(hex: 0x140609)

    // MARK: sizes (metres)
    /// Square 1 ft tiles in a square floor, `floorHalfTiles` tiles from the cup each way; the cup sits where four
    /// tiles meet. The bright middle of a tile is `glowFrac` of its width.
    static let tileSize = 0.3048
    static let floorHalfTiles = 9
    static let tileGap = 0.03
    static let glowFrac = 0.6
    /// Heights above the green (everything follows its slope): the dark ground cover, then the tiles on top.
    static let coverLift = 0.015
    static let tileLift = 0.03
    /// The dark ground and burgundy sky reach this far from the cup (everything beyond is hidden).
    static let veilRadius: Float = 14
    /// How far from the cup the beams land.
    static let beamReach = 1.25
    /// Mirror ball: its size (1.5x the old 0.14 m), where it hangs above the cup (high in the view, as in the picture)
    /// and where it starts, above the top of the view, before lowering in on its string.
    static let ballRadiusM = 0.21
    static let ballHangM: Float = 0.78
    static let ballStartM: Float = 2.0
    /// The string goes up to this height above the cup (out of view).
    static let cordTopM: Float = 5.0
    /// Facets: this share are coloured (the tile colours and white), the rest three shades of silver. All glow
    /// (unlit); on each beat the shades and colours move on one, so the ball twinkles in time.
    static let facetColorShare = 0.3
    static let silvers = [UIColor(white: 0.97, alpha: 1), UIColor(white: 0.72, alpha: 1), UIColor(white: 0.42, alpha: 1)]
    /// Beams: soft cones from the ball to the floor around the cup; how many, how wide where they land.
    static let beamCount = 12
    static let beamFootM = 0.24
    /// Celebration camera, as heights on the screen (-1 bottom, +1 top): the horizon, the floor's far edge and its
    /// near edge. Below the near edge is the strip for "In the groove!".
    static let horizonY = 0.59
    static let farEdgeY = 0.27
    static let nearEdgeY = -0.70
    /// The text strip, as a share of the view's height from the bottom.
    static var textStrip: Double { (1 + nearEdgeY) / 2 }

    // MARK: timing (seconds after the ball drops)
    static let fadeIn = 0.35
    static let holdUntil = 4.1
    static let fadeOut = 0.9
    static var length: Double { holdUntil + fadeOut }
    /// The mirror ball lowers over this long.
    static let ballLowerS = 0.7
    /// Rings light outward from the cup over this long; each ring flashes cream this long as it lights.
    static let sweepS = 0.85
    static let flashS = 0.12
    /// "In the groove!" pops in at this time, its letters this share of the view's height.
    static let titleAt = 0.15
    static let titleHeightShare = 0.085
    /// Colour swap: once a beat (100 BPM), never faster. Each beat starts with a pulse: for `pulseS` every tile is
    /// `pulseMix` brighter (toward cream), then it settles on its next colour.
    static let beatS = 0.6
    static let pulseS = 0.15
    static let pulseMix: CGFloat = 0.3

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
    /// This colour moved `k` of the way toward `other`.
    func mixed(with other: UIColor, by k: CGFloat) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0, r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a); other.getRed(&r2, green: &g2, blue: &b2, alpha: nil)
        return UIColor(red: r + (r2 - r) * k, green: g + (g2 - g) * k, blue: b + (b2 - b) * k, alpha: a)
    }
    func scaled(_ k: CGFloat) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return UIColor(red: r * k, green: g * k, blue: b * k, alpha: a)
    }
}
