// Native scenes for the final twenty genres. Positions and outcomes come
// from the K snapshot. Visual rhythms use its clock, including in replays.
import Foundation

enum PlayLast {
    private static let ink = 0x101A31, panel = 0x1B2C47, rim = 0x395270
    private static let paper = 0xE8F3FF, muted = 0x9FB7D1, gold = 0xFFCE65
    private static let mint = 0x56EAC7, rose = 0xFF7089, blue = 0x65B1FF
    private static let palette = [mint, rose, gold, blue, 0xB998FF]

    static func draw(_ c: GenreCanvas, _ g: Int, _ s: [Int]) {
        guard s.count >= 20 else { return }
        switch g {
        case 40: circuit(c, s)
        case 41: rally(c, s)
        case 42: football(c, s)
        case 43: hoops(c, s)
        case 44: ferry(c, s)
        case 45: portrait(c, s)
        case 46: lantern(c, s)
        case 47: casebook(c, s)
        case 48: scope(c, s)
        case 49: shoulder(c, s)
        case 50: curtains(c, s)
        case 51: rail(c, s)
        case 52: lanes(c, s)
        case 53: ring(c, s)
        case 54: freight(c, s)
        case 55: rooms(c, s)
        case 56: sortCount(c, s)
        case 57: gaze(c, s)
        case 58: anchors(c, s)
        case 59: territory(c, s)
        default: break
        }
    }

    private static func path(_ c: GenreCanvas, _ points: [(Double, Double)], _ color: Int, _ width: Double = 2) {
        for (a,b) in zip(points, points.dropFirst()) { c.line(a.0, a.1, b.0, b.1, color, width) }
    }

    private static func orbit(_ c: GenreCanvas, _ x: Double, _ y: Double, _ r: Double, _ color: Int,
                              _ fraction: Double = 1, _ ratio: Double = 1, _ width: Double = 2) {
        let steps = max(1, Int(r * 0.35))
        let points = (0...steps).map { i -> (Double, Double) in
            let a = Double.pi * 2 * fraction * Double(i) / Double(steps)
            return (x + r * sin(a), y - ratio * r * cos(a))
        }
        path(c, points, color, width)
    }

    private static func star(_ c: GenreCanvas, _ x: Double, _ y: Double, _ r: Double, _ color: Int) {
        let points = (0..<10).map { i -> (Double, Double) in
            let a = Double.pi * Double(i) / 5
            let d = i % 2 == 0 ? r : r * 0.5
            return (x + sin(a) * d, y - cos(a) * d)
        }
        c.poly(points, color)
    }

    private static func pawn(_ c: GenreCanvas, _ x: Double, _ y: Double, _ color: Int) {
        c.dot(x, y+4, 16, ink)
        c.dot(x, y, 15, color)
        c.box(x-10, y-7, 20, 10, ink, 5)
        c.line(x+1, y-2, x+6, y-2, paper, 3)
    }

    private static func circuit(_ c: GenreCanvas, _ s: [Int]) {
        let car = 480 + Double(s[1])
        let turn = [140.0,-120,-170,100][s[5]%4]
        let bend = Double(s[3]) / 100
        let x = 480 + turn * (0.48 + 0.52*bend)
        let y = 133 + bend*246
        let half = 68 * (0.48 + 0.52*bend)
        c.dot(480, 130, 48, 0xFF9267)
        for i in 0..<12 {
            let b = 60 + Double(i)*70
            c.poly([(b-24,158),(b+40,Double(100+i*37%49)),(b+86,158)], 0x44345F)
        }
        c.poly([(320,128),(640,128),(873,433),(87,433)], 0x27354B)
        for direction in [-1.0,1.0] {
            c.line(480+direction*160,128,480+direction*393,433,rose,5)
            for i in 0..<10 {
                let r = Double(i*30 + s[3]*3%30)
                let p = 480 + direction*(160 + r*233/305)
                c.line(p,128+r,p+direction*8,138+r,paper,5)
            }
            for i in 0..<6 {
                let r = Double(i*50 + s[3]%50)
                let p = 480 + direction*(65 + r/3)
                c.line(p,130+r,p+direction*5,145+r,muted,3)
            }
        }
        for a in [x-half,x+half] {
            c.line(a,y,a,y-37,gold,5)
            c.poly([(a,y-37),(a+20,y-30),(a,y-22)], gold)
        }
        c.line(x-half,y,x+half,y,mint,4)
        for side in [-1.0,1.0] {
            c.box(car+side*18-5,359,10,14,ink,3)
            c.box(car+side*18-5,389,10,14,ink,3)
        }
        c.box(car-19,352,38,55,c.accent,10)
        c.line(car,356,car,393,paper,4)
        c.box(car-15,364,30,16,ink,5)
        c.line(car-21,399,car+21,399,rose,6)
        c.tag("GATE " + String(min(8,s[5]+1)) + " / 8",147,96,gold)
        for i in 0...1 {
            let ticks = s[7+i] == 0 ? (i == s[5]/4 ? s[0]-s[7] : 0) : s[7+i]
            c.text(String(format: "L%d   %.2fs",i+1,Double(ticks)*0.05),830,92+Double(i)*25,17,paper)
        }
    }

    private static func rally(_ c: GenreCanvas, _ s: [Int]) {
        c.box(157,101,646,331,0x197372,12)
        for x in [173.0,480,787] { c.line(x,116,x,417,0x9BD9CD,2) }
        for y in [116.0,417] { c.line(173,y,787,y,paper) }
        c.line(148,266,812,266,ink,10)
        c.line(148,261,812,261,paper)
        let serve = (s[5]+s[9])%2 == 0
        let outgoing = s[8]==1 || (s[8]==0 && serve)
        let t = s[8]==0 ? 0 : 1 - Double(s[3])/28
        let y = outgoing ? 393-254*t : 139+254*t
        let x = 480 + Double(s[8]==0 ? (serve ? s[1] : s[2]) : s[7])
        let online = s[19]&1024 != 0
        if online {
            c.box(418+Double(s[2]),124,124,13,s[8]==1 && s[3]<=7 ? gold : rose,7)
        } else { c.box(440+Double(s[2]),124,80,13,rose,7) }
        let ready = s[8]==2 && s[3]<=7
        c.box(418+Double(s[1]),396,124,14,ready ? gold : mint,7)
        c.dot(x,y+7,9,0x155154)
        c.dot(x,y-19*sin(.pi*t),10,gold)
        c.text(online ? "P2" : "CPU",875,144,18,rose)
        c.text(String(s[9]),875,178,32,paper)
        c.text("P1",875,350,18,mint)
        c.text(String(s[5]),875,385,32,paper)
        if s[8]==0 && serve { c.tag(c.zh ? "空格发球" : "SERVE",480,350,gold) }
        if s[8]==0 && !serve && online { c.tag(c.zh ? "空格发球" : "SERVE",480,180,gold) }
        if ready { c.tag(s[3]>3 ? "→" : "←",90,384,gold) }
    }

    private static func football(_ c: GenreCanvas, _ s: [Int]) {
        for i in 0..<10 {
            c.box(75+Double(i)*79,102,79,316,i%2==0 ? 0x12605C : 0x155450,0)
        }
        let edge = 0x74BFA7
        path(c,[(75,102),(865,102),(865,418),(75,418),(75,102)],edge)
        c.line(470,102,470,418,edge,2)
        orbit(c,470,260,69,edge)
        path(c,[(865,151),(756,151),(756,369),(865,369)],edge)
        c.box(865,186,27,148,0x43767C,2)
        for i in 0...7 { c.line(865,187+21*Double(i),892,187+21*Double(i),paper,1) }
        let px = [110,360,620], py = [260,174,338]
        if s[5]<3 {
            let limit = px[s[5]]+84
            for i in 0..<20 { c.line(Double(limit),110+Double(i)*15,Double(limit),117+Double(i)*15,gold,2) }
            for i in (s[5]+1)..<3 { pawn(c,Double(px[i]),Double(py[i]),blue) }
            if s[4]==0 {
                pawn(c,Double(s[1])-13,Double(s[2]),mint)
                if s[1]>=limit {
                    c.tag(s[5]==2 ? (c.zh ? "射门" : "SHOOT") : (c.zh ? "传球" : "PASS"),Double(s[1]),Double(s[2])-34,gold)
                }
            }
        }
        c.box(836,Double(s[3])-24,17,48,rose,9)
        if s[5]==2 && s[4]==0 {
            for j in 0..<7 {
                let u = Double(j+1)/8
                c.dot(Double(s[1]) + u * Double(865-s[1]),Double(s[2]),2,paper)
            }
        }
        c.dot(Double(s[1])+6,Double(s[2]),9,paper)
        c.dot(Double(s[1])+6,Double(s[2]),4,ink)
        c.text("× " + String(s[6]),827,85,17,rose)
    }

    private static func hoops(_ c: GenreCanvas, _ s: [Int]) {
        let hoop = [650,750,550,700,600][min(4,s[7])]
        let target = Double(hoop)
        for i in 0..<18 {
            let y = 250+Double(i*57%94)
            let x = 60+Double(i)*46
            c.box(x,y,43,389-y,0x233451,2)
            c.box(x+7,y+13,8,6,rim,1)
        }
        c.line(55,390,906,390,muted)
        c.box(802,140,12,250,rim)
        c.line(target+36,148,808,148,rim,7)
        c.box(target+31,117,8,101,paper,2)
        path(c,[(target-28,195),(target-14,231),(target+16,231),(target+28,195)],paper)
        c.line(target-30,195,target+32,195,s[8]==1 ? mint : rose,6)
        let p = Double(s[1])
        if s[2]==0 && p>0 {
            for i in stride(from: 1, through: 25, by: 2) {
                let t = Double(i)
                c.dot(150+p*t,370-32*t+t*t,3,gold)
            }
        }
        let x = s[2]==0 ? 150.0 : Double(s[3]), y = s[2]==0 ? 370.0 : Double(s[4])
        if x<944 {
            c.dot(x,y,15,0xFFA44E)
            c.line(x-14,y,x+14,y,ink,2)
            orbit(c,x,y,6,ink,1,2.4)
        }
        if s[8]==1 { c.tag("+1",target,93,mint) }
        c.tag(String(min(s[7]+1,5))+" / 5",110,100,paper)
        c.bar(183,424,594,12,p/30,gold)
        c.box(183+594*(target-150)/750-22,441,44,6,mint,3)
    }

    private static func choices(_ c: GenreCanvas, _ s: [Int], _ title: String, _ values: [String]) {
        c.box(114,291,732,149,ink,22)
        c.text(title,480,328,21,paper)
        for i in 0...1 {
            let x = 135.0 + Double(i)*357
            c.box(x,364,332,54,s[1]==i ? mint : panel,12)
            c.text(values[i],x+166,391,18,s[1]==i ? ink : paper)
        }
    }

    private static func ferry(_ c: GenreCanvas, _ s: [Int]) {
        c.dot(671,155,57,gold)
        c.box(70,202,820,91,0x193756)
        for i in 0..<28 {
            let x = 94+Double((i*167+s[0])%735), y = 206+Double(i*57%84)
            c.line(x,y,x+Double(18+i%6*7),y,i%5==0 ? gold : rim,2)
        }
        let x = 233.0 + Double(s[5])*110, y = 228 + sin(Double(s[0])/10)*5
        c.poly([(x-73,y),(x+67,y),(x+39,y+26),(x-48,y+26)],0x7A5758)
        c.line(x,y,x,y-111,muted,4)
        c.poly([(x+5,y-104),(x+5,y-9),(x+52,y-9)],paper)
        if s[2]==1 { pawn(c,x-36,y-10,mint) }
        if s[3]==1 { c.dot(x,y-116,10,gold) }
        let zh = c.zh
        if s[5]>0 {
            c.tag(s[2]==1 ? (zh ? "同行 · 守塔人" : "Keeper aboard") : (zh ? "独自航行" : "Sailing alone"),218,108,mint)
        }
        if s[5]>1 {
            c.tag(s[3]==1 ? (zh ? "信号灯" : "Lantern") : (zh ? "货箱" : "Cargo"),218,148,gold)
        }
        let lines = zh ? ["雾锁海峡。守塔人落水了。","渡船只能再带一件货物。","雾更浓了，用什么引航？"] :
            ["The keeper fell overboard in the fog.", "The ferry has room for one object.", "The fog thickens. How will you navigate?"]
        let replies = zh ? [["救起守塔人","继续赶路"],["打捞货箱","带上信号灯"],["请守塔人带路","向灯塔发信号"]] :
            [["Rescue the keeper","Keep sailing"],["Salvage a chest","Take a lantern"],["Ask the keeper","Signal the lighthouse"]]
        if s[5]<3 { choices(c,s,lines[s[5]],replies[s[5]]) }
        else { c.tag(s[18]==1 ? (zh ? "穿雾归港" : "Home port") : (zh ? "迷失海峡" : "Lost at sea"),480,360,gold) }
    }

    private static func portrait(_ c: GenreCanvas, _ s: [Int]) {
        let zh = c.zh, face = 0xFFCAAF, hair = 0x463550
        c.box(173,77,614,225,0x544469,26)
        c.dot(312,166,68,0xF1A679)
        for i in 0..<9 {
            let x = 210.0+Double(i)*66
            c.line(x,260,x+26,206,muted,1)
        }
        c.poly([(367,300),(397,255),(480,227),(563,255),(593,300)],0x459FA8)
        c.dot(480,188,81,hair)
        c.dot(480,189,65,face)
        c.poly([(404,193),(423,125),(515,112),(555,193),(503,153),(463,180),(475,155)],hair)
        for x in [455.0,505] {
            c.line(x-7,182,x+7,180,hair,3)
            c.dot(x,196,6,hair)
            c.dot(x+2,194,2,paper)
            if s[2]>0 { c.line(x-6,210,x+6,210,0xFA9985,4) }
        }
        path(c,[(470,219),(480,s[2]>0 ? 225 : 219),(490,219)],hair,3)
        c.box(402,98,151,28,rose,14)
        c.dot(476,111,32,rose)
        c.tag((zh ? "信任   " : "TRUST   ") + String(s[2])+" / 2",682,118,mint)
        if s[5]==2 {
            c.tag(s[2]==2 ? (zh ? "一起画完了风" : "We painted the wind") : (zh ? "未寄出的画" : "An unsent sketch"),480,359,gold)
            return
        }
        let lines = zh ? ["我想画的是风，不是山。","你听见风穿过松针了吗？","你也觉得我该照着照片画吗？"] :
            ["I want to paint the wind, not a mountain.", "Do you hear the pines rustle?", "Should I just copy a photograph, too?"]
        let replies = zh ? [["拍张山景照吧","去松林找风吧"],["听，像海浪一样","还是快点画吧"],["想画什么都可以","当然，照片更准确"]] :
            [["Take a photo", "Let's visit the pines"],["Yes, like waves","Just start painting"],["Follow your heart","Yes, always"]]
        let branch = s[5]==0 ? 0 : s[3]==1 ? 1 : 2
        choices(c,s,lines[branch],replies[branch])
    }

    private static func lantern(_ c: GenreCanvas, _ s: [Int]) {
        let x = Double(s[1]), y = Double(s[2]), zh = c.zh
        c.box(69,79,822,369,0x080F1F,14)
        let radius = 121 - min(74,Double(s[0])*0.074)
        for i in 0..<3 {
            // Clip in world space so the light stays below the HUD even in
            // the projected view, without shifting its centre off the hero.
            let reach = radius*Double(4-i)/4
            let edge = (0..<56).map { k -> (Double,Double) in
                let angle = Double(k) * Double.pi/28
                let px = max(70,min(890,x + reach*cos(angle)))
                let py = max(80,min(447,y + reach*sin(angle)))
                return (px,py)
            }
            c.poly(edge,[0x142337,0x28364C,0x3A4756][i])
        }
        c.box(95,369,79,48,0x195C59,8)
        c.text(zh ? "归处" : "HOME",134,393,16,mint)
        let px = [134.0,826,826], py = [130.0,130,392]
        for i in 0..<3 where s[8] & (1<<i) == 0 {
            if hypot(px[i]-x,py[i]-y)<radius {
                c.box(px[i]-12,py[i]-16,24,32,gold,3)
                for j in 0..<3 { c.line(px[i]-6,py[i]-7+Double(j)*6,px[i]+6,py[i]-7+Double(j)*6,ink,2) }
            } else { c.dot(px[i],py[i],3,muted) }
        }
        let dx = Double(s[3]), dy = Double(s[4])
        let danger = s[7]==1
        c.dot(dx,dy,27,danger ? 0x722A47 : 0x151729)
        for a in [-1.0,1.0] { c.line(dx+a*5,dy,dx+a*13,dy-5,rose,4) }
        if danger { orbit(c,dx,dy,31+Double(s[0]%12)*2,rose) }
        c.bar(314,95,332,6,1-Double(s[0])/1000,gold)
        c.text(s[10]==0 ? (zh ? "警报开" : "Alert on") : (zh ? "静音" : "Muted"),785,95,15,muted)
        pawn(c,x,y,danger ? rose : mint)
    }

    private static func casebook(_ c: GenreCanvas, _ s: [Int]) {
        let zh = c.zh, verdict = s[5]==2
        let claims = zh ? ["23 时车站停电","夜车未曾停靠","司机穿蓝衣"] :
            ["Power was off at 23:00","No night train stopped","Driver wore blue"]
        let evidence = zh ? ["23 时夜车停靠 5 分钟","衣柜：三套蓝制服","供电表：23 时正常"] :
            ["23:00 train stopped 5 min","Three blue uniforms","Power stable at 23:00"]
        let answers = zh ? ["夜车未到","停电逼停夜车","夜车正常停站"] :
            ["Train absent","Outage stopped train","Train stopped with power"]
        c.text(verdict ? (zh ? "哪一项符合全部证据？" : "Which account fits all the evidence?") :
                (zh ? "证词    ← →" : "CLAIMS    ← →"),480,100,21,paper)
        for i in 0...2 {
            let x = 208.0+Double(i)*272
            let selected = s[1]==i
            let found = s[3] & (1<<i) != 0
            c.box(x-126,132,252,82,selected ? mint : panel,13)
            c.text(String(format:"%02d",i+1),x,151,14,selected ? ink : muted)
            c.text((verdict ? answers : claims)[i],x,183,17,selected ? ink : paper)
            if !verdict && found {
                let dest = [2,0,1][i]
                c.line(x,214,208+Double(dest)*272,314,gold,3)
            }
        }
        if !verdict {
            c.text(zh ? "证物   ↑ ↓" : "EVIDENCE   ↑ ↓",144,265,17,muted)
            for i in 0...2 {
                let x = 208.0+Double(i)*272, selected = s[2]==i
                c.box(x-126,314,252,75,selected ? gold : panel,13)
                c.text(evidence[i],x,352,15,selected ? ink : paper)
            }
        } else {
            c.tag(zh ? "按空格提交结论" : "SPACE  /  Submit finding",480,312,gold)
        }
        c.text((zh ? "剩余机会  " : "CHANCES  ")+String(s[6]),480,430,16,rose)
    }

    private static func crosshair(_ c: GenreCanvas, _ x: Double, _ y: Double, _ tint: Int) {
        for d in [-1.0,1.0] {
            c.line(x+d*13,y,x+d*28,y,tint,3)
            c.line(x,y+d*13,x,y+d*28,tint,3)
        }
        c.dot(x,y,4,tint)
    }

    private static func scope(_ c: GenreCanvas, _ s: [Int]) {
        let x = 480 + Double(s[1]), tile = 480 + Double(s[3])
        for i in 0...8 {
            let u = 90.0 + Double(i)*98
            c.line(480,255,u,435,rim,1)
            c.line(480,255,u,98,rim,1)
        }
        c.box(116,181,728,149,ink,4)
        c.line(116,255,844,255,panel,6)
        c.box(tile-38,217,76,76,palette[s[4]],14)
        c.box(tile-26,229,52,52,ink,9)
        c.text(String(s[4]+1),tile,255,29,palette[s[4]])
        let tint = palette[s[2]]
        crosshair(c,x,255,paper)
        let muzzle = 480 + Double(s[1])*0.26
        c.poly([(muzzle-82,452),(muzzle-34,373),(muzzle+34,373),(muzzle+82,452)],panel)
        c.box(muzzle-23,379,46,15,tint,4)
        if s[7]>0 { c.line(muzzle,379,x,255,tint,6) }
        for i in 0..<3 {
            c.dot(445+Double(i)*35,420,s[2]==i ? 12 : 8,palette[i])
            if s[2]==i { c.text(String(i+1),445+Double(i)*35,420,14,ink) }
        }
        c.text("× " + String(s[6]),852,100,19,rose)
    }

    private static func shoulder(_ c: GenreCanvas, _ s: [Int]) {
        let x = 480 + Double(s[1])*0.55
        for i in -4...4 {
            let dx = Double(i)*93
            c.line(x,262,480+dx,446,rim,2)
        }
        c.line(76,262,884,262,rim)
        for i in 0...4 {
            let bx = 480 + Double([-160,240,0,-240,160][i]) - Double(s[1])*0.45
            let by = Double([220,140,180,120,240][i])
            let tone = i<s[5] ? mint : palette[i]
            c.line(bx,by,bx,296,rim,2)
            c.dot(bx,by,22,i<=s[5] ? tone : panel)
            c.text(i<s[5] ? "✓" : String(i+1),bx,by,17,i<=s[5] ? ink : tone)
            if i==s[5] { orbit(c,bx,by,28,tone) }
        }
        c.poly([(x-63,446),(x-37,367),(x+31,365),(x+68,446)],blue)
        c.dot(x,352,36,paper)
        c.box(x-27,332,54,31,ink,15)
        c.box(x-26,386,52,56,panel)
        c.box(x+32,351,29,75,muted,5)
        if s[7]>0 { c.line(x+46,360,x,Double(s[2]),gold,5) }
        crosshair(c,x,Double(s[2]),paper)
        c.text("× " + String(s[6]),867,97,19,rose)
    }

    private static func curtains(_ c: GenreCanvas, _ s: [Int]) {
        let i = s[3], p = s[4]
        let row = Double(84+p*(6+i/2*2))
        let gap = 480 + [-180,0,180,60,-180,60][i]+(i/2)*(p%8-4)
        c.box(178,77,604,377,ink)
        for j in -4...4 {
            let x = 480 + Double(j)*60
            c.line(x,85,x,445,panel,1)
        }
        for k in -11...11 {
            let tx = 480+k*25
            if abs(tx-gap)>46 {
                let x = Double(tx)
                c.dot(x,row,10,palette[1+i/2])
                c.dot(x,row,5,paper)
                if row>120 { c.line(x,row-16,x,row-31,rim,4) }
            }
        }
        if s[7]==0 { star(c,Double(gap),row,18,gold) }
        let px = Double(s[1]+480), py = Double(s[2])
        c.poly([(px,py-21),(px-18,py+13),(px,py+7),(px+18,py+13)],mint)
        c.dot(px,py,5,ink)
        c.text("WAVE",101,160,15,muted)
        c.text("0"+String(i/2+1),101,193,25,paper)
        for j in 0..<5 { star(c,849,155+Double(j)*42,14,s[5]>j ? gold : rim) }
    }

    private static func rail(_ c: GenreCanvas, _ s: [Int]) {
        let px = Double(480+s[1])
        c.box(121,249,718,32,panel,16)
        for i in 0..<24 {
            let x = 135 + Double(i)*30
            c.line(x,258,x,272,rim,3)
        }
        for i in 0..<8 {
            let x = Double(480+[-160,60,220,-40,-230,170,-100,240][i])
            let y = [118.0,410,118,118,410,410,118,410][i]
            let color = i<s[5] ? mint : i==s[5] ? gold : rim
            if i==s[5] { c.line(x,265,x,y,rim,2) }
            c.box(x-24,y-24,48,48,color,13)
            c.text(i<s[5] ? "✓" : String(i+1),x,y,20,ink)
        }
        let dir = Double(s[2])
        c.line(px,265,px,265+dir*(s[3]==1 ? 144 : 42),s[3]==1 ? gold : mint,7)
        c.dot(px,265,23,blue)
        c.dot(px,265,13,ink)
        c.dot(px,265+dir*9,6,paper)
    }

    private static func lanes(_ c: GenreCanvas, _ s: [Int]) {
        let online = s[19]&1024 != 0
        for i in 0..<3 {
            let y = Double(139+i*111)
            c.box(89,y-40,782,80,i==s[1] ? rim : panel,19)
            c.box(102,y-28,55,56,mint,10)
            c.box(803,y-28,55,56,rose,10)
            c.text(["A","B","C"][i],129,y,19,ink)
            if i==s[3] { c.text("≪",830,y,26,ink) }
            let x = 160 + Double(s[10+i])*6.4
            c.line(159,y,800,y,rose,5)
            c.line(159,y,x,y,mint,5)
            for k in 0..<4 {
                let d = Double((k*25+s[0])%100)/100
                c.dot(160+(x-160)*d,y,6,paper)
                c.dot(800-(800-x)*d,y,6,gold)
            }
            c.dot(x,y,21,ink)
            c.text(String(s[10+i]),x,y,15,paper)
            if s[7+i]>0 { c.text("+"+String(s[7+i]),200,y-18,15,mint) }
            if online && s[13+i]>0 { c.text("+"+String(s[13+i]),760,y-18,15,rose) }
            if i==s[1] { c.text("›",65,y,34,gold) }
        }
        for j in 0...1 {
            c.bar((online ? 152 : 352)+Double(j)*134,427,125,12,Double(min(20,max(0,s[2]-j*20)))/20,online ? mint : gold)
            if online { c.bar(552+Double(j)*134,427,125,12,Double(min(20,max(0,s[4]-j*20)))/20,rose) }
        }
    }

    private static func ring(_ c: GenreCanvas, _ s: [Int]) {
        let cx = 480 + Double(s[3]), cy = 263.0, r = Double(s[4])
        c.dot(cx,cy,r,0x184144)
        orbit(c,cx,cy,r,mint)
        c.line(320,cy,640,cy,rim,2)
        let obstacle = Double(s[7]+480)
        c.box(obstacle-20,cy-13,40,26,rose,5)
        let online = s[19]&1024 != 0
        for i in 0..<(online ? 4 : 5) where s[8] & (1<<i) == 0 {
            let x = Double(480+s[9+i])
            let y = cy+Double([68,72,-42,-47,34][i])
            c.dot(x,y,10,palette[(i+1)%5])
            c.dot(x,y,4,ink)
        }
        if !online || s[8]&32 == 0 { pawn(c,480+Double(s[1]),cy+Double(s[2]),paper) }
        if online && s[8]&16 == 0 { pawn(c,480+Double(s[14]),cy+Double(s[15]),rose) }
        c.text(c.zh ? "幸存者" : "SURVIVORS",156,194,16,muted)
        c.text(String(6-s[5]-(s[8]&32 == 0 ? 0 : 1)),156,242,45,paper)
        c.text("R = "+String(s[4]),156,323,18,mint)
    }

    private static func freight(_ c: GenreCanvas, _ s: [Int]) {
        let stage = min(2,s[5])
        let a = 439.0 + Double([-200,172,-84][stage])
        let b = 269.0 + Double([84,-92,40][stage])
        let x = 439.0 + Double(s[1]), y = 269.0 + Double(s[2])
        c.box(162,109,560,316,panel,12)
        for i in 0...8 {
            let tx = 200+Double(i)*60
            c.line(tx,155,tx,392,rim,1)
        }
        c.line(188,137,690,137,muted,4)
        c.line(695,143,695,392,muted,4)
        c.box(a-18,120,36,34,gold,6)
        c.box(679,b-14,32,28,gold,6)
        c.line(x,137,x,410,mint,3)
        c.line(182,y,695,y,blue,3)
        c.box(x-21,119,42,36,mint,8)
        c.box(678,y-18,40,36,blue,8)
        c.text("A",x,137,18,ink)
        c.text("B",698,y,18,ink)
        c.box(a-21,b-21,42,42,ink)
        path(c,[(a-15,b-15),(a+15,b-15),(a+15,b+15),(a-15,b+15),(a-15,b-15)],gold)
        c.line(a-14,b+14,a+14,b-14,gold,2)
        orbit(c,x,y,18,s[3]>0 ? mint : paper)
        c.text(stage==1 ? "B → A" : "A → B",816,168,24,gold)
        c.text("A   ← →",816,232,20,mint)
        c.text("B    ↑ ↓",816,267,20,blue)
        c.bar(746,333,140,12,Double(s[3])/24,mint)
        if s[4]==1 { c.tag(s[3]>0 ? (c.zh ? "保持" : "HOLD") : "✓",817,389,mint) }
        else if abs(x-a)<=16 && abs(y-b)<=12 {
            let retry = stage==1 ? (c.zh ? "甲先移开" : "Move A off") : (c.zh ? "乙先移开" : "Move B off")
            c.tag(retry,817,389,rose)
        }
    }

    private static func rooms(_ c: GenreCanvas, _ s: [Int]) {
        let digits = [3,1,4]
        for i in 0..<3 {
            let x = 381 + Double(i)*99
            let found = s[8] & (1<<i) != 0
            c.box(x-33,83,66,54,found ? mint : rim,12)
            c.text(found ? String(digits[i]) : "?",x,110,23,ink)
        }
        let theme = [0x385675,0x604774,0x345F66][s[1]]
        c.box(113,157,734,242,panel,17)
        for i in 0...6 {
            let x = 149.0 + Double(i)*98
            c.box(x,349,75,29,theme,5)
            c.line(x+8,350,x+67,350,muted)
        }
        if s[8] & (1<<s[1]) == 0 {
            c.box(451,218,58,64,gold)
            c.text("?",480,250,32,ink)
        }
        c.box(154,232,65,108,theme)
        c.text(s[1]>0 ? "←" : (c.zh ? "家" : "HOME"),186,270,17,paper)
        c.box(739,232,64,108,theme)
        if s[1]==2 && s[4]==0 {
            c.text(String(s[3]),771,256,29,gold)
            for i in 0..<3 { c.dot(753+Double(i)*18,286,5,i<s[7] ? mint : rim) }
            c.text("× " + String(s[6]),772,202,15,rose)
        } else { c.text(s[4]==1 ? "✓" : "→",771,271,24,paper) }
        pawn(c,186+Double(s[2])*98,325,mint)
        c.tag(s[4]==1 ? (c.zh ? "返回起点" : "Return home") : "ROOM  0"+String(s[1]+1),480,432,gold)
    }

    private static func sortCount(_ c: GenreCanvas, _ s: [Int]) {
        let count = [3,1,4,2,1,2,4,3,2,4][min(9,s[2])]
        c.box(180,116,600,166,panel,26)
        for i in 0..<count {
            let x = 480 + Double(i*2-count+1)*57
            c.dot(x,204,39,0xFF865D)
            c.dot(x-13,190,8,0xFFE0AF)
            c.line(x,173,x+5,151,0xA06F5D,6)
            c.poly([(x+4,160),(x+21,141),(x+41,147),(x+28,163)],mint)
            if s[3]>0 { c.text(String(i+1),x,208,24,ink) }
        }
        for i in 0..<4 {
            let x = 225.0+Double(i)*170
            let picked = i==s[1]
            let right = s[3]>0 && s[4]==i+1
            let tone = right ? mint : picked ? (s[3]>0 ? rose : gold) : rim
            c.box(x-74,321,148,86,tone,13)
            c.text(String(i+1),x,366,34,ink)
        }
        c.text(String(format:"%02d / 10",min(10,s[2]+1)),480,90,18,muted)
    }

    private static func gaze(_ c: GenreCanvas, _ s: [Int]) {
        // A fixed horizon is intentional: turning only shifts the target.
        c.box(64,265,832,185,0x142B43,8)
        c.line(64,265,896,265,muted,2)
        for i in 1...6 {
            let y = 265+Double(i*i)*5
            c.line(64,y,896,y,rim,1)
        }
        for i in -7...7 {
            let x = 480 + Double(i)*55
            c.line(x,265,480+Double(i)*59,445,rim,1)
        }
        let n = min(4,s[5])
        let dx = [-180,210,-120,0,240][n]-s[1]
        let dy = [90,-90,-60,120,60][n]-s[2]
        let x = 480+Double(max(-365,min(365,dx))), y = 264+Double(max(-148,min(148,dy)))
        let color = palette[n]
        c.dot(x,y,28,color)
        c.dot(x-8,y-8,8,paper)
        c.text(String(n+1),x,y,18,ink)
        orbit(c,480,264,37,rim)
        orbit(c,480,264,37,gold,Double(s[3])/12,1,6)
        crosshair(c,480,264,paper)
        if s[3]==12 { c.tag(c.zh ? "空格确认" : "SPACE",480,339,gold) }
    }

    private static func anchors(_ c: GenreCanvas, _ s: [Int]) {
        let lost = s[4]==1
        orbit(c,480,265,310,lost ? rose : rim,1,0.46,4)
        for i in 0..<6 {
            let a = Double(i-s[1])*Double.pi/3
            let x = 480 + 264*sin(a), y = 265+111*cos(a)
            let bit = 1<<(i/2)
            let marked = s[2] & bit != 0
            let taken = s[3] & bit != 0
            let color = taken ? mint : palette[i/2+1]
            c.dot(x,y,23,s[1]==i ? gold : panel)
            c.text(String(i),x,y,19,s[1]==i ? ink : paper)
            if lost { continue }
            if i%2==0 {
                c.line(x,y-22,x,y-64,muted,3)
                c.poly([(x,y-64),(x+37,y-53),(x,y-42)],marked ? color : muted)
            } else if marked {
                if taken { c.text("✓",x,y-47,25,mint) }
                else if i==1 { star(c,x,y-48,21,color) }
                else if i==3 { c.dot(x,y-48,18,color) }
                else { c.box(x-16,y-64,32,32,color,3) }
            }
        }
        if lost { c.tag(c.zh ? "跟踪丢失 · 转回 0 按 ↓" : "Tracking lost · Return to 0 and press Down",480,263,rose) }
        else {
            let note = s[1]%2==0 ? (c.zh ? "标记锚点" : "Mark anchor") : (c.zh ? "采集标本" : "Collect shape")
            c.tag(note,480,260,gold)
        }
        c.poly([(480,406),(469,420),(491,420)],gold)
    }

    private static func territory(_ c: GenreCanvas, _ s: [Int]) {
        c.text("P1   "+String(s[5]),159,93,24,mint)
        let opponent = s[19]&1024 != 0 ? "P2" : "CPU"
        c.text(opponent+"   "+String(s[3]),802,93,24,rose)
        let who = s[2]==2 ? opponent : s[2]==0 ? "P1" : "✓"
        c.tag(who,480,96,s[2]==2 ? rose : mint)
        c.bar(330,130,300,6,1-Double(s[0]%20)/20,gold)
        for i in 0..<3 {
            let x = 207+Double(i)*273
            let owner = s[7+i], color = [rim,mint,rose][owner]
            c.dot(x,285,98,panel)
            orbit(c,x,285,94,color)
            if s[1]==i { orbit(c,x,285,106,gold,1,1,4) }
            c.poly([(x-73,305),(x-28,251),(x,263),(x+33,248),(x+74,308),(x,343)],color)
            c.line(x,289,x,215,ink,6)
            c.poly([(x,215),(x+55,227),(x,243)],owner==0 ? muted : color)
            c.text(["A","B","C"][i],x,311,25,ink)
            if s[4]==i { c.text(opponent+"  ↑",x,425,17,rose) }
        }
    }
}
