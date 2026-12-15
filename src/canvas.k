namespace kwrok;
import kgpui;
import math;
import std;

let CANVAS_NEW:i64=5200;
let CANVAS_LIST:i64=5201;
let CANVAS_CHAT:i64=5202;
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
    library:bool=false,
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
fn canvas_rows(app:AppState&,rows:CanvasEntry[>..<]&) {
    rows.clear();
    let q=trim_slice(ed_canvas.text);
    for i in app.messages.len {
        if canvas_matches(app,i,q) { rows.push(CanvasEntry {i,app.messages[i].sent_at_s}); }
    }
    // Persisted turns can be loaded in conversation order after a restart.
    sort(rows) { a,b =>
        if a.sent!=b.sent { a.sent>b.sent } else { a.index>b.index }
    };
    if !app.canvas.library && q.len==0 { while rows.len>10 { let _=rows.pop(); } }
}
fn canvas_select(app:AppState&,id:i64) -> bool {
    if canvas_index(app,id)<0 { return false; }
    canvas_sync(app);
    app.canvas.message=id;
    app.canvas.library=false;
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
fn canvas_action(app:AppState&,act:i64,now:i64) -> bool {
    if app.top_view!=TopView.Workspace || !app.apps_panel_open || app.apps_tab!=AppsTab.Canvas ||
       app.create_modal_open || app.palette_open || app.floating_terminal_open { return false; }
    canvas_sync(app);
    if act==CANVAS_LIST {
        app.canvas.library=app.canvas.message>=0 || !app.canvas.library;
        app.canvas.message= -1;
        return true;
    }
    if act==CANVAS_CHAT {
        let mi=canvas_index(app,app.canvas.message);
        if mi<0 { return false; }
        let sid=app.messages[mi].session_id;
        if sid<=0 || sid>=ACT_SELECT_TAB_BASE-ACT_SELECT_SESS_BASE { return false; }
        return select_chat_session(app,sid,now);
    }
    if app.canvas.message>=0 || ed_canvas.composing { return false; }
    if act==CANVAS_NEW {
        if !canvas_begin(app,now) { return false; }
        app.canvas.library=false;
        return true;
    }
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
    let field=kgpui::div(CANVAS_SEARCH).w_full().h(32).flex_shrink_0().flex_row().items_center()
        .pl(8).rounded(8).bg(if th.dark { c_rgb(0x202020) } else { th.bg_surface })
        .border_1().border_color(if active { th.border_strong } else { th.border })
        .on_click(ACT_FOCUS_ED_BASE+ED_CANVAS);
    let _=ui.container(parent,field,"Canvas search field") { u,row =>
        let _=el_icon(u,row,ICON_SEARCH,15,th.ink_muted);
        let _=u.container(row,kgpui::div(uid()).flex_1().min_w(0).overflow_hidden()) { v,input =>
            let id=el_editor_box(v,input,ED_CANVAS,app,th,tr(app.zh_locale,"画布...","Canvas..."),30,14,rgba(0,0,0,0),false);
            let _=v.aria_label(id,"Search canvases");
        };
    };
}
fn canvas_row(ui:kgpui::Elements&,parent:i64,th:Theme,title:const u8[:],action:i64) {
    let create=action==CANVAS_NEW;
    let row=kgpui::div(if create { CANVAS_CREATE } else { action }).w_full().h(if create { 32 } else { 33 })
        .flex_shrink_0().flex_row().items_center().gap(8).px(9).rounded(8)
        .hover(th.bg_hover).pressed(th.bg_active).on_click(action);
    let label=if create { str("New canvas") } else { str("Open canvas: ",title) };
    let _=ui.container(parent,row,label) { u,line =>
        let _=el_icon(u,line,ICON_CANVAS,15,th.ink_muted);
        let _=el_label_grow(u,line,title,14,th.ink_primary,if create { 500 } else { 418 });
    };
}
fn build_canvas(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    canvas_sync(app);
    let zh=app.zh_locale;
    let mi=canvas_index(app,app.canvas.message);
    if mi<0 { app.canvas.message= -1; }
    let library=app.canvas.library;
    let compact=library || mi>=0 || app.viewport_h<420;
    let content=min(528.0,max(1.0,width-32));
    let name=if mi>=0 { canvas_title(app,mi) } else { tr(zh,"画布","Canvas") };
    let body=kgpui::div(uid()).flex_col().w_full().h_full().min_h(0).min_w(0)
        .overflow_hidden().bg(th.bg_app_canvas).accessible(kgpui::Role.Region);
    let _=ui.container(parent,body,"Canvas") { u,box =>
        let _=u.container(box,kgpui::div(CANVAS_HEADER).flex_row().items_center().w_full().h(46).pl(8).pr(12)
            .flex_shrink_0().gap(6).border_b_1().border_color(th.border_subtle)) { v,bar =>
            let _=el_label_grow(v,bar,name,14,th.ink_primary,500);
            if mi>=0 { let _=el_icon_btn(v,bar,ICON_MSG_SQUARE,th,CANVAS_CHAT,false,28,15,"Open canvas conversation"); }
            let _=el_icon_btn(v,bar,ICON_SIDEBAR_LEFT,th,CANVAS_LIST,library,28,15,
                if library { "Hide canvas list" } else { "Show canvas list" });
        };
        let scroll=kgpui::div(if mi>=0 { CANVAS_DOCUMENT } else { CANVAS_SCROLL }).track_scroll().flex_col()
            .items_center().flex_1().min_h(0).w_full().overflow_hidden();
        let _=u.container(box,scroll) { v,list =>
            let _=v.container(list,kgpui::div(uid()).flex_col().w(content).min_w(0).flex_shrink_0()
                .pt(if compact { 20 } else { 76 }).pb(24)) { w,col =>
                if mi>=0 {
                    // This panel and Changes are mutually exclusive. Use the
                    // same inert Markdown lane without binding chat actions.
                    chat_begin(REVIEW_CHAT_LANE);
                    review_note_body(w,col,app,th,app.focused_group,app.txt(app.messages[mi].body),content+18);
                    chat_end(REVIEW_CHAT_LANE);
                } else {
                    canvas_search(w,col,app,th);
                    let _=w.child(col,kgpui::div(uid()).h(18).flex_shrink_0());
                    canvas_row(w,col,th,tr(zh,"新建画布","New canvas"),CANVAS_NEW);
                    let _=w.container(col,kgpui::div(uid()).mt(16).w_full().h(32).px(9).flex_row().items_center()
                        .flex_shrink_0()) { z,cap =>
                        let _=el_nowrap(z,cap,if library { tr(zh,"所有画布","All canvases") } else { tr(zh,"最近","Recent") },12,th.ink_muted,500);
                    };
                    var rows:CanvasEntry[>..<]=[];
                    canvas_rows(app,rows);
                    for item in rows {
                        canvas_row(w,col,th,canvas_title(app,item.index),CANVAS_OPEN+app.messages[item.index].id);
                    }
                    if rows.len==0 {
                        let hint=if trim_slice(ed_canvas.text).len>0 { tr(zh,"没有匹配的画布","No matching canvases") }
                            else { tr(zh,"暂无画布","No canvases yet") };
                        let _=w.child(col,kgpui::div(uid()).px(9).text_color(th.ink_faint).text_size(13),hint);
                    }
                }
            };
        };
    };
}
