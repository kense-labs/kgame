import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import math;
import std;
import os;
import kwrok from "..";

fn check(ok:bool,why:const u8[:]) { if !ok { abort(why); } }

var tree=kgpui::Tree {..};
var elements=kgpui::Elements {..};
var state=kgpui::State {..};
var scene=kgpui::Scene {..};
var ax=kgpui::Semantics {..};
var copied:u8[>..<]=[];
var painted:u8[>..<]=[];

// Exercise the real KGPUI layout, paint and pointer pipeline without a
// desktop Host, system clipboard, subprocess or provider request.
fn mount(app:kwrok::AppState&,width:f32=320,height:f32=2400,workspace:bool=false,sid:i64=11) {
    app.viewport_w=width; app.viewport_h=height;
    app.plan.frames[0]=kgpui::Rect {0,0,width,height};
    let th=kwrok::active_theme(app.dark_mode);
    kwrok::reset_frame_uids();
    kwrok::paint_clear();
    check(elements.render_elements(tree,state,app.plan.frames[0]) { u =>
        if workspace { kwrok::build_root_ui(u,app); }
        else {
            let root=u.child(-1,kgpui::div(1).size_full().flex_col());
            kwrok::build_chat_pane(u,root,app,th,0,sid,width,kwrok::chat_changes(app));
            if kwrok::grok_pop_open() { kwrok::build_grok_popovers(u,root,app,th); }
        }
        check(u.measure_fonts(kwrok::live_book.ui_faces,14,kwrok::live_font_scale),"font measurement");
    },"chat pane layout");
    check(elements.describe_elements(tree,state,ax),"chat semantics");
    check(elements.paint_elements_with(tree,state,scene,kwrok::live_font_scale) { canvas,i,node =>
        let slot=kwrok::paint_index.get(node.id);
        if slot && kwrok::paint_slots[slot].kind==kwrok::PAINT_CHAT_CODE {
            kwrok::paint_chat_code(canvas,th,kgpui::intersection(node.bounds,node.mask),node.bounds,kwrok::paint_slots[slot]);
            true
        } else { kwrok::paint_custom_node(app,kwrok::live_book,th,canvas,node) }
    },"chat paint");
    painted.clear();
    for cmd in scene.commands {
        match cmd.paint {
            Text t => {
                let s=scene.bytes[t.start..t.start+t.length];
                check(kgpui::valid_utf8(s) && t.length<=4096,"invalid native glyph run");
                painted.append(s);
            },
            _ => {},
        }
    }
}
fn action(op:kwrok::ChatOp,mid:i64,nth:i64=0) -> i64 {
    var seen=0;
    for rec in elements.records {
        let a=rec.element.action;
        let cmd=kwrok::chat_command(a);
        if cmd.op==op && cmd.owner.message==mid {
            if seen==nth { return a; }
            seen++;
        }
    }
    0
}
fn click(op:kwrok::ChatOp,mid:i64,nth:i64=0) -> i64 {
    let a=action(op,mid,nth);
    check(a>=92000000 && a<93000000,str("missing message action ",mid," occurrence ",nth));
    let id=kwrok::CHAT_CONTROL+a;
    let r=kwrok::element_rect(tree,id);
    let x=r.x+r.w/2;
    let y=r.y+r.h/2;
    check(r.h>=16 && r.w>0 && tree.hit_target(kgpui::Point {x,y})==id,str("control clipped or obscured: ",id," ",x,",",y));
    let _=kgpui::dispatch(state,tree.targets,kgpui::Input {x:x,y:y,down:true,..});
    let hit=kgpui::dispatch(state,tree.targets,kgpui::Input {x:x,y:y,up:true,..});
    check(hit==id && elements.element_action(tree,hit)==a,"wrong control received click");
    a
}
fn press(app:kwrok::AppState&,op:kwrok::ChatOp,mid:i64,nth:i64=0) {
    check(!kwrok::chat_is_copy(op),"never call the native clipboard");
    let a=click(op,mid,nth);
    check(kwrok::handle_action(app,a,100),str("rejected control ",a));
}
fn copy_to_memory(app:kwrok::AppState&,a:i64,ok:bool=true) -> bool {
    copied.clear();
    kwrok::chat_action_with_clipboard(app,a,100) { bytes =>
        if ok { copied.append(bytes); }
        ok
    }
}
fn role_count(role:kgpui::Role) -> i64 {
    var n=0;
    for node in ax.nodes { if node.role==role { n++; } }
    n
}
fn frame_contains(s:const u8[:]) -> bool { kwrok::str_contains_ci(painted,s) }
fn label_style(s:const u8[:],size:f32,weight:i64,mono:bool=false) -> bool {
    for cmd in scene.commands {
        match cmd.paint {
            Text t => {
                if t.size==size && t.weight==weight && cmd.monospace==mono &&
                    kwrok::str_eq(scene.bytes[t.start..t.start+t.length],s) { return true; }
            },
            _ => {},
        }
    }
    false
}
fn check_layout(app:kwrok::AppState&,width:f32) {
    mount(app,width);
    check(role_count(kgpui::Role.Heading)==3 && role_count(kgpui::Role.ListItem)==3 &&
        role_count(kgpui::Role.Table)==1 && role_count(kgpui::Role.Link)>=2,
        str("semantic Markdown blocks ",width,": ",role_count(kgpui::Role.Heading)," headings, ",
            role_count(kgpui::Role.ListItem)," items, ",role_count(kgpui::Role.Table)," tables, ",role_count(kgpui::Role.Link)," links"));
    check(label_style("Overview",22,600) && label_style("Notes",19,600) && label_style("Data",17,600) &&
        label_style("bold",15,600) && label_style("em",15,500),"heading or emphasis style");
    check(label_style("fn",13,0,true) && label_style("a|b",13,0,true) && label_style("x.k",13,0,true),"monospace canvas");
    check(frame_contains("last-row") && frame_contains("尾标") && frame_contains("a|b") &&
        !frame_contains("```") && !frame_contains("**bold") && !frame_contains("other-session"),"lost or leaked message text");
    var saw_quote=false;
    var saw_strike=false;
    var saw_bubble=false;
    var saw_heading=false;
    for i in elements.records.len {
        let rec=elements.records[i];
        let el=rec.element;
        let r=tree.nodes[i].bounds;
        if el.widths.left==2 && el.widths.top==0 { saw_quote=true; }
        if el.has_line_through { saw_strike=true; }
        if el.corners.top_left==20 && el.background.first==kwrok::active_theme(app.dark_mode).user_bubble {
            saw_bubble=r.w<=560 && r.w<=width-100 && r.h>0;
        }
        if el.semantic_role==kgpui::Role.Heading && el.font_size==22 {
            saw_heading=r.h==28 && abs(r.w-(min(width-32,764.0)-(if width>=432 { 24 } else { 0 })))<1 && abs(r.x*2+r.w-width)<1;
        }
        if el.action>=92000000 && el.action<93000000 {
            check(r.x>=0 && r.x+r.w<=width+0.1 && r.w>0 && r.h>=16,"message action overflows");
            let hit=tree.hit_target(kgpui::Point {r.x+r.w/2,r.y+r.h/2});
            check(elements.element_action(tree,hit)==el.action,"overlapping action");
        }
        check(el.action<kwrok::ACT_ROLLBACK_MSG_BASE || el.action>=kwrok::ACT_APPROVE_MSG_BASE,"one-click rollback");
    }
    check(saw_quote && saw_strike && saw_bubble && saw_heading,str("geometry ",width,": quote ",saw_quote,
        ", strike ",saw_strike,", bubble ",saw_bubble,", heading ",saw_heading));
    for i in kwrok::chat_layouts[0].count {
        let line=kwrok::chat_layouts[0].lines[i];
        for p in line.pieces {
            check(p.x>=0 && p.x+p.width<=line.wrap+0.1,"wrap overflow");
            let s=if line.shown.len>0 { line.shown } else { line.source };
            check(kgpui::valid_utf8(s[p.first..p.end]),"split a scalar");
        }
    }
}
fn mount_canvas(app:kwrok::AppState&,width:f32=360) {
    app.viewport_w=960;
    app.viewport_h=740;
    let bounds=kgpui::Rect {0,0,width,740};
    let eff=kwrok::EffectiveLayout {right_w:width,..};
    kwrok::reset_frame_uids();
    kwrok::paint_clear();
    check(elements.render_elements(tree,state,bounds) { u =>
        let root=u.child(-1,kgpui::div(1).size_full());
        kwrok::build_apps_panel(u,root,app,kwrok::dark_theme(),eff);
        check(u.measure_fonts(kwrok::live_book.ui_faces,14,kwrok::live_font_scale),"canvas font measurement");
    },"canvas panel layout");
    check(elements.describe_elements(tree,state,ax),"canvas panel semantics");
}
fn canvas_hit(id:i64) -> i64 {
    let r=kwrok::element_rect(tree,id);
    check(r.w>0 && r.h>0 && r.x>=0 && r.x+r.w<=360 && r.y>=0 && r.y+r.h<=740,"canvas control clipped");
    elements.element_action(tree,tree.hit_target(kgpui::Point {r.x+r.w/2,r.y+r.h/2}))
}
fn exercise_canvas() {
    var app=kwrok::AppState {..};
    app.reduced_motion=true;
    app.active_worktree_id=1;
    app.worktrees.push(kwrok::WorktreeInfo {id:1,..});
    app.worktrees.push(kwrok::WorktreeInfo {id:2,..});
    app.sessions.push(kwrok::SessionInfo {id:11,worktree_id:1,..});
    app.sessions.push(kwrok::SessionInfo {id:12,worktree_id:1,draft:app.put_txt("second draft"),title:app.put_txt("Second"),..});
    app.sessions.push(kwrok::SessionInfo {id:13,worktree_id:2,..});
    app.sessions.push(kwrok::SessionInfo {id:14,worktree_id:1,archived:true,..});
    let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"First",kwrok::ProviderKind.OpenAI,11,-1);
    let draft="保留草稿";
    kwrok::editor_set(kwrok::ED_COMPOSER,draft);
    let open=kwrok::ACT_APPS_SELECT_BASE+6;
    check(kwrok::handle_action(app,open,10) && app.apps_tab==kwrok::AppsTab.Canvas,"open canvas panel");
    mount_canvas(app);
    let create=canvas_hit(kwrok::CANVAS_CREATE);
    check(create==kwrok::CANVAS_NEW && kwrok::str_contains_ci(ax.bytes,"New canvas") &&
        kwrok::handle_action(app,create,11) && app.sessions[0].canvas_pending &&
        kwrok::turn_policy(app.sessions[0]).permission==kwrok::PermissionMode.PlanOnly &&
        !app.sessions[1].canvas_pending && app.active_editor_id==kwrok::ED_COMPOSER &&
        kwrok::ed_composer.text==draft && kwrok::CANVAS_PROMPT.len>0 &&
        !kwrok::str_contains_ci(kwrok::ed_composer.text,kwrok::CANVAS_PROMPT) &&
        app.messages.len==0 && app.streams.len==0,"new canvas changed or submitted a draft");
    mount(app,800,640);
    var remove=0;
    for i in elements.records.len {
        if elements.records[i].element.action!=kwrok::CANVAS_REMOVE { continue; }
        let r=tree.nodes[i].bounds;
        remove=elements.element_action(tree,tree.hit_target(kgpui::Point {r.x+r.w/2,r.y+r.h/2}));
    }
    check(remove==kwrok::CANVAS_REMOVE && kwrok::handle_action(app,remove,12) && !app.sessions[0].canvas_pending &&
        !kwrok::handle_action(app,remove,12) && kwrok::ed_composer.text==draft && app.messages.len==0,
        "canvas chip not clickable, duplicate cancellation or lost draft");
    let request=kwrok::canvas_request(draft,true);
    check(kwrok::canvas_user_text(kwrok::canvas_request(draft,false))==draft &&
        !kwrok::canvas_result(str(kwrok::CANVAS_PROMPT,draft),"regular reply","completed",""),"canvas marker collision");
    check(kwrok::canvas_result(request,"content","completed","") && kwrok::canvas_user_text(request)==draft &&
        !kwrok::canvas_result(draft,"plain","completed","") && !kwrok::canvas_result(request,"  ","completed","") &&
        !kwrok::canvas_result(request,"partial","pending","") && !kwrok::canvas_result(request,"partial","completed","stopped_by_user") &&
        !kwrok::canvas_result(request,"error","completed","provider_error"),"non-canvas or incomplete turn turned into a document");

    // Include interleaved conversations, a plain response, an archived
    // chat and another worktree. Only explicit canvases may appear.
    app.messages.push(kwrok::ChatMsg {id:71,session_id:12,sent_at_s:200,body:app.put_txt("# Launch plan\n\nUnique detail"),canvas:true,..});
    app.messages.push(kwrok::ChatMsg {id:72,session_id:11,sent_at_s:220,body:app.put_txt("plain response"),..});
    app.messages.push(kwrok::ChatMsg {id:73,session_id:13,sent_at_s:230,body:app.put_txt("Other tree"),canvas:true,..});
    app.messages.push(kwrok::ChatMsg {id:74,session_id:14,sent_at_s:240,body:app.put_txt("Archived note"),canvas:true,..});
    for i in 0..10 {
        app.messages.push(kwrok::ChatMsg {id:80+i,session_id:11,sent_at_s:100+i,body:app.put_txt(str("Outline ",i)),canvas:true,..});
    }
    check(kwrok::handle_action(app,open,13),"reopen canvas");
    mount_canvas(app);
    let row=kwrok::CANVAS_OPEN;
    var rows:kwrok::CanvasEntry[>..<]=[];
    kwrok::canvas_rows(app,rows);
    check(rows.len==10 && app.messages[rows[0].index].id==71 && canvas_hit(row+71)==row+71 &&
        kwrok::str_contains_ci(ax.bytes,"Open canvas: Launch plan") && !kwrok::str_contains_ci(ax.bytes,"Other tree") &&
        !kwrok::handle_action(app,row+80,14),"recent canvas ordering, heading or hidden entry");
    mount_canvas(app,558);
    let field=kwrok::element_rect(tree,kwrok::CANVAS_SEARCH);
    let first=kwrok::element_rect(tree,row+71);
    let create_box=kwrok::element_rect(tree,kwrok::CANVAS_CREATE);
    check(field.w==472 && field.h==32 && field.x==43 && field.y==166 && create_box.x==44 &&
        create_box.y==216 && create_box.w==470 && first.y==297 && first.h==32,"Retina canvas search and recent entries");
    check(kwrok::handle_action(app,kwrok::CANVAS_LIST,15) && app.canvas.library,"open all canvases");
    mount_canvas(app,648);
    let side=kwrok::element_rect(tree,kwrok::CANVAS_RAIL);
    check(kwrok::str_contains_ci(ax.bytes,"Canvas list item: Launch plan") && app.canvas.library,
        str("missing library, enabled=",app.canvas.library," owner=",app.canvas.owner," width=",app.canvas.width,
            " x=",kwrok::element_rect(tree,kwrok::CANVAS_SEARCH).x," w=",kwrok::element_rect(tree,kwrok::CANVAS_SEARCH).w));
    check(side.w==220 && side.x==428 && kwrok::element_rect(tree,kwrok::CANVAS_DIVIDER).w==4 &&
        kwrok::element_rect(tree,kwrok::CANVAS_SEARCH).y==field.y &&
        kwrok::element_rect(tree,kwrok::CANVAS_SIDE_OPEN+71).h==28,str("independent canvas list and resize handle: x=",side.x," w=",side.w,
            " divider=",kwrok::element_rect(tree,kwrok::CANVAS_DIVIDER).w," search top=",kwrok::element_rect(tree,kwrok::CANVAS_SEARCH).y,
            " item=",kwrok::element_rect(tree,kwrok::CANVAS_SIDE_OPEN+71).h));
    check(kwrok::handle_action(app,kwrok::CANVAS_RECENT,15),"collapse recent");
    mount_canvas(app,648);
    check(kwrok::element_rect(tree,kwrok::CANVAS_SIDE_OPEN+71).w==0 && kwrok::element_rect(tree,row+71).w>0 &&
        !kwrok::handle_action(app,kwrok::CANVAS_SIDE_OPEN+71,15) && kwrok::handle_action(app,kwrok::CANVAS_RECENT,15),
        "collapsed library leaked targets or hid main entries");
    kwrok::canvas_rows(app,rows,true);
    check(rows.len==11 && app.messages[rows[10].index].id==80 && !kwrok::handle_action(app,row+72,16) &&
        !kwrok::handle_action(app,row+73,17) && !kwrok::handle_action(app,row+74,18),"canvas list exposed an unrelated message");
    mount_canvas(app);
    kwrok::editor_set(kwrok::ED_SEARCH,"palette draft");
    let search=canvas_hit(kwrok::CANVAS_SEARCH);
    check(search==kwrok::ACT_FOCUS_ED_BASE+kwrok::ED_CANVAS && kwrok::handle_action(app,search,19) &&
        app.active_editor_id==kwrok::ED_CANVAS,"canvas search focus");
    kwrok::editor_set(kwrok::ED_CANVAS,"no matching document");
    check(!kwrok::canvas_first(app) && !kwrok::handle_action(app,row+71,20),"stale search row still opened");
    mount_canvas(app,558);
    check(kwrok::element_rect(tree,kwrok::CANVAS_CREATE).w==0 &&
        kwrok::element_rect(tree,kwrok::CANVAS_CAPTION).y==222 && kwrok::element_rect(tree,kwrok::CANVAS_SIDE_OPEN+71).w>0 &&
        kwrok::handle_action(app,kwrok::CANVAS_CLEAR,20) && kwrok::ed_canvas.text.len==0,"clear search and independent results");
    kwrok::editor_set(kwrok::ED_CANVAS,"  UNIQUE DETAIL  ");
    mount_canvas(app);
    check(canvas_hit(row+71)==row+71 && !kwrok::handle_action(app,row+89,21) &&
        kwrok::canvas_first(app) && app.canvas.message==71 && kwrok::ed_search.text=="palette draft" &&
        kwrok::ed_composer.text==draft,"search did not isolate editor state or match the canvas body");
    mount_canvas(app);
    check(kwrok::element_rect(tree,kwrok::CANVAS_DOCUMENT).h>0 && kwrok::str_contains_ci(ax.bytes,"Open canvas conversation") &&
        kwrok::handle_action(app,kwrok::CANVAS_CHAT,22) && kwrok::active_session_id(app)==12 &&
        app.composer_session==12 && kwrok::ed_composer.text=="second draft" && app.txt(app.sessions[0].draft)==draft,
        "opening a canvas conversation lost a draft or selected the wrong chat");
    check(kwrok::handle_action(app,open,23) && kwrok::handle_action(app,kwrok::CANVAS_LIST,24) &&
        !app.canvas.library && app.canvas.message==71 && kwrok::handle_action(app,kwrok::CANVAS_SOURCE,24) &&
        app.canvas.source,"sidebar toggle replaced active canvas");
    mount_canvas(app);
    check(kwrok::element_rect(tree,kwrok::CANVAS_DOCUMENT).w>0 && kwrok::handle_action(app,kwrok::CANVAS_HOME,24) &&
        !app.canvas.source && app.canvas.message<0,"canvas source and back");
    kwrok::editor_set(kwrok::ED_CANVAS,"launch plan");
    check(kwrok::handle_action(app,row+71,25),"open the filtered canvas by its exact ID");
    app.active_worktree_id=2;
    check(!kwrok::handle_action(app,kwrok::CANVAS_CHAT,26) && !kwrok::handle_action(app,row+71,27) &&
        app.active_worktree_id==2 && app.canvas.message<0 && kwrok::ed_canvas.text.len==0,"stale canvas crossed worktrees");
    mount_canvas(app);
    check(canvas_hit(row+73)==row+73 && !kwrok::str_contains_ci(ax.bytes,"Launch plan") &&
        kwrok::canvas_first(app) && app.canvas.message==73 && app.streams.len==0,"new worktree canvas list");
    kwrok::editor_set(kwrok::ED_SEARCH,"");
    kwrok::editor_set(kwrok::ED_COMPOSER,"");
    kwrok::out_line("PASS canvas creation, cancellation, drafts, filtering, history and worktree isolation");
}

fn exercise_web_note(app:kwrok::AppState&) {
    app.zh_locale=true;
    let header="Web design notes\n#1 · example.invalid · design-1-1.png\nx=1, y=2 · 100%\ndiv: ";
    let text="你好";
    let raw=str(header,text);
    app.messages.push(kwrok::ChatMsg {id:34,session_id:11,kar_turn:1,kind:kwrok::MsgKind.UserPrompt,
        sent_at_s:time_ns()/1000000000,body:app.put_txt(raw),..});
    app.attachments.push(kwrok::Attachment {token:44,sid:11,worktree:1,label:app.put_txt("design-1-1.png"),
        image:true,ready:true,w:64,h:64,note_header:app.put_txt(header),note_tag:app.put_txt("div"),note_text:app.put_txt(text),..});
    kwrok::attachment_sent(app,11,34);
    mount(app,800,640);
    let cp=action(kwrok::ChatOp.CopyMessage,34);
    let bubble=kwrok::element_rect(tree,kwrok::CHAT_PROMPT_NODE+cp);
    let thumb=kwrok::element_rect(tree,kwrok::ATTACHMENT_THUMB+44);
    check(cp>0 && abs(bubble.w-103)<=1 && bubble.h==82 && thumb.w==32 && thumb.h==32 && thumb.x==bubble.x+12 && thumb.y==bubble.y+12,
        "sent browser note must retain the 32pt preview and 12pt inset");
    check(frame_contains("刚刚") && frame_contains("你好") && !frame_contains("example.invalid") &&
        kwrok::str_contains_ci(ax.bytes,"Web annotation: div: 你好") && app.txt(app.messages[0].body)==raw,
        "note caption, prompt context or persistent send time");
    let hit=tree.hit_target(kgpui::Point {thumb.x+16,thumb.y+16});
    check(elements.element_action(tree,hit)==kwrok::ATTACHMENT_ACTION+44,"note crop cannot be previewed");
    let chat=str(app.txt(app.sessions[0].kar_chat_id));
    for op in [kwrok::PROMPT_COPY,kwrok::PROMPT_REQUEST,kwrok::PROMPT_AGENT] {
        check(kwrok::chat_context(app,tree,thumb.x+16,thumb.y+16,100) && kwrok::workspace_rows.len==3 &&
            kwrok::workspace_menu_valid(app),"right click on annotated prompt thumbnail");
        mount(app,800,640);
        let panel=kwrok::element_rect(tree,kwrok::GROK_POP_NODE);
        check(panel.w==180 && panel.h==108 && panel.x+panel.w<=792 && kwrok::element_rect(tree,kwrok::WORKSPACE_ROW+op).h==32,
            "prompt menu bounds");
        copied.clear();
        let ok=kwrok::copy_prompt_item(app,op,110) { bytes => copied.append(bytes); true };
        let expected=if op==kwrok::PROMPT_COPY { str(raw) } else if op==kwrok::PROMPT_REQUEST { str(chat,"/1") } else { str(chat) };
        check(ok && !kwrok::grok_pop_open() && copied==expected,"prompt clipboard payload");
        mount(app,800,640);
    }
    check(kwrok::chat_context(app,tree,bubble.x+4,bubble.y+18,120),"open prompt context");
    let old_body=app.messages[0].body;
    app.messages[0].body=app.put_txt("replacement");
    copied.clear();
    let stale=kwrok::copy_prompt_item(app,kwrok::PROMPT_COPY,130) { bytes => copied.append(bytes); true };
    check(!stale && copied.len==0 && !kwrok::grok_pop_open(),"stale menu survived message replacement");
    app.messages[0].body=old_body;
    let mixed=str("before\n\n",raw,"\n\nafter");
    app.messages[0].body=app.put_txt(mixed);
    app.attachments[0].message= -1;
    kwrok::attachment_sent(app,11,34);
    mount(app,320,640);
    check(frame_contains("before") && frame_contains("after") && frame_contains("你好") &&
        !frame_contains("example.invalid"),"mixed annotation lost user text");
    app.messages.push(kwrok::ChatMsg {id:35,session_id:11,kar_turn:1,kind:kwrok::MsgKind.AssistantText,
        body:app.put_txt("ok"),..});
    mount(app,640,720);
    let retry=click(kwrok::ChatOp.RetryTurn,35);
    check(kwrok::ed_composer.compose("拼") && kwrok::handle_action(app,retry,101) &&
        kwrok::ed_composer.composing && kwrok::ed_composer.text.len==0,"annotation retry overwrote active IME");
    kwrok::ed_composer.cancel_composition();
    app.attachments.push(kwrok::Attachment {token:45,worktree:1,sid:11,ready:true,..});
    check(kwrok::handle_action(app,retry,102) && kwrok::ed_composer.text.len==0 &&
        kwrok::attachment_count(app,11)==1,"retry reused an unrelated attachment");
    let _=app.attachments.pop();
    app.composer_session=12;
    check(kwrok::handle_action(app,retry,103) && app.composer_session==12 && kwrok::ed_composer.text.len==0,
        "retry rebound a different composer");
    app.composer_session=11;
    check(kwrok::handle_action(app,retry,104) && !kwrok::chat_retry_pending_send && app.messages.len==2 &&
        app.streams.len==0 && app.active_editor_id==kwrok::ED_NONE &&
        kwrok::attachment_count(app,11)==0 && kwrok::attachment_count(app,11,34)==1 &&
        kwrok::str_contains_ci(kwrok::ed_composer.text,"before") && kwrok::str_contains_ci(kwrok::ed_composer.text,"div: 你好") &&
        kwrok::str_contains_ci(kwrok::ed_composer.text,"after") && !kwrok::str_contains_ci(kwrok::ed_composer.text,"design-") &&
        !kwrok::str_contains_ci(kwrok::ed_composer.text,"example.invalid") && !kwrok::str_contains_ci(kwrok::ed_composer.text,"x=") &&
        kwrok::str_contains_ci(app.txt(app.toast_text),"重新添加"),"browser note retried without the PNG or leaked crop metadata");
    kwrok::editor_set(kwrok::ED_COMPOSER,"");
    let _=app.messages.pop();
    app.attachments[0].message= -1;
    app.attachments[0].note_start= -1;
    app.messages[0].body=app.put_txt("user edited this note");
    kwrok::attachment_sent(app,11,34);
    mount(app,320,640);
    check(frame_contains("user edited this note") && !frame_contains("你好") && !frame_contains("刚刚"),
        "edited prompt replaced by stale annotation");
    app.attachments.clear();
    app.messages.clear();
}
fn exercise_activity(app:kwrok::AppState&) {
    let guide=str(kwrok::active_worktree_dir(app),"/Guide.md");
    check(write_file(guide,"# Guide\n\nSample text\n"),"tool link sample");
    defer { let _=delete_file(guide); }
    let progress="我先查看两个样例。";
    let answer=str(progress,"\n\n完成\n\n```txt\nanswer-only\n```");
    app.messages.push(kwrok::ChatMsg {id:88,session_id:11,kar_turn:1,kind:kwrok::MsgKind.AssistantText,
        body:app.put_txt(answer),worked_ms:6300,..});
    for j in 0..2 {
        app.messages.push(kwrok::ChatMsg {id:89+j,session_id:11,kar_turn:1,kind:kwrok::MsgKind.ToolRow,
            title:app.put_txt("read_file"),timestamp:app.put_txt("done"),tool_item:app.put_txt(str("item",j)),
            tool_subject:app.put_txt(if j==0 { "Guide.md" } else { "Notes.md" }),
            tool_path:app.put_txt(if j==0 { "Guide.md" } else { "" }),tool_line:1,tool_last:4,tool_offset:progress.len,..});
    }
    app.messages.push(kwrok::ChatMsg {id:91,session_id:11,kar_turn:1,kind:kwrok::MsgKind.ReasoningFold,reasoning_ms:1100,..});
    mount(app,800,640);
    check(!frame_contains("思考了") && frame_contains("已工作") && frame_contains("用时 6秒") && frame_contains(progress) &&
        frame_contains("已探索") && frame_contains("2 个文件") && !frame_contains("Guide.md") && frame_contains("完成"),
        "work summary, interleaved preface or grouped reads");
    press(app,kwrok::ChatOp.ToggleReads,89);
    mount(app,800,640);
    check(frame_contains("1秒") && frame_contains("Guide.md L1-4") && frame_contains("Notes.md L1-4"),"read files missing from expansion");
    press(app,kwrok::ChatOp.ToggleWork,88);
    mount(app,800,640);
    check(!frame_contains(progress) && !frame_contains("已探索") && !frame_contains("Notes.md") && frame_contains("完成"),
        "folding work hid the final text or left activity visible");
    // The newline directly before the closing fence belongs to the fence.
    check(copy_to_memory(app,click(kwrok::ChatOp.CopyCode,88)) && copied=="answer-only",
        "folding work broke final code offsets");
    check(copy_to_memory(app,click(kwrok::ChatOp.CopyMessage,88)) && copied==answer[progress.len+2..],
        "final answer copy included hidden activity");
    press(app,kwrok::ChatOp.ToggleWork,88);
    mount(app,800,640);
    check(frame_contains("Notes.md L1-4"),"read expansion lost on parent fold");
    app.messages[1].tool_last=1;
    app.messages[2].title=app.put_txt("list_files");
    app.messages[2].tool_subject=app.put_txt("Kwork");
    app.messages[2].tool_line=0;
    app.messages[2].tool_last=0;
    mount(app,800,640);
    check(frame_contains("Guide.md, 1 次搜索") && frame_contains("Guide.md L1-1") &&
        frame_contains("已搜索文件") && frame_contains("* in Kwork"),"combined directory and single-line read");
    press(app,kwrok::ChatOp.ToggleReads,89);
    mount(app,800,640);
    check(frame_contains("Guide.md, 1 次搜索") && !frame_contains("已搜索文件") &&
        !frame_contains("思考了"),"collapsed exploration leaked directory or timing");
    press(app,kwrok::ChatOp.ToggleReads,89);
    mount(app,800,640);
    press(app,kwrok::ChatOp.OpenToolFile,89);
    check(app.apps_panel_open && app.apps_tab==kwrok::AppsTab.Files && kwrok::markdown_previewing(app) &&
        kwrok::apps_tab_title(app,2)=="Guide.md","read row did not open the document");
    app.apps_panel_open=false;
    kwrok::park_document(app);
    kwrok::release_documents(app);
    app.markdown=kwrok::MarkdownPanel {..};
    app.messages[0].body=app.put_txt(str(progress,"\n\n完成，见 `Guide.md`。"));
    mount(app,800,640);
    press(app,kwrok::ChatOp.OpenGenerated,88);
    check(app.apps_panel_open && kwrok::markdown_previewing(app) &&
        kwrok::apps_tab_title(app,2)=="Guide.md","read reference did not open its source");
    app.apps_panel_open=false;
    kwrok::park_document(app);
    kwrok::release_documents(app);
    app.markdown=kwrok::MarkdownPanel {..};
    app.active_editor_id=kwrok::ED_COMPOSER;
    app.messages.clear();
    kwrok::out_line("PASS grouped file reads, timeline order, work disclosure and code offsets");
}

fn exercise_prompt_hover(app:kwrok::AppState&) {
    app.zh_locale=true;
    app.messages.push(kwrok::ChatMsg {id:31,session_id:11,kar_turn:1,kind:kwrok::MsgKind.UserPrompt,
        sent_at_s:time_ns()/1000000000,body:app.put_txt("short prompt"),..});
    app.messages.push(kwrok::ChatMsg {id:32,session_id:11,kar_turn:1,kind:kwrok::MsgKind.AssistantText,
        body:app.put_txt("short answer"),..});
    app.messages[0].goal_prompt=true;
    mount(app,800,640);
    check(label_style("Goal",15,418) && frame_contains("short prompt") && app.txt(app.messages[0].body)=="short prompt",
        "goal prefix must be a separate display run");
    app.messages[0].goal_prompt=false;
    mount(app,800,640);
    check(!frame_contains("Goal"),"goal prefix leaked into a normal prompt");
    let cp=action(kwrok::ChatOp.CopyMessage,31);
    let bubble=kwrok::element_rect(tree,kwrok::CHAT_PROMPT_NODE+cp);
    let button=tree.ids.get(kwrok::CHAT_CONTROL+cp);
    guard button else { abort("prompt copy missing"); }
    check(bubble.h==40 && label_style("short prompt",15,418) && !frame_contains("刚刚") &&
        elements.records[button].element.alpha==0 && kwrok::str_contains_ci(ax.bytes,"回滚选项"),
        "idle bubble height, text or accessible actions");
    let reply=kwrok::CHAT_CONTROL+action(kwrok::ChatOp.CopyMessage,32);
    let copy=kwrok::element_rect(tree,reply);
    let fork=kwrok::element_rect(tree,kwrok::CHAT_CONTROL+action(kwrok::ChatOp.ForkTurn,32));
    var last_line=0.0;
    for i in elements.records.len {
        if elements.records[i].element.semantic_role==kgpui::Role.Paragraph {
            let r=tree.nodes[i].bounds;
            last_line=max(last_line,r.y+r.h/2);
        }
    }
    check(copy.w==24 && copy.h==24 && fork.x==copy.x+26 && abs(copy.y+12-last_line-40)<0.5,
        "reply controls or last-line spacing");
    let ops=[kwrok::ChatOp.Upvote,kwrok::ChatOp.Downvote,kwrok::ChatOp.ToggleReactions,kwrok::ChatOp.CopyMessage,
        kwrok::ChatOp.ForkTurn,kwrok::ChatOp.QuoteReply];
    for k in ops.len {
        let button_rect=kwrok::element_rect(tree,kwrok::CHAT_CONTROL+action(ops[k],32));
        check(button_rect.w==24 && button_rect.h==24 && button_rect.y==copy.y && button_rect.x==copy.x+26*(k-3),
            "reply button order or spacing");
    }
    let hit=tree.hit_target(kgpui::Point {bubble.x+bubble.w/2,bubble.y+20});
    check(hit==kwrok::CHAT_PROMPT_NODE+cp,"message does not receive pointer hover");
    kwrok::live_host.state.hover=hit;
    mount(app,800,640);
    let hovered_button=tree.ids.get(kwrok::CHAT_CONTROL+cp);
    guard hovered_button else { abort("hovered prompt copy missing"); }
    check(frame_contains("刚刚") && elements.records[hovered_button].element.alpha==1 &&
        kwrok::element_rect(tree,reply)==copy,"hover moved reply or failed to show time and controls");
    app.messages[0].sent_at_s=0;
    mount(app,800,640);
    check(!frame_contains("刚刚"),"unknown send time was invented");
    kwrok::live_host.state.hover=0;
    app.messages[1].sent_at_s=time_ns()/1000000000-7200;
    app.messages[1].timestamp=app.put_txt("88s");
    mount(app,800,640);
    check(frame_contains("2小时前") && !frame_contains("88s"),"latest answer must use completion time");
    app.messages.push(kwrok::ChatMsg {id:33,session_id:11,kar_turn:2,kind:kwrok::MsgKind.AssistantText,
        body:app.put_txt("next answer"),timestamp:app.put_txt("stopped"),..});
    mount(app,800,640);
    check(!frame_contains("2小时前") && frame_contains("已停止"),"older age persisted or status disappeared");
    kwrok::live_host.state.hover=kwrok::CHAT_REPLY_NODE+action(kwrok::ChatOp.CopyMessage,32);
    mount(app,800,640);
    check(frame_contains("2小时前") && frame_contains("已停止"),"hover did not reveal earlier completion time");
    kwrok::live_host.state.hover=0;
    press(app,kwrok::ChatOp.Upvote,32);
    check(app.messages[1].feedback==1 && app.messages[2].feedback==0,"feedback leaked to sibling reply");
    press(app,kwrok::ChatOp.Downvote,32);
    check(app.messages[1].feedback== -1,"downvote did not replace upvote");
    press(app,kwrok::ChatOp.Downvote,32);
    check(app.messages[1].feedback==0,"downvote did not toggle off");
    for j in 0..2 {
        press(app,kwrok::ChatOp.ToggleReactions,32);
        check(kwrok::sync_grok_pop_anchor(app,tree),"reaction trigger must be visible");
        mount(app,800,640);
        let heart=kwrok::REACTION_ACTION+kwrok::reaction_quick[2];
        let item=kwrok::element_rect(tree,kwrok::WORKSPACE_ROW+heart);
        let anchor=kwrok::grok_pop.anchor;
        let strip=kwrok::element_rect(tree,kwrok::GROK_POP_NODE);
        check(kwrok::workspace_rows.len==6 && kwrok::reaction_symbol(kwrok::reaction_quick[2])=="❤️" &&
            strip.w==190 && strip.h==40 && item.w==28 && item.h==28 && abs(strip.x-max(8.0,anchor.x+12-95))<0.1 &&
            abs(strip.y+20-anchor.y-12+38)<0.1,"reaction geometry and options");
        check(kwrok::handle_action(app,heart,101) && !kwrok::grok_pop_open() &&
            app.messages[1].reaction==(if j==0 { kwrok::reaction_quick[2] } else { 0 }),"reaction toggle or dismissal");
        mount(app,800,640);
    }
    press(app,kwrok::ChatOp.ToggleReactions,32);
    check(kwrok::sync_grok_pop_anchor(app,tree) && kwrok::handle_action(app,kwrok::REACTION_ACTION,102),"more emoji");
    mount(app,800,640);
    let grid=kwrok::element_rect(tree,kwrok::REACTION_GRID);
    check(kwrok::reaction_catalog.len==1923 && kwrok::workspace_rows.len==1923 &&
        kwrok::reaction_symbol(1)=="😀" && kwrok::reaction_symbol(9)=="🙂" && grid.h==328 &&
        kwrok::element_rect(tree,kwrok::GROK_POP_NODE).w==288,"emoji order, count or grid height");
    kwrok::reaction_pan(-0.25);
    check(kwrok::reaction_menu.offset==7.5,"fractional wheel movement");
    kwrok::editor_set(kwrok::ED_SEARCH,"笑脸");
    mount(app,800,640);
    check(kwrok::workspace_rows.len>0 && kwrok::workspace_rows.len<1923 && kwrok::reaction_menu.offset==0,"emoji filtering");
    kwrok::editor_set(kwrok::ED_SEARCH,"no-such-face-928");
    mount(app,800,640);
    check(kwrok::workspace_rows.len==0 && !kwrok::handle_action(app,kwrok::REACTION_ACTION+1,103),"stale emoji action");
    check(kwrok::handle_action(app,kwrok::ACT_GROK_DISMISS,104) && kwrok::ed_search.text.len==0,"reaction query not cleared");
    mount(app,800,640);
    kwrok::editor_set(kwrok::ED_COMPOSER,"unsent");
    check(kwrok::ed_composer.select_range(0,3),"select draft");
    press(app,kwrok::ChatOp.QuoteReply,32);
    check(kwrok::inline_runs.len==1 && kwrok::inline_label(kwrok::inline_runs[0])=="\"short answer\"" &&
        kwrok::inline_path(kwrok::inline_runs[0]).len==0,"reply lost its label or became a file");
    check(kwrok::ed_composer.text=="unsent \"short answer\" " && kwrok::ed_composer.undo() &&
        kwrok::ed_composer.text=="unsent" && app.streams.len==0,"quote replaced selection, sent or failed undo");
    kwrok::editor_set(kwrok::ED_COMPOSER,"");
    app.messages.clear();
}

fn has_chat_sweep(label:const u8[:]) -> bool {
    for slot in kwrok::paint_slots {
        if slot.kind==kwrok::PAINT_TEXT_SHIMMER && slot.val==15 &&
            kwrok::str_eq(kwrok::paint_strings[slot.text_start..slot.text_start+slot.text_len],label) { return true; }
    }
    false
}
// Use the idle paint path without rebuilding the layout. A registered paint
// slot alone does not prove that any pixels changed.
fn idle_chat_frame(app:kwrok::AppState&,ms:i64) {
    app.motion.now_ms=ms;
    check(kwrok::paint_kwrok_scene(app,kwrok::live_book,tree,elements,state,scene,kwrok::live_font_scale),"idle frame");
}
fn stationary_status(app:kwrok::AppState&,label:const u8[:],ms:i64) -> i64 {
    idle_chat_frame(app,ms);
    var intensity:i64= -1;
    for cmd in scene.commands {
        match cmd.paint {
            Text t => {
                if scene.bytes[t.start..t.start+t.length]!=label { continue; }
                check(intensity<0,"reduced motion split a status into moving highlights");
                intensity=cmd.ink.r;
            },
            _ => {},
        }
    }
    check(intensity>=0,str("missing status ",label));
    intensity
}
fn reasoning_peak(app:kwrok::AppState&,ms:i64) -> f32 {
    idle_chat_frame(app,ms);
    var darkest:i64=255;
    var brightest:i64=0;
    var at:f32=0;
    for cmd in scene.commands {
        match cmd.paint {
            Text t => {
                if scene.bytes[t.start..t.start+t.length]=="思考中" {
                    let intensity:i64=cmd.ink.r;
                    darkest=min(darkest,intensity);
                    if intensity>brightest { brightest=intensity; at=cmd.clip.x+cmd.clip.w/2; }
                }
            },
            _ => {},
        }
    }
    check(brightest-darkest>=30,"reasoning status has no visible contrast");
    at
}
fn exercise_pending(app:kwrok::AppState&) {
    let focused=app.window_focused;
    let original_editor=app.active_editor_id;
    let original_dark=app.dark_mode;
    let original_motion=app.motion;
    app.active_editor_id=kwrok::ED_COMPOSER;
    app.window_focused=true;
    app.messages.push(kwrok::ChatMsg {id:41,session_id:11,kar_turn:1,kind:kwrok::MsgKind.AssistantText,
        timestamp:app.put_txt("streaming"),..});
    app.streams.push(kwrok::LiveAiStream {session_id:11,msg_id:41,kar_turn:1,started_ms:100,..});
    for dark in [true,false] {
        app.dark_mode=dark;
        mount(app,800,640);
        check(label_style("思考中",15,418) && !frame_contains("正在规划下一步") && action(kwrok::ChatOp.CopyMessage,41)==0,
            "initial wait must be a non-copyable status");
        let peak=stationary_status(app,"思考中",0);
        check(kwrok::composer_caret_on(app),"empty follow-up field has no insertion point");
        let base=stationary_status(app,"思考中",700);
        check(!kwrok::composer_caret_on(app) && (if dark { peak-base } else { base-peak })>30,
            "quiet stream froze the composer blink or progress brightness");
        app.window_focused=false;
        let idle=stationary_status(app,"思考中",1400);
        check(!kwrok::composer_caret_on(app) && stationary_status(app,"思考中",2100)==idle,"background chat kept animating");
        app.window_focused=true;
    }
    app.streams[0].active_tools=1;
    app.messages.push(kwrok::ChatMsg {id:43,session_id:11,kar_turn:1,kind:kwrok::MsgKind.ToolRow,
        title:app.put_txt("command"),timestamp:app.put_txt("running"),tool_item:app.put_txt("cmd-43"),..});
    mount(app,800,640);
    let command=stationary_status(app,"正在运行命令",0);
    check(stationary_status(app,"正在运行命令",700)>command+30,"running tool lost its progress highlight");
    let _=app.messages.pop();
    app.streams[0].active_tools=0;
    app.reduced_motion=false;
    app.zh_locale=false;
    mount(app,320,640);
    check(has_chat_sweep("Thinking") && !frame_contains("Planning next steps"),"localized pending sweep");
    app.window_focused=false;
    mount(app,320,640);
    check(label_style("Thinking",15,418) && !has_chat_sweep("Thinking"),
        "unfocused window kept the pending animation running");
    app.window_focused=true;
    app.zh_locale=true;
    for mode in [kwrok::DraftMode.Goal,kwrok::DraftMode.Ask,kwrok::DraftMode.Debug] {
        app.streams[0].policy.mode=mode;
        mount(app,800,640);
        check(has_chat_sweep("思考中") && !frame_contains("正在规划下一步"),"non-plan draft showed planning");
    }
    app.streams[0].policy.mode=kwrok::DraftMode.Normal;
    app.streams[0].policy.planning=true;
    mount(app,800,640);
    check(has_chat_sweep("正在规划下一步") && !frame_contains("思考中"),"plan mode lost its initial status");
    app.messages.push(kwrok::ChatMsg {id:42,session_id:11,kar_turn:1,kind:kwrok::MsgKind.ReasoningFold,..});
    app.streams[0].think_id=42;
    app.streams[0].reasoning_since_ms=200;
    mount(app,800,640);
    check(has_chat_sweep("正在规划下一步") && !frame_contains("思考中"),"plan mode lost its live planning label");
    app.streams[0].policy.planning=false;
    app.dark_mode=true;
    mount(app,800,640);
    var broad=false;
    for slot in kwrok::paint_slots {
        if slot.kind==kwrok::PAINT_TEXT_SHIMMER && slot.val==15 && slot.val2>=150 { broad=true; }
    }
    check(broad && has_chat_sweep("思考中") && !frame_contains("正在规划下一步") &&
        action(kwrok::ChatOp.ToggleDetail,42)==0 && !kwrok::str_contains_ci(ax.bytes,"Toggle Reasoning"),
        "duration-only reasoning created a second placeholder or empty fold");
    let left=reasoning_peak(app,500);
    let right=reasoning_peak(app,780);
    check(right>left+8,"thinking sweep did not move on idle frames");
    app.dark_mode=original_dark;
    app.reduced_motion=true;
    mount(app,800,640);
    let status_start=stationary_status(app,"思考中",0);
    check(label_style("思考中",15,418) && abs(stationary_status(app,"思考中",700)-status_start)>30,
        "reasoning label lost its reduced motion brightness change");
    kwrok::stream_reasoning_end(app.streams[0],475);
    kwrok::stream_append(app.streams[0].answer,"收到");
    mount(app,800,640);
    check(frame_contains("思考了") && frame_contains("片刻") && frame_contains("收到") &&
        !frame_contains("思考中") && !frame_contains("生成中") &&
        action(kwrok::ChatOp.ToggleDetail,42)==0 && action(kwrok::ChatOp.CopyMessage,42)==0,
        "measured reasoning without a summary must remain a status");
    var status=kgpui::Rect {..};
    var reply=kgpui::Rect {..};
    for i in elements.records.len {
        let role=elements.records[i].element.semantic_role;
        if role==kgpui::Role.Status { status=tree.nodes[i].bounds; }
        if role==kgpui::Role.Paragraph { reply=tree.nodes[i].bounds; }
    }
    check(status.h==20 && reply.h==24 && abs(status.x-reply.x)<0.5 &&
        abs(reply.y+reply.h/2-status.y-status.h/2-38)<0.5,"reasoning and reply line alignment");
    app.streams[0].reasoning_ms= -1;
    mount(app,800,640);
    check(frame_contains("收到") && !frame_contains("思考过程") && !frame_contains("思考了"),
        "empty reasoning event left a title with no duration or content");
    kwrok::stream_append(app.streams[0].thinking,"public summary");
    mount(app,800,640);
    check(frame_contains("思考过程") && !frame_contains("public summary") &&
        action(kwrok::ChatOp.ToggleDetail,42)>0,"public summary did not start collapsed");
    press(app,kwrok::ChatOp.ToggleDetail,42);
    mount(app,800,640);
    check(frame_contains("public summary") && copy_to_memory(app,click(kwrok::ChatOp.CopyMessage,42)) &&
        copied=="public summary","expanded public summary was not readable and copyable");
    kwrok::stream_bytes.free_slice(app.streams[0].thinking.data);
    kwrok::stream_bytes.free_slice(app.streams[0].answer.data);
    let _=app.streams.pop();
    app.messages.clear();
    app.motion=original_motion;
    app.active_editor_id=original_editor;
    app.window_focused=focused;
}

fn exercise_reasoning_clock(app:kwrok::AppState&) {
    let thought="data: {\"choices\":[{\"delta\":{\"reasoning_content\":\"observed\"}}]}\n";
    let text="data: {\"choices\":[{\"delta\":{\"content\":\"answer\"}}]}\n";
    for ms in [275,2500,0,-1] {
        var job=kwrok::LiveAiStream {backend:3,session_id:11,msg_id:41,kar_turn:1,started_ms:100,..};
        check(kwrok::process_stream_lines(app,job,thought,4100) && job.reasoning_since_ms==4100,"reasoning start");
        if ms>=0 {
            check(kwrok::process_stream_lines(app,job,text,4100+ms) && job.reasoning_since_ms<0,"reasoning boundary");
            check(kwrok::process_stream_lines(app,job,text,14100),"continued answer");
        }
        if ms==275 {
            app.streams.push(job);
            mount(app,800,640);
            check(frame_contains("片刻") && !frame_contains("思考中"),"answer kept the thinking indicator running");
            let _=app.streams.pop();
        }
        kwrok::store_stream_reasoning(app,job);
        kwrok::cleanup_stream(app,job);
        check(app.messages.len==1 && app.txt(app.messages[0].body)=="observed" &&
            app.messages[0].reasoning_ms==(if ms>0 { ms } else { -1 }),"wrong reasoning content or duration");
        mount(app,800,640);
        if ms>0 {
            let duration=if ms<1000 { "片刻" } else { "2秒" };
            check(frame_contains("思考了") && frame_contains(duration) && !frame_contains("Thought for"),"localized reasoning time");
        } else { check(frame_contains("思考过程") && !frame_contains("思考了"),"unmeasured reasoning duration displayed"); }
        if ms==2500 {
            app.zh_locale=false;
            mount(app,800,640);
            check(frame_contains("Thought for") && frame_contains("2s"),"reasoning language did not follow the session");
            app.zh_locale=true;
        }
        app.messages.clear();
    }
}

fn tool_card_control(op:kwrok::ChatOp) -> i64 {
    for t in tree.targets {
        let act=elements.element_action(tree,t.id);
        if !t.enabled || t.bounds.w<=0 || t.bounds.h<=0 || kwrok::chat_command(act).op!=op { continue; }
        let x=t.bounds.x+t.bounds.w/2;
        let y=t.bounds.y+t.bounds.h/2;
        if tree.hit_target(kgpui::Point {x,y})!=t.id { continue; }
        let _=kgpui::dispatch(state,tree.targets,kgpui::Input {x:x,y:y,down:true,..});
        let hit=kgpui::dispatch(state,tree.targets,kgpui::Input {x:x,y:y,up:true,..});
        check(hit==t.id,"wrong tool artifact control");
        return act;
    }
    abort("missing or obscured tool artifact control");
}

fn exercise_command_creation(root:const u8[:]) {
    let path=kwrok::literal_output_target("printf data > ./note.md");
    check(path=="note.md","literal redirect path");
    check(kwrok::literal_output_target("/bin/zsh -lc 'printf KWORK_OK > note.md'")=="note.md",
        "quoted CLI command wrapper");
    for command in ["echo hi >> note.md","echo hi > $target","echo hi > ../note.md","echo hi > a > b",
                    "echo 'example > note.md'","cat old.md # > note.md","cd sub && echo x > note.md"] {
        check(kwrok::literal_output_target(command).len==0,"ambiguous or unsafe output target");
    }
    let repo=str(root,"/command-creation");
    var out:u8[>..]=[];
    var err:u8[>..]=[];
    check(make_dir(repo),"isolated command fixture");
    defer { let _=kwrok::run_cmd_sync(["/bin/rm","-rf","--",repo],root,out,err); }
    let old=str(repo,"/old.md");
    check(kwrok::run_cmd_sync(["/usr/bin/git","init","-q","-b","main","--template="],repo,out,err)==0 &&
        write_file(old,"existing\n"),"command fixture repository");
    let before=kwrok::capture_worktree_tree_sha(repo,root);
    check(write_file(old,"existing\nchanged\n") && write_file(str(repo,"/note.md"),"one\ntwo\n") &&
        write_file(str(repo,"/other.md"),"unrelated\n"),"command fixture changes");
    let after=kwrok::capture_worktree_tree_sha(repo,root);
    let reply="已创建 `note.md`。";
    check(kwrok::command_creation_confirmed(repo,before,after,path,reply)==2 &&
        kwrok::command_creation_confirmed(repo,before,after,path,"[note.md](note.md)")==2,"new output and line count");
    check(kwrok::command_creation_confirmed(repo,before,after,"other.md",reply)==0 &&
        kwrok::command_creation_confirmed(repo,before,after,path,"`other/note.md`")==0 &&
        kwrok::command_creation_confirmed(repo,before,after,"old.md","`old.md`")==0,"unrelated or pre-existing output");
}

fn exercise_tool_card(root:const u8[:]) {
    var app=kwrok::AppState {..};
    let dir=str(root,"/turn-card");
    let file=str(dir,"/Guide.md");
    check(make_dir(dir) && write_file(file,"# Guide\n2\n3\n4\n5\n6\n7\n8\n9\n10\n11\n12\n13\n"),"tool preview fixture");
    defer { kwrok::release_documents(app); let _=delete_file(file); let _=delete_dir(dir); }
    app.active_worktree_id=1;
    app.zh_locale=true;
    app.dark_mode=true;
    app.reduced_motion=true;
    app.worktrees.push(kwrok::WorktreeInfo {id:1,path:app.put_txt(dir),..});
    app.sessions.push(kwrok::SessionInfo {id:11,worktree_id:1,kar_turns:2,..});
    let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"Artifact",kwrok::ProviderKind.OpenAI,11,-1);
    app.messages.push(kwrok::ChatMsg {id:780,session_id:11,kar_turn:2,kind:kwrok::MsgKind.ToolRow,
        title:app.put_txt("create_file"),delta_add:13,timestamp:app.put_txt("done"),tool_item:app.put_txt("create-1"),
        tool_subject:app.put_txt("Guide.md"),tool_path:app.put_txt("Guide.md"),tool_offset:0,..});
    app.messages.push(kwrok::ChatMsg {id:781,session_id:11,kar_turn:2,kind:kwrok::MsgKind.AssistantText,
        body:app.put_txt("已写成 [Guide.md](Guide.md)。"),worked_ms:13000,..});
    // Same basename, different worktree and pre-existing edits to Guide.md
    // must not change this turn's filenames or its line counts.
    app.diff_files.push(kwrok::DiffFile {worktree_id:1,path:app.put_txt("other/Guide.md"),additions:88,..});
    app.diff_files.push(kwrok::DiffFile {worktree_id:99,path:app.put_txt("Guide.md"),deletions:77,..});
    app.diff_files.push(kwrok::DiffFile {worktree_id:1,path:app.put_txt("unrelated.k"),additions:4,..});
    app.diff_files.push(kwrok::DiffFile {worktree_id:1,path:app.put_txt("Guide.md"),status_code:'?',
        additions:101,deletions:22,working:true,..});
    mount(app,922,760);
    let card=kwrok::element_rect(tree,kwrok::CHAT_REVIEW_CARD);
    let header=kwrok::element_rect(tree,kwrok::CHAT_REVIEW_HEADER);
    let row=kwrok::element_rect(tree,kwrok::CHAT_REVIEW_ROW);
    let reply=kwrok::element_rect(tree,kwrok::CHAT_REPLY_NODE+action(kwrok::ChatOp.CopyMessage,781));
    check(card.w==738 && card.h==68 && card.x==reply.x+12 && card.y==reply.y+reply.h+24 &&
        header.y==card.y+5 && row.y==header.y+28 && row.h==28,"artifact card geometry");
    check(frame_contains("1 个文件已更改") && frame_contains("审核") && kwrok::element_rect(tree,kwrok::CHAT_REVIEW_ROW+1).w==0,
        "mixed unrelated files into a turn card");
    var icon=false;
    var name=false;
    var count=false;
    for i in elements.records.len {
        let rec=elements.records[i];
        if rec.parent<0 || elements.records[rec.parent].element.id!=kwrok::CHAT_REVIEW_ROW { continue; }
        let painted_icon=kwrok::paint_index.get(rec.element.id);
        if painted_icon { icon=kwrok::paint_slots[painted_icon].a==kwrok::ICON_MARKDOWN; continue; }
        let value=elements.bytes[rec.text..rec.name];
        if value=="Guide.md" { name=tree.nodes[i].bounds.x==card.x+36.5; }
        else if value=="+13" { count=rec.element.font_size==14; }
        else { check(value.len==0,"unexpected artifact count or filename"); }
    }
    check(icon && name && count,"missing Markdown icon, label or tool-specific +13");
    check(action(kwrok::ChatOp.OpenToolFile,780)==0 && action(kwrok::ChatOp.ChangeDiff,780)==0,
        "collapsed write exposed its detail actions");
    press(app,kwrok::ChatOp.OpenGenerated,781);
    check(app.apps_panel_open && app.apps_tab==kwrok::AppsTab.Files && kwrok::markdown_previewing(app) &&
        kwrok::apps_tab_title(app,2)=="Guide.md","generated link did not open Markdown preview");
    app.apps_panel_open=false;
    app.messages.push(kwrok::ChatMsg {id:779,session_id:11,kar_turn:2,kind:kwrok::MsgKind.UserPrompt,
        body:app.put_txt("继续补充"),tool_offset:0,..});
    mount(app,922,760);
    check(frame_contains("继续补充") && frame_contains("1 个文件已更改") &&
        action(kwrok::ChatOp.ReviewFile,781)>0,"same-turn steer hid the file review card");
    press(app,kwrok::ChatOp.OpenGenerated,781);
    check(app.apps_panel_open && kwrok::markdown_previewing(app) && kwrok::apps_tab_title(app,2)=="Guide.md",
        "same-turn steer hid the generated file link");
    app.apps_panel_open=false;
    let _=app.messages.pop();
    let saved_body=app.messages[1].body;
    let reply_texts=["文件\n- [Guide.md](Guide.md)","1. `Guide.md`","> [Guide.md](./Guide.md)",
                       "## [Guide.md](Guide.md)","| 文件 | 状态 |\n| --- | --- |\n| [Guide.md](Guide.md) | OK |"];
    for j in reply_texts.len {
        app.messages[1].body=app.put_txt(reply_texts[j]);
        mount(app,922,760);
        press(app,kwrok::ChatOp.OpenGenerated,781);
        check(app.apps_panel_open && app.apps_tab==kwrok::AppsTab.Files && kwrok::markdown_previewing(app) &&
            kwrok::apps_tab_title(app,2)=="Guide.md","generated file in Markdown block did not open preview");
        app.apps_panel_open=false;
    }
    app.messages[1].body=app.put_txt("- [Guide.md](other/Guide.md)");
    mount(app,922,760);
    check(action(kwrok::ChatOp.OpenGenerated,781)==0 && action(kwrok::ChatOp.PreviewLink,781)>0,
        "unrelated basename in list became a generated link");
    app.messages[1].body=saved_body;
    mount(app,922,760);
    press(app,kwrok::ChatOp.ToggleWrite,780);
    mount(app,922,760);
    press(app,kwrok::ChatOp.OpenToolFile,780);
    check(app.apps_panel_open && app.apps_tab==kwrok::AppsTab.Files && kwrok::markdown_previewing(app) &&
        kwrok::apps_tab_title(app,2)=="Guide.md","expanded write did not open Markdown preview");
    app.apps_panel_open=false;
    mount(app,922,760);
    press(app,kwrok::ChatOp.ChangeDiff,780);
    check(app.apps_panel_open && app.apps_tab==kwrok::AppsTab.Changes && app.active_diff_file==3 &&
        !app.review.all && app.diff_lines.len==14,"expanded write did not open its own diff");
    app.apps_panel_open=false;
    mount(app,922,760);
    press(app,kwrok::ChatOp.ToggleWrite,780);
    mount(app,922,760);
    let file_action=tool_card_control(kwrok::ChatOp.ReviewFile);
    let review_action=tool_card_control(kwrok::ChatOp.ReviewChanges);
    let guide=app.diff_files[3];
    app.diff_files[3]=app.diff_files[0];
    app.diff_files[0]=guide;
    for act in [file_action,review_action] {
        app.apps_panel_open=false;
        check(kwrok::ui_action(app,act,100) && app.apps_panel_open && app.apps_tab==kwrok::AppsTab.Changes &&
            !app.review.all && app.active_diff_file==0 && app.diff_lines.len==14,"artifact did not review the exact file after refresh");
    }
    app.apps_panel_open=false;
    app.diff_files[0].path=app.put_txt("replacement.md");
    check(!kwrok::ui_action(app,file_action,101) && !kwrok::ui_action(app,review_action,101) && !app.apps_panel_open,
        "stale review widened to unrelated changes");
    app.diff_files[0]=guide;
    app.messages[0].timestamp=app.put_txt("error");
    mount(app,922,760);
    check(kwrok::element_rect(tree,kwrok::CHAT_REVIEW_CARD).w==0 && action(kwrok::ChatOp.OpenGenerated,781)==0 &&
        action(kwrok::ChatOp.ToggleWrite,780)==0,"failed edit exposed a working-tree card or tool control");
    app.messages[0].timestamp=app.put_txt("done");
    app.messages.push(kwrok::ChatMsg {id:782,session_id:11,kar_turn:2,kind:kwrok::MsgKind.ToolRow,
        title:app.put_txt("edit_file"),meta:app.put_txt("ok"),delta_add:2,delta_del:1,
        timestamp:app.put_txt("tool"),tool_path:app.put_txt("Guide.md"),..});
    app.messages.push(kwrok::ChatMsg {id:783,session_id:11,kar_turn:2,kind:kwrok::MsgKind.ToolRow,
        title:app.put_txt("edit_file"),meta:app.put_txt("ok"),delta_add:5,delta_del:2,
        timestamp:app.put_txt("tool"),tool_path:app.put_txt("unrelated.k"),..});
    app.messages.push(kwrok::ChatMsg {id:784,session_id:11,kar_turn:1,kind:kwrok::MsgKind.ToolRow,
        title:app.put_txt("edit_file"),meta:app.put_txt("ok"),delta_add:19,tool_path:app.put_txt("other/Guide.md"),..});
    let owner=kwrok::chat_owner(app,0,app.messages[1],-1);
    let files=kwrok::chat_review_files(app,owner);
    check(files.count==2 && files.rows[0].index==0 && files.rows[0].added==14 &&
        files.rows[0].removed==0 && files.rows[1].index==2 && files.rows[1].added==5 && files.rows[1].removed==2,
        "duplicate paths, earlier turns or API tool counts mixed into a change card");
    app.messages.push(kwrok::ChatMsg {id:785,session_id:11,kar_turn:3,kind:kwrok::MsgKind.UserPrompt,
        body:app.put_txt("hello"),..});
    check(!kwrok::ui_action(app,file_action,102) && !kwrok::ui_action(app,review_action,102) &&
        !app.apps_panel_open,"prior review remained actionable after a new prompt");
    mount(app,922,760);
    check(kwrok::element_rect(tree,kwrok::CHAT_REVIEW_CARD).w==0,"unanswered prompt inherited a file card");
    app.sessions[0].kar_turns=3;
    app.messages.push(kwrok::ChatMsg {id:786,session_id:11,kar_turn:3,kind:kwrok::MsgKind.AssistantText,
        body:app.put_txt("hello again"),..});
    mount(app,922,760);
    check(kwrok::element_rect(tree,kwrok::CHAT_REVIEW_CARD).w==0 && kwrok::chat_changes(app).count==3,
        "plain reply claimed the dirty tree or hid global Git changes");
    // Kar restores tool rows after the answer. A read is not a write.
    var saved=kwrok::KarActivity {..};
    check(kwrok::activity_add(saved,"hello again","read_file","done","Guide.md","Guide.md",1,3,0),"saved read");
    check(kwrok::activity_add(saved,"hello again","list_files","done","Kwork","",0,0,0) &&
        !kwrok::activity_add(saved,"hello again","list_files","done","Kwork","Kwork",0,0,0),
        "directory summary must retain only the basename and no clickable file");
    let current=kwrok::chat_owner(app,0,app.messages[app.messages.len-1],-1);
    kwrok::restore_turn_activity(app,11,3,dir,kwrok::ProviderKind.OpenAI,saved);
    check(kwrok::chat_review_files(app,current).count==0,"restored read claimed a dirty file");
    var writes=kwrok::KarActivity {..};
    check(kwrok::activity_add(writes,"hello again","edit_file","done","Guide.md","Guide.md",0,0,0,2,1),"saved edit");
    kwrok::restore_turn_activity(app,11,3,dir,kwrok::ProviderKind.OpenAI,writes);
    let restored=kwrok::chat_review_files(app,current);
    check(restored.count==1 && restored.rows[0].added==2 && restored.rows[0].removed==1,
        "restored write lost its own operation counts");
    app.sessions[0].kar_turns=4;
    check(kwrok::chat_review_files(app,current).count==0,"missing final Kar row exposed a stale review");
    kwrok::out_line("PASS generated file links, tool detail, Markdown change card, operation counts and targeted review");
}

// Inspect the actual RGBA masks that are uploaded for the two fills.
// A rectangular scissor on the parent alone does not protect these corners.
fn exercise_git_pill() {
    var app=kwrok::AppState {..};
    app.zh_locale=true;
    app.active_project_id=1; app.active_worktree_id=2;
    app.projects.push(kwrok::ProjectInfo {id:1,is_git:true,..});
    app.worktrees.push(kwrok::WorktreeInfo {id:2,project_id:1,branch:app.put_txt("main"),path:app.put_txt("/tmp"),..});
    app.sessions.push(kwrok::SessionInfo {id:3,worktree_id:2,..});
    let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"Chat",kwrok::ProviderKind.OpenAI,3,-1);
    app.composer_session=3;
    check(kwrok::chat_git_default(app)==0,"main branch split button");
    for dark in [true,false] {
        let th=kwrok::active_theme(dark);
        kwrok::reset_frame_uids();
        check(elements.render_elements(tree,state,kgpui::Rect {0,0,720,100}) { u =>
            let root=u.child(-1,kgpui::div(1).size_full().flex_col());
            kwrok::chat_dock_row(u,root,app,th,0,720,0,true);
            check(u.measure_fonts(kwrok::live_book.ui_faces,14,2),"dock fonts");
        },"split pill layout");
        let pill=kwrok::element_rect(tree,kwrok::CHAT_GIT_PILL);
        check(pill.w==137 && pill.h==28,"commit button geometry");
        for id in [kwrok::CHAT_GIT_PRIMARY,kwrok::CHAT_GIT_MENU] {
            let r=kwrok::element_rect(tree,id);
            check(r.h==26 && tree.hit_target(kgpui::Point {r.x+r.w/2,r.y+13})==id,"git hit target");
            let left=id==kwrok::CHAT_GIT_PRIMARY;
            state.hover=id;
            for press in [false,true] {
                state.capture=if press { id } else { 0 };
                check(elements.paint_elements(tree,state,scene,2),"git pill paint");
                let img=scene.images.get(id);
                guard img else { abort("missing rounded split button texture"); }
                let edge=if left { 0 } else { img.width-1 };
                let seam=img.width-1-edge;
                for y in [0,img.height-1] {
                    let row=img.start+4*y*img.width+3;
                    check(scene.bytes[row+4*edge]==0,"split fill escapes rim");
                    check(scene.bytes[row+4*seam]>0,"gap in split fill");
                }
            }
        }
        state.hover=0; state.capture=0;
    }
}

fn exercise_chat_dock() {
    var app=kwrok::AppState {..};
    app.active_worktree_id=1;
    app.reduced_motion=true;
    app.sidebar_open=false;
    app.worktrees.push(kwrok::WorktreeInfo {id:1,..});
    app.sessions.push(kwrok::SessionInfo {id:601,worktree_id:1,..});
    app.sessions.push(kwrok::SessionInfo {id:602,worktree_id:1,..});
    let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"First",kwrok::ProviderKind.OpenAI,601,-1);
    var text:u8[>..]=[];
    for i in 0..42 { text.append("Transcript line\n"); }
    let body=app.put_txt(text);
    app.messages.push(kwrok::ChatMsg {id:700,session_id:601,kind:kwrok::MsgKind.AssistantText,body:body,..});
    app.messages.push(kwrok::ChatMsg {id:701,session_id:601,kind:kwrok::MsgKind.AssistantText,
        body:app.put_txt("1\n2\n3\n4\nLast line"),..});
    app.messages.push(kwrok::ChatMsg {id:702,session_id:602,kind:kwrok::MsgKind.AssistantText,body:body,..});
    app.chat_scroll_owner[0]=601;
    let sc=app.chat0_scroll;
    app.motion.cur_composer_height=46;
    mount(app,720,640,false,601);
    check(sc.scroll_to_bottom(tree),"queue dock tail");
    mount(app,720,640,false,601);
    var tail=kwrok::chat_tail_layout(app,tree);
    app.sessions[0].composer_card=true;
    app.motion.cur_composer_height=170;
    mount(app,720,640,false,601);
    check(kwrok::retain_chat_tail(app,tree,tail) && sc.is_scrolled_to_end(tree),"growing the composer lost the tail");
    let guard_box=kwrok::element_rect(tree,kwrok::CHAT_DOCK_GUARD);
    let last=kwrok::element_rect(tree,kwrok::CHAT_CONTROL+action(kwrok::ChatOp.CopyMessage,701));
    check(guard_box.h>0 && last.h==24 && last.y+last.h<=guard_box.y-15,"final actions hidden by the composer");

    // Position an earlier Copy button behind the composer. A pointer must
    // miss it, but Tab must reveal it above the floating controls.
    let id=kwrok::CHAT_CONTROL+action(kwrok::ChatOp.CopyMessage,700);
    let button=kwrok::element_rect(tree,id);
    let y=sc.offset(tree).y+guard_box.y+10-button.y;
    check(button.h==24 && sc.set_offset(tree,kgpui::Point {0,y}),"position covered reply action");
    app.chat_off_bottom_mask=kwrok::chat_scroll_mask(app,tree);
    mount(app,720,640,false,601);
    let covered=kwrok::element_rect(tree,id);
    let row=kwrok::element_rect(tree,kwrok::CHAT_FLOAT_ROW);
    let hit=tree.hit_target(kgpui::Point {covered.x+12,covered.y+12});
    check(row.h>0 && covered.y>guard_box.y && !tree.contains_target(sc.id,hit),"pointer crossed the floating dock");
    var keys=kgpui::State {focus:id,..};
    check(!kwrok::reveal_chat_focus(app,tree,keys) && sc.offset(tree).y==y,"pointer focus moved the transcript");
    check(tree.focus_prev(keys) && tree.focus_next(keys) && keys.focus==id && kwrok::reveal_chat_focus(app,tree,keys),
        "Tab did not scroll the reply action above the dock");
    let shown=kwrok::element_rect(tree,id);
    check(shown.y+shown.h<=row.y-7 && tree.hit_target(kgpui::Point {shown.x+12,shown.y+12})==id,
        "keyboard focus still covered");

    check(sc.set_offset(tree,kgpui::Point {0,-75}),"read previous messages");
    tail=kwrok::chat_tail_layout(app,tree);
    mount(app,620,560,false,601);
    check(!kwrok::retain_chat_tail(app,tree,tail) && sc.offset(tree).y== -75,"resize overrode manual scrolling");
    check(sc.scroll_to_bottom(tree),"tail before switch");
    mount(app,620,560,false,601);
    tail=kwrok::chat_tail_layout(app,tree);
    app.sessions[1].reading_offset= -44;
    let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"Second",kwrok::ProviderKind.OpenAI,602,-1);
    kwrok::prepare_chat_scroll(app,tree);
    mount(app,720,610,false,602);
    check(!kwrok::retain_chat_tail(app,tree,tail) && sc.offset(tree).y== -44,"previous tab overrode reading position");
    app.split_layout=kwrok::SplitLayout.SplitHorizontal;
    let _=kwrok::ensure_pane_tab(app,1,kwrok::PaneKind.Chat,"First",kwrok::ProviderKind.OpenAI,601,-1);
    app.chat_scroll_owner[1]=601;
    mount(app,1320,720,true);
    check(app.chat1_scroll.scroll_to_bottom(tree),"pin second split");
    mount(app,1320,720,true);
    tail=kwrok::chat_tail_layout(app,tree);
    mount(app,1200,540,true);
    check(kwrok::retain_chat_tail(app,tree,tail) && sc.offset(tree).y== -44 && app.chat1_scroll.is_scrolled_to_end(tree),
        "resizing one pinned split changed the other reader");
    let _=sc.set_offset(tree,kgpui::Point {0,0});
    kwrok::out_line("PASS dock overlap, Tab reveal, composer growth, session restore and independent split scroll");
}

fn exercise_markdown_symbols(app:kwrok::AppState&) {
    let body=str("| 能力 | 具体能做什么 |\n| --- | --- |\n",
        "| 💻 写代码 | 项目开发 |\n| **👩🏽‍💻编程** | 代码审核 |\n",
        "| 🗂️🇨🇳文件 | `📄文稿` |\n| [🔎查询](https://example.org) | 检索 |");
    app.messages.push(kwrok::ChatMsg {id:88,session_id:11,kar_turn:1,kind:kwrok::MsgKind.AssistantText,
        body:app.put_txt(body),..});
    for width in [820,210] {
        mount(app,width);
        check(role_count(kgpui::Role.Table)==1 && role_count(kgpui::Role.Cell)==8 &&
            label_style(" 写代码",14,400) && label_style("编程",14,600) && label_style("文件",14,400) &&
            label_style("文稿",13,0,true) && label_style("查询",14,400),
            "emoji forced adjacent table text into a fallback label");
        var icons=0;
        for cmd in scene.commands {
            match cmd.paint {
                Image im => {
                    if im.width==40 && im.height==40 {
                        check(cmd.rect.w==cmd.rect.h && cmd.rect.w>=15 && cmd.rect.w<=16,"table emoji size");
                        icons++;
                    }
                },
                _ => {},
            }
        }
        check(icons==6 && !frame_contains("💻") && !frame_contains("🇨🇳") &&
            kwrok::str_contains_ci(ax.bytes,"👩🏽‍💻"),"emoji sequence split or lost from accessibility");
    }
    mount(app,820);
    check(copy_to_memory(app,click(kwrok::ChatOp.CopyMessage,88)) && copied==body,"emoji changed source Markdown");
    let _=app.messages.pop();
    kwrok::out_line("PASS Markdown emoji, CJK, bold, code, links, stacked cells and exact copy");
}

fn exercise_messages(app:kwrok::AppState&,prompt:const u8[:],answer:const u8[:],code:const u8[:]) {
    for width in [320,428,764,768,1100] {
        app.dark_mode=width<764;
        app.zh_locale=app.dark_mode;
        check_layout(app,width);
    }
    mount(app);
    check(!frame_contains("prompt-end") && !frame_contains("reasoning-end") && !frame_contains("tool-end"),"initial collapse");
    kwrok::show_toast(app,"Earlier warning",true,45);
    let previous_toast=app.toast_until_ms;
    check(!kwrok::str_contains_ci(ax.bytes,"Read aloud"),"unexpected speech action on a text reply");
    check(copy_to_memory(app,click(kwrok::ChatOp.CopyMessage,21)) && copied==prompt,"collapsed prompt copy");
    check(copy_to_memory(app,click(kwrok::ChatOp.CopyMessage,22)) && copied==answer,"message copy changed Markdown");
    let code_copy=click(kwrok::ChatOp.CopyCode,22);
    check(copy_to_memory(app,code_copy) && copied==code,"code copy lost CRLF, tabs or whitespace");
    mount(app);
    check(kwrok::str_contains_ci(ax.bytes,"Copied") && app.toast_until_ms==previous_toast &&
        app.toast_is_warning && app.txt(app.toast_text)=="Earlier warning",
        "copy must confirm on the control without triggering a notification");
    check(copy_to_memory(app,click(kwrok::ChatOp.CopyCode,22,1)) && copied=="let last = 2;","second fence offset");
    check(copy_to_memory(app,code_copy,false) && copied.len==0 && app.toast_is_warning &&
        app.txt(app.toast_text)=="Copy failed","copy failure feedback");
    press(app,kwrok::ChatOp.ToggleCode,22);
    mount(app);
    check(!frame_contains("code-one") && frame_contains("let last") && copy_to_memory(app,click(kwrok::ChatOp.CopyCode,22)) &&
        copied==code,"independent code collapse or copy");
    press(app,kwrok::ChatOp.ToggleCode,22);
    press(app,kwrok::ChatOp.TogglePrompt,21);
    press(app,kwrok::ChatOp.ToggleDetail,23);
    press(app,kwrok::ChatOp.ToggleDetail,24);
    mount(app);
    check(frame_contains("prompt-end") && frame_contains("reasoning-end") && frame_contains("tool-end") && frame_contains("code-one"),
        "expand full prompt, reasoning and tool");
    check(copy_to_memory(app,click(kwrok::ChatOp.CopyMessage,23)) && copied=="**reasoning-end**","reasoning copy");
    let old=action(kwrok::ChatOp.CopyMessage,24);
    press(app,kwrok::ChatOp.ToggleDetail,24);
    mount(app);
    check(!copy_to_memory(app,old) && copied.len==0,"stale folded detail copied");
    let previous=app.active_tab_g0;
    let a=action(kwrok::ChatOp.CopyMessage,22);
    app.active_tab_g0= -1;
    check(!copy_to_memory(app,a) && copied.len==0,"stale tab copied a message");
    app.active_tab_g0=previous;
    mount(app,320,390);
    check(app.chat0_scroll.max_offset(tree).y>100 && app.chat0_scroll.scroll_to_bottom(tree),"transcript cannot scroll");
    mount(app,320,390);
    check(app.chat0_scroll.is_scrolled_to_end(tree) && frame_contains("尾标"),"tail unreachable after scrolling");
    check(app.chat0_scroll.scroll_to_top(tree),"scroll to top");
    mount(app,320,390);
    check(kwrok::chat_scroll_mask(app,tree)==1 && kwrok::chat_follow_output(app,tree,app.messages.len-1)==0,
        "tool row moved reader away from history");
    app.chat_scroll_owner[0]=11;
    app.chat_off_bottom_mask=1;
    check(kwrok::ACT_CHAT_SCROLL_END>=kwrok::ACT_COMPOSER_PANE_END &&
        kwrok::handle_action(app,kwrok::ACT_CHAT_SCROLL_END,110) && app.chat_scroll_to_end_mask==1 &&
        !kwrok::grok_pop_open(),"scroll command aliased an inactive pane menu");
    kwrok::prepare_chat_scroll(app,tree);
    mount(app,320,390);
    check(app.chat0_scroll.is_scrolled_to_end(tree) && kwrok::chat_scroll_mask(app,tree)==0,"jump did not settle in one frame");
    check(app.chat0_scroll.scroll_to_top(tree),"return to top");
    mount(app);
    kwrok::out_line("PASS KGPUI geometry, physical clicks, full-fidelity copies, folds, scrolling, stale controls");
}

fn exercise_changes(app:kwrok::AppState&,code:const u8[:]) {
    let old=app.motion.cur_right_w;
    let tab=app.apps_tab;
    app.apps_tab=kwrok::AppsTab.Changes;
    for open in [false,true,false] {
        app.apps_panel_open=open;
        app.motion.cur_right_w=if open { 540.0 } else { 0.0 };
        mount(app,1280,2400,true);
        check((kwrok::element_rect(tree,kwrok::review_scroll(0)).w>0)==open,"changes visibility");
        // The accessibility labels can survive even when the code canvas is blank.
        check(label_style("x.k",13,0,true) && frame_contains("code-one"),"changes erased chat code");
        check(copy_to_memory(app,click(kwrok::ChatOp.CopyCode,22)) && copied==code &&
            action(kwrok::ChatOp.PreviewLink,22)>0,"changes erased chat actions");
    }
    app.apps_tab=tab;
    app.motion.cur_right_w=old;
    kwrok::out_line("PASS chat code paint and actions while opening and closing Changes");
}

fn exercise_links(app:kwrok::AppState&) {
    for bad in ["javascript:alert(1)","data:text/plain,a","file:///tmp/file","../secret","/absolute","https://a@b/"] {
        check(kwrok::chat_link_kind(bad)==0,"unsafe destination");
    }
    let tab=app.active_tab_g0;
    press(app,kwrok::ChatOp.PreviewLink,22);
    mount(app);
    check(frame_contains(kwrok::tr(app.zh_locale,"在系统浏览器中打开","System browser")),"external preview destination");
    app.browser_links.web=true;
    mount(app);
    check(frame_contains(kwrok::tr(app.zh_locale,"在 Kwork 中打开","Open in Kwork")),"in-app preview destination");
    app.browser_links.web=false;
    mount(app);
    let open=action(kwrok::ChatOp.OpenLink,22);
    check(open>0 && app.web_tabs.len==0 && app.active_tab_g0==tab && app.editor_doc<0,"preview opened an external action");
    check(copy_to_memory(app,click(kwrok::ChatOp.CopyLink,22)) && copied=="https://example.org/a_(b)?x=1","link target copy");
    press(app,kwrok::ChatOp.Dismiss,22);
    check(!kwrok::chat_content_action(app,open,102) && app.web_tabs.len==0,"cancelled URL followed");
    mount(app);
    press(app,kwrok::ChatOp.PreviewLink,22,1);
    mount(app);
    check(app.editor_doc<0,"local link auto-opened");
    press(app,kwrok::ChatOp.OpenLink,22);
    check(app.editor_doc>=0 && app.txt(app.editor_file_path)=="local.k" && kwrok::ed_code.selection.cursor>0,
        "confirmed local file and line");
    app.active_tab_g0=tab;
    app.active_editor_id=kwrok::ED_COMPOSER;
    kwrok::release_documents(app);
    kwrok::out_line("PASS preview, link copy/cancel, blocked schemes and explicit local-file navigation");
}

fn exercise_stream(app:kwrok::AppState&) {
    app.messages.push(kwrok::ChatMsg {id:9000034,session_id:11,kar_turn:2,kind:kwrok::MsgKind.AssistantText,
        timestamp:app.put_txt("streaming"),..});
    var job=kwrok::LiveAiStream {session_id:11,msg_id:9000034,kar_turn:2,..};
    kwrok::stream_append(job.answer,"## Live\n\npartial **open and `tick\n\n```k\n");
    for i in 96 { kwrok::stream_append(job.answer,str("let n",i," = ",i,";\n")); }
    let chinese="汉";
    kwrok::stream_append(job.answer,chinese[..2]);
    app.streams.push(job);
    let bytes=app.arena_bytes.len;
    mount(app,320,5600);
    let live_copy=action(kwrok::ChatOp.CopyMessage,9000034);
    let button=tree.ids.get(kwrok::CHAT_CONTROL+live_copy);
    guard button else { abort("live copy missing"); }
    let idle=tree.nodes[button].bounds;
    check(elements.records[button].element.alpha==0 && idle.w==24 && !frame_contains("Generating") &&
        kwrok::str_contains_ci(ax.bytes,"Copy message"),"streaming controls must stay accessible while hidden");
    kwrok::live_host.state.focus=kwrok::CHAT_CONTROL+live_copy;
    mount(app,320,5600);
    let focused=tree.ids.get(kwrok::CHAT_CONTROL+live_copy);
    guard focused else { abort("focused live copy missing"); }
    check(elements.records[focused].element.alpha==1 && tree.nodes[focused].bounds==idle &&
        frame_contains("Generating"),"keyboard focus did not reveal the live toolbar in place");
    kwrok::live_host.state.focus=0;
    kwrok::live_host.state.hover=kwrok::CHAT_REPLY_NODE+live_copy;
    mount(app,320,5600);
    let nodes=elements.records.len;
    check(frame_contains("**open") && frame_contains("`tick") && !frame_contains("汉") &&
        action(kwrok::ChatOp.AskRollback,21)==0 && frame_contains("Generating"),"incomplete Markdown or scalar");
    kwrok::stream_append(app.streams[0].answer,chinese[2..]);
    mount(app,320,5600);
    check(kwrok::chat_layouts[0].shaped==1 && frame_contains("汉") && elements.records.len==nodes,
        "append reshaped the prefix or scaled node count with code size");
    kwrok::stream_append(app.streams[0].answer,"字\n```\n\nfinal-");
    mount(app,320,5600);
    check(kwrok::chat_layouts[0].shaped<=2 && frame_contains("汉字") && frame_contains("final-"),"closed streamed fence");
    kwrok::stream_append(app.streams[0].answer,"text");
    mount(app,320,5600);
    check(kwrok::chat_layouts[0].shaped==1 && app.arena_bytes.len==bytes && frame_contains("final-text"),"stream copied into arena");
    mount(app,320,5600);
    check(kwrok::chat_layouts[0].shaped==0,"stable frame reshaped");
    let msg=click(kwrok::ChatOp.CopyMessage,9000034);
    check(copy_to_memory(app,msg) && copied==app.streams[0].answer.data[..app.streams[0].answer.len],"live answer copy");
    check(copy_to_memory(app,click(kwrok::ChatOp.CopyCode,9000034)) && kwrok::str_contains_ci(copied,"n95") &&
        !kwrok::str_contains_ci(copied,"```") && !kwrok::str_contains_ci(copied,"final-text"),"live code copy");
    kwrok::live_host.state.hover=0;
    let last=app.messages.len-1;
    app.messages[last].body=app.put_txt(app.streams[0].answer.data[..app.streams[0].answer.len]);
    app.messages[last].timestamp=app.put_txt("stopped");
    kwrok::stream_bytes.free_slice(app.streams[0].answer.data);
    let _=app.streams.pop();
    check(!copy_to_memory(app,msg),"dangling stream binding");
    mount(app,320,5600);
    check(frame_contains("Stopped") && frame_contains("final-text"),"finished stream content");
    let _=app.messages.pop();
    kwrok::out_line("PASS UTF-8 chunk boundary, partial Markdown, 96-line streamed fence, cache reuse and stopped answer");
}

fn exercise_long_line(app:kwrok::AppState&) {
    var source:u8[>..]=[];
    for i in 660 { source.append("abcdefg中文é"); }
    source.append("tail-token");
    app.messages.push(kwrok::ChatMsg {id:102,session_id:11,kind:kwrok::MsgKind.AssistantText,body:app.put_txt(source),..});
    mount(app,320,480);
    let line=kwrok::chat_layouts[0].lines[kwrok::chat_layouts[0].count-1];
    var all:u8[>..]=[];
    for p in line.pieces {
        check(p.end==source.len || source[p.end]!=0xcc,"combining mark split");
        all.append(line.source[p.first..p.end]);
    }
    check(all==source && line.rows>100,"large unbroken line lost text");
    source.append("新增文本");
    app.messages[app.messages.len-1].body=app.put_txt(source);
    mount(app,320,480);
    check(kwrok::chat_layouts[0].shaped_bytes>0 && kwrok::chat_layouts[0].shaped_bytes<512,
        "append reshaped an entire long paragraph");
    all.clear();
    let grown=kwrok::chat_layouts[0].lines[kwrok::chat_layouts[0].count-1];
    for p in grown.pieces { all.append(grown.source[p.first..p.end]); }
    check(all==source,"incremental wrapping duplicated or dropped a grapheme");
    check(app.chat0_scroll.scroll_to_bottom(tree),"large message scroll");
    mount(app,320,480);
    check(frame_contains("tail-token") && copy_to_memory(app,click(kwrok::ChatOp.CopyMessage,102)) && copied==source,
        "long answer tail or copy");
    let _=app.messages.pop();
    let _=app.chat0_scroll.scroll_to_top(tree);
    kwrok::out_line("PASS oversized unbroken Unicode line, grapheme boundaries and exact copy");
}

fn exercise_rollback(app:kwrok::AppState&,chat_dir:const u8[:]) {
    mount(app);
    let notice=app.toast_text;
    press(app,kwrok::ChatOp.AskRollback,21);
    mount(app);
    let confirm=action(kwrok::ChatOp.ConfirmRollback,21);
    check(confirm>0 && kwrok::kar_last_turn(chat_dir)==1 && app.toast_text==notice,"premature rollback or unexpected notification");
    press(app,kwrok::ChatOp.Dismiss,21);
    check(!kwrok::chat_content_action(app,confirm,101) && kwrok::kar_last_turn(chat_dir)==1,"cancelled rollback accepted");
    press(app,kwrok::ChatOp.AskRollback,21);
    mount(app);
    check(!kwrok::chat_content_action(app,confirm,101),"old confirmation reused");
    let active=click(kwrok::ChatOp.ConfirmRollback,21);
    app.sessions[0].kar_turns=2;
    check(!kwrok::chat_content_action(app,active,101) && kwrok::kar_last_turn(chat_dir)==1,"newer turn was lost");
    app.sessions[0].kar_turns=1;
    mount(app);
    press(app,kwrok::ChatOp.AskRollback,21);
    mount(app);
    press(app,kwrok::ChatOp.ConfirmRollback,21);
    check(kwrok::kar_last_turn(chat_dir)==0 && app.sessions[0].kar_turns==0 && app.messages[0].session_id==12 &&
        app.messages[app.messages.len-1].kind==kwrok::MsgKind.SystemNote,"confirmed isolated Kar rollback");
    kwrok::out_line("PASS isolated Kar rollback, cancellation, stale confirmation and other-session preservation");
}

fn exercise_mode_replay(root:const u8[:]) {
    let preview="# **Review**\n\n1. Inspect **context** in `notes.txt`";
    check(kwrok::plan_excerpt(preview,false)=="Review" &&
        kwrok::plan_excerpt(preview,true)=="Inspect context in notes.txt","plan preview leaked Markdown");
    let store=str(root,"/mode-replay");
    var id:u8[>..]=[];
    check(kwrok::kar_create_chat(store,"test","",root,"local",id),"mode history");
    let dir=str(store,"/",id);
    defer {
        for file in ["0","1","2"] { let _=delete_file(str(dir,"/",file)); }
        let _=delete_dir(dir);
        let _=delete_file(str(store,"/latest"));
        let _=delete_dir(store);
    }
    check(kwrok::kar_reserve_turn(store,id,"start","test","",root,"local","")==1,"reserve stopped turn");
    var source=kwrok::AppState {..};
    source.messages.push(kwrok::ChatMsg {id:10,session_id:12,kar_turn:1,kind:kwrok::MsgKind.AssistantText,..});
    source.messages.push(kwrok::ChatMsg {id:11,session_id:12,kar_turn:1,kind:kwrok::MsgKind.UserPrompt,
        body:source.put_txt("补充要求"),tool_offset:0,..});
    var job=kwrok::LiveAiStream {backend:7,session_id:12,msg_id:10,kar_turn:1,..};
    job.codex.active=true;
    var activity=kwrok::KarActivity {..};
    kwrok::capture_turn_activity(source,job,"",-1,activity);
    check(activity.rows.len==1 && kwrok::kar_acknowledge_activity(store,id,1,activity),"save steer before assistant text");
    let text="/diff explain";
    var plan=kwrok::KarActivity {plan_prompt:true,..};
    check(kwrok::kar_reserve_turn(store,id,text,"test","",root,"local","")==2 &&
        kwrok::kar_complete_turn_activity(store,id,2,"test","",root,"local","",text,"Which file?","","",plan),
        "save plan clarification");
    var app=kwrok::AppState {reduced_motion:true,active_worktree_id:1,..};
    app.kar_store_dir=app.put_txt(store);
    app.worktrees.push(kwrok::WorktreeInfo {id:1,path:app.put_txt(root),..});
    let sid=kwrok::load_kar_chats_for_worktree(app,1,root);
    check(sid>0 && app.messages.len==4 && app.messages[1].kind==kwrok::MsgKind.UserPrompt &&
        app.txt(app.messages[1].body)=="补充要求" && app.messages[1].tool_offset==0 &&
        app.messages[2].plan_prompt && !app.messages[3].plan_result,"lost steer or plan marker on restore");
    let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"Replay",kwrok::ProviderKind.OpenAI,sid,-1);
    kwrok::editor_set(kwrok::ED_COMPOSER,"");
    mount(app,720,1100,false,sid);
    let retry=click(kwrok::ChatOp.RetryTurn,app.messages[3].id);
    check(copy_to_memory(app,retry) && kwrok::chat_retry_pending_send && kwrok::active_plan(app.sessions[0]) &&
        kwrok::ed_composer.text=="/plan /diff explain","retry lost read-only policy or activated a slash command");
    kwrok::chat_retry_pending_send=false;
    kwrok::editor_set(kwrok::ED_COMPOSER,"");
    write_stdout("PASS acknowledged steer without text and read-only retry of a restored Plan clarification\n");
}

fn exercise_attachment_replay(root:const u8[:]) {
    let store=str(root,"/retry-history");
    var id:u8[>..]=[];
    check(kwrok::kar_create_chat(store,"test","",root,"local",id),"retry history");
    let dir=str(store,"/",id);
    defer {
        for file in ["0","1","2","3","4"] { let _=delete_file(str(dir,"/",file)); }
        let _=delete_dir(dir);
        let _=delete_file(str(store,"/latest"));
        let _=delete_dir(store);
    }
    let raw=str("网页设计批注（位置相对各自视口快照左上角，单位 px）：\n\n",
        "#1 · https://example.invalid/page · design-3-1.png\nx=0, y=0, 32×32 / 360×480 px · 180×240 pt · 100%\ndiv: 居中");
    for j in 0..4 {
        let text=if j==0 { "older plain prompt" } else if j==1 { "Please review the attached files." } else { raw[..] };
        let count=if j==3 { 1 } else if j==1 { 2 } else { -1 };
        check(kwrok::kar_reserve_turn(store,id,text,"test","",root,"local","","",count)==j+1,"reserve replay");
        if j==1 { check(kwrok::kar_acknowledge_uncertain(store,id,2),"acknowledged attachment"); }
        else { check(kwrok::kar_complete_turn(store,id,j+1,"test","",root,"local","",text,"answer",""),"complete replay"); }
    }
    var app=kwrok::AppState {reduced_motion:true,active_worktree_id:1,..};
    app.kar_store_dir=app.put_txt(store);
    app.worktrees.push(kwrok::WorktreeInfo {id:1,path:app.put_txt(root),..});
    let sid=kwrok::load_kar_chats_for_worktree(app,1,root);
    check(sid>0 && app.sessions.len==1 && app.messages.len==7 && app.attachments.len==0 &&
        app.messages[0].attachment_total== -1 && app.messages[2].attachment_total==2 &&
        app.messages[3].attachment_total== -1 && app.messages[5].attachment_total==1,
        "attachment count lost or invented during Kar reload");
    var fork_id:u8[>..]=[];
    check(kwrok::kar_clone_chat_history(store,id,4,root,"test","","local",fork_id),"fork replay history");
    let fork_dir=str(store,"/",fork_id);
    defer {
        for file in ["0","1","2","3","4"] { let _=delete_file(str(fork_dir,"/",file)); }
        let _=delete_dir(fork_dir);
    }
    var prior:u8[>..]=[]; var current:u8[>..]=[];
    check(read_file(str(fork_dir,"/1"),prior) && !kwrok::str_contains_ci(prior,"attachment_count") &&
        read_file(str(fork_dir,"/4"),current) && kwrok::str_contains_ci(current,"\"attachment_count\":1"),
        "forked history changed an unknown count or dropped a known count");
    let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"Replay",kwrok::ProviderKind.OpenAI,sid,-1);
    kwrok::editor_set(kwrok::ED_COMPOSER,"");
    app.zh_locale=false;
    mount(app,720,1100,false,sid);
    check(frame_contains("1 file unavailable") && frame_contains("2 files unavailable") &&
        frame_contains("居中") && !frame_contains("design-3-1.png") && !frame_contains("example.invalid"),
        "history exposed technical metadata or lost the attachment notice");
    press(app,kwrok::ChatOp.RetryTurn,app.messages[6].id);
    check(app.streams.len==0 && app.messages.len==7 && kwrok::ed_composer.text=="div: 居中" &&
        kwrok::str_contains_ci(app.txt(app.toast_text),"Reattach"),"replayed a missing attachment");
    kwrok::editor_set(kwrok::ED_COMPOSER,"");
    while app.messages.len>5 { let _=app.messages.pop(); }
    mount(app,720,1100,false,sid);
    press(app,kwrok::ChatOp.RetryTurn,app.messages[4].id);
    check(app.streams.len==0 && app.messages.len==5 && kwrok::ed_composer.text=="div: 居中",
        "legacy annotation silently lost its screenshot");
    kwrok::editor_set(kwrok::ED_COMPOSER,"");
    while app.messages.len>2 { let _=app.messages.pop(); }
    mount(app,720,1100,false,sid);
    let retry=click(kwrok::ChatOp.RetryTurn,app.messages[1].id);
    // Stop at the action boundary: no provider, shell or clipboard calls.
    check(copy_to_memory(app,retry) && kwrok::chat_retry_pending_send &&
        kwrok::ed_composer.text=="older plain prompt","legacy plain text unexpectedly blocked");
    kwrok::chat_retry_pending_send=false;
    kwrok::editor_set(kwrok::ED_COMPOSER,"");
    app.messages[0].attachment_total=1;
    app.file_serial=9;
    app.attachments.push(kwrok::Attachment {token:9,sid:sid,worktree:1,message:app.messages[0].id,
        label:app.put_txt("note.txt"),ready:true,data:kwrok::attachment_bytes.alloc_copy("immutable"),..});
    check(copy_to_memory(app,retry) && kwrok::chat_retry_pending_send && app.attachments.len==2 &&
        app.attachments[1].token!=9 && app.attachments[1].message<0 && app.attachments[1].ready &&
        app.attachments[1].data=="immutable" && app.attachments[1].source.len==0,"text snapshot lost on retry");
    kwrok::chat_retry_pending_send=false;
    kwrok::attachment_forget(app,0);
    check(app.attachments[0].data=="immutable","retry shared disposable bytes");
    kwrok::release_attachments(app);
    kwrok::editor_set(kwrok::ED_COMPOSER,"");
    kwrok::out_line("PASS Kar attachment counts, unavailable crops, legacy retry and exact text snapshots");
}

fn exercise_history(root:const u8[:],cid:const u8[:]) {
    check(kwrok::kar_reserve_turn(root,cid,"later","test","",root,"local","")==1 &&
        kwrok::kar_complete_turn(root,cid,1,"test","",root,"local","","later","first answer","") &&
        kwrok::kar_reserve_turn(root,cid,"last","test","",root,"local","")==2 &&
        kwrok::kar_complete_turn(root,cid,2,"test","",root,"local","","last","second answer",""),"two-turn Kar history");
    var app=kwrok::AppState {reduced_motion:true,active_worktree_id:1,composer_session:11,..};
    app.kar_store_dir=app.put_txt(root);
    app.projects.push(kwrok::ProjectInfo {id:2,path:app.put_txt(root),is_git:false,..});
    app.worktrees.push(kwrok::WorktreeInfo {id:1,project_id:2,path:app.put_txt(root),..});
    app.sessions.push(kwrok::SessionInfo {id:11,worktree_id:1,kar_chat_id:app.put_txt(cid),kar_turns:2,..});
    let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"History",kwrok::ProviderKind.OpenAI,11,-1);
    for i in 0..4 {
        let body=if i==0 { "later" } else if i==1 { "first answer" } else if i==2 { "last" } else { "second answer" };
        app.messages.push(kwrok::ChatMsg {id:30+i,session_id:11,kar_turn:1+i/2,
            kind:if i%2==0 { kwrok::MsgKind.UserPrompt } else { kwrok::MsgKind.AssistantText },body:app.put_txt(body),..});
    }
    kwrok::editor_set(kwrok::ED_COMPOSER,"unsent");
    mount(app,720,960);
    press(app,kwrok::ChatOp.RetryTurn,33);
    check(kwrok::str_eq(kwrok::ed_composer.text,"unsent") && app.streams.len==0 && app.messages.len==4,"retry sent a draft");
    press(app,kwrok::ChatOp.ForkTurn,31);
    check(app.sessions.len==2 && app.sessions[1].kar_turns==1 && app.messages.len==6 &&
        kwrok::active_session_id(app)==app.sessions[1].id,"forked the wrong reply");
    let forked=str(root,"/",app.txt(app.sessions[1].kar_chat_id));
    check(kwrok::kar_last_turn(forked)==1 && kwrok::kar_last_turn(str(root,"/",cid))==2 &&
        kwrok::str_eq(app.txt(app.messages[5].body),"first answer"),"fork changed original or retained future turns");
    kwrok::out_line("PASS retry preserves unsent input and fork copies only the selected Kar history");
}

fn main() {
    let name=str("target/chat-content-",getpid(),"-",time_ns());
    var root:u8[>..]=[];
    check(make_dir(name) && realpath(name,root) && setenv("HOME",root) && setenv("KAR_CHAT_DIR",root),"isolated HOME");
    let local=str(root,"/local.k");
    check(write_file(local,"// first\n// second\n"),"local link fixture");
    var cid:u8[>..]=[];
    let prompt="plain **user**\n2\n3\n4\n5\n6\n7\n8\n9\nprompt-end";
    let code="fn hello() {\r\n\tlet text = \"code-one\";  \r\n}\r\n";
    let answer=str("# Overview\n\nMix **bold** *em* ~~old~~ `x.k` and [site](https://example.org/a_(b)?x=1).\n",
        "Source [file](local.k:2) and harmless [bad](javascript:alert(1)).\n\n## Notes\n",
        "- alpha\n  - [x] nested\n2. ordered\n> 引用 **text**\n\n````k\r\n",code,"\r\n````\n",
        "~~~k\nlet last = 2;\n~~~\n\n### Data\n| key | value | end | note |\n|:---|:---:|---:|---|\n",
        "| `a|b` | a\\|b | 23 | last-row |\n\n---\n尾标");
    check(kwrok::kar_create_chat(root,"test","",root,"local",cid) &&
        kwrok::kar_reserve_turn(root,cid,prompt,"test","",root,"local","")==1 &&
        kwrok::kar_complete_turn(root,cid,1,"test","",root,"local","",prompt,answer,""),"isolated Kar turn");
    let chat_dir=str(root,"/",cid);
    defer {
        let _=delete_file(str(chat_dir,"/1"));
        let _=delete_file(str(chat_dir,"/0"));
        let _=delete_dir(chat_dir);
        let _=delete_file(local);
        let _=delete_dir(root);
    }
    kwrok::init_editors();
    kwrok::load_system_fonts(kwrok::live_book);
    kwrok::live_font_scale=2;
    exercise_canvas();
    exercise_mode_replay(root);
    exercise_attachment_replay(root);
    exercise_git_pill();
    exercise_chat_dock();
    exercise_command_creation(root);
    exercise_tool_card(root);
    var app=kwrok::AppState {..};
    app.reduced_motion=true;
    app.active_worktree_id=1;
    app.kar_store_dir=app.put_txt(root);
    app.worktrees.push(kwrok::WorktreeInfo {id:1,path:app.put_txt(root),..});
    app.sessions.push(kwrok::SessionInfo {id:11,worktree_id:1,kar_chat_id:app.put_txt(cid),kar_turns:1,..});
    app.sessions.push(kwrok::SessionInfo {id:12,worktree_id:1,..});
    let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"Conversation",kwrok::ProviderKind.OpenAI,11,-1);
    exercise_web_note(app);
    exercise_prompt_hover(app);
    exercise_pending(app);
    exercise_reasoning_clock(app);
    app.zh_locale=true;
    let subject=kwrok::kar_read_subject("{\"path\":\"drafts/文稿.md\"}");
    check(subject=="文稿.md" && kwrok::kar_read_subject("{\"path\":\"doc?key=private\"}").len==0,"read title exposed arguments");
    app.messages.push(kwrok::ChatMsg {id:87,session_id:11,kar_turn:1,kind:kwrok::MsgKind.ToolRow,
        title:app.put_txt("read_file"),body:app.put_txt("body-marker"),meta:app.put_txt("ok"),tool_subject:app.put_txt(subject),..});
    mount(app,800,640);
    check(frame_contains("已读取") && frame_contains("文稿.md") && !frame_contains("body-marker") &&
        !kwrok::str_contains_ci(ax.bytes,"body-marker"),"collapsed read exposed file contents");
    press(app,kwrok::ChatOp.ToggleDetail,87);
    mount(app,800,640);
    check(frame_contains("body-marker"),"read detail missing");
    press(app,kwrok::ChatOp.ToggleDetail,87);
    mount(app,800,640);
    check(!frame_contains("body-marker"),"read detail did not collapse");
    app.messages.clear();
    exercise_markdown_symbols(app);
    exercise_activity(app);
    app.messages.push(kwrok::ChatMsg {id:21,session_id:11,kar_turn:1,kind:kwrok::MsgKind.UserPrompt,body:app.put_txt(prompt),expanded:true,..});
    app.messages.push(kwrok::ChatMsg {id:22,session_id:11,kar_turn:1,kind:kwrok::MsgKind.AssistantText,body:app.put_txt(answer),..});
    app.messages.push(kwrok::ChatMsg {id:25,session_id:12,kar_turn:1,body:app.put_txt("other-session"),..});
    app.messages.push(kwrok::ChatMsg {id:23,session_id:11,kar_turn:1,kind:kwrok::MsgKind.ReasoningFold,body:app.put_txt("**reasoning-end**"),..});
    app.messages.push(kwrok::ChatMsg {id:24,session_id:11,kar_turn:1,kind:kwrok::MsgKind.ToolRow,title:app.put_txt("Read"),
        body:app.put_txt(str("path/",prompt,"/tool-end")),..});
    exercise_messages(app,prompt,answer,code);
    exercise_changes(app,code);
    exercise_links(app);
    exercise_stream(app);
    exercise_long_line(app);
    exercise_rollback(app,chat_dir);
    exercise_history(root,cid);
    check(app.streams.len==0 && app.web_tabs.len==0,"unexpected external operation");
}
