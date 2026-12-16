namespace kwrok;
import src.ui.terminal_find;
import kgpui;
import math;
import std;

// Orca-aesthetic Real Interactive macOS POSIX PTY Terminal Pane (`LivePty` running `/bin/zsh -i`).
// Matches Orca's `chat-or-terminal.poster.jpg` seamless `#161616` studio canvas + direct keystroke forwarding!

fn term_tone_color(tone: i64, th: Theme) -> kgpui::Rgba {
    if tone == 1 { return th.ink_muted; }
    if tone == 2 { return th.ready; }
    if tone == 3 { return th.danger; }
    if tone == 4 { return th.amber; }
    if tone == 5 { return th.focus_ring; }
    if tone == 6 { return th.ai_accent; }
    if tone == 7 { return th.ink_primary; }
    th.ink_secondary
}

// Keep each logical line intact for reflow when a split divider moves.
// A cluster is indivisible, including combining marks and emoji joiners.
fn terminal_cluster(s: const u8[:], i: i64) -> i64, i64 {
    if s[i] < 128 && (i+1 == s.len || s[i+1] < 128) { return i+1,1; }
    let cp, n = kgpui::utf8_decode(s,i);
    let next = max(i+1,kgpui::next_grapheme(s,i));
    let wide = (cp >= 0x1100 && cp <= 0x115f) || (cp >= 0x2e80 && cp <= 0xa4cf) ||
        (cp >= 0xac00 && cp <= 0xd7a3) || (cp >= 0xf900 && cp <= 0xfaff) ||
        (cp >= 0xfe10 && cp <= 0xfe6f) || (cp >= 0xff01 && cp <= 0xff60) ||
        (cp >= 0xffe0 && cp <= 0xffe6) || (cp >= 0x1f000 && cp <= 0x1faff) ||
        (cp >= 0x20000 && cp <= 0x3fffd) || (next > i+n && s[i+n] == 0xef);
    return next, if wide { 2 } else { 1 };
}

fn terminal_segment(s: const u8[:], start: i64, cols: i64) -> i64, i64 {
    var i = start;
    var cells = 0;
    while i < s.len {
        let next, width = terminal_cluster(s,i);
        if cells+width > cols && i > start { break; }
        i = next;
        cells += width;
    }
    return i,cells;
}

fn terminal_rows_for(s: const u8[:], cols: i64) -> i64 {
    if s.len <= cols { return 1; }
    var i = 0;
    var lines = 0;
    while i < s.len {
        let next, cells = terminal_segment(s,i,cols);
        i = next;
        lines++;
    }
    lines
}

fn terminal_reflow(t: LivePty&) -> i64 {
    if t.wrap_cols == t.cols && t.wrap_revision == t.revision { return t.wrap_total; }
    var count = terminal_rows_for(t.cur_line[..t.used],t.cols);
    for j in t.count {
        let i = (t.first+j)%PTY_ROWS;
        if t.history[i].wrap_cols != t.cols {
            t.history[i].wrap_count = terminal_rows_for(t.history[i].text,t.cols);
            t.history[i].wrap_cols = t.cols;
        }
        count += t.history[i].wrap_count;
    }
    t.wrap_cols = t.cols;
    t.wrap_total = count;
    t.wrap_revision = t.revision;
    count
}

// One clipped canvas per terminal. Only visible rows enter the scene, even
// when several independent shells have accumulated thousands of lines.
fn terminal_screen(ui: kgpui::Elements&, parent: i64, t: LivePty&, th: Theme, group: i64, leaf: i64=0) {
    let sid = terminal_scroll_id(t.key);
    let fi=terminal_find_index(t.key);
    if fi>=0 && term_finds[fi].open {
        sync_terminal_find(t,term_finds[fi]);
        build_terminal_find(ui,parent,th,term_finds[fi]);
    }
    var surface=kgpui::div(sid).track_scroll(kgpui::scroll_handle(sid))
        .flex_col().flex_1().w_full().min_w(0).min_h(0).px(12).py(8).overflow_hidden().bg(th.editor_surface)
        .accessible(kgpui::Role.Region).on_click(terminal_action(group,ACT_FOCUS_PTY,leaf));
    surface.cursor=kgpui::CursorStyle.IBeam;
    let _ = ui.container(parent,surface,str("Terminal ",t.key," output")) { u, screen =>
        let id = uid();
        let _ = u.child(screen,kgpui::div(id).w_full().h(terminal_reflow(t)*TERM_ROW_H).flex_shrink_0());
        let _ = paint_index.insert(id,paint_slots.len);
        paint_slots.push(PaintSlot { node_id: id, kind: PAINT_TERMINAL, a: t.key, .. });
    };
    if fi>=0 && term_menu.key==t.key { build_terminal_menu(ui,parent,th,term_finds[fi]); }
}

fn paint_terminal(t: LivePty&, scene: kgpui::Scene&, mask: kgpui::Rect, box: kgpui::Rect, th: Theme, caret: bool, focused:bool=false) {
    let total = terminal_reflow(t);
    let fi=terminal_find_index(t.key);
    let marks=fi>=0 && term_finds[fi].open && term_finds[fi].revision==t.revision && term_finds[fi].matches.len>0;
    let first = clamp(((mask.y-box.y)/TERM_ROW_H) as! i64,0,total-1);
    let last = min(total,first+2+(mask.h/TERM_ROW_H) as! i64);
    var visual = 0;
    for i in 0..t.count+1 {
        if visual >= last { break; }
        let current = i == t.count;
        let row = pty_row(t,i);
        if !current && visual+row.wrap_count <= first { visual += row.wrap_count; continue; }
        let text = if current { t.cur_line[..t.used] } else { row.text };
        let tone = if current { t.cur_tone } else { row.tone };
        var link=terminal_next_url(text,0);
        var start = 0;
        while visual < last {
            let end, cells = terminal_segment(text,start,t.cols);
            if visual >= first {
                let y = box.y+visual*TERM_ROW_H;
                if end > start {
                    let line_box=kgpui::Rect {box.x,y,box.w,TERM_ROW_H};
                    if marks { paint_terminal_matches(scene,mask,line_box,th,text,i,start,end,term_finds[fi]); }
                    if link.len>0 { paint_terminal_urls(scene,mask,line_box,th,text,start,end,link); }
                    let line = if kgpui::valid_utf8(text[start..end]) { text[start..end] } else { "…" };
                    scene.label(mask,line_box,term_tone_color(tone,th).ink,line,FS_MONO,true);
                    scene.commands[scene.commands.len-1].monospace = true;
                }
                let cursor_row=if t.alt_screen { i==t.cur_row } else { current };
                if cursor_row && (focused || caret) && t.running && t.cur_col >= start && (t.cur_col < end || end == text.len) {
                    let off, col = terminal_segment(text[..min(end,t.cur_col)],start,t.cols);
                    var x = box.x+min(max(0.0,box.w-3.0),(col+max(0,t.cur_col-end))*TERM_COL_W);
                    let marked=term_preedit_key==t.key && term_preedit.len>0;
                    if marked {
                        let tail, width=terminal_segment(term_preedit,0,t.cols);
                        let w=min(box.w,width*TERM_COL_W);
                        x=max(box.x,min(x,box.x+box.w-w-2));
                        let mark_box=kgpui::Rect {x,y,w,TERM_ROW_H};
                        scene.draw(mask,mark_box,th.editor_surface.ink,kgpui::Paint.Fill {0});
                        scene.label(mask,mark_box,th.ink_primary.ink,term_preedit[..tail],FS_MONO,true);
                        scene.commands[scene.commands.len-1].monospace=true;
                        scene.draw(mask,kgpui::Rect {x,y+TERM_ROW_H-1,w,1},th.ink_secondary.ink,kgpui::Paint.Fill {0});
                        x+=w;
                    }
                    let rect=kgpui::Rect {x,y+2.0,2.0,TERM_ROW_H-4.0};
                    terminal_ime_rect=kgpui::intersection(mask,rect);
                    if caret || marked { scene.draw(mask,rect,th.ink_primary.ink,kgpui::Paint.Fill { 1.0 }); }
                }
            }
            visual++;
            if end >= text.len { break; }
            start = end;
        }
    }
}

let TERM_DRAG_NODE: i64 = 74000000;
let TERM_CLOSE_NODE: i64 = 73200000;

fn shell_hint_label(zh: bool, action: i64, zoom: bool) -> const u8[:] {
    if action==ACT_TERM_RIGHT { return tr(zh,"终端向右分屏","Split terminal right"); }
    if action==ACT_TERM_DOWN { return tr(zh,"终端向下分屏","Split terminal down"); }
    if action==ACT_TERM_CLOSE { return tr(zh,"关闭当前终端","Close terminal pane"); }
    if action==ACT_RESTART_PTY { return tr(zh,"重启终端","Restart terminal"); }
    if action==ACT_TERM_NEXT { return tr(zh,"下一个终端","Next terminal pane"); }
    if action==ACT_PTY_CTRL_C { return tr(zh,"中断命令","Interrupt command"); }
    if action==ACT_TERM_END { return tr(zh,"跳至最新输出","Jump to latest output"); }
    if action==ACT_SWITCH_TERM_CHAT { return tr(zh,"切换到对话","Switch to chat"); }
    if action==ACT_TERM_ZOOM {
        if zoom { return tr(zh,"恢复终端布局","Restore terminal layout"); }
        return tr(zh,"放大当前终端","Maximize terminal pane");
    }
    ""
}

fn build_terminal_pane(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, tab: TabItem, pane_w: f32) {
    let layout=terminal_layout(app,tab.id);
    if layout.tree.count==0 { build_shell(ui,parent,app,th,tab,layout,0,pane_w,false); return; }
    var plan=PanePlan { .. };
    plan_shells(app,tab.group,layout,plan);
    let canvas=kgpui::div(uid()).relative().flex_1().w_full().h_full().min_w(0).min_h(0).overflow_hidden().bg(th.border_subtle);
    let _=ui.container(parent,canvas) { u, root =>
        for i in 0..plan.count+1 {
            let box=plan.frames[i];
            let index=visible_shell(layout,plan.count,i);
            let cell=kgpui::div(uid()).absolute().left(box.x).top(box.y).w(box.w).h(box.h).flex_col().overflow_hidden();
            let _=u.container(root,cell) { u2, area =>
                build_shell(u2,area,app,th,tab,layout,index,box.w,plan.count<layout.tree.count);
            };
        }
        for i in 1..plan.count+1 {
            let active=app.drag_target==DragTarget.TerminalCut && app.drag_terminal_tab==tab.id && app.drag_cut==i;
            build_seam(u,root,th,TERM_CUT_NODE+tab.group*PANE_LIMIT+i,plan.seams[i],plan.down[i],active);
        }
    };
}

fn build_shell(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, tab: TabItem,
               layout: TerminalLayout, leaf: i64, pane_w: f32, folded: bool) {
    let g=tab.group;
    let key=layout.keys[leaf];
    let i = terminal_slot(app,key);
    if i < 0 { return; }
    let fi=terminal_find_index(key);
    let live = app.terminals[i].running;
    let beside_chat = app.apps_panel_open && app.apps_tab == AppsTab.Terminal;
    let editing = app.terminal_editor_key == key && (beside_chat || app.focused_group == g) && !app.floating_terminal_open;
    let dir = if app.terminals[i].cwd_bytes.len > 0 { app.terminals[i].cwd_bytes } else { active_worktree_dir(app) };
    let status = if live { str("PID ",app.terminals[i].child_pid) }
        else if app.terminals[i].attempted { str(tr(app.zh_locale,"已退出","Exited")) }
        else { str(tr(app.zh_locale,"未启动","Idle")) };
    let pane = kgpui::div(uid()).relative().flex_col().flex_1().w_full().h_full().min_w(0).min_h(0).overflow_hidden().bg(th.editor_surface);
    let _ = ui.container(parent,pane) { u, root =>
        let selected=editing && layout.tree.count>0;
        let _ = u.container(root,kgpui::div(uid()).flex_row().items_center().w_full().h(PANE_HEADER_H).px(8).gap(4)
            .flex_shrink_0().overflow_hidden().bg(th.bg_canvas).border_b_1().border_color(if selected { th.codex_accent_border } else { th.border_subtle })
            .on_click(terminal_action(g,ACT_FOCUS_PTY,leaf))) { u2, hdr =>
            if layout.tree.count>0 {
                let _=u2.child(hdr,kgpui::div(uid()).w(2).h(13).rounded_full()
                    .bg(if selected { th.codex_accent } else { th.bg_canvas }).flex_shrink_0());
            }
            let _ = el_status_dot(u2,hdr,if live { AgentStatus.Ready } else { AgentStatus.Idle },th);
            if folded {
                let _=el_pill_btn(u2,hdr,str(leaf+1,"/",layout.tree.count+1),0,th,terminal_action(g,ACT_TERM_NEXT,leaf),false,false,22,"Next terminal pane");
            }
            var caption=kgpui::div(TERM_DRAG_NODE+key).flex_row().flex_1().min_w(0).h_full().items_center().gap(6).overflow_hidden();
            if layout.tree.count>0 {
                caption=caption.on_drag(TAB_DRAG_KIND,-key).on_click(terminal_action(g,ACT_FOCUS_PTY,leaf));
                caption.cursor=if app.tab_drag.payload == -key { kgpui::CursorStyle.ClosedHand } else { kgpui::CursorStyle.OpenHand };
            }
            let _=u2.container(hdr,caption,if layout.tree.count>0 { "Drag terminal to tab bar" } else { "Terminal directory" }) { u3, label =>
                if !folded || pane_w>=390 { let _=el_nowrap(u3,label,status,FS_XS,th.ink_secondary,500); }
                let _=el_label_grow(u3,label,if pane_w<640 { path_basename(dir) } else { dir },FS_XS,th.ink_muted);
            };
            if pane_w>=610 { let _=el_nowrap(u2,hdr,str(app.terminals[i].cols," × ",app.terminals[i].rows),FS_XS,th.ink_faint); }
            if !app.terminals[i].follow {
                let _=el_icon_btn(u2,hdr,ICON_CHEVRON_DOWN,th,terminal_action(g,ACT_TERM_END,leaf),true,22,13,"Jump to latest output");
            }
            if fi>=0 && (pane_w>=292 || !folded) {
                let act=term_finds[fi].base+TERM_FIND;
                let _=el_icon_btn(u2,hdr,ICON_SEARCH,th,act,term_finds[fi].open,23,13,
                    tr(app.zh_locale,"在终端中查找 ⌘F","Find in terminal ⌘F"),terminal_tool_node(act));
            }
            if fi>=0 && pane_w>=390 {
                let act=term_finds[fi].base+TERM_COPY;
                let _=el_icon_btn(u2,hdr,ICON_COPY,th,act,false,23,13,
                    tr(app.zh_locale,"复制终端上下文","Copy terminal context"),terminal_tool_node(act));
            }
            if live && pane_w>=368 { let _=el_pill_btn(u2,hdr,"^C",0,th,terminal_action(g,ACT_PTY_CTRL_C,leaf),false,false,22,"Interrupt command"); }
            if pane_w>=428 { let _=el_pill_btn(u2,hdr,tr(app.zh_locale,"清屏","Clear"),0,th,terminal_action(g,ACT_CLEAR_TERM,leaf),false,false,22,"Clear terminal"); }
            let _=el_icon_btn(u2,hdr,if live { ICON_REFRESH } else { ICON_PLAY },th,terminal_action(g,ACT_RESTART_PTY,leaf),false,23,13,"Restart terminal");
            if pane_w>=545 {
                let _=el_icon_btn(u2,hdr,ICON_MSG_SQUARE,th,terminal_action(g,ACT_SWITCH_TERM_CHAT,leaf),false,23,14,"Switch to chat");
            }
            let _=el_icon_btn(u2,hdr,ICON_SPLIT_H,th,terminal_action(g,ACT_TERM_RIGHT,leaf),false,23,14,"Split terminal right ⌘D");
            if pane_w>=264 {
                let _=el_icon_btn(u2,hdr,ICON_SPLIT_V,th,terminal_action(g,ACT_TERM_DOWN,leaf),false,23,14,"Split terminal down ⇧⌘D");
            }
            if layout.tree.count>0 {
                let _=el_icon_btn(u2,hdr,if layout.zoom { ICON_COLLAPSE } else { ICON_EXPAND },th,terminal_action(g,ACT_TERM_ZOOM,leaf),
                    layout.zoom,23,13,if layout.zoom { "Restore terminal layout" } else { "Maximize terminal pane" });
            }
            if !tab.pinned || layout.tree.count>0 {
                let _=el_icon_btn(u2,hdr,ICON_CLOSE,th,terminal_action(g,ACT_TERM_CLOSE,leaf),false,23,13,"Close terminal pane",TERM_CLOSE_NODE+g*PANE_LIMIT+leaf);
            }
        };
        terminal_screen(u,root,app.terminals[i],th,g,leaf);
        // Only the explicit command editor gets a field. It floats over the
        // PTY so returning focus to the prompt never resizes the shell.
        if editing && app.active_editor_id==ED_TERMINAL {
            let _ = u.container(root,kgpui::div(uid()).absolute().left(0).bottom(0).h(46).flex_row().items_center().w_full().min_w(0).px(12).py(8).gap(8).flex_shrink_0()
                .bg(th.bg_canvas).border_t_1().border_color(th.border_subtle)) { u2, bar =>
                let _ = el_icon(u2,bar,ICON_CHEVRON_RIGHT,12,if live { th.ready } else { th.ink_muted });
                let ph = tr(app.zh_locale,"输入命令，回车执行","Enter a command");
                let _ = u2.container(bar,kgpui::div(uid()).flex_1().min_w(0)) { u3, ew =>
                    let _ = el_editor_box(u3,ew,ED_TERMINAL,app,th,ph,29,FS_MONO,th.bg_composer,true);
                };
                let ready = live && trim_slice(ed_terminal.text).len > 0;
                let _ = el_circle_btn(u2,bar,ICON_SEND,28,if ready { th.accent_bg } else { th.bg_elevated },th.accent_hover,
                    if ready { th.accent_fg } else { th.ink_muted },if ready { terminal_action(g,ACT_RUN_TERM,leaf) } else { 0 },"Run terminal command");
                let _=el_icon_btn(u2,bar,ICON_CLOSE,th,terminal_action(g,ACT_FOCUS_PTY,leaf),false,23,13,
                    tr(app.zh_locale,"收起命令栏 Esc","Hide command field Esc"));
            };
        }
    };
}
