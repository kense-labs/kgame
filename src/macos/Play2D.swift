// Native 2D scenes for the KX game templates. Only visual state lives here.
// KRun supplies all positions, scores, collision feedback and fighter poses.
import AppKit

private let playfield = CGRect(x: 0, y: 0, width: 960, height: 540)
private let turn = 2 * Double.pi

final class Play2D {
    private var backdrop: CGImage?
    private var scene = ""
    private var terrain = [[Int]]()
    private var lastTick = -1
    private var heading = 0.0
    private var pickups: [(x: Double, y: Double, time: Double)] = []

    func draw(_ c: CGContext, mode: String, frame: PlayFrame, previous: PlayFrame,
              mix: Double, time: Double) {
        let state = frame.state
        guard state.count >= (mode == "duel" ? 13 : 9) else { return }
        let old = previous.state.count == state.count ? previous.state : state
        let f = min(1, max(0, mix))
        func tween(_ a: Int, _ b: Int) -> Double {
            Double(a) + (Double(b) - Double(a)) * f
        }
        if mode != scene || state[0] < lastTick || state[0] == 0 {
            pickups.removeAll()
            heading = 0
            lastTick = -1
        }
        defer { lastTick = state[0] }
        c.saveGState()
        defer { c.restoreGState() }
        let art = PlayArt(c)
        let fixed = frame.objects.filter { $0.count >= 5 && $0[0] == 0 }
        if mode != scene || fixed != terrain || backdrop == nil {
            scene = mode
            terrain = fixed
            // One 1.5x bitmap (the same size as the original canvas). Both
            // contexts use the same logical y coordinates when compositing.
            backdrop = nil
            if let bitmap = CGContext(data: nil, width: 1440, height: 810, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) {
                bitmap.scaleBy(x: 1.5, y: 1.5)
                PlayArt(bitmap).background(mode, fixed)
                backdrop = bitmap.makeImage()
            }
        }
        if let backdrop {
            c.draw(backdrop, in: playfield)
        } else {
            art.background(mode, fixed)
        }

        let x = tween(old[1], state[1]), y = tween(old[2], state[2])
        if mode == "duel" {
            art.duel(x, y, tween(old[9], state[9]), state, time)
            return
        }
        if mode == "tide" {
            for i in 0..<52 {
                let px = (Double(i * 137) + 6 * time).truncatingRemainder(dividingBy: 980)
                let py = Double(i * 73 % 540) + 2 * sin(time + Double(i))
                art.path([px-5, py, px, py+2, px+5, py], 0xc7fffb80, 1.5)
            }
        }
        for (i, object) in frame.objects.enumerated() where object.count >= 5 && object[0] == 1 {
            let prior = previous.objects.indices.contains(i) ? previous.objects[i] : object
            let from = prior.count >= 3 && prior[0] == 1 ? prior : object
            art.hazard(mode, tween(from[1], object[1]), tween(from[2], object[2]), time)
        }
        if frame.end != 1 && frame.goal.count >= 2 {
            art.prize(mode, Double(frame.goal[0]), Double(frame.goal[1]), time)
        }
        if mode == "orbit" && (state[3] != 0 || state[4] != 0) {
            heading = atan2(Double(state[4]), Double(state[3]))
        }
        art.hero(mode, x, y, Double(state[3]), Double(state[4]), heading, state[7] > 0, time)

        if state[0] != lastTick && state[5] > old[5] {
            pickups.append((Double(state[1]), Double(state[2]), time))
        }
        pickups.removeAll { time - $0.time > 0.6 || $0.time > time }
        for burst in pickups {
            let a = (time - burst.time) / 0.6
            for i in 0..<16 {
                let angle = Double(i) * turn / 16
                art.circle(burst.x + cos(angle) * a * 62, burst.y + sin(angle) * a * 62,
                           4 * (1 - a), 0xfff4aa)
            }
        }
    }
}

// Geometry stays in 960 x 540 guest coordinates. Colors use RGB or RGBA bytes.
private struct PlayArt {
    let c: CGContext

    init(_ context: CGContext) {
        c = context
        c.setLineCap(.round)
        c.setLineJoin(.round)
    }

    func color(_ value: Int) -> CGColor {
        let rgb = value > 0xffffff ? value >> 8 : value
        let alpha = value > 0xffffff ? Double(value & 255) / 255 : 1
        return CGColor(red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255,
                       blue: Double(rgb & 255) / 255, alpha: alpha)
    }

    func place(_ x: Double, _ y: Double, _ angle: Double = 0, _ paint: () -> Void) {
        c.saveGState()
        c.translateBy(x: x, y: y)
        if angle != 0 { c.rotate(by: angle) }
        paint()
        c.restoreGState()
    }

    func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ ink: Int, _ radius: Double = 0) {
        let box = CGRect(x: x, y: y, width: w, height: h)
        c.setFillColor(color(ink))
        if radius == 0 {
            c.fill(box)
        } else {
            c.addPath(CGPath(roundedRect: box, cornerWidth: radius, cornerHeight: radius, transform: nil))
            c.fillPath()
        }
    }

    func oval(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double, _ ink: Int, _ angle: Double = 0) {
        if angle != 0 {
            place(x, y, angle) { oval(0, 0, rx, ry, ink) }
            return
        }
        c.setFillColor(color(ink))
        c.fillEllipse(in: CGRect(x: x-rx, y: y-ry, width: rx*2, height: ry*2))
    }

    func circle(_ x: Double, _ y: Double, _ r: Double, _ ink: Int) {
        oval(x, y, r, r, ink)
    }

    func ring(_ x: Double, _ y: Double, _ r: Double, _ ink: Int) {
        c.setLineWidth(2)
        c.setStrokeColor(color(ink))
        c.strokeEllipse(in: CGRect(x: x-r, y: y-r, width: r*2, height: r*2))
    }

    func path(_ xy: [Double], _ ink: Int, _ width: Double = 0) {
        c.beginPath()
        c.move(to: CGPoint(x: xy[0], y: xy[1]))
        for i in stride(from: 2, to: xy.count, by: 2) {
            c.addLine(to: CGPoint(x: xy[i], y: xy[i+1]))
        }
        if width > 0 {
            c.setStrokeColor(color(ink))
            c.setLineWidth(width)
            c.strokePath()
        } else {
            c.closePath()
            c.setFillColor(color(ink))
            c.fillPath()
        }
    }

    func gradient(_ inks: [Int], _ startY: Double = 0, _ endY: Double = 540,
                  dx: Double = 160, stops: [CGFloat]? = nil) {
        guard let fill = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                    colors: inks.map(color) as CFArray, locations: stops) else { return }
        c.drawLinearGradient(fill, start: CGPoint(x: 0, y: startY), end: CGPoint(x: dx, y: endY),
                             options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    func glow(_ x: Double, _ y: Double, _ radius: Double, _ ink: Int) {
        let core = color(ink)
        guard let edge = core.copy(alpha: 0),
              let fill = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                    colors: [core, edge] as CFArray, locations: nil) else { return }
        let p = CGPoint(x: x, y: y)
        c.drawRadialGradient(fill, startCenter: p, startRadius: 0, endCenter: p, endRadius: radius, options: [])
    }

    func leaf(_ x: Double, _ y: Double, _ angle: Double, _ size: Double, _ ink: Int) {
        place(x, y, angle) {
            c.beginPath()
            c.move(to: .zero)
            c.addQuadCurve(to: CGPoint(x: size, y: 0), control: CGPoint(x: size*0.35, y: -size*0.43))
            c.addQuadCurve(to: .zero, control: CGPoint(x: size*0.50, y: size*0.34))
            c.setFillColor(color(ink))
            c.fillPath()
        }
    }

    func flower(_ x: Double, _ y: Double, _ size: Double) {
        for i in 0..<6 {
            let a = Double(i) * turn / 6
            circle(x + cos(a)*size, y + sin(a)*size, size*0.72, 0xfff9ec)
        }
        circle(x, y, size*0.75, 0xf9a52e)
    }

    func background(_ mode: String, _ fixed: [[Int]]) {
        // Use the templates' seeded sequence to keep the scenery stable on redraws.
        var seed: UInt32 = 5021
        func random() -> Double {
            seed = seed &* 1664525 &+ 1013904223
            return Double(seed) / 4294967296
        }
        switch mode {
        case "tide": sea(fixed, random)
        case "orbit": stars(random)
        case "sprout": grove(fixed, random)
        case "duel": arena(random)
        default: break
        }
    }
}

private extension PlayArt {
    func sea(_ fixed: [[Int]], _ random: () -> Double) {
        gradient([0x38c9bf, 0x137b9c])
        for i in 0..<80 {
            glow(random()*960, random()*540, 40+random()*140, i % 2 == 1 ? 0x8effce48 : 0x05427925)
        }
        for _ in 0..<520 {
            let x = random()*960, y = random()*540, r = random()*8
            path([x-r,y, x,y+2, x+r,y-1], 0xcafefa3b, 1+random())
        }

        func palm(_ x: Double, _ y: Double, _ size: Double) {
            place(x, y) {
                c.scaleBy(x: size, y: size)
                oval(8, 3, 29, 8, 0x26746438, 0.12)
                path([0,0, -7,-20, -5,-36, 1,-46], 0x7e5339, 8)
                path([1,0, -5,-18, -3,-36, 1,-46], 0xdda755, 4)
                for i in 0..<8 {
                    leaf(0, -43, Double(i)*0.785+0.17, 29+random()*11, i % 2 == 1 ? 0x1c8262 : 0x165b52)
                }
                for i in 0..<6 {
                    leaf(0, -46, Double(i)*1.05-0.2, 23+random()*11, i % 2 == 1 ? 0x77bc48 : 0xb8d655)
                }
                circle(-3, -43, 4, 0x94643d)
                circle(4, -40, 4, 0xab7344)
            }
        }

        func reef(_ x: Double, _ y: Double, _ w: Double, _ h: Double) {
            let bands: [(Double, Double, Int)] = [
                (16, 4, 0xc3fff542), (9, 3, 0xd6fff3), (4, 8, 0xbf8743),
                (3, 2, 0xffdb8c), (-4, -6, 0xffe9a9)
            ]
            for (pad, dy, ink) in bands {
                rect(x-w-pad, y-h-pad+dy, 2*(w+pad), 2*(h+pad), ink, min(w,h)*0.74)
            }
            for _ in 0..<26 {
                let px = x+(random()-0.5)*w*1.6, py = y+(random()-0.5)*h*1.5
                oval(px, py, 1+random()*3, 1.4, 0xd792456e)
            }
            for _ in 0..<5 {
                let px = x+(random()-0.5)*w*1.35, py = y+(random()-0.5)*h*0.86
                circle(px, py, 8, 0x77b548)
                circle(px+5, py+1, 6, 0x9ccb47)
                circle(px, py-3, 2, 0xfff9bc)
            }
            palm(x-w*0.24, y+10, 1)
            if w > 55 { palm(x+w*0.35, y+14, 0.68) }
        }
        for o in fixed { reef(Double(o[1]), Double(o[2]), Double(o[3]), Double(o[4])) }
        reef(16, 18, 60, 50)
        reef(950, 0, 86, 40)
        reef(943, 532, 62, 41)
    }

    func stars(_ random: () -> Double) {
        gradient([0x140f39, 0x39245e])
        for i in 0..<42 {
            glow(random()*960, random()*540, 60+random()*220, i % 2 == 1 ? 0xba57ec23 : 0x4aaaff22)
        }
        for _ in 0..<550 {
            let x = random()*960, y = random()*540, s = random()
            circle(x, y, s*1.4+0.32, s > 0.65 ? 0xfff5dc : 0xb5b4ff80)
            if s > 0.97 {
                path([x-4,y, x+4,y], 0xf9f4ff, 1)
                path([x,y-4, x,y+4], 0xf9f4ff, 1)
            }
        }
        place(530, 230, -0.38) {
            c.setLineWidth(1)
            c.setStrokeColor(color(0xcebefe24))
            for i in 0..<3 {
                let w = Double(310+i*95), h = Double(115+i*60)
                c.strokeEllipse(in: CGRect(x: -w, y: -h, width: w*2, height: h*2))
            }
        }
        place(547, 214, -0.36) {
            glow(0, 0, 173, 0xd286f757)
            oval(0, 0, 138, 31, 0xfcbda158)
            oval(0, 0, 120, 23, 0x382456)
            c.saveGState()
            c.addEllipse(in: CGRect(x: -81, y: -81, width: 162, height: 162))
            c.clip()
            gradient([0xffda9f, 0xee897f, 0x83477c], -86, 85, dx: 0, stops: [0,0.43,1])
            for _ in 0..<13 {
                oval(random()*130-65, random()*160-80, 30+random()*45, random()*7+1, 0xf9caba33)
            }
            c.restoreGState()
            // Draw only the near half of the rings across the planet.
            c.clip(to: CGRect(x: -148, y: 0, width: 296, height: 40))
            for i in 0..<3 {
                let w = Double(119+i*9), h = Double(23+i*4)
                c.setLineWidth(i == 1 ? 5 : 3)
                c.setStrokeColor(color(i == 1 ? 0xffdbba : 0xf8988d))
                c.strokeEllipse(in: CGRect(x: -w, y: -h, width: w*2, height: h*2))
            }
        }
        glow(89, 480, 92, 0x6078ff66)
        circle(89, 480, 40, 0x676fd2)
        circle(100, 474, 34, 0x45429c)
    }

    func grove(_ fixed: [[Int]], _ random: () -> Double) {
        gradient([0x91d5da, 0xffeab4])
        glow(191, 119, 196, 0xfff4bff0)
        circle(191, 119, 47, 0xfffccf)
        for _ in 0..<12 {
            let x = random()*960, y = random()*173+30
            for j in 0..<5 {
                oval(x+Double(j)*21, y-9*sin(Double(j)*1.1), 31, 10+random()*12, 0xffffef62)
            }
        }
        for (layer, ink) in [0xaed4b5, 0x85c3a1, 0x59a587, 0x337f6e].enumerated() {
            for x in stride(from: -50.0, to: 1100, by: 50) {
                let y = Double(246+layer*78) + sin(x*0.012+Double(layer))*45 + random()*25
                oval(x, y+105, 126, 145, ink)
                for _ in 0..<3 {
                    let px = x+random()*55, py = y-random()*34
                    path([px-17,py, px,py-56, px+16,py], ink)
                }
            }
        }
        for _ in 0..<75 {
            circle(random()*960, random()*540, random()*2+1, 0xfffeb188)
        }
        for o in fixed {
            let x = Double(o[1]), y = Double(o[2]), w = Double(o[3]), h = Double(o[4])
            rect(x-w, y-h+3, w*2, h*2+8, 0x604934, 10)
            rect(x-w, y-h, w*2, h*2, 0xa96f44, 9)
            for j in stride(from: -w+8, to: w-10, by: 17) {
                oval(x+j, y+6, 5, 3, 0x72443188, random())
            }
            rect(x-w-3, y-h, w*2+6, 11, 0x44763c, 5)
            rect(x-w-2, y-h-3, w*2+4, 8, 0x9acd52, 4)
            for j in stride(from: -w+2, to: w, by: 7) {
                leaf(x+j, y-h+2, -2+random(), 4+random()*8, 0xc9e96c)
                if random() > 0.91 { flower(x+j, y-h-7, 2.5) }
            }
        }
    }
}

// Moving obstacles, the active target and the three exploration avatars.
private extension PlayArt {
    func hazard(_ mode: String, _ x: Double, _ y: Double, _ t: Double) {
        place(x, y + sin(t*3+x*0.02)*2, mode == "orbit" ? t*0.55 : 0) {
            switch mode {
            case "tide":
                oval(0, 7, 19, 13, 0x0a567650)
                for i in -2...2 {
                    let dx = Double(i*6)
                    path([dx,4, dx+sin(t*4+Double(i))*3,12, dx-2,19], 0xffc4d2, 3)
                }
                oval(0, -1, 18, 14, 0xb43768)
                oval(0, -5, 17, 13, 0xff7090)
                oval(-6, -12, 6, 3, 0xffd4c0, -0.35)
            case "orbit":
                circle(0, 0, 22, 0xff64602f)
                rect(-27, -2, 54, 4, 0xefb37e)
                for dx in [-21.0, 21.0] {
                    rect(dx-8, -12, 16, 24, 0xfe9372, 3)
                    for i in 0..<3 { rect(dx-6, Double(-10+i*7), 12, 6, 0x7d4478, 1) }
                }
                circle(0, 0, 15, 0xf76a75)
                circle(0, 0, 11, 0x602c60)
                circle(0, 0, 6, 0xffc96b)
                return
            default:
                oval(0, 7, 18, 6, 0x27503266)
                path([-10,-12, -7,-6, 7,-6, 10,-12], 0x4c3649, 2)
                oval(0, 0, 16, 12, 0x4a3546)
                for d in [-1.0, 1.0] { oval(d*10, 0, 6, 10, 0xec5846, d*0.4) }
            }
            for dx in [-4.0, 4.0] { circle(dx, 1, 2.2, mode == "sprout" ? 0xfff9ce : 0x502343) }
        }
    }

    func prize(_ mode: String, _ x: Double, _ y: Double, _ t: Double) {
        let highlight = mode == "orbit" ? 0x91f5ff : 0xfff59b
        let bob = sin(3*t)*3
        glow(x, y, 53, mode == "orbit" ? 0x3bdff590 : 0xfff185b0)
        ring(x, y, 28+bob, highlight)
        place(x, y+bob) {
            switch mode {
            case "tide":
                oval(0, 14, 21, 6, 0x146a7b88)
                rect(-15, -10, 30, 22, 0xd86e46, 4)
                rect(-15, -13, 30, 21, 0xfff4db, 3)
                path([-14,-12, 0,-1, 14,-12], 0xe3a653, 2)
                circle(0, 0, 4, 0xdf5a35)
            case "orbit":
                var star = [Double]()
                for i in 0..<10 {
                    let r = i % 2 == 1 ? 8.0 : 20.0, a = t*0.8 + Double(i)*turn/10
                    star += [cos(a)*r, sin(a)*r]
                }
                path(star, 0x8fe9ff)
                circle(0, 0, 7, 0xffffff)
            default:
                flower(0, 0, 11)
                circle(-2, -3, 3, 0xfff0a3)
            }
            path([-6,-39, 0,-32, 6,-39], highlight, 3)
        }
    }

    func hero(_ mode: String, _ x: Double, _ y: Double, _ vx: Double, _ vy: Double,
              _ heading: Double, _ shield: Bool, _ t: Double) {
        c.saveGState()
        if shield && floor(t*11).truncatingRemainder(dividingBy: 2) == 1 { c.setAlpha(0.5) }
        switch mode {
        case "tide":
            for i in 1..<8 {
                let d = Double(i)*0.35
                oval(x-vx*d, y+10-vy*d, 20-Double(i)*1.8, 5, 0xd7ffff55)
            }
            place(x, y+sin(t*4)*2, 0.05*sin(t*4)) {
                c.scaleBy(x: vx < 0 ? -1 : 1, y: 1)
                oval(0, 12, 26, 7, 0x005c70a0)
                path([-21,3, 24,3, 13,15, -13,15], 0x673f3a)
                path([-22,3, 23,3, 16,10, -16,10], 0xf27b40)
                path([-23,3, 22,3], 0xfff2bf, 3)
                path([0,-26, 0,3], 0x68443b, 3)
                path([-3,-23, -3,0, -20,0], 0xfffbee)
                path([3,-20, 20,0, 3,0], 0xfff5d4)
                path([3,-15, 10,-7, 3,-7], 0xff8857)
                path([0,-26, 13,-30, 0,-33], 0xff704b)
            }
        case "orbit":
            place(x, y, heading) {
                glow(-11, 0, 26, 0x74dfff96)
                path([-10,-5, -26-sin(t*30)*4,0, -10,5], 0x92faff)
                path([-16,-18, 19,0, -16,18, -10,0], 0xff7e6c)
                path([-12,-9, 24,0, -12,9], 0xfffae6)
                oval(2, 0, 8, 5, 0x315691)
                oval(4, -1, 4, 3, 0xa3ebff)
            }
        default:
            place(x, y) {
                oval(0, 13, 18, 4, 0x245e4b55)
                path([0,-7, 0,-23], 0x337034, 3)
                leaf(0, -19, -2.5, 16, 0x467c31)
                leaf(0, -20, -0.7, 17, 0x82bc35)
                for d in [-1.0, 1.0] {
                    oval(d*7, 12 + (vx != 0 ? sin(t*18)*d*2 : 0), 5, 4, 0x654536)
                }
                circle(0, -2, 16, 0x655839)
                circle(0, -3, 15, 0xfff4bc)
                for d in [-1.0, 1.0] {
                    circle(d*6, -5, 2.5, 0x393629)
                    oval(d*10, 0, 3, 1.8, 0xffa273)
                }
                path([-3,0, 0,2, 3,0], 0x744f3b, 1.7)
            }
        }
        c.restoreGState()
        if shield { ring(x, y, 26, 0xfff9c2) }
    }
}

// Pulse Duel • scenery
private extension PlayArt {
    func arena(_ random: () -> Double) {
        gradient([0x622b5c, 0xe8565e, 0xffa45b, 0xffe7a5], 0, 400, dx: 0)
        glow(470, 190, 275, 0xffb849e0)
        circle(470, 190, 104, 0xffe9aa)
        circle(470, 190, 99, 0xfff6ce)
        for _ in 0..<60 {
            oval(random()*1050-100, 65+random()*210, 12+random()*115, 0.6+random()*2, 0xffe8b562)
        }
        for (layer, ink) in [0xcf6261, 0xad475a, 0x743553].enumerated() {
            var ridge: [Double] = [-10,410]
            for x in stride(from: -10.0, through: 980, by: 9) {
                let hill = Double(163+layer*50) + 90*sin(x*0.004)
                let y = hill + sin(x*0.025+Double(layer*4))*16 + random()*12
                ridge += [x,y]
                if layer > 0 { path([x-6,y+12, x+1,y-24*random(), x+8,y+12], ink) }
            }
            path(ridge+[980,410], ink)
        }
        pagoda(682, 304, 5, 1)
        pagoda(592, 310, 3, 0.6)
        pagoda(220, 300, 4, 0.77)
        for _ in 0..<34 {
            oval(random()*960, 252+random()*90, 30+random()*200, 1+random()*6, 0xffae8b57)
        }
        for _ in 0..<160 {
            let x = random()*960
            circle(x, 326+sin(x*0.023)*13, 8+random()*18, 0x482447)
        }
        for x in [88.0, 871.0] {
            rect(x-12, 78, 24, 320, 0x43213e)
            rect(x+4, 78, 5, 320, 0xaa404c)
            rect(x-17, 112, 34, 17, 0x291733)
            rect(x-17, 340, 34, 45, 0x281b36)
            path([x,91, x-62,131, x-62,179], 0x321735, 3)
            for px in [x-54, x+54] {
                rect(px-1, 80, 2, 85, 0x41203b)
                glow(px, 176, 62, 0xff5d2bbb)
                oval(px, 176, 15, 22, 0xb83838)
                oval(px, 176, 11, 21, 0xff9652)
                oval(px, 176, 6, 19, 0xffdc88)
                for y in [155.0, 193.0] { rect(px-9, y, 18, 5, 0x421931) }
                path([px,198, px,216], 0xfb874a, 3)
            }
        }

        let blossoms = [0x892348, 0xc43353, 0xed5263, 0xff8982]
        for side in [-1.0, 1.0] {
            place(side < 0 ? 958 : 2, 0) {
                c.scaleBy(x: side, y: 1)
                for j in 0..<4 {
                    var x = -14.0, y = Double(175-j*32)
                    for i in 0..<22 {
                        let nx = x+9+random()*12, ny = y-5+random()*7
                        path([x,y, nx,ny], 0x34162e, Double(max(1,19-i)))
                        x = nx
                        y = ny
                        if random() < 0.35 { continue }
                        path([x,y, x+14,y-20], 0x38142f, 3)
                        for k in 0..<16 {
                            circle(x+random()*56-14, y-42+random()*37, 3+random()*9, blossoms[k/4])
                        }
                    }
                }
            }
        }
        rect(0, 352, 960, 39, 0x42213a)
        for x in stride(from: 0.0, to: 970, by: 21) { rect(x, 356, 13, 38, 0x291932) }
        for x in stride(from: 20.0, to: 980, by: 100) {
            rect(x-6, 331, 12, 61, 0x26192f)
            rect(x-8, 332, 16, 6, 0xa04443)
            circle(x, 327, 6, 0xffb062)
        }
        for y in [338.0, 352.0, 379.0] {
            rect(0, y, 960, 9, 0x57213c)
            rect(0, y, 960, 2, 0xff9461)
        }

        c.saveGState()
        c.clip(to: CGRect(x: 0, y: 388, width: 960, height: 152))
        gradient([0xb25056, 0x77364a, 0x25152d], 385, 540, dx: 0, stops: [0,0.3,1])
        c.restoreGState()
        for y in [390.0, 402.0, 420.0, 446.0, 479.0, 523.0] {
            path([0,y, 960,y], 0x2c193781, 3)
            path([0,y+2, 960,y+2], 0xef807050, 1)
        }
        for i in -11...11 {
            path([Double(480+52*i),388, Double(480+120*i),540], 0x32163485, 2)
        }
        for i in 0..<650 {
            let x = random()*960, y = 388+random()*151
            oval(x, y, 2+random()*16, random()*1.2, x > 350 && x < 608 ? 0xffe3b043 : 0xff947a30)
            if i % 13 == 0 { leaf(x, y, random()*0.42, 4+random()*8, 0xfa7b8a) }
        }
        for _ in 0..<6 {
            let x = 410+random()*128, y = 135+random()*72
            path([x-9,y-4, x-3,y-3, x,y, x+5,y-5, x+10,y-7], 0x823453, 1.6)
        }
    }

    func pagoda(_ x: Double, _ y: Double, _ levels: Int, _ size: Double) {
        place(x, y) {
            c.scaleBy(x: size, y: size)
            for i in 0..<levels {
                let w = Double(33-i*3), top = Double(-29-i*30)
                rect(-w, top, w*2, 35, 0x692d4c)
                for j in 0..<5 { rect(-w+4+Double(j)*w*0.38, top+11, 5, 9, 0xffa161) }
                let r = w*1.87, eave = r*0.72, peak = r*0.24
                path([-r,top-10, -eave,top-6, -peak,top-14, 0,top-29, peak,top-14, eave,top-6,
                      r,top-10, r*0.86,top, r*0.39,top+7, -r*0.39,top+7, -r*0.86,top], 0x56294a)
                path([-r,top-11, -eave,top-7, -peak,top-15, 0,top-30], 0xffd78f, 1.5)
            }
            let apex = Double(-levels*30)
            path([0,apex, 0,apex-48], 0x54254a, 3)
            for j in 0..<4 { circle(0, apex-25-Double(j*5), 4-Double(j)*0.5, 0x54254a) }
        }
    }
}

// Values are the POSE component from game.k. Position and pose are independent
// so a jumping fighter can attack while the feet follow the simulated arc.
private struct Fighter {
    let right: Bool
    let light: Int
    let color: Int
    let shadow: Int
    let cloth: Int
    let ink = 0x1c1530
    let windup: Bool
    let strike: Bool
    let guarding: Bool
    let hurt: Bool
    let blocked: Bool
    let lean: Double
    let crouch: Double

    init(right: Bool, pose: Int) {
        self.right = right
        light = right ? 0xffe084 : 0x9cffee
        color = right ? 0xfa5340 : 0x21c7cf
        shadow = right ? 0x9d2141 : 0x146b91
        cloth = right ? 0x49213d : 0x224266
        windup = pose == 1
        strike = pose == 2
        guarding = pose == 3 || pose == 5
        hurt = pose == 4
        blocked = pose == 5
        switch pose {
        case 1: lean = -13; crouch = 10
        case 2: lean = 24; crouch = 5
        case 3, 5: lean = -3; crouch = 18
        case 4: lean = -22; crouch = -6
        default: lean = 6; crouch = 0
        }
    }
}

private extension PlayArt {
    func duel(_ x: Double, _ y: Double, _ rival: Double, _ state: [Int], _ t: Double) {
        for i in 0..<45 {
            let px = (Double(i*197)+t*28).truncatingRemainder(dividingBy: 990)-15
            let py = (Double(i*431)+t*27).truncatingRemainder(dividingBy: 430)+8*sin(t*2+Double(i))
            leaf(px, py, Double(i)+t*2, Double(4+i%8), 0xffb2a1ca)
        }
        fighter(rival, 435, state[12], Fighter(right: true, pose: state[11]), t)
        fighter(x, y, state[3], Fighter(right: false, pose: state[10]), t)

        for right in [false, true] {
            let hp = right ? 5-state[5] : state[6], energy = right ? 0xff6952 : 0x4ce5e4
            place(right ? 930 : 30, 27) {
                if right { c.scaleBy(x: -1, y: 1) }
                path([0,0, 406,0, 384,43, 30,43, 0,26], 0x180f28f2)
                for j in 0..<5 {
                    let dx = Double(9+j*76)
                    path([dx,7, dx+73,7, dx+67,20, dx-5,20], j < hp ? energy : 0x63354c)
                    if j < hp { path([dx,8, dx+73,8], right ? 0xffde94 : 0xc5fff7, 2) }
                }
            }
        }
        caption("霜狐   /   1P", 65, 59, 0xfff0d2, 13, anchor: 0)
        caption("炎鬼   /   CPU", 895, 59, 0xfff0d2, 13, anchor: 1)
        place(480, 46, .pi/4) {
            rect(-25, -25, 50, 50, 0x281324, 6)
            rect(-22, -22, 44, 44, 0xfcd185, 5)
        }
        caption("VS", 480, 46, 0x352037, 20, anchor: 0.5)
    }

    func caption(_ text: String, _ x: Double, _ y: Double, _ ink: Int, _ size: Double, anchor: Double) {
        let label = NSAttributedString(string: text, attributes: [
            .font: NSFont.boldSystemFont(ofSize: size),
            .foregroundColor: NSColor(cgColor: color(ink)) ?? NSColor.white
        ])
        let bounds = label.size()
        label.draw(at: CGPoint(x: x-bounds.width*anchor, y: y-bounds.height/2))
    }

    func fighter(_ x: Double, _ y: Double, _ speed: Int, _ f: Fighter, _ t: Double) {
        let step = speed != 0 ? sin(t*17)*10 : 0
        let dip = f.crouch + sin(t*4)*2 + abs(step)*0.45
        oval(x, 436, 69-(435-y)*0.16, 10, 0x25112ea0)
        place(x, y) {
            if f.right { c.scaleBy(x: -1, y: 1) }
            for d in [-1.0, 1.0] {
                let ankle = (40+step)*d
                let foot: Double = y < 434 ? (d < 0 ? -18 : -31) : min(0,d*step)
                let knee = 37*d+20, bend = -36+dip*0.62+foot*0.7
                path([ankle,foot-7, knee,bend, d*11,-64+dip], f.ink, 23)
                path([ankle,foot-7, knee,bend], f.cloth, 14)
                path([d*9,-64+dip, knee,bend], f.ink, 35)
                path([d*9,-65+dip, knee,bend-3], d < 0 ? f.cloth : f.shadow, 29)
                path([knee-9,bend-4, knee+8,bend-7, d*10,-63+dip], f.cloth, 9)
                for j in 0..<3 {
                    let weight = 0.23+Double(j)*0.11
                    let px = ankle+(knee-ankle)*weight, py = foot+(bend-foot)*weight-4
                    path([px-8,py-1, px+7,py+2], d < 0 ? f.shadow : f.color, 3)
                }
                rect(ankle-13, foot-13, 34, 14, f.ink, 5)
                rect(ankle-10, foot-3, 30, 3, f.shadow)
            }
            place(0, -65+dip) { torso(f, speed, t) }
            impact(f, t)
        }
    }

    func torso(_ f: Fighter, _ speed: Int, _ t: Double) {
        let lean = f.lean, neck = lean+6
        for i in 0..<2 {
            let w = Double(-114-i*20) + lean + (speed != 0 ? -10 : 0)
            let wave = sin(5*t+Double(i))*9 + Double(i*19)
            path([neck,-54, -37,-63, w*0.76,-54+wave, w,-63+wave, w+16,-50+wave, w,-48+wave,
                  w*0.76,-41+wave, -40,-47, neck,-39], i == 1 ? f.shadow : f.color)
            path([neck,-53, -37,-60, w*0.76,-51+wave, w,-61+wave], i == 1 ? f.color : f.light, 2)
        }
        arm(f, back: true)
        path([-30,14, lean-25,-49, lean+20,-50, 26,11, -6,3], f.ink)
        path([-25,8, lean-21,-46, lean+15,-46, 20,-3, -7,-7], f.cloth)
        path([lean-18,-42, lean+8,-23, lean+17,-41, lean+8,-11], f.color)
        path([-24,2, 21,-3], f.ink, 15)
        path([-23,0, 22,-5], f.shadow, 9)
        rect(-1, -8, 12, 11, 0xffcb69, 2)
        place(neck, -67, f.hurt ? -0.4 : f.strike ? 0.17 : 0.04) {
            if f.right {
                path([-19,16, -34,7, -23,1, -34,-18, -20,-14, -25,-31, -9,-24, 1,-36,
                      12,-21, 22,-25, 19,-8], f.ink)
                path([-24,-19, -12,-12, -19,-26, 0,-13, -3,-29, 11,-16], f.shadow)
            } else {
                path([-11,-9, -33,-32, -26,-7, -39,-10, -21,2, -28,9, 1,10], f.ink)
                oval(-19, -19, 11, 12, f.cloth)
            }
            circle(0, 0, 23, f.ink)
            circle(-1, -3, 19, f.cloth)
            path([-16,-13, -20,-34, -1,-20, 17,-15, 23,-27, 21,-2, 24,5, 12,20, -10,12],
                 f.hurt ? 0xffffff : f.right ? 0xbd2c39 : 0xfee6be)
            path([-8,-15, 9,-13, 21,-5, 16,6, 22,7, 12,17, 0,10], f.right ? 0xf95b40 : 0xfff9df)
            path([-8,-6, 14,0, 9,6, -2,2], f.ink)
            path([-5,-4, 10,1, 6,2], f.right ? 0xffe969 : 0x06c0bf)
            path([-14,1, -1,6, -7,11], f.color)
            path([17,7, 22,6, 20,10], f.ink)
            if f.right { path([-9,-12, -20,-34, -5,-25, 0,-14], 0xffdb78) }
            path([-18,12, 11,20, 18,16], f.ink, 13)
            path([-18,12, 8,18, 17,16], f.color, 7)
        }
        arm(f, back: false)
    }

    func arm(_ f: Fighter, back: Bool) {
        let shoulder = f.lean + (back ? 17 : -15)
        var ex = f.lean + (back ? 36 : -26), ey = -9.0
        var hx = f.lean + (back ? 53 : 18), hy = back ? -44.0 : -36.0
        if f.windup {
            ex -= 20
            hx -= back ? 17 : 42
            hy -= 11
        } else if f.strike && !back {
            ex = 68
            ey = -35
            hx = 107
            hy = -41
        } else if f.guarding {
            ex = f.lean + (back ? 40 : 20)
            ey = -18
            hx = f.lean + (back ? 41 : 29)
            hy = back ? -63 : -56
        } else if f.hurt {
            ex -= 13
            hx -= 34
            hy = -1
        }
        path([shoulder,-36, ex,ey, hx,hy], f.ink, 26)
        path([shoulder,-36, ex,ey], back ? f.cloth : f.shadow, 21)
        path([shoulder,-36, ex,ey-3], back ? f.shadow : f.color, 11)
        path([ex,ey, hx,hy], back ? f.cloth : f.color, 18)
        path([ex,ey-5, hx,hy-6], back ? f.shadow : f.light, 3)
        for j in 1...3 {
            let weight = Double(j)*0.23
            circle(ex+(hx-ex)*weight, ey+(hy-ey)*weight, 7, back ? f.ink : f.cloth)
        }
        place(hx, hy, atan2(hy-ey, hx-ex)) {
            rect(-12, -13, 27, 26, f.ink, 6)
            rect(-9, -10, 20, 20, f.hurt ? 0xffffff : f.color, 5)
            rect(-8, -9, 16, 7, f.light, 3)
            rect(-10, 4, 17, 6, f.shadow, 2)
        }
    }

    func impact(_ f: Fighter, _ t: Double) {
        if f.windup { glow(26, -103, 45, f.color << 8 | 0xbd) }
        if f.strike {
            glow(110, -100, 52, f.color << 8 | 0xb0)
            path([3,-144, 77,-133, 143,-107, 82,-118], f.light)
            path([39,-71, 128,-96, 91,-79], f.color)
            circle(117, -102, 10, 0xffffd7)
        }
        if f.guarding {
            c.beginPath()
            c.addArc(center: CGPoint(x: 12, y: -79), radius: 59, startAngle: -1.19, endAngle: 1.19, clockwise: false)
            c.setStrokeColor(color(f.light))
            c.setLineWidth(4)
            c.strokePath()
            glow(63, -80, 37, f.color << 8 | 0x97)
        }
        if f.hurt || f.blocked {
            let x = f.hurt ? 15.0 : 65.0, y = f.hurt ? -109.0 : -82.0
            glow(x, y, 65, 0xffefb3da)
            for i in 0..<11 {
                let a = Double(i)*turn/11+t*2, r = 41+20*sin(Double(i*36))
                path([x,y, x+cos(a)*r,y+sin(a)*r, x+cos(a+0.21)*17,y+sin(a+0.21)*17],
                     i % 2 == 1 ? 0xffffea : 0xffb134)
            }
        }
    }
}
