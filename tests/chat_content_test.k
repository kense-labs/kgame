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
fn mount(app:kwrok::AppState&,width:f32=320,height:f32=2400,workspace:bool=false) {
    app.viewport_w=width; app.viewport_h=height;
    app.plan.frames[0]=kgpui::Rect {0,0,width,height};
    let th=kwrok::active_theme(app.dark_mode);
    kwrok::reset_frame_uids();
    kwrok::paint_clear();
    check(elements.render_elements(tree,state,app.plan.frames[0]) { u =>
        if workspace { kwrok::build_root_ui(u,app); }
        else {
            let root=u.child(-1,kgpui::div(1).size_full().flex_col());
            kwrok::build_chat_pane(u,root,app,th,0,11,width,kwrok::chat_changes(app));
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
fn exercise_prompt_hover(app:kwrok::AppState&) {
    app.zh_locale=true;
    app.messages.push(kwrok::ChatMsg {id:31,session_id:11,kar_turn:1,kind:kwrok::MsgKind.UserPrompt,
        sent_at_s:time_ns()/1000000000,body:app.put_txt("short prompt"),..});
    app.messages.push(kwrok::ChatMsg {id:32,session_id:11,kar_turn:1,kind:kwrok::MsgKind.AssistantText,
        body:app.put_txt("short answer"),..});
    mount(app,800,640);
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
    check(frame_contains("2h") && !frame_contains("88s"),"latest answer must use completion time");
    app.messages.push(kwrok::ChatMsg {id:33,session_id:11,kar_turn:2,kind:kwrok::MsgKind.AssistantText,
        body:app.put_txt("next answer"),timestamp:app.put_txt("stopped"),..});
    mount(app,800,640);
    check(!frame_contains("2h") && frame_contains("已停止"),"older age persisted or status disappeared");
    kwrok::live_host.state.hover=kwrok::CHAT_REPLY_NODE+action(kwrok::ChatOp.CopyMessage,32);
    mount(app,800,640);
    check(frame_contains("2h") && frame_contains("已停止"),"hover did not reveal earlier completion time");
    kwrok::live_host.state.hover=0;
    app.messages.clear();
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
            let duration=if ms<1000 { "片刻" } else { "2 秒" };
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

fn exercise_messages(app:kwrok::AppState&,prompt:const u8[:],answer:const u8[:],code:const u8[:]) {
    for width in [320,428,764,768,1100] {
        app.dark_mode=width<764;
        app.zh_locale=app.dark_mode;
        check_layout(app,width);
    }
    mount(app);
    check(!frame_contains("prompt-end") && !frame_contains("reasoning-end") && !frame_contains("tool-end"),"initial collapse");
    check(copy_to_memory(app,click(kwrok::ChatOp.CopyMessage,21)) && copied==prompt,"collapsed prompt copy");
    check(copy_to_memory(app,click(kwrok::ChatOp.CopyMessage,22)) && copied==answer,"message copy changed Markdown");
    let code_copy=click(kwrok::ChatOp.CopyCode,22);
    check(copy_to_memory(app,code_copy) && copied==code && !app.toast_is_warning,"code copy lost CRLF, tabs or whitespace");
    mount(app);
    check(kwrok::str_contains_ci(ax.bytes,"Copied"),"missing copy feedback");
    check(copy_to_memory(app,click(kwrok::ChatOp.CopyCode,22,1)) && copied=="let last = 2;","second fence offset");
    check(copy_to_memory(app,code_copy,false) && copied.len==0 && app.toast_is_warning,"copy failure feedback");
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
    press(app,kwrok::ChatOp.AskRollback,21);
    mount(app);
    let confirm=action(kwrok::ChatOp.ConfirmRollback,21);
    check(confirm>0 && kwrok::kar_last_turn(chat_dir)==1 && !app.toast_is_warning,"premature rollback");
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
    var app=kwrok::AppState {..};
    app.reduced_motion=true;
    app.active_worktree_id=1;
    app.kar_store_dir=app.put_txt(root);
    app.worktrees.push(kwrok::WorktreeInfo {id:1,path:app.put_txt(root),..});
    app.sessions.push(kwrok::SessionInfo {id:11,worktree_id:1,kar_chat_id:app.put_txt(cid),kar_turns:1,..});
    app.sessions.push(kwrok::SessionInfo {id:12,worktree_id:1,..});
    let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"Conversation",kwrok::ProviderKind.OpenAI,11,-1);
    exercise_prompt_hover(app);
    exercise_reasoning_clock(app);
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
