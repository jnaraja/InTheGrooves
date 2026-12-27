import CoreGraphics
import Foundation
import GrooveCore

/// Milestone 13: every picture the 3D Dance Floor uses, generated in code (original; nothing licensed or downloaded).
/// Grass pictures tile seamlessly: their noise repeats exactly once per picture.
enum GrassTextures {
    /// Metres of ground one tile covers.
    static let greenTileM = 1.5, collarTileM = 0.6, roughTileM = 1.2

    /// Cut green: fine grass, two mowing bands per tile (0.75 m each, across the putting line).
    static func green() -> CGImage? {
        image(1024, 1024) { u, v, px in
            let band = tanh(sin(2 * .pi * v) * 3) * 0.045
            let n = 0.06 * noise(u, v, period: 160, seed: 1) + 0.045 * noise(u, v, period: 48, seed: 2)
                + 0.035 * noise(u, v, period: 12, seed: 3) + 0.05 * speck(px, seed: 4)
            return (0.24 * (1 + n) + band * 0.5, 0.55 * (1 + n) + band, 0.22 * (1 + n) + band * 0.3)
        }
    }

    /// Collar: a little longer and darker, coarser grain.
    static func collar() -> CGImage? {
        image(512, 512) { u, v, px in
            let n = 0.08 * noise(u, v, period: 60, seed: 5) + 0.05 * noise(u, v, period: 16, seed: 6) + 0.07 * speck(px, seed: 7)
            return (0.19 * (1 + n), 0.45 * (1 + n), 0.17 * (1 + n))
        }
    }

    /// Rough: long blades seen from above, streaks and patches, some dry tips.
    static func rough() -> CGImage? {
        image(1024, 1024) { u, v, px in
            let streak = 0.12 * noise(u, v, period: 200, seed: 8, stretch: 6) + 0.07 * noise(u, v, period: 64, seed: 9, stretch: 3)
            let patch = 0.06 * noise(u, v, period: 6, seed: 10)
            let dry = max(noise(u, v, period: 4, seed: 11), 0) * 0.5
            let n = streak + patch + 0.08 * speck(px, seed: 12)
            return ((0.18 + dry * 0.07) * (1 + n), (0.36 + dry * 0.04) * (1 + n), 0.13 * (1 + n))
        }
    }

    /// Leaves for the tree crowns.
    static func leaves() -> CGImage? {
        image(256, 256) { u, v, px in
            let n = 0.18 * noise(u, v, period: 32, seed: 13) + 0.1 * noise(u, v, period: 8, seed: 14) + 0.12 * speck(px, seed: 15)
            return (0.10 * (1 + n), 0.24 * (1 + n), 0.09 * (1 + n))
        }
    }

    /// Ball dimples as a tangent-space normal map (equirectangular, like the sphere's texture coordinates):
    /// rows of round dimples, fewer per row toward the poles.
    static func dimples() -> CGImage? {
        let rows = 24
        return image(1024, 512) { u, v, _ in
            let lat = (v - 0.5) * .pi                       // -pi/2 ... pi/2
            let rowF = (v * Double(rows)).rounded(.down)
            let rowLat = ((rowF + 0.5) / Double(rows) - 0.5) * .pi
            let perRow = max(Int((Double(rows) * 2 * cos(rowLat)).rounded()), 1)
            let shift = rowF.truncatingRemainder(dividingBy: 2) * 0.5
            let col = (u * Double(perRow) + shift).rounded(.down)
            let cu = (col + 0.5 - shift) / Double(perRow), cv = (rowF + 0.5) / Double(rows)
            // Offset from the dimple centre in "dimple radii" (longitude squeezed by cos(lat)).
            let dx = (u - cu) * Double(perRow) * 2, dy = (v - cv) * Double(rows) * 2 * max(cos(lat), 0.2) / max(cos(rowLat), 0.2)
            let r2 = dx * dx + dy * dy
            guard r2 < 0.8 else { return (0.5, 0.5, 1) }
            let k = 0.55   // dimple wall steepness
            let nx = -dx * k, ny = dy * k
            let nz = (max(1 - nx * nx - ny * ny, 0)).squareRoot()
            return (nx * 0.5 + 0.5, ny * 0.5 + 0.5, nz * 0.5 + 0.5)
        }
    }

    /// Sky and far surroundings, equirectangular (top row = straight up). Also lights the scene.
    static func sky(sunAzimuth: Double, sunElevation: Double) -> CGImage? {
        image(2048, 1024) { u, v, _ in
            let el = (0.5 - v) * .pi, az = u * 2 * .pi
            if el < 0 {   // below the horizon: hazy far ground, darker straight down
                let t = min(-el / 0.25, 1)
                return (0.52 - 0.22 * t, 0.58 - 0.18 * t, 0.50 - 0.25 * t)
            }
            let t = pow(min(el / (.pi / 2), 1), 0.55)
            var c = (0.80 + (0.26 - 0.80) * t, 0.87 + (0.48 - 0.87) * t, 0.93 + (0.84 - 0.93) * t)
            // Clouds: soft, thinning toward the zenith.
            let cl = max(0.55 * noise(u, v, period: 12, seed: 20, stretch: 0.5) + 0.3 * noise(u, v, period: 36, seed: 21) - 0.12, 0)
            let cover = min(cl * 1.8, 1) * (1 - t * 0.6)
            c = (c.0 + (0.97 - c.0) * cover, c.1 + (0.97 - c.1) * cover, c.2 + (0.98 - c.2) * cover)
            // Sun: bright disc and glow.
            let cosD = sin(el) * sin(sunElevation) + cos(el) * cos(sunElevation) * cos(az - sunAzimuth)
            let glow = pow(max(cosD, 0), 64) * 0.5 + (cosD > 0.9995 ? 1.0 : 0)
            return (min(c.0 + glow, 1), min(c.1 + glow * 0.95, 1), min(c.2 + glow * 0.85, 1))
        }
    }

    /// Slope colours over the green's box (u: x from -halfW to halfW, v: z from minZ to maxZ, meters), with grain.
    static func slopeMap(_ surface: GreenSurface, halfW: Double, minZ: Double, maxZ: Double, slopeRGB: (Double) -> (Double, Double, Double)) -> CGImage? {
        image(512, 512) { u, v, px in
            let x = -halfW + 2 * halfW * u, z = minZ + (maxZ - minZ) * v
            let c = slopeRGB(surface.slopePercent(x, z))
            let n = 0.05 * speck(px, seed: 30)
            return (c.0 * (1 + n), c.1 * (1 + n), c.2 * (1 + n))
        }
    }

    // MARK: drawing helpers

    /// Builds an RGB picture from `color(u, v, pixelIndex)`, u and v in 0..<1 (v = 0 is the first row).
    private static func image(_ w: Int, _ h: Int, _ color: (Double, Double, Int) -> (Double, Double, Double)) -> CGImage? {
        let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: w * h * 4)
        defer { buf.deallocate() }
        DispatchQueue.concurrentPerform(iterations: h) { j in
            for i in 0..<w {
                let c = color((Double(i) + 0.5) / Double(w), (Double(j) + 0.5) / Double(h), j * w + i)
                let k = (j * w + i) * 4
                buf[k] = UInt8(min(max(c.0, 0), 1) * 255); buf[k + 1] = UInt8(min(max(c.1, 0), 1) * 255)
                buf[k + 2] = UInt8(min(max(c.2, 0), 1) * 255); buf[k + 3] = 255
            }
        }
        guard let ctx = CGContext(data: buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        return ctx.makeImage()
    }

    /// Tileable value noise in -1...1: `period` lattice cells across the picture (u and v in 0..<1).
    /// `stretch` > 1 makes it longer along v than u.
    static func noise(_ u: Double, _ v: Double, period: Int, seed: UInt32, stretch: Double = 1) -> Double {
        let pu = period, pv = max(Int((Double(period) / stretch).rounded()), 1)
        let x = u * Double(pu), y = v * Double(pv)
        let xf = x.rounded(.down), yf = y.rounded(.down)
        let i = Int(xf), j = Int(yf)
        let tx = x - xf, ty = y - yf, sx = tx * tx * (3 - 2 * tx), sy = ty * ty * (3 - 2 * ty)
        func h(_ a: Int, _ b: Int) -> Double { hash(Int32(((a % pu) + pu) % pu), Int32(((b % pv) + pv) % pv), seed) }
        let a = h(i, j), b = h(i + 1, j), c = h(i, j + 1), d = h(i + 1, j + 1)
        return (a + (b - a) * sx) * (1 - sy) + (c + (d - c) * sx) * sy
    }

    /// Per-pixel grain in -1...1.
    static func speck(_ index: Int, seed: UInt32) -> Double { hash(Int32(truncatingIfNeeded: index), 7, seed) }

    private static func hash(_ i: Int32, _ j: Int32, _ s: UInt32) -> Double {
        var h = UInt32(bitPattern: i) &* 374_761_393 &+ UInt32(bitPattern: j) &* 668_265_263 &+ s &* 2_246_822_519
        h = (h ^ (h >> 13)) &* 1_274_126_177
        h ^= h >> 16
        return Double(h & 0xFFFF) / 32767.5 - 1
    }
}
