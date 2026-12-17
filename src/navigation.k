namespace kgame;
import std;
import os;
import kgpui;
import src.settings;
import src.jump_palette;

// Pure Grok Command Palette & Quick Open navigation.
// A palette row points at a stable domain action; never use display rank as an ID.
enum Picker { All, Files, Jump, Settings, Mention, ReviewRecipient }
struct PickRow { action: i64, score: i64, icon: i64, label: Span, detail: Span }
let ACT_QUICK_OPEN: i64 = 380;
let ACT_JUMP: i64 = 381;
let ACT_MENTION: i64 = 382;
let ACT_PICK_PREV: i64 = 383;
let ACT_PICK_NEXT: i64 = 384;
let ACT_PICK_ROW: i64 = 400;
let ACT_PANE_AGENT: i64 = 610;
let ACT_INDEX_FILE: i64 = 20000000;

fn index_path(app: AppState&, sp: Span) -> const u8[:] {
    app.index_bytes[sp.start..sp.start + sp.len]
}

fn index_reset(app: AppState&) {
    app.index_bytes.clear();
    app.index_dirs.clear();
    app.index_files.clear();
    app.index_dirs.push(arena_empty());
    app.index_next = 0;
    app.index_owner = app.active_worktree_id;
}

fn index_name_ok(name: const u8[:]) -> bool {
    name.len > 0 && !str_eq(name,".") && !str_eq(name,"..") && !str_eq(name,".git") &&
        !str_eq(name,".kar-desktop-chats") && !str_eq(name,".DS_Store") &&
        !is_hidden_personal_file(name) && kgpui::valid_utf8(name)
}

fn index_dir_ok(name: const u8[:]) -> bool {
    !str_eq(name,"target") && !str_eq(name,"node_modules") && !str_eq(name,".venv") &&
        !str_eq(name,"__pycache__") && !str_eq(name,".cache")
}

// Visit a few directories at a time, off the input path.
fn index_step(app: AppState&) -> bool {
    if app.index_owner != app.active_worktree_id || app.index_next >= app.index_dirs.len { return false; }
    let deadline = clock_ns() + 3000000;
    let root = str(active_worktree_dir(app));
    while app.index_next < app.index_dirs.len {
        let parent = str(index_path(app, app.index_dirs[app.index_next]));
        app.index_next++;
        var names: u8[>..] = [];
        if list_dir(str(root, "/", parent), names) {
            var start = 0;
            for i in names.len {
                if names[i] != '\n' { continue; }
                let name = names[start..i];
                start = i + 1;
                if !index_name_ok(name) { continue; }
                let path = str(parent, name);
                let kind = stat_kind(str(root, "/", path), false);
                if kind == 2 {
                    if !index_dir_ok(name) { continue; }
                    app.index_dirs.push(Span { app.index_bytes.len, path.len + 1 });
                    app.index_bytes.append(path);
                    app.index_bytes.push('/');
                } else if kind == 1 {
                    app.index_files.push(Span { app.index_bytes.len, path.len });
                    app.index_bytes.append(path);
                }
            }
        }
        if clock_ns() >= deadline { break; }
    }
    true
}

fn picker_text(app: AppState&, sp: Span) -> const u8[:] {
    app.pick_bytes[sp.start..sp.start + sp.len]
}

fn pick_store(app: AppState&, s: const u8[:]) -> Span {
    let n = app.pick_bytes.len;
    app.pick_bytes.append(s);
    Span { n, s.len }
}

// Prefer a complete name, then a prefix, then fragments across path segments.
fn pick_score(q: const u8[:], name: const u8[:], detail: const u8[:]) -> i64 {
    if q.len == 0 { return 0; }
    if str_contains_ci(name, q) {
        if name.len == q.len { return 100; }
        if str_contains_ci(name[..q.len], q) { return 80; }
        return 60;
    }
    var start = 0;
    for i in 0..q.len + 1 {
        if i < q.len && q[i] != ' ' && q[i] != '/' { continue; }
        let word = q[start..i];
        start = i + 1;
        if !str_contains_ci(name, word) && !str_contains_ci(detail, word) { return -1; }
    }
    35
}

fn offer_pick(app: AppState&, q: const u8[:], name: const u8[:], detail: const u8[:], icon: i64, action: i64, bonus: i64 = 0) {
    let match_score = pick_score(q, name, detail);
    if match_score < 0 { return; }
    let score = match_score + bonus;
    app.pick_rows.push(PickRow { action, score, icon, pick_store(app,name), pick_store(app,detail) });
}

fn settings_query(text:const u8[:]) -> u8[>..] {
    var q:u8[>..]=[];
    var gap=false;
    for i in text.len {
        let b=text[i];
        let chord=b=='/' && (text.len==1 || (i>=3 && text[i-3..i]=="⌘"));
        if !chord && (b<=' ' || b=='/' || b=='-' || b=='_' || b==':' || b=='+' || b=='&') {
            gap=q.len>0;
            continue;
        }
        if gap { q.push(' '); gap=false; }
        q.push(b);
    }
    q
}

fn settings_ascii_token(word:const u8[:]) -> bool {
    if word.len==0 { return false; }
    for b in word { if b>=128 { return false; } }
    true
}

fn settings_alnum(b:u8) -> bool {
    (b>='0' && b<='9') || (b>='A' && b<='Z') || (b>='a' && b<='z')
}

fn settings_has_word(hay:const u8[:], word:const u8[:]) -> bool {
    if word.len==0 || word.len>hay.len { return false; }
    if !settings_ascii_token(word) { return str_contains_ci(hay,word); }
    for i in 0..(hay.len-word.len+1) {
        var ok=true;
        for j in word.len {
            var a=hay[i+j];
            var b=word[j];
            if a>='A' && a<='Z' { a+=32; }
            if b>='A' && b<='Z' { b+=32; }
            if a!=b { ok=false; break; }
        }
        if !ok { continue; }
        let before=i==0 || !settings_alnum(hay[i-1]);
        let after=i+word.len==hay.len || !settings_alnum(hay[i+word.len]);
        if before && after { return true; }
    }
    false
}

fn settings_score(q:const u8[:], cn:const u8[:], en:const u8[:], aliases:const u8[:],
                  body:const u8[:], context:const u8[:]) -> i64 {
    if q.len==0 { return 0; }
    for label in [cn,en] {
        if !str_contains_ci(label,q) { continue; }
        if q.len==label.len { return 105; }
        if str_contains_ci(label[..q.len],q) { return 88; }
        return 76;
    }
    if str_contains_ci(aliases,q) { return 82; }
    var hit=false;
    var descriptive=false;
    var start=0;
    for i in 0..q.len+1 {
        if i<q.len && q[i]!=' ' { continue; }
        let word=q[start..i];
        start=i+1;
        if word.len==0 { continue; }
        if settings_has_word(cn,word) || settings_has_word(en,word) || settings_has_word(aliases,word) { hit=true; }
        else if settings_has_word(body,word) { hit=true; descriptive=true; }
        else if !settings_has_word(context,word) { return -1; }
    }
    if !hit { return -1; }
    if descriptive { 32 } else { 63 }
}

fn settings_offer(app:AppState&, q:const u8[:], page:SettingsPage, id:i64, cn:const u8[:], en:const u8[:],
                  aliases:const u8[:], body:const u8[:]="", detail:const u8[:]="") {
    let zh=app.zh_locale;
    let section=id==page.id;
    let context=str("settings 设置 ",page.cn," ",page.en," ",page.aliases);
    let score=settings_score(q,cn,en,aliases,body,context);
    if score<0 { return; }
    let label=tr(zh,cn,en);
    let title=tr(zh,page.cn,page.en);
    let narrow=app.viewport_w<460;
    let breadcrumb=if section || narrow { str(label) } else { str(title," › ",label) };
    let hint=if narrow { "" } else if section {
        if app.picker==Picker.Settings { settings_group(zh,page.group) } else { tr(zh,"设置","Settings") }
    } else { detail };
    let priority=if q.len==0 || !section || score<76 { 0 } else { 9 };
    offer_pick(app,"",breadcrumb,hint,page.icon,id,score+priority);
}

fn settings_results(app:AppState&, query:const u8[:]) {
    let q=settings_query(query);
    if query.len>0 && q.len==0 { return; }
    let zh=app.zh_locale;
    let shortcuts=app.picker==Picker.Settings || str_contains_ci(q,"shortcut") || str_contains_ci(q,"keybind") ||
        str_contains_ci(q,"keyboard") || str_contains_ci(q,"快捷键");
    for page in settings_pages {
        let group=str(settings_group(true,page.group)," ",settings_group(false,page.group));
        settings_offer(app,q,page,page.id,page.cn,page.en,page.aliases,group);
        if q.len==0 { continue; }
        for row in settings_rows {
            if settings_target_page(row.id)!=page.id { continue; }
            let desc=str(setting_description(row,true,app.submit_with_mod)," ",setting_description(row,false,app.submit_with_mod));
            let state=if page.id==SET_VOICE { "" }
                else if setting_enabled(app,row.action) { tr(zh,"开","On") } else { tr(zh,"关","Off") };
            settings_offer(app,q,page,row.id,row.cn,row.en,str(row.aliases," ",row.ax),desc,state);
        }
        if page.id==SET_GENERAL {
            // Scoped settings search reveals the account card without invoking
            // sign-in, refresh or sign-out. The global palette has live commands.
            if app.picker==Picker.Settings {
                settings_offer(app,q,page,SET_GENERAL+1,"GitHub 账号","GitHub Account",
                    "profile local mac 账号与本地环境 Account & Environment 账户 使用 GitHub 登录 退出登录 刷新资料 sign in with GitHub sign out login logout refresh");
            } else {
                settings_offer(app,q,page,SET_GENERAL+1,"账号与本地环境","Account & Environment","profile local mac 账号");
            }
            settings_offer(app,q,page,SET_GENERAL+2,"本地会话目录","Local Session Storage","folder path location 位置 路径");
            settings_offer(app,q,page,SET_GENERAL+3,"已打开项目与工作树","Projects & Worktrees","repository repositories 仓库");
        }
        if page.id==SET_KEYS && shortcuts {
            for i in settings_keys.len {
                let key=settings_keys[i];
                let combo=settings_key(key,app.submit_with_mod);
                let chord=settings_query(combo);
                settings_offer(app,q,page,SET_KEYS+1+i,key.cn,key.en,chord,"",combo);
            }
        }
        if page.id==SET_EDITOR {
            settings_offer(app,q,page,SET_EDITOR+3,"打开终端","Open Terminal","running shells zsh 运行中 终端");
        }
        if page.id==SET_MODELS {
            let b=settings_backend(app);
            if settings_visible_field(b,SET_MODELS+1) {
                settings_offer(app,q,page,SET_MODELS+1,"API 密钥","API Key","api key apikey token 密钥");
            }
            settings_offer(app,q,page,SET_MODELS+2,"默认模型","Default Model","model id 模型名称");
            if settings_visible_field(b,SET_MODELS+3) {
                settings_offer(app,q,page,SET_MODELS+3,"服务地址","Base URL","endpoint url 自定义 地址");
            }
            for rt in app.runtimes {
                let name=app.txt(rt.name);
                settings_offer(app,q,page,SET_MODELS+10+rt.backend_id,name,name,backend_name(rt.backend_id));
            }
        }
    }
    if app.picker==Picker.Settings {
        if q.len>0 {
            let score=settings_score(q,"文档","Documentation","docs readme 使用说明","","settings 设置");
            if score>=0 { offer_pick(app,"",tr(zh,"文档","Documentation"),settings_group(zh,2),ICON_BOOK,SET_GUIDE,score); }
        }
        for project in app.projects {
            if project.id<0 || project.id>=SET_LIMIT-SET_PROJECT { continue; }
            let name=app.txt(project.name);
            let score=settings_score(q,name,name,"projects 项目","","settings 设置");
            if score>=0 {
                offer_pick(app,"",name,settings_group(zh,3),ICON_FOLDER,SET_PROJECT+project.id,score);
            }
        }
    }
}

fn rank_picks(app: AppState&) {
    if app.pick_rows.len < 2 { return; }
    var counts: i64[128] = [0; 128];
    for row in app.pick_rows { counts[clamp(row.score,0,127)]++; }
    var base = 0;
    for i in 0..128 {
        let n = counts[127-i];
        counts[127-i] = base;
        base += n;
    }
    var ranked: PickRow[>..<] = [];
    ranked.append(app.pick_rows);
    for row in app.pick_rows {
        let score = clamp(row.score,0,127);
        ranked[counts[score]] = row;
        counts[score]++;
    }
    for i in ranked.len { app.pick_rows[i] = ranked[i]; }
}

fn file_location(query: const u8[:]) -> const u8[:], i64, i64 {
    var line = 0;
    var column = 1;
    var end = query.len;
    for pass in 0..2 {
        var i = end;
        while i > 0 && query[i-1] >= '0' && query[i-1] <= '9' { i--; }
        if i == end || i < 2 || query[i-1] != ':' || end - i > 8 { break; }
        if pass == 1 { column = line; }
        line = max(1, parse_i64_prefix(query[i..end]));
        end = i - 1;
    }
    return query[..end], line, column;
}

fn picker_refresh(app: AppState&, keep: bool = false) {
    var old = -1;
    if keep && app.palette_selected >= 0 && app.palette_selected < app.pick_rows.len {
        old = app.pick_rows[app.palette_selected].action;
    }
    if !keep { app.pick_moved = false; app.pick_scroll=0; }
    app.pick_rows.clear();
    app.pick_bytes.clear();
    app.pick_revision = ed_search.revision;
    let q = trim_slice(ed_search.text);
    let zh = app.zh_locale;
    let mode = app.picker;
    if mode==Picker.Jump {
        jump_results(app,q,old);
        return;
    }
    if mode==Picker.ReviewRecipient {
        app.pick_scroll=0;
        review_recipients(app,q);
        rank_picks(app);
        app.palette_selected=if app.pick_rows.len>0 { 0 } else { -1 };
        return;
    }
    if mode==Picker.Settings || (mode==Picker.All && app.palette_tab==0) {
        settings_results(app,q);
    }
    if mode==Picker.All && app.palette_tab==0 {
        let labels = [
            tr(zh,"新建聊天","New chat"),
            tr(zh,"打开工作区文件夹","Open folder"),
            tr(zh,"新建工作树","New worktree"),
            tr(zh,"显示 / 隐藏应用面板","Show / Hide Apps"),
            tr(zh,"打开变更 (Git Diff)","Open Changes"),
            tr(zh,"打开文件浏览器","Open Files"),
            tr(zh,"打开终端","Open Terminal"),
            tr(zh,"打开内置浏览器","Open Browser"),
            tr(zh,"悬浮终端","Floating terminal"),
            tr(zh,"自动化测试与 Bug 复现","Test automations and bug reproduction"),
            tr(zh,"创建游戏","Create game"),
            tr(zh,"单栏","Single pane"),
            tr(zh,"左右分屏","Split horizontally"),
            tr(zh,"上下分屏","Split vertically"),
            tr(zh,"切换深浅色","Toggle theme"),
            tr(zh,"切换语言","Switch language"),
            tr(zh,"减少动态效果","Reduce motion"),
            tr(zh,"快速打开文件","Quick open file"),
            tr(zh,"跳转工作区","Jump to workspace"),
            tr(zh,"设置","Settings"),
        ];
        let keys = [
            "⌘N","⌘O","⌥⌘N","⌘⌥B","Apps","Apps","Apps","Apps","⌘⌥A","QA · /automate",
            tr(zh,"自定义 · 游戏模板 · /game","Customize · Templates · /game"),
            "⌘1","⌘2","⌘3","Dark / Light","中文 / English","Motion","⌘P","⌘J","⌘,",
        ];
        let acts = [
            ACT_NEW_KAR_SESSION,ACT_OPEN_FOLDER,ACT_OPEN_CREATE_MODAL,ACT_APPS_TOGGLE,
            ACT_APPS_SELECT_BASE+1,ACT_APPS_SELECT_BASE+2,ACT_APPS_SELECT_BASE+3,ACT_APPS_SELECT_BASE+4,
            ACT_TOGGLE_FLOATING_TERM,ACT_NAV_AUTOMATIONS,ACT_NAV_CUSTOMIZE,
            ACT_SPLIT_SINGLE,ACT_SPLIT_H,ACT_SPLIT_V,ACT_TOGGLE_THEME,ACT_TOGGLE_LANG,
            ACT_TOGGLE_REDUCED_MOTION,ACT_QUICK_OPEN,ACT_JUMP,ACT_NAV_SETTINGS,
        ];
        let icons = [
            ICON_NEW_CHAT,ICON_FOLDER_PLUS,ICON_BRANCH,ICON_SIDEBAR_RIGHT,
            ICON_DIFF,ICON_FILE,ICON_TERMINAL,ICON_BROWSER,
            ICON_TERMINAL,ICON_AGENT_TASK,ICON_CUSTOMIZE,
            ICON_SIDEBAR_LEFT,ICON_SPLIT_H,ICON_SPLIT_V,ICON_SUN,ICON_GLOBE,
            ICON_SLIDERS,ICON_FILE,ICON_SEARCH,ICON_SETTINGS,
        ];
        offer_pick(app,q,tr(zh,"任务看板","Task board"),"Agents",ICON_KANBAN,ACT_NAV_CREW,6);
        for i in acts.len {
            // Exact slash shortcuts outrank settings that mention kgame.
            let cmd=if acts[i]==ACT_NAV_CUSTOMIZE { slash_cmd_name(SLASH_GAME) }
                else if acts[i]==ACT_NAV_AUTOMATIONS { slash_cmd_name(SLASH_AUTOMATE) } else { "" };
            let exact=cmd.len>0 && (pick_score(q,cmd,"")==100 || pick_score(q,cmd[1..],"")==100);
            offer_pick(app,q,labels[i],keys[i],icons[i],acts[i],if exact { 80 } else { 6 });
        }
        if app.github_account.signed_in {
            offer_pick(app, q, tr(zh, "退出 GitHub 登录", "Sign out of GitHub"), str("@", app.txt(app.github_account.login)), ICON_GITHUB, ACT_GH_SIGN_OUT, 6);
        } else {
            offer_pick(app, q, tr(zh, "使用 GitHub 登录", "Sign in with GitHub"), "GitHub", ICON_GITHUB, ACT_GH_OPEN_LOGIN, 7);
        }
        if app.top_view==TopView.Workspace {
            if app.game_project && app.run_shells {
                offer_pick(app,q,tr(zh,"运行游戏","Play game"),"KRun",ICON_PLAY,ACT_GAME_PLAY,5);
            }
            offer_pick(app,q,tr(zh,"在 IDE 中编辑","Edit in IDE"),"KStudio  ⇧⌘N",ICON_EXTERNAL_LINK,ACT_EDIT_IN_IDE,5);
            offer_pick(app,q,tr(zh,"向右拆分","Split right"),"⌘D",ICON_SPLIT_H,ACT_SPLIT_RIGHT,5);
            offer_pick(app,q,tr(zh,"向下拆分","Split down"),"⇧⌘D",ICON_SPLIT_V,ACT_SPLIT_DOWN,5);
            if current_tree(app).count>0 { offer_pick(app,q,tr(zh,"合并到相邻面板","Merge into adjacent pane"),"Pane",ICON_KANBAN,ACT_JOIN_PANE,5); }
        }
    }
    if mode==Picker.All && (app.palette_tab==0 || app.palette_tab==1) {
        if app.palette_tab==1 {
            offer_pick(app,q,tr(zh,"新建聊天","New chat"),"⌘N",ICON_NEW_CHAT,ACT_NEW_KAR_SESSION,14);
        }
        for wt in app.worktrees {
            let pi = find_project_idx(app, wt.project_id);
            let repo = if pi >= 0 { app.txt(app.projects[pi].name) } else { "" };
            let detail = str(repo, " / ", app.txt(wt.branch));
            let local = wt.id == app.active_worktree_id;
            if app.palette_tab==0 {
                offer_pick(app, q, app.txt(wt.name), detail, ICON_BRANCH, ACT_SELECT_WT_BASE+wt.id, if local { 4 } else { 2 });
            }
            for s in app.sessions {
                if s.worktree_id == wt.id && !s.archived {
                    offer_pick(app, q, app.txt(s.title), str(provider_name(s.provider),"  ·  ",detail), provider_icon(s.provider),
                        ACT_SELECT_SESS_BASE+s.id, if s.unread || s.status == AgentStatus.NeedsYou { 12 } else if local { 8 } else { 3 });
                }
            }
        }
    }
    if mode==Picker.Files || mode==Picker.Mention || (mode==Picker.All && (app.palette_tab==2 || (app.palette_tab==0 && q.len>0))) {
        let name, line, column = file_location(q);
        app.pick_line = line;
        app.pick_column = column;
        for i in app.index_files.len {
            let path = index_path(app,app.index_files[i]);
            let file = path_basename(path);
            let parent = path_dirname(path);
            // A full relative path must beat a fuzzy match on its segments,
            // even when the other file is already open.
            let bonus = if str_eq(path,name) { 80 }
                else if str_eq(path,app.txt(app.editor_file_path)) { 4 } else { 0 };
            offer_pick(app, name, file, parent, ICON_FILE, ACT_INDEX_FILE+i, bonus);
        }
    }
    rank_picks(app);
    app.palette_selected = if app.pick_rows.len == 0 { -1 } else { 0 };
    if old >= 0 {
        for i in app.pick_rows.len { if app.pick_rows[i].action == old { app.palette_selected = i; break; } }
    }
    app.pick_scroll=clamp(app.pick_scroll,0.0,picker_limit(app));
}

// Keyboard navigation wraps and reveals the selected item. A trackpad
// pans a clipped viewport in points, including fractional momentum events.
fn picker_limit(app:AppState&) -> f32 {
    max(0,app.pick_rows.len-picker_capacity(app))*36.0
}
fn picker_pan(app:AppState&,delta:f32) -> bool {
    let pos=clamp(app.pick_scroll-delta*36.0,0.0,picker_limit(app));
    if pos==app.pick_scroll { return false; }
    app.pick_scroll=pos;
    app.pick_moved=true;
    // A pan moves the selection into the new viewport, not vice versa.
    let first=if app.picker==Picker.Jump { jump_start(app) } else { (pos/36.0) as! i64 };
    let inset=if pos>first*36.0 { 1 } else { 0 };
    app.palette_selected=clamp(app.palette_selected,first+inset,first+picker_capacity(app)-1);
    true
}

fn picker_reveal_selection(app:AppState&) {
    let top:f32=app.palette_selected*36.0;
    app.pick_scroll=clamp(app.pick_scroll,max(0.0,top-(picker_capacity(app)-1)*36.0),min(top,picker_limit(app)));
}

fn picker_move(app: AppState&, delta: i64) {
    let count = app.pick_rows.len;
    if count > 0 {
        app.pick_moved = true;
        app.palette_selected = (app.palette_selected + count + delta) % count;
        if app.picker!=Picker.Jump { picker_reveal_selection(app); }
    }
}

fn picker_close(app: AppState&) {
    if !app.palette_open { return; }
    app.palette_open = false;
    if app.picker==Picker.Jump { jump_reset(app); }
    app.active_editor_id = app.pick_editor;
    app.pty_focused = app.pick_pty;
}

fn picker_open(app: AppState&, mode: Picker) {
    if app.palette_open && app.picker == mode { picker_close(app); return; }
    if jump_active(app) { picker_close(app); }
    close_popovers(app);
    if !app.palette_open {
        app.pick_editor = if app.create_modal_open { ED_NONE } else { app.active_editor_id };
        app.pick_pty = app.pty_focused;
    }
    app.create_modal_open = false;
    app.palette_open = true;
    app.picker = mode;
    if mode == Picker.All { app.palette_tab = 0; }
    app.pick_replace_at = false;
    app.file_picker=false;
    app.file_pick_owner=if mode==Picker.Mention { app.composer_session } else { -1 };
    app.pty_focused = false;
    app.active_editor_id = ED_SEARCH;
    editor_set(ED_SEARCH, "");
    if mode==Picker.Jump { jump_snapshot(app); }
    if mode == Picker.Files || mode == Picker.Mention || mode == Picker.All {
        index_reset(app);
        let _ = index_step(app);
    }
    picker_refresh(app);
}

fn picker_capacity(app: AppState&) -> i64 {
    if app.picker==Picker.Jump { return jump_capacity(app); }
    clamp(((app.viewport_h - 216.0) / 36.0) as! i64, 4, 12)
}
fn picker_start(app: AppState&) -> i64 {
    if app.picker==Picker.Jump { return jump_start(app); }
    var pos=clamp(app.pick_scroll,0.0,picker_limit(app));
    if app.palette_selected>=0 && app.palette_selected<app.pick_rows.len {
        // Shrinking the window can hide the Return target. Leave partially
        // visible hover rows alone so fractional scrolling stays continuous.
        let y:f32=app.palette_selected*36.0-pos;
        if y+34.0<=0 || y>=picker_capacity(app)*36.0-2.0 {
            picker_reveal_selection(app);
            pos=app.pick_scroll;
        }
    }
    (pos/36.0) as! i64
}
fn utf8_limit(text: const u8[:], limit: i64) -> i64 {
    var end = min(limit, text.len);
    while end > 0 && end < text.len && (text[end] & 0xc0) == 0x80 { end--; }
    end
}

fn open_document(app: AppState&, path: const u8[:], line: i64, column: i64, now_ms: i64, preview:bool=false) -> bool {
    let rel = str(path);
    if native_preview_format(rel) {
        let opened=preview_local_document(app,rel,now_ms) { full,owner => show_document_preview(full,owner) };
        return opened;
    }
    let dir = str(active_worktree_dir(app));
    let image=picture_path(rel);
    if !(if image { document_path_ok(dir,rel) } else { load_file_into_code_editor(app, dir, rel) }) {
        show_toast(app, tr(app.zh_locale, "无法打开文件，请检查文件类型、大小和路径", "Cannot open this file. Check its type, size and path."), true, now_ms);
        return true;
    }
    app.top_view = TopView.Workspace;
    // Image previews share the Files slot, but must never inherit the text
    // buffer (or its autosave target) from the previous document.
    if image {
        park_document(app);
        app.editor_doc = picture_document(app,dir,rel);
    }
    // Explicit line jumps edit source. Tool links can request the rendered
    // document while retaining the line as the source editor's caret.
    markdown_opened(app,rel,preview || line<=0,preview);
    app.apps_compact_list = false;
    apps_open_tab(app, AppsTab.Files, now_ms);
    if image {
        app.active_editor_id=ED_NONE;
        app.pty_focused=false;
        app.watch_reset=true;
        close_find(app);
        close_disk_review(app);
        return true;
    }
    app.active_editor_id = if markdown_previewing(app) { ED_NONE } else { ED_CODE };
    app.pty_focused = false;
    if line > 0 {
        var pos = 0;
        var row = 1;
        let end = max(0, ed_code.boundaries.len - 1);
        while pos < end && row < line {
            if ed_code.hard_break(pos) { row++; }
            pos++;
        }
        var col = 1;
        while pos < end && col < column && !ed_code.hard_break(pos) { col++; pos++; }
        let _ = ed_code.select_range(pos,pos);
    }
    app.editor_reveal = true;
    true
}
