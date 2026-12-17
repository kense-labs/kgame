namespace kgame;
import std;
import json;

// Order is part of the KX guest ABI. Each genre has its own playable rules.
// The brief describes possible follow-up work, separate from actual controls.
struct GameGenre {
    zh:const u8[:], en:const u8[:], tags:const u8[:],
    design_zh:const u8[:], design_en:const u8[:],
}
let game_genres=[
    GameGenre {"格斗","Fighting","对战 拳击 fighting duel versus",
        "使用移动、格挡和反击。读准三次对手的动作并赢下两局。","Move, block and counter. Read three opponent cues and win two rounds."},
    GameGenre {"开放世界","Open world","自由探索 探索 exploration sandbox",
        "让五个地标能从不同方向抵达。玩家自行选择路线，点亮任意三个再返回营地。","Connect five landmarks by alternate routes. Light any three and return to camp."},
    GameGenre {"模拟经营","Management sim","经营 店铺 餐厅 商业 simulation tycoon",
        "按订单安排进货与定价。在五个营业日内交付十单并维持正现金流。","Order stock and set prices. Complete ten orders over five days with a positive balance."},
    GameGenre {"卡牌","Card game","集换式 手牌 对战 CCG TCG card cards",
        "每回合抽牌并分配三点能量。组合两张牌的效果，在六回合内取得十分。","Draw cards and spend three energy per turn. Combine two effects and reach ten points in six turns."},
    GameGenre {"策略","Strategy","战术 资源 strategy tactics",
        "分配有限行动点，在两条路线上取舍。第六回合结束时控制三个据点。","Allocate action points between two routes. Control three outposts at the end of turn six."},
    GameGenre {"角色扮演","Role-playing","角色 成长 RPG JRPG",
        "通过任务获取经验，在两种能力中选一项。升到三级并用所选能力解锁下一片区域。","Earn quest experience and choose one of two abilities. Reach level three and use the ability to open a new area."},
    GameGenre {"休闲","Casual","轻度 单指 点击 casual tap",
        "单键切换移动方向。连续拾取五颗星获得奖励，在一分钟内拿到两次奖励。","Change direction with one button. Collect five stars in a row to earn a bonus twice in one minute."},
    GameGenre {"解谜","Puzzle","逻辑 机关 益智 puzzle logic",
        "让开关改变相邻机关的状态。在八步内打开出口，提供撤销与重置。","Toggle adjacent switches to open the exit in eight moves. Support undo and reset."},

    GameGenre {"动作冒险","Action adventure","动作 冒险 探险 adventure action",
        "通过闪避、跳跃和开关解锁道路。找到两把钥匙并抵达出口。","Dodge, jump and activate switches. Collect two keys and reach the exit."},
    GameGenre {"平台跳跃","Platformer","横版 跳台 跑跳 platform jumping",
        "区分短跳和长跳，设置移动平台。在一分钟内跨过五个平台并触碰终点旗。","Vary jump height and ride moving platforms. Cross five platforms and reach the flag in a minute."},
    GameGenre {"动作角色扮演","Action RPG","ARPG 养成 连击",
        "衔接闪避和技能并管理冷却。选择两次升级后完成第三轮挑战。","Chain dodges and abilities with cooldowns. Pick two upgrades and finish the third challenge."},
    GameGenre {"大型多人在线","Massively multiplayer","MMO MMORPG 大型多人 网游 在线",
        "先用三个本地模拟队友验证共享目标。四个角色分工收集十二件材料，验证重复提交不会多计。","Prototype a shared objective with three local simulated teammates. Gather twelve resources together and reject duplicate contributions."},
    GameGenre {"沙盒","Sandbox","自由建造 创造 沙盘 sandbox creative",
        "开放放置、旋转、拆除三种操作。用十个以内的组件搭出一条可通行的路径。","Place, rotate and remove pieces. Build a traversable path with at most ten pieces."},
    GameGenre {"生存","Survival","采集 求生 survival crafting",
        "让体力随时间下降，采集食物并建造营地。熬过三个昼夜循环。","Drain stamina over time. Gather food, build a shelter and survive three day and night cycles."},
    GameGenre {"随机闯关","Roguelike","肉鸽 随机 地牢 roguelite dungeon",
        "用固定种子生成房间，每关结束三选一强化。连续通过五间房，失败后重新开始。","Generate seeded rooms and offer three upgrades after each. Clear five rooms in one run and reset on failure."},
    GameGenre {"潜行","Stealth","躲藏 视野 潜入 stealth sneak",
        "用视野范围和警觉值控制巡逻。绕过两条巡逻路线，在警报响起前取得目标并离开。","Model patrol vision and suspicion. Cross two patrol routes, recover the objective and leave before the alarm."},

    GameGenre {"战略模拟","Grand strategy","SLG 战略 地图 领地 4X",
        "在相邻区域扩张，平衡建设与补给。十回合内连接五块领地且库存不为负。","Expand across neighboring regions while balancing construction and supplies. Connect five territories in ten turns without a deficit."},
    GameGenre {"即时战略","Real-time strategy","RTS 即时 调度",
        "实时采集和排队生产工人。用两条采集线在两分钟内建成三个站点。","Gather resources and queue workers in real time. Use two supply lines to build three stations in two minutes."},
    GameGenre {"回合制战棋","Tactical RPG","回合制 战棋 网格 turn based tactics SRPG",
        "网格移动消耗行动点，地形改变代价。轮流操控三名角色，五回合内全部抵达出口。","Move three characters on a grid with terrain costs. Bring all three to the exit within five turns."},
    GameGenre {"塔防","Tower defense","TD 防守 波次 防御",
        "在路线旁布置减速与拦截设施，按波次分配升级点。守住五波，保留至少一点耐久。","Place slowing and interception towers along a path. Upgrade between five waves and retain at least one durability point."},
    GameGenre {"构筑牌组","Deck builder","卡牌构筑 牌组 deckbuilding",
        "每轮从三张卡中选一张加入牌库。三轮后用同一套牌连续完成两次组合。","Draft one of three cards per round. After three rounds, trigger two consecutive combos with the resulting deck."},
    GameGenre {"自动对战","Auto battler","自走棋 自动战斗 auto chess",
        "购买角色并调整阵型，再自动结算。用有限金币形成一种组合效果并赢得三轮。","Recruit characters and arrange formations before automatic resolution. Trigger a synergy and win three rounds on a budget."},
    GameGenre {"棋盘桌游","Board game","棋类 桌游 棋盘 棋子 board dice",
        "两名本地玩家轮流移动棋子或放置路障。先把三枚棋子送到终点的一方获胜。","Two local players alternate moving pieces or placing barriers. Win by bringing three pieces home first."},
    GameGenre {"资源物流","Logistics","运输 物流 工厂 流水线 factory automation",
        "连接采集、加工、配送三处站点，处理队列堵塞。两分钟内交付十件成品。","Link extraction, processing and delivery stations, managing queues. Deliver ten finished items in two minutes."},

    GameGenre {"城市建造","City builder","城市 城建 建筑 urban planning",
        "规划道路、住宅与公共设施。服务十户居民，同时让每户都能沿道路到达设施。","Lay roads, homes and services. Support ten households with a reachable service for each."},
    GameGenre {"种田农场","Farming","种植 农场 牧场 farm cozy",
        "按日播种、浇水和收获两种作物。七天内完成三笔不同订单。","Plant, water and harvest two crops across daily cycles. Fill three different orders in seven days."},
    GameGenre {"生活模拟","Life sim","生活 社交 日常 social simulation",
        "用每天三次行动安排工作、休息和交友。一周内交到两个朋友并保持精力。","Spend three actions a day on work, rest or socializing. Make two friends in a week while retaining energy."},
    GameGenre {"宠物养成","Pet care","宠物 养成 喂养 creature raising",
        "观察饥饿与心情，再选择喂食或互动。连续三天让两项状态都处于舒适区间。","Respond to hunger and mood with food or play. Keep both meters comfortable for three days."},
    GameGenre {"放置增量","Idle","挂机 放置 增量 点击 incremental clicker",
        "用点击积累资源，购买自动生产和倍率升级。达到一千点并验证暂停期间计时停止。","Collect resources, automate production and increase multipliers. Reach 1,000 points and verify that pausing freezes the clock."},
    GameGenre {"物理模拟","Physics sim","重力 物理 弹性 physics gravity",
        "控制弹力与重力推动小球。每局最多反弹三次，连续命中两个目标区。","Use gravity and bounce to guide a ball. Reach two target zones with at most three bounces per attempt."},
    GameGenre {"驾驶模拟","Driving sim","车辆 驾驶 停车 driving parking",
        "用加速、制动和转向控制惯性。依次驶过三道门并停在标线内。","Balance acceleration, braking and steering. Pass three gates in order and stop inside a marked bay."},
    GameGenre {"飞行模拟","Flight sim","飞行 航空 aircraft flying",
        "管理推力和惯性，规划穿环路线。在燃料耗尽前穿过六个环并返回起点。","Manage thrust and inertia to fly through six rings and return before fuel runs out."},

    GameGenre {"音乐节奏","Rhythm","节奏 音游 音乐 music beat",
        "按节拍判定提前、命中与延迟。在三十二拍中准确命中二十四拍，并支持静音。","Grade early, on-time and late input. Hit 24 of 32 beats on time and support muted play."},
    GameGenre {"派对","Party","聚会 多人 本地 party multiplayer",
        "两名本地玩家轮流挑战十秒小游戏，交换先手顺序。五局后按总分决胜。","Alternate two local players through ten-second minigames. Swap the starting player and compare scores after five rounds."},
    GameGenre {"三消","Match three","消除 宝石 匹配 match 3 match-3",
        "交换相邻图块，结算消除、下落和连锁。在十步内消除三十个图块。","Swap adjacent tiles, collapse matches and resolve cascades. Clear thirty tiles within ten moves."},
    GameGenre {"合成","Merge","合并 进化 叠加 merge",
        "将相同等级的物体合并，限制场上可用空间。在场地填满前合成六级物体。","Combine equal tiers in a limited space. Reach tier six before the board fills up."},
    GameGenre {"推箱子","Box puzzle","推箱子 仓库 sokoban crate",
        "每步只能推动一个箱子。把三个箱子送到标记点，并允许逐步撤销。","Push one box per move. Place three boxes on targets with step-by-step undo."},
    GameGenre {"迷宫","Maze","路径 寻路 迷宫 labyrinth",
        "生成带回路和死路的可解地图。找到钥匙并在六十秒内到达出口。","Generate a solvable maze with loops and dead ends. Find the key and exit within sixty seconds."},
    GameGenre {"文字益智","Word game","文字 拼字 成语 word puzzle",
        "从有限字符中按顺序组合词语。九十秒内完成五个不同词语，重复不计分。","Combine limited letters into words. Complete five distinct words in ninety seconds and reject duplicates."},
    GameGenre {"跑酷","Endless runner","跑酷 无尽 躲避 runner",
        "滚动速度逐渐提高，用跳跃避开两类障碍。连续前进五百米后结算。","Increase the scrolling speed and jump over two obstacle types. Finish an uninterrupted 500-metre run."},

    GameGenre {"竞速","Racing","竞速 赛车 漂移 race kart",
        "通过弯道时调整惯性，按顺序记录检查点。两圈内不得漏点，显示每圈用时。","Steer through bends with momentum. Record every checkpoint in order for two laps and display lap times."},
    GameGenre {"体育","Sports","运动 球类 体育 sport",
        "双方轮流发球与接球，依据接触时机决定落点。先得五分者获胜。","Alternate serves and returns, using contact timing to place the ball. Win by reaching five points first."},
    GameGenre {"足球","Football","足球 射门 soccer",
        "控制带球、传球和射门。完成两次传球后进球，限定时间为九十秒。","Dribble, pass and finish. Complete two passes and score within ninety seconds."},
    GameGenre {"篮球","Basketball","篮球 投篮 hoops",
        "按住蓄力后松开投篮，依据弧线和篮圈判定得分。五次投篮中命中三次。","Hold to charge and release to shoot. Use arc and rim collisions to score three baskets in five attempts."},
    GameGenre {"互动叙事","Interactive fiction","剧情 叙事 文字冒险 story narrative",
        "用三次选择记录角色关系和物品。让不同选择组合通往两个可复现的结局。","Track relationships and items through three choices. Produce two reproducible endings from different choices."},
    GameGenre {"视觉小说","Visual novel","对话 恋爱 乙女 galgame VN",
        "用人物立绘和分支对话表达角色动机。完成两段对话并依据好感值解锁结局。","Pair character portraits with branching dialogue. Complete two conversations and unlock an ending based on affinity."},
    GameGenre {"惊悚恐怖","Horror","悬疑 恐怖 惊悚 惊吓 thriller",
        "限制照明范围，用声光提示危险。收集三个线索并在灯光熄灭前返回安全区。","Limit visibility and signal danger with light and sound. Collect three clues and return before the light fades."},
    GameGenre {"推理侦探","Mystery","推理 侦探 探案 detective",
        "把线索与证词关联，允许检查矛盾。找到两处矛盾并提交可验证的结论。","Link evidence to statements. Identify two contradictions and submit a verifiable conclusion."},
    GameGenre {"第一人称射击","First-person shooter","FPS 射击 第一人称",
        "用第一人称视角跟踪移动色块，发出同色光点。在三十秒内点亮十个色块。","Track moving tiles from a first-person view. Light ten of them with matching colors in thirty seconds."},
    GameGenre {"第三人称射击","Third-person shooter","TPS 射击 第三人称",
        "让镜头跟随角色移动，用彩色光束激活不同高度的目标。按颜色顺序点亮五个目标。","Follow the player with the camera and activate five floating targets in color order."},
    GameGenre {"弹幕射击","Bullet hell","射击 弹幕 避弹 STG danmaku",
        "在规则变化的光点阵列中移动，穿过安全空隙。连续躲过三轮并拾取五颗星。","Move through changing patterns of light. Survive three waves while collecting five stars."},
    GameGenre {"双摇杆射击","Twin-stick shooter","双摇杆 射击 twin stick",
        "把移动和光束方向分配给独立输入。持续移动并在一分钟内依次激活八个信标。","Control movement and light direction independently. Keep moving while lighting eight beacons in one minute."},
    GameGenre {"多人竞技场","Battle arena","MOBA 多人竞技 推塔",
        "先用本地模拟角色分两队推进三条路线。在两分钟内让己方能量抵达对方基地。","Simulate two local teams across three lanes. Deliver energy to the opposing base within two minutes."},
    GameGenre {"大逃杀","Battle royale","大逃杀 生存竞技 缩圈",
        "逐渐缩小安全区域，加入五名本地模拟选手。躲开障碍并留到最后一轮。","Shrink the safe zone around five simulated rivals. Avoid hazards and stay inside until the last round."},
    GameGenre {"多人合作","Co-op","合作 双人 联机 cooperative coop",
        "给两名本地玩家分配互补能力。轮流开启机关，协作将三件物品送达终点。","Give two local players complementary abilities. Alternate switches to deliver three items together."},
    GameGenre {"解谜冒险","Puzzle adventure","解谜冒险 机关探险 escape room 密室",
        "探索三个相连房间，每间获得一条线索。组合线索打开出口并回到起点。","Explore three connected rooms. Combine one clue from each to open the exit and return home."},
    GameGenre {"益智教育","Educational","儿童 益智 教育 学习 数学 learning",
        "让玩家按数量或形状给物体分类。十次尝试中正确八次，出错时演示正确分类。","Sort objects by count or shape. Score eight out of ten and demonstrate the correct category on mistakes."},
    GameGenre {"虚拟现实","Virtual reality","VR 头显 沉浸式",
        "先用桌面模拟凝视与确认，固定地平线。依次选择五个空间目标，再单独验证头显适配。","Prototype gaze and confirm on desktop with a stable horizon. Select five spatial targets and verify headset support separately."},
    GameGenre {"增强现实","Augmented reality","AR 实景 叠加",
        "在模拟桌面上标记三个锚点，绕场景观察并收集对应图形。跟踪丢失后恢复锚点。","Mark three anchors on a simulated tabletop. Collect their shapes from different views and restore anchors after tracking loss."},
    GameGenre {"团体竞赛","Team challenge","团队 多人 团队竞赛 team competition",
        "两队轮流控制场地中的三个区域，每秒计分。先积累三十分的队伍获胜。","Two teams compete over three zones that award points each second. Reach thirty points first."},
];

// Cache the bundled strings once. They never point into a temporary JSON
// document, the project arena or the mutable marketplace search buffer.
struct GenreSpec {
    slug:Span, title:Span, controls:Span, en:Span, seconds:i64, target:i64,
}
root struct GenreCatalog {
    bytes:u8[>..], rows:GenreSpec[>..<], loaded:bool=false,
}
var genre_catalog=GenreCatalog {..};
let genre_metadata=[
    embed_file("../assets/game/genres/first.json"),
    embed_file("../assets/game/genres/middle.json"),
    embed_file("../assets/game/genres/last.json"),
];
fn genre_put(text:const u8[:]) -> Span {
    let span=Span {genre_catalog.bytes.len,text.len};
    genre_catalog.bytes.append(text);
    span
}
fn genre_text(s:Span) -> const u8[:] {
    genre_catalog.bytes[s.start..s.start+s.len]
}
fn genre_load() -> bool {
    if genre_catalog.loaded { return genre_catalog.rows.len==game_genres.len; }
    genre_catalog.loaded=true;
    for raw in genre_metadata {
        var nodes:json::Node[>..]=[];
        var decoded:u8[>..]=[];
        let root,err=json::parse(raw,nodes,decoded);
        if err.len>0 || !root { return false; }
        var item=root.first;
        var count=0;
        while item {
            let i=genre_catalog.rows.len;
            if i>=game_genres.len || count>=20 { return false; }
            let title=kar_json_field(item,"title");
            let controls=kar_json_field(item,"controls");
            let en=kar_json_field(item,"en");
            let seconds,a=json::as_i64(json::member(item,"seconds"));
            let target,b=json::as_i64(json::member(item,"target"));
            if !a || !b || seconds<10 || seconds>600 || target<=0 || title.len==0 || controls.len==0 || en.len==0 { return false; }
            var slug:u8[>..]=[];
            sanitize_branch_slug(game_genres[i].en,slug);
            genre_catalog.rows.push(GenreSpec {genre_put(slug),genre_put(title),genre_put(controls),genre_put(en),seconds,target});
            count++;
            item .= item.next;
        }
        if count!=20 { return false; }
    }
    genre_catalog.rows.len==game_genres.len
}

fn game_mode_count() -> i64 { game_template_ids.len+game_genres.len*2 }
fn game_mode_genre(mode:i64) -> i64 {
    if mode<game_template_ids.len || mode>=game_mode_count() { return -1; }
    (mode-game_template_ids.len)/2
}
fn game_mode_three(mode:i64) -> bool {
    mode==4 || (game_mode_genre(mode)>=0 && (mode-game_template_ids.len)%2==1)
}
fn game_mode_spec(mode:i64) -> GenreSpec {
    let i=game_mode_genre(mode);
    if i<0 || !genre_load() { return GenreSpec {..}; }
    genre_catalog.rows[i]
}
fn game_mode_id(mode:i64) -> u8[>..] {
    if mode>=0 && mode<game_template_ids.len { return str(game_template_ids[mode]); }
    let spec=game_mode_spec(mode);
    if spec.slug.len==0 { return str(""); }
    str(if game_mode_three(mode) { "3d-" } else { "2d-" },genre_text(spec.slug))
}
fn game_mode_config(mode:i64,zh:bool) -> u8[>..] {
    if mode>=0 && mode<game_modes.len { return str(game_modes[mode]); }
    let spec=game_mode_spec(mode);
    if spec.slug.len==0 { return str(""); }
    var data=str("{\n  \"mode\": ");
    json::format_string(data,game_mode_id(mode));
    data.append(",\n  \"title\": ");
    json::format_string(data,genre_text(spec.title));
    data.append(",\n  \"tagline\": ");
    let genre=game_mode_genre(mode);
    if game_mode_three(mode) && genre==9 {
        json::format_string(data,if zh { "左右移动，上下控制前后，按住空格起跳。看准落点，跳到第五个平台" }
            else { "Move left/right and steer in depth with Up/Down. Hold Space to jump. Land on the fifth platform." });
    } else if game_mode_three(mode) && genre==31 {
        json::format_string(data,if zh { "方向键控制横移和高度，按住空格减速。穿过六个星环，返回中央基地" }
            else { "Steer and change altitude with arrows. Hold Space to brake. Cross six rings and fly home." });
    } else { json::format_string(data,genre_text(if zh { spec.controls } else { spec.en })); }
    data.append(str(",\n  \"seconds\": ",spec.seconds,",\n  \"target\": ",spec.target,"\n}\n"));
    data
}

fn game_genre_match(i:i64,q:const u8[:]) -> bool {
    let g=game_genres[i];
    q.len==0 || str_contains_ci(g.zh,q) || str_contains_ci(g.en,q) || str_contains_ci(g.tags,q) ||
        (genre_load() && str_contains_ci(genre_text(genre_catalog.rows[i].slug),q))
}

fn genre_letter(ch:u8) -> bool {
    (ch>='a' && ch<='z') || (ch>='A' && ch<='Z')
}

// A short acronym must be a word: AR is a genre, not a match inside "card".
// Full Chinese labels may be embedded in an idea with no spaces.
fn genre_match_length(q:const u8[:],term:const u8[:]) -> i64 {
    if term.len==0 || !str_contains_ci(q,term) { return 0; }
    if !genre_letter(term[0]) || term.len>4 { return term.len; }
    for p in 0..q.len-term.len+1 {
        let end=p+term.len;
        if (p==0 || !genre_letter(q[p-1])) && (end==q.len || !genre_letter(q[end])) &&
            str_contains_ci(q[p..end],term) { return term.len; }
    }
    0
}

// Prefer the most specific match. For equal lengths the genre name wins
// over an alias. A custom hybrid still lists the other mechanics in its brief.
fn game_genre_rank(i:i64,q:const u8[:]) -> i64 {
    let g=game_genres[i];
    var best=genre_match_length(q,g.zh);
    let en=genre_match_length(q,g.en);
    if en>best { best=en; }
    if genre_load() {
        let slug=genre_match_length(q,genre_text(genre_catalog.rows[i].slug));
        if slug>best { best=slug; }
    }
    var rank=if best>0 { best*2+1 } else { 0 };
    var start=0;
    for j in 0..g.tags.len+1 {
        if j<g.tags.len && g.tags[j]!=' ' { continue; }
        let score=genre_match_length(q,g.tags[start..j])*2;
        if score>rank { rank=score; }
        start=j+1;
    }
    rank
}

fn game_genre_mode(i:i64,three:bool,q:const u8[:]) -> i64 {
    var choice=i;
    if choice<0 {
        var best=0;
        for j in game_genres.len {
            let rank=game_genre_rank(j,q);
            if rank>best { choice=j; best=rank; }
        }
        // A free-form idea with no recognised genre is the only fallback.
        if choice<0 { return if three { 4 } else { 0 }; }
    }
    if choice>=game_genres.len { return -1; }
    game_template_ids.len+choice*2+(if three { 1 } else { 0 })
}

fn game_genre_lan(g:i64) -> bool {
    g==11 || g==22 || g==33 || g==41 || g==52 || g==53 || g==54 || g==59
}

fn game_genre_brief(i:i64,three:bool,q:const u8[:],zh:bool) -> u8[>..] {
    let base=game_genre_mode(i,three,q);
    let genre=if i<0 { tr(zh,"自定义玩法","Custom concept") } else { tr(zh,game_genres[i].zh,game_genres[i].en) };
    let dim=if three { "3D" } else { "2D" };
    var doc=str("# ",dim," · ",genre,"\n\n",tr(zh,"可玩原型 · ","Playable prototype · "),game_template_name(base,zh),"\n\n",
        game_template_description(base,zh),"\n\n",tr(zh,"以下为下一步制作目标。","Goals for the next iteration"),"\n\n");
    if i<0 {
        doc.append(tr(zh,"玩家的创意\n\n    ","Player concept\n\n    "));
        json::format_string(doc,q);
        doc.append("\n\n");
    }
    doc.append(tr(zh,"## 核心机制与目标\n\n","## Mechanics and goals\n\n"));
    var suggestions=0;
    let primary=game_mode_genre(base);
    for n in 0..game_genres.len+1 {
        let j=if n==0 { primary } else { n-1 };
        if j<0 || (n>0 && (i>=0 || j==primary || game_genre_rank(j,q)==0)) { continue; }
        let g=game_genres[j];
        doc.append(str("- **",tr(zh,g.zh,g.en),"**  ",tr(zh,g.design_zh,g.design_en),"\n"));
        suggestions++;
        if suggestions==3 { break; }
    }
    if suggestions==0 {
        doc.append(tr(zh,"从创意中选择一个主要操作和一种反馈。把原型中的一次成功操作记作一点，让玩家在一分钟内连续成功五次。失败时显示进度并允许立即重试。\n",
            "Choose one core action and one feedback cue from the concept. Award a point per success and aim for five consecutive successes in a minute. Show progress on failure and allow immediate retries.\n"));
    } else if suggestions>1 {
        doc.append(tr(zh,"以第一项为主循环，把其余机制作为改变同一局结果的选择，共用一个结算条件。\n",
            "Use the first mechanic as the core loop. Make the others influence choices in the same round and share one end condition.\n"));
    }
    doc.append(tr(zh,"\n## 验证\n\n","\n## Verification\n\n"));
    doc.append(if game_mode_genre(base)>=0 {
        tr(zh,"按上方操作说明试玩，检查每次输入的反馈、目标进度和结束条件。","Follow the controls above. Verify feedback after each input, progress and the round objective.")
    } else if three {
        tr(zh,"检查转向、镜头遮挡、坡面碰撞与跳跃落点。","Check turning, camera occlusion, slope collisions and landing positions.")
    } else {
        tr(zh,"检查屏幕边界、按键与触控操作以及碰撞反馈。","Check screen boundaries, keyboard and touch input, and collision feedback.")
    });
    if game_genre_lan(primary) {
        doc.append(tr(zh,"两台 Mac 打开相同版本的项目，用「联机」创建并加入局域网房间。分别输入，核对双方的计分和结算，按 Esc 离开。"," Use two Macs on the same LAN with matching builds. Create a room, enter the invitation on the other Mac and compare scores and outcomes after both players act. Esc leaves the room."));
    }
    if three && primary>=0 {
        doc.append(tr(zh,"右键拖动镜头，滚轮缩放，双击右键复位。"," Right-drag to orbit, scroll to zoom and double right-click to reset."));
    }
    doc.append(tr(zh,"用固定输入分别演示成功和失败，核对目标计数与结算时机。暂停时冻结模拟，重开时恢复初始状态。最后运行 `python3 run.py --check` 并记录实测结果。\n",
        " Replay fixed inputs for a win and a loss. Check progress and the end condition. Pause must freeze simulation and restart must reset state. Run `python3 run.py --check` and record the results.\n"));
    doc
}

let GAME_GENRES_2D:i64= -2;
let GAME_GENRES_3D:i64= -3;
let GAME_GENRE_OPEN:i64=88500095;
let GAME_GENRE_FLAT:i64=88500096;
let GAME_GENRE_SPATIAL:i64=88500097;
let GAME_GENRE_CREATE:i64=88905200;
let GAME_GENRE_CUSTOM:i64=GAME_GENRE_CREATE+99;
let GAME_GENRE_END:i64=GAME_GENRE_CREATE+200;
fn game_genre_library() -> bool {
    market.filter==GAME_GENRES_2D || market.filter==GAME_GENRES_3D
}
fn game_genre_action(app:AppState&,act:i64,now:i64) -> bool {
    if app.top_view!=TopView.Customize || !game_genre_library() || app.customize_tab!=0 || market.managing ||
       market.adding || market.detail>=0 || shared_search_busy(app) || app.github_login_open || app.create_modal_open ||
       ed_search.composing || !str_eq(market.query,ed_search.text) { return false; }
    let three=market.filter==GAME_GENRES_3D;
    let choice=act-GAME_GENRE_CREATE-(if three { 100 } else { 0 });
    let q=str(trim_slice(market.query));
    let i=if choice==99 { -1 } else { choice };
    if choice==99 {
        if q.len==0 { return false; }
    } else if i<0 || i>=game_genres.len || !game_genre_match(i,q) { return false; }
    let brief=game_genre_brief(i,three,q,app.zh_locale);
    game_create(app,game_genre_mode(i,three,q),now,brief,market.game_preview.parent,i)
}
