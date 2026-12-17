import Foundation

enum PlayFirst {
    private static let ink = 0x101a30, slate = 0x30445e, dim = 0xa8bed5
    private static let gold = 0xffcc70, mint = 0x71edd1, pink = 0xff7984, blue = 0x7dbafa

    private static func star(_ c: GenreCanvas, _ x: Double, _ y: Double, _ r: Double, _ color: Int) {
        var pts: [(Double,Double)] = []
        for j in 0..<10 {
            let a = Double(j)*Double.pi/5
            let n = r*(j%2 == 0 ? 1 : 0.44)
            pts.append((x+sin(a)*n,y-cos(a)*n))
        }
        c.poly(pts,color)
    }

    private static func pawn(_ c: GenreCanvas, _ x: Double, _ y: Double, _ color: Int) {
        c.dot(x,y,17,ink)
        c.dot(x,y-5,14,color)
        c.box(x-9,y-9,18,8,ink,4)
        c.dot(x+4,y-5,2,0xffffff)
    }

    private static func cards(_ c: GenreCanvas, _ s: [Int]) {
        let hues = [gold,0xc2afff,mint]
        let names = c.zh ? ["日轮","月弧","潮汐"] : ["Sun","Moon","Tide"]
        c.tag(c.zh ? "第 \(s[2]) / 6 轮" : "Hand \(s[2]) / 6",175,92,dim)
        for j in 0..<3 {
            let x = 450+Double(j)*30
            c.poly([(x-10,92),(x,79),(x+10,92),(x,105)],j<s[6] ? mint : slate)
        }
        if (1...3).contains(s[4]) {
            let next = s[4]%3
            c.tag((c.zh ? "连携  " : "Combo  ") + names[next] + "  +2",770,92,hues[next])
        } else {
            c.tag(c.zh ? "日 → 月 → 潮 → 日" : "Sun → Moon → Tide",770,92,gold)
        }
        var playable = false
        for i in 0..<3 {
            let kind = min(2,max(0,s[10+i])), cost = s[13+i]
            let spent = (s[3] & (1<<i)) != 0, chosen = s[1] == i
            let available = !spent && cost <= s[6]
            playable = playable || available
            let color = available ? hues[kind] : 0x667995
            let x = 237+Double(i)*243
            let rise = s[7]>0 && s[9]==i ? Double(max(0,9-(s[0]-s[8]))) : 0
            let y = 155.0 - (chosen ? 15.0 : 0) - rise
            c.box(x-102,y+8,204,234,0x090f1b,18)
            c.box(x-102,y,204,234,chosen ? color : slate,18)
            c.box(x-99,y+3,198,228,spent ? 0x172030 : 0x1d2c43,16)
            c.dot(x-72,y+31,17,color)
            c.text("\(cost)",x-72,y+31,18,ink)
            c.text("+\(cost)",x+69,y+31,18,color)
            let cy = y+101
            c.dot(x,cy,56,ink)
            if kind == 0 {
                for j in 0..<12 {
                    let a = Double(j)*Double.pi/6+Double(s[0])*0.012
                    c.line(x+cos(a)*34,cy+sin(a)*34,x+cos(a)*44,cy+sin(a)*44,color,4)
                }
                c.dot(x,cy,26,color)
            } else if kind == 1 {
                c.dot(x-3,cy,34,color)
                c.dot(x+10,cy-10,31,ink)
                star(c,x+22,cy+3,9,color)
            } else {
                for band in 0..<3 {
                    var last = cy
                    for j in -38...38 {
                        let yy = cy+Double(band-1)*15+sin(Double(j)*0.096+Double(s[0])/10)*7
                        if j > -38 { c.line(x+Double(j-1),last,x+Double(j),yy,color,5) }
                        last = yy
                    }
                }
            }
            c.text(names[kind],x,y+179,22,color)
            let value = cost + (s[4] != 0 && s[4]%3 == kind ? 2 : 0)
            let footer = spent ? (c.zh ? "已打出" : "Played") : (available ? (c.zh ? "得 \(value) 分" : "\(value) points") : (c.zh ? "能量不足" : "Low energy"))
            c.text(footer,x,y+208,15,available ? 0xe2ecfa : dim)
            if rise>0 { c.text("+\(s[7])",x,y-16,21,mint) }
        }
        let action = playable ? (c.zh ? "空格出牌" : "Space to play") : (c.zh ? "↓  抽下一手" : "↓  Draw a new hand")
        c.tag(action,480,431,playable ? dim : mint)
    }

    static func draw(_ c: GenreCanvas, _ g: Int, _ s: [Int]) {
        let z = c.zh, t = Double(s[0]), x = Double(s[1]), y = Double(s[2])
        let a = c.accent
        func label(_ zh: String, _ en: String) -> String { z ? zh : en }
        func meter(_ title: String, _ value: Int, _ max: Int, _ px: Double, _ py: Double, _ rgb: Int) {
            c.text("\(title)   \(value) / \(max)",px,py,17,rgb)
            c.bar(px-100,py+20,200,8,Double(value)/Double(max),rgb)
        }
        switch g {
        case 0:
            let guardOn = s[19]&8 != 0
            let canHit = s[3]==1
            c.dot(476,242,139,0x35405b)
            c.dot(476,242,111,0x202b43)
            c.box(44,384,872,24,slate)
            for i in 0..<2 {
                let player = i==0, col = player ? mint : pink
                let px = player ? 142+x : 604.0
                let dir = player ? 1.0 : -1.0
                let attack = player ? s[3]==2 : (21...31).contains(s[2])
                let reach = attack ? 165.0 : 54.0
                c.line(px,320,px-33*dir,380,col,18)
                c.line(px,320,px+45*dir,380,col,18)
                c.line(px,318,px+10*dir,250,col,32)
                c.dot(px+16*dir,213,30,col)
                c.line(px+10*dir,256,px+dir*reach,242,col,14)
                c.dot(px+dir*reach,242,18,0xffffff)
                if guardOn && player { c.line(px+76,207,px+76,306,blue,10) }
            }
            meter(label("体力","HP"),s[6],3,170,101,mint)
            meter(label("反击","Hits"),s[4],3,790,101,pink)
            let cue = x<160 ? label("→ 靠近","→ Approach") : canHit ? label("空格 反击","Counter!") : label("↓ 格挡","↓ Guard")
            c.tag(cue,480,159,canHit ? mint : pink)
            c.bar(311,426,338,9,min(1,y/30),canHit ? mint : pink)
        case 1:
            for j in 0..<12 {
                let yy = 92+Double(j)*30
                for i in 0..<8 {
                    let px = 58+Double(i)*112+sin(t/22+Double(j))*14
                    c.line(px,yy,px+41,yy,0x2a445a,2)
                }
            }
            let islands = [(-30,-10),(0,-15),(30,-10),(24,12),(-24,12)]
            for (i,loc) in islands.enumerated() {
                let px = 480+Double(loc.0)*10, py = 268+Double(loc.1)*10
                let on = s[3] & (1<<i) != 0
                c.dot(px,py,42,0x305b64)
                c.dot(px-8,py+5,31,0x44977e)
                c.box(px-6,py-17,12,30,0xf6efe0)
                c.dot(px,py-19,9,on ? gold : slate)
                if on { star(c,px,py-20,18,gold) }
            }
            c.poly([(447,286),(480,240),(513,286)],gold)
            c.tag(label("营地","Camp"),480,315,s[5]>=3 ? gold : dim)
            pawn(c,480+x*10,268+y*10,mint)
        case 2:
            c.tag(label("第 \(min(5,s[3]+1)) 天","Day \(min(5,s[3]+1))"),480,86,a)
            for i in 0..<10 {
                let px = 180.0+60*Double(i)
                c.box(px,127,60,68,i%2==0 ? pink : 0xf7d9af,0)
                c.dot(px+30,195,30,i%2==0 ? pink : 0xf7d9af)
            }
            c.box(192,228,576,154,ink)
            for i in 0..<min(10,s[2]) {
                c.dot(235+Double(i)*30,330,15,gold)
            }
            c.text(label("库存 \(s[2])","Stock \(s[2])"),302,270)
            c.text("←  $\(s[1])  →",600,286,34,a)
            c.text(label("预计 \(s[4]) 单","Demand \(s[4])"),600,338,17,dim)
            c.tag(label("现金","Cash")+"  $\(s[6])",274,420,mint)
            c.tag(label("上次交付","Last sales")+"  \(s[7])",668,420,dim)
        case 3: cards(c,s)
        case 4:
            c.tag(label("回合","Round")+"  \(min(s[4]+1,6)) / 6     AP  \(2-s[3]%2)",480,93,gold)
            for i in 0..<4 {
                let px = i%2==0 ? 310.0 : 650.0, py = i<2 ? 193.0 : 354.0
                let col = s[i+7]>0 ? mint : pink
                c.line(480,py,px,py,slate,9)
                if i == s[1]+s[2]*2 { c.dot(px,py,69,0x557696) }
                c.dot(px,py,61,ink)
                c.poly([(px-25,py-7),(px,py-33),(px+25,py-7)],col)
                c.text("\(s[i+7])",px,py+18,26,col)
                if i == s[4]%4 { c.text("−1",px+94,py,21,pink) }
            }
        case 5:
            meter("XP",s[2],3,191,98,mint)
            meter(label("体力","HP"),s[6],3,769,98,pink)
            c.dot(480,226,95,slate)
            c.box(401,220,158,119,slate,0)
            c.dot(480,228,64,ink)
            c.box(416,228,128,111,ink,0)
            star(c,480,235,40,s[3]==8 ? pink : mint)
            pawn(c,480,331,a)
            let choices = s[5] == 1 || (s[5]==2 && s[3]>0)
            if choices {
                c.tag(label("采药  +1 XP","Herbs  +1 XP"),280,401,s[1]==0 ? gold : dim)
                c.tag(label("狩猎  +2 XP","Hunt  +2 XP"),680,401,s[1]==1 ? gold : dim)
            } else {
                c.tag((s[5]==3 ? label("施法  ","Cast  ") : label("选择  ","Learn  ")) + (s[3]==0 ? label("↑ 风     ↓ 火","↑ Wind   ↓ Fire") : (s[3]==4 ? "↑" : "↓")),480,401,a)
            }
        case 6:
            c.line(84,279,876,279,slate,9)
            for j in 0..<5 { star(c,360+Double(j)*60,141,19,j<s[3] ? gold : slate) }
            star(c,84+18*Double(s[4]),279,30,gold)
            c.dot(84+18*x,279,17,mint)
            c.text(s[2]>0 ? "→" : "←",84+18*x,331,32,mint)
            c.tag(label("空格转向","Space to reverse"),480,405,dim)
        case 7:
            c.line(120,260,840,260,slate,9)
            for j in 0..<7 {
                let px = 120+Double(j)*120
                let lit = s[2] & (1<<j) != 0
                c.dot(px,260,46,j==s[1] ? 0xffffff : slate)
                c.dot(px,260,41,lit ? mint : ink)
                if lit { star(c,px,260,18,ink) }
                if j==s[1] { c.text("▲",px,335,23,mint) }
            }
            meter(label("步数","Moves"),s[3],8,480,114,a)
            c.tag(label("↓ 撤销    ↑ 复原","↓ Undo     ↑ Reset"),480,412,dim)
        case 8:
            for i in 0...10 {
                let px = 80+Double(i)*80
                if i != 2 { c.box(px-34,300,68,62,slate) }
                if i==3 || i==9 { if s[1]<i { star(c,px,253,21,gold) } }
                if i==8 { c.poly([(px-30,300),(px,209),(px+30,300)],pink) }
                if i==6 && s[2]==0 { c.box(px-17,175,34,123,pink) }
            }
            for (i,name) in [(1,"↑"),(5,"SPACE"),(7,"↓")] {
                c.text(name,80+Double(i)*80,386,18,s[1]==i ? gold : dim)
            }
            c.box(835,176,50,124,mint)
            pawn(c,80+x*80,280,a)
        case 9:
            for i in 0...5 {
                let px = 80+Double(i)*160+(i==3 ? 4*Double(s[7]) : 0)
                let py = 410-Double(i)*21
                c.box(px-56,py,112,25,i==3 ? gold : mint)
                c.box(px-45,py+25,90,14,slate)
            }
            c.line(880,302,880,212,dim)
            c.poly([(882,213),(927,229),(882,245)],pink)
            pawn(c,80+x*4,392-y*2.625,a)
        default: drawMore(c,g,s)
        }
    }

    static func drawMore(_ c: GenreCanvas, _ g: Int, _ s: [Int]) {
        let a = c.accent, x = Double(s[1]), t = Double(s[0])
        func label(_ zh: String, _ en: String) -> String { c.zh ? zh : en }
        switch g {
        case 10:
            c.bar(210,101,540,12,x/Double(5+s[5]*3),pink)
            c.dot(580,245,s[0]%40>=28 ? 112 : 93,s[0]%40>=28 ? pink : slate)
            c.dot(580,245,80,ink)
            star(c,580,245,59,pink)
            pawn(c,s[19]&8 != 0 ? 216 : 361,245,mint)
            if s[2]>s[4]-5 { c.line(372,278,607,170,gold,9) }
            c.tag("HP  \(s[6])     ATK  \(s[3])",301,369,mint)
            c.bar(490,366,182,9,1-Double(s[2])/Double(max(1,s[4])),blue)
            c.tag(s[1]<=0 ? label("← 攻击 +2    → 冷却 −4","← Power +2    → Cooldown −4") : label("空格攻击    ↓ 闪避","Space strikes    ↓ Dodge"),480,426,gold)
        case 11:
            let online = s[19]&1024 != 0
            var jobs = c.zh ? ["你","矿工","工程师","领航员"] : ["You","Miner","Builder","Pilot"]
            if online { jobs[0] = "P1"; jobs[1] = "P2" }
            for i in 0..<4 {
                let px = 168+Double(i)*208
                let col = [mint,blue,gold,pink][i]
                pawn(c,px,155+sin(t/7+Double(i))*6,col)
                c.text(jobs[i],px,209,17,col)
                let human = i==0 || (online && i==1)
                let deposits = s[2+2*i]
                for j in 0..<3 {
                    let done = human ? (deposits&(1<<j)) != 0 : s[6+i]>j
                    let at = px+Double(j-1)*47
                    c.box(at-20,258,40,47,human && j==s[1+2*i] ? 0xffffff : slate)
                    c.box(at-16,262,32,39,done ? col : ink)
                    if done { c.text("✓",at,282,18,ink) }
                }
                c.bar(px-69,350,138,8,human ? Double(deposits.nonzeroBitCount)/3 : min(1,t/Double(3*(13+i*9))),col)
            }
            c.tag(online ? label("双人协作 · 两名电脑队友","Two players · Two bots") : label("本地协作演练","Local co-op simulation"),480,419,dim)
        case 12:
            c.box(51,151,82,230,0x358270)
            c.box(827,151,82,230,0x358270)
            for i in 0..<21 {
                let u = i%7, v = i/7
                let px = 186+Double(u)*98, py = 180+Double(v)*86
                let cursor = s[1]==u && s[2]==v
                c.box(px-46,py-39,92,78,cursor ? mint : slate)
                c.box(px-43,py-36,86,72,ink)
                if s[7+v] & (1<<u) != 0 {
                    let flat = s[10+v] & (1<<u) == 0
                    c.box(px-(flat ? 48 : 14),py-(flat ? 14 : 38),flat ? 96 : 28,flat ? 28 : 76,gold,3)
                }
            }
            c.text("→",92,266,33)
            c.text("→",868,266,33)
            c.tag(label("组件","Pieces")+"   \(s[3]) / 10",480,425,a)
        case 13:
            let phase = t.truncatingRemainder(dividingBy:200)/200
            let day = phase < 0.5
            c.dot(172+phase*616,242-100*sin(phase*Double.pi),42,day ? gold : dim)
            for i in 0..<5 {
                let px = 140+Double(i)*170
                c.poly([(px-99,342),(px,190+Double(i%2)*53),(px+99,342)],day ? 0x336172 : slate)
            }
            if s[3]>0 {
                c.poly([(400,342),(480,229),(560,342)],gold)
                c.poly([(450,342),(480,271),(510,342)],ink)
            }
            pawn(c,363,327,mint)
            c.bar(300,92,360,11,Double(s[6])/12,mint)
            c.tag(label("食物","Food")+"  \(s[1])",260,403,gold)
            c.tag(label("木材","Wood")+"  \(s[2]) / 3",480,403,a)
            c.tag(label("体力","HP")+"  \(s[6])",700,403,mint)
            c.bar(400,444,160,5,1-Double(s[4])/12,dim)
        case 14:
            for j in 0..<5 {
                let px = 200+Double(j)*140
                c.box(px-48,140,96,127,j==s[5] ? gold : slate,15)
                c.box(px-37,152,74,108,ink)
                if j<s[5] { c.text("✓",px,206,25,mint) }
                else { c.text(j==s[5] ? "\(s[8])" : "?",px,206,27,j==s[5] ? pink : dim) }
            }
            c.tag("HP  \(s[6])      ATK  \(s[2])      DEF  \(s[3])",480,319,mint)
            if s[4]==1 {
                for (i,option) in ["ATK +1","HP +4","DEF +2"].enumerated() {
                    c.tag(option,320+160*Double(i),404,i==s[1] ? gold : dim)
                }
            } else {
                let harm = max(1,s[8]-s[2]-s[3])
                c.tag(label("空格进门   −","Enter room   −") + "\(harm) HP",480,404,pink)
            }
        case 15:
            c.box(87,128,786,294,ink)
            for i in 0..<2 {
                let px = i==0 ? 340.0 : 620.0, py = 275+Double(s[i+3])*9
                c.line(px,160,px,390,slate,2)
                c.box(px-52,py-55,104,110,0x643440)
                c.dot(px,py,11,pink)
            }
            c.bar(293,90,374,11,Double(s[7])/100,pink)
            if s[5]==0 { star(c,834,275,24,gold) }
            c.text("←",103,275,18,mint)
            pawn(c,120+x*10,275+Double(s[2])*9,s[5]==0 ? mint : gold)
        case 16:
            c.tag(label("回合","Turn")+"  \(s[4]) / 10",306,106,dim)
            c.tag(label("补给","Supply")+"  \(s[6])",671,106,gold)
            for j in 0..<7 {
                let px = 126+Double(j)*118, py = 245+Double(j%2)*48
                let col = (s[2]&(1<<j)) != 0 ? 0x287e74 : slate
                c.poly([(px,py-72),(px+55,py-40),(px+55,py+40),(px,py+72),(px-55,py+40),(px-55,py-40)],col)
                if (s[3]&(1<<j)) != 0 { star(c,px,py,26,gold) }
                else { c.text((s[2]&(1<<j)) != 0 ? "↑" : "−\(2+j%2)",px,py) }
                if s[1]==j { c.text("▲",px,py+98,25,gold) }
            }
        case 17:
            for i in 0..<2 {
                let px = 100+Double(i)*410
                let col = i==0 ? mint : gold
                c.box(px,116,350,244,s[1]==i ? col : slate)
                c.box(px+3,119,344,238,ink)
                c.text(label("产线","Mine")+"  \(i+1)",px+175,157,21,col)
                c.text("\(s[9+i]) / 12",px+175,215,30)
                c.text(label("工人","Workers")+"  \(s[7+i])",px+175,277,17,dim)
                c.bar(px+68,318,214,8,1-Double(s[11+i])/40,col)
            }
            c.tag(label("每座站点需要两种矿石各 12 块","Each station costs 12 of each ore"),480,411,dim)
        case 18:
            for j in 0..<21 {
                let u = j%7, v = j/7
                let px = 160+Double(u)*106, py = 169+Double(v)*95
                let snow = u==2+v
                c.box(px-50,py-45,100,90,snow ? 0x92b6d3 : (u==6 ? 0x236b66 : slate))
                if snow { c.text("2",px,py,17,ink) }
            }
            for i in 0..<3 {
                let px = 160+Double(s[7+i])*106, py = 169+Double(s[10+i])*95
                if s[1]==i { c.dot(px,py,27,0xffffff) }
                pawn(c,px,py,[gold,mint,pink][i])
            }
            c.tag(label("回合","Round")+"   \(s[3]) / 5        AP  \(s[2])       "+label("空格交棒","Space passes"),480,440,mint)
        default:
            c.line(80,253,880,253,slate,22)
            for i in 0..<5 {
                let px = 160+Double(i)*160, py = i%2==0 ? 170.0 : 330.0
                let level = s[7+i]
                let col = level==0 ? slate : (level<0 ? blue : mint)
                c.dot(px,py,44,i==s[1] ? gold : ink)
                c.dot(px,py,39,col)
                c.text(level<0 ? "❄" : (level==0 ? "+" : "\(level)"),px,py,25)
                if s[3]>0 && level>0 && s[3]/16==i { c.line(px,py,80+Double(s[3])*10,253,mint) }
            }
            if s[3]>0 {
                let px = 80+Double(s[3])*10
                pawn(c,px,253,pink)
                c.tag("\(s[4])",px,210,pink)
            }
            c.tag("♥  \(s[6])       "+label("升级点","Credits")+"   \(s[2])",480,86,gold)
            if s[3]==0 { c.tag(label("空格开始进攻","Space starts wave"),480,424,a) }
        }
    }
}
