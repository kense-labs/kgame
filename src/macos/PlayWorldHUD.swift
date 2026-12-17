// One line of live feedback. The window already shows the target, score,
// timer and controls. All values here come from the last KX simulation tick.
enum PlayWorldHUD {
    static func status(_ g: Int, _ s: [Int], _ zh: Bool) -> String {
        guard s.count == 20, s.allSatisfy({ (-32768...32768).contains($0) }) else { return "" }
        let tick = s[0], a = s[1], b = s[2], c = s[3], d = s[4], score = s[5], hp = s[6]
        let online = s[19] & 1024 != 0
        func text(_ cn: String, _ en: String) -> String { zh ? cn : en }
        func index(_ n: Int, _ count: Int) -> Int { min(count - 1, max(0, n)) }
        func pick(_ n: Int, _ cn: [String], _ en: [String]) -> String {
            let words = zh ? cn : en
            return words[index(n, words.count)]
        }
        func choice(_ prompt: String, _ left: String, _ right: String) -> String {
            prompt + (a == 0 ? "   [\(left)]   \(right)" : "   \(left)   [\(right)]")
        }
        func horizontal(_ delta: Int, _ tolerance: Int = 0) -> String {
            abs(delta) <= tolerance ? "✓" : (delta < 0 ? "←" : "→")
        }
        func vertical(_ delta: Int, _ tolerance: Int = 0) -> String {
            abs(delta) <= tolerance ? "✓" : (delta < 0 ? "↑" : "↓")
        }
        func seconds(_ ticks: Int) -> String { "\(max(0, ticks + 19) / 20)s" }
        func life(_ extra: String) -> String { text("体力 \(hp)", "HP \(hp)") + "   ·   " + extra }

        switch g {
        case 0:
            let action: String
            if a < 160 { action = text("→ 靠近", "→ Move closer") }
            else if c == 1 { action = text("空格反击", "Space to counter") }
            else if (18..<30).contains(b) { action = text("↓ 格挡", "↓ Block") }
            else { action = text("保持距离", "Hold position") }
            return life(text("反击 \(d)/3", "Counters \(d)/3") + "   ·   " + action)
        case 1:
            if score >= 3 { return text("返回中央营地", "Return to camp") + "   \(horizontal(-a, 2)) \(vertical(-b, 2))" }
            let xs = [-30, 0, 30, 24, -24], zs = [-10, -15, -10, 12, 12]
            func distance(_ i: Int) -> Int { abs(xs[i] - a) + abs(zs[i] - b) }
            let nearest = (0..<5).filter { c & (1 << $0) == 0 }.min { distance($0) < distance($1) } ?? 0
            let route = horizontal(xs[nearest] - a, 2) + vertical(zs[nearest] - b, 2)
            return text("灯塔 \(route)   ·   空格跃上小岛", "Beacon \(route)   ·   Space to jump ashore")
        case 2:
            let demand = max(0, 6 + c % 2 - a)
            return text("第 \(min(5, c + 1)) 天   单价 \(a)   库存 \(b)   需求 \(demand)   现金 \(hp)",
                        "Day \(min(5, c + 1))   Price \(a)   Stock \(b)   Demand \(demand)   Cash \(hp)")
        case 3:
            let slot = index(a, 3), cost = s[13 + slot]
            func suit(_ n: Int) -> String { pick(n, ["日", "月", "潮"], ["Sun", "Moon", "Tide"]) }
            let card = suit(s[10 + slot])
            let play = c & (1 << slot) != 0 ? text("已出", "spent") : text("耗 \(cost)", "cost \(cost)")
            let playable = (0..<3).contains { c & (1 << $0) == 0 && hp >= s[13 + $0] }
            let hint: String
            if !playable && b < 6 { hint = text("↓ 换手", "↓ Redraw") }
            else if d == 0 { hint = text("日 → 月 → 潮", "Sun → Moon → Tide") }
            else { hint = text("连击 \(suit(d % 3))", "Chain \(suit(d % 3))") }
            return text("第 \(b)/6 轮   能量 \(hp)   \(card) \(play)   ·   \(hint)",
                        "Hand \(b)/6   Energy \(hp)   \(card) \(play)   ·   \(hint)")
        case 4:
            let power = s[7 + index(a + b * 2, 4)]
            return text("兵力 \(power)   ·   还可派兵 \(12 - c) 次   ·   敌袭 \(1 + d % 4) 号",
                        "Force \(power)   ·   \(12 - c) moves left   ·   Raid #\(1 + d % 4)")
        case 5:
            if score == 3 { return c == 4 ? text("↑ 施展风印", "↑ Cast wind") : text("↓ 施展火印", "↓ Cast fire") }
            if score == 2 && c == 0 { return text("习得法术   ↑ 风印   ↓ 火印", "Learn a spell   ↑ Wind   ↓ Fire") }
            return life("XP \(b)/3   ·   " + (a == 0 ? text("采药 +1", "Herbs +1") : text("狩猎 +2", "Hunt +2")))
        case 6:
            return text("连星 \(c)/5   ·   方向 ", "Streak \(c)/5   ·   Moving ") + (b > 0 ? "→" : "←")
        case 7:
            return text("第 \(a + 1) 盏   ·   剩余 \(8 - c) 步", "Lamp \(a + 1)   ·   \(8 - c) moves left")
        case 8:
            if a == 1 { return life(text("↑ 跳过裂隙", "↑ Jump the gap")) }
            if a == 5 && b == 0 { return life(text("空格开门", "Space to open the gate")) }
            if a == 7 { return life(text("↓ 闪避", "↓ Dodge")) }
            return life(text("→ 向遗迹深处前进", "→ Advance through the ruins"))
        case 9:
            let lane = [0, -12, 0, 12, 0, -12][index(score + 1, 6)]
            let next = vertical(lane - s[8], 9)
            return text("高度 \(b)   ·   下个平台 → \(next)   ·   ↑ ↓ 调整落点",
                        "Height \(b)   ·   Next → \(next)   ·   ↑ ↓ Steer in depth")
        case 10:
            if a <= 0 && score < 3 { return life(text("← 攻击 +2   → 加快冷却", "← Attack +2   → Faster cooldown")) }
            let action = (26...36).contains(tick % 40) ? text("↓ 闪避", "↓ Dodge") : text("攻击 \(c)", "ATK \(c)")
            return life(text("敌人 \(max(0, a))", "Enemy \(max(0, a))") + "   ·   " + action)
        case 11:
            let count = (b & 7).nonzeroBitCount
            let boxes = "\(count)/3   ·   \(s[7])/3   ·   \(s[8])/3   ·   \(s[9])/3"
            return (online ? text("甲 / 乙 / 队友", "P1 / P2 / crew") : text("各队交付", "Deliveries")) + "   " + boxes
        case 12:
            let row = index(b, 3), bit = 1 << index(a, 7)
            let action = s[7 + row] & bit == 0 ? text("铺板", "Place") : text("旋转", "Rotate")
            return text("余板 \(10 - c)   ·   \(action)   ·   接通中间一排",
                        "\(10 - c) left   ·   \(action)   ·   Join the middle row")
        case 13:
            let camp = c == 1 ? text("已扎营", "Camp built") : text("木材 \(b)/3", "Wood \(b)/3")
            return life(text("食物 \(a)   ·   \(camp)   ·   入夜 \(seconds(200 - tick % 200))",
                             "Food \(a)   ·   \(camp)   ·   Night in \(seconds(200 - tick % 200))"))
        case 14:
            let offer = pick(a, ["攻击 +1", "体力 +4", "护盾 +2"], ["Attack +1", "HP +4", "Shield +2"])
            let cost = max(1, s[8] - b - c)
            return life(d == 1 ? text("选择强化   ← \(offer) →", "Upgrade   ← \(offer) →") :
                        text("攻 \(b)   盾 \(c)   ·   进门 −\(cost)", "ATK \(b)   DEF \(c)   ·   Enter −\(cost)"))
        case 15:
            return text("警觉 \(min(s[7], 100))%", "Alert \(min(s[7], 100))%") + "   ·   " +
                (score == 0 ? text("取密钥 →", "Get the key →") : text("← 带密钥撤离", "← Escape with key"))
        case 16:
            let bit = 1 << index(a, 7)
            let action: String
            if b & bit != 0 { action = c & bit != 0 ? text("已有粮仓", "Built") : text("↑ 建仓 +4", "↑ Depot +4") }
            else if b & ((bit << 1) | (bit >> 1)) != 0 { action = text("扩张", "Expand") + " −\(2 + a % 2)" }
            else { action = text("无法抵达", "Out of reach") }
            return text("补给 \(hp)   剩 \(10 - d) 回合   ·   \(action)", "Supply \(hp)   \(10 - d) turns left   ·   \(action)")
        case 17:
            let i = index(a, 2), wait = s[11 + i]
            let workers = wait > 0 ? text("招募 \(seconds(wait))", "Hiring \(seconds(wait))") :
                                     text("工人 \(s[7 + i])", "Crew \(s[7 + i])")
            return text("矿石", "Ore") + " \(s[9])/12  +  \(s[10])/12   ·   \(workers)"
        case 18:
            return text("回合 \(c)/5   ·   队员 \(a + 1)   ·   行动力 \(b)", "Round \(c)/5   ·   Unit \(a + 1)   ·   AP \(b)")
        case 19:
            let tower = s[7 + index(a, 5)]
            let type = tower < 0 ? text("减速塔", "Slow") : tower == 0 ? text("空位", "Empty") : text("炮塔 \(tower)", "Gun \(tower)")
            return life(c == 0 ? text("预算 \(b)   ·   \(type)", "Budget \(b)   ·   \(type)") :
                         text("来敌体力 \(max(0, d))", "Enemy HP \(max(0, d))"))
        case 20:
            func element(_ n: Int) -> String { pick(n, ["金", "火", "砂"], ["Gold", "Fire", "Sand"]) }
            if b < 3 {
                let deck = (0..<index(b, 4)).map { element(s[$0 + 7] - 1) }.joined(separator: " · ")
                return text("已抽 \(b)/3   \(deck)   ·   抽取 ", "Draft \(b)/3   \(deck)   ·   Take ") + element((a + b) % 3)
            }
            let n = s[7 + index(a, 3)]
            let hint = c > 0 ? text("连击 \(element(c % 3))", "Chain \(element(c % 3))") :
                       s[10] == 1 ? text("连击中断，重新出牌", "Chain broken · Play again") : text("选择起始牌", "Pick first card")
            return element(abs(n) - 1) + (n < 0 ? " ✓" : "") + "   ·   " + hint
        case 21:
            var power = 0
            for i in 7...9 where s[i] > 0 {
                power += s[i] == 1 ? 2 : 3
                if i == 7 && s[i] == 1 { power += 3 }
                if i > 7 && s[i - 1] == s[i] { power += 2 }
            }
            let unit = s[7 + index(a, 3)], goal = s[11 + index(score, 3)]
            let action = d > 0 ? text("交战中", "Fighting") :
                pick(unit, ["招募 −2", "转职 −3", "满级"], ["Hire −2", "Train −3", "Max"])
            return text("体力 \(hp)   金币 \(c)   战力 \(power)/\(goal)   ·   \(action)",
                        "HP \(hp)   Gold \(c)   Power \(power)/\(goal)   ·   \(action)")
        case 22:
            let i = index(b, 2), blocked = s[3 + i] & (1 << index(a, 3)) != 0
            let stride = blocked ? 1 : 2
            return text("玩家 \(i + 1)   航道 \(a + 1)   前进 \(stride) 步   浮标 \(s[13 + i])",
                        "P\(i + 1)   Lane \(a + 1)   Move \(stride)   Buoys \(s[13 + i])")
        case 23:
            if s[7] > 0 { return text("矿道堵塞   ·   空格清空矿道", "Mine jammed   ·   Space to flush") }
            let mine = a == 1 ? text("采集中", "Mining") : text("已停采", "Mine off")
            let ship = b == 1 ? text("配送中", "Shipping") : text("停运", "Ship off")
            return "← \(mine) \(c)/4   ·   \(ship) \(d)/4 →"
        case 24:
            let p = index(a, 24), kind = (s[7 + p / 6] >> (2 * (p % 6))) & 3
            let tile = pick(kind, ["空地", "道路", "住宅", "诊所"], ["Vacant", "Road", "Home", "Clinic"])
            return text("\(tile)   ·   诊所 \(b)   住宅 \(c)   未接通 \(c - score)",
                        "\(tile)   ·   Clinics \(b)   Homes \(c)   Offline \(c - score)")
        case 25:
            let i = index(a, 4), crop = s[7 + i]
            let kind = pick(crop == 0 ? b : crop - 1, ["萝卜", "南瓜"], ["Carrot", "Squash"])
            let state = crop == 0 ? 0 : s[11 + i] >= crop ? 3 : d & (1 << i) == 0 ? 1 : 2
            let action = pick(state, ["播种", "浇水", "已浇水", "收获"], ["Plant", "Water", "Wet", "Pick"])
            let order = pick(score, ["萝卜×2", "南瓜×2", "各一份", "完成"], ["2 carrots", "2 squash", "1 each", "Done"])
            return text("第 \(min(7, c + 1)) 天   \(kind) · \(action)   订单 \(order)   库存 \(s[15])/\(s[16])",
                        "Day \(min(7, c + 1))   \(kind) · \(action)   Need \(order)   Bag \(s[15])/\(s[16])")
        case 26:
            let action = pick(a, ["咖啡店", "午休", "拜访葵", "拜访杉"], ["Cafe shift", "Rest", "Visit Aya", "Visit Ray"])
            let hint = s[10] > 0 ? " !" : ""
            return text("\(action)\(hint)   精力 \(b)   金币 \(c)   葵 \(s[7])/4   杉 \(s[8])/4   剩 \(21 - d) 次",
                        "\(action)\(hint)   E \(b)   $\(c)   Aya \(s[7])/4   Ray \(s[8])/4   \(21 - d) left")
        case 27:
            let waiting = c > 0 ? text("稍等", "Wait") : text("可以照料", "Ready")
            return text("← 饱腹 \(a)   ·   \(waiting)   ·   心情 \(b) →", "← Food \(a)   ·   \(waiting)   ·   Mood \(b) →")
        case 28:
            if d > 0 { return text("已停产   ·   ← 恢复生产", "Paused   ·   ← Resume production") }
            return text("产量 \(a * 4 * b)/秒   ↑ 雇工 −\(10 + a * 5)   → 翻倍 −\(40 * b)",
                        "Rate \(a * 4 * b)/s   ↑ Drone −\(10 + a * 5)   → Double −\(40 * b)")
        case 29:
            let target = s[10 + index(score, 2)]
            return text("速度 \(a)   重力 \(b)   反弹 \(s[8])/3   目标 \(target)   剩 \(hp) 次",
                        "Speed \(a)   Gravity \(b)   Bounces \(s[8])/3   Aim \(target)   ×\(hp)")
        case 30:
            if score < 3 {
                let x = s[7 + index(score, 3)]
                return "\(b * 10) km/h   ·   " + text("距下道门 ", "Next gate ") + "\(210 + 230 * score - c)   \(horizontal(x - a, 55))"
            }
            let action = c >= 830 ? text("↓ 刹停", "↓ Brake") : text("距车位 \(830 - c)", "Bay in \(830 - c)")
            return "\(b * 10) km/h   ·   \(action)   \(horizontal(-a, 42))"
        case 31:
            let i = index(score, 7)
            let dx = [-120, 120, 0, 140, -140, 0, 0][i] - a
            let dy = b - [50, 0, -80, 70, 0, 80, 0][i]
            let route = dx * dx + dy * dy <= 1600 ? text("已对准", "Lined up") : horizontal(dx) + vertical(dy)
            let target = i == 6 ? text("基地", "Base") : text("星环 \(i + 1)", "Ring \(i + 1)")
            return "\(target)   \(route)   ·   " + text("距离 \(400 - c)   燃料 \(seconds(hp))", "Gap \(400 - c)   Fuel \(seconds(hp))")
        case 32:
            let judgement = pick(b, ["准备", "太早", "命中", "太晚", "漏拍"], ["Ready", "Early", "Hit", "Late", "Miss"])
            let audio = d == 0 ? text("声音开", "Sound on") : text("静音", "Muted")
            return text("第 \(min(32, a + 1))/32 拍   \(judgement)   连击 \(c)   ·   \(audio)",
                        "Beat \(min(32, a + 1))/32   \(judgement)   Combo \(c)   ·   \(audio)")
        case 33:
            let action = pick(s[9], ["准备", "命中", "未命中"], ["Ready", "Hit", "Miss"])
            return text("第 \(max(1, b)) 局   玩家 \(a + 1)   \(action)", "Round \(max(1, b))   P\(a + 1)   \(action)") + "   ·   \(s[7]) − \(s[8])"
        case 34:
            let action: String
            if d > 0 { action = text("连消 ×\(s[12])", "Cascade ×\(s[12])") }
            else if b > 0 { action = text("选相邻宝石", "Pick a neighbor") }
            else if s[12] < 0 { action = text("没有消除，已撤回", "No match · Reverted") }
            else { action = text("选择宝石", "Pick a gem") }
            return text("剩余 \(10 - c) 步", "\(10 - c) moves left") + "   ·   " + action
        case 35:
            let best = 1 << index(score, 8)
            return text("滑动 \(a) 次   ·   最大星核 \(best)   ·   目标 64", "\(a) swipes   ·   Best \(best)   ·   Goal 64")
        case 36:
            return text("还有 \(3 - score) 箱   ·   可撤销 \(s[7]) 步", "\(3 - score) crates left   ·   Undo \(s[7]) steps")
        case 37:
            return score == 0 ? text("找到右上角的钥匙 ↗", "Find the key ↗") : text("钥匙已到手   ·   前往左下角出口 ↙", "Key found   ·   Exit ↙")
        case 38:
            let letters = ["", "S", "T", "A", "R", "E"]
            let hint = (0..<5).first { s[7] & (1 << $0) == 0 } ?? 0
            let clue = pick(hint, ["星星", "东方", "比率", "眼泪", "座位"], ["Night sky", "Sunrise", "Per hour", "On a cheek", "A chair"])
            var code = max(0, b), word = ""
            for _ in 0..<index(c, 5) { word = letters[code % 6] + word; code /= 6 }
            let message = pick(s[8], [clue, "已收录", "未收录", "重复"], [clue, "Saved", "Unknown", "Duplicate"])
            let rack = (1...5).map { $0 == a + 1 ? "[\(letters[$0])]" : letters[$0] }.joined(separator: " ")
            return "\(rack)   ·   \(word)\(String(repeating: "_", count: 4 - index(c, 5)))   ·   \(message)"
        case 39:
            let next = (0..<10).first { 420 + $0 * 475 >= a }
            guard let i = next else { return text("冲向终点", "Sprint to the finish") }
            let hazard = i % 2 == 0 ? text("路障", "Barrier") : text("裂口", "Gap")
            return "\(hazard)   \((420 + i * 475 - a) / 10) m   ·   \(2 * d) m/s"
        case 40:
            let target = [140, -120, -170, 100][index(score % 4, 4)]
            let gate = "\(horizontal(target - a, 68))   \(100 - c)"
            return text("第 \(min(2, score / 4 + 1)) 圈   ·   下一道旗门 \(gate)", "Lap \(min(2, score / 4 + 1))   ·   Next gate \(gate)")
        case 41:
            let tally = "\(score) − \(s[9])   ·   "
            if s[8] == 0 {
                let server = (score + s[9]) % 2 == 0 ? 1 : 2
                return tally + text("玩家 \(server) 发球", "P\(server) serves")
            }
            let side = s[8] == 1 ? 2 : 1
            let cue = c <= 7 && abs(s[side] - s[7]) <= 62 ? text("击球", "Hit") : horizontal(d - s[side], 62)
            return tally + text("玩家 \(side) 接球", "P\(side) return") + "   \(cue)"
        case 42:
            let line = [194, 444, 704][index(score, 3)]
            if d > 0 { return score == 2 ? text("射门！", "Shot!") : text("传球中", "Passing") }
            if a < line { return text("→ 再带球 \(line - a) 才可出脚", "→ Dribble \(line - a) more to kick") }
            if score < 2 { return text("空格传给队友", "Space to pass") }
            if abs(b - 260) > 74 { return text("对准球门 ", "Aim at goal ") + vertical(260 - b) }
            return text("空格射门   ·   避开红衣门将", "Space to shoot   ·   Avoid the keeper")
        case 43:
            let target = [20, 24, 16, 22, 18][index(s[7], 5)]
            let action = b > 0 ? (s[8] == 1 ? text("命中", "Scored") : text("出手", "In flight")) :
                text("蓄力 \(a)   ·   目标 \(target)", "Power \(a)   ·   Aim \(target)")
            return text("第 \(min(5, s[7] + 1))/5 投", "Shot \(min(5, s[7] + 1))/5") + "   ·   " + action
        case 44:
            if score == 0 { return choice(text("守塔人落水了", "Keeper overboard!"), text("救人", "Rescue"), text("赶路", "Sail on")) }
            if score == 1 { return choice(text("只能带一件", "Room for one"), text("货箱", "Cargo"), text("信号灯", "Lantern")) }
            if score == 2 {
                let crew = b == 1 ? text("有守塔人", "Keeper") : text("独自", "Solo")
                let cargo = c == 1 ? text("信号灯", "Lamp") : text("货箱", "Crate")
                return choice(crew + " · " + cargo, text("请他引航", "Ask keeper"), text("打灯", "Signal"))
            }
            return s[18] == 1 ? text("穿雾归港", "Home port") : text("迷失海峡", "Lost at sea")
        case 45:
            if score == 0 { return choice(text("想画风，不想画山", "I want to paint wind"), text("拍山景", "Take photo"), text("去松林", "Find pines")) }
            if score == 1 && c == 1 { return choice(text("听到松涛了吗？", "Hear the pines?"), text("像海浪", "Like waves"), text("快画吧", "Paint now")) }
            if score == 1 { return choice(text("该照着照片画吗？", "Copy a photo?"), text("随心画", "Follow your heart"), text("当然", "Yes")) }
            return s[18] == 1 ? text("一起画完了风", "We painted the wind") : text("未寄出的画", "An unsent sketch")
        case 46:
            let danger = s[7] != 0 ? text("巡影逼近！", "Patrol close!") :
                (score == 3 ? text("返回左下角 ↙", "Escape ↙") : text("寻找纸页", "Find the pages"))
            return danger + "   ·   " + (s[10] == 0 ? text("警报开", "Alert on") : text("静音", "Muted"))
        case 47:
            if score == 2 {
                let verdict = pick(a, ["夜车未到", "停电逼停夜车", "夜车正常停站"], ["No train", "Outage halted train", "Normal stop"])
                return text("结论   ← \(verdict) →   ·   剩 \(hp) 次", "Verdict   ← \(verdict) →   ·   ×\(hp)")
            }
            let claim = pick(a, ["23时停电", "夜车未停", "司机穿蓝衣"], ["23h blackout", "No train stop", "Driver in blue"])
            let evidence = pick(b, ["夜车停5分钟", "三套蓝制服", "23时有电"], ["5 min stop", "3 blue suits", "23h power on"])
            let mark = c & (1 << index(a, 3)) != 0 ? " ✓" : ""
            return "↔ \(claim)\(mark)   ·   ↕ \(evidence)   ·   ×\(hp)"
        case 48:
            let hint = b != d ? text("↑ ↓ 切换光色", "↑ ↓ Switch") :
                (abs(a - c) <= 38 ? text("空格发射", "Space to fire") : horizontal(c - a))
            return text("光色 \(b + 1)   目标 \(d + 1)   \(hint)   ·   剩 \(hp) 次",
                        "Band \(b + 1)   Target \(d + 1)   \(hint)   ·   ×\(hp)")
        case 49:
            let i = index(score, 5)
            let dx = [-160, 240, 0, -240, 160][i] - a
            let dy = [220, 140, 180, 120, 240][i] - b
            let cue = dx*dx + dy*dy <= 28*28 ? text("空格点亮", "Space to light") :
                horizontal(dx, 18) + vertical(dy, 18)
            return text("信标 \(i + 1)   ·   \(cue)   ·   机会 \(hp)", "Beacon \(i + 1)   ·   \(cue)   ·   ×\(hp)")
        case 50:
            let i = index(c, 6)
            let gap = [-180, 0, 180, 60, -180, 60][i] + i / 2 * (d % 8 - 4)
            let action = s[7] > 0 ? text("已穿过", "Cleared") : text("避开弹幕 ", "Gap ") + horizontal(gap - a, 27)
            return text("第 \(i / 2 + 1) 波   ·   \(action)", "Wave \(i / 2 + 1)   ·   \(action)")
        case 51:
            let target = [-1, 1, -1, -1, 1, 1, -1, 1][index(score, 8)]
            let aim = target == b ? text("移动中按住空格", "Hold Space while moving") : text("切换朝向", "Turn")
            return text("瞄准 ", "Aim ") + (target < 0 ? "↑" : "↓") + "   ·   " + aim
        case 52:
            let lanes = "\(s[10]) / \(s[11]) / \(s[12])"
            if online { return "P1 \(a + 1) · \(b / 20)×    \(lanes)    P2 \(c + 1) · \(d / 20)×" }
            return text("增援 \(b / 20) 次   ·   \(lanes)   ·   敌袭第 \(c + 1) 路",
                        "Squads \(b / 20)   ·   \(lanes)   ·   Raid lane \(c + 1)")
        case 53:
            let survivors = max(1, 6 - score)
            let guest = online && s[8] & 16 != 0 ? text("   ·   乙已出局", "   ·   P2 out") : ""
            return text("幸存者 \(survivors)   ·   半径 \(d)", "Survivors \(survivors)   ·   Radius \(d)") + guest
        case 54:
            let i = index(score, 3), first = i == 1 ? "B → A" : "A → B"
            let dx = [-200, 172, -84][i] - a, dy = [84, -92, 40][i] - b
            if c > 0 { return first + "   ·   " + text("保持", "Hold") + "   \(c * 100 / 24)%" }
            if d == 0 && abs(dx) <= 16 && abs(dy) <= 12 {
                return first + "   ·   " + (i == 1 ? text("甲先移开", "Move A off") : text("乙先移开", "Move B off"))
            }
            return first + "   ·   A \(horizontal(dx, 16))   B \(vertical(dy, 12))"
        case 55:
            let code = (0..<3).map { s[8] & (1 << $0) != 0 ? ["3", "1", "4"][$0] : "?" }.joined(separator: " ")
            if d == 1 { return text("已开锁   ·   ← 回到起点", "Unlocked   ·   ← Return home") }
            if a == 2 && b == 6 && score == 3 {
                return text("线索 \(code)   ·   第 \(s[7] + 1) 位 ↑ \(c) ↓   ·   剩 \(hp) 次",
                            "Clues \(code)   ·   Digit \(s[7] + 1) ↑ \(c) ↓   ·   ×\(hp)")
            }
            return text("第 \(a + 1) 室   ·   线索 \(code)", "Room \(a + 1)   ·   Clues \(code)") +
                (score == 3 ? text("   ·   去开锁 →", "   ·   Lock →") : "")
        case 56:
            let feedback = c == 0 ? text("选中 \(a + 1)", "Choose \(a + 1)") :
                a + 1 == d ? text("答对了！", "Correct!") : text("有 \(d) 个", "\(d) fruits")
            return text("第 \(min(10, b + 1))/10 题   ·   \(feedback)", "Box \(min(10, b + 1))/10   ·   \(feedback)")
        case 57:
            return c >= 12 ? text("已锁定   ·   空格确认", "Locked   ·   Space to confirm") :
                   text("保持注视   ·   \(c * 100 / 12)%", "Hold gaze   ·   \(c * 100 / 12)%")
        case 58:
            if d == 1 { return text("跟踪丢失   ·   回到 0 号位按 ↓", "Tracking lost   ·   Press ↓ at 0") + "   (\(a))" }
            let bit = 1 << index(a / 2, 3)
            let cue: String
            if c & bit != 0 { cue = text("已收集", "Collected") }
            else if b & bit == 0 { cue = a % 2 == 0 ? text("空格标记", "Space to mark") : text("← 先标记", "← Mark first") }
            else { cue = a % 2 == 0 ? text("换角度 →", "Turn →") : text("空格收集", "Space to collect") }
            return text("\(a) 号位   ·   \(cue)", "View \(a)   ·   \(cue)")
        case 59:
            let turn = pick(b, ["蓝方占领", "蓝方已行动", "红方占领", "红方已行动"], ["Blue turn", "Blue played", "Red turn", "Red played"])
            return text("蓝 \(score)   ·   \(turn)   ·   红 \(c)", "Blue \(score)   ·   \(turn)   ·   Red \(c)")
        default:
            return ""
        }
    }
}
