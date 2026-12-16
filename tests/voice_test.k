// Exercise only the in-memory editor and voice state machine. Never start
// an audio session, synthesize speech or dispatch a provider action.
import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import os;
import kwrok from "..";

fn check(ok:bool,why:const u8[:]) { if !ok { abort(why); } }
fn setup(app:kwrok::AppState&) {
    kwrok::init_editors();
    app.active_worktree_id=21;
    app.active_tab_g0=31;
    app.composer_session=41;
    app.focused_group=0;
    app.sessions.push(kwrok::SessionInfo {id:41,worktree_id:21,..});
    app.sessions.push(kwrok::SessionInfo {id:42,worktree_id:21,..});
    app.tabs.push(kwrok::TabItem {id:31,worktree_id:21,session_id:41,..});
    app.tabs.push(kwrok::TabItem {id:32,worktree_id:21,session_id:42,..});
    app.provider_cfg.active_backend=5;
    app.provider_cfg.active_model=app.put_txt("fixture");
    app.provider_cfg.ollama_url=app.put_txt("fixture-endpoint");
    app.provider_cfg.ollama_online=true;
}
fn listen(app:kwrok::AppState&,call:bool) {
    kwrok::talk_release();
    kwrok::talk=kwrok::TalkState {
        owner:41,worktree:21,revision:kwrok::ed_composer.revision,selection:kwrok::ed_composer.selection,
        phase:kwrok::SPEECH_LISTENING,call:call,joined:call,
        voice_backend:5,voice_model:app.provider_cfg.active_model,voice_endpoint:app.provider_cfg.ollama_url,..
    };
    app.active_editor_id=kwrok::ED_NONE;
    kwrok::heard.append("provisional");
    check(kwrok::talk_current(app) && kwrok::talk_input_locked(),"invalid test owner");
}
fn finish(app:kwrok::AppState&,send:bool) {
    let act=if send { kwrok::DICTATE_SEND } else { kwrok::DICTATE_KEEP };
    check(kwrok::talk_action(app,act,100) && kwrok::talk.phase==kwrok::SPEECH_FINISHING &&
        kwrok::talk.finish_send==send && kwrok::talk_input_locked(),"finish action lost its choice");
    check(!kwrok::talk_action(app,if send { kwrok::DICTATE_KEEP } else { kwrok::DICTATE_SEND },101) &&
        kwrok::talk.finish_send==send,"second click changed pending finish");
}
fn commit(app:kwrok::AppState&,text:const u8[:]) -> bool {
    let send=kwrok::talk_commit(app,text,200);
    check(kwrok::voice_synth==0 && kwrok::speech_session.ctx==0 && app.messages.len==0,"unexpected side effect");
    send
}
fn edit_tests(app:kwrok::AppState&) {
    kwrok::editor_set(kwrok::ED_COMPOSER,"前🙂后");
    check(kwrok::ed_composer.select_range(2,1),"reverse selection");
    listen(app,false);
    finish(app,false);
    check(kwrok::ed_composer.text=="前🙂后" && kwrok::ed_composer.history.len==0 &&
        app.sessions[0].draft.len==0,"partial result entered draft or history");
    check(!commit(app,"  一句\n话  ") && kwrok::ed_composer.text=="前一句\n话后" &&
        kwrok::ed_composer.history.len==1 && kwrok::heard.len==0 &&
        app.active_editor_id==kwrok::ED_COMPOSER && !kwrok::talk_input_locked(),"keep did not replace selection once");
    check(kwrok::ed_composer.undo() && kwrok::ed_composer.text=="前🙂后" &&
        kwrok::ed_composer.selection.anchor==2 && kwrok::ed_composer.selection.cursor==1,"undo lost original text or selection");
    check(kwrok::ed_composer.redo() && kwrok::ed_composer.text=="前一句\n话后","redo");
    kwrok::editor_set(kwrok::ED_COMPOSER,"Original ");
    listen(app,false);
    check(!commit(app,"transcript") && kwrok::ed_composer.text=="Original transcript","automatic final changed the draft prefix or sent");
    check(!commit(app,"late") && kwrok::ed_composer.text=="Original transcript","duplicate final inserted twice");
    listen(app,false);
    finish(app,true);
    let rev=kwrok::ed_composer.revision;
    check(!commit(app," \t\n") && kwrok::ed_composer.revision==rev &&
        kwrok::talk.error==kwrok::SPEECH_FAILED && !kwrok::talk.finish_send,"blank transcript committed");
    kwrok::out_line("PASS provisional isolation, selection replacement, undo/redo, automatic and empty finals");
}
fn stale_tests(app:kwrok::AppState&) {
    kwrok::editor_set(kwrok::ED_COMPOSER,"draft");
    listen(app,false);
    finish(app,true);
    kwrok::editor_set(kwrok::ED_COMPOSER,"typed");
    check(!commit(app,"late") && kwrok::ed_composer.text=="typed","same-length newer draft overwritten");
    listen(app,false);
    check(kwrok::ed_composer.select_range(0,5),"select");
    check(!commit(app,"late") && kwrok::ed_composer.text=="typed","new selection overwritten");
    listen(app,false);
    check(kwrok::ed_composer.compose("拼") && !commit(app,"late") &&
        kwrok::ed_composer.composing && kwrok::ed_composer.text=="typed","IME overwritten");
    kwrok::ed_composer.cancel_composition();
    listen(app,false);
    finish(app,true);
    app.active_tab_g0=32;
    app.composer_session=42;
    app.active_editor_id=kwrok::ED_CODE;
    check(!commit(app,"late") && kwrok::ed_composer.text=="typed" &&
        app.active_editor_id==kwrok::ED_CODE && kwrok::talk.owner<0,"late result crossed chats or stole focus");
    app.active_tab_g0=31;
    app.composer_session=41;
    listen(app,false);
    app.active_worktree_id=22;
    check(!commit(app,"late") && kwrok::ed_composer.text=="typed","late result crossed worktrees");
    app.active_worktree_id=21;
    listen(app,false);
    app.task_preview=kwrok::TaskPreview {owner:41,worktree:21,revision:kwrok::ed_composer.revision,..};
    check(!commit(app,"late") && kwrok::ed_composer.text=="typed","late result changed task review");
    app.task_preview=kwrok::TaskPreview {..};
    kwrok::out_line("PASS stale revision, selection, IME, session, worktree and task review");
}
fn cancel_tests(app:kwrok::AppState&) {
    kwrok::editor_set(kwrok::ED_COMPOSER,"draft");
    for call in [false,true] {
        for phase in [kwrok::SPEECH_PENDING,kwrok::SPEECH_LISTENING,kwrok::SPEECH_FINISHING] {
            listen(app,call);
            if phase==kwrok::SPEECH_FINISHING { finish(app,true); }
            else { kwrok::talk.phase=phase; }
            check(kwrok::talk_action(app,kwrok::DICTATE_DISCARD,100) && !kwrok::talk_input_locked() &&
                !kwrok::talk.finish_send && kwrok::heard.len==0,"discard left live state");
            check(!commit(app,"late") && kwrok::ed_composer.text=="draft" &&
                kwrok::ed_composer.history.len==0,"discarded dictation entered the editor");
            if call { check(kwrok::talk.call && kwrok::talk.muted,"discard ended the call"); }
        }
        listen(app,call);
        finish(app,true);
        check(kwrok::talk_key(app,gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Escape") as i32,down:true,..},150) &&
            !kwrok::talk_listening() && !kwrok::talk.finish_send && !commit(app,"late") &&
            kwrok::ed_composer.text=="draft" && kwrok::talk.call==call,"Escape left a queued voice send");
    }
    listen(app,true);
    kwrok::talk.phase=kwrok::SPEECH_PENDING;
    check(kwrok::talk_action(app,kwrok::VOICE_MUTE,100) && !commit(app,"late") &&
        kwrok::ed_composer.text=="draft","late result after muting pending permission");
    check(kwrok::talk_action(app,kwrok::VOICE_END,110) && kwrok::talk.owner<0,"call did not end");
    kwrok::out_line("PASS discard in each recording phase, muted permissions and late call results");
}
fn focus_tests(app:kwrok::AppState&) {
    kwrok::editor_set(kwrok::ED_COMPOSER,"draft");
    for call in [false,true] {
        listen(app,call);
        app.window_focused=false;
        check(kwrok::talk_tick(app,1200) && !kwrok::talk_listening() &&
            !commit(app,"late") && kwrok::ed_composer.text=="draft","capture survived focus loss");
        app.window_focused=true;
        listen(app,call);
        finish(app,true);
        app.window_focused=false;
        check(kwrok::talk_tick(app,1400) && !kwrok::talk.finish_send &&
            !commit(app,"late") && kwrok::ed_composer.text=="draft","delivery survived focus loss");
        app.window_focused=true;
    }
    listen(app,false);
    kwrok::talk.phase=kwrok::SPEECH_PENDING;
    kwrok::talk.pending=100;
    app.window_focused=false;
    check(!kwrok::talk_tick(app,200) && kwrok::talk.phase==kwrok::SPEECH_PENDING,
        "permission sheet should wait for focus before polling");
    check(kwrok::talk_tick(app,121000) && !kwrok::talk_listening(),"background permission did not expire");
    app.window_focused=true;
    listen(app,false);
    kwrok::talk.pressed=10;
    kwrok::talk.long_press=true;
    kwrok::talk.recording=280;
    check(kwrok::talk_button(app,false,0,1200) && kwrok::talk.phase==kwrok::SPEECH_FINISHING &&
        !kwrok::talk.finish_send && kwrok::talk.suppress_until>1200,"release did not finish and suppress the follow-up click");
    check(!commit(app,"kept") && kwrok::ed_composer.text=="draftkept","long press should only insert");
    for keyboard in [false,true] {
        listen(app,false);
        kwrok::talk.phase=kwrok::SPEECH_PENDING;
        if keyboard {
            kwrok::talk.push_key=true;
            check(kwrok::talk_key(app,gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("M") as i32,down:false,..},1300),"release push to talk");
        } else {
            kwrok::talk.pressed=10;
            kwrok::talk.long_press=true;
            check(kwrok::talk_button(app,false,0,1300) && kwrok::talk.suppress_until>1300,"release microphone while waiting");
        }
        check(!kwrok::talk_listening() && !commit(app,"late"),"mic activated after the user released a hold");
    }
    kwrok::out_line("PASS focus loss, permission-sheet deferral and long-press release");
}
fn hands_free_tests(app:kwrok::AppState&) {
    app.window_focused=true;
    kwrok::editor_set(kwrok::ED_COMPOSER,"");
    listen(app,true);
    kwrok::talk.continuous=true;
    kwrok::talk.changed_at=500;
    kwrok::talk.last_buffer=1950;
    kwrok::talk.last_sound=700;
    check(!kwrok::talk_quiet(1800) && kwrok::talk_quiet(2000) && !kwrok::talk_quiet(3000),
        "wait for a stable transcript and live audio");
    kwrok::talk.last_sound=1900;
    check(!kwrok::talk_quiet(2000),"still speaking");
    check(kwrok::talk_hands_free(app) && commit(app,"你好") && !commit(app,"late"),"one natural final per started call");
    kwrok::editor_set(kwrok::ED_COMPOSER,"");
    listen(app,true);
    kwrok::talk.continuous=true;
    check(kwrok::talk_action(app,kwrok::VOICE_MUTE,120) && !kwrok::talk.continuous &&
        !commit(app,"只写草稿"),"mute must cancel automatic dispatch");
    kwrok::editor_set(kwrok::ED_COMPOSER,"");
    listen(app,true);
    kwrok::talk.continuous=true;
    kwrok::talk_request_finish(false);
    check(commit(app,"一次停顿") && !commit(app,"late"),"foreground pause did not send exactly once");
    for i in 0..4 {
        kwrok::editor_set(kwrok::ED_COMPOSER,"");
        listen(app,true);
        kwrok::talk.continuous=true;
        kwrok::talk_request_finish(false);
        if i==0 { app.window_focused=false; }
        if i==1 { app.active_editor_id=kwrok::ED_SEARCH; }
        if i==2 { app.model_menu_open=true; }
        if i==3 { app.permission_menu_open=true; }
        check(!commit(app,"review") && !kwrok::talk.continuous && !kwrok::talk.finish_send,
            "late pause result bypassed focus or modal guard");
        if i==1 { check(app.active_editor_id==kwrok::ED_SEARCH,"voice stole another editor's focus"); }
        app.window_focused=true;
        app.model_menu_open=false;
        app.permission_menu_open=false;
    }
    kwrok::editor_set(kwrok::ED_COMPOSER,"");
    listen(app,true);
    kwrok::talk.continuous=true;
    finish(app,true);
    check(kwrok::talk_action(app,kwrok::VOICE_MUTE,140) && !commit(app,"keep") &&
        kwrok::ed_composer.text=="keep","mute left a pending send authorized");
    kwrok::editor_set(kwrok::ED_COMPOSER,"");
    listen(app,true);
    kwrok::talk.phase=kwrok::SPEECH_IDLE;
    kwrok::talk.continuous=true;
    kwrok::talk.resume_at=600;
    check(kwrok::talk_action(app,kwrok::VOICE_MUTE,500) && kwrok::talk.resume_at<0 &&
        !kwrok::talk.continuous && kwrok::talk.muted && !kwrok::talk_listening(),"mute restarted a pending mic");
    let _=kwrok::talk_tick(app,650);
    check(!kwrok::talk_listening() && !kwrok::speech_api.loaded,"muted call restarted after delay");
    for i in 0..2 {
        kwrok::editor_set(kwrok::ED_COMPOSER,"");
        listen(app,true);
        kwrok::talk.continuous=true;
        let text=if i==0 { "/goal sample" } else { "普通内容" };
        if i==1 { app.window_focused=false; }
        check(!commit(app,text) && !kwrok::talk.continuous,"unsafe automatic send");
        app.window_focused=true;
    }
    kwrok::out_line("PASS voice pause, final, mute, focus loss and spoken command guard");
}
fn reply_tests(app:kwrok::AppState&) {
    kwrok::editor_set(kwrok::ED_COMPOSER,"");
    listen(app,true);
    finish(app,true);
    check(commit(app,"first"),"send intent");
    app.messages.push(kwrok::ChatMsg {id:71,session_id:41,kind:kwrok::MsgKind.UserPrompt,..});
    app.messages.push(kwrok::ChatMsg {id:72,session_id:42,kind:kwrok::MsgKind.UserPrompt,..});
    app.messages.push(kwrok::ChatMsg {id:73,session_id:41,kind:kwrok::MsgKind.AssistantText,..});
    app.streams.push(kwrok::LiveAiStream {session_id:42,msg_id:74,..});
    kwrok::talk_sent(app);
    check(kwrok::talk.waiting<0 && !kwrok::talk_input_locked(),"tracking another chat's reply");
    app.streams.push(kwrok::LiveAiStream {session_id:41,msg_id:73,..});
    kwrok::talk_sent(app);
    check(kwrok::talk.waiting==73 && kwrok::talk.first_message==71 && kwrok::talk_input_locked(),
        "reply or prompt paired with the wrong chat");
    check(kwrok::talk_action(app,kwrok::VOICE_END,300) && !kwrok::talk_input_locked() &&
        kwrok::talk.waiting<0 && app.streams.len==2,"ending voice altered existing jobs");
    app.messages.clear();
    app.streams.clear();
    kwrok::out_line("PASS reply and first prompt ownership, ending voice without altering pending jobs");
}
fn send_tests(app:kwrok::AppState&) {
    kwrok::editor_set(kwrok::ED_COMPOSER,"");
    listen(app,true);
    finish(app,true);
    check(kwrok::talk_action(app,kwrok::VOICE_SETTINGS,150) && !commit(app,"review") &&
        kwrok::talk.settings && !kwrok::talk.finish_send && kwrok::ed_composer.text=="review" &&
        app.toast_text.len>0,"settings swallowed a voice send without offering the draft for review");
    kwrok::editor_set(kwrok::ED_COMPOSER,"  ");
    listen(app,false);
    finish(app,true);
    check(!commit(app,"  /multitask prompt") && kwrok::ed_composer.text=="  /multitask prompt" &&
        !app.sessions[0].multitask,"spoken slash triggered a command");
    kwrok::editor_set(kwrok::ED_COMPOSER,"\t/di");
    listen(app,false);
    finish(app,true);
    check(!commit(app,"ff") && kwrok::ed_composer.text=="\t/diff","preexisting slash executed");
    for call in [false,true] {
        kwrok::editor_set(kwrok::ED_COMPOSER,"");
        listen(app,call);
        finish(app,true);
        check(commit(app,"send this") && kwrok::ed_composer.text=="send this" &&
            !kwrok::talk.finish_send && !commit(app,"again"),"send not authorized exactly once");
        kwrok::editor_set(kwrok::ED_COMPOSER,"");
        listen(app,call);
        kwrok::talk.finish_send=true;
        check(!commit(app,"early") && kwrok::ed_composer.text=="early","unconfirmed send outside finishing phase");
        let model=app.provider_cfg.active_model;
        let endpoint=app.provider_cfg.ollama_url;
        for scenario in 0..6 {
            kwrok::editor_set(kwrok::ED_COMPOSER,"");
            listen(app,call);
            finish(app,true);
            if scenario==0 { app.provider_cfg.ollama_online=false; }
            if scenario==1 { app.provider_cfg.active_model=app.put_txt("other"); }
            if scenario==2 { app.provider_cfg.ollama_url=app.put_txt("changed"); }
            if scenario==3 { app.provider_cfg.active_backend=7; }
            if scenario==4 { app.sessions[0].multitask=true; }
            if scenario==5 { app.streams.push(kwrok::LiveAiStream {session_id:41,msg_id:90,..}); }
            check(!commit(app,"keep me") && kwrok::ed_composer.text=="keep me" &&
                !kwrok::talk.finish_send,"unavailable, changed or busy target was allowed to send");
            app.provider_cfg.ollama_online=true;
            app.provider_cfg.active_model=model;
            app.provider_cfg.ollama_url=endpoint;
            app.provider_cfg.active_backend=5;
            app.sessions[0].multitask=false;
            app.streams.clear();
        }
    }
    kwrok::out_line("PASS slash protection, explicit send intent and changed, unavailable or busy destinations");
}
fn voice_geometry(app:kwrok::AppState&,call:bool,width:f32) {
    listen(app,call);
    kwrok::heard.clear();
    app.reduced_motion=true;
    app.zh_locale=true;
    app.viewport_w=width;
    app.viewport_h=720;
    app.motion.now_ms=3100;
    kwrok::talk.started=1100;
    kwrok::talk.recording=100;
    var tree=kgpui::Tree {..};
    var state=kgpui::State {..};
    var els=kgpui::Elements {..};
    let th=kwrok::dark_theme();
    for pass in 0..2 {
        kwrok::reset_frame_uids();
        kwrok::paint_clear();
        check(els.render_elements(tree,state,kgpui::Rect {0,0,width,720}) { u =>
            let root=u.child(-1,kgpui::div(1).size_full().flex_col().justify_end());
            kwrok::build_composer(u,root,app,th,0,41,width,true,true,1,57,0);
            kwrok::voice_options_menu(u,root,app,th);
        },"voice layout failed");
        let box=kwrok::element_rect(tree,kwrok::COMPOSER_BOX);
        let hint=kwrok::element_rect(tree,kwrok::VOICE_PREVIEW);
        check(hint.x==box.x+12 && hint.y==box.y+8 && hint.h==24,"voice placeholder left the first line");
        let meter=kwrok::element_rect(tree,kwrok::VOICE_WAVEFORM);
        let plus=kwrok::element_rect(tree,kwrok::COMPOSER_PLUS);
        check(meter.w>0 && plus.w==28 && els.element_action(tree,kwrok::COMPOSER_PLUS)==kwrok::DICTATE_MORE,
            "missing live meter or composer actions");
        if !call {
            let cancel=kwrok::element_rect(tree,9830);
            let keep=kwrok::element_rect(tree,9831);
            let send=kwrok::element_rect(tree,9832);
            let stop=kwrok::element_rect(tree,kwrok::VOICE_STOP_GLYPH);
            check(stop.w==11.5 && stop.h==11.5 && els.element_action(tree,9831)==kwrok::DICTATE_KEEP &&
                els.element_action(tree,9830)==kwrok::DICTATE_DISCARD && els.element_action(tree,9832)==kwrok::DICTATE_SEND,
                "dictation stop glyph or button actions changed");
            check(cancel.x>=meter.x+meter.w && keep.x-cancel.x==36 && send.x-keep.x==36 &&
                send.x+send.w==box.x+box.w-8 && send.w==28 && plus.x==box.x+8,
                "dictation control sizes or insets");
            break;
        }
        let panel=kwrok::element_rect(tree,kwrok::VOICE_PANEL);
        let settings=kwrok::element_rect(tree,kwrok::VOICE_SETTINGS_BUTTON);
        let end=kwrok::element_rect(tree,9834);
        check(panel.w==box.w && panel.h==70 && box.y==panel.y+82 && (width<640 || panel.w==608) &&
            settings.w==32 && end.x-settings.x==80 && end.x+32==panel.x+panel.w-10 &&
            meter.x+meter.w<=settings.x-48,"voice panel spacing");
        if pass==0 {
            check(kwrok::talk_action(app,kwrok::VOICE_SETTINGS,3100),"open call settings while listening");
            kwrok::talk.option_anchor=settings;
            kwrok::talk.options.value=1;
        } else {
            let menu=kwrok::element_rect(tree,kwrok::VOICE_OPTIONS);
            check(menu.w==200 && menu.h==108 && menu.y+108==settings.y-4 &&
                kwrok::element_rect(tree,9842).h==32,"voice settings dimensions");
            for i in 0..3 {
                let cmd=kwrok::VOICE_MENU_VOICE+i;
                check(els.element_action(tree,9842+i)==cmd && kwrok::talk_menu_action(app,cmd,3200) &&
                    kwrok::talk.submenu==cmd && kwrok::talk_menu_action(app,kwrok::VOICE_MENU_BACK,3300) &&
                    kwrok::talk.phase==kwrok::SPEECH_LISTENING,"in-call menu unavailable or interrupted capture");
            }
        }
    }
}

fn voice_followup(app:kwrok::AppState&,call:bool,width:f32) {
    kwrok::editor_set(kwrok::ED_COMPOSER,"前🙂后");
    check(kwrok::ed_composer.select_range(2,1),"select follow-up insertion");
    listen(app,call);
    let revision=kwrok::ed_composer.revision;
    app.viewport_w=width;
    app.viewport_h=720;
    app.reduced_motion=true;
    app.messages.push(kwrok::ChatMsg {id:77,session_id:41,kind:kwrok::MsgKind.AssistantText,..});
    var tree=kgpui::Tree {..};
    var state=kgpui::State {..};
    var els=kgpui::Elements {..};
    var ax=kgpui::Semantics {..};
    let th=kwrok::dark_theme();
    for pass in 0..3 {
        if pass==1 { finish(app,true); }
        if pass==2 { check(kwrok::ed_composer.compose("拼"),"start composition during recognition"); }
        kwrok::reset_frame_uids();
        kwrok::paint_clear();
        check(els.render_elements(tree,state,kgpui::Rect {0,0,width,720}) { u =>
            let root=u.child(-1,kgpui::div(1).size_full().flex_col().justify_end().accessible(kgpui::Role.Group));
            kwrok::build_composer(u,root,app,th,0,41,width,false,false,0,46,0);
        },"voice follow-up layout");
        let box=kwrok::element_rect(tree,kwrok::COMPOSER_BOX);
        let field=kwrok::element_rect(tree,kwrok::VOICE_PREVIEW);
        let cancel=kwrok::element_rect(tree,9830);
        check(field.w>0 && field.h>=24 && field.y==box.y+8 && field.y+field.h<=cancel.y &&
            cancel.w==28 && els.element_action(tree,9830)==kwrok::DICTATE_DISCARD &&
            (kwrok::element_rect(tree,9832).w>0)==(pass==0),"preview or cancel missing in a follow-up");
        check(els.describe_elements(tree,state,ax),"voice follow-up accessibility");
        var found=false;
        for node in ax.nodes {
            if node.id!=kwrok::VOICE_PREVIEW { continue; }
            let want=if pass==2 { "前🙂后" } else { "前provisional后" };
            found=!node.focusable && ax.bytes[node.name..node.value]==want;
        }
        check(found && kwrok::ed_composer.text=="前🙂后" && kwrok::ed_composer.history.len==0 &&
            app.sessions[0].draft.len==0 && kwrok::heard=="provisional","preview leaked into draft or IME");
        if pass<2 {
            check(kwrok::ed_composer.revision==revision && kwrok::ed_composer.selection.anchor==2 &&
                kwrok::ed_composer.selection.cursor==1,"read-only preview changed the selected text");
        }
    }
    app.messages.clear();
    check(!commit(app,"late") && kwrok::ed_composer.composing && kwrok::ed_composer.text=="前🙂后",
        "late final displaced active IME");
    kwrok::ed_composer.cancel_composition();
}

fn voice_ui_tests(app:kwrok::AppState&) {
    let dark=kwrok::dark_theme();
    check(kwrok::voice_wave_ink(dark,true).ink.r==126 && kwrok::voice_wave_ink(dark,false).ink.r==202,
        "call and dictation waveform contrast");
    check(kwrok::talk_clock(2300,300)=="0:02" && kwrok::talk_clock(65000,0)=="1:05","voice clock format");
    for w in [320,800] {
        voice_followup(app,false,w);
        voice_followup(app,true,w);
    }
    kwrok::editor_set(kwrok::ED_COMPOSER,"");
    for w in [320,800] {
        voice_geometry(app,true,w);
        voice_geometry(app,false,w);
    }
    app.window_focused=true;
    check(kwrok::talk_action(app,kwrok::DICTATE_MORE,3400) && !kwrok::composer_menu.open &&
        !commit(app,"kept") && kwrok::ed_composer.text=="kept" && kwrok::composer_menu.open,
        "plus did not wait for the final draft before opening the menu");
    kwrok::composer_menu_close(app);
    kwrok::out_line("PASS in-call options, dictation controls, compact geometry and safe draft handoff");
}
fn main() {
    var app=kwrok::AppState {..};
    setup(app);
    edit_tests(app);
    stale_tests(app);
    cancel_tests(app);
    focus_tests(app);
    send_tests(app);
    hands_free_tests(app);
    reply_tests(app);
    voice_ui_tests(app);
    kwrok::talk_release();
    check(!kwrok::speech_api.loaded && !kwrok::voice_cached && app.messages.len==0 && app.streams.len==0,
        "voice regression must stay in memory");
}
