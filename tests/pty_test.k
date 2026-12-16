import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import os;
import kwrok from "..";

extern fn foreground_group(fd: i32) -> i32 = "tcgetpgrp";

fn check(ok: bool, message: const u8[:]) {
    if !ok { abort(message); }
}

fn contains_line(app: kwrok::AppState&, key: i64, text: const u8[:]) -> bool {
    let index = kwrok::terminal_index(app,key);
    if index < 0 { return false; }
    for j in app.terminals[index].count {
        let row = kwrok::pty_row(app.terminals[index],j);
        if kwrok::str_eq(kwrok::trim_slice(row.text),text) { return true; }
    }
    false
}

fn expect_line(app: kwrok::AppState&, key: i64, text: const u8[:]) {
    for _ in 0..250 {
        let _ = kwrok::poll_terminals(app);
        if contains_line(app,key,text) { return; }
        sleep_ms(12);
    }
    let i = kwrok::terminal_index(app,key);
    if i >= 0 {
        for j in min(10,app.terminals[i].count) {
            kwrok::out_line(kwrok::pty_row(app.terminals[i],app.terminals[i].count-1-j).text);
        }
    }
    abort(str("missing shell output ",text));
}

fn action(app: kwrok::AppState&, act: i64) {
    check(kwrok::handle_action(app,act,100),str("action failed ",act));
}

fn pid(app: kwrok::AppState&, key: i64) -> i32 {
    let index = kwrok::terminal_index(app,key);
    check(index>=0,"terminal missing");
    app.terminals[index].child_pid
}

fn prompt_input(app:kwrok::AppState&,key:i64) {
    var host=desktop::Host {..};
    var tree=kgpui::Tree {..};
    check(kwrok::terminal_keyboard_focus(app) && !app.apps_panel_open,"tab failed to claim PTY keys");
    check(kwrok::paste_terminal(app,"echo direct-",102),"terminal paste into tab");
    let enter=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Return") as i32,down:true,..};
    let mark=gfx::Event {kind:desktop::PREEDIT,codepoint:0,..};
    check(kwrok::dispatch_input(app,host,tree,[mark],[desktop::Mark {0,0,5,5,0}],"zhong",false,103) &&
        kwrok::term_preedit_key==key && kwrok::term_preedit=="zhong","missing PTY preedit");
    check(kwrok::dispatch_input(app,host,tree,[mark,enter,gfx::Event {kind:gfx::EVENT_TEXT,codepoint:0x4e2d,..},enter],
        [desktop::Mark {0,0,0,0,0}],"",false,104) && kwrok::term_preedit_key==0,"committing PTY IME");
    expect_line(app,key,"direct-中");
    check(!kwrok::paste_terminal(app,"x\x1b[201~",105),"allowed paste to end its own bracket");
    kwrok::out_line("PASS keyboard, paste, and IME confirmation in an ordinary terminal tab");
}

fn unicode_terminal() {
    var t=kwrok::LivePty {rows:4,cols:32,..};
    defer kwrok::pty_release(t);
    let prompt="leon@LeondeMac-Mini 闲聊 % ";
    let redraw=str("%                               \r \r\r\x1b[0m\x1b[J",prompt,"\x1b[K\x1b[?2004h");
    for i in redraw.len {
        kwrok::pty_feed_bytes(t,redraw[i..i+1]);
        check(kgpui::valid_utf8(t.cur_line[..t.used]),"read exposed an incomplete UTF-8 prompt");
    }
    check(t.cur_line[..t.used]==prompt && t.cur_col==27 && t.bracketed_paste,"zsh prompt cells");
    var scene=kgpui::Scene {..};
    let rect=kgpui::Rect {5,8,224,56};
    t.running=true;
    kwrok::paint_terminal(t,scene,rect,rect,kwrok::dark_theme(),true,true);
    check(scene.bytes==prompt && kwrok::terminal_ime_rect==(kgpui::Rect {194,8,7,14}),"Chinese prompt and caret grid");
    check(scene.commands[0].ink==kwrok::dark_theme().ink_primary.ink,"dim prompt");
    t.running=false;
    kwrok::pty_feed_bytes(t,"中文\x08\x08  \x08\x08\x1b[K");
    check(t.cur_col==29 && t.cur_line[..t.used]==str(prompt,"中"),"zsh wide backspace");
    kwrok::pty_feed_bytes(t,"\r\x1b[2K甲乙z\x1b[2GQ");
    check(t.cur_line[..t.used]==" Q乙z","partial wide overwrite");
    kwrok::pty_feed_bytes(t,"\x1b[2P");
    check(t.cur_line[..t.used]==" Qz","delete wide character");
    kwrok::pty_feed_bytes(t,"\r\x1b[K");
    let mixed="é👩‍💻闲聊";
    for i in mixed.len { kwrok::pty_feed_bytes(t,mixed[i..i+1]); }
    check(t.cur_line[..t.used]==mixed && t.cur_col==7,"split combining and joined emoji");
    kwrok::pty_feed_bytes(t,"\x1b[4D\x1b[2X");
    check(t.cur_line[..t.used]=="é👩‍💻  聊","erase after joined glyph");
    kwrok::pty_feed_bytes(t,"\r\x1b[Kleft\xf0\x9f\x1b[0mright");
    check(t.cur_line[..t.used]=="left�right" && t.cur_col==10,"invalid bytes hid neighboring text or ANSI");
    t.cols=8;
    kwrok::pty_feed_bytes(t,"\x1b[?1049h1234567闲聊\x1b[2;3H中");
    check(kwrok::pty_row(t,0).text=="1234567" && kwrok::pty_row(t,1).text=="闲中" &&
        t.cur_row==1 && t.cur_col==4,"alternate screen wide wrap or edit");
    kwrok::pty_feed_bytes(t,"\x1b[2D\x1b[K\x1b[4;1H中文测试");
    check(kwrok::pty_row(t,1).text=="闲" && t.cur_line[..t.used]=="中文测试","last column scrolled too soon");
    kwrok::pty_feed_bytes(t,"\x1b[?1049l!");
    check(t.cur_line[..t.used]=="left�right!" && t.cur_col==11,"restore main display column");
    kwrok::pty_clear(t);
    var large:u8[>..]=[];
    large.resize(kwrok::PTY_LINE_BYTES-1,'x');
    large.append("中文");
    kwrok::pty_feed_bytes(t,large);
    check(t.count==1 && kwrok::pty_row(t,0).text.len==kwrok::PTY_LINE_BYTES-1 &&
        t.cur_line[..t.used]=="中文" && t.cur_col==4,"byte cap split a glyph");
    kwrok::out_line("PASS streamed Unicode prompts, display-cell editing, cursor, alternate screen and bounded rows");
}

fn finder_terminal() {
    var dir:u8[>..]=[];
    check(temp_dir(dir),"temporary test directory");
    let cwd=str(dir,"/kwork-pty-",getpid(),"-闲聊");
    check(make_dir(cwd),"create Chinese working directory");
    defer { let _=delete_dir(cwd); }
    for name in ["LANG","LC_ALL","LC_CTYPE"] { let _=unsetenv(name); }
    var t=kwrok::LivePty {..};
    defer kwrok::pty_release(t);
    check(kwrok::pty_spawn_zsh(t,cwd),"launch zsh without inherited locale");
    for _ in 0..250 {
        let _=kwrok::pty_poll_read(t);
        if t.bracketed_paste { break; }
        sleep_ms(12);
    }
    check(kwrok::str_contains_ci(t.cur_line[..t.used],"闲聊") && kgpui::valid_utf8(t.cur_line[..t.used]),"zsh escaped the Chinese path");
    kwrok::out_line("PASS interactive zsh in a Chinese directory with Finder's empty locale");
}

fn main() {
    unicode_terminal();
    finder_terminal();
    var wrap = kwrok::LivePty { cols: 8, .. };
    kwrok::pty_feed_bytes(wrap,"1234567中文👩‍💻éabc\n123456789");
    check(kwrok::terminal_reflow(wrap)==5,"wrap at grapheme boundaries");
    let next, cells = kwrok::terminal_segment(kwrok::pty_row(wrap,0).text,7,8);
    check(cells == 8 && kwrok::str_eq(kwrok::pty_row(wrap,0).text[7..next],"中文👩‍💻éa"),"split unicode cluster");
    wrap.cols = 32;
    check(kwrok::terminal_reflow(wrap)==2,"widen should unwrap");
    kwrok::pty_release(wrap);
    kwrok::init_editors();
    var app = kwrok::AppState { .. };
    defer kwrok::close_terminals(app);
    app.run_shells = true;
    app.viewport_w = 1600;
    app.viewport_h = 840;
    app.active_worktree_id = 1;
    app.active_project_id = 1;
    app.next_id = 90;
    app.worktrees.push(kwrok::WorktreeInfo { id: 1, project_id: 1, path: app.put_txt("/private/tmp"), .. });
    app.worktrees.push(kwrok::WorktreeInfo { id: 2, project_id: 1, path: app.put_txt("/private/var"), .. });
    app.sessions.push(kwrok::SessionInfo {id: 81,worktree_id: 1, ..});
    app.sessions.push(kwrok::SessionInfo {id: 82,worktree_id: 2, ..});
    check(kwrok::new_terminal(app,0,100),"new terminal A");
    let a = app.active_tab_g0;
    let pa = pid(app,a);
    check(pa>0,"missing interactive zsh");
    check(kwrok::send_terminal(app,"export SIDE=left; cd /; echo \"$SIDE-$$-$PWD\"\r"),"send A");
    action(app,kwrok::terminal_action(0,kwrok::ACT_TERM_INPUT));
    kwrok::editor_set(kwrok::ED_TERMINAL,"echo 左侧");
    check(kwrok::new_terminal(app,0,101),"new terminal B");
    let b = app.active_tab_g0;
    let pb = pid(app,b);
    check(a != b && pa != pb && pb>0 && kwrok::ed_terminal.text.len == 0,"new tab reused shell or command");
    expect_line(app,a,str("left-",pa,"-/"));
    check(kwrok::str_eq(app.terminals[kwrok::terminal_index(app,a)].cwd_bytes,"/"),"directory did not update");
    check(kwrok::send_terminal(app,"export SIDE=right; echo \"$SIDE-$$-$PWD\"\r"),"send B");
    expect_line(app,b,str("right-",pb,"-/private/tmp"));
    prompt_input(app,b);
    check(!contains_line(app,b,str("left-",pa,"-/")),"crossed streams");
    kwrok::editor_set(kwrok::ED_TERMINAL,"echo 右侧");
    action(app,kwrok::ACT_SELECT_TAB_BASE+a);
    check(kwrok::str_eq(kwrok::ed_terminal.text,"echo 左侧"),"lost draft");
    action(app,kwrok::ACT_RUN_TERM);
    expect_line(app,a,"左侧");
    let ai = kwrok::terminal_index(app,a);
    check(kwrok::pty_set_winsize(app.terminals[ai].master_fd,33,107),"kernel resize failed");
    check(kwrok::send_terminal(app,"stty size\r"),"send stty");
    expect_line(app,a,"33 107");
    check(kwrok::send_terminal(app,"sleep 15\r"),"start foreground command");
    let master = app.terminals[ai].master_fd;
    for _ in 0..300 {
        let _ = kwrok::poll_terminals(app);
        if foreground_group(master)>0 && foreground_group(master)!=pa { break; }
        sleep_ms(10);
    }
    check(foreground_group(master)>0 && foreground_group(master)!=pa,"no foreground job");
    action(app,kwrok::ACT_PTY_CTRL_C);
    for _ in 0..300 {
        let _ = kwrok::poll_terminals(app);
        if foreground_group(master)==pa { break; }
        sleep_ms(10);
    }
    check(foreground_group(master)==pa,"foreground job ignored Ctrl+C");
    check(kwrok::send_terminal(app,"echo \"interrupt-$$\"\r"),"post-signal command");
    expect_line(app,a,str("interrupt-",pa));
    kwrok::out_line("PASS PTY isolated command fields, environment, directories, output, kernel resize and foreground interrupt");

    action(app,kwrok::ACT_SPLIT_H);
    let _ = kwrok::new_terminal(app, 1, 100);
    let c = app.active_tab_g1;
    let pc = pid(app,c);
    check(pc>0 && pc != pa && pc != pb,"split shell missing");
    action(app,kwrok::terminal_action(0,kwrok::ACT_FOCUS_PTY));
    check(kwrok::active_terminal_key(app)==a,"screen focus went to wrong pane");
    action(app,kwrok::terminal_action(1,kwrok::ACT_TERM_INPUT));
    kwrok::editor_set(kwrok::ED_TERMINAL,"echo \"pane-$$\"");
    action(app,kwrok::terminal_action(1,kwrok::ACT_RUN_TERM));
    expect_line(app,c,str("pane-",pc));
    action(app,kwrok::terminal_action(0,kwrok::ACT_CLEAR_TERM));
    check(contains_line(app,c,str("pane-",pc)) && !contains_line(app,a,"33 107"),"clear leaked");
    action(app,kwrok::terminal_action(1,kwrok::ACT_RESTART_PTY));
    check(pid(app,c)>0 && pid(app,c)!=pc && pid(app,a)==pa && pid(app,b)==pb,"restart leaked");
    action(app,kwrok::ACT_TOGGLE_FLOATING_TERM);
    let drawer = kwrok::active_terminal_key(app);
    let pd = pid(app,drawer);
    check(drawer == -1 && pd>0 && pd != pa,"drawer not isolated");
    check(kwrok::send_terminal(app,"echo \"drawer-$$\"\r"),"drawer input");
    action(app,kwrok::ACT_CLOSE_MODALS);
    expect_line(app,drawer,str("drawer-",pd));
    action(app,kwrok::ACT_TOGGLE_FLOATING_TERM);
    check(pid(app,drawer)==pd,"drawer did not persist");
    action(app,kwrok::ACT_TOGGLE_FLOATING_TERM);
    action(app,kwrok::ACT_CLOSE_TAB_BASE+c);
    check(kwrok::terminal_index(app,c)<0 && pid(app,a)==pa,"tab close leaked");
    action(app,kwrok::ACT_SELECT_TAB_BASE+b);
    check(kwrok::str_eq(kwrok::ed_terminal.text,"echo 右侧"),"B draft not restored");
    kwrok::switch_active_worktree(app,2,110,true);
    action(app,kwrok::ACT_TOGGLE_FLOATING_TERM);
    check(kwrok::send_terminal(app,"echo \"cwd-$PWD\"\r"),"worktree 2 shell");
    expect_line(app,-2,"cwd-/private/var");
    kwrok::switch_active_worktree(app,1,120,true);
    check(app.active_tab_g0==b && app.split_layout==kwrok::SplitLayout.SplitHorizontal && pid(app,b)==pb,"restore pane layout");
    check(kwrok::relocate_tab(app,b,1,-1,122) && app.active_tab_g1 == b && pid(app,b)==pb,"move preserved shell");
    check(kwrok::relocate_tab(app,b,0,a,124) && kwrok::find_tab_idx(app,b)<kwrok::find_tab_idx(app,a) && pid(app,b)==pb,"reorder retained process");
    action(app,kwrok::ACT_TAB_KIND_NEXT);
    check(app.active_tab_g0 == a,"switch same type");
    check(kwrok::send_terminal(app,"echo \"return-$SIDE-$$-$PWD\"\r"),"worktree 1 shell");
    expect_line(app,a,str("return-left-",pa,"-/"));
    let before=app.tabs.len;
    action(app,kwrok::ACT_TERM_RIGHT);
    let right=kwrok::active_terminal_key(app);
    let pr=pid(app,right);
    check(pr>0 && right!=a && app.active_tab_g0==a && app.tabs.len==before,"right split created another tab");
    check(kwrok::send_terminal(app,"echo \"right-$$-$PWD-$SIDE\"\r"),"right input");
    expect_line(app,right,str("right-",pr,"-/-"));
    action(app,kwrok::terminal_action(0,kwrok::ACT_TERM_INPUT,1));
    kwrok::editor_set(kwrok::ED_TERMINAL,"echo 右上");
    action(app,kwrok::ACT_TERM_DOWN);
    let bottom=kwrok::active_terminal_key(app);
    let pbot=pid(app,bottom);
    check(pbot>0 && pbot!=pr && pbot!=pa,"nested child PID");
    check(kwrok::send_terminal(app,"echo \"bottom-$$\"\r"),"bottom input");
    expect_line(app,bottom,str("bottom-",pbot));
    kwrok::switch_active_worktree(app,2,131,true);
    check(kwrok::active_terminal_key(app)!=bottom,"switched worktree leaked shell");
    action(app,kwrok::ACT_SELECT_SHELL+right);
    check(app.active_worktree_id==1 && kwrok::active_terminal_key(app)==right && pid(app,bottom)==pbot,"cross-worktree terminal jump");
    check(kwrok::str_eq(kwrok::ed_terminal.text,"echo 右上"),"sibling draft lost");
    action(app,kwrok::terminal_action(0,kwrok::ACT_TERM_CLOSE,1));
    check(kwrok::terminal_index(app,right)<0 && kwrok::active_terminal_key(app)==bottom && pid(app,bottom)==pbot,"splice upper right");
    action(app,kwrok::terminal_action(0,kwrok::ACT_FOCUS_PTY,0));
    check(kwrok::active_terminal_key(app)==a && pid(app,a)==pa,"return to original shell");
    check(kwrok::send_terminal(app,"exit\r"),"exit");
    expect_line(app,a,"[zsh exited]");
    check(pid(app,a)<0 && pid(app,b)==pb,"natural exit leaked");
    action(app,kwrok::ACT_TERM_CLOSE);
    check(kwrok::terminal_slot(app,a)<0 && kwrok::active_terminal_key(app)==bottom && pid(app,bottom)==pbot,"resurrected root shell");
    action(app,kwrok::ACT_SELECT_TAB_BASE+b);
    action(app,kwrok::ACT_SELECT_TAB_BASE+a);
    check(kwrok::active_terminal_key(app)==bottom && pid(app,bottom)==pbot,"lost surviving shell");
    action(app,kwrok::ACT_TERM_DOWN);
    let last=kwrok::active_terminal_key(app);
    action(app,kwrok::ACT_CLOSE_CURRENT_TAB);
    check(kwrok::terminal_index(app,bottom)<0 && kwrok::terminal_index(app,last)<0 && kwrok::terminal_layout_index(app,a)<0,"closed tab leaked panes");
    var reaped: i32=0;
    check(kwrok::pty_waitpid(pr,reaped,1)<0 && kwrok::pty_waitpid(pbot,reaped,1)<0,"unreaped split shells");
    kwrok::out_line("PASS nested shell PID, cwd, draft, focus, splice, last survivor and tab teardown");
    let kept = kwrok::live_terminal_count(app,1);
    check(kept >= 2 && kwrok::live_terminal_count(app,2)==1,"unexpected number of live shells");
    kwrok::close_terminals(app,2);
    check(kwrok::live_terminal_count(app)==kept && pid(app,b)==pb && pid(app,drawer)==pd && kwrok::terminal_index(app,-2)<0,"owner cleanup");
    kwrok::close_terminals(app);
    check(app.terminals.len == 0,"terminal teardown");
    var status: i32 = 0;
    check(kwrok::pty_waitpid(pb,status,1) < 0 && kwrok::pty_waitpid(pd,status,1) < 0,"unreaped child");
    kwrok::out_line("PASS PTY pane focus, clear, restart, drawer, worktree restoration, tab close and child reaping");

    var vt = kwrok::LivePty { .. };
    defer kwrok::pty_release(vt);
    kwrok::pty_feed_bytes(vt,"\x1b[?200");
    kwrok::pty_feed_bytes(vt,"4h");
    check(vt.bracketed_paste,"did not accept split bracketed paste mode");
    kwrok::pty_feed_bytes(vt,"\x1b[?2004l");
    check(!vt.bracketed_paste,"did not clear bracketed paste mode");
    kwrok::pty_feed_bytes(vt,"abcd\r\x1b[K\x1b[32mgreen_ok\x1b[0m\n");
    let green = kwrok::pty_row(vt,0);
    check(green.tone == 2 && kwrok::str_eq(green.text,"green_ok"),"ANSI erase or color reset");
    for j in 0..5000 { kwrok::pty_feed_bytes(vt,str("row-",j,"\n")); }
    check(vt.count == kwrok::PTY_ROWS && kwrok::str_eq(kwrok::pty_row(vt,0).text,"row-2952") &&
        kwrok::str_eq(kwrok::pty_row(vt,vt.count-1).text,"row-4999"),"scrollback ring");
    kwrok::out_line("PASS terminal ANSI and bounded 2048-row scrollback");
}
