namespace kgame;
import kgpui;
import math;
import std;

fn talk_clock(now:i64,from:i64) -> u8[>..] {
    let secs=if from<0 { 0 } else { max(0,(now-from)/1000) };
    str(secs/60,":",digits2(secs%60))
}

// Render the pending insertion against the same selection a final result would
// replace. Keep provisional speech out of the editor, IME and undo history.
fn voice_preview(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,si:i64,h:f32,ph:const u8[:]) {
    var preview:u8[>..]=[];
    let spoken=trim_slice(heard);
    if spoken.len>0 && talk_listening() && si>=0 && app.sessions[si].id==talk.owner && talk_matches_draft(app) {
        let a=min(talk.selection.anchor,talk.selection.cursor);
        let b=max(talk.selection.anchor,talk.selection.cursor);
        if a>=0 && b<ed_composer.boundaries.len {
            preview.append(ed_composer.text[..ed_composer.boundaries[a]]);
            preview.append(spoken);
            preview.append(ed_composer.text[ed_composer.boundaries[b]..]);
        }
    }
    let text=if preview.len>0 { preview[..] } else { ed_composer.text[..] };
    let _=ui.container(parent,kgpui::div(uid()).flex_col().items_start().w_full().min_w(0).h(h).px(3).py(1).overflow_hidden()) { u,area =>
        let label=kgpui::div(VOICE_PREVIEW).w_full().min_w(0).flex_shrink_0().text_left()
            .text_size(15).line_height(24).accessible(kgpui::Role.Paragraph);
        if text.len==0 {
            let _=u.child(area,label.h(24).truncate().font_weight(500).text_color(th.ink_muted),ph);
        } else {
            let _=u.child(area,label.min_h(24).whitespace_normal().text_color(th.ink_primary),text);
        }
    };
}

fn voice_meter(ui:kgpui::Elements&,parent:i64) {
    let _=ui.child(parent,kgpui::div(VOICE_WAVEFORM).flex_1().min_w(0).h(20),"","Microphone level");
}
fn voice_wave_ink(th:Theme,call:bool) -> kgpui::Rgba {
    lerp_rgba(th.bg_composer,th.ink_primary,if call { 0.444 } else { 0.8 })
}
fn paint_voice_meter(scene:kgpui::Scene&,node:kgpui::Node,th:Theme,now:i64,reduced:bool) {
    let box=node.bounds;
    let mask=kgpui::intersection(node.mask,box);
    if mask.w<=0 || mask.h<=0 { return; }
    let drift:f32=if reduced || !talk_listening() { 0 } else { clamp((now-talk.wave_at) as f32/42.0,0.0,1.0)*5.0 };
    let n=min(160,(box.w/5) as! i64+1);
    // Preblend the meter against its own surface so a stationary bar
    // does not brighten at the joins between antialiased edges.
    let ink=voice_wave_ink(th,talk.call);
    for i in 0..n {
        let x=box.w-i*5-drift;
        let level=if talk_listening() { talk.wave[(talk.head+159-i)%160] } else { 0 };
        let h=2.0+14.0*sqrt(level);
        let edge=clamp(min(x,box.w-x)/min(32.0,max(1.0,box.w/3)),0.0,1.0);
        if edge<=0 || x<mask.x-box.x-1 || x>mask.x+mask.w-box.x+1 { continue; }
        let color=lerp_rgba(th.bg_composer,ink,edge);
        scene.draw(mask,kgpui::Rect {box.x+x-1,box.y+(20-h)/2,2,h},color.ink,kgpui::Paint.Fill {1});
    }
}
fn voice_round(ui:kgpui::Elements&,parent:i64,th:Theme,id:i64,action:i64,icon:i64,label:const u8[:],
               danger:bool=false,selected:bool=false,size:f32=32) {
    let bg=if danger { if th.dark { c_rgb(0x362223) } else { c_rgb(0xffe9e8) } }
        else if selected { if th.dark { c_rgb(0x324157) } else { c_rgb(0xdceaff) } }
        else if th.dark { c_rgb(0x313131) } else { th.pill_bg };
    let ink=if danger { if th.dark { c_rgb(0xff5353) } else { th.danger } }
        else if selected { if th.dark { c_rgb(0x71aeff) } else { c_rgb(0x2364ae) } }
        else if th.dark { c_rgb(0xb2b2b2) } else { th.ink_secondary };
    let e=kgpui::div(id).flex_row().items_center().justify_center().w(size).h(size).rounded_full().flex_shrink_0()
        .bg(bg).hover(lerp_rgba(bg,ink,0.09)).pressed(lerp_rgba(bg,ink,0.16)).focus_visible(th.focus_ring);
    let _=ui.container(parent,el_maybe_click(e,action),label) { u,b =>
        if action==VOICE_TRANSCRIPT {
            let _=u.container(b,kgpui::div(uid()).flex_col().items_start().w(14).gap(2.25)) { v,lines =>
                for w in [14,9,14,9] { let _=v.child(lines,kgpui::div(uid()).w(w).h(1.25).rounded_full().bg(ink)); }
            };
        } else { let _=el_icon(u,b,icon,16,ink); }
    };
}
fn voice_recording(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let now=app.motion.now_ms;
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().self_stretch().mx(-1).min_w(0).gap(8).h(28)) { u,row =>
        if talk.phase==SPEECH_PENDING {
            let label=if speech_session.awaiting!=0 { tr(app.zh_locale,"请在系统对话框中确认","Check the system dialog") }
                else { tr(app.zh_locale,"正在准备语音识别","Preparing speech recognition") };
            let _=el_label_grow(u,row,label,13,th.ink_muted);
            if now-talk.pending>=300 { let _=el_spinner(u,row,16,th.ink_muted); }
            else { let _=el_icon(u,row,ICON_MIC,16,th.ink_muted); }
            voice_round(u,row,th,9830,DICTATE_DISCARD,ICON_CLOSE,"Cancel dictation",false,false,28);
            return;
        }
        let _=u.container(row,kgpui::div(uid()).flex_row().items_center().flex_1().min_w(0)) { v,left =>
            if talk.phase==SPEECH_LISTENING { composer_plus(v,left,app,th,app.focused_group,DICTATE_MORE); }
            if !talk.call { voice_meter(v,left); }
        };
        if !talk.call {
            let _=u.child(row,kgpui::div(uid()).flex_shrink_0().mr(-3).text_size(13).font_weight(418)
                .text_color(if th.dark { c_rgb(0xbdbdbd) } else { th.ink_secondary }).text_left().whitespace_nowrap(),talk_clock(now,talk.recording));
        }
        let _=el_icon_btn(u,row,ICON_CLOSE,th,DICTATE_DISCARD,false,28,19,"Cancel dictation",9830);
        if talk.phase==SPEECH_FINISHING {
            let _=u.container(row,kgpui::div(uid()).items_center().justify_center().w(28).h(28),"Transcribing") { v,b =>
                let _=el_spinner(v,b,16,th.ink_muted);
            };
        } else {
            let _=u.container(row,kgpui::div(9831).items_center().justify_center().w(28).h(28).rounded(7).flex_shrink_0()
                .hover(th.bg_hover).pressed(th.bg_active).focus_visible(th.focus_ring)
                .on_click(DICTATE_KEEP),"Keep dictation") { v,button =>
                let _=v.child(button,kgpui::div(VOICE_STOP_GLYPH).w(11.5).h(11.5).rounded(2).bg(if th.dark { c_rgb(0xadadad) } else { th.ink_muted }));
            };
            let _=u.container(row,kgpui::div(9832).flex_row().items_center().justify_center()
                .w(28).h(28).rounded_full().flex_shrink_0().bg(th.ink_primary)
                .hover(th.accent_hover).pressed(th.accent_pressed).focus_visible(th.focus_ring)
                .on_click(DICTATE_SEND),"Send dictation") { v,button =>
                let _=el_icon(v,button,ICON_SEND,15,th.accent_fg);
            };
        }
    };
}
fn voice_notice(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,max_width:f32) {
    let zh=app.zh_locale;
    let _=ui.container(parent,kgpui::div(VOICE_ERROR).flex_row().items_center().w_full().max_w(max_width).min_w(0)
        .px(10).py(6).gap(8).rounded(12).bg(th.bg_composer).border_1().border_color(th.amber_border).mb(6)) { u,row =>
        let _=u.container(row,kgpui::div(uid()).flex_col().flex_1().min_w(0)) { v,wrap =>
            let _=el_text(v,wrap,talk_error_text(zh,talk.error),13,th.amber,400,false);
        };
        if talk.error==SPEECH_DENIED || talk.error==SPEECH_MIC_DENIED {
            let _=el_pill_btn(u,row,tr(zh,"打开设置","Open Settings"),0,th,VOICE_PRIVACY,false,false,24,"Open privacy settings");
        }
        if talk.joined && (talk.error==SPEECH_FAILED || talk.error==SPEECH_AUDIO_ERROR || talk.error==SPEECH_TIMEOUT ||
            talk.error==SPEECH_SERVICE_ERROR || talk.error==SPEECH_DICTATION_DISABLED) {
            let _=el_pill_btn(u,row,tr(zh,"重试","Retry"),0,th,VOICE_RESUME,false,false,24,"Retry voice chat");
        }
        let _=el_icon_btn(u,row,ICON_CLOSE,th,VOICE_DISMISS,false,24,13,"Dismiss voice error");
    };
}
fn voice_transcript(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let zh=app.zh_locale;
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().gap(8).w_full()) { u,header =>
        let _=el_label_grow(u,header,tr(zh,"文字记录","Transcript"),14,th.ink_primary,500);
        let _=el_icon_btn(u,header,ICON_CLOSE,th,VOICE_TRANSCRIPT,false,24,14,"Close Voice Transcript");
    };
    let h=clamp(app.viewport_h*0.16,108.0,160.0);
    let _=ui.container(parent,kgpui::div(VOICE_TRANSCRIPT_LIST).track_scroll(kgpui::scroll_handle(VOICE_TRANSCRIPT_LIST))
        .flex_col().h(h).min_h(0).w_full().gap(6).overflow_hidden().rounded(8).px(8).py(6).bg(th.bg_canvas),"Voice transcript list") { u,list =>
        var count=0;
        for m in app.messages {
            if m.session_id!=talk.owner || talk.first_message<0 || m.id<talk.first_message ||
                (m.kind!=MsgKind.UserPrompt && m.kind!=MsgKind.AssistantText) { continue; }
            let user=m.kind==MsgKind.UserPrompt;
            let _=u.container(list,kgpui::div(uid()).flex_col().w_full().min_w(0).flex_shrink_0().gap(2)) { v,item =>
                let _=el_text(v,item,if user { tr(zh,"你","You") } else { tr(zh,"助手","Assistant") },12,th.ink_muted);
                let _=el_text(v,item,app.txt(m.body),14,th.ink_primary,400,false);
            };
            count++;
        }
        for i in talk_queue.len {
            let pending=i==0 && talk.steer.len>0;
            let _=u.container(list,kgpui::div(uid()).flex_col().w_full().min_w(0).flex_shrink_0().gap(2)) { v,item =>
                let label=if pending { tr(zh,"等待确认","Awaiting confirmation") } else { tr(zh,"待发送","Queued") };
                let _=el_text(v,item,label,12,th.ink_muted);
                let _=el_text(v,item,app.txt(talk_queue[i]),14,th.ink_primary,400,false);
            };
            count++;
        }
        if count==0 {
            let _=el_text(u,list,tr(zh,"通话开始后，发送的内容和回复会显示在这里。","Sent messages and replies will appear here."),13,th.ink_muted,400,false);
        }
    };
}
fn voice_status(app:AppState&) -> u8[>..] {
    let zh=app.zh_locale;
    if talk.reading { return str(tr(zh,"正在朗读","Speaking")); }
    if talk_needs_approval(app) { return str(tr(zh,"等待手动确认","Approval needed")); }
    if talk.phase==SPEECH_PENDING { return str(tr(zh,"正在连接","Connecting")); }
    if talk.muted { return str(tr(zh,"已静音","Muted")); }
    if talk.phase==SPEECH_FINISHING { return str(tr(zh,"正在转写","Transcribing")); }
    if talk.steer.len>0 { return str(tr(zh,"等待确认 · ","Awaiting confirmation · "),talk_queue.len); }
    if talk_queue.len>0 { return str(tr(zh,"执行中 · 待发送 ","Working · Queued "),talk_queue.len); }
    if talk.waiting>=0 && talk_listening() { return str(tr(zh,"执行中 · 正在听","Working · Listening")); }
    if talk.waiting>=0 { return str(tr(zh,"执行中","Working")); }
    if talk_listening() { return str(tr(zh,"正在听","Listening")); }
    str("")
}
fn talk_panel(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,max_width:f32,welcome:bool) {
    let zh=app.zh_locale;
    let now=app.motion.now_ms;
    let outgoing=!talk.call;
    let p=if outgoing { talk_exit_progress(now) } else if app.reduced_motion { 1.0 }
        else { cubic_progress((now-talk.opened_at)/150.0,0.165,0.84,0.44,1) };
    // Reveal from the edge shared with the composer. Keep glyphs and
    // buttons at their natural size while the occupied height changes.
    let measured=if outgoing { talk_exit.height } else if talk.panel_h>0 { talk.panel_h } else { 112.0 };
    var wrap=kgpui::div(9851).flex_col().w_full().min_w(0).max_w(max_width).flex_shrink_0()
        .overflow_hidden().mb(p*12.0).opacity(p);
    if p<1 { wrap=wrap.h(max(1.0,measured*p)); }
    wrap.paint_only=outgoing;
    let _=ui.container(parent,wrap) { shell,slot =>
        if outgoing {
            let _=shell.container(slot,kgpui::div(9852).flex_col().w_full().h(measured).flex_shrink_0()
                .px(12).py(10).gap(6).rounded(18).border_1().border_color(th.border).bg(th.bg_composer)) { a,card =>
                let _=a.container(card,kgpui::div(uid()).flex_row().items_center().w_full().h(24).gap(8)) { b,row =>
                    let _=el_icon(b,row,ICON_WAVE,16,th.ink_primary);
                    let _=el_label_grow(b,row,tr(zh,"语音聊天","Voice chat"),14,th.ink_primary,500);
                    if !talk_exit.joined { let _=el_nowrap(b,row,model_label(app,chat_backend(app,talk_exit.owner),app.txt(talk_exit.model)),13,th.ink_muted); }
                };
            };
            return;
        }
        talk_panel_body(shell,slot,app,th);
    };
}
fn talk_panel_body(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let zh=app.zh_locale;
    let now=app.motion.now_ms;
    let _=ui.container(parent,kgpui::div(VOICE_PANEL).flex_col().min_w(0).w_full().flex_shrink_0().gap(4)
        .px(9).pt(7).pb(5).rounded(12).border_1().border_color(if th.dark { c_rgb(0x393939) } else { th.border })
        .bg(th.bg_composer),"Voice Chat Panel") { u,card =>
        let _=u.container(card,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).pl(2).gap(8).h(20)) { v,title =>
            let name=tr(zh,"语音聊天","Voice chat");
            var label=kgpui::div(uid()).text_size(14).line_height(20).font_weight(500).text_color(if th.dark { c_rgb(0xbdbdbd) } else { th.ink_secondary })
                .whitespace_nowrap().flex_shrink_0();
            if zh { label=label.w(56); }
            let _=v.child(title,label,name);
            if talk.joined {
                let _=el_nowrap(v,title,talk_clock(now,talk.started),14,th.ink_muted,418);
                let status=voice_status(app);
                if status.len>0 { let _=el_label_grow(v,title,status,13,th.ink_muted); }
            } else if talk.voice_model.len>0 {
                let _=el_label_grow(v,title,model_label(app,talk.voice_backend,app.txt(talk.voice_model)),13,th.ink_muted);
            }
        };
        if !talk.joined {
            let _=el_text(u,card,tr(zh,"本机识别，停顿后自动发送给当前模型。执行时可继续说，指令会实时追加或排队。说“停止当前任务”可中断执行。","On-device recognition. Pauses send text to this model. Keep talking to steer or queue instructions. Say “stop the current task” to interrupt."),13,th.ink_muted,400,false);
        }
        if talk.transcript { voice_transcript(u,card,app,th); }
        let _=u.container(card,kgpui::div(uid()).flex_row().w_full().min_w(0).items_center().gap(8).h(32)) { v,row =>
            if !talk.joined {
                let _=el_pill_btn(v,row,tr(zh,"开始通话","Start call"),0,th,VOICE_START,true,false,28,"Start Voice Chat",VOICE_PANEL_CTA);
                let _=v.child(row,kgpui::div(uid()).flex_1().min_w(0));
            } else {
                voice_meter(v,row);
                if talk.waiting>=0 { voice_round(v,row,th,9838,VOICE_CANCEL_REPLY,ICON_STOP,"Stop voice response"); }
                else if !talk_listening() && talk.last_reply>=0 {
                    voice_round(v,row,th,9837,VOICE_REPLAY,if talk.reading { ICON_STOP } else { ICON_PLAY },if talk.reading { "Stop speaking" } else { "Replay response" });
                }
                voice_round(v,row,th,9836,if talk.phase==SPEECH_FINISHING && talk.muted { 0 } else { VOICE_MUTE },
                    if talk.muted { ICON_MIC_OFF } else { ICON_MIC },if talk.muted { "Unmute" } else { "Mute" },false,talk.muted);
            }
            voice_round(v,row,th,VOICE_SETTINGS_BUTTON,VOICE_SETTINGS,ICON_SETTINGS,"Voice Settings",false,talk.settings);
            voice_round(v,row,th,9833,VOICE_TRANSCRIPT,ICON_MSG_SQUARE,"Voice Transcript",false,talk.transcript);
            voice_round(v,row,th,9834,VOICE_END,ICON_HANGUP,"End Voice Chat",true);
        };
    };
}
fn voice_options_menu(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    if !talk.call || (!talk.settings && talk.options.value<=0.001) { return; }
    let a=talk.option_anchor;
    let zh=app.zh_locale;
    if a.w<=0 { return; }
    if talk.settings {
        let _=ui.child(parent,kgpui::div(9841).absolute().top(0).left(0).size_full().on_click(VOICE_SETTINGS_CLOSE,false),"","Close voice settings");
    }
    let root=talk.submenu==0;
    let voices=talk.submenu==VOICE_MENU_VOICE;
    let rates=talk.submenu==VOICE_MENU_RATE;
    let n=if voices || app.chat.voice>=0 { voice_names(voice_uses_zh(app)) } else { 0 };
    let count=talk_menu_size(app);
    let pages=voices && n>VOICE_PAGE_SIZE;
    let h=if root { 108.0 } else { 44.0+count*32.0+(if pages { 32.0 } else { 0.0 }) };
    // Keep the right edge aligned with the settings button and a 4pt gap.
    let anchor=kgpui::Rect {a.x,a.y+3,a.w,a.h-6};
    let popup=chat_popup(VOICE_OPTIONS,anchor,h,app,th,talk.options.value,if voices { 240 } else { 200 },talk.settings)
        .p(5).border_color(if th.dark { c_rgb(0x393939) } else { th.border });
    let _=ui.container(parent,popup,"Voice Settings Menu") { u,box =>
        let names=[tr(zh,"语音","Voice"),tr(zh,"语速","Speed"),tr(zh,"语言","Language")];
        let langs=[tr(zh,"跟随界面","Interface"),"中文","English"];
        let short=["Interface","中文","English"];
        let values=[if app.chat.voice<0 || app.chat.voice>=n { tr(zh,"系统默认","Default") } else { voice_label(app.chat.voice) },
            voice_speed_label(app.chat.speed),langs[app.chat.language]];
        let ax=["Next voice","Next speech rate","Next voice language"];
        if !root {
            let _=u.container(box,kgpui::div(9850).flex_row().items_center().w_full().h(32).px(8).gap(9).rounded(8)
                .hover(th.bg_hover).pressed(th.bg_active).on_click(VOICE_MENU_BACK),"Voice menu back") { v,row =>
                let _=el_icon(v,row,ICON_ARROW_LEFT,14,th.ink_muted);
                let _=el_nowrap(v,row,names[talk.submenu-VOICE_MENU_VOICE],14,th.ink_primary,500);
            };
        }
        for i in count {
            let index=talk.menu_page*VOICE_PAGE_SIZE+i-1;
            let selected=if root { false } else if voices { app.chat.voice==(if i==0 { -1 } else { index }) }
                else if rates { app.chat.speed==i } else { app.chat.language==i };
            let name=if root { names[i] } else if rates { voice_speed_label(i) }
                else if !voices { langs[i] } else if i==0 { tr(zh,"系统默认","System default") } else { voice_label(index) };
            let label=if root { str(ax[i]) } else if rates { str("Voice speed ",name) } else if !voices { str("Voice language ",short[i]) }
                else if i==0 { str("Voice system default") } else { str("Voice ",name) };
            let act=talk_menu_item(i);
            let id=if root { 9842+i } else if voices { 74600000+(if i==0 { 0 } else { index+1 }) } else { 74700000+act };
            let _=u.container(box,el_maybe_click(kgpui::div(id).flex_row().w_full().min_w(0).items_center().h(32)
                .px(8).gap(8).rounded(8).bg(if talk.menu_index==i { th.bg_hover } else { rgba(0,0,0,0) }).hover(th.bg_hover).pressed(th.bg_active)
                .accessible(kgpui::Role.MenuItem).aria_selected(selected),act),label) { v,row =>
                if root {
                    let _=el_nowrap(v,row,name,14,th.ink_primary,500);
                    let _=v.child(row,kgpui::div(uid()).flex_1().min_w(0).text_right().truncate()
                        .text_size(14).font_weight(418).line_height(20).text_color(th.ink_muted),values[i]);
                    let _=el_icon(v,row,ICON_CHEVRON_RIGHT,16,if th.dark { c_rgb(0x8e8e8e) } else { th.ink_muted });
                } else {
                    let _=el_label_grow(v,row,name,14,th.ink_primary);
                    if selected { let _=el_icon(v,row,ICON_CHECK,14,th.ink_primary); }
                }
            };
        }
        if pages {
            let start=talk.menu_page*VOICE_PAGE_SIZE;
            let end=min(start+VOICE_PAGE_SIZE,n);
            let _=u.container(box,kgpui::div(uid()).flex_row().items_center().w_full().h(32).gap(6).px(8)) { v,row =>
                let _=el_label_grow(v,row,str(start+1,"–",end," / ",n),13,th.ink_muted);
                let _=el_icon_btn(v,row,ICON_ARROW_UP,th,if start>0 { ACT_VOICE_PAGE_BACK } else { 0 },false,26,14,"Previous voices");
                let _=el_icon_btn(v,row,ICON_ARROW_DOWN,th,if end<n { ACT_VOICE_PAGE_NEXT } else { 0 },false,26,14,"Next voices");
            };
        }
    };
}
