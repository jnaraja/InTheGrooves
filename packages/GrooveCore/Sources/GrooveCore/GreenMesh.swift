import Foundation
import simd

/// Milestone 13: triangle meshes for the 3D Dance Floor, built straight from `GreenSurface`, so what is drawn is the
/// surface the putt simulation rolls on (no separate art heights).
///
/// World axes (RealityKit, right-handed, y up): X = surface x (right), Y = height, Z = -surface z (the hole is ahead,
/// toward -Z, when the camera looks from the ball). Units: meters.
///
/// Meshes are rings around a centre (the cup), between an inner and an outer radius that may depend on the angle:
/// the green is the ring from the cup's edge to the green's outline, the collar and rough are rings outside it.
/// Radii are spaced finer near the inner edge (`power` > 1), so the cup's rim is smooth.
public struct GreenMesh {
    public var positions: [SIMD3<Float>] = []
    public var normals: [SIMD3<Float>] = []
    /// Texture coordinates: surface (x, z) in meters (materials scale them).
    public var uvs: [SIMD2<Float>] = []
    public var indices: [UInt32] = []

    public init() {}

    /// Adds another mesh's triangles to this one.
    public mutating func append(_ o: GreenMesh) {
        let base = UInt32(positions.count)
        positions += o.positions; normals += o.normals; uvs += o.uvs
        indices += o.indices.map { $0 + base }
    }

    /// World position of a surface point (m) with heights multiplied by `boost` (1 = true heights).
    public static func world(_ surface: GreenSurface, _ x: Double, _ z: Double, boost: Double = 1, lift: Double = 0) -> SIMD3<Float> {
        SIMD3(Float(x), Float(surface.height(x, z) * boost + lift), Float(-z))
    }

    /// Unit normal of the surface at (x, z), in world axes.
    public static func normal(_ surface: GreenSurface, _ x: Double, _ z: Double, boost: Double = 1) -> SIMD3<Float> {
        let g = surface.gradient(x, z)
        // Surface up-normal in (x, y, z) is (-gx, 1, -gz); world Z = -z flips the last part.
        return simd_normalize(SIMD3(Float(-g.0 * boost), 1, Float(g.1 * boost)))
    }

    /// Distance from (cx, cz), along angle `a` (radians, from +x toward +z), to the edge of the ellipse centred at
    /// (0, midZ) with half-widths (halfW, halfL). The point must be inside the ellipse.
    public static func ellipseReach(cx: Double, cz: Double, angle a: Double, halfW: Double, midZ: Double, halfL: Double) -> Double {
        let dx = cos(a), dz = sin(a)
        let px = cx, pz = cz - midZ
        let A = dx * dx / (halfW * halfW) + dz * dz / (halfL * halfL)
        let B = 2 * (px * dx / (halfW * halfW) + pz * dz / (halfL * halfL))
        let C = px * px / (halfW * halfW) + pz * pz / (halfL * halfL) - 1
        let disc = max(B * B - 4 * A * C, 0)
        return (-B + disc.squareRoot()) / (2 * A)
    }

    /// A ring around (cx, cz) from `inner(angle)` to `outer(angle)` (m).
    public static func ring(surface: GreenSurface, boost: Double = 1, cx: Double, cz: Double,
                            inner: (Double) -> Double, outer: (Double) -> Double,
                            angular: Int, radial: Int, power: Double = 1) -> GreenMesh {
        var m = GreenMesh()
        let na = max(angular, 8), nr = max(radial, 1)
        m.positions.reserveCapacity(na * (nr + 1))
        for i in 0..<na {
            let a = Double(i) / Double(na) * 2 * .pi
            let r0 = inner(a), r1 = outer(a)
            for k in 0...nr {
                let t = pow(Double(k) / Double(nr), power)
                let r = r0 + (r1 - r0) * t
                let x = cx + r * cos(a), z = cz + r * sin(a)
                m.positions.append(world(surface, x, z, boost: boost))
                m.normals.append(normal(surface, x, z, boost: boost))
                m.uvs.append(SIMD2(Float(x), Float(z)))
            }
        }
        let row = UInt32(nr + 1)
        m.indices.reserveCapacity(na * nr * 6)
        for i in 0..<na {
            let a0 = UInt32(i) * row, a1 = UInt32((i + 1) % na) * row
            for k in 0..<UInt32(nr) {
                let p = a0 + k, q = a0 + k + 1, r = a1 + k, s = a1 + k + 1
                // Angle grows from +x toward +z, which is clockwise seen from above in world axes (Z = -z):
                // this order makes the triangles face up (+Y).
                m.indices += [p, q, r, q, s, r]
            }
        }
        return m
    }

    /// Thin strip draped on the surface along a polyline of surface points (m), `width` wide, `lift` above it.
    public static func ribbon(surface: GreenSurface, boost: Double = 1, points: [(Double, Double)], width: Double,
                              lift: Double) -> GreenMesh {
        var m = GreenMesh()
        guard points.count > 1 else { return m }
        for (i, p) in points.enumerated() {
            let a = points[max(i - 1, 0)], b = points[min(i + 1, points.count - 1)]
            var dx = b.0 - a.0, dz = b.1 - a.1
            let n = max((dx * dx + dz * dz).squareRoot(), 1e-9)
            dx /= n; dz /= n
            let sx = -dz * width / 2, sz = dx * width / 2     // sideways
            for side in [-1.0, 1.0] {
                let x = p.0 + sx * side, z = p.1 + sz * side
                m.positions.append(world(surface, x, z, boost: boost, lift: lift))
                m.normals.append(SIMD3(0, 1, 0))
                m.uvs.append(SIMD2(Float(i), side < 0 ? 0 : 1))
            }
        }
        for i in 0..<UInt32(points.count - 1) {
            let l0 = 2 * i, r0 = 2 * i + 1, l1 = 2 * i + 2, r1 = 2 * i + 3
            m.indices += [l0, r0, l1, r0, r1, l1, l0, l1, r0, r0, l1, r1]   // both sides: never culled
        }
        return m
    }
}
