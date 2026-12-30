import GrooveCore
import Metal
import RealityKit
import SwiftUI

/// Milestone 13: the 3D Dance Floor (RealityKit). It only draws: the green is built from the same `GreenSurface` the
/// putt simulation uses, and the ball, dots and aim come from the Undulation view (same PuttSim path, same live
/// route). Heights are true unless "Exaggerate contours" is on (display only; the ball follows the drawn heights).
struct Green3DView: View {
    let surface: GreenSurface
    let targetFt: Double
    let aimRad: Double
    let showMap: Bool
    let showDots: Bool
    /// The ball's colour on screen (course: the player's colour; real balls are white).
    var ballTint: UIColor = UIColor(white: 0.96, alpha: 1)
    /// Course: the other players' balls and the hole's tee pad.
    var otherBalls: [Green3DScene.Marker] = []
    var teePad: Green3DScene.TeePad? = nil
    let boost: Double
    let ballAt: (Date) -> (x: Double, z: Double, drop: Double)   // ft
    let dotsAt: (Date) -> [FlowDots.Dot]                          // ft
    /// Made-putt replay: how far the camera has moved to the cup (0...1), and when the Groove Drop starts (if any).
    var zoomAt: (Date) -> Double = { _ in 0 }
    var celebrationStart: Date? = nil
    let onAim: (Double) -> Void
    @State private var scene = Green3DScene()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            RealityView { content in
                content.camera = .virtual
                content.add(scene.root)
                scene.subscription = content.subscribe(to: SceneEvents.Update.self) { e in
                    let dt = e.deltaTime
                    MainActor.assumeIsolated { scene.frame(dt: dt) }
                }
            } update: { _ in
                scene.ballAt = ballAt
                scene.zoomAt = zoomAt
                scene.partyStart = celebrationStart
                scene.reduceMotion = reduceMotion
                scene.viewSize = geo.size
                scene.dotsAt = dotsAt
                scene.showDots = showDots
                scene.configure(.init(surface: surface, targetFt: targetFt, showMap: showMap, boost: boost, tee: teePad))
                scene.setMarkers(otherBalls)
                scene.setAim(aimRad)
                scene.setBallTint(ballTint)
            }
            .gesture(SpatialTapGesture().onEnded { v in
                if let a = scene.aim(at: v.location, size: geo.size) { onAim(a) }
            })
            .overlay {
                if let start = celebrationStart {
                    TimelineView(.animation) { tl in
                        // The text strip: dark under the title, so it never sits on the tiles (with Reduce Motion
                        // the camera stays put and the floor reaches the bottom of the view).
                        let e = tl.date.timeIntervalSince(start)
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            LinearGradient(colors: [Color(uiColor: SaturdayFloor.groundColor).opacity(0),
                                                    Color(uiColor: SaturdayFloor.groundColor)],
                                           startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.3))
                                .frame(height: geo.size.height * SaturdayFloor.textStrip * 1.15)
                        }
                        .opacity(SaturdayFloor.level(e))
                        if let h = scene.holeOnScreen(size: geo.size) {
                            // Saturday Floor: no rings (the floor is the show), notes in the floor's colours, and
                            // "In the groove!" low in the view, under the floor and clear of the info panels.
                            let k = 1 + 0.4 * zoomAt(tl.date)
                            GrooveDrop(start: start, at: h, scale: k, titleDY: (geo.size.height * (1 - SaturdayFloor.textStrip / 2) - h.y) / k,
                                       rings: false, palette: SaturdayFloor.tileColors.map { Color(uiColor: $0) },
                                       titleColors: [Color(uiColor: SaturdayFloor.cream), Color(uiColor: SaturdayFloor.cream)],
                                       notes: false, titleAt: SaturdayFloor.titleAt,
                                       titleSize: geo.size.height * SaturdayFloor.titleHeightShare / k,
                                       titleOutline: Color(uiColor: SaturdayFloor.skyTop))
                        }
                    }
                    .allowsHitTesting(false)
                }
            }
        }
    }
}

/// Everything in the 3D scene. Rebuilds the ground only when the green, hole, map or contour setting changes.
@MainActor
final class Green3DScene {
    struct Config: Equatable { var surface: GreenSurface, targetFt: Double, showMap: Bool, boost: Double, tee: TeePad? = nil }
    /// Another player's ball on the green (course), metres in the putt frame.
    struct Marker: Equatable { var x: Double, z: Double, color: UIColor }
    /// The hole's tee pad (course), metres in the putt frame; heading: the way it faces (radians from +z toward +x).
    struct TeePad: Equatable { var x: Double, z: Double, heading: Double }

    static let ballR = 0.021335          // m (1.68 in ball)
    static let fovY: Float = 42          // degrees, vertical
    static let ft = 0.3048

    let root = Entity()
    var subscription: EventSubscription?
    var ballAt: ((Date) -> (x: Double, z: Double, drop: Double))?
    var zoomAt: ((Date) -> Double)?
    /// Made-putt replay: when the ball reached the cup (the disco party runs from here), nil otherwise.
    var partyStart: Date?
    var dotsAt: ((Date) -> [FlowDots.Dot])?
    var showDots = true

    private let ground = Entity(), aimLayer = Entity(), iblEntity = Entity()
    private let camera = PerspectiveCamera()
    private let sun = DirectionalLight()
    private var ball = ModelEntity()
    private var ballMat = PhysicallyBasedMaterial()
    private var ballTint = UIColor(white: 0.96, alpha: 1)
    private var dotPool: [ModelEntity] = []
    private var disco: Entity?                     // the disco ball (made-putt party only)
    private var flag: Entity?                      // the flag (normal cloth); fades out during the celebration
    private var stick: Entity?
    private var flagTopY: Float = 0
    /// Mirror ball facets: [silver 0-2, colour 0-3, white]; materials move on one per beat (the twinkle).
    private var facetGroups: [ModelEntity] = []
    private var facetMats: [UnlitMaterial] = []
    private var facetState = -1
    private var cord: ModelEntity?
    private var discoTopY: Float = 0, holeY: Float = 0, cupZ: Float = 0, discoSpin: Float = 0
    /// Saturday Floor: square tiles around the cup, grouped [ring][colour slot] (ring 1 next to the cup); `floor`
    /// fades them as one. Materials are made once and handed out when a ring lights or the beat moves on.
    private let floor = Entity()
    private var floorGroups: [[ModelEntity]] = []
    private var floorState: [[Int]] = []
    private var tileLit: [UnlitMaterial] = [], tileDim: [UnlitMaterial] = [], tileFlash = UnlitMaterial(color: .white)
    /// The soft cream middle of each tile: the same groups, their own materials.
    private var glowGroups: [[ModelEntity]] = []
    private var glowLit: [UnlitMaterial] = [], glowDim: [UnlitMaterial] = [], glowFlash = UnlitMaterial(color: .white)
    /// The beat's pulse: each colour a little brighter, border and middle.
    private var tilePulse: [UnlitMaterial] = [], glowPulse: [UnlitMaterial] = []
    /// The dark room: ground cover draped on the green around the cup and a burgundy sky dome; hides the green,
    /// trees and sky while the floor is up.
    private let veil = Entity()
    private var lastOn = false
    private var sunShadow: DirectionalLightComponent.Shadow?
    private var gridEntity: Entity?, holeRings: Entity?
    var reduceMotion = false
    var viewSize = CGSize(width: 1, height: 1)
    private let party = Entity()                    // spots and beams (built once; placed each frame)
    private var spots: [ModelEntity] = [], beams: [ModelEntity] = []
    private var partyMats: [UnlitMaterial] = []     // white lights: bright, warm, cool
    private var dimMat: [UnlitMaterial] = []
    private var ibl: ImageBasedLightComponent?
    private let discoLight = Entity()               // the disco ball's own sky light: stays bright when the lights go down
    private var lastLevel: Float = 0
    private var lastBeat = -1
    private var config: Config?
    private var aimRad = 0.0, aimBuilt: (Double, Config)?
    private var camEye: SIMD3<Float>?, camLook: SIMD3<Float>?
    private var lastBall: SIMD3<Float>?
    private var t = 0.0
    private var textures: [String: TextureResource] = [:]
    private(set) var lastBuildMs = 0.0


    init() {
        let t0 = CACurrentMediaTime()
        defer {
            #if targetEnvironment(simulator)
            print(String(format: "3D scene set up in %.0f ms", (CACurrentMediaTime() - t0) * 1000))
            #endif
        }
        root.addChild(ground); root.addChild(aimLayer); root.addChild(iblEntity); root.addChild(discoLight)
        camera.camera = PerspectiveCameraComponent(near: 0.02, far: 1200, fieldOfViewInDegrees: Self.fovY, fieldOfViewOrientation: .vertical)
        root.addChild(camera)
        // Sun high on the upper left, beyond the hole: shadows fall right and toward the golfer.
        let sunFrom = SIMD3<Float>(-6, 8, -4)
        sun.light.intensity = 4200
        sun.shadow = DirectionalLightComponent.Shadow(maximumDistance: 14, depthBias: 2)
        sunShadow = sun.shadow
        sun.look(at: .zero, from: sunFrom, relativeTo: nil)
        root.addChild(sun)
        let sunDir = simd_normalize(sunFrom)
        if let skyImg = GrassTextures.sky(sunAzimuth: Double(atan2(sunDir.z, sunDir.x)), sunElevation: Double(asin(sunDir.y))) {
            if let env = try? EnvironmentResource(equirectangular: skyImg) {
                let c = ImageBasedLightComponent(source: .single(env), intensityExponent: 0.4)
                iblEntity.components.set(c); ibl = c
                discoLight.components.set(ImageBasedLightComponent(source: .single(env), intensityExponent: 0.9))
            }
            if let tex = try? TextureResource.generate(from: skyImg, options: .init(semantic: .color)),
               let mesh = try? MeshResource.generate(from: [Self.skyDome(radius: 900)]) {
                var m = UnlitMaterial(); m.color = .init(tint: .white, texture: .init(tex))
                root.addChild(ModelEntity(mesh: mesh, materials: [m]))
            }
        }
        // Ball: white, a little glossy, dimpled.
        var bm = PhysicallyBasedMaterial()
        bm.baseColor = .init(tint: .init(white: 0.96, alpha: 1))
        bm.roughness = 0.3; bm.metallic = 0.0
        bm.clearcoat = 0.6; bm.clearcoatRoughness = 0.15
        if let img = GrassTextures.dimples(), let tex = try? TextureResource.generate(from: img, options: .init(semantic: .normal)) {
            bm.normal = .init(texture: .init(tex))
        }
        ballMat = bm
        ball = ModelEntity(mesh: .generateSphere(radius: Float(Self.ballR)), materials: [bm])
        lit(ball)
        root.addChild(ball)
        // Rolling dots (reading aid): small unlit beads.
        let dotMesh = MeshResource.generateSphere(radius: 0.007)
        let white = UnlitMaterial(color: .white), blue = UnlitMaterial(color: UIColor(red: 0.55, green: 0.85, blue: 1, alpha: 1))
        for i in 0..<110 {
            let d = ModelEntity(mesh: dotMesh, materials: [i % 2 == 0 ? white : blue])
            d.components.set(DynamicLightShadowComponent(castsShadow: false))
            d.isEnabled = false
            root.addChild(d); dotPool.append(d)
        }
        // Disco party (made-putt replay): coloured light spots on the green and faint beams from the disco ball.
        partyMats = DiscoBall.partyWhites.map { c in
            var m = UnlitMaterial(color: UIColor(c)); m.blending = .transparent(opacity: 0.8); return m
        }
        dimMat = DiscoBall.partyWhites.map { c in
            var m = UnlitMaterial(color: UIColor(c)); m.blending = .transparent(opacity: 0.4); return m
        }
        var spotWhite = UnlitMaterial(color: .white); spotWhite.blending = .transparent(opacity: 0.85)
        // Solid, glowing: unlit and without the scene's tone mapping, so the colours stay as chosen.
        let cream = SaturdayFloor.cream, mix = SaturdayFloor.glowMix
        tileLit = SaturdayFloor.tileColors.map { Self.glow($0) }
        tileDim = SaturdayFloor.tileColors.map { Self.glow($0.scaled(SaturdayFloor.unlitBrightness)) }
        tileFlash = Self.glow(cream)
        glowLit = SaturdayFloor.tileColors.map { Self.glow($0.mixed(with: cream, by: mix)) }
        glowDim = SaturdayFloor.tileColors.map { Self.glow($0.mixed(with: cream, by: mix).scaled(SaturdayFloor.unlitBrightness)) }
        glowFlash = Self.glow(cream.mixed(with: .white, by: 0.5))
        facetMats = (SaturdayFloor.silvers + SaturdayFloor.tileColors + [.white]).map { Self.glow($0) }
        let pm = SaturdayFloor.pulseMix
        tilePulse = SaturdayFloor.tileColors.map { Self.glow($0.mixed(with: cream, by: pm)) }
        glowPulse = SaturdayFloor.tileColors.map { Self.glow($0.mixed(with: cream, by: mix).mixed(with: .white, by: pm)) }
        let beamMats = SaturdayFloor.tileColors.map { c -> UnlitMaterial in
            var m = UnlitMaterial(applyPostProcessToneMap: false); m.color = .init(tint: c)
            m.blending = .transparent(opacity: .init(floatLiteral: SaturdayFloor.beamOpacity)); return m
        }
        let beamMesh = (try? MeshResource.generate(from: [Self.descriptor(Self.beamCone())])) ?? .generateCylinder(height: 1, radius: 0.004)
        for i in 0..<40 {
            let d = Float(0.035 + 0.03 * GrooveDrop.rand(i, 4))
            let e = ModelEntity(mesh: .generatePlane(width: d * 2, depth: d * 2, cornerRadius: d),
                                materials: [i % 3 == 0 ? spotWhite : partyMats[i % partyMats.count]])   // all white
            e.components.set(DynamicLightShadowComponent(castsShadow: false))
            party.addChild(e); spots.append(e)
            if i % 3 == 0, beams.count < SaturdayFloor.beamCount {
                let b = ModelEntity(mesh: beamMesh, materials: [beamMats[(i / 3) % beamMats.count]])
                b.components.set(DynamicLightShadowComponent(castsShadow: false))
                party.addChild(b); beams.append(b)
            }
        }
        party.isEnabled = false
        root.addChild(party)
    }

    // MARK: building

    func configure(_ c: Config) {
        guard c != config else { return }
        config = c
        let t0 = CACurrentMediaTime()
        ground.children.removeAll()
        buildGround(c)
        lastBuildMs = (CACurrentMediaTime() - t0) * 1000
        #if targetEnvironment(simulator)
        print(String(format: "3D ground built in %.0f ms", lastBuildMs))
        #endif
        aimBuilt = nil
        setAim(aimRad)
        camEye = nil
    }

    /// Course: the other players' balls (a small pool, tinted, sitting on the green).
    private var markerPool: [ModelEntity] = []
    private var markers: [Marker] = []
    func setMarkers(_ m: [Marker]) {
        guard m != markers, let c = config else { return }
        markers = m
        while markerPool.count < m.count {
            var mat = ballMat; mat.baseColor = .init(tint: .white)
            let e = ModelEntity(mesh: .generateSphere(radius: Float(Self.ballR)), materials: [mat])
            lit(e); root.addChild(e); markerPool.append(e)
        }
        for (i, e) in markerPool.enumerated() {
            guard i < m.count else { e.isEnabled = false; continue }
            var mat = ballMat; mat.baseColor = .init(tint: m[i].color)
            e.model?.materials = [mat]
            e.position = SIMD3(Float(m[i].x), Float(c.surface.height(m[i].x, m[i].z) * c.boost + Self.ballR), Float(-m[i].z))
            e.isEnabled = true
        }
    }

    /// Course tee pad: a dark turf mat (1.2 x 0.8 m) lying on the green at the hole's start, facing the cup, with a
    /// white edge and two tee markers. Display only; the first putt starts in its middle.
    private func buildTeePad(_ t: TeePad, _ s: GreenSurface, _ b: Double) {
        let halfW = 0.6, halfD = 0.4, ch = cos(t.heading), sh = sin(t.heading)
        func world(_ a: Double, _ f: Double) -> (Double, Double) { (t.x + a * ch + f * sh, t.z - a * sh + f * ch) }
        var mat = GreenMesh(), edge = GreenMesh()
        let n = 8
        for j in 0...n {
            for i in 0...n {
                let (x, z) = world(-halfW + 2 * halfW * Double(i) / Double(n), -halfD + 2 * halfD * Double(j) / Double(n))
                mat.positions.append(SIMD3(Float(x), Float(s.height(x, z) * b + 0.003), Float(-z)))
                mat.normals.append(SIMD3(0, 1, 0)); mat.uvs.append(SIMD2(Float(x), Float(z)))
            }
        }
        let row = UInt32(n + 1)
        for j in 0..<UInt32(n) {
            for i in 0..<UInt32(n) {
                let p = j * row + i, q = p + 1, r2 = p + row, s2 = r2 + 1
                mat.indices += [p, q, r2, q, s2, r2, p, r2, q, q, r2, s2]
            }
        }
        let corners = [(-halfW, -halfD), (halfW, -halfD), (halfW, halfD), (-halfW, halfD), (-halfW, -halfD)]
        var pts: [(Double, Double)] = []
        for k in 0..<4 {
            for u in stride(from: 0.0, through: 1.0, by: 0.05) {
                let a = corners[k].0 + (corners[k + 1].0 - corners[k].0) * u, f = corners[k].1 + (corners[k + 1].1 - corners[k].1) * u
                pts.append(world(a, f))
            }
        }
        edge.append(GreenMesh.ribbon(surface: s, boost: b, points: pts, width: 0.02, lift: 0.0045))
        var turf = PhysicallyBasedMaterial(); turf.baseColor = .init(tint: UIColor(red: 0.09, green: 0.33, blue: 0.14, alpha: 1))
        turf.roughness = 0.95; turf.metallic = 0.0
        add(mat, material: turf)
        if let e = overlay(edge, color: .white, opacity: 0.85) { ground.addChild(e) }
        // Two tee markers at the front corners (toward the cup).
        var marker = PhysicallyBasedMaterial(); marker.baseColor = .init(tint: SaturdayFloor.amber); marker.roughness = 0.4
        for a in [-halfW + 0.08, halfW - 0.08] {
            let (x, z) = world(a, halfD - 0.08)
            let e = ModelEntity(mesh: .generateSphere(radius: 0.035), materials: [marker])
            e.position = SIMD3(Float(x), Float(s.height(x, z) * b + 0.035), Float(-z))
            lit(e); ground.addChild(e)
        }
    }

    func setBallTint(_ c: UIColor) {
        guard c != ballTint else { return }
        ballTint = c
        ballMat.baseColor = .init(tint: c)
        ball.model?.materials = [ballMat]
    }

    func setAim(_ a: Double) {
        aimRad = a
        guard let c = config, aimBuilt.map({ $0.0 != a || $0.1 != c }) ?? true else { return }
        aimBuilt = (a, c)
        aimLayer.children.removeAll()
        let target = c.targetFt * Self.ft
        var dash = GreenMesh()
        var s = 0.35
        while s < target {
            let e = min(s + 0.12, target)
            let pts = stride(from: s, through: e, by: 0.03).map { ($0 * sin(a), $0 * cos(a)) }
            dash.append(GreenMesh.ribbon(surface: c.surface, boost: c.boost, points: pts, width: 0.012, lift: 0.002))
            s += 0.22
        }
        let ex = target * sin(a), ez = target * cos(a)
        let ring = (0...64).map { i -> (Double, Double) in
            let q = Double(i) / 64 * 2 * .pi
            return (ex + 0.09 * cos(q), ez + 0.09 * sin(q))
        }
        dash.append(GreenMesh.ribbon(surface: c.surface, boost: c.boost, points: ring, width: 0.012, lift: 0.002))
        if let e = overlay(dash, color: .white, opacity: 0.85) { aimLayer.addChild(e) }
    }

    private func buildGround(_ c: Config) {
        let s = c.surface, b = c.boost, ft = Self.ft
        let L = GreenLayout(surface: s, target: c.targetFt)
        let halfW = L.halfW * ft, halfL = L.halfL * ft, midZ = L.midZ * ft, cz = c.targetFt * ft
        let cw = halfW + 0.9 * ft, cl = halfL + 0.9 * ft
        let cupR = PuttSim.cupRadiusM
        let real = L.realistic
        let greenEdge = { (a: Double) in real ? s.edgeDistance(fromX: 0, z: cz, angle: a)
            : GreenMesh.ellipseReach(cx: 0, cz: cz, angle: a, halfW: halfW, midZ: midZ, halfL: halfL) }
        let collarEdge = { (a: Double) in real ? s.edgeDistance(fromX: 0, z: cz, angle: a, beyond: GreenLayout.collarFt * ft)
            : GreenMesh.ellipseReach(cx: 0, cz: cz, angle: a, halfW: cw, midZ: midZ, halfL: cl) }

        // Green: fine near the cup and everywhere a ball rolls.
        var green = GreenMesh.ring(surface: s, boost: b, cx: 0, cz: cz, inner: { _ in cupR }, outer: greenEdge,
                                   angular: 224, radial: 110, power: 1.6)
        if c.showMap {
            let minZ = midZ - halfL, maxZ = midZ + halfL
            green.uvs = green.uvs.map { SIMD2(Float((Double($0.x) + halfW) / (2 * halfW)), Float(1 - (Double($0.y) - minZ) / (maxZ - minZ))) }
            let img = GrassTextures.slopeMap(s, halfW: halfW, minZ: minZ, maxZ: maxZ, slopeRGB: { slopeRGB($0) })
            add(green, material: pbr(img.flatMap { try? TextureResource.generate(from: $0, options: .init(semantic: .color)) },
                                     repeating: false, roughness: 0.8))
        } else {
            green.uvs = green.uvs.map { $0 / Float(GrassTextures.greenTileM) }
            add(green, material: pbr(texture("green", GrassTextures.green), repeating: true, roughness: 0.82))
        }
        var collar = GreenMesh.ring(surface: s, boost: b, cx: 0, cz: cz, inner: greenEdge, outer: collarEdge, angular: 224, radial: 3)
        collar.uvs = collar.uvs.map { $0 / Float(GrassTextures.collarTileM) }
        add(collar, material: pbr(texture("collar", GrassTextures.collar), repeating: true, roughness: 0.88))
        var rough = GreenMesh.ring(surface: s, boost: b, cx: 0, cz: cz, inner: collarEdge, outer: { _ in 170 },
                                   angular: 224, radial: 80, power: 2.6)
        rough.uvs = rough.uvs.map { $0 / Float(GrassTextures.roughTileM) }
        add(rough, material: pbr(texture("rough", GrassTextures.rough), repeating: true, roughness: 0.95))

        // Slope grid (every foot) and tier rings: thin lines lying on the green.
        var grid = GreenMesh()
        func inside(_ x: Double, _ z: Double) -> Bool {
            let fx = x / ft, fz = z / ft
            return L.edge(fx, fz) <= 0.995 && L.inPuttArea(fx, fz) && hypot(x, z - cz) > cupR + 0.01
        }
        func addLine(_ pts: [(Double, Double)]) {
            var run: [(Double, Double)] = []
            for p in pts {
                if inside(p.0, p.1) { run.append(p) } else {
                    if run.count > 1 { grid.append(GreenMesh.ribbon(surface: s, boost: b, points: run, width: 0.004, lift: 0.0015)) }
                    run = []
                }
            }
            if run.count > 1 { grid.append(GreenMesh.ribbon(surface: s, boost: b, points: run, width: 0.005, lift: 0.0015)) }
        }
        let pw = L.puttHalfW * ft, pm = L.puttMidZ * ft, pl = L.puttHalfL * ft
        for gx in stride(from: -(pw / ft).rounded(.down), through: pw / ft, by: 1) {
            addLine(stride(from: pm - pl, through: pm + pl, by: 0.05).map { (gx * ft, $0) })
        }
        for gz in stride(from: ((pm - pl) / ft).rounded(.up), through: (pm + pl) / ft, by: 1) {
            addLine(stride(from: -pw, through: pw, by: 0.05).map { ($0, gz * ft) })
        }
        gridEntity = nil
        if let e = overlay(grid, color: .white, opacity: c.showMap ? 0.35 : 0.22) { ground.addChild(e); gridEntity = e }
        var rings = GreenMesh()
        for r in [0.5, 1.0, 2.0] {
            rings.append(GreenMesh.ribbon(surface: s, boost: b, points: (0...96).map { i in
                let q = Double(i) / 96 * 2 * .pi
                return (r * ft * cos(q), cz + r * ft * sin(q))
            }, width: 0.007, lift: 0.0018))
        }
        holeRings = nil
        if let e = overlay(rings, color: .white, opacity: 0.5) { ground.addChild(e); holeRings = e }

        buildCupAndFlag(s, b, cz)
        if let tee = c.tee { buildTeePad(tee, s, b) }
        buildTrees(s, b, cz)
    }

    private func buildCupAndFlag(_ s: GreenSurface, _ b: Double, _ cz: Double) {
        let r = PuttSim.cupRadiusM, depth = 0.10, n = 64
        let hc = s.height(0, cz) * b
        var liner = GreenMesh(), bottom = GreenMesh()
        for i in 0...n {
            let a = Double(i) / Double(n) * 2 * .pi
            let x = r * cos(a), z = cz + r * sin(a)
            let top = s.height(x, z) * b - 0.002
            liner.positions += [SIMD3(Float(x), Float(top), Float(-z)), SIMD3(Float(x), Float(hc - depth), Float(-z))]
            let inward = SIMD3<Float>(Float(-cos(a)), 0, Float(sin(a)))
            liner.normals += [inward, inward]
            liner.uvs += [SIMD2(Float(i) / Float(n), 0), SIMD2(Float(i) / Float(n), 1)]
        }
        for i in 0..<UInt32(n) {
            let a = 2 * i, b2 = 2 * i + 1, c = 2 * i + 2, d = 2 * i + 3
            liner.indices += [a, b2, c, b2, d, c, a, c, b2, b2, c, d]   // both sides
        }
        bottom.positions = [SIMD3(0, Float(hc - depth), Float(-cz))]
        bottom.normals = [SIMD3(0, 1, 0)]; bottom.uvs = [.zero]
        for i in 0...n {
            let a = Double(i) / Double(n) * 2 * .pi
            bottom.positions.append(SIMD3(Float(r * cos(a)), Float(hc - depth), Float(-(cz + r * sin(a)))))
            bottom.normals.append(SIMD3(0, 1, 0)); bottom.uvs.append(.zero)
        }
        for i in 1...UInt32(n) { bottom.indices += [0, i, i + 1, 0, i + 1, i] }
        var lm = PhysicallyBasedMaterial(); lm.baseColor = .init(tint: .init(white: 0.92, alpha: 1)); lm.roughness = 0.5
        add(liner, material: lm)
        var dm = PhysicallyBasedMaterial(); dm.baseColor = .init(tint: .init(white: 0.08, alpha: 1)); dm.roughness = 1.0
        add(bottom, material: dm)

        // Flagstick standing in the cup, the disco flag on top. Shorter than a real 7 ft stick (about 4 ft, like the 2D
        // drawing) so the flag is in view from the golfer's eye: a real stick's top is above the picture.
        let stickH: Float = 1.15 + Float(depth)
        var sm = PhysicallyBasedMaterial(); sm.baseColor = .init(tint: .init(white: 0.97, alpha: 1)); sm.roughness = 0.35
        let stick = ModelEntity(mesh: .generateCylinder(height: stickH, radius: 0.0064), materials: [sm])
        stick.position = SIMD3(0, Float(hc - depth) + stickH / 2, Float(-cz))
        lit(stick); ground.addChild(stick)
        self.stick = stick
        // Disco flag on top (Jonathan, 2026-12-28): a waving flag covered in mirror sequins. After a made putt it drops
        // down the stick and turns into the disco ball (the ball is hidden until then).
        holeY = Float(hc); cupZ = Float(-cz)
        flagTopY = Float(hc - depth) + stickH - 0.02
        discoTopY = flagTopY - Float(Self.flagH) / 2
        var mirror = PhysicallyBasedMaterial()
        mirror.baseColor = .init(tint: .init(white: 0.92, alpha: 1)); mirror.metallic = 1.0; mirror.roughness = 0.06
        var core = PhysicallyBasedMaterial(); core.baseColor = .init(tint: .init(white: 0.12, alpha: 1)); core.roughness = 0.8
        // The black-and-silver mirror-tile flag is back (Jonathan, 2026-12-30; the plain yellow one read as olive):
        // mirror sequins on both faces of a dark cloth. It fades out during the celebration.
        let pivot = Entity()
        let sequins = Self.sequinFlag()
        for (mesh, mat) in [(sequins.front, mirror), (sequins.back, mirror)] {
            if let res = try? MeshResource.generate(from: [Self.descriptor(mesh)]) {
                let e = ModelEntity(mesh: res, materials: [mat])
                e.components.set(ImageBasedLightReceiverComponent(imageBasedLight: discoLight))
                e.position = SIMD3(0.006, 0, 0); pivot.addChild(e)
            }
        }
        if let res = try? MeshResource.generate(from: [Self.descriptor(sequins.backing)]) {
            let e = ModelEntity(mesh: res, materials: [core]); lit(e)
            e.position = SIMD3(0.006, 0, 0); pivot.addChild(e)
        }
        pivot.position = SIMD3(0, flagTopY, cupZ)
        ground.addChild(pivot)
        flag = pivot
        let ball = Entity()
        // Saturday Floor mirror ball: glowing facets in groups (silvers, colours), a black core, and its string.
        facetGroups = Self.discoFacets(radius: SaturdayFloor.ballRadiusM).enumerated().compactMap { g, m in
            guard !m.indices.isEmpty, let res = try? MeshResource.generate(from: [Self.descriptor(m)]) else { return nil }
            let e = ModelEntity(mesh: res, materials: [facetMats[g % facetMats.count]])
            e.components.set(DynamicLightShadowComponent(castsShadow: false))
            ball.addChild(e)
            return e
        }
        facetState = -1
        let coreE = ModelEntity(mesh: .generateSphere(radius: Float(SaturdayFloor.ballRadiusM) * 0.95), materials: [Self.glow(.black)])
        coreE.components.set(DynamicLightShadowComponent(castsShadow: false))
        ball.addChild(coreE)
        let cordE = ModelEntity(mesh: .generateCylinder(height: 1, radius: 0.003), materials: [Self.glow(UIColor(white: 0.8, alpha: 1))])
        cordE.components.set(DynamicLightShadowComponent(castsShadow: false))
        cordE.isEnabled = false
        ground.addChild(cordE)
        cord = cordE
        ball.position = SIMD3(0, holeY + SaturdayFloor.ballStartM, cupZ)
        ball.isEnabled = false
        ground.addChild(ball)
        disco = ball
        buildFloor(s, b, cz)
    }

    /// Saturday Floor: a square floor of 1 ft tiles draped on the green (it follows the slope, `tileLift` above it),
    /// the cup where four tiles meet. Each tile is a coloured border around a softer cream-tinted middle. Grouped by
    /// ring (distance from the cup, in tiles) and colour slot, so a ring lights as one and the beat changes a few
    /// materials, never the shapes. Under it, the dark room (`veil`): ground cover and a burgundy sky dome.
    private func buildFloor(_ s: GreenSurface, _ b: Double, _ cz: Double) {
        floor.children.removeAll(); floorGroups = []; glowGroups = []; floorState = []
        let tile = SaturdayFloor.tileSize, gap = SaturdayFloor.tileGap, n = SaturdayFloor.floorHalfTiles
        let lift = SaturdayFloor.tileLift
        func h(_ x: Double, _ z: Double) -> Float { Float(s.height(x, z) * b + lift) }
        var borders: [Int: [GreenMesh]] = [:], glows: [Int: [GreenMesh]] = [:]
        for j in -n..<n {
            for i in -n..<n {
                let xc = (Double(i) + 0.5) * tile, zc = cz + (Double(j) + 0.5) * tile
                let ring = Int(hypot(xc, zc - cz) / tile) + 1
                let slot = ((i + 2 * j) % 4 + 4) % 4
                // 4 x 4 corners: outer edge, middle's edge, middle's edge, outer edge (both ways). Middle cell = glow.
                let half = tile / 2 - gap / 2, inner = half * SaturdayFloor.glowFrac
                let cuts = [-half, -inner, inner, half]
                var border = GreenMesh(), glow = GreenMesh()
                for (cv, dz) in cuts.enumerated() {
                    for (cu, dx) in cuts.enumerated() where !(cu == 3 || cv == 3) {
                        let x0 = xc + dx, x1 = xc + cuts[cu + 1], z0 = zc + dz, z1 = zc + cuts[cv + 1]
                        var m = cu == 1 && cv == 1 ? glow : border
                        let base = UInt32(m.positions.count)
                        for (x, z) in [(x0, z0), (x1, z0), (x0, z1), (x1, z1)] {
                            m.positions.append(SIMD3(Float(x), h(x, z), Float(-z)))
                            m.normals.append(SIMD3(0, 1, 0)); m.uvs.append(.zero)
                        }
                        m.indices += [base, base + 1, base + 2, base + 1, base + 3, base + 2,
                                      base, base + 2, base + 1, base + 1, base + 2, base + 3]
                        if cu == 1 && cv == 1 { glow = m } else { border = m }
                    }
                }
                var bg = borders[ring] ?? [GreenMesh](repeating: GreenMesh(), count: 4)
                var gg = glows[ring] ?? [GreenMesh](repeating: GreenMesh(), count: 4)
                bg[slot].append(border); gg[slot].append(glow)
                borders[ring] = bg; glows[ring] = gg
            }
        }
        func entities(_ meshes: [GreenMesh], _ mats: [UnlitMaterial]) -> [ModelEntity] {
            meshes.enumerated().map { slot, m in
                guard !m.indices.isEmpty, let res = try? MeshResource.generate(from: [Self.descriptor(m)]) else { return ModelEntity() }
                let e = ModelEntity(mesh: res, materials: [mats[slot]])
                e.components.set(DynamicLightShadowComponent(castsShadow: false))
                floor.addChild(e)
                return e
            }
        }
        for ring in borders.keys.sorted() {
            floorGroups.append(entities(borders[ring]!, tileDim))
            glowGroups.append(entities(glows[ring]!, glowDim))
            floorState.append([Int](repeating: -99, count: 4))
        }
        // The cup on the floor: a black hole with a white rim.
        let cupR = PuttSim.cupRadiusM
        var hole = GreenMesh(), rim = GreenMesh()
        let seg = 48
        hole.positions.append(SIMD3(0, h(0, cz) + 0.002, Float(-cz))); hole.normals.append(SIMD3(0, 1, 0)); hole.uvs.append(.zero)
        for k in 0...seg {
            let a = Double(k) / Double(seg) * 2 * .pi, x = cupR * cos(a), z = cz + cupR * sin(a)
            hole.positions.append(SIMD3(Float(x), h(x, z) + 0.002, Float(-z))); hole.normals.append(SIMD3(0, 1, 0)); hole.uvs.append(.zero)
            if k > 0 { hole.indices += [0, UInt32(k), UInt32(k + 1), 0, UInt32(k + 1), UInt32(k)] }
        }
        rim.append(GreenMesh.ribbon(surface: s, boost: b, points: (0...seg).map { k in
            let a = Double(k) / Double(seg) * 2 * .pi
            return (cupR * cos(a), cz + cupR * sin(a))
        }, width: 0.008, lift: lift + 0.003))
        for (m, c) in [(hole, UIColor.black), (rim, UIColor.white)] {
            if let res = try? MeshResource.generate(from: [Self.descriptor(m)]) {
                let e = ModelEntity(mesh: res, materials: [Self.glow(c)])
                e.components.set(DynamicLightShadowComponent(castsShadow: false))
                floor.addChild(e)
            }
        }
        floor.isEnabled = false
        ground.addChild(floor)
        buildVeil(s, b, cz)
    }

    /// The dark room: ground cover draped on the green (a disc around the cup, `coverLift` up) and a dome over it,
    /// burgundy from the top down to the horizon and dark below. Both unlit; faded in with the floor.
    private func buildVeil(_ s: GreenSurface, _ b: Double, _ cz: Double) {
        veil.children.removeAll()
        let R = Double(SaturdayFloor.veilRadius), lift = SaturdayFloor.coverLift
        var m = GreenMesh()
        let seg = 96
        var radii: [Double] = [0]
        var r = 0.0
        while r < R { r = min(R, r + 0.12 + r * 0.06); radii.append(r) }   // fine near the cup, coarser far away
        for rr in radii {
            for k in 0...seg {
                let a = Double(k) / Double(seg) * 2 * .pi, x = rr * cos(a), z = cz + rr * sin(a)
                m.positions.append(SIMD3(Float(x), Float(s.height(x, z) * b + lift), Float(-z)))
                m.normals.append(SIMD3(0, 1, 0)); m.uvs.append(.zero)
            }
        }
        let row = UInt32(seg + 1)
        for j in 0..<UInt32(radii.count - 1) {
            for i in 0..<UInt32(seg) {
                let p = j * row + i, q = p + 1, r2 = p + row, s2 = r2 + 1
                m.indices += [p, q, r2, q, s2, r2, p, r2, q, q, r2, s2]
            }
        }
        if let res = try? MeshResource.generate(from: [Self.descriptor(m)]) {
            let e = ModelEntity(mesh: res, materials: [Self.glow(SaturdayFloor.groundColor)])
            e.components.set(DynamicLightShadowComponent(castsShadow: false))
            veil.addChild(e)
        }
        if let img = Self.roomSky(), let tex = try? TextureResource.generate(from: img, options: .init(semantic: .color)),
           let mesh = try? MeshResource.generate(from: [Self.skyDome(radius: SaturdayFloor.veilRadius)]) {
            var mat = UnlitMaterial(applyPostProcessToneMap: false); mat.color = .init(tint: .white, texture: .init(tex))
            let e = ModelEntity(mesh: mesh, materials: [mat])
            e.position = SIMD3(0, Float(s.height(0, cz) * b), Float(-cz))
            e.components.set(DynamicLightShadowComponent(castsShadow: false))
            veil.addChild(e)
        }
        veil.isEnabled = false
        ground.addChild(veil)
    }

    /// The dome's picture, top to bottom: `skyTop` to `skyHorizon` at the middle (the horizon), then ground colour.
    static func roomSky() -> CGImage? {
        let w = 4, hgt = 256
        guard let ctx = CGContext(data: nil, width: w, height: hgt, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        for y in 0..<hgt {
            let f = Double(y) / Double(hgt - 1)          // 0 top ... 1 bottom (drawing from the top)
            let c: UIColor = f < 0.5 ? SaturdayFloor.skyTop.mixed(with: SaturdayFloor.skyHorizon, by: CGFloat(pow(f / 0.5, 2)))
                                     : SaturdayFloor.groundColor
            ctx.setFillColor(c.cgColor)
            ctx.fill(CGRect(x: 0, y: hgt - 1 - y, width: w, height: 1))   // CG rows run bottom-up
        }
        return ctx.makeImage()
    }

    /// A colour that glows: unlit, and kept out of the scene's tone mapping so it shows as chosen.
    static func glow(_ c: UIColor) -> UnlitMaterial {
        var m = UnlitMaterial(applyPostProcessToneMap: false)
        m.color = .init(tint: c)
        return m
    }

    /// Trees, softer and farther (2026-12-30: they read as dark floating blobs): farther out, crowns that start on
    /// the trunk and overlap, lighter leaves, and a haze that grows with distance (the far ones fade toward the sky).
    private func buildTrees(_ s: GreenSurface, _ b: Double, _ cz: Double) {
        var rng = SplitMix64(seed: s.seed &+ 0x7EE5)
        let clump = MeshResource.generateSphere(radius: 1), trunk = MeshResource.generateCylinder(height: 1, radius: 1)
        let leafTex = texture("leaves", GrassTextures.leaves)
        let shades: [UIColor] = [UIColor(red: 0.85, green: 1.0, blue: 0.85, alpha: 1), UIColor(red: 1.0, green: 1.0, blue: 0.8, alpha: 1),
                                 UIColor(red: 0.75, green: 0.9, blue: 0.85, alpha: 1)]
        let haze = UIColor(red: 0.78, green: 0.86, blue: 0.92, alpha: 1)
        let hazeLevels: [CGFloat] = [0.3, 0.5, 0.7]
        // [haze level][shade]
        let leaves = hazeLevels.map { hz in shades.map { tint -> PhysicallyBasedMaterial in
            var m = PhysicallyBasedMaterial()
            let t = tint.mixed(with: haze, by: hz)
            m.baseColor = leafTex.map { .init(tint: t, texture: Self.repeatTex($0)) } ?? .init(tint: t)
            m.emissiveColor = .init(color: haze.scaled(0.5 * hz))   // haze glows a little: far trees don't go black
            m.roughness = 0.95
            return m
        } }
        let barks = hazeLevels.map { hz -> PhysicallyBasedMaterial in
            var m = PhysicallyBasedMaterial()
            m.baseColor = .init(tint: UIColor(red: 0.28, green: 0.21, blue: 0.15, alpha: 1).mixed(with: haze, by: hz)); m.roughness = 1.0
            return m
        }
        let tree = Entity()
        let near = 60.0, far = 150.0
        for _ in 0..<80 {
            let a = rng.uniform(0...(2 * .pi)), r = rng.uniform(near...far)
            let hzIdx = min(2, Int((r - near) / (far - near) * 3))
            let x = r * cos(a), z = cz + r * sin(a)
            let y = Float(s.height(x, z) * b)
            let h = Float(rng.uniform(3...6)), w = Float(rng.uniform(0.2...0.35))
            let tr = ModelEntity(mesh: trunk, materials: [barks[hzIdx]])
            tr.scale = SIMD3(w, h, w); tr.position = SIMD3(Float(x), y + h / 2, Float(-z))
            tree.addChild(tr)
            let crownR = Float(rng.uniform(2.5...4.5)), crownH = Float(rng.uniform(3.5...6))
            let mat = leaves[hzIdx][Int(rng.next() % UInt64(shades.count))]
            for _ in 0..<12 {
                let cr = ModelEntity(mesh: clump, materials: [mat])
                let u = Float(rng.uniform(-1...1)), v = Float(rng.uniform(0...1)), q = Float(rng.uniform(-1...1))
                let sc = crownR * Float(rng.uniform(0.4...0.65)) * (1 - 0.3 * v)
                cr.scale = SIMD3(sc, sc * 0.9, sc)
                // Crowns start down on the trunk (no gap under them) and overlap.
                cr.position = SIMD3(Float(x) + u * crownR * 0.5, y + h * 0.7 + v * crownH, Float(-z) + q * crownR * 0.5)
                tree.addChild(cr)
            }
        }
        for e in tree.children { lit(e) }
        ground.addChild(tree)
    }

    // MARK: per frame

    func frame(dt: Double) {
        t += dt
        RenderStats.shared.frame(dt)
        guard let c = config else { return }
        let now = Date()
        let s = c.surface, b = c.boost, ft = Self.ft
        let bp = ballAt?(now) ?? (x: 0, z: 0, drop: 0)
        let bx = bp.x * ft, bz = bp.z * ft
        let p = SIMD3(Float(bx), Float(s.height(bx, bz) * b + Self.ballR - bp.drop * 0.08), Float(-bz))
        if let last = lastBall {   // roll: turn about the axis across the motion
            let d = p - last, dist = simd_length(SIMD2(d.x, d.z))
            if dist > 1e-5, dist < 0.5 {
                let axis = simd_normalize(SIMD3(-d.z, 0, d.x))
                ball.orientation = simd_quatf(angle: -dist / Float(Self.ballR), axis: axis) * ball.orientation
            }
        }
        lastBall = p
        ball.position = p
        ball.isEnabled = bp.drop < 1

        // Crouched golfer's eye about 1 m up, 2 m behind the ball, along the aim. While the ball rolls the camera moves
        // half as far as the ball and keeps looking at it, so the ball, the hole and the flagstick stay in view.
        let dx = sin(aimRad), dz = cos(aimRad), target = c.targetFt * ft
        let moving = bx * bx + bz * bz > 1e-6
        let back = 2.0
        let ex = (moving ? bx * 0.5 : 0) - dx * back, ez = (moving ? bz * 0.5 : 0) - dz * back
        let lx = moving ? bx + dx * 0.4 : dx * target * 0.55, lz = moving ? bz + dz * 0.4 : dz * target * 0.55
        let eye = SIMD3(Float(ex), Float(s.height(ex, ez) * b + 1.0), Float(-ez))
        let look = SIMD3(Float(lx), Float(s.height(lx, lz) * b + 0.15), Float(-lz))
        let k = Float(1 - exp(-dt * 2.5))
        camEye = camEye.map { $0 + (eye - $0) * k } ?? eye
        camLook = camLook.map { $0 + (look - $0) * k } ?? look
        // Made-putt replay: fly down to just short of the cup (on the start-hole line, a little to the side), looking into it.
        let zoom = Float(zoomAt?(now) ?? 0)
        if zoom > 0.001 {
            // The hole is straight ahead at (0, target); the ball comes from the start, so stand on that line.
            let hx = 0.0, hz = target, hy = Float(s.height(hx, hz) * b)
            let lower = Float(partyStart.map { PuttLabModel.discoLower(now.timeIntervalSince($0)) } ?? 0)
            let zx = hx + 0.18, zz = hz - 0.75 - 0.45 * Double(lower)   // back a little to see the ball come down
            let zEye = SIMD3(Float(zx), max(Float(s.height(zx, zz) * b), hy) + 0.38 + 0.06 * lower, Float(-zz))
            let zLook = SIMD3(Float(hx), hy + 0.01 + 0.22 * lower, Float(-hz))
            camera.look(at: camLook! + (zLook - camLook!) * zoom, from: camEye! + (zEye - camEye!) * zoom, relativeTo: nil)
        } else {
            camera.look(at: camLook!, from: camEye!, relativeTo: nil)
        }
        // Saturday Floor: during the celebration, pull back and up so the whole floor fills most of the view's width,
        // with room below it for the text. Reduce Motion: the camera stays put (the floor only fades in).
        let party = Float(SaturdayFloor.level(partyE(now)))
        if party > 0.001 && !reduceMotion {
            let f = floorFrame(c)
            let eye0 = camera.position(relativeTo: nil)
            let fwd0 = camera.orientation(relativeTo: nil).act(SIMD3<Float>(0, 0, -1))
            let look0 = eye0 + fwd0 * simd_length(f.look - eye0)
            camera.look(at: look0 + (f.look - look0) * party, from: eye0 + (f.eye - eye0) * party, relativeTo: nil)
        }

        // Dots ride the grid lines (same FlowDots as the 2D view).
        let celebrating = SaturdayFloor.level(partyE(now)) > 0.01
        let dots = showDots && !celebrating ? (dotsAt?(now) ?? []) : []
        for (i, e) in dotPool.enumerated() {
            guard i < dots.count else { e.isEnabled = false; continue }
            let d = dots[i], x = d.x * ft, z = d.z * ft
            let fade = max(min(d.age / 0.4, 1) * min((d.life - d.age) / 0.6, 1), 0)
            e.isEnabled = fade > 0.02
            e.position = SIMD3(Float(x), Float(s.height(x, z) * b + 0.007), Float(-z))
            e.scale = SIMD3(repeating: Float(fade))
        }
        framePart(c, now: now, dt: dt)
    }

    static let flagW = 0.5, flagH = 0.34 // m

    /// The disco flag: mirror sequins in rows on both faces of a dark waving cloth. Each sequin is flat and tilted a
    /// little at random, so they catch the light one by one as the flag swings.
    static func sequinFlag() -> (front: GreenMesh, back: GreenMesh, backing: GreenMesh) {
        func surf(_ u: Double, _ v: Double) -> SIMD3<Double> {
            SIMD3(u * flagW, -v * flagH - u * 0.04, 0.03 * u * sin(u * 7 + v * 1.5))
        }
        var front = GreenMesh(), back = GreenMesh(), backing = GreenMesh()
        let cols = 18, rows = 12
        for j in 0..<rows {
            for i in 0..<cols {
                let u0 = Double(i) / Double(cols), u1 = Double(i + 1) / Double(cols)
                let v0 = Double(j) / Double(rows), v1 = Double(j + 1) / Double(rows)
                let um = (u0 + u1) / 2, vm = (v0 + v1) / 2, c = surf(um, vm)
                let tu = surf(um + 0.01, vm) - surf(um - 0.01, vm), tv = surf(um, vm + 0.01) - surf(um, vm - 0.01)
                var n = simd_normalize(simd_cross(tv, tu))
                let k = Double(j * cols + i)
                n = simd_normalize(n + SIMD3(0.3 * sin(k * 12.9898), 0.3 * sin(k * 78.233), 0))
                for (mesh, side) in [(0, 1.0), (1, -1.0)] {
                    var m = mesh == 0 ? front : back
                    let base = UInt32(m.positions.count)
                    for (u, v) in [(u0, v0), (u1, v0), (u1, v1), (u0, v1)] {
                        let p = c + (surf(u, v) - c) * 0.84 + n * 0.0015 * side
                        m.positions.append(SIMD3<Float>(p)); m.normals.append(SIMD3<Float>(n * side)); m.uvs.append(.zero)
                    }
                    m.indices += [base, base + 1, base + 2, base, base + 2, base + 3, base, base + 2, base + 1, base, base + 3, base + 2]
                    if mesh == 0 { front = m } else { back = m }
                }
            }
        }
        let bc = 16, br = 8
        for j in 0...br {
            for i in 0...bc {
                let u = Double(i) / Double(bc), v = Double(j) / Double(br)
                backing.positions.append(SIMD3<Float>(surf(u, v))); backing.normals.append(SIMD3(0, 0, 1)); backing.uvs.append(.zero)
            }
        }
        let rw = UInt32(bc + 1)
        for j in 0..<UInt32(br) {
            for i in 0..<UInt32(bc) {
                let p = j * rw + i, q = p + 1, r2 = p + rw, s2 = r2 + 1
                backing.indices += [p, r2, q, q, r2, s2, p, q, r2, q, s2, r2]
            }
        }
        return (front, back, backing)
    }

    /// The disco ball (always turning) and, after a made putt, the party: ball down the stick over the cup, flashing
    /// floor tiles, turning light spots and beams, the sun dimmed.
    /// Seconds since the ball dropped (Saturday Floor), or -1 when there is no celebration.
    private func partyE(_ now: Date) -> Double { partyStart.map { now.timeIntervalSince($0) } ?? -1 }

    private func framePart(_ c: Config, now: Date, dt: Double) {
        let e = partyE(now)
        let level = Float(SaturdayFloor.level(e))
        // Reduce Motion: a still, lit version: nothing moves, the floor and ball only fade.
        let lower = reduceMotion ? (level > 0 ? 1 : 0) : Float(SaturdayFloor.ballLower(e))
        discoSpin += reduceMotion ? 0 : Float(dt) * (0.6 + 1.6 * level)
        // Mirror ball: lowers in over the cup as the flag fades out (crossfade, no pop); back up as it ends.
        let hang = holeY + SaturdayFloor.ballHangM, top = holeY + SaturdayFloor.ballStartM
        let ballY = top + (hang - top) * lower
        disco?.isEnabled = level > 0.01
        disco?.position = SIMD3(0, ballY, cupZ)
        // The string: from the top of the ball straight up, out of view.
        let cordBottom = ballY + Float(SaturdayFloor.ballRadiusM), cordTop = holeY + SaturdayFloor.cordTopM
        cord?.isEnabled = level > 0.01
        cord?.position = SIMD3(0, (cordBottom + cordTop) / 2, cupZ)
        cord?.scale = SIMD3(1, max(cordTop - cordBottom, 0.01), 1)
        cord?.components.set(OpacityComponent(opacity: level))
        // Twinkle: on each beat the silvers and the colours move on one (never faster than the beat).
        let fBeat = reduceMotion || level <= 0.01 ? 0 : Int(max(e, 0) / SaturdayFloor.beatS)
        if fBeat != facetState {
            facetState = fBeat
            for (g, f) in facetGroups.enumerated() {
                let m = g < 3 ? (g + fBeat) % 3 : g < 7 ? 3 + (g - 3 + fBeat) % 4 : 7
                f.model?.materials = [facetMats[m]]
            }
        }
        disco?.scale = SIMD3(repeating: 1)
        disco?.orientation = simd_quatf(angle: discoSpin, axis: SIMD3(0, 1, 0))
        disco?.components.set(OpacityComponent(opacity: level))
        let flagShown = 1 - level
        flag?.isEnabled = flagShown > 0.01
        stick?.isEnabled = flagShown > 0.01
        flag?.components.set(OpacityComponent(opacity: flagShown))
        stick?.components.set(OpacityComponent(opacity: flagShown))
        flag?.position = SIMD3(0, flagTopY, cupZ)
        flag?.orientation = simd_quatf(angle: reduceMotion ? 0.35 : Float(0.35 + 0.12 * sin(t * 1.3) + 0.05 * sin(t * 3.1)),
                                       axis: SIMD3(0, 1, 0))
        // Lights down: sun and sky light to ~10%, a dark veil over the sky; the floor and beams are unlit, so they glow.
        sun.light.intensity = 4200 * (1 - 0.9 * level)
        if abs(level - lastLevel) > 0.005 || (level == 0 && lastLevel != 0) {
            lastLevel = level
            if var c = ibl { c.intensityExponent = 0.4 - 3.3 * level; iblEntity.components.set(c) }
        }
        let on = level > 0.01
        party.isEnabled = on
        floor.isEnabled = on
        veil.isEnabled = on
        if on != lastOn {
            lastOn = on
            gridEntity?.isEnabled = !on                 // the slope grid, aim line and other balls step aside,
            holeRings?.isEnabled = !on                  // and come back as they were
            aimLayer.isEnabled = !on
            for (i, e) in markerPool.enumerated() { e.isEnabled = !on && i < markers.count }
            sun.shadow = on ? nil : sunShadow           // no shadows on the floor (the mirror ball's was a smudge)
        }
        guard on else { return }
        party.components.set(OpacityComponent(opacity: level))
        // Fully solid while held: opacity only during the fades in and out.
        for e in [floor, veil] {
            if level >= 0.999 { e.components.remove(OpacityComponent.self) }
            else { e.components.set(OpacityComponent(opacity: level)) }
        }
        // Tiles: rings light outward from the cup (a cream flash as each lights), then every beat a short pulse and
        // each tile moves on one colour. Materials change only when a group's state changes (a pulse and a settle
        // per beat at most); the shapes never change.
        let beat = reduceMotion ? 0 : Int(max(e, 0) / SaturdayFloor.beatS)
        let pulsing = !reduceMotion && beat > 0 && e - Double(beat) * SaturdayFloor.beatS < SaturdayFloor.pulseS
        let nRings = floorGroups.count
        for (k, row) in floorGroups.enumerated() {
            let litAt = reduceMotion ? 0 : SaturdayFloor.ringLightsAt(k + 1, of: nRings)
            for (slot, g) in row.enumerated() {
                let state: Int
                if e < litAt { state = -1 }                                              // not lit yet
                else if !reduceMotion && e < litAt + SaturdayFloor.flashS { state = -2 }  // the leading ring's flash
                else { state = (slot + beat) % 4 + (pulsing ? 4 : 0) }                    // 4...7: pulse
                guard state != floorState[k][slot] else { continue }
                floorState[k][slot] = state
                let tileMat: UnlitMaterial, glowMat: UnlitMaterial
                switch state {
                case -1: (tileMat, glowMat) = (tileDim[slot], glowDim[slot])
                case -2: (tileMat, glowMat) = (tileFlash, glowFlash)
                case 4...: (tileMat, glowMat) = (tilePulse[state - 4], glowPulse[state - 4])
                default: (tileMat, glowMat) = (tileLit[state], glowLit[state])
                }
                g.model?.materials = [tileMat]
                glowGroups[k][slot].model?.materials = [glowMat]
            }
        }
        let s = c.surface, b = c.boost, hz = Double(-cupZ)
        let from = SIMD3<Float>(0, ballY, cupZ)
        var k = 0
        for (i, spot) in spots.enumerated() {
            let r = 0.2 + (SaturdayFloor.beamReach - 0.2) * GrooveDrop.rand(i, 1)
            let a = GrooveDrop.rand(i, 2) * 2 * .pi + Double(discoSpin) * (0.5 + 0.3 * GrooveDrop.rand(i, 3))
            let x = r * cos(a), z = hz + r * sin(a)
            let p = SIMD3(Float(x), Float(s.height(x, z) * b + SaturdayFloor.tileLift), Float(-z))
            spot.position = p
            spot.isEnabled = false                     // the tiles are the light now; beams still land here
            if i % 3 == 0, k < beams.count {
                // Cone: apex at the ball, opening toward the floor (mesh: apex at 0, base at -y 1, radius 1).
                let d = p - from, len = simd_length(d), w = Float(SaturdayFloor.beamFootM) * (0.7 + 0.6 * Float(GrooveDrop.rand(i, 5)))
                beams[k].position = from
                beams[k].scale = SIMD3(w, len, w)
                beams[k].orientation = simd_quatf(from: SIMD3(0, -1, 0), to: d / max(len, 1e-4))
                k += 1
            }
        }
    }

    /// Celebration camera: low, on the start-to-hole line, looking across the floor. Set by where three things land
    /// on the screen: the horizon (gives the tilt), the floor's far edge and its near edge (give the height and the
    /// distance). The near edge runs past the sides, as in the picture; below it is the text strip.
    private func floorFrame(_ c: Config) -> (eye: SIMD3<Float>, look: SIMD3<Float>) {
        let H = Double(SaturdayFloor.floorHalfTiles) * SaturdayFloor.tileSize, cz = c.targetFt * Self.ft
        let tv = tan(Double(Self.fovY) / 2 * .pi / 180)
        let tilt = atan(SaturdayFloor.horizonY * tv)
        let dNear = tilt - atan(SaturdayFloor.nearEdgeY * tv), dFar = tilt - atan(SaturdayFloor.farEdgeY * tv)  // below level
        let h = 2 * H / (1 / tan(dFar) - 1 / tan(dNear))
        let back = H + h / tan(dNear)
        let eye = SIMD3<Float>(0, holeY + Float(h), cupZ + Float(back))
        let look = eye + SIMD3<Float>(0, -Float(sin(tilt)), -Float(cos(tilt))) * 5
        return (eye, look)
    }

    /// A mirror ball's tiles: latitude bands of flat square-ish facets with small gaps, sorted into 8 groups
    /// (silver 0-2, colours 3-6, white 7) by a fixed random pick, so the ball looks the same every time.
    static func discoFacets(radius R: Double) -> [GreenMesh] {
        var groups = [GreenMesh](repeating: GreenMesh(), count: 8)
        let bands = 16
        var idx = 0
        for j in 0..<bands {
            let la0 = -Double.pi / 2 + Double.pi * Double(j) / Double(bands), la1 = la0 + Double.pi / Double(bands)
            let lm = (la0 + la1) / 2, n = max(6, Int((Double(bands) * 2 * cos(lm)).rounded()))
            for i in 0..<n {
                idx += 1
                let w = 2 * Double.pi / Double(n), lo0 = Double(i) * w, lo1 = lo0 + w, lom = lo0 + w / 2
                func dir(_ la: Double, _ lo: Double) -> SIMD3<Double> { SIMD3(cos(la) * cos(lo), sin(la), cos(la) * sin(lo)) }
                let c = dir(lm, lom) * R
                let nrm = SIMD3<Float>(simd_normalize(dir(lm, lom)))
                let g = GrooveDrop.rand(idx, 7) < SaturdayFloor.facetColorShare ? 3 + Int(GrooveDrop.rand(idx, 8) * 5) % 5
                                                                               : Int(GrooveDrop.rand(idx, 9) * 3) % 3
                var m = groups[g]
                let base = UInt32(m.positions.count)
                for (la, lo) in [(la0, lo0), (la0, lo1), (la1, lo1), (la1, lo0)] {
                    let p = c + (dir(la, lo) * R - c) * 0.86
                    m.positions.append(SIMD3<Float>(p)); m.normals.append(nrm); m.uvs.append(.zero)
                }
                m.indices += [base, base + 1, base + 2, base, base + 2, base + 3, base, base + 2, base + 1, base, base + 3, base + 2]
                groups[g] = m
            }
        }
        return groups
    }

    /// A beam: an open cone, apex at the origin, its base a circle of radius 1 at y = -1 (scaled per beam).
    static func beamCone() -> GreenMesh {
        var m = GreenMesh()
        let n = 20
        m.positions.append(.zero); m.normals.append(SIMD3(0, 1, 0)); m.uvs.append(.zero)
        for k in 0...n {
            let a = Float(k) / Float(n) * 2 * .pi
            m.positions.append(SIMD3(cos(a), -1, sin(a))); m.normals.append(SIMD3(cos(a), 0, sin(a))); m.uvs.append(.zero)
        }
        for k in 1...UInt32(n) { m.indices += [0, k, k + 1, 0, k + 1, k] }   // both sides
        return m
    }

    /// The cup's centre on screen (points), nil if behind the camera.
    func holeOnScreen(size: CGSize) -> CGPoint? {
        guard let c = config, size.width > 0, size.height > 0 else { return nil }
        let hz = c.targetFt * Self.ft
        let p = SIMD4<Float>(0, Float(c.surface.height(0, hz) * c.boost), Float(-hz), 1)
        let q = camera.transformMatrix(relativeTo: nil).inverse * p
        guard q.z < -0.01 else { return nil }
        let tanY = tan(Double(Self.fovY) * .pi / 360), aspect = size.width / size.height
        let nx = Double(q.x / -q.z) / (tanY * aspect), ny = Double(q.y / -q.z) / tanY
        return CGPoint(x: (nx + 1) / 2 * size.width, y: (1 - ny) / 2 * size.height)
    }

    /// Tap: the point on the green under the finger, as an aim angle (radians, right positive).
    func aim(at pt: CGPoint, size: CGSize) -> Double? {
        guard let c = config, size.width > 0, size.height > 0 else { return nil }
        let m = camera.transformMatrix(relativeTo: nil)
        let tanY = tan(Double(Self.fovY) * .pi / 360), aspect = size.width / size.height
        let nx = (2 * pt.x / size.width - 1) * tanY * aspect, ny = (1 - 2 * pt.y / size.height) * tanY
        let dc = simd_normalize(SIMD4<Float>(Float(nx), Float(ny), -1, 0))
        let dirW = m * dc
        let dir = simd_normalize(SIMD3(dirW.x, dirW.y, dirW.z)), o = SIMD3(m.columns.3.x, m.columns.3.y, m.columns.3.z)
        var tt: Float = 0
        while tt < 40 {
            let q = o + dir * tt
            let x = Double(q.x), z = Double(-q.z)
            if Double(q.y) <= c.surface.height(x, z) * c.boost {
                return z > 0.15 ? atan2(x, z) : nil
            }
            tt += 0.01
        }
        return nil
    }

    // MARK: helpers

    private func lit(_ e: Entity) {
        e.components.set(ImageBasedLightReceiverComponent(imageBasedLight: iblEntity))
    }

    private func add(_ mesh: GreenMesh, material: any RealityKit.Material) {
        guard !mesh.indices.isEmpty, let res = try? MeshResource.generate(from: [Self.descriptor(mesh)]) else { return }
        let e = ModelEntity(mesh: res, materials: [material])
        lit(e)
        ground.addChild(e)
    }

    private func overlay(_ mesh: GreenMesh, color: UIColor, opacity: Float) -> ModelEntity? {
        guard !mesh.indices.isEmpty, let res = try? MeshResource.generate(from: [Self.descriptor(mesh)]) else { return nil }
        var m = UnlitMaterial(color: color)
        m.blending = .transparent(opacity: .init(floatLiteral: opacity))
        let e = ModelEntity(mesh: res, materials: [m])
        e.components.set(DynamicLightShadowComponent(castsShadow: false))
        return e
    }

    private func texture(_ key: String, _ make: () -> CGImage?) -> TextureResource? {
        if let t = textures[key] { return t }
        guard let img = make(), let t = try? TextureResource.generate(from: img, options: .init(semantic: .color)) else { return nil }
        textures[key] = t
        return t
    }

    private func pbr(_ tex: TextureResource?, repeating: Bool, roughness: Float) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        if let tex { m.baseColor = .init(tint: .white, texture: repeating ? Self.repeatTex(tex) : .init(tex)) }
        m.roughness = .init(floatLiteral: roughness)
        m.metallic = 0.0
        return m
    }

    private static func repeatTex(_ t: TextureResource) -> MaterialParameters.Texture {
        let d = MTLSamplerDescriptor()
        d.sAddressMode = .repeat; d.tAddressMode = .repeat
        d.minFilter = .linear; d.magFilter = .linear; d.mipFilter = .linear
        d.maxAnisotropy = 8
        return .init(t, sampler: .init(d))
    }

    static func descriptor(_ m: GreenMesh) -> MeshDescriptor {
        var d = MeshDescriptor(name: "mesh")
        d.positions = MeshBuffers.Positions(m.positions)
        d.normals = MeshBuffers.Normals(m.normals)
        d.textureCoordinates = MeshBuffers.TextureCoordinates(m.uvs)
        d.primitives = .triangles(m.indices)
        return d
    }

    /// Inside-facing sphere for the sky; texture u = azimuth from +x toward +z (world -Z ahead), v = 0 at the top.
    static func skyDome(radius: Float) -> MeshDescriptor {
        var m = GreenMesh()
        let na = 64, ne = 32
        for j in 0...ne {
            let v = Double(j) / Double(ne), el = (0.5 - v) * .pi
            for i in 0...na {
                let u = Double(i) / Double(na), az = u * 2 * .pi
                let dir = SIMD3(Float(cos(el) * cos(az)), Float(sin(el)), Float(cos(el) * sin(az)))
                m.positions.append(dir * radius); m.normals.append(-dir)
                m.uvs.append(SIMD2(Float(u), Float(1 - v)))   // texture v runs bottom-up
            }
        }
        let row = UInt32(na + 1)
        for j in 0..<UInt32(ne) {
            for i in 0..<UInt32(na) {
                let p = j * row + i, q = p + 1, r = p + row, s = r + 1
                m.indices += [p, q, r, q, s, r, p, r, q, q, r, s]   // both sides: winding never hides it
            }
        }
        return descriptor(m)
    }
}

/// Frame times and memory, for the putt log (milestone 13 rules: fps during putts, memory not growing).
@MainActor
final class RenderStats {
    static let shared = RenderStats()
    private var frames: [(t: Double, dt: Double)] = []
    private var clock = 0.0

    func frame(_ dt: Double) {
        clock = CACurrentMediaTime()
        frames.append((clock, dt))
        if frames.count > 2000 { frames.removeFirst(frames.count - 2000) }
    }

    /// Median fps and the lowest fps over any 0.5 s, for frames in the last `seconds`; nil if not rendering.
    func summary(lastSeconds seconds: Double) -> (median: Double, low: Double)? {
        let now = CACurrentMediaTime()
        let recent = frames.filter { now - $0.t <= seconds && $0.dt > 0 }
        guard recent.count > 10, now - (recent.last?.t ?? 0) < 1 else { return nil }
        let fps = recent.map { 1 / $0.dt }.sorted()
        var low = Double.infinity, j = 0
        for i in recent.indices {
            while recent[i].t - recent[j].t > 0.5 { j += 1 }
            if recent[i].t - recent[recent.startIndex].t >= 0.5 {
                let span = recent[i].t - recent[j].t
                if span > 0.25 { low = min(low, Double(i - j) / span) }
            }
        }
        return (fps[fps.count / 2], low.isFinite ? low : fps[0])
    }

    /// App memory footprint (MB), as the system counts it.
    static func memoryMB() -> Double? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return kr == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : nil
    }
}
