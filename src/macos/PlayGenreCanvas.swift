import AppKit

/// Flat game boards and screen-space HUD for the native 3D surface.
struct GenreCanvas {
    let ctx: CGContext
    let accent: Int
    let zh: Bool

    private func ink(_ rgb: Int, _ v: Double = 1) -> CGColor {
        CGColor(red: Double((rgb >> 16) & 255)*v/255, green: Double((rgb >> 8) & 255)*v/255,
                blue: Double(rgb & 255)*v/255, alpha: 1)
    }

    private func face(_ pts: [CGPoint], _ tint: CGColor) {
        guard let first = pts.first else { return }
        ctx.beginPath()
        ctx.move(to: first)
        for p in pts.dropFirst() { ctx.addLine(to: p) }
        ctx.closePath()
        ctx.setFillColor(tint)
        ctx.fillPath()
    }

    func poly(_ pts: [(Double, Double)], _ rgb: Int) {
        face(pts.map { CGPoint(x:$0.0,y:$0.1) }, ink(rgb))
    }

    func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ rgb: Int, _ r: Double = 8) {
        guard w > 0 && h > 0 else { return }
        let radius = min(r, w/2, h/2)
        ctx.setFillColor(ink(rgb))
        ctx.addPath(CGPath(roundedRect: CGRect(x:x,y:y,width:w,height:h), cornerWidth: radius, cornerHeight: radius, transform: nil))
        ctx.fillPath()
    }

    func dot(_ x: Double, _ y: Double, _ r: Double, _ rgb: Int) {
        let rect = CGRect(x:x-r, y:y-r, width:2*r, height:2*r)
        ctx.setFillColor(ink(rgb))
        ctx.fillEllipse(in: rect)
    }

    func line(_ x: Double, _ y: Double, _ u: Double, _ v: Double, _ rgb: Int, _ width: Double = 3) {
        ctx.beginPath()
        ctx.move(to: CGPoint(x:x,y:y))
        ctx.addLine(to: CGPoint(x:u,y:v))
        ctx.setLineWidth(width)
        ctx.setStrokeColor(ink(rgb))
        ctx.setLineCap(.round)
        ctx.strokePath()
    }

    func text(_ value: String, _ x: Double, _ y: Double, _ size: Double = 20, _ rgb: Int = 0xffffff) {
        let p = CGPoint(x:x,y:y)
        let attrs: [NSAttributedString.Key:Any] = [
            .font: NSFont.systemFont(ofSize: size, weight: .semibold),
            .foregroundColor: NSColor(cgColor: ink(rgb)) ?? .white
        ]
        let label = value as NSString
        let s = label.size(withAttributes: attrs)
        label.draw(at: NSPoint(x:p.x-s.width*0.5, y:p.y-s.height*0.5), withAttributes: attrs)
    }

    func tag(_ title: String, _ x: Double, _ y: Double, _ rgb: Int) {
        let w = (title as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 17, weight: .semibold)]).width+28
        box(x-w/2,y-16,w,32,0x101928,14)
        text(title,x,y,17,rgb)
    }

    func bar(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ ratio: Double, _ rgb: Int) {
        box(x,y,w,h,0x31405a,h/2)
        box(x,y,w*max(0,min(1,ratio)),h,rgb,h/2)
    }

    @MainActor static func render(_ ctx: CGContext, _ runtime: PlayRuntime, _ g: Int, _ s: [Int], ready: Bool, world: PlayWorld?) {
        let palette = [0xffb365,0x7beed2,0xfabda1,0xffcc78,0x99bbff,0xd8afff,0xffdf82,0x89ecfb]
        let a = palette[g % palette.count]
        let zh = runtime.tagline.unicodeScalars.contains { (0x4e00...0x9fff).contains($0.value) }
        let hud = GenreCanvas(ctx:ctx,accent:a,zh:zh)
        if let world {
            world.labels(hud,s)
            hud.box(0,0,960,58,0x0e1727,0)
        } else {
            let c = hud
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [hud.ink(0x202c46),hud.ink(0x0b1424)] as CFArray, locations:[0,1])!
            ctx.drawLinearGradient(gradient, start: CGPoint(x:120,y:0), end:CGPoint(x:640,y:540), options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
            ctx.saveGState()
            ctx.clip(to: CGRect(x:0,y:58,width:960,height:416))
            switch g {
            case 0..<20: PlayFirst.draw(c,g,s)
            case 20..<40: PlayMiddle.draw(c,g,s)
            default: PlayLast.draw(c,g,s)
            }
            ctx.restoreGState()
        }
        // The title, timer and exact score live in the native window chrome.
        let message: String
        if let outcome = PlayNetworkPeer.outcome(g, s, zh) { message = outcome }
        else if s[18] == 1 { message = zh ? "挑战成功    ↩ 再玩一次" : "Cleared    ↩ Replay" }
        else if s[18] == 2 { message = zh ? "本轮结束    ↩ 再试一次" : "Round over    ↩ Retry" }
        else if world != nil { message = PlayWorldHUD.status(g, s, zh) }
        else if ready { message = zh ? "按方向键或空格开始" : "Arrows or Space to start" }
        else { message = "" }
        if !message.isEmpty { hud.text(message,480,24,18,s[18]==2 ? 0xff9d99 : a) }
        hud.bar(60, message.isEmpty ? 26 : 46,840,6,Double(s[5])/Double(runtime.target),a)
        hud.box(0,474,960,66,0x0e1727,0)
        let hint = PlayNetworkPeer.hint(g, s, zh) ?? runtime.tagline
        let w = (hint as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:18,weight:.semibold)]).width
        if w > 1190 {
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            style.lineBreakMode = .byWordWrapping
            (hint as NSString).draw(in: CGRect(x:24,y:486,width:912,height:47), withAttributes:[
                .paragraphStyle:style, .font:NSFont.systemFont(ofSize:16,weight:.medium),
                .foregroundColor:NSColor.white])
        } else {
            hud.text(hint,480,506,min(18,18*910/max(w,1)),0xd4e4f3)
        }
    }
}
