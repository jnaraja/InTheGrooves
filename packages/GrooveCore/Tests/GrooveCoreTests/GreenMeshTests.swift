import XCTest
import simd
@testable import GrooveCore

/// Milestone 13: the 3D green must be the surface the putt simulation uses.
final class GreenMeshTests: XCTestCase {
    private let surface = GreenSurface(seed: 12, severity: .severe)

    func testVertexHeightsAreTheSurface() {
        let m = GreenMesh.ring(surface: surface, cx: 0, cz: 3, inner: { _ in PuttSim.cupRadiusM }, outer: { _ in 4 },
                               angular: 96, radial: 40, power: 1.5)
        var worst = 0.0
        for p in m.positions {
            let h = surface.height(Double(p.x), Double(-p.z))
            worst = max(worst, abs(Double(p.y) - h))
        }
        print("worst vertex height error \(worst * 1000) mm")
        XCTAssertLessThan(worst, 1e-5)   // float rounding only
    }

    /// Between vertices the flat triangles differ from the smooth surface; keep that well under a ball's size.
    func testTrianglesFollowTheSurface() {
        let m = GreenMesh.ring(surface: surface, cx: 0, cz: 3, inner: { _ in PuttSim.cupRadiusM }, outer: { _ in 4 },
                               angular: 192, radial: 80, power: 1.5)
        var worst = 0.0
        for t in stride(from: 0, to: m.indices.count, by: 3) {
            let a = m.positions[Int(m.indices[t])], b = m.positions[Int(m.indices[t + 1])], c = m.positions[Int(m.indices[t + 2])]
            let mid = (a + b + c) / 3
            worst = max(worst, abs(Double(mid.y) - surface.height(Double(mid.x), Double(-mid.z))))
        }
        print("worst triangle-centre height error \(worst * 1000) mm")
        XCTAssertLessThan(worst, 0.001)  // 1 mm
    }

    func testTrianglesFaceUp() {
        let m = GreenMesh.ring(surface: surface, cx: 0, cz: 3, inner: { _ in 0.054 }, outer: { _ in 4 }, angular: 64, radial: 10)
        for t in stride(from: 0, to: m.indices.count, by: 3) {
            let a = m.positions[Int(m.indices[t])], b = m.positions[Int(m.indices[t + 1])], c = m.positions[Int(m.indices[t + 2])]
            // RealityKit front faces are counter-clockwise: the right-hand normal must point up.
            XCTAssertGreaterThan(simd_cross(b - a, c - a).y, 0)
        }
    }

    func testNormalsMatchSlope() {
        let x = 0.7, z = 2.1
        let n = GreenMesh.normal(surface, x, z)
        let g = surface.gradient(x, z)
        // A normal tips toward downhill: its x and world-Z parts are -gx and +gz (scaled by y).
        XCTAssertEqual(Double(n.x / n.y), -g.0, accuracy: 1e-6)
        XCTAssertEqual(Double(n.z / n.y), g.1, accuracy: 1e-6)
    }

    func testEllipseReach() {
        let r = GreenMesh.ellipseReach(cx: 0, cz: 2, angle: .pi / 2, halfW: 3, midZ: 1, halfL: 4)
        XCTAssertEqual(r, 3, accuracy: 1e-9)          // from z=2 straight ahead to z=5
        let s = GreenMesh.ellipseReach(cx: 0, cz: 1, angle: 0, halfW: 3, midZ: 1, halfL: 4)
        XCTAssertEqual(s, 3, accuracy: 1e-9)
    }
}
