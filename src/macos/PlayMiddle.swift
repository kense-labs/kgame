// Presentation only. Game input and authoritative state stay in the K guest.
import Foundation

enum PlayMiddle {
    private static let ink = 0x10182c, panel = 0x1b2940, rim = 0x324562, smoke = 0xadbfd4
    private static let mint = 0x59ebbe, sky = 0x71c9ff, gold = 0xffcf72, lava = 0xff7c84
    private static let violet = 0xb79bff

    static func draw(_ c: GenreCanvas, _ g: Int, _ s: [Int]) {
        guard s.count >= 20 else { return }
        switch g {
        case 20: deck(c, s)
        case 21: squad(c, s)
        case 22: harbor(c, s)
        case 23: conveyor(c, s)
        case 24: city(c, s)
        case 25: farm(c, s)
        case 26: week(c, s)
        case 27: pet(c, s)
        case 28: foundry(c, s)
        case 29: bounce(c, s)
        case 30: drive(c, s)
        case 31: flight(c, s)
        case 32: rhythm(c, s)
        case 33: party(c, s)
        case 34: jewels(c, s)
        case 35: merge(c, s)
        case 36: boxes(c, s)
        case 37: maze(c, s)
        case 38: spell(c, s)
        case 39: run(c, s)
        default: break
        }
    }

    private static func gem(_ c: GenreCanvas, _ x: Double, _ y: Double, _ r: Double, _ color: Int) {
        c.poly([(x-r,y),(x,y-r),(x+r,y),(x,y+r)], color)
        c.poly([(x-r*0.7,y),(x,y-r*0.72),(x,y),(x-r*0.2,y+r*0.2)], 0xfaf5e9)
        c.poly([(x,y+r*0.74),(x+r*0.75,y),(x+r*0.3,y),(x,y+r*0.37)], panel)
    }

    private static func card(_ c: GenreCanvas, _ x: Double, _ y: Double, _ w: Double, _ h: Double,
                             _ color: Int, _ active: Bool) {
        c.box(x-w/2, y-h/2+6, w, h, ink, 13)
        c.box(x-w/2, y-h/2, w, h, active ? color : rim, 13)
        c.box(x-w/2+3, y-h/2+3, w-6, h-6, active ? 0x233650 : panel, 10)
    }

    private static func deck(_ c: GenreCanvas, _ s: [Int]) {
        let colors = [gold, lava, mint]
        let names = c.zh ? ["金","火","砂"] : ["Gold","Fire","Sand"]
        let draft = s[2] < 3
        let message = draft ? (c.zh ? "构筑牌组" : "Draft") + "  \(s[2])/3" :
            s[10] != 0 ? (c.zh ? "连击中断 · 重选起始牌" : "Chain broken · Pick a new start") :
            s[3] == 0 ? (c.zh ? "打出第一张牌" : "Play the first card") :
            (c.zh ? "需要 " : "Next  ") + names[s[3]%3]
        c.tag(message, 480, 99, s[10] == 1 ? lava : c.accent)
        for i in 0..<3 {
            let x = 252 + 228*Double(i)
            let active = i == s[1], value = s[7+i]
            let index = draft ? (i+s[2])%3 : max(abs(value)-1,0)
            let spent = !draft && value < 0
            let color = spent ? smoke : colors[index]
            let y: Double = active ? 249 : 260
            card(c,x,y,190,218,color,active)
            c.text("0\(i+1)",x-62,y-79,15,smoke)
            c.dot(x,y-20,53,ink)
            gem(c,x,y-20,40,color)
            c.text(names[index],x,y+51,24,color)
            c.text(spent ? "✓" : "→  " + names[(index+1)%3],x,y+83,16,smoke)
            if draft && value != 0 {
                gem(c,x-30,425,13,colors[value-1])
                c.text(names[value-1],x+16,425,17,colors[value-1])
            } else if draft { c.line(x-48,425,x+48,425,rim,3) }
        }
        if !draft { c.text(names.joined(separator: "   →   ")+"   →   "+names[0],480,425,19,smoke) }
    }

    private static func squad(_ c: GenreCanvas, _ s: [Int]) {
        let fighting = s[4] != 0
        let target = s[11+min(s[5],2)]
        var power = 0
        for i in 0..<3 {
            let role = s[7+i]
            let x = 510-172*Double(i)
            let guardUnit = role == 1
            let color = guardUnit ? sky : violet
            let linked = i>0 && role == s[6+i] && role>0
            let attack = role == 0 ? 0 : guardUnit ? (i==0 ? 5 : 2) : 3
            power += attack + (linked ? 2 : 0)
            card(c,x,257,146,194,color,i==s[1] && !fighting)
            if !fighting && i==s[1] {
                let cost = [2,3,0][role]
                let label = cost > 0 ? "↑  \(cost)" : (c.zh ? "已转职" : "Max")
                c.text(label,x,381,16,cost>s[3] ? lava : gold)
            }
            if linked {
                c.dot(x+86,262,18,mint)
                c.text("+2",x+86,262,16,ink)
            }
            if role == 0 {
                c.text("+",x,239,48,smoke)
                c.text(c.zh ? "↑ 招募  2" : "↑ Recruit  2",x,309,17,gold)
                continue
            }
            let bob = fighting ? sin(Double(s[4])/2)*8 : 0
            let body = x+bob
            c.dot(body,224,29,color)
            c.box(body-24,219,48,14,ink,7)
            c.dot(body+8,226,4,mint)
            c.poly([(body-31,251),(body+31,251),(body+23,278),(body,289),(body-23,278)],color)
            if guardUnit {
                c.line(body,257,body,277,ink,5)
                c.line(body-8,266,body+8,266,ink,5)
            } else { gem(c,body,268,11,ink) }
            let roleName = guardUnit ? (c.zh ? "盾兵" : "Guard") : (c.zh ? "游侠" : "Ranger")
            c.text("\(roleName)  \(attack)",x,319,18,color)
        }
        c.tag((c.zh ? "金币 " : "Coins ")+"\(s[3])",166,102,gold)
        c.tag((c.zh ? "战力 " : "Power ")+"\(power)",480,102,mint)
        c.tag((c.zh ? "耐久 " : "Lives ")+"\(s[6])",783,102,lava)
        c.dot(780,239,78,0x46243e)
        for i in -1...1 { gem(c,780+42*Double(i),239, i==0 ? 39 : 18,lava) }
        c.text((c.zh ? "敌方 " : "Rival ")+"\(target)",780,339,22,lava)
        if fighting {
            let t = Double((38-s[4])%12)/12
            c.line(593,250,593+132*t,244,lava,5)
            gem(c,593+132*t,244,11,mint)
            c.bar(276,411,408,8,Double(38-s[4])/38,mint)
        } else {
            c.text(c.zh ? "最右为前排    ↑ 招募盾兵 2 / 转职游侠 3" : "Front at right    ↑ Guard 2 / Promote to Ranger 3",480,414,18,smoke)
        }
    }

    private static func harbor(_ c: GenreCanvas, _ s: [Int]) {
        let player = s[19]&1024 != 0 ? "P" + String(s[2]+1) : (s[2] == 0 ? "A" : "B")
        let turn = (c.zh ? "轮到 " : "Turn  ")+player
        c.tag(s[5]==3 ? player+(c.zh ? " 获胜" : " wins") : turn,480,93,s[2]==0 ? sky : gold)
        for side in 0..<2 {
            let color = side == 0 ? sky : gold
            let x = side == 0 ? 153.0 : 810.0
            let sideName = s[19]&1024 != 0 ? "P" + String(side+1) : (side == 0 ? "A" : "B")
            c.text(sideName+"  "+(c.zh ? "浮标 " : "Buoys ")+"\(s[13+side])",x,93,18,color)
        }
        for i in 0..<3 {
            let y = 178+104*Double(i)
            c.box(72,y-47,816,94,i==s[1] ? 0x1b3652 : panel,12)
            if i == s[1] { c.line(75,y-34,75,y+34,mint,5) }
            for side in 0..<2 {
                let cy = y + (side == 0 ? -21 : 21)
                let k = 7+3*side+i
                let x = 150+110*Double(s[k])
                let color = side == 0 ? sky : gold
                c.line(147,cy,810,cy,rim,2)
                for j in 0...6 { c.dot(150+110*Double(j),cy,4,smoke) }
                let sideName = s[19]&1024 != 0 ? "P" + String(side+1) : (side == 0 ? "A" : "B")
                c.text(sideName,110,cy,15,color)
                c.poly([(x-21,cy-2),(x+21,cy-2),(x+12,cy+9),(x-12,cy+9)],color)
                c.poly([(x-4,cy-20),(x-4,cy-4),(x+13,cy-4)],color)
                if s[3+side] & (1<<i) != 0 { c.dot(x+54,cy,9,lava) }
                if s[k]==6 { c.text("✓",851,cy,24,mint) }
            }
        }
    }

    private static func conveyor(_ c: GenreCanvas, _ s: [Int]) {
        let names = c.zh ? ["采矿","提炼","配送"] : ["Mine","Refine","Ship"]
        let colors = [gold,sky,mint]
        for i in 0..<3 {
            let x = 162+318*Double(i)
            let active = i==0 ? (s[1]==1 && s[7]==0) : (i==1 ? s[7]==0 : s[2]==1)
            let col = active ? colors[i] : smoke
            card(c,x,227,166,198,col,active)
            c.text(names[i],x,164,21,col)
            if i==0 {
                for j in 0..<3 { gem(c,x+31*Double(j-1),j==1 ? 211 : 239,25,col) }
            } else if i==1 {
                for j in 0..<8 {
                    let a = Double(j)*Double.pi/4 + (active ? Double(s[0])/12 : 0)
                    c.line(x+28*cos(a),225+28*sin(a),x+42*cos(a),225+42*sin(a),col,10)
                }
                c.dot(x,225,30,col)
                c.dot(x,225,18,panel)
            } else {
                c.box(x-40,207,56,38,col,5)
                c.box(x+18,221,23,24,col,3)
                for j in [-24,25] { c.dot(x+Double(j),248,9,smoke) }
            }
            let status = i == 1 ? "× 1.6 s" : (i==0 ? "←  " : "→  ") + (active ? "ON" : "OFF")
            c.text(status,x,292,18,col)
            if i<2 {
                let load = s[i+3]
                c.line(x+95,227,x+222,227,rim,9)
                let open = i == 0 ? s[7]==0 : s[2]==1
                if open && load>0 {
                    let clock = i == 0 ? 32 : 44
                    let p = x+95+127*Double(s[0]%clock)/Double(clock)
                    c.line(p-4,227,p+4,227,smoke,5)
                }
                for j in 0..<4 {
                    let u = x+115+29*Double(j)
                    if j<load { gem(c,u,227,13,colors[i]) }
                    else { c.dot(u,227,5,ink) }
                }
                c.text("\(load) / 4",x+159,188,16,load==4 ? lava : smoke)
            }
            let cycle = [20,32,44][i]
            c.bar(x-71,346,142,6,active ? Double(s[0]%cycle)/Double(cycle) : 0,col)
        }
        if s[7] != 0 { c.tag(c.zh ? "矿石堵塞 · 按空格清空" : "Ore jam · Space to flush",480,416,lava) }
        else { c.text(c.zh ? "矿机每秒出货 · 货车每 2.2 秒发车" : "Mine every second · Truck every 2.2 seconds",480,412,18,smoke) }
    }

    private static func city(_ c: GenreCanvas, _ s: [Int]) {
        let names = c.zh ? ["空地","道路","住宅","诊所"] : ["Vacant","Road","Home","Clinic"]
        let cols = [smoke,gold,sky,mint]
        let tiles = (0..<24).map { (s[7+$0/6] >> (2*($0%6))) & 3 }
        for i in 0..<24 {
            let x = 129+89*Double(i%6), y = 130+87*Double(i/6)
            let kind = tiles[i], color = cols[kind]
            c.box(x-43,y-42,86,84,i==s[1] ? 0xffffff : rim,11)
            c.box(x-40,y-39,80,78,kind==1 ? 0x394557 : panel,8)
            if kind == 1 {
                for d in [-1,1,-6,6] {
                    if !tiles.indices.contains(i+d) || tiles[i+d]==0 { continue }
                    if abs(d)==1 && (i+d)/6 != i/6 { continue }
                    let u = Double(d%6), v = Double(d/6)
                    let length: Double = tiles[i+d]==1 ? 40 : 26
                    c.line(x,y,x+length*u,y+length*v,ink,18)
                    c.line(x+u*12,y+v*12,x+length*u,y+length*v,gold,3)
                }
                c.dot(x,y,9,ink)
                c.dot(x,y,3,gold)
            } else if kind == 0 {
                c.dot(x,y+4,10,0x365e58)
                c.dot(x+8,y-7,8,0x4b8370)
            } else {
                c.box(x-19,y-7,38,31,color,4)
                if kind == 2 {
                    c.poly([(x-28,y-5),(x,y-28),(x+28,y-5)],sky)
                    c.box(x-7,y+4,14,20,ink,1)
                } else {
                    c.box(x-19,y-20,38,26,color,4)
                    c.line(x-10,y+2,x+10,y+2,ink,6)
                    c.line(x,y-8,x,y+12,ink,6)
                }
            }
        }
        c.text(c.zh ? "用地规划" : "Lot types",759,129,22)
        for j in 0..<4 {
            let y = 193+43*Double(j)
            c.dot(699,y,7,cols[j])
            c.text(names[j],759,y,17,cols[j])
            if j==tiles[s[1]] { c.text("‹",836,y,28) }
        }
        c.tag((c.zh ? "接通 " : "Served ")+"\(s[5]) / \(s[3])",759,385,mint)
    }

    private static func crop(_ c: GenreCanvas, _ x: Double, _ y: Double, _ type: Int, _ size: Double) {
        let color = type==1 ? gold : 0xff9b66
        c.line(x,y,x,y-size*1.35,mint,5)
        c.poly([(x,y-size*0.9),(x-size,y-size*1.35),(x-size*0.66,y-size*0.66),(x,y-size*0.52)],mint)
        c.poly([(x,y-size*0.6),(x+size,y-size*1.12),(x+size*0.5,y-size*0.5),(x,y-size*0.3)],0x4dbd89)
        if type==1 { c.poly([(x-size*0.65,y-size*0.3),(x+size*0.65,y-size*0.3),(x,y+size)],color) }
        else {
            c.dot(x-size*0.38,y+size*0.28,size*0.62,0xec7341)
            c.dot(x+size*0.38,y+size*0.28,size*0.62,0xec7341)
            c.dot(x,y+size*0.28,size*0.67,color)
        }
    }

    private static func farm(_ c: GenreCanvas, _ s: [Int]) {
        let names = c.zh ? ["萝卜","南瓜"] : ["Carrot","Squash"]
        let day = c.zh ? "第 \(s[3]+1) 天" : "Day \(s[3]+1)"
        c.tag(day,161,99,sky)
        c.tag("↑  "+names[s[2]]+"   \(s[2]+1) "+(c.zh ? "天" : "days"),480,99,mint)
        c.text("\(names[0])  \(s[15])     \(names[1])  \(s[16])",782,99,17,gold)
        for i in 0..<4 {
            let x = 173+205*Double(i)
            let kind = s[7+i], age = s[11+i]
            let wet = s[4] & (1<<i) != 0
            let ripe = kind != 0 && age>=kind
            card(c,x,248,179,202,mint,s[1]==i)
            c.box(x-66,184,132,91,wet ? 0x33506b : 0x624333,16)
            for j in 0..<3 { c.line(x-48,201+Double(j)*27,x+48,201+Double(j)*27,ink,3) }
            if kind==0 { c.text("+",x,230,32,smoke) }
            else {
                crop(c,x,227,kind,ripe ? 40 : Double(16+age*9))
                for j in 0..<kind {
                    c.dot(x+Double(2*j-kind+1)*9,286,4,j<age ? gold : rim)
                }
                if wet {
                    let u = x+48, y = 202+sin(Double(s[0])/7)*3
                    c.poly([(u-6,y),(u,y-11),(u+6,y)],sky)
                    c.dot(u,y,6,sky)
                }
            }
            let actions = c.zh ? ["播种","浇水","已浇水","收获"] : ["Plant","Water","Watered","Harvest"]
            let a = kind==0 ? 0 : ripe ? 3 : wet ? 2 : 1
            c.text(actions[a],x,311,19,[smoke,sky,mint,gold][a])
        }
        let order = c.zh ? ["萝卜 × 2","南瓜 × 2","各一份"] : ["Carrot × 2","Squash × 2","One of each"]
        for i in 0..<3 {
            let x = 231+249*Double(i)
            let text = (s[5]>i ? "✓  " : "\(i+1)   ")+order[i]
            c.text(text,x,414,19,s[5]==i ? gold : s[5]>i ? mint : smoke)
            if s[5]==i { c.line(x-69,439,x+69,439,gold,3) }
        }
    }

    private static func week(_ c: GenreCanvas, _ s: [Int]) {
        let names = c.zh ? ["咖啡店","午休","拜访葵","拜访杉"] : ["Cafe shift","Rest","Visit Aya","Visit Ray"]
        let colors = [gold,mint,violet,sky]
        for i in 0..<7 {
            let x = 122+119*Double(i)
            c.text((c.zh ? "第 \(i+1) 天" : "Day \(i+1)"),x,99,17,s[4]/3==i ? mint : smoke)
            for j in 0..<3 { c.dot(x-17+17*Double(j),132,5,3*i+j<s[4] ? mint : rim) }
        }
        for i in 0..<4 {
            let x = 177+202*Double(i), color = colors[i]
            card(c,x,269,175,193,color,i==s[1])
            if i==0 {
                c.dot(x+23,231,20,gold); c.dot(x+23,231,14,panel)
                c.box(x-28,208,51,53,gold,12)
                c.box(x-23,214,41,9,ink,4)
            } else if i==1 {
                c.dot(x,233,34,mint); c.dot(x+16,218,29,panel)
                gem(c,x+17,233,11,gold)
            } else {
                c.dot(x,225,32,color)
                c.box(x-29,213,58,44,0xffd5ae,19)
                c.dot(x-11,232,3,ink); c.dot(x+11,232,3,ink)
                c.line(x-5,245,x+5,245,ink,3)
                c.box(x-31,199,52,21,color,9)
                for j in 0..<4 { c.dot(x-30+20*Double(j),347,6,j<s[5+i] ? color : rim) }
            }
            c.text(names[i],x,284,18,color)
            c.text(["−2   /   +2","+5   /   0","−1   /   −1","−1   /   −1"][i],x,315,17,smoke)
        }
        let info = c.zh ? "精力  \(s[2]) / 8     ·     金币  \(s[3])" : "Energy  \(s[2]) / 8     ·     Coins  \(s[3])"
        c.tag(info,480,413,s[10]==0 ? mint : lava)
    }

    private static func pet(_ c: GenreCanvas, _ s: [Int]) {
        let t = Double(s[0])/8
        let y = 246 + 6*cos(t) - Double(s[3])
        let happy = s[2]>=5
        let fur = s[1]<4 ? gold : mint
        c.dot(480,253,124,0x19394a)
        c.poly([(393,y-19),(401,y-105),(456,y-61)],fur)
        c.poly([(567,y-19),(559,y-105),(504,y-61)],fur)
        c.box(388,y-72,184,166,fur,74)
        c.box(405,y-48,150,127,0xdffff0,60)
        for d in [-1.0,1.0] {
            let x = 480+34*d
            c.dot(x,y+1,s[0]%83<4 ? 3 : 9,ink)
            c.dot(x+12*d,y+22,8,0xffb1a7)
            c.line(480,y+30,480+12*d,y+(happy ? 21 : 37),ink,4)
        }
        if s[3]>0 { gem(c,565,y-62,Double(s[3])*2+4,s[4]==1 ? gold : violet) }
        c.tag((c.zh ? "第 \(min(3,s[5]+1)) 天" : "Day \(min(3,s[5]+1))"),480,98,sky)
        c.bar(324,414,312,9,Double(s[0]%160)/160,sky)
        for i in 0..<2 {
            let x = 183+594*Double(i)
            let col = s[1+i]<=4 ? lava : i==0 ? gold : violet
            let names = c.zh ? ["←  饱腹","心情  →"] : ["←  Food","Joy  →"]
            c.text(names[i],x,202,23,col)
            for j in 0..<12 {
                c.box(x-89+15*Double(j),248,12,36,s[i+1]>j ? col : rim,5)
            }
            c.text("\(s[1+i]) / 12",x,317,20,smoke)
        }
    }

    private static func foundry(_ c: GenreCanvas, _ s: [Int]) {
        let phase = Double(s[3])/20
        let x = 274.0, y = 255.0
        for n in 0..<3 {
            let r = 78+34*Double(n)
            for i in 0..<48 {
                let a = Double(i)*Double.pi/24
                c.dot(x+cos(a)*r,y+sin(a)*r,2,rim)
            }
        }
        for i in 0..<min(s[1],30) {
            let r = 78+34*Double(i%3)
            let a = Double(i)*2.4+phase*Double.pi*2
            let px = x+cos(a)*r, py = y+sin(a)*r
            c.box(px-12,py-10,24,20,mint,6)
            c.line(px-6,py,px+6,py,ink,4)
        }
        c.dot(x,y,60,0x69432d)
        c.dot(x,y,48+3*sin(phase*Double.pi*2),gold)
        c.text("×\(s[2])",x,y,22,ink)
        c.text(s[4]==0 ? (c.zh ? "运转中" : "Running") : (c.zh ? "已暂停" : "Paused"),x,439,18,mint)
        let names = c.zh ? ["空格  采集","↑   工蜂  \(s[1])","→   产能翻倍"] : ["SPACE   Collect","↑   Drones  \(s[1])","→   Double"]
        let values = ["+\(2*s[2])","−\(10+5*s[1])","−\(40*s[2])"]
        c.text("+ \(4*s[1]*s[2]) / s",672,105,29,mint)
        for i in 0..<3 {
            let y = 195+93*Double(i)
            let active = i==0 || s[5]>=(i==1 ? 10+5*s[1] : 40*s[2])
            card(c,674,y,330,72,mint,active)
            c.text(names[i],630,y,19,active ? mint : smoke)
            c.text(values[i],785,y,20,i==0 ? mint : gold)
        }
    }

    private static func bounce(_ c: GenreCanvas, _ s: [Int]) {
        c.tag((c.zh ? "横速 " : "Velocity ")+"\(s[1])  ← →",197,100,sky)
        c.tag((c.zh ? "重力 " : "Gravity ")+"\(s[2])  ↑ ↓",480,100,violet)
        c.tag((c.zh ? "剩余 " : "Attempts ")+"\(s[6])",761,100,gold)
        for i in 0...15 {
            let x = 91+Double(i)*50
            c.line(x,399,x,407,rim,2)
            if i%2==0 { c.text("\(i*50)",x,429,16,smoke) }
        }
        c.line(91,398,875,398,rim,4)
        for i in 0..<2 {
            let x = 91+Double(s[10+i])
            let color = s[5]>i ? mint : i==s[5] ? gold : smoke
            c.box(x-16,394,32,9,color,3)
            c.text(s[5]>i ? "✓" : "\(i+1)",x,361,19,color)
        }
        if s[9]==0 {
            for i in 1...5 {
                let h = 24*i-s[2]*i*(i-1)/2
                c.dot(91+Double(i*s[1]),386-Double(h)*0.73,3,sky)
            }
        } else {
            // Recover the trail from this arc's velocity without replay state.
            for i in 1...9 {
                let h = s[4]-s[7]*i-s[2]*i*(i+1)/2
                let x = s[3]-s[1]*i
                if x<0 || h<0 || s[4]==0 { break }
                c.dot(91+Double(x),386-Double(h)*0.73,6-Double(i)/2,i<5 ? sky : rim)
            }
        }
        let x = 91+Double(s[3]), y = 386-Double(s[4])*0.73
        c.line(x-8,392,x+8,392,rim,3)
        c.dot(x,y,11,sky); c.dot(x-3,y-3,4,0xffffff)
        c.text((c.zh ? "反弹" : "Bounces")+"  \(s[8])/3",788,178,17,smoke)
    }

    private static func drive(_ c: GenreCanvas, _ s: [Int]) {
        let distance = Double(s[3])
        let base = 374.0
        c.box(283,74,394,382,0x25334a,12)
        for i in -1...1 {
            let x = 480+Double(i)*183
            for j in 0..<12 {
                let y = 77+Double(j)*31+(distance*0.65).truncatingRemainder(dividingBy: 31)
                c.line(x,y,x,y+13,i==0 ? rim : smoke,3)
            }
        }
        for i in 0..<3 {
            let y = base-(Double(210+230*i)-distance)*0.65
            if y<85 || y>440 { continue }
            let x = 480+Double(s[7+i]), color = i<s[5] ? mint : gold
            c.line(304,y,x-55,y,lava,7); c.line(x+55,y,656,y,lava,7)
            c.dot(x-55,y,10,color); c.dot(x+55,y,10,color)
            c.text("\(i+1)",x,y,18,color)
        }
        let bay = base-(875-distance)*0.65
        if bay>96 {
            c.box(426,bay-33,108,66,mint,5)
            c.box(430,bay-29,100,58,0x274753,3)
            c.text("P",480,bay,22,mint)
        }
        let x = 480+Double(s[1])
        for d in [-1.0,1.0] {
            c.box(x+d*15-4,base-17,8,13,ink,2)
            c.box(x+d*15-4,base+6,8,13,ink,2)
        }
        c.box(x-15,base-25,30,50,sky,8)
        c.box(x-11,base-12,22,10,ink,4)
        c.box(x-11,base+9,22,8,ink,4)
        c.line(x-7,base+21,x+7,base+21,s[19]&8 != 0 ? lava : ink,3)
        c.text("\(s[2]*10)",166,216,42,sky)
        c.text(c.zh ? "千米 / 小时" : "km/h",166,258,16,smoke)
        c.bar(106,304,120,8,Double(s[2])/9,sky)
        c.tag(s[5]<3 ? (c.zh ? "第 " : "Gate ")+"\(s[5]+1) / 3" : "P",786,225,gold)
        c.text(s[5]>=3 ? (c.zh ? "车位刹停" : "Stop in bay") : (s[5]==1 ? "→" : "←"),786,280,26,mint)
    }

    private static func flight(_ c: GenreCanvas, _ s: [Int]) {
        let xs: [Double] = [300,565,803,803,565,300,105]
        let ys: [Double] = [125,125,125,393,393,393,393]
        for i in 0..<7 {
            let j = (i+6)%7
            c.line(xs[j],ys[j],xs[i],ys[i],rim,2)
        }
        for i in 0..<7 {
            let col = s[5]==i ? gold : s[5]>i ? mint : rim
            c.dot(xs[i],ys[i],31,col)
            c.dot(xs[i],ys[i],25,ink)
            c.text(i==6 ? "⌂" : s[5]>i ? "✓" : "\(i+1)",xs[i],ys[i],22,s[5]==i ? gold : smoke)
        }
        let x = Double(s[1]), y = Double(s[2])
        let theta = atan2(Double(s[4]),Double(s[3]))
        let u = cos(theta), v = sin(theta)
        for n in 1...4 {
            let t = Double(n)*1.6
            let px = x+t*Double(s[3]), py = y+t*Double(s[4])
            if px>55 && px<905 && py>90 && py<441 { c.dot(px,py,2,sky) }
        }
        c.line(x,y,x-Double(s[3])*2,y-Double(s[4])*2,gold,5)
        c.poly([(x+17*u,y+17*v),(x-12*u+11*v,y-12*v-11*u),(x-7*u,y-7*v),(x-12*u-11*v,y-12*v+11*u)],sky)
        c.text((c.zh ? "燃料 " : "Fuel ")+"\(max(s[6],0))",479,242,19,smoke)
        c.bar(370,270,218,8,Double(max(0,s[6]))/800,s[6]>140 ? mint : lava)
    }

    private static func rhythm(_ c: GenreCanvas, _ s: [Int]) {
        c.text((c.zh ? "连击 " : "Streak ")+"\(s[3])",207,126,24,mint)
        c.text("100  BPM",480,126,24,violet)
        c.text(s[4] == 1 ? (c.zh ? "已静音" : "Muted") : (c.zh ? "声音已开启" : "Sound on"),767,126,18,smoke)
        c.box(72,191,816,121,panel,18)
        c.line(85,251,874,251,rim,5)
        let pulse = Double(min(6,s[0]%12))
        c.box(174,200,36,103,0x2d5061,9)
        c.line(192,194,192,309,mint,5)
        c.dot(192,251,25-pulse,sky); c.dot(192,251,15,ink)
        for i in 1...32 {
            let x = 192+Double(12*i-s[0])*9
            if x<102 || x>861 || i<=s[1] { continue }
            gem(c,x,251,i%4==1 ? 24 : 18,i%4==1 ? gold : violet)
        }
        let grade = c.zh ? ["","偏早","命中","偏晚","错过"] : ["","Early","Perfect","Late","Miss"]
        if s[2]>0 && s[0]-s[7]<11 {
            c.text(grade[s[2]],192,360,26,s[2]==2 ? mint : lava)
        }
        for j in 0..<32 {
            let x = 141+Double(j)*22
            c.box(x,409,16,12,j<s[1] ? violet : rim,3)
        }
        c.text("\(s[1]) / 32",776,360,20,smoke)
    }

    private static func party(_ c: GenreCanvas, _ s: [Int]) {
        let a = s[1]==0
        let col = a ? sky : gold
        let interval = max(0,s[0]-1)%200
        c.tag("A   \(s[7])",187,119,sky)
        c.tag("B   \(s[8])",773,119,gold)
        let finished = s[18]==1 || (s[19]&1024 != 0 && s[18]==2 && s[7] != s[8])
        let who = finished ? (s[7]>s[8] ? "A" : "B") : (a ? "A" : "B")
        let heading = finished ? (c.zh ? "\(who) 获胜" : "\(who) wins") :
            (c.zh ? "第 \(max(s[2],1)) 局   ·   玩家 \(who)" : "Round \(max(s[2],1))   ·   Player \(who)")
        c.text(heading,480,117,25,col)
        c.bar(129,174,702,7,Double(200-interval)/200,col)
        c.box(98,236,764,83,panel,16)
        let target = 150+33*Double(s[4])
        c.box(target-81,242,162,71,s[9]==2 ? 0x733844 : 0x285c58,11)
        for j in 0...20 {
            let x = 150+33*Double(j)
            c.dot(x,278,4,abs(j-s[4])<=2 ? mint : smoke)
        }
        gem(c,150+33*Double(s[3]),278,23,col)
        for j in 0..<5 {
            let x = 405+Double(j)*37
            let this = j==interval/40
            c.dot(x,372,9,this ? col : rim)
        }
        let status = c.zh ? ["按空格","命中","错过"] : ["Space","Hit","Miss"]
        c.text(status[s[9]],480,416,21,s[9]==2 ? lava : mint)
    }

    private static func jewels(_ c: GenreCanvas, _ s: [Int]) {
        let colors = [smoke,sky,violet,lava,gold]
        c.tag((c.zh ? "步数 " : "Moves ")+"\(s[3])/10",179,192,sky)
        c.text("\(s[5]) / 30",179,253,28,mint)
        c.bar(108,293,142,8,min(1,Double(s[5])/30),mint)
        for row in 0..<5 {
            var n = s[row+7]
            for col in 0..<5 {
                let x = 344+68*Double(col), y = 130+68*Double(row)
                let cell = row*5+col
                let selected = cell+1 == s[2], current = cell==s[1]
                c.box(x-32,y-32,64,64,current ? 0xffffff : selected ? mint : rim,10)
                c.box(x-29,y-29,58,58,selected ? 0x2a5262 : panel,8)
                let color = colors[n%5]
                let radius = 20+Double(s[4])*0.55
                switch n%5 {
                case 2:
                    c.dot(x,y,radius,color)
                    c.dot(x-6,y-6,5,0xfffaff)
                case 3:
                    c.poly([(x,y-radius),(x+radius,y+radius*0.73),(x-radius,y+radius*0.73)],color)
                    c.dot(x-4,y+3,4,0xffffff)
                case 4:
                    c.box(x-17,y-17,34,34,color,7)
                    c.line(x-10,y-6,x-4,y-10,0xffffff,4)
                default: gem(c,x,y,radius,color)
                }
                n /= 5
            }
        }
        let action = s[12]<0 ? (c.zh ? "不能消除" : "No match") :
            s[2]>0 ? (c.zh ? "选择邻格" : "Select neighbor") :
            s[12]>0 ? (c.zh ? "连锁 × \(s[12])" : "Chain × \(s[12])") :
            (c.zh ? "选择宝石" : "Pick a gem")
        c.text(action,784,261,19,s[12]<0 ? lava : gold)
    }

    private static func merge(_ c: GenreCanvas, _ s: [Int]) {
        let colors = [panel,sky,mint,gold,lava,violet,0xffffff]
        c.text((c.zh ? "滑动 " : "Slides ")+"\(s[1])",172,227,23,smoke)
        c.text("←  ↑  ↓  →",172,277,21,sky)
        for tile in 0..<16 {
            let tier = (s[7+tile/4]>>(3*(tile%4)))&7
            let x = 345+90*Double(tile%4), y = 131+90*Double(tile/4)
            let color = colors[min(tier,6)]
            c.box(x-41,y-41,82,82,color,12)
            if tier==0 { continue }
            c.text("\(tier)",x,y,33,ink)
            if s[1]>0 && tile==s[2] { c.dot(x+27,y-27,5,ink) }
            for p in 0..<tier { c.dot(x+Double(p)*7-Double(tier-1)*3.5,y+26,2,ink) }
        }
        for i in 1...6 {
            let x = 800.0, y = 130+53*Double(i-1)
            gem(c,x-33,y,16,i<=s[5] ? colors[i] : rim)
            c.text("Lv  \(i)",x+18,y,18,i<=s[5] ? colors[i] : smoke)
        }
    }

    private static func boxes(_ c: GenreCanvas, _ s: [Int]) {
        for pos in 0..<49 {
            let x = 327+51*Double(pos%7), y = 110+51*Double(pos/7)
            let wall = pos<7 || pos>=42 || pos%7==0 || pos%7==6 || pos==17 || pos==10
            c.box(x-25,y-25,50,50,wall ? rim : panel,5)
            if wall {
                c.line(x-17,y-18,x+17,y-18,0x476080,3)
                continue
            }
            let goal = [8,12,38].contains(pos)
            if goal { gem(c,x,y,14,gold) }
            if s[2...4].contains(pos) {
                let color = goal ? mint : 0xdd9653
                c.box(x-21,y-21,42,42,color,5)
                c.box(x-16,y-16,32,32,0x724030,3)
                for d in [-1.0,1.0] { c.line(x-16,y-16*d,x+16,y+16*d,color,5) }
                if goal { c.dot(x,y,8,mint) }
            }
            if s[1]==pos {
                c.dot(x,y,18,sky)
                c.box(x-13,y-5,26,12,ink,5)
                c.dot(x+6,y,3,0xffffff)
            }
        }
        c.tag((c.zh ? "到位 " : "Docked ")+"\(s[5]) / 3",167,257,mint)
        c.text(c.zh ? "空格撤销" : "Space to undo",795,257,18,s[7]>0 ? sky : smoke)
    }

    private static func maze(_ c: GenreCanvas, _ s: [Int]) {
        c.box(201,69,558,390,panel,13)
        for i in 0..<117 {
            let x = 228+42*Double(i%13), y = 96+42*Double(i/13)
            if (s[7+i/13] & (1<<(i%13)))==0 {
                c.box(x-20,y-20,40,40,rim,6)
                c.line(x-12,y-14,x+12,y-14,0x426080,2)
            }
            if i==24 && s[5]==0 {
                c.dot(x-6,y-5,9,gold); c.dot(x-6,y-5,4,ink)
                c.line(x-2,y+1,x+10,y+12,gold,5)
                c.line(x+9,y+10,x+13,y+6,gold,4)
            }
            if i==92 {
                c.box(x-14,y-15,28,30,s[5]>0 ? mint : smoke,5)
                c.text("↖",x,y,19,ink)
            }
            if s[1]==i { gem(c,x,y,16,sky) }
        }
        c.tag(s[5]==0 ? (c.zh ? "找钥匙" : "Find key") : (c.zh ? "前往出口" : "Exit"),846,108,s[5]>0 ? mint : gold)
    }

    private static func spell(_ c: GenreCanvas, _ s: [Int]) {
        let letters = ["","S","T","A","R","E"]
        let hints = c.zh ? ["星星","东方","比率","眼泪","座位"] : ["Night sky","Sunrise","Per hour","On a cheek","A chair"]
        let words = ["STAR","EAST","RATE","TEAR","SEAT"]
        for i in 0..<5 {
            let x = 172+154*Double(i)
            let found = s[7] & (1<<i) != 0
            c.text(found ? words[i] : hints[i],x,114,18,found ? mint : smoke)
            c.line(x-54,144,x+54,144,found ? mint : rim,3)
        }
        var code = s[2]
        for i in 0..<4 {
            let index = 3-i
            let x = 351+86*Double(index)
            c.box(x-34,176,68,72,panel,9)
            if index<s[3] { c.text(letters[code%6],x,212,32,gold); code/=6 }
        }
        let feedback = c.zh ? ["","已收录","不在词表中","重复单词"] : ["","Saved","Not in list","Already found"]
        c.text(feedback[s[8]],480,284,19,s[8]==1 ? mint : lava)
        for i in 0..<5 {
            let x = 260+110*Double(i)
            let used = s[4] & (1<<i) != 0
            let y: Double = s[1]==i ? 361 : 369
            card(c,x,y,85,91,gold,s[1]==i)
            c.text(letters[i+1],x,y,34,used ? rim : gold)
        }
    }

    private static func run(_ c: GenreCanvas, _ s: [Int]) {
        let scroll = Double(s[1])
        c.dot(714,207,78,0xfd966b)
        for j in 0..<6 {
            let y = 209+Double(j)*13
            c.line(621,y,807,y,panel,Double(j+1))
        }
        for band in 0..<2 {
            let color = band==0 ? 0x293c60 : 0x22324e
            let shift = (scroll / (band==0 ? 7 : 3)).truncatingRemainder(dividingBy: 172)
            for i in -1..<8 {
                let x = 40+172*Double(i)-shift
                let y = 200+Double(band)*61
                let left = max(36,x-160), right = min(924,x+160)
                if left>=right { continue }
                let l = y+(365-y)*abs(x-left)/160
                let r = y+(365-y)*abs(x-right)/160
                let peak = min(right,max(left,x))
                c.poly([(left,365),(left,l),(peak,y+(365-y)*abs(x-peak)/160),(right,r),(right,365)],color)
            }
        }
        let floor = 369.0
        c.box(36,365,888,76,0x243755,8)
        c.line(40,floor,920,floor,mint,6)
        for i in 0..<17 {
            let x = 83+Double(i)*53-scroll.truncatingRemainder(dividingBy: 53)
            c.line(x,394,x+18,394,rim,6)
        }
        for i in 0..<10 {
            let x = 165+Double(420+i*475)-scroll
            if x<0 || x>978 { continue }
            if i%2==0 {
                let left = max(36,x-26), right = min(924,x+26)
                if right<=left { continue }
                c.box(left,floor-49,right-left,49,lava,5)
                if x>54 && x<906 { c.text("!",x,floor-23,26,ink) }
            } else {
                let left = max(36,x-45), right = min(924,x+45)
                if right<=left { continue }
                c.box(left,365,right-left,76,ink,1)
                c.line(left,436,right,436,lava,5)
            }
        }
        let y = floor-Double(s[2])
        let leg = s[2]>0 ? 8 : sin(scroll/16)*12
        c.line(152,y-28,146,y-46,gold,7)
        c.line(160,y-15,160+leg,y-4,mint,7)
        c.line(160,y-15,160-leg,y-4,mint,7)
        c.box(148,y-39,26,27,mint,8)
        c.dot(165,y-48,16,sky)
        c.box(161,y-52,20,8,ink,3)
        c.line(138,y-31,118,y-31,smoke,3)
        c.line(129,y-21,89,y-21,smoke,3)
        c.bar(114,108,565,8,min(1,Double(s[5])/500),mint)
        c.text("\(s[4]*2) m/s",812,108,18,smoke)
    }
}
