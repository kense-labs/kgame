namespace kgame;
import src.kar.terminal_find;
import src.kar.terminal_tools;
import src.kar.terminal_links;
import kgpui;
import gfx;
import std;
import math;

// Positive keys identify individual shells. Each worktree also has a drawer with a negative
// key. Group numbers and array positions can change without changing the PTY.
let ACT_NEW_TERMINAL: i64 = 420;
let ACT_TERM_INPUT: i64 = 421;
let ACT_TERM_END: i64 = 422;
// 32 groups × 33 slots × 16 operations cannot share the small static
// action space: e.g. leaf 2 previously aliased the workspace menu.
let ACT_TERM_PANE: i64 = 30000000;
let TERM_ROW_H: f32 = 14.0;
let TERM_COL_W: f32 = 7.0;

// The drawer uses the reserved group after the last workbench pane.
fn shell_action_code(slot: i64) -> i64 {
    let actions=[ACT_FOCUS_PTY,ACT_TERM_INPUT,ACT_RUN_TERM,ACT_PTY_CTRL_C,ACT_CLEAR_TERM,ACT_RESTART_PTY,
        ACT_SWITCH_TERM_CHAT,ACT_TERM_END,ACT_TERM_RIGHT,ACT_TERM_DOWN,ACT_TERM_CLOSE,ACT_TERM_NEXT,ACT_TERM_ZOOM];
    if slot<0 || slot>=actions.len { return 0; }
    actions[slot]
}

fn terminal_action(group: i64, action: i64, leaf: i64=0) -> i64 {
    for slot in 0..16 {
        if action>0 && action==shell_action_code(slot) { return ACT_TERM_PANE+(group+leaf*(PANE_LIMIT+1))*16+slot; }
    }
    0
}

fn is_shell_action(act: i64) -> bool {
    act>=ACT_TERM_PANE && act<ACT_TERM_PANE+PANE_LIMIT*(PANE_LIMIT+1)*16
}

fn terminal_index(app: AppState&, key: i64) -> i64 {
    for i in app.terminals.len { if app.terminals[i].key == key { return i; } }
    -1
}

fn active_terminal_key(app: AppState&) -> i64 {
    if app.floating_terminal_open { return -app.active_worktree_id; }
    if app.apps_panel_open && app.apps_tab == AppsTab.Terminal {
        let ti = apps_find_tab_of_kind(app,PaneKind.Terminal);
        if ti >= 0 { return selected_shell(app,app.tabs[ti].id); }
        return 0;
    }
    let tid = active_tab_id_for_group(app,app.focused_group);
    let i = find_tab_idx(app,tid);
    if i >= 0 && app.tabs[i].kind == PaneKind.Terminal && app.tabs[i].worktree_id == app.active_worktree_id {
        return selected_shell(app,tid);
    }
    0
}

fn live_terminal_count(app: AppState&, owner: i64 = -1) -> i64 {
    var count = 0;
    for s in app.terminals {
        if s.running && (owner < 0 || s.worktree_id == owner) { count++; }
    }
    count
}

fn terminal_slot(app: AppState&, key: i64) -> i64 {
    let existing = terminal_index(app,key);
    if existing >= 0 { return existing; }
    if key == 0 || app.active_worktree_id <= 0 { return -1; }
    if key < 0 {
        if key != -app.active_worktree_id { return -1; }
    } else {
        let i = find_tab_idx(app,shell_tab(app,key));
        if i < 0 || app.tabs[i].kind != PaneKind.Terminal || app.tabs[i].worktree_id != app.active_worktree_id { return -1; }
    }
    app.terminals.push(LivePty { key: key, worktree_id: app.active_worktree_id, .. });
    let _=terminal_find_slot(app.terminals[app.terminals.len-1],app.zh_locale);
    app.terminals.len-1
}

fn start_terminal(app: AppState&, key: i64, now_ms: i64, restart: bool = false, cwd: const u8[:] = "") -> bool {
    let i = terminal_slot(app,key);
    if i < 0 || app.terminals[i].worktree_id != app.active_worktree_id { return false; }
    if !restart && app.terminals[i].attempted { return app.terminals[i].running; }
    let dir = if cwd.len>0 { str(cwd) } else { str(active_worktree_dir(app)) };
    let rows = app.terminals[i].rows;
    let cols = app.terminals[i].cols;
    if !pty_spawn_zsh(app.terminals[i],dir,rows,cols) {
        show_toast(app,tr(app.zh_locale,"无法在工作树中启动 zsh","Could not start zsh in this worktree"),true,now_ms);
        return false;
    }
    if !restart && app.terminals[i].worktree_id > 0 && app.terminals[i].count == 0 {
        let _ = pty_restore_scrollback(app.terminals[i], str("wt-", app.terminals[i].worktree_id, "-k", key));
    }
    true
}

fn bind_terminal_input(app: AppState&, key: i64) {
    if key == app.terminal_editor_key { return; }
    let previous = terminal_index(app,app.terminal_editor_key);
    if previous >= 0 {
        terminal_bytes.free_slice(app.terminals[previous].draft);
        app.terminals[previous].draft = terminal_bytes.alloc_copy(ed_terminal.text);
        app.terminals[previous].selection = ed_terminal.selection;
    }
    app.terminal_editor_key = key;
    let i = terminal_slot(app,key);
    if i < 0 { editor_set(ED_TERMINAL,""); return; }
    let sel = app.terminals[i].selection;
    let _ = ed_terminal.load_text(app.terminals[i].draft);
    let _ = ed_terminal.select_range(sel.anchor,sel.cursor);
}

fn close_terminal(app: AppState&, key: i64) {
    let i = terminal_index(app,key);
    if i < 0 { return; }
    if term_menu.key==key { close_terminal_menu(); }
    drop_terminal_find(app,key);
    if app.terminal_editor_key == key {
        app.terminal_editor_key = 0;
        editor_set(ED_TERMINAL,"");
        if app.active_editor_id == ED_TERMINAL { app.active_editor_id = ED_NONE; }
    }
    if app.terminals[i].worktree_id > 0 && (app.terminals[i].count > 0 || app.terminals[i].used > 0) {
        let _ = pty_save_scrollback(app.terminals[i], str("wt-", app.terminals[i].worktree_id, "-k", key));
    }
    pty_release(app.terminals[i]);
    let last = app.terminals.len-1;
    if i != last { app.terminals[i] = app.terminals[last]; }
    let _ = app.terminals.pop();
}

fn close_terminals(app: AppState&, owner: i64 = -1) {
    var j=app.terminal_layouts.len;
    while j>0 {
        j--;
        let idx=find_tab_idx(app,app.terminal_layouts[j].tab);
        if owner<0 || idx<0 || app.tabs[idx].worktree_id==owner { drop_terminal_layout(app,j); }
    }
    var i = app.terminals.len;
    while i > 0 {
        i--;
        if owner < 0 || app.terminals[i].worktree_id == owner { close_terminal(app,app.terminals[i].key); }
    }
}

fn poll_terminals(app: AppState&) -> bool {
    var changed = false;
    for i in app.terminals.len {
        if pty_poll_read(app.terminals[i]) {
            let _ = refresh_terminal_directory(app.terminals[i]);
            if app.terminals[i].was_visible || !app.terminals[i].running { changed = true; }
        }
    }
    changed
}

fn send_terminal(app: AppState&, data: const u8[:]) -> bool {
    let i = terminal_index(app,active_terminal_key(app));
    if i < 0 || app.terminals[i].worktree_id != app.active_worktree_id { return false; }
    pty_send_bytes(app.terminals[i],data)
}

// Keystrokes, native paste, and the IME must agree on the same visible
// owner. This includes a terminal in a normal tab or a split workspace.
fn terminal_keyboard_focus(app:AppState&) -> bool {
    app.pty_focused && app.active_editor_id==ED_NONE && !app.create_modal_open &&
        !app.palette_open && !app.github_login_open && !app.file_view.open && !app.model_menu_open &&
        !app.permission_menu_open && app.remove_target<0 && term_menu.key==0 && active_pane_is_terminal(app)
}

var term_preedit:u8[>..<]=[];
var term_preedit_key:i64=0;
var terminal_ime_rect=kgpui::Rect {..};

fn terminal_mark(key:i64,text:const u8[:]) {
    term_preedit.clear();
    term_preedit_key=0;
    if key==0 || text.len==0 || text.len>PTY_LINE_BYTES || !kgpui::valid_utf8(text) { return; }
    term_preedit.append(text);
    term_preedit_key=key;
}

// Only a shell which enabled bracketed paste can receive tabs or multiple
// lines as one uncommitted edit. Reject embedded escape/control sequences.
fn paste_terminal(app:AppState&,text:const u8[:],now:i64) -> bool {
    if !terminal_keyboard_focus(app) || text.len==0 { return false; }
    let i=terminal_index(app,active_terminal_key(app));
    if i<0 || app.terminals[i].worktree_id!=app.active_worktree_id { return false; }
    let bracketed=app.terminals[i].bracketed_paste;
    for b in text {
        if b>=32 && b!=127 { continue; }
        if bracketed && (b=='\r' || b=='\n' || b=='\t') { continue; }
        show_toast(app,tr(app.zh_locale,"当前终端无法安全粘贴多行或控制字符","This terminal can't safely paste multiline text or control characters"),true,now);
        return false;
    }
    if text.len<=PTY_PENDING && kgpui::valid_utf8(text) {
        if bracketed {
            if send_terminal(app,str("\x1b[200~",text,"\x1b[201~")) { return true; }
        } else if send_terminal(app,text) { return true; }
    }
    show_toast(app,tr(app.zh_locale,"无法粘贴到当前终端","Couldn't paste into terminal"),true,now);
    false
}

fn terminal_key(app:AppState&,e:gfx::Event) -> bool {
    let sc=e.scancode;
    if (e.mods & gfx::MOD_CTRL)!=0 && sc>=gfx::scancode("A") && sc<=gfx::scancode("Z") {
        let control=[(sc-gfx::scancode("A")+1) as u8];
        return send_terminal(app,control);
    }
    if sc==gfx::scancode("Return") || sc==gfx::scancode("KP Enter") { return send_terminal(app,"\r"); }
    if sc==gfx::scancode("Backspace") { return send_terminal(app,"\x7f"); }
    if sc==gfx::scancode("Tab") { return send_terminal(app,if (e.mods & gfx::MOD_SHIFT)!=0 { "\x1b[Z" } else { "\t" }); }
    if sc==gfx::scancode("Up") { return send_terminal(app,"\x1b[A"); }
    if sc==gfx::scancode("Down") { return send_terminal(app,"\x1b[B"); }
    if sc==gfx::scancode("Right") { return send_terminal(app,"\x1b[C"); }
    if sc==gfx::scancode("Left") { return send_terminal(app,"\x1b[D"); }
    if sc==gfx::scancode("Home") { return send_terminal(app,"\x1b[H"); }
    if sc==gfx::scancode("End") { return send_terminal(app,"\x1b[F"); }
    if sc==gfx::scancode("Delete") { return send_terminal(app,"\x1b[3~"); }
    if sc==gfx::scancode("Escape") { return send_terminal(app,"\x1b"); }
    false
}

fn terminal_scroll_id(key: i64) -> i64 { 50000000 + key }

fn prepare_terminals(app: AppState&, tree: kgpui::Tree&) {
    terminal_ime_rect=kgpui::Rect {..};
    if term_preedit_key!=0 && (!app.window_focused || !terminal_keyboard_focus(app) || active_terminal_key(app)!=term_preedit_key) {
        terminal_mark(0,"");
    }
    prepare_terminal_tools(app);
    // Remember the position before KGPUI replaces the previous layout.
    for i in app.terminals.len {
        let h = kgpui::scroll_handle(terminal_scroll_id(app.terminals[i].key));
        if app.terminals[i].was_visible && h.scroll_node(tree) >= 0 {
            app.terminals[i].scroll_y = h.offset(tree).y;
            if !app.terminals[i].follow && !terminal_find_open(app.terminals[i].key) {
                app.terminals[i].follow = h.is_scrolled_to_end(tree,1.0);
            }
        }
    }
    if app.top_view != TopView.Workspace { return; }
    let split = compute_effective_layout(app);
    for g in 0..PANE_LIMIT {
        if !group_visible(split,g) { continue; }
        let tid = active_tab_id_for_group(app,g);
        let idx = find_tab_idx(app,tid);
        if idx < 0 || app.tabs[idx].kind != PaneKind.Terminal { continue; }
        let layout=terminal_layout(app,tid);
        var plan=PanePlan { .. };
        plan_shells(app,g,layout,plan);
        for i in 0..plan.count+1 {
            let key=layout.keys[visible_shell(layout,plan.count,i)];
            let _=terminal_slot(app,key);
            if app.run_shells { let _=start_terminal(app,key,app.motion.now_ms); }
        }
        if g == app.focused_group && !app.floating_terminal_open { bind_terminal_input(app,layout.keys[layout.focus]); }
    }
    if app.apps_panel_open && app.apps_tab == AppsTab.Terminal {
        let ti = apps_find_tab_of_kind(app, PaneKind.Terminal);
        if ti >= 0 {
            let tid = app.tabs[ti].id;
            let layout = terminal_layout(app, tid);
            var plan = PanePlan { .. };
            plan_shells(app, app.tabs[ti].group, layout, plan);
            for i in 0..plan.count+1 {
                let key = layout.keys[visible_shell(layout, plan.count, i)];
                let _ = terminal_slot(app, key);
                if app.run_shells { let _ = start_terminal(app, key, app.motion.now_ms); }
            }
            if !app.floating_terminal_open { bind_terminal_input(app, layout.keys[layout.focus]); }
        }
    }
}

// Use the actual screen bounds after layout, including split drags, drawers
// and sidebar animations. An offscreen process keeps its last grid size.
fn layout_terminals(app: AppState&, tree: kgpui::Tree&) -> bool {
    var redraw = false;
    for i in app.terminals.len {
        let h = kgpui::scroll_handle(terminal_scroll_id(app.terminals[i].key));
        if h.scroll_node(tree) < 0 { app.terminals[i].was_visible = false; continue; }
        let rect = h.bounds(tree);
        // ScrollHandle.bounds is already the padded content box.
        let cols = clamp((rect.w/TERM_COL_W) as! i32,8,1024);
        let rows = clamp((rect.h/TERM_ROW_H) as! i32,2,512);
        let resized=rows!=app.terminals[i].rows || cols!=app.terminals[i].cols;
        if resized {
            if !app.terminals[i].running || pty_set_winsize(app.terminals[i].master_fd,rows,cols) {
                app.terminals[i].rows = rows;
                app.terminals[i].cols = cols;
                redraw = true;
            }
        }
        if reveal_terminal_find(app.terminals[i],tree,h,resized) {
            redraw=true;
        } else if app.terminals[i].follow && !h.is_scrolled_to_end(tree,0.5) {
            let _ = h.scroll_to_bottom(tree);
            redraw = true;
        } else if !app.terminals[i].was_visible && !app.terminals[i].follow {
            if h.set_offset(tree,kgpui::Point {0,app.terminals[i].scroll_y}) { redraw = true; }
        }
        app.terminals[i].was_visible = true;
    }
    redraw
}

fn create_terminal_tab(app: AppState&, group: i64, session: i64) -> i64 {
    app.terminal_sequence++;
    let title=str("zsh ",app.terminal_sequence," · ",path_basename(active_worktree_dir(app)));
    ensure_pane_tab(app,group,PaneKind.Terminal,title,ProviderKind.Shell,session,-1,true)
}

fn new_terminal(app: AppState&, group: i64, now_ms: i64) -> bool {
    let tid=create_terminal_tab(app,group,active_session_id(app));
    close_popovers(app);
    select_tab(app,tid,now_ms)
}

fn terminal_control(app: AppState&, action: i64, now_ms: i64) -> bool {
    if app.create_modal_open || app.top_view != TopView.Workspace { return false; }
    let key = active_terminal_key(app);
    if key == 0 { return false; }
    let i = terminal_slot(app,key);
    if i < 0 { return false; }
    if action == ACT_TERM_END { app.terminals[i].follow = true; return true; }
    if action == ACT_SWITCH_TERM_CHAT {
        let sid = active_session_id(app);
        let _ = ensure_pane_tab(app,app.focused_group,PaneKind.Chat,"Chat",backend_to_provider(chat_backend(app,sid)),sid,-1);
        app.apps_fullscreen = false;
        app.active_editor_id = ED_COMPOSER;
        app.pty_focused = false;
        return true;
    }
    if action == ACT_RESTART_PTY {
        if start_terminal(app,key,now_ms,true) {
            show_toast(app,tr(app.zh_locale,"已重启当前终端","Terminal restarted"),false,now_ms);
        }
        return true;
    }
    if action == ACT_CLEAR_TERM {
        pty_clear(app.terminals[i]);
        let _ = send_terminal(app,"\x0c");
        return true;
    }
    if action == ACT_PTY_CTRL_C { return send_terminal(app,"\x03"); }
    if !start_terminal(app,key,now_ms) {
        show_toast(app,tr(app.zh_locale,"请先重启终端","Restart the terminal before sending a command"),true,now_ms);
        return true;
    }
    if action == ACT_RUN_TERM {
        if app.terminal_editor_key != key || ed_terminal.composing { return false; }
        let clean = trim_slice(ed_terminal.text);
        if clean.len == 0 { return false; }
        if send_terminal(app,str(clean,"\r")) {
            editor_set(ED_TERMINAL,"");
            app.active_editor_id=ED_NONE;
            app.pty_focused=true;
        }
        else { show_toast(app,tr(app.zh_locale,"命令未发送，输入已保留","Command not sent. Input retained."),true,now_ms); }
        return true;
    }
    let cmds = ["git status -sb","git log -n 6 --oneline","ls -la","k --version"];
    send_terminal(app,str(cmds[action-ACT_QUICK_CMD_BASE],"\r"))
}
