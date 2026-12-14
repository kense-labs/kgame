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
fn main() {
    var app=kwrok::AppState {..};
    setup(app);
    edit_tests(app);
    stale_tests(app);
    cancel_tests(app);
    focus_tests(app);
    send_tests(app);
    reply_tests(app);
    kwrok::talk_release();
    check(!kwrok::speech_api.loaded && !kwrok::voice_cached && app.messages.len==0 && app.streams.len==0,
        "voice regression must stay in memory");
}
