namespace kgame;
import kgpui;
import gfx;
import std;
import math;

let SLASH_MENU: i64 = 9858;
let ACT_SLASH_ITEM: i64 = 4720;
let SLASH_ROW: i64 = 85500000;
let SLASH_AUTOMATE:i64=20;
let SLASH_CANVAS:i64=21;
let SLASH_RULE:i64=22;
let SLASH_ORCH:i64=23;
let SLASH_GAME:i64=24;
let SLASH_TOTAL:i64=SLASH_GAME+1;
let SLASH_MODEL_FIRST:i64=SLASH_TOTAL+SKILL_MAX_COUNT;
let SLASH_CAPACITY:i64=SLASH_MODEL_FIRST+MODEL_SLOT_COUNT;
// Reserve a separate action range. Extending 4720 through all packages
// would overlap the right-hand panel actions starting at 4800.
let ACT_SLASH_SKILL:i64=85501000;
let SLASH_DYNAMIC_COUNT:i64=SKILL_MAX_COUNT+MODEL_SLOT_COUNT;
let ACT_SLASH_SKILL_END:i64=ACT_SLASH_SKILL+1024*SLASH_DYNAMIC_COUNT;
let SLASH_LINE:f32=32;
let SLASH_INSET:f32=4;

struct SlashMenu {
    open: bool = false,
    owner: i64 = -1,
    worktree: i64 = -1,
    anchor: kgpui::Rect,
    motion: MenuMotion = MenuMotion { .. },
    above: bool = false,
    revision: i64 = -1,
    caret: i64 = -1,
    count: i64 = 0,
    cursor: i64 = 0,
    scroll: f32 = 0,
    rows:i64[SLASH_CAPACITY]=[0;SLASH_CAPACITY],
    packages:SkillEntry[SKILL_MAX_COUNT]=[SkillEntry {..};SKILL_MAX_COUNT],
    package_count:i64=0,
    package_action:i64=ACT_SLASH_SKILL,
}

var slash_menu = SlashMenu { .. };

// A CLI refresh can reorder slots while the user is navigating. Retain the
// exact ID and display label together until this menu closes.
struct SlashModel {
    slot:i64, id:Span, title:Span,
}
var slash_models:SlashModel[>..<]=[];
var slash_strings:u8[>..]=[];

fn slash_text(span:Span) -> const u8[:] {
    slash_strings[span.start..span.start+span.len]
}

fn slash_snapshot_models(app:AppState&) {
    slash_models.clear();
    slash_strings.clear();
    if session_running(app,slash_menu.owner) { return; }
    for slot in MODEL_SLOT_COUNT {
        let id=settings_model_id(app,slot);
        if id.len==0 { continue; }
        let b=model_slot_backend(slot);
        if !usable_model_id(app,b,id) { continue; }
        let title=model_label(app,b,id);
        let source=Span {slash_strings.len,id.len};
        slash_strings.append(id);
        slash_models.push(SlashModel {slot,source,Span {slash_strings.len,title.len}});
        slash_strings.append(title);
    }
}

fn slash_match_at(label:const u8[:],q:const u8[:]) -> i64 {
    if q.len==0 || q.len>label.len { return -1; }
    for i in 0..(label.len-q.len+1) {
        if str_contains_ci(label[i..i+q.len],q) { return i; }
    }
    -1
}

fn slash_cmd_name(slot: i64) -> const u8[:] {
    if slot == 0 { return "/plan"; }
    if slot == 1 { return "/multitask"; }
    if slot == 2 { return "/review"; }
    if slot == 3 { return "/diff"; }
    if slot == 4 { return "/check"; }
    if slot == 5 { return "/test"; }
    if slot == 6 { return "/sh"; }
    if slot == 7 { return "/read"; }
    if slot == 8 { return "/grep"; }
    if slot == 9 { return "/git"; }
    if slot == 10 { return "/help"; }
    if slot == 11 { return "/goal"; }
    if slot == 12 { return "/compact"; }
    if slot == 13 { return "/fork"; }
    if slot == 14 { return "/merge"; }
    if slot == 15 { return "/skills"; }
    if slot == 16 { return "/mcp"; }
    if slot == 17 { return "/search-chats"; }
    if slot == 19 { return "/add-plugin"; }
    if slot==SLASH_AUTOMATE { return "/automate"; }
    if slot==SLASH_CANVAS { return "/canvas"; }
    if slot==SLASH_RULE { return "/create-rule"; }
    if slot==SLASH_ORCH { return "/orch"; }
    if slot==SLASH_GAME { return "/game"; }
    "/web-errors"
}

fn slash_cmd_desc(slot: i64, zh: bool) -> const u8[:] {
    if slot == 0 { return tr(zh, "切换规划模式，先制定方案再编码", "Toggle plan mode before making edits"); }
    if slot == 1 { return tr(zh, "在独立工作树中并行运行多项任务", "Run multiple tasks in parallel worktrees"); }
    if slot == 2 { return tr(zh, "打开本地代码差异审查与行级批注", "Open Git diff review and inline notes"); }
    if slot == 3 { return tr(zh, "汇总当前工作树的已暂存与未暂存变更", "Summarize staged and unstaged Git changes"); }
    if slot == 4 { return tr(zh, "自动检测并运行项目构建与类型检查", "Auto-detect and run build & type check"); }
    if slot == 5 { return tr(zh, "运行当前游戏项目的本地测试", "Run the game project's local tests"); }
    if slot == 6 { return tr(zh, "在当前工作树执行本地 Shell 命令", "Run a local shell command in worktree"); }
    if slot == 7 { return tr(zh, "读取工作树内的文本文件内容", "Read a UTF-8 file from the worktree"); }
    if slot == 8 { return tr(zh, "在当前代码库中快速搜索文本", "Search code across the active repository"); }
    if slot == 9 { return tr(zh, "在当前工作树运行 Git 子命令", "Run any Git subcommand in worktree"); }
    if slot == 10 { return tr(zh, "查看全部内置纯 K 技能与斜杠命令", "Show all built-in skills and slash tools"); }
    if slot == 11 { return tr(zh, "设定目标并开始执行，后续对话保留该目标", "Start a task and keep the goal for follow-ups"); }
    if slot == 12 { return tr(zh, "压缩早期对话上下文，保留摘要释放窗口", "Compact earlier turns into a persistent summary"); }
    if slot == 13 { return tr(zh, "从指定回合分叉到独立工作树与模型", "Fork this conversation & tree into an isolated worktree"); }
    if slot == 14 { return tr(zh, "将当前工作树合并回主分支（支持 --squash/--cleanup）", "Merge active worktree into primary (--squash/--cleanup)"); }
    if slot == 15 { return tr(zh, "列出项目与全局发现的 SKILL.md 技能包", "List discovered project and global SKILL.md skills"); }
    if slot == 16 { return tr(zh, "检查并刷新游戏开发工具的 MCP 连接", "Inspect and refresh MCP connections to game development tools"); }
    if slot == 17 { return tr(zh, "跨项目搜索本地开发对话", "Search local development chats across projects"); }
    if slot==19 { return tr(zh,"为智能体添加游戏开发插件","Add game development plugins to this agent"); }
    if slot==SLASH_CANVAS { return tr(zh,"起草玩法设计或关卡方案","Draft a game mechanic or level design"); }
    if slot==SLASH_RULE { return tr(zh,"编辑当前工作区的持久规则","Edit persistent rules for this workspace"); }
    if slot==SLASH_ORCH { return tr(zh,"分配子任务，可用 --backend 和 --model 指定模型","Delegate a task with optional --backend and --model"); }
    if slot==SLASH_AUTOMATE { return tr(zh,"按计划或触发条件运行游戏回归测试、复现 Bug","Schedule or trigger game regression tests and bug reproduction"); }
    if slot==SLASH_GAME { return tr(zh,"从模板创建游戏，或设计自己的玩法","Create a game from a template or design your own gameplay"); }
    tr(zh, "采集内置浏览器 Console 报错、失败请求与 DOM 快照", "Collect browser console errors, failed network, and DOM")
}

fn slash_title(slot:i64,zh:bool=false) -> const u8[:] {
    let labels=["Plan","Multitask","Code Review","Diff","Check","Test","Shell","Read","Grep","Git",
        "Help","Goal","Compact","Fork","Merge","Skills","MCP","Search Chats","Web Errors",
        tr(zh,"游戏插件","Game Plugins"),tr(zh,"自动化测试","Automated Game Tests"),tr(zh,"游戏设计画布","Game Design Canvas"),
        "Create Rule","Orchestrate",tr(zh,"创建游戏","Create Game")];
    labels[slot]
}

fn slash_cmd_arg_hint(slot: i64, zh: bool) -> const u8[:] {
    if slot == 0 { return "⇧Tab"; }
    if slot == 6 { return tr(zh, "<命令>", "<cmd>"); }
    if slot == 7 { return tr(zh, "<路径>", "<path>"); }
    if slot == 8 { return tr(zh, "<关键词>", "<query>"); }
    if slot == 9 { return tr(zh, "<参数>", "<args>"); }
    if slot == 11 { return tr(zh, "<目标>", "<goal>"); }
    if slot == 13 { return tr(zh, "[回合]", "[turn]"); }
    if slot == 14 { return "[--squash]"; }
    if slot == 17 { return tr(zh, "<关键词>", "<query>"); }
    if slot==SLASH_ORCH { return tr(zh,"<任务>","<task>"); }
    ""
}

fn slash_needs_arg(slot: i64) -> bool {
    (slot >= 6 && slot <= 9) || slot == 11 || slot == 17 || slot==SLASH_ORCH
}

fn slash_navigation(slot:i64) -> i64 {
    if slot==19 || slot==SLASH_GAME { return ACT_NAV_CUSTOMIZE; }
    if slot==SLASH_AUTOMATE { return ACT_NAV_AUTOMATIONS; }
    0
}

fn slash_valid(app: AppState&) -> bool {
    let sid = slash_menu.owner;
    sid >= 0 && sid == app.composer_session && sid == model_owner(app) && app.active_editor_id == ED_COMPOSER &&
        app.active_worktree_id == slash_menu.worktree && !app.permission_menu_open && !app.model_menu_open &&
        !composer_menu.open && !mention_menu.open && !talk_input_locked() && !task_review_open(app, sid)
}

fn slash_close(app: AppState&, now: i64) {
    if !slash_menu.open { return; }
    slash_menu.open = false;
    let _ = menu_step(slash_menu.motion, false, now, app.reduced_motion);
}

// Active only when the entire composer draft is a single leading `/token`
// with no whitespace or newline yet and the caret is inside/at end of it.
fn slash_token_ok() -> bool {
    let text = ed_composer.text[..];
    if text.len == 0 || text.len > 257 || text[0] != '/' { return false; }
    if ed_composer.selection.anchor != ed_composer.selection.cursor || ed_composer.selection.cursor <= 0 { return false; }
    for i in 1..text.len {
        let c = text[i];
        if c <= 32 || c == '/' || c == '@' { return false; }
    }
    true
}

fn slash_snapshot_skills(app:AppState&) {
    // A delayed accessibility press from another menu must not select
    // the package that now happens to occupy that row.
    slash_menu.package_action+=SLASH_DYNAMIC_COUNT;
    if slash_menu.package_action>=ACT_SLASH_SKILL_END { slash_menu.package_action=ACT_SLASH_SKILL; }
    slash_menu.package_count=0;
    for i in min(app.skills.len,SKILL_MAX_COUNT) {
        let item=app.skills[i];
        if !composer_skill_available(app,item) { continue; }
        slash_menu.packages[slash_menu.package_count]=item;
        slash_menu.package_count++;
    }
}

fn slash_skill_current(app:AppState&,item:SkillEntry) -> bool {
    for sk in app.skills {
        if sk.path==item.path && sk.name==item.name && sk.scope==item.scope && composer_skill_available(app,sk) { return true; }
    }
    false
}

fn slash_filter(app:AppState&) {
    let text = ed_composer.text[..];
    let q = if text.len > 1 && text[0] == '/' { text[1..] } else { "" };
    slash_menu.count = 0;
    slash_menu.cursor = 0;
    let aliases = [
        "plan 规划 计划", "multitask parallel 多任务 并行", "review diff 审查 代码审查",
        "diff changes 差异 变更", "check build 构建 类型检查", "test 测试",
        "sh shell bash terminal 终端 命令", "read file cat 读取 文件",
        "grep search find 搜索 查找", "git branch status log", "help tools skills 帮助 技能",
        "goal objective budget 目标 预算", "compact summarize 压缩 上下文",
        "fork branch worktree 分叉 回合", "merge squash cherry-pick 合并 工作树",
        "skills skill.md 技能包", "mcp server tools 工具服务器",
        "search chats history transcript 搜索 历史对话", "web errors console dom network 浏览器 报错",
        "add plugin 游戏插件 市场 自定义","automations qa regression bug 自动化测试 回归测试 Bug 复现 定时任务",
        "canvas design level 游戏设计画布 玩法设计 关卡设计","create rule rules 规则 工作区规则","delegate worker 协作 编排 子任务",
        "game templates starter 创建游戏 游戏模板 游戏类型 自定义玩法"
    ];
    if q.len==0 {
        // Promote the goal and plugin actions, then show the other available
        // commands by display name. IDs remain stable across searches.
        let order=[11,19,SLASH_AUTOMATE,SLASH_CANVAS,SLASH_GAME,4,2,12,SLASH_RULE,3,13,9,8,10,16,14,1,SLASH_ORCH,0,7,17,6,15,5,18];
        for slot in order { slash_menu.rows[slash_menu.count]=slot; slash_menu.count++; }
        for i in slash_menu.package_count {
            slash_menu.rows[slash_menu.count]=SLASH_TOTAL+i;
            slash_menu.count++;
        }
        return;
    }
    // Prefer exact names, then prefixes before substring and translated
    // aliases. A partial match from a previous query must not steal Enter.
    for rank in 0..3 {
        for index in 0..SLASH_TOTAL+slash_menu.package_count {
            // Keep Goal pinned for /g as well as /, without renumbering
            // command actions or moving an exact match behind a prefix.
            let slot=if index==0 { 11 } else if index<=11 { index-1 } else { index };
            let installed=slot>=SLASH_TOTAL;
            let name=if installed { app.txt(slash_menu.packages[slot-SLASH_TOTAL].name) } else { slash_cmd_name(slot)[1..] };
            let prefix=name.len>=q.len && str_contains_ci(name[..q.len],q);
            let tier=if prefix { if name.len==q.len { 0 } else { 1 } } else { 2 };
            if rank!=tier { continue; }
            if !prefix && !str_contains_ci(name,q) {
                let alias=if installed { app.txt(slash_menu.packages[slot-SLASH_TOTAL].desc) } else { aliases[slot] };
                if !str_contains_ci(alias,q) && (installed || !str_contains_ci(slash_title(slot),q)) { continue; }
            }
            slash_menu.rows[slash_menu.count]=slot;
            slash_menu.count++;
        }
        for i in slash_models.len {
            let model=slash_models[i];
            let title=slash_text(model.title);
            let id=slash_text(model.id);
            let at=slash_match_at(title,q);
            let raw=slash_match_at(id,q);
            if at<0 && raw<0 { continue; }
            let tier=if (at==0 && title.len==q.len) || (raw==0 && id.len==q.len) { 0 }
                else if at==0 || raw==0 { 1 } else { 2 };
            if rank!=tier { continue; }
            slash_menu.rows[slash_menu.count]=SLASH_MODEL_FIRST+i;
            slash_menu.count++;
        }
    }
    if slash_menu.count == 0 { slash_menu.scroll = 0; }
}

fn slash_bounds(app: AppState&) -> kgpui::Rect {
    let a = slash_menu.anchor;
    let above = max(0.0, a.y - 16.0);
    let below = max(0.0, app.viewport_h - a.y - a.h - 16.0);
    let desired: f32 = min(320.0, 2*SLASH_INSET + SLASH_LINE * max(1, slash_menu.count));
    let up = if slash_menu.above { above >= desired || above >= below } else { below < desired && above > below };
    let h = min(desired, if up { above } else { below });
    let w = min(a.w, max(0.0, app.viewport_w - 16.0));
    let x = clamp(a.x, 8.0, max(8.0, app.viewport_w - w - 8.0));
    kgpui::Rect { x, if up { a.y - h - 8.0 } else { a.y + a.h + 8.0 }, w, h }
}

fn slash_reveal(h: f32) {
    let list_h = max(0.0, h - 2*SLASH_INSET);
    let y: f32 = slash_menu.cursor * SLASH_LINE;
    let first = max(0.0, y + SLASH_LINE - list_h);
    slash_menu.scroll = clamp(slash_menu.scroll, min(y, first), y);
    slash_menu.scroll = min(slash_menu.scroll, max(0.0, slash_menu.count * SLASH_LINE - list_h));
}

fn slash_sync(app: AppState&, now: i64) -> bool {
    if !slash_valid(app) { slash_close(app, now); return true; }
    if ed_composer.composing { return false; }
    if slash_menu.revision != ed_composer.revision || slash_menu.caret != ed_composer.selection.cursor {
        if !slash_token_ok() { slash_close(app, now); return true; }
        slash_menu.revision = ed_composer.revision;
        slash_menu.caret = ed_composer.selection.cursor;
        slash_filter(app);
        slash_reveal(slash_bounds(app).h);
        return true;
    }
    false
}

fn slash_show(app: AppState&, now: i64) -> bool {
    let sid = model_owner(app);
    if sid < 0 || sid != app.composer_session || app.active_editor_id != ED_COMPOSER ||
        ed_composer.composing || talk_input_locked() || task_review_open(app, sid) { return false; }
    if !slash_token_ok() { return false; }
    close_popovers(app);
    slash_menu.open = true;
    slash_menu.owner = sid;
    slash_menu.worktree = app.active_worktree_id;
    slash_menu.above = false;
    for m in app.messages {
        if m.session_id == sid { slash_menu.above = true; break; }
    }
    slash_menu.revision = ed_composer.revision;
    slash_menu.caret = ed_composer.selection.cursor;
    slash_menu.scroll = 0;
    slash_menu.count = 0;
    slash_snapshot_skills(app);
    slash_snapshot_models(app);
    slash_filter(app);
    let _ = menu_step(slash_menu.motion, true, now, app.reduced_motion);
    true
}

fn slash_tick(app: AppState&, now: i64) -> bool {
    if !slash_menu.open && slash_menu.motion.value <= 0.001 && !slash_menu.motion.opened { return false; }
    var dirty = false;
    if slash_menu.open && slash_sync(app, now) { dirty = true; }
    let old = slash_menu.motion.value;
    let moving = menu_step(slash_menu.motion, slash_menu.open, now, app.reduced_motion);
    dirty || moving || old != slash_menu.motion.value
}

fn slash_open_local(app:AppState&,slot:i64,now:i64) -> bool {
    if slot==SLASH_CANVAS { return canvas_begin(app,now); }
    if slot!=SLASH_RULE || active_worktree_dir(app).len==0 { return false; }
    if app.top_view!=TopView.Customize && customize_dispatch(app,ACT_NAV_CUSTOMIZE,now)!=0 { return false; }
    customize_select_tab(app,4);
    true
}

// Returns 0 when handled locally, -1 when ignored, or a positive action ID to forward cleanly inside handle_action.
fn slash_choose_dispatch(app: AppState&, row: i64, autocomplete_only: bool, now: i64) -> i64 {
    if !slash_menu.open || ed_composer.composing || row < 0 || row >= slash_menu.count { return -1; }
    if !slash_valid(app) || !slash_token_ok() || slash_menu.revision!=ed_composer.revision {
        slash_close(app,now);
        return -1;
    }
    let slot = slash_menu.rows[row];
    if slot>=SLASH_MODEL_FIRST {
        let model=slash_models[slot-SLASH_MODEL_FIRST];
        let b=model_slot_backend(model.slot);
        let id=slash_text(model.id);
        if settings_model_id(app,model.slot)!=id || !usable_model_id(app,b,id) || session_running(app,slash_menu.owner) {
            slash_close(app,now);
            return -1;
        }
        if !choose_model(app,slash_menu.owner,b,id,now) { return -1; }
        editor_set(ED_COMPOSER,"");
        return 0;
    }
    if slot>=SLASH_TOTAL {
        let skill=slash_menu.packages[slot-SLASH_TOTAL];
        slash_close(app,now);
        if !slash_skill_current(app,skill) { return -1; }
        editor_set(ED_COMPOSER,str("/skill ",app.txt(skill.name)));
        return 0;
    }
    if slot==SLASH_CANVAS || slot==SLASH_RULE {
        if !slash_open_local(app,slot,now) { return -1; }
        editor_set(ED_COMPOSER,"");
        return 0;
    }
    let cmd = slash_cmd_name(slot);
    let navigation=slash_navigation(slot);
    if navigation>0 {
        editor_set(ED_COMPOSER,"");
        slash_close(app,now);
        return navigation;
    }
    if slot==11 {
        let si=find_session_idx(app,app.composer_session);
        if si>=0 && app.sessions[si].draft_mode==DraftMode.Goal {
            editor_set(ED_COMPOSER,"");
            slash_close(app,now);
            return 0;
        }
        // Keep an existing read-only mode in force for typed goal requests.
        if si>=0 && app.sessions[si].draft_mode==DraftMode.Normal && !active_plan(app.sessions[si]) &&
           !app.sessions[si].multitask && !app.sessions[si].canvas_pending && !session_running(app,app.composer_session) {
            editor_set(ED_COMPOSER,"");
            slash_close(app,now);
            return ACT_GOAL_MODE;
        }
    }
    if slash_needs_arg(slot) || autocomplete_only {
        let replacement: u8[>..] = if slash_needs_arg(slot) { str(cmd, " ") } else { str(cmd) };
        editor_set(ED_COMPOSER, replacement);
        slash_close(app, now);
        return 0;
    }
    slash_close(app, now);
    if (slot==0 || slot==1) && session_running(app,app.composer_session) { return 0; }
    if slot == 0 {
        editor_set(ED_COMPOSER, "");
        return ACT_PLAN_MODE;
    }
    if slot == 1 {
        editor_set(ED_COMPOSER, "");
        let si = find_session_idx(app, app.composer_session);
        return if si >= 0 && app.sessions[si].multitask { ACT_TASK_EXIT } else { ACT_MULTITASK };
    }
    if slot == 2 {
        editor_set(ED_COMPOSER, "");
        return REVIEW_ALL;
    }
    editor_set(ED_COMPOSER, cmd);
    if session_running(app, app.composer_session) { return 0; }
    ACT_SEND_CHAT
}

fn slash_choose(app: AppState&, row: i64, autocomplete_only: bool, now: i64) -> bool {
    let next = slash_choose_dispatch(app, row, autocomplete_only, now);
    if next <= 0 { return next == 0; }
    handle_action(app, next, now)
}

fn slash_dispatch(app: AppState&, act: i64, now: i64) -> i64 {
    let model_action=slash_menu.package_action+SKILL_MAX_COUNT;
    let slot=if act>=model_action && act<model_action+slash_models.len { SLASH_MODEL_FIRST+(act-model_action) }
        else if act>=slash_menu.package_action && act<slash_menu.package_action+slash_menu.package_count { SLASH_TOTAL+(act-slash_menu.package_action) }
        else if act>=ACT_SLASH_ITEM && act<ACT_SLASH_ITEM+SLASH_TOTAL { act-ACT_SLASH_ITEM } else { return -1; };
    for i in 0..slash_menu.count {
        if slash_menu.rows[i] == slot { return slash_choose_dispatch(app, i, false, now); }
    }
    -1
}

fn slash_hit(tree: kgpui::Tree&, x: f32, y: f32) -> i64 {
    if !hit_element_bounds(tree, SLASH_MENU, x, y) { return -1; }
    let clip = element_rect(tree, SLASH_MENU);
    if y < clip.y + SLASH_INSET || y >= clip.y + clip.h - 4.0 { return -1; }
    for i in 0..slash_menu.count {
        if hit_element_bounds(tree, SLASH_ROW + slash_menu.rows[i], x, y) { return i; }
    }
    -1
}

fn slash_consume(app: AppState&, tree: kgpui::Tree&, events: const gfx::Event[:], now: i64) -> i64 {
    if !slash_menu.open { return 0; }
    let _ = slash_sync(app, now);
    var at = 0;
    while at < events.len && slash_menu.open {
        let e = events[at];
        at++;
        if e.kind == gfx::EVENT_FOCUS_LOST {
            let _ = editor_edit_events(ED_COMPOSER, [e]);
            slash_close(app, now);
            break;
        }
        if e.kind == gfx::EVENT_MOUSE_BUTTON && e.down {
            if !hit_element_bounds(tree, SLASH_MENU, e.x, e.y) {
                slash_close(app, now);
                if e.button == gfx::MOUSE_LEFT {
                    let _ = text_pointer(app, tree, ED_COMPOSER, ed_composer, tl_composer, e.x, e.y, max(1, e.clicks), (e.mods & gfx::MOD_SHIFT) != 0);
                }
            } else if e.button == gfx::MOUSE_LEFT && (e.mods & gfx::MOD_CTRL) == 0 {
                let row = slash_hit(tree, e.x, e.y);
                if row >= 0 { let _ = slash_choose(app, row, false, now); }
            }
            continue;
        }
        if e.kind == gfx::EVENT_MOUSE_MOTION {
            let row = slash_hit(tree, e.x, e.y);
            if row >= 0 { slash_menu.cursor = row; }
            continue;
        }
        if e.kind == gfx::EVENT_MOUSE_WHEEL && e.y != 0 {
            let list_h = max(0.0, slash_bounds(app).h - 2*SLASH_INSET);
            let limit = max(0.0, slash_menu.count * SLASH_LINE - list_h);
            slash_menu.scroll = clamp(slash_menu.scroll - SLASH_LINE * e.y, 0.0, limit);
            if slash_menu.count>0 {
                let first=(slash_menu.scroll/SLASH_LINE) as! i64;
                let last=min(slash_menu.count-1,((slash_menu.scroll+list_h)/SLASH_LINE) as! i64-1);
                slash_menu.cursor=clamp(slash_menu.cursor,first,max(first,last));
            }
            continue;
        }
        if e.kind == gfx::EVENT_KEY && e.down && !ed_composer.composing {
            let sc = e.scancode;
            if sc == gfx::scancode("Escape") { slash_close(app, now); break; }
            if sc==gfx::scancode("Tab") && (e.mods & gfx::MOD_SHIFT)!=0 {
                slash_close(app,now);
                if !e.repeat { let _=handle_action(app,ACT_PLAN_MODE,now); }
                break;
            }
            let n = slash_menu.count;
            if n > 0 && (sc == gfx::scancode("Up") || sc == gfx::scancode("Down")) {
                slash_menu.cursor = (slash_menu.cursor + n + (if sc == gfx::scancode("Up") { -1 } else { 1 })) % n;
                slash_reveal(slash_bounds(app).h);
                continue;
            }
            if n > 0 && sc == gfx::scancode("Tab") && (e.mods & gfx::MOD_SHIFT) == 0 {
                if !e.repeat { let _ = slash_choose(app, slash_menu.cursor, true, now); }
                break;
            }
            if n > 0 && (sc == gfx::scancode("Return") || sc == gfx::scancode("KP Enter")) && (e.mods & gfx::MOD_SHIFT) == 0 {
                if !e.repeat { let _ = slash_choose(app, slash_menu.cursor, false, now); }
                break;
            }
        }
        if (e.kind == gfx::EVENT_KEY && e.down) || e.kind == gfx::EVENT_TEXT {
            let first = at - 1;
            if e.kind == gfx::EVENT_TEXT { while at < events.len && events[at].kind == gfx::EVENT_TEXT { at++; } }
            let _ = editor_edit_events(ED_COMPOSER, events[first..at]);
            let _ = slash_sync(app, now);
        }
    }
    at
}

fn slash_events(app: AppState&, tree: kgpui::Tree&, events: const gfx::Event[:], now: i64) -> bool {
    slash_consume(app,tree,events,now)>0
}

fn slash_label(ui:kgpui::Elements&,row:i64,title:const u8[:],th:Theme) {
    let text=ed_composer.text[..];
    let q=if text.len>1 && text[0]=='/' { text[1..] } else { "" };
    let at=slash_match_at(title,q);
    if at<0 {
        let _=el_label_grow(ui,row,title,14,th.ink_primary,418);
        return;
    }
    let _=ui.container(row,kgpui::div(uid()).flex_row().items_center().flex_1().min_w(0).overflow_hidden()) { u,parts =>
        if at>0 { let _=el_nowrap(u,parts,title[..at],14,th.ink_primary,418); }
        let _=el_nowrap(u,parts,title[at..at+q.len],14,goal_token_color(th),418);
        if at+q.len<title.len { let _=el_label_grow(u,parts,title[at+q.len..],14,th.ink_primary,418); }
    };
}

fn build_slash_menu(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme) {
    if (!slash_menu.open && slash_menu.motion.value <= 0.001) || !slash_valid(app) { return; }
    if slash_menu.open { let _ = slash_sync(app, app.motion.now_ms); }
    let b = slash_bounds(app);
    if b.w < 120.0 || b.h < 40.0 { return; }
    let p = slash_menu.motion.value;
    let focus = if th.dark { c_rgb(0x303030) } else { th.bg_hover };
    var menu = kgpui::div(SLASH_MENU).absolute().left(b.x).top(b.y).w(b.w).h(b.h)
        .flex_col().rounded(12).bg(th.popover).border_1().border_color(if th.dark { c_rgb(0x393939) } else { th.border })
        .opacity(p).centered_scale(if app.reduced_motion { 1.0 } else { 0.98 + 0.02 * p })
        .track_pointer().accessible(kgpui::Role.ListBox);
    menu.paint_only = !slash_menu.open;
    let _ = ui.container(parent, menu, "Skills & Commands") { u, box =>
        picker_shadow(u,box,th);
        // Keep the scroll gutter clear of both the highlight and hit area.
        let list_w = b.w - 2*SLASH_INSET - (if slash_menu.count*SLASH_LINE>b.h-2*SLASH_INSET { 8.0 } else { 0.0 });
        let list_h = max(12.0, b.h - 2*SLASH_INSET);
        slash_menu.scroll=clamp(slash_menu.scroll,0.0,max(0.0,slash_menu.count*SLASH_LINE-list_h));
        let _ = u.container(box, kgpui::div(uid()).absolute().left(SLASH_INSET).top(SLASH_INSET).w(list_w).h(list_h).overflow_hidden()) { v, list =>
            if slash_menu.count == 0 {
                let _ = v.container(list, kgpui::div(uid()).flex_row().items_center().w_full().h(SLASH_LINE).px(8)) { a, line =>
                    let _ = el_label_grow(a, line, tr(app.zh_locale, "没有匹配的技能、命令或模型", "No matching skills, commands or models"), 13, th.ink_muted);
                };
            } else {
                for i in 0..slash_menu.count {
                    let y: f32 = i * SLASH_LINE - slash_menu.scroll;
                    if y + SLASH_LINE <= 0 || y >= list_h { continue; }
                    let slot = slash_menu.rows[i];
                    let sel = i == slash_menu.cursor;
                    let model=slot>=SLASH_MODEL_FIRST;
                    let installed=slot>=SLASH_TOTAL && !model;
                    let item=if installed { slash_menu.packages[slot-SLASH_TOTAL] } else { SkillEntry {..} };
                    let title=if model { slash_text(slash_models[slot-SLASH_MODEL_FIRST].title) }
                        else if installed { app.txt(item.name) } else { slash_title(slot,app.zh_locale) };
                    let ax=if model { str("Select model: ",title," · ",backend_name(model_slot_backend(slash_models[slot-SLASH_MODEL_FIRST].slot))) }
                        else if installed { str("Skill: /skill ",title) } else { str("Skill: ",slash_cmd_name(slot)) };
                    let action=if installed || model { slash_menu.package_action+(slot-SLASH_TOTAL) } else { ACT_SLASH_ITEM+slot };
                    var row_el = kgpui::div(SLASH_ROW + slot).absolute().left(0).top(y).w(list_w).h(SLASH_LINE)
                        .flex_row().items_center().min_w(0).gap(7).px(7).rounded(6).overflow_hidden()
                        .bg(if sel { focus } else { rgba(0, 0, 0, 0) }).pressed(th.bg_active)
                        .accessible(kgpui::Role.ListBoxOption).aria_selected(sel)
                        .aria_position_in_set(i + 1).aria_size_of_set(slash_menu.count);
                    if slash_menu.open { row_el = row_el.on_click(action,false); }
                    let _ = v.container(list, row_el, ax) { a, row =>
                        let icon=if model { provider_icon(backend_to_provider(model_slot_backend(slash_models[slot-SLASH_MODEL_FIRST].slot))) }
                            else if slot==19 || installed { ICON_MODEL_CUBE } else { ICON_PROJECT_BOX };
                        let _=el_icon(a,row,icon,14,if slot==19 || installed { th.ink_faint } else { th.ink_primary });
                        slash_label(a,row,title,th);
                    };
                }
            }
        };
    };
}
