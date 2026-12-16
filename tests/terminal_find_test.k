import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import kwrok from "..";

// Real KGPUI trees and input, but no window, shell, native pasteboard,
// network, workspace scan or external URL handler.
var app=kwrok::AppState {..};
var host=desktop::Host {..};
var tree=kgpui::Tree {..};
var els=kgpui::Elements {..};
var scene=kgpui::Scene {..};
var copied:u8[>..<]=[];
fn check(ok:bool,why:const u8[:]) { if !ok { abort(why); } }
fn key(name:const u8[:],mods:i32=0) -> gfx::Event {
    gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode(name) as i32,mods:mods,down:true,..}
}
fn text(cp:u32) -> gfx::Event { gfx::Event {kind:gfx::EVENT_TEXT,codepoint:cp,..} }
fn input(events:const gfx::Event[:]) {
    check(kwrok::dispatch_input(app,host,tree,events,[],"",false,100),"terminal input not handled");
}
fn action(a:i64) { check(kwrok::handle_action(app,a,100),str("rejected action ",a)); }
fn copy(a:i64,ok:bool=true) -> bool {
    copied.clear();
    kwrok::terminal_tool_with_clipboard(app,a,100) { bytes =>
        if ok { copied.append(bytes); }
        ok
    }
}
fn mount() {
    let th=kwrok::active_theme(app.dark_mode);
    for _ in 0..5 {
        // prepare_terminals rebuilds workspace pane geometry. Force a single
        // center group so terminal shell splits get the full viewport width.
        app.split_layout=kwrok::SplitLayout.Single;
        let g=app.focused_group;
        let content_h=app.viewport_h-kwrok::HEADER_H;
        kwrok::prepare_terminals(app,tree);
        app.plan.count=0;
        app.plan.frames[g]=kgpui::Rect {0,0,app.viewport_w,content_h+kwrok::TABBAR_H};
        kwrok::reset_frame_uids();
        kwrok::paint_clear();
        let idx=kwrok::apps_find_tab_of_kind(app,kwrok::PaneKind.Terminal);
        let vp=kgpui::Rect {0,0,app.viewport_w,content_h};
        check(els.render_elements(tree,host.state,vp) { u =>
            let root=u.child(-1,kgpui::div(1).size_full().relative().flex_col());
            kwrok::build_terminal_pane(u,root,app,th,app.tabs[idx],app.viewport_w);
            if app.floating_terminal_open { kwrok::build_floating_terminal_drawer(u,root,app,th); }
            let _=u.measure_fonts(kwrok::live_book.ui_faces,14,1);
        },"layout failed (duplicate terminal controls?)");
        if kwrok::layout_terminals(app,tree) { continue; }
        check(els.paint_elements_with(tree,host.state,scene) { canvas,j,node =>
            kwrok::paint_custom_node(app,kwrok::live_book,th,canvas,node)
        },"terminal paint");
        return;
    }
    abort("terminal scroll/reflow failed to settle");
}
fn click(a:i64) -> i64 {
    for t in tree.targets {
        if !t.enabled || els.element_action(tree,t.id)!=a { continue; }
        let x=t.bounds.x+t.bounds.w/2;
        let y=t.bounds.y+t.bounds.h/2;
        if tree.hit_target(kgpui::Point {x,y})!=t.id { continue; }
        let _=kgpui::dispatch(host.state,tree.targets,kgpui::Input {x:x,y:y,down:true,..});
        let hit=kgpui::dispatch(host.state,tree.targets,kgpui::Input {x:x,y:y,up:true,..});
        check(els.element_action(tree,hit)==a,"wrong pointer target");
        return a;
    }
    abort(str("missing or obscured terminal action ",a));
}
fn query(q:const u8[:]) {
    kwrok::editor_set(kwrok::ED_TERM_FIND,q);
    mount();
}
fn terminal_list(first:i64) {
    mount();
    let h=kgpui::scroll_handle(kwrok::terminal_scroll_id(first));
    let before=h.bounds(tree);
    let title=kwrok::element_rect(tree,kwrok::TERMINAL_HEADER);
    let button=kwrok::element_rect(tree,kwrok::TERMINAL_TOGGLE);
    check(kwrok::apps_tab_title(app,3)=="zsh" && title.h==45 && button.w==28 &&
        button.x+button.w==title.x+title.w-12 && before.y==title.y+title.h+8,"zsh header layout");
    action(click(kwrok::ACT_APPS_TOGGLE_TERMINALS)); mount();
    let list=kwrok::element_rect(tree,kwrok::TERMINAL_LIST);
    let row=kwrok::element_rect(tree,kwrok::ACT_SELECT_SHELL+first);
    check(list.w==220 && list.y==title.y+title.h && row.h==28 && h.bounds(tree).w==before.w-220,
        "terminal list did not resize the live grid");
    kwrok::live_host.state.hover=kwrok::TERMINAL_COUNT;
    mount();
    action(click(kwrok::ACT_NEW_TERMINAL));
    kwrok::live_host.state.hover=0;
    mount();
    let second=kwrok::active_terminal_key(app);
    check(second!=first && app.terminal_editor_key==second && h.scroll_node(tree)<0,"created shell did not take input");
    action(kwrok::ACT_TERM_INPUT);
    kwrok::editor_set(kwrok::ED_TERMINAL,"draft in second shell");
    action(click(kwrok::ACT_SELECT_SHELL+first)); mount();
    check(kwrok::active_terminal_key(app)==first && kwrok::ed_terminal.text.len==0 &&
        kwrok::terminal_tool_group(app,second)<0,"hidden shell still owns input or actions");
    action(click(kwrok::ACT_SELECT_SHELL+second)); mount();
    check(kwrok::ed_terminal.text=="draft in second shell","terminal list lost a draft");
    let close=kwrok::ACT_APPS_CLOSE_BASE+3;
    action(kwrok::ACT_APPS_LAUNCHER);
    action(close);
    check(kwrok::terminal_index(app,first)>=0 && kwrok::terminal_index(app,second)>=0 &&
        app.apps_tab==kwrok::AppsTab.Empty,"inactive tab close ended a background shell");
    action(kwrok::ACT_APPS_SELECT_BASE+3);
    check(kwrok::active_terminal_key(app)==second,"reopening terminal selected a different shell");
    app.apps_fullscreen=true;
    action(kwrok::ACT_TERM_DOWN);
    let lower=kwrok::active_terminal_key(app);
    check(lower!=second,"terminal close split fixture");
    action(close); mount();
    check(kwrok::terminal_index(app,lower)<0 && kwrok::active_terminal_key(app)==second &&
        kwrok::ed_terminal.text=="draft in second shell","tab X closed a sibling or lost its draft");
    app.apps_fullscreen=false;
    action(kwrok::ACT_CLOSE_CURRENT_TAB); mount();
    check(kwrok::active_terminal_key(app)==first && !kwrok::handle_action(app,kwrok::ACT_SELECT_SHELL+second,101),
        "Cmd-W left the closed terminal selectable");
    action(click(kwrok::ACT_APPS_TOGGLE_TERMINALS)); mount();
    check(h.bounds(tree)==before && kwrok::terminal_keyboard_focus(app),"closing list lost prompt or original dimensions");
    kwrok::out_line("PASS zsh header, terminal drawer, grid reflow, creation, switching, drafts and close");
}
fn keyboard(ti:i64,fi:i64) {
    let b=kwrok::term_finds[fi].base;
    let h=kgpui::scroll_handle(kwrok::terminal_scroll_id(app.terminals[ti].key));
    kwrok::pty_feed_bytes(app.terminals[ti],"\x1b[31mWARN\x1b[0m warn\n");
    for i in 0..72 { kwrok::pty_feed_bytes(app.terminals[ti],str("line ",i,"\n")); }
    kwrok::pty_feed_bytes(app.terminals[ti],"warning\nlast warn");
    mount();
    check(h.is_scrolled_to_end(tree),"initial follow");
    let before=h.bounds(tree);
    check(kwrok::element_rect(tree,9200+kwrok::ED_TERMINAL).w==0 && kwrok::terminal_keyboard_focus(app),
        "ordinary prompt should not have a second command field");
    input([gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,down:true,button:gfx::MOUSE_RIGHT,x:before.x+10,y:before.y+18,..}]);
    mount();
    action(click(b+kwrok::TERM_MENU_COMMAND)); mount();
    check(app.active_editor_id==kwrok::ED_TERMINAL && kwrok::element_rect(tree,9200+kwrok::ED_TERMINAL).w>40 &&
        h.bounds(tree)==before,"explicit command editor resized the shell");
    input([key("Escape")]); mount();
    check(kwrok::terminal_keyboard_focus(app) && kwrok::element_rect(tree,9200+kwrok::ED_TERMINAL).w==0 &&
        h.bounds(tree)==before,"Escape failed to restore the prompt");
    kwrok::editor_set(kwrok::ED_FIND,"file search");
    kwrok::editor_set(kwrok::ED_WEB_FIND,"web search");
    input([key("F",gfx::MOD_GUI),text('w'),text('a'),text('r'),text('n')]);
    mount();
    check(!app.palette_open && !app.pty_focused && app.active_editor_id==kwrok::ED_TERM_FIND &&
        kwrok::element_rect(tree,9200+kwrok::ED_TERM_FIND).w>60,"Cmd-F must own terminal field");
    check(kwrok::term_finds[fi].matches.len==4 && kwrok::term_finds[fi].index==3 &&
        kwrok::term_finds[fi].matches[3].row==app.terminals[ti].count,"newest match includes unfinished line");
    input([key("Return")]); mount();
    check(kwrok::term_finds[fi].index==0 && h.offset(tree).y==0 && !app.terminals[ti].follow,"Return did not reveal oldest match");
    var bright=false; var muted=false;
    for cmd in scene.commands {
        if cmd.ink==kwrok::c_rgb(0xe2b55a).ink && cmd.opacity==0.5 { bright=true; }
        if cmd.ink==kgpui::gray(255) && cmd.opacity==0.15 { muted=true; }
    }
    check(bright && muted,"active/inactive terminal highlights");
    input([key("Return",gfx::MOD_SHIFT)]); mount();
    check(kwrok::term_finds[fi].index==3 && h.offset(tree).y< -400,"Shift-Return reverse wrap");
    input([key("G",gfx::MOD_GUI)]); mount();
    check(kwrok::term_finds[fi].index==0,"Cmd-G");
    input([key("G",gfx::MOD_GUI|gfx::MOD_SHIFT)]); mount();
    check(kwrok::term_finds[fi].index==3,"reverse Cmd-G");
    action(click(b+kwrok::TERM_CASE)); mount();
    check(kwrok::term_finds[fi].matches.len==3,"case toggle");
    action(click(b+kwrok::TERM_WORD)); mount();
    check(kwrok::term_finds[fi].matches.len==2,"word boundary");
    action(click(b+kwrok::TERM_WORD)); action(b+kwrok::TERM_CASE);
    action(b+kwrok::TERM_REGEX);
    query("w[a-z]+");
    check(kwrok::term_finds[fi].matches.len==4 && kwrok::term_finds[fi].matches[2].end==7,"regular expression");
    query("[");
    check(kwrok::term_finds[fi].invalid && kwrok::term_finds[fi].matches.len==0,"malformed regexp");
    query("z*");
    check(!kwrok::term_finds[fi].invalid && kwrok::term_finds[fi].matches.len==0,"zero length hits");
    action(b+kwrok::TERM_REGEX); query("warn");
    input([key("F",gfx::MOD_CTRL)]);
    check(kwrok::ed_term_find.selection==(kgpui::Selection {0,4}),"refocus and select all");
    input([text('i'),text('n'),text('g'),key("Return")]);
    check(kwrok::term_finds[fi].matches.len==1,"pending text before navigation");
    check(kwrok::ed_term_find.compose_scalars("中",1,0),"IME fixture");
    input([key("Escape")]);
    check(kwrok::term_finds[fi].open && !kwrok::ed_term_find.composing,"IME Escape closed bar");
    input([key("Escape")]); mount();
    check(!kwrok::term_finds[fi].open && app.pty_focused && app.active_editor_id==kwrok::ED_NONE,"Escape PTY focus");
    check(kwrok::ed_find.text=="file search" && kwrok::ed_web_find.text=="web search","stole another find editor");
    action(kwrok::ACT_TERM_INPUT);
    kwrok::editor_set(kwrok::ED_TERMINAL,"draft left"); mount();
    action(click(b+kwrok::TERM_FIND)); mount();
    input([text('q'),key("Escape")]);
    check(app.active_editor_id==kwrok::ED_TERMINAL && !app.pty_focused && kwrok::ed_terminal.text=="draft left","Escape contaminated command draft");
    kwrok::out_line("PASS terminal Cmd-F, live matches, scroll, paint, case/word/regex, navigation, IME and focus");
}
fn unicode_and_ring(ti:i64,fi:i64) {
    action(kwrok::ACT_FIND);
    kwrok::pty_clear(app.terminals[ti]);
    kwrok::pty_feed_bytes(app.terminals[ti],"123456中文👩‍💻é\n");
    query("👩"); check(kwrok::term_finds[fi].index<0,"split joined emoji");
    query("e"); check(kwrok::term_finds[fi].index<0,"split combining mark");
    query("中文");
    app.terminals[ti].cols=8;
    let r=kgpui::Rect {0,0,60,114};
    scene.reset();
    kwrok::paint_terminal(app.terminals[ti],scene,r,r,kwrok::light_theme(),false);
    var first=false;
    var second=false;
    for cmd in scene.commands {
        if cmd.opacity!=0.50 { continue; }
        if cmd.rect==(kgpui::Rect {42,0,14,14}) { first=true; }
        if cmd.rect==(kgpui::Rect {0,14,14,14}) { second=true; }
    }
    check(first && second,"CJK hit must span both wrapped rows");
    query("👩‍💻");
    app.terminals[ti].cols=8;
    check(kwrok::terminal_hit_row(app.terminals[ti],kwrok::term_finds[fi].matches[0])==1,"reflow visual location");
    kwrok::pty_clear(app.terminals[ti]);
    for n in kwrok::PTY_ROWS { kwrok::pty_feed_bytes(app.terminals[ti],str("row ",n,"\n")); }
    query("row 1234");
    check(kwrok::term_finds[fi].matches[0].row==1234,"history search");
    kwrok::pty_feed_bytes(app.terminals[ti],"row 1234\n");
    mount();
    check(kwrok::term_finds[fi].index==0 && kwrok::term_finds[fi].matches[0].row==1233,"eviction moved active result");
    kwrok::pty_clear(app.terminals[ti]); mount();
    check(kwrok::term_finds[fi].matches.len==0,"stale match after clear");
    var block_text:u8[>..]=[];
    block_text.resize(14000,'x');
    for _ in 0..6 { kwrok::pty_feed_bytes(app.terminals[ti],block_text); kwrok::pty_feed_bytes(app.terminals[ti],"\n"); }
    kwrok::pty_feed_bytes(app.terminals[ti],"尾部");
    query("x");
    check(kwrok::term_finds[fi].limited && kwrok::term_finds[fi].matches.len==kwrok::TERM_MATCH_LIMIT &&
        kwrok::term_finds[fi].matches[kwrok::TERM_MATCH_LIMIT-1].row==5,"bounded newest matches");
    let transcript=kwrok::terminal_context_text(app.terminals[ti]);
    check(transcript.len==4*14001+6 && kgpui::valid_utf8(transcript) && transcript[transcript.len-6..]=="尾部","bounded transcript");
    kwrok::out_line("PASS wrapped Unicode highlights, ring eviction, clearing, result and transcript limits");
}
fn splits(left:i64,ti:i64,fi:i64) {
    kwrok::pty_clear(app.terminals[ti]);
    kwrok::pty_feed_bytes(app.terminals[ti],"left LEFT\n");
    query("left");
    let lb=kwrok::term_finds[fi].base;
    action(lb+kwrok::TERM_CASE);
    action(kwrok::ACT_TERM_RIGHT);
    let right=kwrok::active_terminal_key(app);
    let ri=kwrok::terminal_index(app,right);
    let rf=kwrok::terminal_find_index(right);
    let rb=kwrok::term_finds[rf].base;
    check(right!=left && rb!=lb,"split identity");
    kwrok::pty_feed_bytes(app.terminals[ri],"中 https://example.invalid/x?q=7.\n\x1b[32mright\x1b[0m RIGHT\nnow");
    mount();
    input([key("F",gfx::MOD_GUI)]);
    check(kwrok::ed_term_find.text.len==0,"inherited sibling query");
    query("right");
    check(kwrok::term_finds[rf].matches.len==2 && kwrok::term_finds[fi].matches.len==1 && kwrok::term_finds[fi].exact,
        "per-shell search options");
    action(click(lb+kwrok::TERM_QUERY)); mount();
    check(kwrok::active_terminal_key(app)==left && kwrok::ed_term_find.text=="left" && kwrok::ed_terminal.text=="draft left","parked editor ownership");
    let snapshot=app.terminals[ri].revision;
    check(copy(click(rb+kwrok::TERM_COPY)) && copied=="中 https://example.invalid/x?q=7.\nright RIGHT\nnow" &&
        app.terminals[ri].revision==snapshot && kwrok::active_terminal_key(app)==left,"copy stale, wrong pane, ANSI or side effects");
    let area=kgpui::scroll_handle(kwrok::terminal_scroll_id(right)).bounds(tree);
    input([gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,down:true,button:gfx::MOUSE_RIGHT,x:area.x+2,y:area.y+24,..}]); mount();
    check(kwrok::term_menu.key==right && copy(click(rb+kwrok::TERM_MENU_COPY)) && kwrok::term_menu.key==0,"right-click context");
    mount();
    input([gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,down:true,button:gfx::MOUSE_LEFT,x:area.x+40,y:area.y+4,..}]); mount();
    check(kwrok::term_menu.key==right && app.web_tabs.len==0,"plain URL click navigated");
    kwrok::pty_feed_bytes(app.terminals[ri],"\nnew output");
    check(copy(click(rb+kwrok::TERM_COPY_LINK)) && copied=="https://example.invalid/x?q=7" && kwrok::term_menu.key==right,"link copy or popover lifetime");
    input([key("Escape")]); mount();
    check(kwrok::term_menu.key==0 && !copy(rb+kwrok::TERM_COPY_LINK) && kwrok::term_finds[fi].open,"stale menu");
    action(kwrok::ACT_TERM_ZOOM); mount();
    check(!copy(rb+kwrok::TERM_COPY),"hidden shell accepted copy");
    action(kwrok::ACT_TERM_ZOOM); mount();
    action(click(rb+kwrok::TERM_QUERY)); mount();
    check(kwrok::ed_term_find.text=="right","secondary search not restored");
    action(kwrok::ACT_TERM_CLOSE); mount();
    check(kwrok::terminal_find_index(right)<0 && !copy(rb+kwrok::TERM_COPY) && kwrok::terminal_find_open(left),"closed action retargeted");
    app.floating_terminal_open=true;
    app.motion.cur_floating_drawer=1;
    let drawer=kwrok::terminal_slot(app,-app.active_worktree_id);
    kwrok::pty_feed_bytes(app.terminals[drawer],"drawer only");
    input([key("F",gfx::MOD_GUI)]); query("only");
    check(kwrok::term_find_key== -app.active_worktree_id && !copy(lb+kwrok::TERM_COPY),"drawer isolation");
    input([key("Escape")]);
    check(app.floating_terminal_open && app.pty_focused,"Escape closed drawer instead of search");
    action(kwrok::ACT_APPS_SELECT_BASE+3);
    action(kwrok::ACT_APPS_CLOSE_BASE+3);
    check(app.apps_tab==kwrok::AppsTab.Empty && kwrok::terminal_index(app,left)<0 &&
        kwrok::terminal_index(app,-app.active_worktree_id)>=0,"closing the last tab left a stale shell or ended the drawer");
    kwrok::out_line("PASS split, drawer, stale actions, context copy and explicit link menu");
}
fn main() {
    kwrok::init_editors();
    kwrok::load_system_fonts(kwrok::live_book);
    app.active_worktree_id=7;
    app.active_project_id=1;
    app.next_id=80;
    app.viewport_w=1060;
    app.viewport_h=510;
    app.sidebar_open=false;
    app.apps_panel_open=false;
    app.run_shells=false;
    app.split_layout=kwrok::SplitLayout.Single;
    app.worktrees.push(kwrok::WorktreeInfo {id:7,project_id:1,..});
    app.sessions.push(kwrok::SessionInfo {id:9,worktree_id:7,..});
    action(kwrok::ACT_NEW_TERMINAL);
    let left=kwrok::active_terminal_key(app);
    terminal_list(left);
    let ti=kwrok::terminal_index(app,left);
    let fi=kwrok::terminal_find_index(left);
    keyboard(ti,fi);
    unicode_and_ring(ti,fi);
    splits(left,ti,fi);
    for t in app.terminals { check(!t.attempted && t.master_fd<0 && t.pending.len==0,"started PTY"); }
    kwrok::close_terminals(app);
    check(kwrok::term_finds.len==0 && kwrok::term_find_key==0,"terminal search leaked on close");
}
