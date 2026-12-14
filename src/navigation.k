namespace kwrok;
import std;
import os;
import kgpui;

// A palette row points at a stable domain action. Never use its rank as a
// command ID. File paths belong to a separate, disposable worktree index.
enum Picker { All, Files, Jump, Settings, Mention, Pane, NewTab, ReviewRecipient }
struct PickRow { action: i64, score: i64, icon: i64, label: Span, detail: Span }
let ACT_QUICK_OPEN: i64 = 380;
let ACT_JUMP: i64 = 381;
let ACT_MENTION: i64 = 382;
let ACT_PICK_PREV: i64 = 383;
let ACT_PICK_NEXT: i64 = 384;
let ACT_PICK_ROW: i64 = 400;
let ACT_TAB_CLEAR:i64=649;
let ACT_TAB_TARGET:i64=650;
let ACT_TAB_HISTORY:i64=660; // +0..127 (one per history slot)
let ACT_TAB_CUSTOMIZE:i64=790;
let ACT_TAB_SHOW:i64=791;
let ACT_TAB_RAISE:i64=796;
let ACT_TAB_LOWER:i64=801;
let ACT_TAB_KEY:i64=806;
let ACT_TAB_DEFAULTS:i64=811;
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

// Visit a few directories at a time, off the input path. No .git internals,
// symlink traversal, generated dependency trees or personal documents.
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

// Scores are small integers. Stable counting sort preserves the original
// ordering of ties without shifting thousands of rows per filename match.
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
    if !keep { app.pick_moved = false; }
    app.pick_rows.clear();
    app.pick_bytes.clear();
    app.pick_revision = ed_search.revision;
    let q = trim_slice(ed_search.text);
    let zh = app.zh_locale;
    let mode = app.picker;
    if (mode==Picker.Jump || mode==Picker.All) && str_starts_with(q,"kworkTabId:") {
        let reference=trim_slice(q[11..]);
        for t in app.tabs {
            if t.reference.len>0 && str_eq(app.txt(t.reference),reference) {
                offer_pick(app,"",app.txt(t.title),q,pane_kind_icon(t),ACT_SELECT_TAB_BASE+t.id,10);
                break;
            }
        }
        app.palette_selected=if app.pick_rows.len==0 { -1 } else { 0 };
        return;
    }
    if mode==Picker.ReviewRecipient {
        review_recipients(app,q);
        rank_picks(app);
        app.palette_selected=if app.pick_rows.len>0 { 0 } else { -1 };
        return;
    }
    if mode==Picker.NewTab {
        new_tab_results(app,q);
        rank_picks(app);
        app.palette_selected=if app.pick_rows.len>0 { 0 } else { -1 };
        if old>=0 {
            for j in app.pick_rows.len { if app.pick_rows[j].action==old { app.palette_selected=j; break; } }
        }
        return;
    }
    if mode==Picker.Pane {
        for b in 0..8 {
            let ready=backend_is_ready(app,b);
            let detail=if ready { tr(zh,"新建对话","New chat") } else { tr(zh,"新建对话 · 需配置","New chat · Setup needed") };
            offer_pick(app,q,backend_name(b),detail,provider_icon(backend_to_provider(b)),ACT_PANE_AGENT+b,
                if b==app.provider_cfg.active_backend { 12 } else if ready { 9 } else { 1 });
        }
        offer_pick(app,q,tr(zh,"新建终端","New terminal"),"zsh",ICON_TERMINAL,ACT_NEW_TERMINAL,8);
        for session in app.sessions {
            if session.worktree_id==app.active_worktree_id {
                offer_pick(app,q,app.txt(session.title),provider_name(session.provider),provider_icon(session.provider),ACT_SELECT_SESS_BASE+session.id,5);
            }
        }
    }
    if mode == Picker.All || mode == Picker.Settings {
        let names = [tr(zh,"模型服务","AI Providers"),tr(zh,"外观","Appearance"),tr(zh,"对话存储","Kar Store"),
                     tr(zh,"终端","Terminal"),tr(zh,"快捷键","Keybindings"),tr(zh,"移动伴侣","Mobile")];
        let hints = ["API Key · Model", "Theme · Language · Motion", "History", "zsh · PTY", "Shortcuts", "Companion"];
        for i in names.len {
            offer_pick(app, q, names[i], str(tr(zh,"设置","Settings"), "  ·  ", hints[i]), ICON_SETTINGS, ACT_SETTINGS_SEC_BASE+i);
        }
        let labels = [tr(zh,"打开文件夹","Open folder"),tr(zh,"新建工作树","New worktree"),tr(zh,"新建对话","New chat"),
            tr(zh,"悬浮终端","Floating terminal"),tr(zh,"单栏","Single pane"),tr(zh,"左右分屏","Split horizontally"),
            tr(zh,"上下分屏","Split vertically"),tr(zh,"三栏分屏","Triple split"),tr(zh,"切换深浅色","Toggle theme"),
            tr(zh,"切换语言","Switch language"),tr(zh,"减少动态效果","Reduce motion"),tr(zh,"状态栏","Status bar"),
            tr(zh,"任务","Tasks"),tr(zh,"自动化","Automations"),tr(zh,"工作树看板","Worktrees board"),
            tr(zh,"快速打开文件","Quick open file"),tr(zh,"跳转工作区","Jump to workspace"),tr(zh,"设置","Settings")];
        let keys = ["⌘O","⌘N","⌘⌥T","⌘⌥A","⌘1","⌘2","⌘3","⌘4","Dark / Light","中文 / English","Motion","View","", "", "", "⌘P","⌘J","⌘,"];
        let acts = [ACT_OPEN_FOLDER,ACT_OPEN_CREATE_MODAL,ACT_NEW_KAR_SESSION,ACT_TOGGLE_FLOATING_TERM,
            ACT_SPLIT_SINGLE,ACT_SPLIT_H,ACT_SPLIT_V,ACT_SPLIT_TRIPLE,ACT_TOGGLE_THEME,ACT_TOGGLE_LANG,
            ACT_TOGGLE_REDUCED_MOTION,ACT_TOGGLE_STATUS_BAR,ACT_NAV_TASKS,ACT_NAV_AUTOMATIONS,ACT_NAV_WORKTREES,
            ACT_QUICK_OPEN,ACT_JUMP,ACT_NAV_SETTINGS];
        let icons = [ICON_FOLDER_PLUS,ICON_BRANCH,ICON_MSG_SQUARE,ICON_TERMINAL,ICON_SIDEBAR_LEFT,ICON_SPLIT_H,
            ICON_SPLIT_V,ICON_KANBAN,ICON_SUN,ICON_GLOBE,ICON_SLIDERS,ICON_FLOATING_PANEL,ICON_TASKS,ICON_CALENDAR_CLOCK,
            ICON_KANBAN,ICON_FILE,ICON_SEARCH,ICON_SETTINGS];
        if mode == Picker.All { offer_pick(app,q,tr(zh,"新建终端","New terminal"),"⌘T",ICON_TERMINAL,ACT_NEW_TERMINAL,6); }
        if mode==Picker.All && app.top_view==TopView.Workspace {
            offer_pick(app,q,tr(zh,"新建浏览器标签","New browser tab"),"Browser",ICON_BROWSER,ACT_BROWSER,7);
            offer_pick(app,q,tr(zh,"在右侧打开浏览器","Open browser on right"),"⌘⌥B",ICON_BROWSER,ACT_BROWSER_RIGHT,7);
            offer_pick(app,q,tr(zh,"重新打开关闭的网页","Reopen closed browser tab"),"⇧⌘T",ICON_BROWSER,ACT_WEB_REOPEN,2);
            if active_terminal_key(app)>0 {
                offer_pick(app,q,tr(zh,"终端向右分屏","Split terminal right"),"⌘D",ICON_SPLIT_H,ACT_TERM_RIGHT,8);
                offer_pick(app,q,tr(zh,"终端向下分屏","Split terminal down"),"⇧⌘D",ICON_SPLIT_V,ACT_TERM_DOWN,8);
            }
            offer_pick(app,q,tr(zh,"向右分屏","Split right"),"Pane",ICON_SPLIT_H,ACT_SPLIT_RIGHT,5);
            offer_pick(app,q,tr(zh,"向下分屏","Split down"),"Pane",ICON_SPLIT_V,ACT_SPLIT_DOWN,5);
            if app.pane_tree.count>0 && app.split_layout!=SplitLayout.Nested {
                offer_pick(app,q,tr(zh,"恢复自定义分屏","Restore custom layout"),"⌘5",ICON_KANBAN,ACT_RESTORE_NESTED,7);
            }
            offer_pick(app,q,tr(zh,"关闭工作树内的文件标签","Close all file tabs in worktree"),"⌘⌥W",ICON_CLOSE,ACT_CLOSE_EDITORS,1);
            if current_tree(app).count>0 { offer_pick(app,q,tr(zh,"合并到相邻面板","Merge into adjacent pane"),"Pane",ICON_KANBAN,ACT_JOIN_PANE,5); }
        }
        for i in acts.len {
            if mode == Picker.Settings && (i < 8 || i > 11) { continue; }
            offer_pick(app, q, labels[i], keys[i], icons[i], acts[i], if mode == Picker.All { 6 } else { 0 });
        }
    }
    if mode == Picker.Jump || mode == Picker.All {
        let eff = compute_effective_layout(app);
        for wt in app.worktrees {
            let pi = find_project_idx(app, wt.project_id);
            let repo = if pi >= 0 { app.txt(app.projects[pi].name) } else { "" };
            let detail = str(repo, " / ", app.txt(wt.branch));
            let local = wt.id == app.active_worktree_id;
            offer_pick(app, q, app.txt(wt.name), detail, ICON_BRANCH, ACT_SELECT_WT_BASE+wt.id, if local { 4 } else { 2 });
            for t in app.tabs {
                if t.worktree_id != wt.id || t.kind == PaneKind.Chat { continue; }
                if t.kind!=PaneKind.Browser && t.kind != PaneKind.Editor && !group_visible(eff,t.group) {
                    if t.kind != PaneKind.Terminal || terminal_index(app,selected_shell(app,t.id)) < 0 { continue; }
                }
                let kind = if t.kind==PaneKind.Browser { "Browser" } else if t.kind == PaneKind.Terminal { "Terminal" } else if t.kind == PaneKind.Editor { "Editor" } else { "Diff" };
                offer_pick(app, q, app.txt(t.title), str(kind,"  ·  ",detail), pane_kind_icon(t), ACT_SELECT_TAB_BASE+t.id, if local { 5 } else { 1 });
            }
            for s in app.sessions {
                if s.worktree_id == wt.id {
                    offer_pick(app, q, app.txt(s.title), str(provider_name(s.provider),"  ·  ",detail), provider_icon(s.provider),
                        ACT_SELECT_SESS_BASE+s.id, if s.unread || s.status == AgentStatus.NeedsYou { 12 } else if local { 5 } else { 1 });
                }
            }
        }
        if mode == Picker.Jump && q.len > 0 && app.pick_rows.len == 0 {
            offer_pick(app, "", q, tr(zh,"新建工作树…","Create worktree…"), ICON_PLUS, ACT_OPEN_CREATE_MODAL);
        }
    }
    if mode == Picker.Pane || mode == Picker.Files || mode == Picker.Mention || (mode == Picker.All && q.len > 0) {
        let name, line, column = file_location(q);
        app.pick_line = line;
        app.pick_column = column;
        for i in app.index_files.len {
            let path = index_path(app,app.index_files[i]);
            let file = path_basename(path);
            let parent = path_dirname(path);
            offer_pick(app, name, file, parent, ICON_FILE, ACT_INDEX_FILE+i, if str_eq(path,app.txt(app.editor_file_path)) { 4 } else { 0 });
        }
    }
    rank_picks(app);
    app.palette_selected = if app.pick_rows.len == 0 { -1 } else { 0 };
    if old >= 0 {
        for i in app.pick_rows.len { if app.pick_rows[i].action == old { app.palette_selected = i; break; } }
    }
}

fn picker_move(app: AppState&, delta: i64) {
    let count = app.pick_rows.len;
    if count > 0 {
        app.pick_moved = true;
        app.palette_selected = (app.palette_selected + count + delta) % count;
    }
}

fn picker_close(app: AppState&) {
    if !app.palette_open { return; }
    app.palette_open = false;
    if app.picker==Picker.NewTab {
        app.create_tab_menu_open=false;
        app.tab_customize=false;
    }
    app.active_editor_id = app.pick_editor;
    app.pty_focused = app.pick_pty;
}

fn picker_open(app: AppState&, mode: Picker) {
    if app.palette_open && app.picker == mode { picker_close(app); return; }
    close_popovers(app);
    if !app.palette_open {
        app.pick_editor = if app.create_modal_open { ED_NONE } else { app.active_editor_id };
        app.pick_pty = app.pty_focused;
    }
    app.create_modal_open = false;
    app.palette_open = true;
    app.picker = mode;
    app.pick_replace_at = false;
    app.file_picker=false;
    app.file_pick_owner=if mode==Picker.Mention { app.composer_session } else { -1 };
    app.pty_focused = false;
    app.active_editor_id = ED_SEARCH;
    editor_set(ED_SEARCH, "");
    if mode==Picker.NewTab {
        app.create_tab_menu_open=true;
        app.tab_customize=false;
        // Keep destinations stable across background file-index refreshes.
        app.pick_history.clear();
        for link in app.web_history {
            if link.owner==app.active_worktree_id { app.pick_history.push(link); }
        }
    }
    if mode==Picker.NewTab || mode == Picker.Pane || mode == Picker.Files || mode == Picker.Mention || mode == Picker.All {
        index_reset(app);
        let _ = index_step(app);
    }
    picker_refresh(app);
}

fn picker_capacity(app: AppState&) -> i64 {
    if app.picker==Picker.NewTab { return clamp(((app.viewport_h-192.0)/34.0) as! i64,1,6); }
    clamp(((app.viewport_h - 200.0) / 36.0) as! i64, 4, 12)
}
fn picker_start(app: AppState&) -> i64 {
    let cap = picker_capacity(app);
    clamp(app.palette_selected - cap/2, 0, max(0,app.pick_rows.len - cap))
}
fn utf8_limit(text: const u8[:], limit: i64) -> i64 {
    var end = min(limit, text.len);
    while end > 0 && end < text.len && (text[end] & 0xc0) == 0x80 { end--; }
    end
}

fn open_document(app: AppState&, path: const u8[:], line: i64, column: i64, now_ms: i64) -> bool {
    let dir = str(active_worktree_dir(app));
    let rel = str(path);
    let image=picture_path(rel);
    if !(if image { document_path_ok(dir,rel) } else { load_file_into_code_editor(app, dir, rel) }) {
        show_toast(app, tr(app.zh_locale, "无法打开文件，请检查文件类型、大小和路径", "Cannot open this file. Check its type, size and path."), true, now_ms);
        return true;
    }
    app.top_view = TopView.Workspace;
    let doc=if image { picture_document(app,dir,rel) } else { app.editor_doc };
    // Reuse an open document even if the original split is currently folded.
    let split = compute_effective_layout(app);
    for i in app.tabs.len {
        let tab = app.tabs[i];
        if tab.kind != PaneKind.Editor || tab.worktree_id != app.active_worktree_id || tab.file_idx != doc { continue; }
        if group_visible(split,tab.group) { app.focused_group = tab.group; }
        else { move_hidden_tab(app, i); }
        break;
    }
    let _ = ensure_pane_tab(app, app.focused_group, PaneKind.Editor, path_basename(rel), ProviderKind.Anthropic, active_session_id(app), doc);
    if image {
        app.active_editor_id=ED_NONE;
        app.pty_focused=false;
        app.watch_reset=true;
        close_find(app);
        close_disk_review(app);
        return true;
    }
    app.active_editor_id = ED_CODE;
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
