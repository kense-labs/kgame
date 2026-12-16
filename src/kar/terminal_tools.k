namespace kgame;
import gfx;
import kgpui;
import kgpui.desktop;
import std;

let TERM_TOOL_BASE:i64=98000000;
let TERM_TOOL_END:i64=99000000;
let TERM_FIND:i64=0;
let TERM_QUERY:i64=1;
let TERM_CASE:i64=2;
let TERM_WORD:i64=3;
let TERM_REGEX:i64=4;
let TERM_PREV:i64=5;
let TERM_NEXT:i64=6;
let TERM_DISMISS:i64=7;
let TERM_COPY:i64=8;
let TERM_COPY_ID:i64=9;
let TERM_COPY_LINK:i64=10;
let TERM_OPEN_LINK:i64=11;
let TERM_SYSTEM_LINK:i64=12;
let TERM_MENU_FIND:i64=13;
let TERM_MENU_COPY:i64=14;
let TERM_MENU_COMMAND:i64=15;
let TERM_MENU_TOOLS:i64=16;
let TERM_MENU_COUNT:i64=7;
let TERM_TOOL_STRIDE:i64=24;
var next_term_tool:i64=0;

fn terminal_menu_command(index:i64) -> i64 {
    let actions=[ACT_TERM_END,ACT_SWITCH_TERM_CHAT,ACT_CLEAR_TERM,ACT_RESTART_PTY,
        ACT_TERM_RIGHT,ACT_TERM_DOWN,ACT_TERM_CLOSE];
    actions[index]
}

// A late click after a split merge must never copy a different shell's
// transcript. Use a live binding, not the current leaf number or a PID.
fn terminal_find_slot(t:LivePty&,zh:bool) -> i64 {
    let index=terminal_find_index(t.key);
    if index>=0 { term_finds[index].zh=zh; return index; }
    let slots=(TERM_TOOL_END-TERM_TOOL_BASE)/TERM_TOOL_STRIDE;
    for _ in slots {
        next_term_tool=(next_term_tool+1)%slots;
        let base=TERM_TOOL_BASE+next_term_tool*TERM_TOOL_STRIDE;
        var used=false;
        for f in term_finds { if f.base==base { used=true; break; } }
        if used { continue; }
        term_finds.push(TerminalFind {key:t.key,owner:t.worktree_id,base:base,zh:zh,..});
        return term_finds.len-1;
    }
    -1
}
fn terminal_tool_group(app:AppState&,key:i64) -> i64 {
    if app.top_view!=TopView.Workspace || app.create_modal_open || app.palette_open || app.remove_target>=0 ||
       app.file_view.open || app.review.options>=0 || app.drag_target!=DragTarget.None ||
       app.tab_drag.phase!=kgpui::DragPhase.Idle { return -1; }
    if app.floating_terminal_open {
        return if key== -app.active_worktree_id { PANE_LIMIT } else { -1 };
    }
    if key<=0 { return -1; }
    let tid=shell_tab(app,key);
    let ti=find_tab_idx(app,tid);
    if ti<0 || app.tabs[ti].kind!=PaneKind.Terminal || app.tabs[ti].worktree_id!=app.active_worktree_id { return -1; }
    let g=app.tabs[ti].group;
    let in_apps=app.apps_panel_open && app.apps_tab==AppsTab.Terminal;
    if in_apps && apps_find_tab_of_kind(app,PaneKind.Terminal)!=ti { return -1; }
    if !in_apps && (active_tab_id_for_group(app,g)!=tid || !group_visible(compute_effective_layout(app),g)) { return -1; }
    let layout=terminal_layout(app,tid);
    var plan=PanePlan {..};
    plan_shells(app,g,layout,plan);
    for i in 0..plan.count+1 {
        if layout.keys[visible_shell(layout,plan.count,i)]==key { return g; }
    }
    -1
}

fn prepare_terminal_tools(app:AppState&) {
    let key=if app.top_view==TopView.Workspace { active_terminal_key(app) } else { 0 };
    if term_find_key!=0 && term_find_key!=key { bind_terminal_find(0); }
    if app.active_editor_id==ED_TERM_FIND && term_find_key==0 { app.active_editor_id=ED_NONE; }
    for i in term_finds.len {
        term_finds[i].zh=app.zh_locale;
        term_finds[i].focused=term_find_key==term_finds[i].key && app.active_editor_id==ED_TERM_FIND;
    }
    if term_menu.key!=0 && terminal_tool_group(app,term_menu.key)<0 { close_terminal_menu(); }
}

// Prefer whole recent logical lines to a cut through a UTF-8 character,
// a control sequence, or a soft wrap. Never read the command field, input
// queue, cwd, environment or another shell when building the transcript.
let TERM_CONTEXT_ROWS:i64=200;
let TERM_CONTEXT_BYTES:i64=65536;
fn terminal_context_text(t:LivePty&) -> u8[>..] {
    var first=t.count;
    var size=t.used;
    while first>0 && t.count-first<TERM_CONTEXT_ROWS {
        let cost=pty_row(t,first-1).text.len+1;
        if size+cost>TERM_CONTEXT_BYTES { break; }
        first--;
        size+=cost;
    }
    var text:u8[>..]=[];
    for row in first..t.count+1 {
        if row>first { text.push('\n'); }
        let line=terminal_line(t,row);
        if kgpui::valid_utf8(line) { text.append(line); continue; }
        // An in-flight read can end inside a scalar. Preserve the valid
        // characters without forwarding a malformed byte to the pasteboard.
        var at=0;
        while at<line.len {
            let cp,n=kgpui::utf8_decode(line,at);
            if cp!=0xfffd || n==3 { text.append(line[at..at+n]); }
            at+=n;
        }
    }
    text
}

fn terminal_find_command(app:AppState&,ti:i64,i:i64,op:i64,now:i64) -> bool {
    let key=term_finds[i].key;
    let open=term_finds[i].open;
    if op!=TERM_FIND && !open { return false; }
    if op==TERM_DISMISS {
        let focused=term_find_key==key && app.active_editor_id==ED_TERM_FIND;
        if term_find_key==key { bind_terminal_find(0); }
        term_finds[i].open=false;
        clear_terminal_matches(term_finds[i]);
        if focused {
            app.text_drag.id=ED_NONE;
            let input=term_finds[i].input && app.terminal_editor_key==key;
            app.active_editor_id=if input { ED_TERMINAL } else { ED_NONE };
            app.pty_focused= !input;
        }
        return true;
    }
    if term_find_key==key && ed_term_find.composing { return true; }
    if active_terminal_key(app)!=key && !select_shell(app,key,now) { return false; }
    if app.active_editor_id!=ED_TERM_FIND || term_find_key!=key {
        term_finds[i].input=key>0 && app.active_editor_id==ED_TERMINAL && app.terminal_editor_key==key;
        bind_terminal_find(key);
    }
    app.pty_focused=false;
    app.active_editor_id=ED_TERM_FIND;
    term_finds[i].open=true;
    term_finds[i].focused=true;
    if op==TERM_FIND {
        let _=ed_term_find.select_range(0,max(0,ed_term_find.boundaries.len-1));
    }
    if op==TERM_CASE { term_finds[i].exact= !term_finds[i].exact; }
    if op==TERM_WORD { term_finds[i].whole= !term_finds[i].whole; }
    if op==TERM_REGEX { term_finds[i].pattern= !term_finds[i].pattern; }
    if op>=TERM_CASE && op<=TERM_REGEX { term_finds[i].revision= -1; }
    sync_terminal_find(app.terminals[ti],term_finds[i]);
    let n=term_finds[i].matches.len;
    if n>0 && (op==TERM_NEXT || op==TERM_PREV) {
        term_finds[i].index=(term_finds[i].index+n+(if op==TERM_PREV { -1 } else { 1 }))%n;
        term_finds[i].reveal=true;
    }
    true
}

fn terminal_tool_handles(app:AppState&,act:i64) -> bool {
    (act>=TERM_TOOL_BASE && act<TERM_TOOL_END) ||
    ((act==ACT_FIND || act==ACT_FIND_NEXT || act==ACT_FIND_PREV || act==ACT_FIND_CASE || act==ACT_FIND_CLOSE) &&
      active_pane_is_terminal(app))
}
fn terminal_tool_with_clipboard<F>(app:AppState&,act:i64,now:i64) -> bool {
    if !terminal_tool_handles(app,act) { return false; }
    var i:i64= -1;
    var op:i64= -1;
    if act>=TERM_TOOL_BASE {
        for j in term_finds.len {
            if act>=term_finds[j].base && act<term_finds[j].base+TERM_TOOL_STRIDE {
                i=j;
                op=act-term_finds[j].base;
                break;
            }
        }
    } else {
        let key=active_terminal_key(app);
        if terminal_tool_group(app,key)<0 { return false; }
        let ti=terminal_slot(app,key);
        if ti<0 { return false; }
        i=terminal_find_slot(app.terminals[ti],app.zh_locale);
        op=if act==ACT_FIND { TERM_FIND } else if act==ACT_FIND_CASE { TERM_CASE }
           else if act==ACT_FIND_PREV { TERM_PREV } else if act==ACT_FIND_NEXT { TERM_NEXT } else { TERM_DISMISS };
    }
    if i<0 || op>=TERM_MENU_TOOLS+TERM_MENU_COUNT || term_finds[i].owner!=app.active_worktree_id { return false; }
    let key=term_finds[i].key;
    let ti=terminal_index(app,key);
    let g=terminal_tool_group(app,key);
    if ti<0 || g<0 || app.terminals[ti].worktree_id!=app.active_worktree_id { return false; }
    if op>=TERM_COPY_ID && term_menu.key!=key { return false; }
    if op>=TERM_MENU_COMMAND {
        if !term_menu.context || key<=0 { return false; }
        close_terminal_menu();
        if !select_shell(app,key,now) { return false; }
        if op>=TERM_MENU_TOOLS {
            let command=terminal_menu_command(op-TERM_MENU_TOOLS);
            if command>=ACT_TERM_RIGHT && command<=ACT_TERM_ZOOM { return shell_command(app,command,now); }
            return terminal_control(app,command,now);
        }
        bind_terminal_input(app,key);
        app.active_editor_id=ED_TERMINAL;
        app.pty_focused=false;
        return true;
    }
    if op==TERM_MENU_COPY { op=TERM_COPY; }
    if op==TERM_MENU_FIND { op=TERM_FIND; }
    if op<=TERM_DISMISS {
        close_terminal_menu();
        return terminal_find_command(app,ti,i,op,now);
    }
    if op==TERM_OPEN_LINK || op==TERM_SYSTEM_LINK { return terminal_open_link(app,g,op==TERM_SYSTEM_LINK,now); }
    let zh=app.zh_locale;
    if op==TERM_COPY_LINK && term_menu.url.len==0 { return false; }
    var text=if op==TERM_COPY { terminal_context_text(app.terminals[ti]) }
             else if op==TERM_COPY_ID { str(key) } else { str(term_menu.url) };
    if op!=TERM_COPY_LINK { close_terminal_menu(); }
    let ok=text.len>0 && kgpui::clipboard_text_valid(text) && F(&text);
    if !ok {
        show_toast(app,if text.len==0 { tr(zh,"暂无终端输出","No terminal output") }
            else { tr(zh,"复制失败","Copy failed") },true,now);
    }
    true
}
fn terminal_tool_action(app:AppState&,act:i64,now:i64) -> bool {
    terminal_tool_with_clipboard(app,act,now) { bytes => desktop::exchange_clipboard(true,bytes) }
}

// Run before PTY forwarding. Flush queued text to its original editor
// before Return, Escape or a new Cmd-F can change the input owner.
fn terminal_tool_event(app:AppState&,tree:kgpui::Tree&,e:gfx::Event,pending:gfx::Event[>..<]&,now:i64) -> bool {
    if app.top_view!=TopView.Workspace || app.palette_open || app.create_modal_open { return false; }
    if term_menu.key!=0 {
        if e.kind==gfx::EVENT_KEY || e.kind==gfx::EVENT_TEXT || e.kind==gfx::EVENT_FOCUS_LOST || e.kind==gfx::EVENT_MOUSE_WHEEL {
            if e.kind!=gfx::EVENT_KEY || e.down { close_terminal_menu(); }
            return true;
        }
        if e.kind==gfx::EVENT_MOUSE_BUTTON && e.down {
            if hit_element_bounds(tree,TERM_MENU_NODE,e.x,e.y,0,0) { return true; }
            close_terminal_menu();
            return true;
        }
    }
    if e.kind==gfx::EVENT_MOUSE_BUTTON && e.down {
        if e.button==gfx::MOUSE_LEFT && term_find_key!=0 && app.active_editor_id==ED_TERM_FIND &&
           text_pointer(app,tree,ED_TERM_FIND,ed_term_find,tl_term_find,e.x,e.y,max(1,e.clicks),(e.mods & gfx::MOD_SHIFT)!=0) { return true; }
        return terminal_tool_pointer(app,tree,e,now);
    }
    if e.kind!=gfx::EVENT_KEY || !e.down || !active_pane_is_terminal(app) { return false; }
    let key=active_terminal_key(app);
    let i=terminal_find_index(key);
    let focused=term_find_key==key && app.active_editor_id==ED_TERM_FIND;
    let cmd=(e.mods & gfx::MOD_GUI)!=0;
    let ctrl=(e.mods & gfx::MOD_CTRL)!=0;
    let alt=(e.mods & gfx::MOD_ALT)!=0;
    let shift=(e.mods & gfx::MOD_SHIFT)!=0;
    let sc=e.scancode;
    var act:i64=0;
    if (cmd || ctrl) && !alt && !shift && sc==gfx::scancode("F") { act=ACT_FIND; }
    else if i>=0 && term_finds[i].open {
        if sc==gfx::scancode("Escape") { act=ACT_FIND_CLOSE; }
        else if (cmd && sc==gfx::scancode("G")) || (focused && (sc==gfx::scancode("Return") || sc==gfx::scancode("KP Enter"))) {
            act=if shift { ACT_FIND_PREV } else { ACT_FIND_NEXT };
        } else if focused && alt && !cmd && !ctrl {
            if sc==gfx::scancode("C") { act=ACT_FIND_CASE; }
            if sc==gfx::scancode("W") { act=term_finds[i].base+TERM_WORD; }
            if sc==gfx::scancode("R") { act=term_finds[i].base+TERM_REGEX; }
        }
    }
    if act==0 { return false; }
    if pending.len>0 {
        if focused { let _=desktop::edit_batch(ed_term_find,pending,true); }
        else if app.active_editor_id>0 { let _=editor_edit_events(app.active_editor_id,pending); }
        pending.clear();
    }
    if focused && ed_term_find.composing {
        if act==ACT_FIND_CLOSE { ed_term_find.cancel_composition(); }
        return true;
    }
    terminal_tool_action(app,act,now)
}
