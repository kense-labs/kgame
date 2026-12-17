// Native depth-buffered presenter for KX's render world. The guest supplies
// model IDs, materials, transforms, hit targets and all gameplay coordinates.
import AppKit
import SceneKit
import simd

@MainActor
final class PlayWorld {
    private let view: SCNView
    private let scene = SCNScene()
    private let eye = SCNNode()
    private let genre: Int
    private var nodes = [SCNNode]()
    private var meshes = [Int:SCNNode]()
    private var last = [[Int]]()
    private var target = SIMD3<Float>.zero
    private var azimuth: Float = 0, elevation: Float = 0, zoom: Float = 1
    private let palette = [0x1a2d46,0x3b5473,0x438dfa,0x45e7ba,0xffc34e,0xff5964,0xf2eee0,0xb59aff,
                           0x539b69,0x1879a6,0xae6642,0xef8bbe,0x101932,0x88b6e2,0x66c9fa,0xff884b]
    private var paints = [SCNMaterial]()

    private func color(_ rgb: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(rgb>>16)/255, green: CGFloat((rgb>>8)&255)/255,
                blue: CGFloat(rgb&255)/255, alpha: 1)
    }

    init(view: SCNView, genre: Int, frame: PlayFrame) {
        self.view = view
        self.genre = genre
        view.scene = scene
        view.antialiasingMode = .multisampling2X
        view.rendersContinuously = false
        view.isPlaying = false
        view.allowsCameraControl = false
        let sky = [1,9,31].contains(genre)
        scene.background.contents = color(sky ? 0x8fbedb : 0x101b30)
        scene.fogStartDistance = sky ? 1250 : 1750
        scene.fogEndDistance = sky ? 2200 : 3100
        scene.fogColor = color(sky ? 0x8fbedb : 0x101b30)
        for (index, value) in palette.enumerated() {
            let m = SCNMaterial()
            m.lightingModel = .blinn
            m.diffuse.contents = color(value)
            m.specular.contents = NSColor(white: 0.17, alpha: 1)
            m.shininess = 0.24
            if [3,4,5].contains(index) {
                m.emission.contents = color(value).blended(withFraction: 0.84, of: .black)
            }
            paints.append(m)
        }
        eye.camera = SCNCamera()
        eye.camera?.zNear = 2
        eye.camera?.zFar = 4600
        eye.camera?.fieldOfView = 38
        scene.rootNode.addChildNode(eye)
        view.pointOfView = eye

        let key = SCNNode(), fill = SCNNode()
        key.light = SCNLight()
        key.light?.type = .directional
        key.light?.color = color(0xfff2d8)
        key.light?.intensity = 990
        key.simdPosition = [-470,900,450]
        key.simdLook(at: .zero)
        key.light?.castsShadow = true
        key.light?.shadowMapSize = CGSize(width:1024, height:1024)
        key.light?.orthographicScale = 860
        key.light?.zFar = 2400
        key.light?.shadowColor = NSColor(white:0,alpha:0.42)
        key.light?.shadowRadius = 2
        key.light?.shadowBias = 1.2
        fill.light = SCNLight()
        fill.light?.type = .ambient
        fill.light?.color = color(0xccddff)
        fill.light?.intensity = 560
        scene.rootNode.addChildNode(key)
        scene.rootNode.addChildNode(fill)
        update(frame, previous: frame, mix: 1)
    }

    // Unit meshes are shared between instances and retained only for this view.
    private func model(_ kind: Int, _ paint: Int) -> SCNNode {
        let id = kind*16+paint
        if let prefab = meshes[id] { return prefab.clone() }
        let root = SCNNode()
        func part(_ geo: SCNGeometry, _ p: Int, _ x: Float = 0, _ y: Float = 0, _ z: Float = 0,
                  _ tilt: Float = 0) {
            geo.firstMaterial = paints[p]
            let node = SCNNode(geometry: geo)
            node.simdPosition = [x,y,z]
            node.eulerAngles.z = CGFloat(tilt)
            root.addChildNode(node)
        }
        func block(_ width: CGFloat, _ height: CGFloat, _ depth: CGFloat, _ p: Int,
                   _ x: Float = 0, _ y: Float = 0, _ z: Float = 0, _ tilt: Float = 0) {
            let box = SCNBox(width:width, height:height, length:depth, chamferRadius:min(0.05,width/6,height/6,depth/6))
            box.chamferSegmentCount = 2
            part(box,p,x,y,z,tilt)
        }
        func cone(_ r: CGFloat, _ h: CGFloat, _ p: Int, _ y: Float, _ count: Int = 7) {
            let geo = SCNCone(topRadius:0, bottomRadius:r, height:h)
            geo.radialSegmentCount = count
            part(geo,p,0,y)
        }
        func ball(_ r: CGFloat, _ p: Int, _ x: Float, _ y: Float, _ z: Float) {
            let geo = SCNSphere(radius:r)
            geo.segmentCount = 14
            part(geo,p,x,y,z)
        }
        switch kind {
        case 1: ball(0.5,paint,0,0,0)
        case 2:
            let disc = SCNCylinder(radius:0.5, height:1)
            disc.radialSegmentCount = 32
            part(disc,paint)
        case 3: cone(0.5,1,paint,0)
        case 4:
            cone(0.42,0.39,paint,0.315)
            cone(0.42,0.62,paint,-0.19)
            root.childNodes.last?.eulerAngles.x = .pi
        case 5:
            for u: Float in [-1,1] {
                block(0.21,0.22,0.32,12,0.16*u,-0.38,0.03)
                ball(0.108,paint,u*0.35,-0.125,0.07)
            }
            block(0.54,0.38,0.38,paint,0,-0.15)
            block(0.68,0.47,0.58,paint,0,0.25)
            block(0.54,0.23,0.115,12,0,0.22,0.25)
            for u: Float in [-1,1] { ball(0.046,6,u*0.12,0.24,0.31) }
        case 6:
            block(0.16,0.44,0.16,10,0,-0.28)
            cone(0.40,0.59,paint,0.005)
            cone(0.31,0.53,paint,0.235)
        case 7,12:
            let ring = SCNTorus(ringRadius:0.464,pipeRadius:0.036)
            ring.ringSegmentCount = 48
            ring.pipeSegmentCount = 8
            part(ring,paint)
            if kind == 7 { root.childNodes.last?.eulerAngles.x = .pi/2 }
        case 8:
            block(0.28,0.29,1,paint)
            block(1,0.10,0.42,paint)
            block(0.19,0.20,0.34,12,0,0.14)
            for x: Float in [-0.32,0.32] { block(0.12,0.17,0.55,4,x,0,0.08) }
        case 9:
            block(0.71,0.34,1,paint,0,-0.23)
            block(0.58,0.22,0.56,12,0,0.04)
            block(0.53,0.08,0.39,paint,0,0.16)
            for u: Float in [-1,1] {
                for v: Float in [-1,1] { block(0.17,0.26,0.21,12,0.35*u,-0.36,0.32*v) }
                block(0.16,0.085,0.05,5,0.21*u,-0.21,0.50)
            }
        case 10,14:
            block(0.77,0.58,0.67,6,0,-0.21)
            block(0.19,0.30,0.07,10,0,-0.35,0.34)
            cone(0.68,0.43,paint,0.27,4)
            root.childNodes.last?.eulerAngles.y = .pi/4
            for u: Float in [-1,1] {
                if kind == 10 { block(0.24,0.84,0.24,paint,u*0.38,-0.08,0.27) }
                else { block(0.14,0.15,0.05,2,u*0.24,-0.19,0.34) }
            }
        case 11:
            block(1,1,1,paint)
            block(0.95,0.42,0.96,0,0,0.4)
            block(0.89,0.4,0.91,paint,0,0.50)
            if paint == 4 { ball(0.195,6,0,0.89,-0.095) }
            else if paint == 7 {
                ball(0.205,6,0,0.95,-0.08)
                ball(0.18,paint,0.07,1.05,-0.13)
            } else if paint == 3 {
                for i in -1...1 { block(0.55,0.2,0.045,6,0,0.9,Float(i)*0.09-0.08) }
            }
        case 13:
            block(0.81,0.24,0.69,10,0,-0.36)
            block(0.054,0.85,0.05,6,0,-0.01)
            block(0.48,0.58,0.04,paint,0.22,0.09,0)
        case 15:
            block(0.92,0.92,0.92,paint)
            for u: Float in [-1,1] {
                block(0.09,1,1,6,u*0.29)
                block(0.077,0.95,0.054,10,0,0,0.465,0.68*u)
            }
        case 16:
            block(0.32,0.60,0.32,6,0,-0.20)
            block(0.55,0.07,0.55,10,0,0.06)
            ball(0.23,paint,0,0.25,0)
        default: block(1,1,1,paint)
        }
        meshes[id] = root
        return root.clone()
    }

    func moveCamera(dx: Double, dy: Double, scroll: Double = 0, reset: Bool = false) {
        azimuth = reset ? 0 : azimuth-Float(dx)*0.009
        elevation = reset ? 0 : max(-1.2,min(1.2,elevation+Float(dy)*0.009))
        zoom = reset ? 1 : max(0.58,min(1.6,zoom-Float(scroll)*0.014))
        camera()
        view.needsDisplay = true
    }

    private func camera() {
        var angle: Float = 0.97
        var dist: Float = 940
        switch genre {
        case 1: dist = 1220
        case 3,20: angle = 1.14; dist = 886
        case 9: angle = 0.63; dist = 1020
        case 29,43: angle = 0.28
        case 31: angle = 0.07; dist = 480
        case 30,39,40: angle = 0.62
        case 36,37,53: angle = 1.18; dist = 863
        // The reset viewpoint must coincide with KX's shot origin (0,160,640).
        case 48: angle = 0; dist = 740
        case 49: angle = 0.21; dist = 855
        case 57: angle = 0.16; dist = 896
        default: break
        }
        let pitch = max(genre == 48 ? -1.2 : 0.03,min(1.54,angle+elevation))
        eye.simdPosition = target + SIMD3(sin(azimuth)*cos(pitch),sin(pitch),cos(azimuth)*cos(pitch))*dist*zoom
        eye.simdLook(at:target)
    }

    func update(_ frame: PlayFrame, previous: PlayFrame, mix: Double) {
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        defer { SCNTransaction.commit() }
        let bodies = frame.objects
        while nodes.count > bodies.count { nodes.removeLast().removeFromParentNode() }
        for (i,o) in bodies.enumerated() {
            if i >= nodes.count || i >= last.count || last[i][0] != o[0] || last[i][1] != o[1] {
                let instance = model(o[0],o[1])
                if i < nodes.count { nodes[i].removeFromParentNode(); nodes[i] = instance }
                else { nodes.append(instance) }
                scene.rootNode.addChildNode(instance)
            }
            let node = nodes[i]
            node.simdScale = [Float(o[5]),Float(o[6]),Float(o[7])]
            node.eulerAngles.y = CGFloat(o[8]) * .pi/180
            var end = SIMD3<Float>(Float(o[2]),Float(o[3]),Float(o[4]))
            if mix < 1, i < previous.objects.count {
                let p = previous.objects[i]
                let start = SIMD3<Float>(Float(p[2]),Float(p[3]),Float(p[4]))
                if p[0] == o[0] && p[9] == o[9] && simd_distance_squared(start,end) < 180*180 {
                    end = simd_mix(start,end,SIMD3(repeating:Float(mix)))
                }
            }
            node.simdPosition = end
        }
        last = bodies
        // Keep the tracking camera on the same interpolation clock as the actor.
        func follow(_ slot: Int) -> Float {
            let a = Float(previous.state[slot]), b = Float(frame.state[slot])
            return a + (b-a) * Float(mix)
        }
        switch genre {
        case 1: target = [follow(1)*5,18,follow(2)*4]
        case 9: target = [0,93,0]
        case 29,43: target = [0,112,0]
        case 31: target = [follow(1)*0.36,follow(2)*0.36,-110]
        case 48,57: target = [0,160,-100]
        case 49: target = [follow(1)*0.32,142,-100]
        default: target = [0,18,0]
        }
        camera()
        view.needsDisplay = true
    }

    func card(at hit: CGPoint, in surface: NSView) -> Int? {
        guard genre == 3 else { return nil }
        let hits = view.hitTest(view.convert(hit,from:surface), options: [.searchMode:SCNHitTestSearchMode.all.rawValue])
        for hit in hits {
            var parent: SCNNode? = hit.node
            while let node = parent {
                if let i = nodes.firstIndex(of:node), (-4 ... -1).contains(last[i][9]) {
                    return last[i][9] == -4 ? -1 : -1-last[i][9]
                }
                parent = node.parent
            }
        }
        return nil
    }

    // Positions are projected only for legible labels. No mesh or hit test
    // depends on a screen-space approximation.
    func labels(_ hud: GenreCanvas, _ state: [Int]) {
        guard view.bounds.width > 0, view.bounds.height > 0 else { return }
        for (i,o) in last.enumerated() where o[9] != 0 {
            let tag = o[9]
            var pos = nodes[i].worldPosition
            pos.y += CGFloat(o[6])*0.55
            if o[0] == 11 { pos.z += 68 }
            let p = view.projectPoint(pos)
            let x = p.x * 960 / view.bounds.width
            let y = (1-p.y/view.bounds.height)*540
            if p.z < 0 || p.z > 1 || y < 60 || y > 456 { continue }
            var text = String(tag-1)
            if tag == -4 { text = hud.zh ? "换手 ↓" : "Draw ↓" }
            else if (-3 ... -1).contains(tag) {
                let j = -tag-1
                if genre == 3 {
                    let names = hud.zh ? ["日轮","月弧","潮汐"] : ["Sun","Moon","Tide"]
                    let kind = state[10+j]
                    if !(0...2).contains(kind) { continue }
                    text = state[3] & (1<<j) == 0 ? names[kind]+"  ·  ◆ "+String(state[13+j]) : (hud.zh ? "已打出" : "Played")
                } else { text = "◆ " + String(o[1] == 4 ? 1 : o[1] == 7 ? 2 : 3) }
            } else if (-14 ... -10).contains(tag) { text = ["S","T","A","R","E"][-10-tag] }
            hud.tag(text,x,y,0xffffff)
        }
    }
}
