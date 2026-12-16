namespace kwrok;
import kgpui;
import math;
import os;
import std;

let CANVAS_NEW:i64=5200;
let CANVAS_LIST:i64=5201;
let CANVAS_CHAT:i64=5202;
let CANVAS_CLEAR:i64=5203;
let CANVAS_RECENT:i64=5205;
let CANVAS_SOURCE:i64=5206;
let CANVAS_HOME:i64=5207;
let CANVAS_SIDE_OPEN:i64=181000000;
let CANVAS_DELETE:i64=182000000;
let CANVAS_ACTION_END:i64=183000000;
let CANVAS_DIVIDER:i64=74610005;
let CANVAS_RAIL:i64=74610006;
let CANVAS_CAPTION:i64=74610007;
let CANVAS_LIBRARY_NEW:i64=74610008;
let CANVAS_OPEN:i64=93100000;
let CANVAS_END:i64=94100000;
let CANVAS_HEADER:i64=74610000;
let CANVAS_SEARCH:i64=74610001;
let CANVAS_CREATE:i64=74610002;
let CANVAS_SCROLL:i64=74610003;
let CANVAS_DOCUMENT:i64=74610004;

// The transcript owns the content. Resolve IDs again on every open, including
// after a worktree switch, message rollback or conversation deletion.
struct CanvasState {
    owner:i64= -1,
    message:i64= -1,
    plan_message:i64= -1,
    library:bool=false,
    collapsed:bool=false,
    source:bool=false,
    width:f32=220,
}

// Kar stores the request in the original turn. Require both delimiters so
// a normal message starting with "Canvas" does not become a document.
let CANVAS_PROMPT="Canvas · ";
let CANVAS_ZH="\n\n请直接返回画布的 Markdown 正文，不要操作文件或运行命令。";
let CANVAS_EN="\n\nReturn only the Markdown content for this canvas. Do not modify files or run commands.";
fn canvas_request(text:const u8[:],zh:bool) -> u8[>..] {
    str(CANVAS_PROMPT,text,tr(zh,CANVAS_ZH,CANVAS_EN))
}
fn canvas_end(prompt:const u8[:]) -> i64 {
    if !str_starts_with(prompt,CANVAS_PROMPT) { return -1; }
    for suffix in [CANVAS_ZH,CANVAS_EN] {
        let end=prompt.len-suffix.len;
        if end>CANVAS_PROMPT.len && prompt[end..]==suffix { return end; }
    }
    -1
}
fn canvas_result(prompt:const u8[:],answer:const u8[:],status:const u8[:],tools:const u8[:]) -> bool {
    status=="completed" && tools!="provider_error" && tools!="stopped_by_user" &&
        canvas_end(prompt)>0 && trim_slice(answer).len>0
}
fn canvas_user_text(prompt:const u8[:]) -> const u8[:] {
    let end=canvas_end(prompt);
    if end>0 { trim_slice(prompt[CANVAS_PROMPT.len..end]) } else { prompt }
}

fn canvas_sync(app:AppState&) {
    if app.canvas.owner==app.active_worktree_id { return; }
    app.canvas=CanvasState {owner:app.active_worktree_id,..};
    editor_set(ED_CANVAS,"");
}
fn canvas_visible(app:AppState&,m:ChatMsg) -> bool {
    if !m.canvas || m.kind!=MsgKind.AssistantText || m.body.len<=0 || m.id<0 ||
       m.id>=CANVAS_END-CANVAS_OPEN || app.active_worktree_id<0 { return false; }
    let si=find_session_idx(app,m.session_id);
    if si<0 || app.sessions[si].worktree_id!=app.active_worktree_id || app.sessions[si].archived { return false; }
    let job=stream_index(app,m.session_id);
    (job<0 || app.streams[job].msg_id!=m.id) && trim_slice(app.txt(m.body)).len>0
}
fn canvas_index(app:AppState&,id:i64) -> i64 {
    if id<0 { return -1; }
    for i in app.messages.len {
        if app.messages[i].id==id && canvas_visible(app,app.messages[i]) { return i; }
    }
    -1
}
fn canvas_line(text:const u8[:]) -> const u8[:] {
    let s=trim_slice(text);
    let end=utf8_limit(s,150);
    for j in end { if s[j]==10 || s[j]==13 { return trim_slice(s[..j]); } }
    s[..end]
}
fn canvas_title(app:AppState&,mi:i64) -> const u8[:] {
    let m=app.messages[mi];
    let title=canvas_line(app.txt(m.title));
    if title.len>0 { return title; }
    let line=canvas_line(app.txt(m.body));
    let heading=chat_block(line,0,line.len);
    if heading.kind==ChatBlock.Heading && heading.body.len>0 {
        return line[heading.body.start..heading.body.start+heading.body.len];
    }
    var j=mi;
    while j>0 {
        j--;
        let prior=app.messages[j];
        if prior.session_id!=m.session_id || prior.kind!=MsgKind.UserPrompt { continue; }
        if m.kar_turn>0 && prior.kar_turn!=m.kar_turn { break; }
        let prompt=canvas_line(canvas_user_text(app.txt(prior.body)));
        if prompt.len>0 { return prompt; }
        break;
    }
    line
}
fn canvas_matches(app:AppState&,mi:i64,q:const u8[:]) -> bool {
    canvas_visible(app,app.messages[mi]) && (q.len==0 || str_contains_ci(canvas_title(app,mi),q) ||
        str_contains_ci(app.txt(app.messages[mi].body),q))
}
struct CanvasEntry { index:i64, sent:i64 }
fn canvas_rows(app:AppState&,rows:CanvasEntry[>..<]&,sidebar:bool=false) {
    rows.clear();
    let q=if sidebar { "" } else { trim_slice(ed_canvas.text) };
    for i in app.messages.len {
        if canvas_matches(app,i,q) { rows.push(CanvasEntry {i,app.messages[i].sent_at_s}); }
    }
    // Persisted turns can be loaded in conversation order after a restart.
    sort(rows) { a,b =>
        if a.sent!=b.sent { a.sent>b.sent } else { a.index>b.index }
    };
    if !sidebar && q.len==0 { while rows.len>10 { let _=rows.pop(); } }
}
fn canvas_select(app:AppState&,id:i64) -> bool {
    if canvas_index(app,id)<0 { return false; }
    canvas_sync(app);
    app.canvas.plan_message= -1;
    app.canvas.message=id;
    app.canvas.source=false;
    if app.active_editor_id==ED_CANVAS { app.active_editor_id=ED_NONE; }
    true
}
fn canvas_first(app:AppState&) -> bool {
    if app.top_view!=TopView.Workspace || !app.apps_panel_open || app.apps_tab!=AppsTab.Canvas ||
       app.canvas.owner!=app.active_worktree_id || app.canvas.message>=0 || ed_canvas.composing { return false; }
    var rows:CanvasEntry[>..<]=[];
    canvas_rows(app,rows);
    if rows.len==0 { return false; }
    let id=app.messages[rows[0].index].id;
    canvas_select(app,id)
}
// Removing a canvas only removes it from this library. Leave the original
// chat and its attachments intact, including on rollback or a reused turn.
fn canvas_hidden(dir:const u8[:],turn:i64,body:const u8[:]) -> bool {
    let marker=str(dir,"/canvas-hidden-",turn);
    if stat_kind(marker,false)!=1 || stat_size(marker,false)>32 { return false; }
    var data:u8[>..]=[];
    read_file(marker,data) && data==str(hash(body))
}
fn canvas_remove_entry(app:AppState&,mi:i64,now:i64) -> bool {
    let m=app.messages[mi];
    let si=find_session_idx(app,m.session_id);
    if si<0 || m.kar_turn<=0 || app.kar_store_dir.len==0 { return false; }
    let id=app.txt(app.sessions[si].kar_chat_id);
    if !kar_valid_id(id) { return false; }
    let dir=str(app.txt(app.kar_store_dir),"/",id);
    let lock=kar_lock_dir(dir);
    if lock<0 { return false; }
    defer kar_unlock_fd(lock);
    let body=app.txt(m.body);
    let marker=str(dir,"/canvas-hidden-",m.kar_turn);
    if !write_file_atomic(marker,str(hash(body))) {
        show_toast(app,tr(app.zh_locale,"无法从列表删除画布","Could not remove canvas from list"),true,now);
        return true;
    }
    app.messages[mi].canvas=false;
    if app.canvas.message==m.id { app.canvas.message= -1; app.canvas.source=false; }
    true
}

fn canvas_action(app:AppState&,act:i64,now:i64) -> bool {
    if app.top_view!=TopView.Workspace || !app.apps_panel_open || app.apps_tab!=AppsTab.Canvas ||
       app.create_modal_open || app.palette_open || app.floating_terminal_open { return false; }
    canvas_sync(app);
    if act==CANVAS_LIST {
        app.canvas.library=!app.canvas.library;
        return true;
    }
    if act==CANVAS_RECENT {
        if !app.canvas.library { return false; }
        app.canvas.collapsed=!app.canvas.collapsed;
        return true;
    }
    if act==CANVAS_CLEAR {
        if app.canvas.message>=0 || ed_canvas.composing || ed_canvas.text.len==0 { return false; }
        editor_set(ED_CANVAS,"");
        app.active_editor_id=ED_CANVAS;
        return true;
    }
    if act==CANVAS_HOME {
        if app.canvas.message<0 { return false; }
        app.canvas.message= -1;
        app.canvas.source=false;
        editor_set(ED_CANVAS,"");
        return true;
    }
    if act==CANVAS_SOURCE {
        if canvas_index(app,app.canvas.message)<0 { return false; }
        app.canvas.source=!app.canvas.source;
        return true;
    }
    if act>=CANVAS_SIDE_OPEN && act<CANVAS_ACTION_END {
        if !app.canvas.library || app.canvas.collapsed || ed_canvas.composing { return false; }
        let remove=act>=CANVAS_DELETE;
        let id=act-(if remove { CANVAS_DELETE } else { CANVAS_SIDE_OPEN });
        let mi=canvas_index(app,id);
        if mi<0 { return false; }
        return if remove { canvas_remove_entry(app,mi,now) } else { canvas_select(app,id) };
    }
    if act==CANVAS_CHAT {
        let mi=canvas_index(app,app.canvas.message);
        if mi<0 { return false; }
        let sid=app.messages[mi].session_id;
        if sid<=0 || sid>=ACT_SELECT_TAB_BASE-ACT_SELECT_SESS_BASE { return false; }
        return select_chat_session(app,sid,now);
    }
    if ed_canvas.composing { return false; }
    if act==CANVAS_NEW {
        if app.canvas.message>=0 && (!app.canvas.library || app.canvas.collapsed) { return false; }
        return canvas_begin(app,now);
    }
    if app.canvas.message>=0 { return false; }
    if act<CANVAS_OPEN || act>=CANVAS_END { return false; }
    var rows:CanvasEntry[>..<]=[];
    canvas_rows(app,rows);
    for row in rows {
        if app.messages[row.index].id==act-CANVAS_OPEN { return canvas_select(app,act-CANVAS_OPEN); }
    }
    false
}

fn canvas_search(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let active=app.active_editor_id==ED_CANVAS;
    let field=kgpui::div(CANVAS_SEARCH).w_full().h(32).shadow(kgpui::elevation(2,6,0,0.13)).flex_shrink_0().flex_row().items_center()
        .pl(8).rounded(8).bg(if th.dark { c_rgb(0x202020) } else { th.bg_surface })
        .border_1().border_color(if active { th.border_strong } else { th.border })
        .on_click(ACT_FOCUS_ED_BASE+ED_CANVAS);
    let _=ui.container(parent,field,"Canvas search field") { u,row =>
        let _=el_icon(u,row,ICON_SEARCH,15.5,if th.dark { c_rgb(0xacacac) } else { th.ink_muted });
        let _=u.child(row,kgpui::div(uid()).w(6).flex_shrink_0());
        let _=u.container(row,kgpui::div(uid()).flex_1().min_w(0).overflow_hidden()) { v,input =>
            let id=el_editor_box(v,input,ED_CANVAS,app,th,tr(app.zh_locale,"画布...","Canvas..."),30,14,rgba(0,0,0,0),false);
            let _=v.aria_label(id,"Search canvases");
        };
        if ed_canvas.text.len>0 {
            let _=el_icon_btn(u,row,ICON_CLOSE,th,CANVAS_CLEAR,false,24,12,"Clear canvas search");
            let _=u.child(row,kgpui::div(uid()).w(4).flex_shrink_0());
        }
    };
}
fn canvas_row(ui:kgpui::Elements&,parent:i64,th:Theme,title:const u8[:],action:i64) {
    let create=action==CANVAS_NEW;
    let row=kgpui::div(if create { CANVAS_CREATE } else { action }).w_full().h(32)
        .flex_shrink_0().flex_row().items_center().gap(8).px(8).rounded(8)
        .hover(th.bg_hover).pressed(th.bg_active).on_click(action);
    let label=if create { str("New canvas") } else { str("Open canvas: ",title) };
    let _=ui.container(parent,row,label) { u,line =>
        let _=u.container(line,kgpui::div(uid()).w(16).h(16).flex_shrink_0().items_center().justify_center()) { a,icon =>
            let _=el_icon(a,icon,ICON_CANVAS,14,if th.dark { c_rgb(0xaaaaaa) } else { th.ink_muted });
        };
        let _=el_label_grow(u,line,title,14,th.ink_primary,if create { 500 } else { 418 },-0.1);
    };
}
fn canvas_rail_width(width:f32,desired:f32) -> f32 {
    if width<340 { return width; }
    clamp(desired,min(160.0,width-184.0),width-184.0)
}

fn canvas_library(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32,divider:bool) {
    let zh=app.zh_locale;
    let side=kgpui::div(CANVAS_RAIL).relative().w(width).min_w(0).h_full().flex_col().flex_shrink_0()
        .border_l_1().border_color(th.border_subtle).accessible(kgpui::Role.Region);
    let _=ui.container(parent,side,"Canvas list") { u,rail =>
        let _=u.container(rail,kgpui::div(uid()).flex_col().track_scroll().overflow_hidden().size_full()
            .pt(4).pl(7).pr(8)) { v,scroll =>
            let _=v.container(scroll,kgpui::div(uid()).w_full().h(20).flex_shrink_0().flex_row()
                .items_center().gap(4).rounded(5).hover(th.bg_hover).aria_expanded(!app.canvas.collapsed)
                .on_click(CANVAS_RECENT),"Toggle recent canvases") { a,row =>
                let _=el_icon(a,row,if app.canvas.collapsed { ICON_CHEVRON_RIGHT } else { ICON_CHEVRON_DOWN },12,th.ink_muted);
                let _=el_label_grow(a,row,tr(zh,"最近","Recent"),14,th.ink_muted,418);
            };
            if !app.canvas.collapsed {
                var entries:CanvasEntry[>..<]=[];
                canvas_rows(app,entries,true);
                let _=v.container(scroll,kgpui::div(uid()).w_full().pl(12).pt(2).pb(8).min_w(0).flex_col().gap(1).flex_shrink_0()) { a,list =>
                    for e in entries {
                        let m=app.messages[e.index];
                        let title=canvas_title(app,e.index);
                        let chosen=app.canvas.message==m.id;
                        let id=CANVAS_SIDE_OPEN+m.id;
                        let del=CANVAS_DELETE+m.id;
                        let entry=kgpui::div(id).flex_row().items_center().min_w(0).w_full().h(28).px(4).gap(5)
                            .rounded(6).flex_shrink_0().aria_selected(chosen).bg(if chosen { th.bg_active } else { rgba(0,0,0,0) })
                            .hover(th.bg_hover).pressed(th.bg_active).on_click(id);
                        let _=a.container(list,entry,str("Canvas list item: ",title)) { b,row =>
                            let _=el_icon(b,row,ICON_CANVAS,14,th.ink_muted);
                            let _=el_label_grow(b,row,title,13,if chosen { th.ink_primary } else { th.ink_secondary },418);
                            let state=live_host.state;
                            if m.kar_turn>0 && (state.hover==id || state.hover==del || state.focus==id || state.focus==del || state.capture==del) {
                                let _=el_icon_btn(b,row,ICON_TRASH,th,del,false,20,13,str("Remove canvas: ",title),del);
                            }
                        };
                    }
                    let _=a.container(list,kgpui::div(CANVAS_LIBRARY_NEW).flex_row().items_center().w_full().h(28).px(4).gap(5)
                        .flex_shrink_0().rounded(6).hover(th.bg_hover).pressed(th.bg_active).on_click(CANVAS_NEW),"New canvas in list") { b,row =>
                        let _=el_icon(b,row,ICON_PLUS,14,th.ink_muted);
                        let _=el_label_grow(b,row,tr(zh,"新建画布","New canvas"),13,th.ink_secondary,418);
                    };
                };
            }
        };
        if divider {
            var edge=kgpui::div(CANVAS_DIVIDER).absolute().left(0).top(0).h_full().w(4).track_pointer()
                .bg(if app.drag_target==DragTarget.CanvasList { th.focus_ring } else { rgba(0,0,0,0) }).hover(th.border);
            edge.cursor=kgpui::CursorStyle.ResizeColumn;
            let _=u.child(rail,edge,"","Resize canvas list");
        }
    };
}

fn canvas_start(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let zh=app.zh_locale;
    let content=min(534.0,max(1.0,width-(if width>=340 { 86.0 } else { 32.0 })));
    let searching=trim_slice(ed_canvas.text).len>0;
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w(content).min_w(0).flex_shrink_0()
        .pt(if app.viewport_h<420 { 20 } else { 76 }).pb(24)) { u,col =>
        canvas_search(u,col,app,th);
        let _=u.container(col,kgpui::div(uid()).mt(18).w_full().px(1).min_w(0).flex_col().flex_shrink_0()) { v,inner =>
            if !searching { canvas_row(v,inner,th,tr(zh,"新建画布","New canvas"),CANVAS_NEW); }
            let _=v.container(inner,kgpui::div(CANVAS_CAPTION).mt(if searching { 6 } else { 22 }).w_full().h(20)
                .px(8).flex_row().items_center().flex_shrink_0()) { z,cap =>
                let _=el_nowrap(z,cap,if searching { tr(zh,"结果","Results") } else { tr(zh,"最近","Recent") },13,if th.dark { c_rgb(0xbbbbbb) } else { th.ink_secondary },460);
            };
            var rows:CanvasEntry[>..<]=[];
            canvas_rows(app,rows);
            let _=v.container(inner,kgpui::div(uid()).flex_col().w_full().min_w(0).pt(7).gap(1).flex_shrink_0()) { a,list =>
                for item in rows {
                    canvas_row(a,list,th,canvas_title(app,item.index),CANVAS_OPEN+app.messages[item.index].id);
                }
            };
        };
    };
}

// A plan is a read-only transcript document. Reuse the Markdown view without
// inserting a fake file into the repository or the user's canvas history.
fn canvas_plan_index(app:AppState&) -> i64 {
    if app.canvas.plan_message<0 || app.canvas.owner!=app.active_worktree_id { return -1; }
    for i in app.messages.len {
        let m=app.messages[i];
        if m.id!=app.canvas.plan_message || !m.plan_result || m.kind!=MsgKind.AssistantText { continue; }
        let si=find_session_idx(app,m.session_id);
        if si>=0 && app.sessions[si].worktree_id==app.active_worktree_id && !app.sessions[si].archived { return i; }
    }
    -1
}
fn canvas_plan_detail(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32,mi:i64) {
    let m=app.messages[mi];
    let text=plan_document(app.txt(m.body));
    let frame=kgpui::div(uid()).flex_col().w_full().h_full().min_w(0).min_h(0).overflow_hidden()
        .bg(if th.dark { c_rgb(0x191919) } else { th.editor_surface });
    let _=ui.container(parent,frame,"Plan") { u,panel =>
        let _=u.container(panel,kgpui::div(CANVAS_HEADER).flex_row().items_center().w_full().h(45).px(8)
            .flex_shrink_0().gap(6).border_b_1().border_color(th.border_subtle)) { v,bar =>
            let _=el_icon_btn(v,bar,ICON_ARROW_LEFT,th,ACT_PLAN_DETAIL_BACK,false,24,14,"Back to canvases");
            let _=el_label_grow(v,bar,plan_excerpt(text,false),14,th.ink_secondary,418);
            if local_plan_available(app,mi) {
                if width>=420 {
                    let _=v.child(bar,kgpui::div(uid()).max_w(width*0.40).text_size(14).text_color(th.ink_muted)
                        .truncate(),model_choice_label(app,m.session_id));
                }
                plan_build_button(v,bar,app,th,PLAN_BUILD+PANE_LIMIT,ACT_PLAN_DETAIL_BUILD,true);
            }
        };
        let scroll=kgpui::div(CANVAS_DOCUMENT).track_scroll().flex_col().items_center()
            .flex_1().w_full().min_w(0).min_h(0).overflow_hidden();
        let _=u.container(panel,scroll,"Plan document") { v,view =>
            let content=min(764.0,max(40.0,width-(if width>=420 { 96.0 } else { 32.0 })));
            let _=v.container(view,kgpui::div(uid()).flex_col().w(content).min_w(0).flex_shrink_0().pt(48).pb(32)) { w,col =>
                chat_begin(REVIEW_CHAT_LANE);
                review_note_body(w,col,app,th,app.focused_group,text,content+18);
                chat_end(REVIEW_CHAT_LANE);
            };
        };
    };
}

fn build_canvas(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    canvas_sync(app);
    let plan=canvas_plan_index(app);
    if plan>=0 { canvas_plan_detail(ui,parent,app,th,width,plan); return; }
    app.canvas.plan_message= -1;
    let zh=app.zh_locale;
    let mi=canvas_index(app,app.canvas.message);
    if mi<0 { app.canvas.message= -1; app.canvas.source=false; }
    let library=app.canvas.library;
    let right=if library { canvas_rail_width(width,app.canvas.width) } else { 0.0 };
    let main_w=width-right;
    let name=if mi>=0 { canvas_title(app,mi) } else { tr(zh,"画布","Canvas") };
    let body=kgpui::div(uid()).flex_col().w_full().h_full().min_h(0).min_w(0)
        .overflow_hidden().bg(if th.dark { c_rgb(0x191919) } else { th.editor_surface }).accessible(kgpui::Role.Region);
    let _=ui.container(parent,body,"Canvas") { u,box =>
        let _=u.container(box,kgpui::div(CANVAS_HEADER).flex_row().items_center().w_full().h(46).pl(8).pr(12)
            .flex_shrink_0().gap(4).border_b_1().border_color(th.border_subtle)) { v,bar =>
            if mi>=0 { let _=el_icon_btn(v,bar,ICON_ARROW_LEFT,th,CANVAS_HOME,false,24,13,"Back to canvases"); }
            let _=el_label_grow(v,bar,name,14,th.ink_primary,500,-0.1);
            if mi>=0 {
                let _=el_icon_btn(v,bar,ICON_MSG_SQUARE,th,CANVAS_CHAT,false,28,15,"Open canvas conversation");
                if width>=360 {
                    let _=el_pill_btn(v,bar,if app.canvas.source { tr(zh,"源代码","Source") } else { tr(zh,"画布","Canvas") },
                        if app.canvas.source { ICON_CODE } else { ICON_CANVAS },th,CANVAS_SOURCE,false,false,28,"Toggle canvas source");
                } else { let _=el_icon_btn(v,bar,ICON_CODE,th,CANVAS_SOURCE,app.canvas.source,28,14,"Toggle canvas source"); }
            }
            let _=el_icon_btn(v,bar,if library { ICON_CANVAS_LIST_HIDE } else { ICON_CANVAS_LIST_SHOW },th,CANVAS_LIST,library,28,15.5,
                if library { "Hide canvas list" } else { "Show canvas list" });
        };
        let _=u.container(box,kgpui::div(uid()).flex_row().flex_1().min_h(0).min_w(0).w_full().overflow_hidden()) { v,frame =>
            if main_w>0 {
                let scroll=kgpui::div(if mi>=0 { CANVAS_DOCUMENT } else { CANVAS_SCROLL }).track_scroll().flex_col()
                    .items_center().w(main_w).flex_shrink_0().min_h(0).min_w(0).h_full().overflow_hidden();
                let _=v.container(frame,scroll) { w,list =>
                    if mi<0 { canvas_start(w,list,app,th,main_w); } else {
                        let content=min(764.0,max(1.0,main_w-32));
                        let _=w.container(list,kgpui::div(uid()).flex_col().w(content).min_w(0).flex_shrink_0().pt(20).pb(24)) { a,col =>
                            chat_begin(REVIEW_CHAT_LANE);
                            let text=app.txt(app.messages[mi].body);
                            if app.canvas.source {
                                let owner=ChatOwner {group:REVIEW_CHAT_LANE,tab:active_tab_id_for_group(app,app.focused_group),
                                    tree:app.active_worktree_id,session:-1,message:-1,kind:MsgKind.SystemNote,..};
                                chat_code_body(a,col,th,owner,text,content,Grammar.Plain);
                            } else { review_note_body(a,col,app,th,app.focused_group,text,content+18); }
                            chat_end(REVIEW_CHAT_LANE);
                        };
                    }
                };
            }
            if library { canvas_library(v,frame,app,th,right,main_w>0); }
        };
    };
}
