// Windward Isles. The guest supplies the complete pose and the landmark flags.
// World X points east, Z points south, and the guest's vertical axis is Y.
import AppKit
import SceneKit
import simd

private let turn = 2 * Double.pi
private typealias Point3 = SIMD3<Double>

private func ground(_ x: Double, _ z: Double) -> Double {
    // Keep the three integer divisions in game.k separate at every sample.
    func hill(_ t: Double, _ width: Double, _ divisor: Double) -> Double {
        let phase = abs(t).truncatingRemainder(dividingBy: 2 * width)
        return floor((width - abs(phase - width)) / divisor)
    }
    return hill(x, 1024, 8) + hill(z, 1024, 10) + hill(x + z, 512, 12)
}

private func surface(_ x: Double, _ z: Double, lift: Double = 0) -> Point3 {
    Point3(x, ground(x, z) + lift, z)
}

// Each batch is an interleaved, unindexed triangle list. Bake the directional
// lighting into the faces so the entire meadow needs just one material.
private struct Mesh {
    private struct Vertex {
        let x, y, z, r, g, b, a: Float

        init(_ p: Point3, _ rgb: SIMD3<Float>) {
            x = Float(p.x)
            y = Float(p.y)
            z = Float(p.z)
            r = rgb.x
            g = rgb.y
            b = rgb.z
            a = 1
        }
    }
    private var vertices = [Vertex]()

    init(capacity: Int = 0) {
        vertices.reserveCapacity(capacity)
    }

    mutating func triangle(_ a: Point3, _ b: Point3, _ c: Point3, _ color: Int, _ light: Double = 1) {
        let tint = SIMD3<Float>(Float(color >> 16), Float(color >> 8 & 255), Float(color & 255))
        let rgb = tint * Float(light / 255)
        vertices.append(Vertex(a, rgb))
        vertices.append(Vertex(b, rgb))
        vertices.append(Vertex(c, rgb))
    }

    // Width and depth are half-extents, Y is the base. A zero top makes a cone.
    mutating func solid(_ x: Double, _ y: Double, _ z: Double, _ w: Double, _ h: Double, _ d: Double,
                        _ color: Int, top: Double = 1, sides: Int = 4, yaw: Double = 0) {
        let cosYaw = cos(yaw), sinYaw = sin(yaw)
        let scale = sides == 4 ? sqrt(2.0) : 1
        let arc = turn / Double(sides)
        let base = Point3(x, y, z), roof = Point3(x, y + h, z)
        func offset(_ i: Int) -> Point3 {
            let angle = (Double(i) + 0.5) * arc
            let u = w * cos(angle) * scale, v = d * sin(angle) * scale
            return Point3(u * cosYaw - v * sinYaw, 0, v * cosYaw + u * sinYaw)
        }
        var a = offset(0)
        for i in 1...sides {
            let b = offset(i)
            let light = 0.79 - 0.23 * cos(Double(i) * arc + yaw - 0.6)
            let p = roof + a * top
            triangle(base + a, base + b, p, color, light)
            if top != 0 {
                let q = roof + b * top
                triangle(base + b, q, p, color, light)
                triangle(p, q, roof, color, 1.12)
            }
            a = b
        }
    }

    mutating func shadow(_ x: Double, _ z: Double, _ w: Double, _ d: Double) {
        func edge(_ i: Int) -> Point3 {
            let a = Double(i) * turn / 8
            return surface(x + cos(a) * w, z + sin(a) * d, lift: 3)
        }
        let center = surface(x, z, lift: 3)
        for i in 0..<8 { triangle(edge(i), edge(i + 1), center, 0x578657) }
    }

    func geometry(_ material: SCNMaterial) -> SCNGeometry {
        let data = vertices.withUnsafeBytes { Data($0) }
        func source(_ semantic: SCNGeometrySource.Semantic, _ count: Int, _ offset: Int) -> SCNGeometrySource {
            SCNGeometrySource(data: data, semantic: semantic, vectorCount: vertices.count,
                              usesFloatComponents: true, componentsPerVector: count, bytesPerComponent: 4,
                              dataOffset: offset, dataStride: MemoryLayout<Vertex>.stride)
        }
        let triangles = SCNGeometryElement(data: nil, primitiveType: .triangles,
                                           primitiveCount: vertices.count / 3, bytesPerIndex: 4)
        let geometry = SCNGeometry(sources: [source(.vertex, 3, 0), source(.color, 4, 12)], elements: [triangles])
        geometry.firstMaterial = material
        return geometry
    }
}

private struct Island {
    let objects: [[Int]]
    private var seed: UInt32 = 5021

    init(_ frame: PlayFrame) {
        objects = frame.objects.filter { $0.count >= 5 }
    }

    // Reproduce the project's seeded layout, including the order of samples.
    private mutating func random() -> Double {
        seed = seed &* 1664525 &+ 1013904223
        return Double(seed) / 4294967296
    }

    mutating func terrain(_ material: SCNMaterial) -> SCNNode {
        var mesh = Mesh(capacity: 36_000)
        let a = Point3(-8500, -38, -8500), b = Point3(12500, -38, 12500)
        mesh.triangle(a, Point3(12500, -38, -8500), b, 0x4ababb)
        mesh.triangle(a, Point3(-8500, -38, 12500), b, 0x4ababb)
        for i in 0..<62 {
            let angle = Double(i) * 2.4, radius = 3550 + random() * 2300
            let x = 2048 + radius * cos(angle), z = 2048 + radius * sin(angle)
            let h = 550 + random() * 1350
            let mountain = i.isMultiple(of: 2) ? 0x407286 : 0x567699
            mesh.solid(x, -100, z, 1020, h, 1020, mountain, top: 0.04, sides: 7, yaw: angle)
            mesh.solid(x, h * 0.69 - 100, z, 345, h * 0.31, 345, 0xe3f1f2, top: 0.11, sides: 7, yaw: angle)
            if i.isMultiple(of: 2) {
                mesh.solid(x, 790 + random() * 650, z, 570, 65, 410, 0xfffee6, top: 0.76, sides: 7, yaw: angle)
            }
        }

        func cliff(_ u: Point3, _ v: Point3, _ light: Double) {
            let j = Point3(u.x, -100, u.z), k = Point3(v.x, -100, v.z)
            mesh.triangle(u, v, j, 0x806c55, light)
            mesh.triangle(v, j, k, 0x746954, light)
        }
        for x in stride(from: 0.0, to: 4096.0, by: 64) {
            for z in stride(from: 0.0, to: 4096.0, by: 64) {
                let a = surface(x, z), b = surface(x + 64, z)
                let p = surface(x, z + 64), q = surface(x + 64, z + 64)
                let sun = 0.08 * sin(x * 0.009 + z * 0.007)
                let light = 1 + sun + 0.08 * cos(z * 0.011 - x * 0.002) + 0.05 * random()
                mesh.triangle(a, b, p, 0x97be54, light)
                mesh.triangle(p, q, b, 0x97be54, light - 0.038)
                if x == 0 { cliff(a, p, light) }
                if z == 0 { cliff(a, b, light) }
                if x == 4032 { cliff(b, q, light) }
                if z == 4032 { cliff(p, q, light) }
            }
        }
        return SCNNode(geometry: mesh.geometry(material))
    }

    private mutating func outcrop(_ mesh: inout Mesh, _ object: [Int]) {
        let x = Double(object[1]), z = Double(object[2]), w = Double(object[3]), d = Double(object[4])
        let y = ground(x, z), h = 157 + random() * 34
        mesh.solid(x, y - 70, z, w, h + 70, d, 0x7e7375, top: 0.84)
        for j in 0..<9 {
            let a = Double(j) * turn / 9
            let u = x + cos(a) * w * 0.73, v = z + sin(a) * d * 0.73
            let top = h * (0.55 + 0.51 * random()), r = min(w, d) * (0.28 + 0.21 * random())
            mesh.solid(u, y - 58, v, r, top + 59, r, 0x998783, top: 0.82, sides: 6, yaw: a)
            mesh.solid(u, y + top - 10, v, r * 0.87, 16, r * 0.87, 0xa6bc4e, top: 0.91, sides: 6, yaw: a)
        }
        mesh.solid(x, y + h - 21, z, w * 0.87, 28, d * 0.87, 0x9cb858, top: 0.97)
        mesh.solid(x, y + h, z, w * 0.57, 48, d * 0.58, 0xa89682, top: 0.74, sides: 6)
        mesh.solid(x + 10, y + h + 43, z, w * 0.43, 11, d * 0.46, 0xb9cb64, top: 0.92, sides: 6)
        for i in 0..<3 {
            let u = x - w * 0.41 + Double(i) * 17, v = z - d * 0.29 + Double(i) * 30
            mesh.solid(u, y + h, v, 6, 45, 6, 0x7a523a)
            mesh.solid(u, y + h + 30, v, 33, 90 - Double(i) * 15, 33, 0x327959, top: 0, sides: 6)
        }
    }

    private func arch(_ mesh: inout Mesh, _ x: Double, _ z: Double) {
        let y = ground(x, z)
        for u in [x - 115, x + 115] {
            mesh.solid(u, y - 40, z, 35, 78, 36, 0xb09368)
            mesh.solid(u, y + 38, z, 26, 212, 27, 0xf2d79b, top: 0.85, sides: 8)
            for v in [44.0, 70, 210, 236] {
                mesh.solid(u, y + v, z, 29, 11, 30, 0x997248, top: 0.92, sides: 8)
            }
            mesh.solid(u, y + 247, z, 38, 27, 40, 0xf1d1a0)
            mesh.solid(u, y + 274, z, 27, 75, 27, 0x238b7e, top: 0)
        }
        mesh.solid(x, y + 270, z, 157, 33, 30, 0xecd49e, top: 0.94)
        mesh.solid(x, y + 302, z, 171, 11, 34, 0x367765)
        mesh.solid(x, y + 313, z, 73, 36, 30, 0xf8dda3, top: 0.27)
    }

    mutating func scenery(_ material: SCNMaterial) -> SCNNode {
        var mesh = Mesh(capacity: 142_000)
        for object in objects where object[0] == 0 { outcrop(&mesh, object) }
        let needles = [0x146555, 0x258663, 0x49a170]
        for i in 0..<330 {
            let x = 32 + random() * 4032, z = 32 + random() * 4032
            if abs(x - 2048) < 225 || objects.contains(where: {
                abs(x - Double($0[1])) < Double($0[3]) + 90 &&
                abs(z - Double($0[2])) < max(90, Double($0[4])) + 85
            }) { continue }
            let y = ground(x, z), h = 65 + random() * 175
            mesh.shadow(x + h * 0.14, z + h * 0.1, h * 0.35, h * 0.25)
            mesh.solid(x, y - 9, z, h * 0.05, h * 0.48, h * 0.05, 0x895442)
            for j in 0..<3 {
                let r = h * (0.30 - Double(j) * 0.053)
                let base = y + h * (0.21 + Double(j) * 0.207)
                mesh.solid(x, base, z, r, h * 0.49, r, needles[j], top: 0, sides: 7, yaw: Double(i))
            }
        }
        for i in 0..<5000 {
            let x = random() * 4096, z = random() * 4096, y = ground(x, z), h = 6 + random() * 13
            for j in [-1.0, 0, 1] {
                let tip = Point3(x + 9 * j, y + h - abs(j) * 4, z + j * 4)
                mesh.triangle(Point3(x - 5, y - 2, z), Point3(x + 6, y - 2, z + 3),
                              tip, j == 0 ? 0x70a538 : 0xc7d95c)
            }
            if i.isMultiple(of: 5) {
                mesh.solid(x, y + h, z, 4, 6, 4, i.isMultiple(of: 3) ? 0xff9257 : 0xffed9e, top: 0.65)
            }
        }
        for object in objects where object[0] == 2 {
            arch(&mesh, Double(object[1]), Double(object[2]))
        }
        return SCNNode(geometry: mesh.geometry(material))
    }
}

// Keep the two appearances resident. Discovery and restart only swap references.
private final class Landmark {
    let index: Int
    private let halo: SCNNode
    private let gem: SCNNode
    private let sparks: SCNNode
    private let rings: [SCNGeometry]
    private let crystals: [SCNGeometry]
    private var active = false

    init(index: Int, object: [Int], parent: SCNNode, material: SCNMaterial) {
        self.index = index
        let x = Double(object[1]), z = Double(object[2]), radius = Double(object[3])
        let h = ground(x, z)
        let base = SCNNode()
        base.simdPosition = SIMD3(Float(x), Float(h), Float(z))
        parent.addChildNode(base)
        let colors = [0xffb628, 0x67ffdf]
        rings = colors.enumerated().map { state, color in
            var mesh = Mesh()
            for i in 0..<20 {
                let a = Double(i) * turn / 20, u = radius * cos(a), v = radius * sin(a)
                let y = ground(x + u, z + v) - h
                mesh.solid(u, y + 2, v, 5, 4, 14, color, yaw: a)
            }
            if state == 0 { mesh.solid(0, 347, 0, 4, 1380, 4, 0xffe87b) }
            return mesh.geometry(material)
        }
        crystals = colors.map { color in
            var mesh = Mesh()
            mesh.solid(0, 0, 0, 30, 60, 30, color, top: 0, sides: 5)
            mesh.solid(0, 0, 0, 30, -54, 30, color, top: 0, sides: 5)
            return mesh.geometry(material)
        }
        var motes = Mesh()
        for i in 0..<7 {
            let a = Double(i)
            motes.solid(48 * cos(a), a * 33, 46 * sin(a), 4, 8, 4, 0xfffabe, top: 0)
        }
        halo = SCNNode(geometry: rings[0])
        gem = SCNNode(geometry: crystals[0])
        sparks = SCNNode(geometry: motes.geometry(material))
        for node in [halo, gem, sparks] { base.addChildNode(node) }
    }

    func update(lit: Bool, time: Double) {
        if lit != active {
            active = lit
            halo.geometry = rings[lit ? 1 : 0]
            gem.geometry = crystals[lit ? 1 : 0]
            sparks.isHidden = lit
        }
        gem.simdPosition.y = Float(140 + sin(3 * time) * 11)
        gem.simdEulerAngles.y = -Float(time)
        if !lit {
            sparks.simdEulerAngles.y = -Float(time)
            sparks.simdPosition.y = Float(13 + sin(time * 2) * 13)
        }
    }
}

private final class Explorer {
    let body: SCNNode
    private let legs: [SCNNode]
    private let arms: [SCNNode]
    private let scarf: [SCNNode]
    private let shadow: SCNNode

    init(parent: SCNNode, material: SCNMaterial) {
        var coat = Mesh()
        coat.solid(0, 28, 2, 29, 39, 19, 0xc53123, top: 0.54, sides: 8)
        coat.solid(0, 28, 2, 29, 4, 19, 0xffaf39, top: 0.97, sides: 8)
        coat.solid(0, 62, 0, 21, 9, 18, 0xffae34, top: 0.97, sides: 8)
        coat.solid(0, 68, 0, 21, 24, 19, 0xef4430, top: 0.9, sides: 8)
        coat.solid(0, 92, 0, 19, 10, 17, 0xff6440, top: 0.38, sides: 8)
        coat.solid(0, 40, 17, 11, 18, 5, 0x653834)
        coat.solid(0, 50, 19, 12, 8, 6, 0xd88b42)
        coat.solid(0, 48, 25, 3, 5, 1, 0xffcf5e)
        body = SCNNode(geometry: coat.geometry(material))
        parent.addChildNode(body)

        func pieces(_ mesh: Mesh, count: Int) -> [SCNNode] {
            let geometry = mesh.geometry(material)
            return (0..<count).map { _ in SCNNode(geometry: geometry) }
        }
        var leg = Mesh(), arm = Mesh(), ribbon = Mesh()
        leg.solid(0, 2, 0, 7, 32, 7, 0x402d39)
        leg.solid(0, 2, -3, 8, 9, 11, 0x743b26)
        arm.solid(0, 31, 0, 6, 27, 7, 0x713534)
        ribbon.solid(0, 0, 0, 4, 8, 3, 0xffb126)
        legs = pieces(leg, count: 2)
        arms = pieces(arm, count: 2)
        scarf = pieces(ribbon, count: 11)
        var shade = Mesh()
        shade.solid(0, -1, 0, 28, 1, 19, 0x40673e, sides: 8)
        shadow = SCNNode(geometry: shade.geometry(material))
        parent.addChildNode(shadow)
        for child in legs + arms + scarf { body.addChildNode(child) }
    }

    func update(x: Double, y: Double, z: Double, yaw: Double, step: Double, time: Double) {
        body.simdPosition = SIMD3(Float(x), Float(y), Float(z))
        body.simdEulerAngles.y = -Float(yaw)
        for i in 0..<2 {
            let side: Float = i == 0 ? -1 : 1
            let stride = side * Float(step)
            legs[i].simdPosition = SIMD3(side * 9, max(0, stride), stride)
            arms[i].simdPosition = SIMD3(side * 20, 0, -stride * 0.6)
        }
        for (i, part) in scarf.enumerated() {
            let height = 62 - Double(i) * 1.7 + 4 * sin(time * 5 - Double(i) * 0.46)
            part.simdPosition = SIMD3(Float(9 + i * 3), Float(height), Float(18 + i * 2))
        }
        // The contact shadow follows the tangent of the hillside during jumps.
        let dx = (ground(x + 28, z) - ground(x - 28, z)) / 56
        let dz = (ground(x, z + 19) - ground(x, z - 19)) / 38
        shadow.simdPosition = SIMD3(Float(x), Float(ground(x, z) + 3), Float(z))
        shadow.simdEulerAngles = SIMD3(Float(-atan(dz)), 0, Float(atan(dx)))
    }
}

final class PlayFrontier {
    private let camera = SCNNode()
    private let explorer: Explorer
    private var landmarks = [Landmark]()
    private var yaw = 0.0
    private var x = 0.0
    private var z = 0.0

    private static func material(scenery: Bool = false) -> SCNMaterial {
        let result = SCNMaterial()
        result.lightingModel = .constant
        result.diffuse.contents = NSColor.white
        result.isDoubleSided = true
        // Mix the original sRGB tints and distance haze before converting to
        // SceneKit's linear Metal working space, once per vertex.
        var shaders: [SCNShaderModifierEntryPoint: String] = [.geometry: """
            #pragma body
            float3 eyeOffset = (scn_node.modelViewTransform * _geometry.position).xyz;
            float haze = 0.87 * sqrt(smoothstep(220.0, 6200.0, length(eyeOffset)));
            float3 tint = mix(_geometry.color.rgb, float3(0.79, 0.90, 0.93), haze);
            _geometry.color.rgb = pow(tint, float3(2.2));
            """]
        if scenery {
            // Remove occluding foliage, gates and cliffs in a small ellipse
            // between the chase camera and the traveller, keeping the ground.
            shaders[.surface] = """
                #pragma body
                float3 p = _surface.position;
                float depth = -p.z;
                float elevation = 0.984 * p.y - 0.178 * depth + 145.0;
                if (depth < 323.0 && elevation > 2.0) {
                    float2 offset = p.xy * float2(1.14 * 0.925, 1.015) / depth;
                    offset.y += 0.1;
                    if (depth < 90.0 || length(offset) < 0.34) discard_fragment();
                }
                """
        }
        result.shaderModifiers = shaders
        return result
    }

    private static func sky() -> SCNNode {
        // Draw a ray-based sky first. The sun stays in world space on turns.
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.writesToDepthBuffer = false
        material.readsFromDepthBuffer = false
        material.shaderModifiers = [.surface: """
            #pragma body
            float3 ray = normalize((scn_frame.inverseViewTransform * float4(_surface.position, 0.0)).xyz);
            float sun = length(ray - normalize(float3(-0.30, 0.20, -1.0)));
            float3 sky = mix(float3(1.0, 0.95, 0.78), float3(0.20, 0.63, 0.90),
                             smoothstep(-0.04, 0.31, ray.y));
            float glow = 0.32 * exp(-5.0 * sun) + 1.0 - smoothstep(0.060, 0.064, sun);
            _surface.diffuse.rgb = pow(saturate(sky + float3(1.0, 0.72, 0.36) * glow), float3(2.2));
            """]
        let plane = SCNPlane(width: 12, height: 6)
        plane.firstMaterial = material
        let node = SCNNode(geometry: plane)
        node.simdPosition.z = -4
        node.renderingOrder = -1
        return node
    }

    @MainActor init(view: SCNView, initial: PlayFrame) {
        let scene = SCNScene(), optics = SCNCamera()
        optics.projectionDirection = .vertical
        optics.fieldOfView = atan(1.0 / 2.03) * 360 / Double.pi
        optics.zNear = 2
        optics.zFar = 11430
        camera.camera = optics
        camera.addChildNode(Self.sky())
        let root = scene.rootNode
        root.addChildNode(camera)
        let material = Self.material()
        var island = Island(initial)
        root.addChildNode(island.terrain(material))
        root.addChildNode(island.scenery(Self.material(scenery: true)))
        explorer = Explorer(parent: root, material: material)
        for (i, object) in initial.objects.enumerated() where object.count >= 5 && object[0] == 2 {
            landmarks.append(Landmark(index: i, object: object, parent: root, material: material))
        }
        update(frame: initial, previous: initial, mix: 1, time: 0)
        view.backgroundColor = NSColor(srgbRed: 0.32, green: 0.73, blue: 0.94, alpha: 1)
        view.antialiasingMode = .multisampling2X
        view.scene = scene
        view.pointOfView = camera
    }

    func update(frame: PlayFrame, previous: PlayFrame, mix: Double, time: Double) {
        let s = frame.state
        guard s.count >= 11 else { return }
        let p = previous.state.count == s.count && previous.state[0] <= s[0] ? previous.state : s
        let f = min(1, max(0, mix))
        func blend(_ i: Int) -> Double { Double(p[i]) + (Double(s[i]) - Double(p[i])) * f }
        x = blend(1)
        z = blend(2)
        let y = blend(8), base = ground(x, z)
        let delta = (s[7] - p[7] + 96) % 64 - 32
        yaw = (Double(p[7]) + Double(delta) * f) * turn / 64
        let eye = Point3(x - sin(yaw) * 309, base + 145 + (y - base) * 0.37, z + cos(yaw) * 309)
        let heading = simd_quatf(angle: -Float(yaw), axis: SIMD3(0, 1, 0))
        let pitch = simd_quatf(angle: -atan2(0.178, 0.984), axis: SIMD3(1, 0, 0))
        let walking = s[3] != 0 || s[4] != 0
        let step = s[9] != 0 ? 6 : (walking ? sin(blend(0) * 0.83) * 11 : 0)

        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        camera.simdPosition = SIMD3<Float>(eye)
        camera.simdOrientation = heading * pitch
        explorer.update(x: x, y: y, z: z, yaw: yaw, step: step, time: time)
        for marker in landmarks where frame.objects.indices.contains(marker.index) {
            let object = frame.objects[marker.index]
            if object.count >= 5 { marker.update(lit: object[4] != 0, time: time) }
        }
        SCNTransaction.commit()
    }

    func drawMap(_ c: CGContext, frame: PlayFrame) {
        c.saveGState()
        defer { c.restoreGState() }
        c.translateBy(x: 878, y: 458)
        func color(_ rgb: Int, _ alpha: CGFloat = 1) -> CGColor {
            CGColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
                    blue: CGFloat(rgb & 255) / 255, alpha: alpha)
        }
        func disc(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> CGRect {
            CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
        }
        let paper = color(0xfff3c9)
        c.setFillColor(color(0x0c3738, 0.83))
        c.fillEllipse(in: disc(0, 0, 63))
        c.setStrokeColor(paper)
        c.setLineWidth(2)
        c.strokeEllipse(in: disc(0, 0, 63))
        c.setFillColor(color(0x639777, 0.64))
        let field = CGRect(x: -49, y: -49, width: 98, height: 98)
        c.addPath(CGPath(roundedRect: field, cornerWidth: 13, cornerHeight: 13, transform: nil))
        c.fillPath()
        c.setLineCap(.round)
        c.setLineJoin(.round)
        c.setLineWidth(1.4)
        c.addLines(between: [CGPoint(x: -2.6, y: -52), CGPoint(x: -2.6, y: -59),
                             CGPoint(x: 2.6, y: -52), CGPoint(x: 2.6, y: -59)])
        c.strokePath()

        let scale = 0.024
        for object in frame.objects where object.count >= 5 {
            let u = (Double(object[1]) - 2048) * scale, v = (Double(object[2]) - 2048) * scale
            if object[0] == 0 {
                let w = Double(object[3]) * scale, d = Double(object[4]) * scale
                let rect = CGRect(x: u - w, y: v - d, width: w * 2, height: d * 2)
                c.setFillColor(color(0x234c49))
                c.addPath(CGPath(roundedRect: rect, cornerWidth: 2, cornerHeight: 2, transform: nil))
                c.fillPath()
            } else if object[0] == 2 {
                if frame.goal.count >= 2 && object[1] == frame.goal[0] && object[2] == frame.goal[1] {
                    c.setStrokeColor(color(0xffe889))
                    c.setLineWidth(1.5)
                    c.strokeEllipse(in: disc(u, v, 9))
                }
                c.setFillColor(color(object[4] == 0 ? 0xffce4a : 0x7bffe7))
                c.fillEllipse(in: disc(u, v, 5))
            }
        }
        c.translateBy(x: (x - 2048) * scale, y: (z - 2048) * scale)
        c.rotate(by: yaw)
        c.setFillColor(color(0xffffff))
        c.setStrokeColor(color(0x102e35))
        c.setLineWidth(2.5)
        c.addLines(between: [CGPoint(x: -7, y: 7), CGPoint(x: 0, y: -11),
                             CGPoint(x: 7, y: 7), CGPoint(x: 0, y: 4)])
        c.closePath()
        c.drawPath(using: .fillStroke)
    }
}
