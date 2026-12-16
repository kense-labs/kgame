namespace kgame;
import kgpui;
import std;
import math;

let COMPOSER_STOP:i64=73000800; // + pane
let COMPOSER_FOOTER_GAP:f32=8;
let COMPOSER_FOOTER_ROW:f32=28;
let COMPOSER_FOOTER_BOTTOM:f32=8;

// The entry card always starts at 608 pt. Only the reading column and
// follow-up controls expand when full-width chat is enabled.
fn chat_column_limit(app:AppState&) -> f32 {
    if app.full_width_chat { 1184.0 } else { 764.0 }
}

fn composer_inset(width:f32) -> f32 {
    // Distribute the four extra points across the compact-width range.
    round(clamp(12.0+(width-440.0)*0.1,12.0,16.0)*2.0)/2.0
}
// Measure the draft before sending moves the attachment tiles into the feed.
fn welcome_extra_height(app:AppState&,sid:i64,group:i64,pane_w:f32,limit:f32=608) -> f32 {
    let voice:f32=if group!=app.focused_group || talk.owner!=sid { 0.0 }
        else { (if talk.call { if talk.transcript { 142.0+clamp(app.viewport_h*0.16,108.0,160.0) }
            else if talk.joined { 82.0 } else { 138.0 } } else { 0.0 })+
            (if talk.error<0 { 48.0 } else { 0.0 }) };
    let width=min(limit,pane_w-composer_inset(pane_w)*2);
    voice+attachment_height(app,sid,width,group)
}
fn welcome_fits(h:f32,editor_h:f32,extra:f32) -> bool {
    h>=480 && h-HEADER_H-editor_h-extra>=306
}
fn goal_token_color(th:Theme) -> kgpui::Rgba {
    if th.dark { c_rgb(0x71aeff) } else { c_rgb(0x1268c4) }
}
fn composer_field(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,group:i64,si:i64,h:f32,ph:const u8[:]) {
    let focused=app.focused_group==group;
    if si>=0 && app.sessions[si].draft_mode==DraftMode.Goal && !app.sessions[si].canvas_pending {
        // The editor owns only the task. A leading token has the same first
        // baseline as the text and Backspace on the empty draft removes it.
        let _=ui.container(parent,kgpui::div(uid()).flex_row().w_full().min_w(0).h(h).overflow_hidden()) { u,line =>
            let _=u.child(line,kgpui::div(uid()).pl(3).pt(1).w(35).h(26).flex_shrink_0()
                .on_click(if focused { ACT_FOCUS_ED_BASE+ED_COMPOSER } else { ACT_FOCUS_GROUP_BASE+group })
                .text_size(15).line_height(24).text_color(goal_token_color(th)).whitespace_nowrap(),"Goal");
            let _=u.container(line,kgpui::div(uid()).flex_1().min_w(0).overflow_hidden()) { v,area =>
                composer_input(v,area,app,th,group,si,h,"");
            };
        };
        return;
    }
    if si>=0 && app.sessions[si].canvas_pending {
        let _=ui.container(parent,kgpui::div(uid()).flex_row().w_full().min_w(0).h(h).gap(2).overflow_hidden()) { u,line =>
            let action=if focused { CANVAS_REMOVE } else { ACT_FOCUS_GROUP_BASE+group };
            let _=u.child(line,kgpui::div(uid()).h(24).px(3).rounded(5).flex_shrink_0()
                .hover(th.bg_hover).pressed(th.bg_active).on_click(action)
                .text_size(15).line_height(22).text_color(if th.dark { c_rgb(0x71aeff) } else { c_rgb(0x1268c4) }),"Canvas");
            let _=u.container(line,kgpui::div(uid()).flex_1().min_w(0).overflow_hidden()) { v,area =>
                composer_input(v,area,app,th,group,si,h,"");
            };
        };
        return;
    }
    composer_input(ui,parent,app,th,group,si,h,ph);
}
fn composer_input(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,group:i64,si:i64,h:f32,ph:const u8[:]) {
    let focused=app.focused_group==group;
    if focused {
        if talk_input_locked() { voice_preview(ui,parent,app,th,si,h,ph); }
        else { let _=el_editor_box(ui,parent,ED_COMPOSER,app,th,ph,h,15,rgba(0,0,0,0),false); }
        return;
    }
    let text=if si>=0 { app.txt(app.sessions[si].draft) } else { "" };
    let el=kgpui::div(uid()).flex_row().w_full().min_w(0).h(h).px(3).py(1).overflow_hidden();
    let _=ui.container(parent,el_maybe_click(el,ACT_FOCUS_GROUP_BASE+group)) { u,row =>
        let _=el_label_grow(u,row,if text.len>0 { text } else { ph },15,if text.len>0 { th.ink_primary } else { th.ink_muted });
    };
}

fn composer_plus(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,group:i64,action:i64) {
    let open=app.focused_group==group && composer_menu.open;
    let _=ui.container(parent,kgpui::div(COMPOSER_PLUS+group).flex_row().items_center().justify_center()
        .w(28).h(28).rounded_full().flex_shrink_0()
        .bg(if open { th.pill_hover } else { th.pill_bg })
        .hover(th.pill_hover).pressed(th.pill_pressed).aria_expanded(open)
        .on_click(action),"Composer actions") { u,btn =>
        let _=el_icon(u,btn,ICON_PLUS,14,if open { th.ink_primary } else { th.ink_muted });
    };
}

fn build_composer(ui:kgpui::Elements&,root:i64,app:AppState&,th:Theme,group:i64,sid:i64,pane_w:f32,
                  entry:bool,welcome:bool,phase:f32,input_h:f32,settling:f32) {
    let zh=app.zh_locale;
    let si=find_session_idx(app,sid);
    let focused=app.focused_group==group;
    let recording=focused && talk.owner==sid && talk_listening();
    let call=focused && talk.owner==sid && talk.call;
    let call_ready=recording && call && talk.phase==SPEECH_LISTENING && heard.len==0;
    let running=session_running(app,sid);
    let compact=pane_w<460;
    let inset=composer_inset(pane_w);
    let limit=chat_column_limit(app);
    let w=if entry { 608.0 } else { limit-(limit-608.0)*phase };
    let available=min(w,pane_w-inset*2);
    let multi=si>=0 && app.sessions[si].multitask;
    let plan=si>=0 && active_plan(app.sessions[si]);
    let ask=si>=0 && app.sessions[si].draft_mode==DraftMode.Ask;
    let debug=si>=0 && app.sessions[si].draft_mode==DraftMode.Debug;
    let goal_draft=si>=0 && app.sessions[si].draft_mode==DraftMode.Goal;
    let tag=focused && (multi || plan || ask || debug);
    let narrow_tag=available<394;
    let purple=composer_mode_color(th,1);
    let mode_color=composer_mode_color(th,if ask { 8 } else if debug { 7 } else { 0 });
    let mix=task_mix(app,sid,multi,app.motion.now_ms);
    let attached=attachment_count(app,sid)>0;
    let busy_call=running && !call && !attached && !multi && !goal_draft && si>=0 &&
        !app.sessions[si].canvas_pending && (if focused { ed_composer.text.len==0 } else { app.sessions[si].draft.len==0 });
    let pending=attached && !attachment_can_send(app,sid);
    // A recording replaces the whole footer, including an inline editor.
    let card=entry || recording || attached || available<500 || (si>=0 && app.sessions[si].composer_card);
    let inline=!card && phase<=0.001;
    let reveal=if card { 1.0 } else { clamp(phase*1.45,0.0,1.0) };
    let focus=if focused { app.motion.cur_composer_focus } else { 0.0 };
    let edge=if th.dark { lerp_rgba(c_rgb(0x393939),c_rgb(0x3a3a3a),focus) } else { lerp_rgba(th.border,th.border_strong,0.62*focus) };
    let ph=if recording && talk.phase==SPEECH_PENDING && speech_session.awaiting!=0 { tr(zh,"等待授权…","Waiting for permission…") }
        else if call_ready && running { tr(zh,"可以继续说，或说“停止当前任务”","Keep talking, or say “stop the current task”") }
        else if recording && !call_ready { tr(zh,"正在听…","Listening…") } else if multi { tr(zh,"协调任务","Coordinate tasks") }
        else if running && codex_steer_ready(app,sid) { tr(zh,"引导，但不打断","Steer without interrupting") }
        else if running { tr(zh,"发送后续消息","Send a follow-up") }
        else if ask { tr(zh,"提问","Ask a question") }
        else if debug { tr(zh,"调试问题","Debug an issue") }
        else if plan { tr(zh,"规划更改","Plan changes") } else if !entry { tr(zh,"发送后续消息","Send a follow-up") }
        else if compact { tr(zh,"描述游戏创意或任务","Describe a game idea or task") }
        // Quarter-em spaces keep the inline shortcuts aligned within the CJK hint.
        else { tr(zh,"设计玩法，输入 / 使用技能，输入 @ 添加上下文","Design gameplay, / for skills, @ for context") };
    let _=ui.container(root,kgpui::div(uid()).flex_col().items_center().w_full().min_w(0).px(inset).pt(6)
        .pb(if welcome { 0 } else if !entry { COMPOSER_FOOTER_GAP+settling } else { 16.0+settling }).flex_shrink_0()) { u,wrap =>
        if call || (focused && talk_exit.owner==sid && talk_exit.owner>=0) { talk_panel(u,wrap,app,th,w,welcome); }
        if focused && talk.owner==sid && talk.error<0 { voice_notice(u,wrap,app,th,w); }
        var box=kgpui::div(COMPOSER_BOX+group).relative().flex_col().w_full().max_w(w).min_w(0).rounded(22).overflow_hidden()
            .bg(th.bg_composer).border_1().border_color(if focused && file_drag_sid()==sid && sid>=0 { c_rgb(0x71aeff) } else { edge })
            .px(8).pt(7.0-reveal).pb(7).gap(if attached { 0.0 } else { 8.0*reveal });
        if !entry { box=box.shadow(kgpui::elevation(2,8,0,0.12)); }
        else if !th.dark { box=box.shadow(kgpui::elevation(1,4,0,0.05)); }
        let _=u.container(wrap,box) { v,inner =>
            if attached { build_attachment_grid(v,inner,app,th,group,sid,available); }
            if !inline {
                if reveal>=1 { composer_field(v,inner,app,th,group,si,input_h,ph); }
                else {
                    let _=v.container(inner,kgpui::div(uid()).w_full().min_w(0).h(input_h*reveal).overflow_hidden().opacity(reveal)) { z,clip =>
                        composer_field(z,clip,app,th,group,si,input_h,ph);
                    };
                }
            }
            if attached { let _=v.child(inner,kgpui::div(uid()).h(8).flex_shrink_0()); }
            if recording && !call_ready { voice_recording(v,inner,app,th); return; }
            // The action circles sit 8pt inside the outer edge. Keep the
            // text inset and the attachment grid independent of this row.
            let _=v.container(inner,kgpui::div(uid()).flex_row().items_center().justify_between().self_stretch()
                .mx(-1).min_w(0).gap(4).overflow_hidden()) { r,foot =>
                let _=r.container(foot,kgpui::div(uid()).flex_row().items_center().gap(4).flex_shrink_0()) { u6,left =>
                    composer_plus(u6,left,app,th,group,if call_ready { DICTATE_MORE }
                        else if focused { ACT_COMPOSER_MENU } else { ACT_COMPOSER_PANE+group });
                    if tag {
                        let color=if multi { purple } else { mode_color };
                        // A draft label restores focus. Only its trailing × removes the mode.
                        let dismiss=if multi { ACT_TASK_EXIT } else if plan { ACT_PLAN_MODE }
                            else if ask { ACT_ASK_MODE } else { ACT_DEBUG_MODE };
                        let bg=if !th.dark { lerp_rgba(th.bg_composer,color,0.14) }
                            else if multi { c_rgb(0x2d2639) } else if ask { c_rgb(0x222f27) }
                            else if debug { c_rgb(0x362223) } else { c_rgb(0x352b21) };
                        let _=u6.container(left,kgpui::div(9621).flex_row().items_center().gap(if narrow_tag { 4 } else { 5 })
                            .pl(if narrow_tag { 6 } else { 10 }).pr(5.5).h(28).rounded_full().bg(bg)
                            .on_click(ACT_FOCUS_ED_BASE+ED_COMPOSER),
                            if multi { "Multitask draft" } else if ask { "Ask (read only)" } else if debug { "Debug" }
                            else { "Plan draft" }) { a,pill =>
                            let _=el_icon(a,pill,if multi { ICON_MULTI_DRAFT } else if ask { ICON_ASK_DRAFT }
                                else if debug { ICON_BUG } else { ICON_PLAN_DRAFT },16,color);
                            if !narrow_tag {
                                let title=if multi { tr(zh,"多任务","Multitask") } else if ask { tr(zh,"询问","Ask") }
                                    else if debug { tr(zh,"调试","Debug") } else { tr(zh,"计划","Plan") };
                                // The 14pt Chinese labels have full-width advances. Exclude
                                // the text measurer's extra 2.5pt from the gap before ×.
                                var text=kgpui::div(uid()).text_size(14).text_color(color).font_weight(500)
                                    .line_height(20).whitespace_nowrap().flex_shrink_0();
                                if zh { text=text.w(if multi { 42 } else { 28 }); }
                                let _=a.child(pill,text,title);
                            }
                            let _=a.container(pill,kgpui::div(9622).w(16).h(16).flex_shrink_0().items_center().justify_center().rounded_full()
                                .hover(lerp_rgba(bg,color,0.12)).pressed(th.pill_pressed).on_click(dismiss),
                                if dismiss==ACT_PLAN_MODE { "Remove plan mode" } else if ask { "Remove ask mode" } else if debug { "Remove debug mode" } else { "Remove multitask mode" }) { b,close =>
                                let _=el_icon(b,close,ICON_CLOSE,13,lerp_rgba(bg,color,if th.dark { 0.52 } else { 0.85 }));
                            };
                        };
                    }
                };
                if inline {
                    let _=r.container(foot,kgpui::div(uid()).flex_1().min_w(0).overflow_hidden().h(26)) { a,mid =>
                        composer_field(a,mid,app,th,group,si,26,ph);
                    };
                }
                let _=r.container(foot,kgpui::div(uid()).flex_row().items_center().gap(8).flex_shrink_0()) { a,right =>
                    let extra:f32=if !tag { 0 } else if narrow_tag { 50 } else { 122 };
                    let chip_max=min(280.0,max(42.0,available-138.0-extra-(if inline { 104.0 } else { 0.0 })-
                        (if busy_call { 36.0 } else { 0.0 })));
                    let label=model_choice_label(app,sid);
                    let backend=chat_backend(app,sid);
                    let badge=model_badge(app,sid,backend,menu_model(app,sid,backend));
                    let show_badge=badge.len>0 && chip_max>100+8*badge.len && model_configured(app,backend) &&
                        usable_model_id(app,backend,menu_model(app,sid,backend));
                    let model_open = focused && app.model_menu_open;
                    let _=a.container(right,kgpui::div(MODEL_BUTTON+group).flex_row().items_center().gap(4).h(28).px(8).max_w(chip_max)
                        .rounded_full().flex_shrink_0().overflow_hidden()
                        .bg(if model_open { th.bg_active } else { rgba(0,0,0,0) })
                        .hover(th.pill_hover).pressed(th.pill_pressed).aria_expanded(model_open)
                        .on_click(ACT_PANE_MODELS+group),"Select Model") { b,mb =>
                        let _=b.child(mb,kgpui::div(uid()).min_w(0).max_w(chip_max-32.0).text_color(if model_open { th.ink_primary } else { th.ink_secondary })
                            .text_size(14).line_height(20).font_weight(418).whitespace_nowrap().truncate(),label);
                        if show_badge { let _=el_nowrap(b,mb,badge,14,th.ink_muted,418); }
                        let _=el_icon(b,mb,ICON_CHEVRON_DOWN,12,th.ink_muted);
                    };
                    if !call {
                        let _=a.container(right,kgpui::div(COMPOSER_MIC+group).w(28).h(28).rounded_full().items_center().justify_center()
                            .hover(th.bg_hover).pressed(th.bg_active).on_click(if focused { DICTATE } else { ACT_MIC_PANE+group }),"Dictate") { b,mic =>
                            let _=el_icon(b,mic,ICON_MIC,14,th.ink_secondary);
                        };
                    }
                    if busy_call {
                        let _=a.container(right,kgpui::div(COMPOSER_VOICE+group).w(28).h(28).rounded_full().items_center().justify_center()
                            .hover(th.bg_hover).pressed(th.bg_active).on_click(if focused { VOICE_OPEN } else { ACT_VOICE_PANE+group }),
                            "Voice Chat") { b,btn =>
                            let _=el_icon(b,btn,ICON_WAVE,16,th.ink_secondary);
                        };
                    }
                    let typed=if recording { false } else if attached { !pending } else if focused { trim_slice(ed_composer.text).len>0 } else { si>=0 && app.sessions[si].draft.len>0 };
                    if running && typed && focused && can_steer(app,sid) {
                        let _=el_circle_btn(a,right,ICON_SEND,28,th.accent_bg,th.accent_hover,th.bg_composer,
                            ACT_SEND_CHAT,tr(zh,"引导","Steer"));
                    } else if running {
                        // The primary action already supplies the circle. Keep the same
                        // target as Send, with a slightly inset face during generation.
                        let _=a.container(right,kgpui::div(COMPOSER_STOP+group).w(28).h(28).rounded_full().flex_shrink_0()
                            .items_center().justify_center().centered_scale(0.96)
                            .bg(th.accent_bg).hover(th.accent_hover).pressed(th.accent_pressed).focus_visible(c_rgb(0x71aeff))
                            .on_click(ACT_STOP_SESSION_BASE+sid),"Stop Streaming") { b,btn =>
                            let _=b.child(btn,kgpui::div(uid()).w(10).h(10).rounded(1.25).bg(if th.dark { c_rgb(0x313131) } else { th.pill_bg }));
                        };
                    } else if !typed && !attached && !multi && !call && !goal_draft {
                        let _=a.container(right,kgpui::div(COMPOSER_VOICE+group).w(28).h(28).rounded_full().items_center().justify_center()
                            .bg(th.accent_bg).hover(th.accent_hover).pressed(th.accent_pressed)
                            .on_click(if focused { VOICE_OPEN } else { ACT_VOICE_PANE+group }),"Voice Chat") { b,btn =>
                            let _=el_icon(b,btn,ICON_WAVE,16,th.bg_composer);
                        };
                    } else {
                        let color=if !typed && !goal_draft { th.pill_bg } else if ask && th.dark { c_rgb(0x0e9a58) }
                            else if plan && th.dark { c_rgb(0xc77a0f) } else if plan || ask || debug { mode_color } else { lerp_rgba(th.accent_bg,purple,mix) };
                        let action=if !typed { 0 } else if focused { if multi { ACT_TASK_REVIEW } else { ACT_SEND_CHAT } }
                            else if multi { ACT_TASK_REVIEW_PANE+group } else { ACT_SEND_PANE+group };
                        let _=el_circle_btn(a,right,ICON_SEND,28,color,lerp_rgba(color,th.bg_composer,0.10),if typed || goal_draft { th.bg_composer } else { th.ink_faint },
                            action,if multi { "Review tasks" } else { "Send Message" });
                    }
                };
            };
        };
    };
}
