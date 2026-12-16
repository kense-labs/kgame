namespace kgame;
import kgpui;
import std;

// Adapted from KUI registry/components/{run_inspector,agent_orchestration}.k
// (Copyright 2026 Kense, MIT, see NOTICE). Bind the compact cells, status
// pills and call timeline to live Kar data.
// Keep measured turn times separate from the session's cumulative token counters.
fn studio_duration(ms:i64) -> u8[>..] {
    if ms<0 { return str(""); }
    if ms<1000 { return str(ms," ms"); }
    let seconds=ms/1000;
    if seconds<60 {
        let tenth=ms/100%10;
        if tenth>0 { return str(seconds,".",tenth," s"); }
        return str(seconds," s");
    }
    if seconds<3600 { return str(seconds/60,":",digits2(seconds%60)); }
    str(seconds/3600,":",digits2(seconds/60%60),":",digits2(seconds%60))
}

fn studio_trace_label(app:AppState&,event:CrewEvent) -> u8[>..] {
    let zh=app.zh_locale;
    if event.kind==MsgKind.ToolApproval {
        if event.approval_state==1 { return str(tr(zh,"已批准","Approved")); }
        if event.approval_state==2 { return str(tr(zh,"已拒绝","Declined")); }
        return str(tr(zh,"请求审批","Approval requested"));
    }
    if event.kind==MsgKind.ToolRow {
        let name=if event.failed { tr(zh,"工具失败","Tool failed") } else { tr(zh,"调用工具","Tool call") };
        // This is the public identifier filtered by crew_tool. No transcript or command text.
        if event.label.len>0 { return str(name," · ",app.txt(event.label)); }
        return str(name);
    }
    if event.failed { return str(tr(zh,"回合失败","Turn failed")); }
    if event.kind==MsgKind.UserPrompt { return str(tr(zh,"发送请求","Request sent")); }
    str(tr(zh,"模型回复","Model response"))
}

// Only a recorded request supplies a start time. A restored answer may have
// a duration without a matching timestamp. In that case use a common origin.
fn studio_span_start(events:CrewEvent[>..<]&,i:i64) -> i64 {
    if events[i].turn<=0 { return -1; }
    for j in i {
        let e=events[i-1-j];
        if e.kind==MsgKind.UserPrompt && e.turn==events[i].turn && e.sent_at_s>0 && e.sent_at_s<253402300800 {
            return e.sent_at_s*1000;
        }
    }
    -1
}

fn studio_trace_row(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,event:CrewEvent,
                    width:f32,first:bool,last:bool,offset:i64,window:i64) {
    let approval=event.kind==MsgKind.ToolApproval;
    let tool=event.kind==MsgKind.ToolRow;
    let request=event.kind==MsgKind.UserPrompt;
    let ink=if event.failed { th.danger }
        else if approval { if event.approval_state==1 { th.ready } else { th.needs_you } }
        else if tool { th.codex_accent } else if request { th.ink_secondary } else { th.ai_accent };
    let name=app.txt(event.label);
    let icon=if event.failed { ICON_STATUS_ERROR } else if approval { ICON_SHIELD }
        else if request { ICON_PAPER_PLANE } else if !tool { ICON_SPARKLES }
        else if name=="search" || name=="grep_search" { ICON_SEARCH }
        else if name=="command" { ICON_TERMINAL } else if name=="read_file" { ICON_FILE }
        else if name=="write_file" || name=="edit_file" { ICON_EDIT } else { ICON_FLOW_BOLT };
    let label=studio_trace_label(app,event);
    let _=ui.container(parent,kgpui::div(uid()).flex_row().w_full().min_w(0).h(26)
        .gap(7).flex_shrink_0().items_center().overflow_hidden()) { u,row =>
        let _=u.container(row,kgpui::div(uid()).flex_col().w(18).h(26).items_center().flex_shrink_0()) { v,rail =>
            let _=v.child(rail,kgpui::div(uid()).w(1).h(4).bg(th.border).opacity(if first { 0 } else { 1 }));
            let _=v.container(rail,kgpui::div(uid()).w(18).h(18).items_center().justify_center()
                .rounded(6).bg(lerp_rgba(th.bg_surface,ink,0.11))) { w,marker =>
                let _=el_icon(w,marker,icon,12,ink);
            };
            let _=v.child(rail,kgpui::div(uid()).w(1).h(4).bg(th.border).opacity(if last { 0 } else { 1 }));
        };
        if event.turn>0 && width>=330 {
            let _=u.child(row,kgpui::div(uid()).w(34).text_size(11).text_color(th.ink_muted).truncate(),str("#",event.turn));
        }
        let _=el_label_grow(u,row,label,12,if approval || event.failed { ink } else { th.ink_secondary },450);
        if width>=420 && event.sent_at_s>0 && event.sent_at_s<253402300800 {
            let stamp=flow_clock(event.sent_at_s).stamp;
            if stamp>0 { let _=el_nowrap(u,row,flow_time(stamp),11,th.ink_muted); }
        }
        if event.worked_ms>=0 {
            if window>0 {
                let track_w=min(240.0,width*0.22);
                let left=min(track_w-2.0,track_w*offset/window);
                let _=u.container(row,kgpui::div(uid()).flex_row().w(track_w).h(8).rounded(3).bg(th.bg_active).flex_shrink_0()) { v,bar =>
                    if event.worked_ms>0 {
                        let fill=min(track_w-left,max(2.0,track_w*event.worked_ms/window));
                        if left>0 { let _=v.child(bar,kgpui::div(uid()).w(left).h(8)); }
                        let _=v.child(bar,kgpui::div(uid()).w(fill).h(8).rounded(3).border_1()
                            .border_color(lerp_rgba(th.bg_surface,ink,0.62)).bg(lerp_rgba(th.bg_surface,ink,0.32)));
                    }
                };
            }
            let _=u.child(row,kgpui::div(uid()).w(56).text_size(11).text_color(th.ink_secondary)
                .font_weight(500).text_right().truncate(),studio_duration(event.worked_ms));
        }
    };
}

fn studio_tokens(n:i64) -> u8[>..] {
    if n<1000 { return str(n); }
    let scale=if n>=1000000 { 100000 } else { 100 };
    let t=n/scale+(if n%scale>=scale/2 { 1 } else { 0 });
    str(t/10,".",t%10,if scale==100 { "K" } else { "M" })
}

fn studio_metric(ui:kgpui::Elements&,parent:i64,th:Theme,title:const u8[:],value:const u8[:]) {
    let _=ui.container(parent,kgpui::div(uid()).flex_col().min_w(0).flex_1().gap(1)) { u,cell =>
        let _=u.child(cell,kgpui::div(uid()).w_full().h(15).text_size(11).text_left().text_color(th.ink_muted).truncate(),title);
        let _=u.child(cell,kgpui::div(uid()).w_full().h(18).text_size(13).font_weight(540).text_left().text_color(th.ink_primary).truncate(),value);
    };
}

fn studio_inspector(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,item:CrewItem,width:f32,panel:i64) {
    let zh=app.zh_locale;
    let narrow=width<480;
    let role=if item.role.len>0 { app.txt(item.role) } else if item.checkout { tr(zh,"工作树","Worktree") }
        else if item.agent { tr(zh,"智能体任务","Agent task") } else { tr(zh,"会话","Conversation") };
    let model=if item.model.len>0 { model_label(app,provider_to_backend(item.provider),app.txt(item.model)) }
        else { str(provider_name(item.provider)) };
    let status=crew_status(item,zh);
    let tone=if item.state==CrewState.NeedsYou { th.needs_you } else { crew_card_tone(item,th) };
    let usage=item.tokens_in>0 || item.tokens_out>0;
    let counts=item.turns>0 || item.tools>0;
    var events:CrewEvent[>..<]=[];
    if item.sid>0 { crew_history(app,item,events,if narrow { 4 } else { 6 }); }
    var longest= -1;
    var start= -1;
    var finish=0;
    var aligned=true;
    for i in events.len {
        let duration=events[i].worked_ms;
        if duration<0 { continue; }
        longest=max(longest,duration);
        let at=studio_span_start(events,i);
        if at<0 || duration>9223372036854775807-at { aligned=false; continue; }
        if start<0 || at<start { start=at; }
        finish=max(finish,at+duration);
    }
    let window=if aligned && start>=0 { finish-start } else { longest };
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).flex_shrink_0().overflow_hidden()
        .gap(6).px(if narrow { 10 } else { 14 }).py(10).rounded(RADIUS_MD).border_1().border_color(th.border)
        .bg(th.bg_surface).accessible(kgpui::Role.Group),"Run inspector") { u,box =>
        let _=u.aria_description(box,str(role," · ",model," · ",status));
        let _=u.container(box,kgpui::div(uid()).w_full().min_w(0).h(28).flex_row().items_center().gap(7)) { v,row =>
            let _=el_icon(v,row,if item.agent { ICON_AGENT_TASK } else if item.checkout { ICON_BRANCH } else { ICON_MSG_SQUARE },
                16,th.ink_secondary);
            let _=el_label_grow(v,row,role,14,th.ink_primary,560);
            if item.sid>0 {
                let review=item.state==CrewState.Approval;
                let action=if review && studio_approval(app,item)<0 { tr(zh,"前往会话审批","Review in chat") }
                    else { tr(zh,"打开会话","Open chat") };
                let act=studio_jump(panel);
                let _=el_pill_btn(v,row,action,if narrow { 0 } else { ICON_EXTERNAL_LINK },th,act,review && studio_approval(app,item)<0,false,26,action,act);
            }
            let _=el_icon_btn(v,row,ICON_CLOSE,th,STUDIO_CLOSE+panel,false,24,13,tr(zh,"关闭检视器","Close inspector"),STUDIO_CLOSE+panel);
        };
        let _=u.container(box,kgpui::div(uid()).w_full().min_w(0).h(20).flex_row().gap(6).items_center()) { v,row =>
            let _=el_icon(v,row,provider_icon(item.provider),14,provider_color(item.provider,th));
            let _=el_label_grow(v,row,model,12,th.ink_secondary,470);
            let _=v.container(row,kgpui::div(uid()).flex_row().items_center().gap(4).h(19).px(6).rounded(5)
                .bg(lerp_rgba(th.bg_surface,tone,0.11)).flex_shrink_0()) { w,pill =>
                if item.lane==1 && !app.reduced_motion { let _=el_spinner(w,pill,11,tone); }
                else if item.lane==2 { let _=el_icon(w,pill,ICON_CHECK,12,tone); }
                else if item.state==CrewState.Failed { let _=el_icon(w,pill,ICON_STATUS_ERROR,12,tone); }
                else { let _=w.child(pill,kgpui::div(uid()).w(6).h(6).rounded_full().bg(tone)); }
                let _=el_nowrap(w,pill,status,11,tone,510);
            };
        };
        studio_controls(u,box,app,th,item,panel,width);
        if app.studio_detail[panel]==crew_item_key(item) && (counts || item.elapsed_ms>=0 || usage) {
            let _=u.container(box,kgpui::div(uid()).w_full().min_w(0).flex_col().gap(3)
                .px(8).py(5).rounded(7).bg(th.bg_canvas).flex_shrink_0()) { v,strip =>
                let split=narrow && usage && counts;
                for i in (if split { 2 } else { 1 }) {
                    let _=v.container(strip,kgpui::div(uid()).flex_row().w_full().min_w(0).h(34).gap(7)) { w,row =>
                        if i==0 {
                            if item.turns>0 { studio_metric(w,row,th,tr(zh,"回合","Turns"),str(item.turns)); }
                            if counts { studio_metric(w,row,th,tr(zh,"工具调用","Tool calls"),str(item.tools)); }
                            if item.elapsed_ms>=0 { studio_metric(w,row,th,tr(zh,"用时","Elapsed"),studio_duration(item.elapsed_ms)); }
                        }
                        if usage && (!split || i==1) {
                            studio_metric(w,row,th,tr(zh,"输入令牌","Tokens in"),studio_tokens(item.tokens_in));
                            studio_metric(w,row,th,tr(zh,"输出令牌","Tokens out"),studio_tokens(item.tokens_out));
                        }
                    };
                }
            };
        }
        if events.len>0 {
            let _=u.container(box,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).h(18)) { v,row =>
                let _=el_label_grow(v,row,tr(zh,"最近活动","Recent activity"),12,th.ink_primary,520);
                if longest>=0 { let _=el_nowrap(v,row,tr(zh,"回合用时","Turn time"),11,th.ink_muted); }
            };
            let _=u.container(box,kgpui::div(uid()).flex_col().w_full().min_w(0).flex_shrink_0()) { v,trace =>
                for i in events.len {
                    let offset=if aligned && events[i].worked_ms>=0 { studio_span_start(events,i)-start } else { 0 };
                    studio_trace_row(v,trace,app,th,events[i],width,i==0,i==events.len-1,offset,window);
                }
            };
        } else if item.sid<=0 && !item.checkout {
            let _=el_text(u,box,tr(zh,"此任务的会话不可用。","The conversation for this task is unavailable."),12,th.ink_muted);
        }
    };
}
