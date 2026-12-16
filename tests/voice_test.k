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
import kgame from "..";

fn check(ok:bool,why:const u8[:]) { if !ok { abort(why); } }
fn setup(app:kgame::AppState&) {
    kgame::init_editors();
    app.active_worktree_id=21;
    app.active_tab_g0=31;
    app.composer_session=41;
    app.focused_group=0;
    app.sessions.push(kgame::SessionInfo {id:41,worktree_id:21,..});
    app.sessions.push(kgame::SessionInfo {id:42,worktree_id:21,..});
    app.tabs.push(kgame::TabItem {id:31,worktree_id:21,session_id:41,..});
    app.tabs.push(kgame::TabItem {id:32,worktree_id:21,session_id:42,..});
    app.provider_cfg.active_backend=5;
    app.provider_cfg.active_model=app.put_txt("fixture");
    app.provider_cfg.ollama_url=app.put_txt("fixture-endpoint");
    app.provider_cfg.ollama_online=true;
}
fn listen(app:kgame::AppState&,call:bool) {
    kgame::talk_release();
    kgame::talk=kgame::TalkState {
        owner:41,worktree:21,revision:kgame::ed_composer.revision,selection:kgame::ed_composer.selection,
        phase:kgame::SPEECH_LISTENING,call:call,joined:call,
        voice_backend:5,voice_model:app.provider_cfg.active_model,voice_endpoint:app.provider_cfg.ollama_url,..
    };
    app.active_editor_id=kgame::ED_NONE;
    kgame::heard.append("provisional");
    check(kgame::talk_current(app) && kgame::talk_input_locked(),"invalid test owner");
}
fn finish(app:kgame::AppState&,send:bool) {
    let act=if send { kgame::DICTATE_SEND } else { kgame::DICTATE_KEEP };
    check(kgame::talk_action(app,act,100) && kgame::talk.phase==kgame::SPEECH_FINISHING &&
        kgame::talk.finish_send==send && kgame::talk_input_locked(),"finish action lost its choice");
    check(!kgame::talk_action(app,if send { kgame::DICTATE_KEEP } else { kgame::DICTATE_SEND },101) &&
        kgame::talk.finish_send==send,"second click changed pending finish");
}
fn commit(app:kgame::AppState&,text:const u8[:]) -> bool {
    let send=kgame::talk_commit(app,text,200);
    check(kgame::voice_synth==0 && kgame::speech_session.ctx==0 && app.messages.len==0,"unexpected side effect");
    send
}
fn edit_tests(app:kgame::AppState&) {
    kgame::editor_set(kgame::ED_COMPOSER,"前🙂后");
    check(kgame::ed_composer.select_range(2,1),"reverse selection");
    listen(app,false);
    finish(app,false);
    check(kgame::ed_composer.text=="前🙂后" && kgame::ed_composer.history.len==0 &&
        app.sessions[0].draft.len==0,"partial result entered draft or history");
    check(!commit(app,"  一句\n话  ") && kgame::ed_composer.text=="前一句\n话后" &&
        kgame::ed_composer.history.len==1 && kgame::heard.len==0 &&
        app.active_editor_id==kgame::ED_COMPOSER && !kgame::talk_input_locked(),"keep did not replace selection once");
    check(kgame::ed_composer.undo() && kgame::ed_composer.text=="前🙂后" &&
        kgame::ed_composer.selection.anchor==2 && kgame::ed_composer.selection.cursor==1,"undo lost original text or selection");
    check(kgame::ed_composer.redo() && kgame::ed_composer.text=="前一句\n话后","redo");
    kgame::editor_set(kgame::ED_COMPOSER,"Original ");
    listen(app,false);
    check(!commit(app,"transcript") && kgame::ed_composer.text=="Original transcript","automatic final changed the draft prefix or sent");
    check(!commit(app,"late") && kgame::ed_composer.text=="Original transcript","duplicate final inserted twice");
    listen(app,false);
    finish(app,true);
    let rev=kgame::ed_composer.revision;
    check(!commit(app," \t\n") && kgame::ed_composer.revision==rev &&
        kgame::talk.error==kgame::SPEECH_FAILED && !kgame::talk.finish_send,"blank transcript committed");
    kgame::out_line("PASS provisional isolation, selection replacement, undo/redo, automatic and empty finals");
}
fn stale_tests(app:kgame::AppState&) {
    kgame::editor_set(kgame::ED_COMPOSER,"draft");
    listen(app,false);
    finish(app,true);
    kgame::editor_set(kgame::ED_COMPOSER,"typed");
    check(!commit(app,"late") && kgame::ed_composer.text=="typed","same-length newer draft overwritten");
    listen(app,false);
    check(kgame::ed_composer.select_range(0,5),"select");
    check(!commit(app,"late") && kgame::ed_composer.text=="typed","new selection overwritten");
    listen(app,false);
    check(kgame::ed_composer.compose("拼") && !commit(app,"late") &&
        kgame::ed_composer.composing && kgame::ed_composer.text=="typed","IME overwritten");
    kgame::ed_composer.cancel_composition();
    listen(app,false);
    finish(app,true);
    app.active_tab_g0=32;
    app.composer_session=42;
    app.active_editor_id=kgame::ED_CODE;
    check(!commit(app,"late") && kgame::ed_composer.text=="typed" &&
        app.active_editor_id==kgame::ED_CODE && kgame::talk.owner<0,"late result crossed chats or stole focus");
    app.active_tab_g0=31;
    app.composer_session=41;
    listen(app,false);
    app.active_worktree_id=22;
    check(!commit(app,"late") && kgame::ed_composer.text=="typed","late result crossed worktrees");
    app.active_worktree_id=21;
    listen(app,false);
    app.task_preview=kgame::TaskPreview {owner:41,worktree:21,revision:kgame::ed_composer.revision,..};
    check(!commit(app,"late") && kgame::ed_composer.text=="typed","late result changed task review");
    app.task_preview=kgame::TaskPreview {..};
    kgame::out_line("PASS stale revision, selection, IME, session, worktree and task review");
}
fn cancel_tests(app:kgame::AppState&) {
    kgame::editor_set(kgame::ED_COMPOSER,"draft");
    for call in [false,true] {
        for phase in [kgame::SPEECH_PENDING,kgame::SPEECH_LISTENING,kgame::SPEECH_FINISHING] {
            listen(app,call);
            if phase==kgame::SPEECH_FINISHING { finish(app,true); }
            else { kgame::talk.phase=phase; }
            check(kgame::talk_action(app,kgame::DICTATE_DISCARD,100) && !kgame::talk_input_locked() &&
                !kgame::talk.finish_send && kgame::heard.len==0,"discard left live state");
            check(!commit(app,"late") && kgame::ed_composer.text=="draft" &&
                kgame::ed_composer.history.len==0,"discarded dictation entered the editor");
            if call { check(kgame::talk.call && kgame::talk.muted,"discard ended the call"); }
        }
        listen(app,call);
        finish(app,true);
        check(kgame::talk_key(app,gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Escape") as i32,down:true,..},150) &&
            !kgame::talk_listening() && !kgame::talk.finish_send && !commit(app,"late") &&
            kgame::ed_composer.text=="draft" && kgame::talk.call==call,"Escape left a queued voice send");
    }
    listen(app,true);
    kgame::talk.phase=kgame::SPEECH_PENDING;
    check(kgame::talk_action(app,kgame::VOICE_MUTE,100) && !commit(app,"late") &&
        kgame::ed_composer.text=="draft","late result after muting pending permission");
    check(kgame::talk_action(app,kgame::VOICE_END,110) && kgame::talk.owner<0,"call did not end");
    kgame::out_line("PASS discard in each recording phase, muted permissions and late call results");
}
fn focus_tests(app:kgame::AppState&) {
    kgame::editor_set(kgame::ED_COMPOSER,"draft");
    for call in [false,true] {
        listen(app,call);
        app.window_focused=false;
        check(kgame::talk_tick(app,1200) && !kgame::talk_listening() &&
            !commit(app,"late") && kgame::ed_composer.text=="draft","capture survived focus loss");
        app.window_focused=true;
        listen(app,call);
        finish(app,true);
        app.window_focused=false;
        check(kgame::talk_tick(app,1400) && !kgame::talk.finish_send &&
            !commit(app,"late") && kgame::ed_composer.text=="draft","delivery survived focus loss");
        app.window_focused=true;
    }
    listen(app,false);
    kgame::talk.phase=kgame::SPEECH_PENDING;
    kgame::talk.pending=100;
    app.window_focused=false;
    check(!kgame::talk_tick(app,200) && kgame::talk.phase==kgame::SPEECH_PENDING,
        "permission sheet should wait for focus before polling");
    check(kgame::talk_tick(app,121000) && !kgame::talk_listening(),"background permission did not expire");
    app.window_focused=true;
    listen(app,false);
    kgame::talk.pressed=10;
    kgame::talk.long_press=true;
    kgame::talk.recording=280;
    check(kgame::talk_button(app,false,0,1200) && kgame::talk.phase==kgame::SPEECH_FINISHING &&
        !kgame::talk.finish_send && kgame::talk.suppress_until>1200,"release did not finish and suppress the follow-up click");
    check(!commit(app,"kept") && kgame::ed_composer.text=="draftkept","long press should only insert");
    for keyboard in [false,true] {
        listen(app,false);
        kgame::talk.phase=kgame::SPEECH_PENDING;
        if keyboard {
            kgame::talk.push_key=true;
            check(kgame::talk_key(app,gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("M") as i32,down:false,..},1300),"release push to talk");
        } else {
            kgame::talk.pressed=10;
            kgame::talk.long_press=true;
            check(kgame::talk_button(app,false,0,1300) && kgame::talk.suppress_until>1300,"release microphone while waiting");
        }
        check(!kgame::talk_listening() && !commit(app,"late"),"mic activated after the user released a hold");
    }
    kgame::out_line("PASS focus loss, permission-sheet deferral and long-press release");
}
fn hands_free_tests(app:kgame::AppState&) {
    app.window_focused=true;
    kgame::editor_set(kgame::ED_COMPOSER,"");
    listen(app,true);
    kgame::talk.continuous=true;
    kgame::talk.changed_at=500;
    kgame::talk.last_buffer=1950;
    kgame::talk.last_sound=700;
    check(!kgame::talk_quiet(1800) && kgame::talk_quiet(2000) && !kgame::talk_quiet(3000),
        "wait for a stable transcript and live audio");
    kgame::talk.last_sound=1900;
    check(!kgame::talk_quiet(2000),"still speaking");
    check(kgame::talk_hands_free(app) && commit(app,"你好") && !commit(app,"late") &&
        !kgame::talk.muted,"one natural final per started call with mute available");
    kgame::editor_set(kgame::ED_COMPOSER,"");
    listen(app,true);
    kgame::talk.continuous=true;
    check(kgame::talk_action(app,kgame::VOICE_MUTE,120) && !kgame::talk.continuous &&
        !commit(app,"只写草稿"),"mute must cancel automatic dispatch");
    kgame::editor_set(kgame::ED_COMPOSER,"");
    listen(app,true);
    kgame::talk.continuous=true;
    kgame::talk_request_finish(false);
    check(commit(app,"一次停顿") && !commit(app,"late"),"foreground pause did not send exactly once");
    for i in 0..4 {
        kgame::editor_set(kgame::ED_COMPOSER,"");
        listen(app,true);
        kgame::talk.continuous=true;
        kgame::talk_request_finish(false);
        if i==0 { app.window_focused=false; }
        if i==1 { app.active_editor_id=kgame::ED_SEARCH; }
        if i==2 { app.model_menu_open=true; }
        if i==3 { app.permission_menu_open=true; }
        check(!commit(app,"review") && !kgame::talk.continuous && !kgame::talk.finish_send,
            "late pause result bypassed focus or modal guard");
        if i==1 { check(app.active_editor_id==kgame::ED_SEARCH,"voice stole another editor's focus"); }
        app.window_focused=true;
        app.model_menu_open=false;
        app.permission_menu_open=false;
    }
    kgame::editor_set(kgame::ED_COMPOSER,"");
    listen(app,true);
    kgame::talk.continuous=true;
    finish(app,true);
    check(kgame::talk_action(app,kgame::VOICE_MUTE,140) && !commit(app,"keep") &&
        kgame::ed_composer.text=="keep","mute left a pending send authorized");
    kgame::editor_set(kgame::ED_COMPOSER,"");
    listen(app,true);
    kgame::talk.phase=kgame::SPEECH_IDLE;
    kgame::talk.continuous=true;
    kgame::talk.resume_at=600;
    check(kgame::talk_action(app,kgame::VOICE_MUTE,500) && kgame::talk.resume_at<0 &&
        !kgame::talk.continuous && kgame::talk.muted && !kgame::talk_listening(),"mute restarted a pending mic");
    let _=kgame::talk_tick(app,650);
    check(!kgame::talk_listening() && !kgame::speech_api.loaded,"muted call restarted after delay");
    for reading in [false,true] {
        listen(app,true);
        kgame::talk.phase=kgame::SPEECH_IDLE;
        kgame::talk.continuous=true;
        kgame::talk.reading=reading;
        if !reading { kgame::talk.waiting=73; }
        check(kgame::talk_action(app,kgame::VOICE_MUTE,700) && !kgame::talk.continuous &&
            kgame::talk.muted && kgame::talk.reading==reading && kgame::talk.resume_at<0,
            "mute failed to prevent a restart during reply");
        check(kgame::talk_action(app,kgame::VOICE_MUTE,750) && kgame::talk.continuous &&
            !kgame::talk.muted && !kgame::talk_listening() && kgame::talk.resume_at<0,
            "unmute interrupted the response or opened a microphone");
        let _=kgame::talk_tick(app,800);
        check(!kgame::talk_listening() && !kgame::speech_api.loaded &&
            (if reading { kgame::talk.resume_at==1150 } else { kgame::talk.muted && !kgame::talk.continuous }),
            "stale response or playback completion left inconsistent microphone state");
    }
    for i in 0..2 {
        kgame::editor_set(kgame::ED_COMPOSER,"");
        listen(app,true);
        kgame::talk.continuous=true;
        let text=if i==0 { "/goal sample" } else { "普通内容" };
        if i==1 { app.window_focused=false; }
        check(!commit(app,text) && !kgame::talk.continuous,"unsafe automatic send");
        app.window_focused=true;
    }
    kgame::out_line("PASS voice pause, final, mute, focus loss and spoken command guard");
}
fn reply_tests(app:kgame::AppState&) {
    kgame::editor_set(kgame::ED_COMPOSER,"");
    listen(app,true);
    finish(app,true);
    check(commit(app,"first"),"send intent");
    app.messages.push(kgame::ChatMsg {id:71,session_id:41,kind:kgame::MsgKind.UserPrompt,..});
    app.messages.push(kgame::ChatMsg {id:72,session_id:42,kind:kgame::MsgKind.UserPrompt,..});
    app.messages.push(kgame::ChatMsg {id:73,session_id:41,kind:kgame::MsgKind.AssistantText,..});
    app.streams.push(kgame::LiveAiStream {session_id:42,msg_id:74,..});
    kgame::talk_sent(app);
    check(kgame::talk.waiting<0 && !kgame::talk_input_locked(),"tracking another chat's reply");
    app.streams.push(kgame::LiveAiStream {session_id:41,msg_id:73,..});
    kgame::talk_sent(app);
    check(kgame::talk.waiting==73 && kgame::talk.first_message==71 && kgame::talk_input_locked(),
        "reply or prompt paired with the wrong chat");
    check(kgame::talk_action(app,kgame::VOICE_END,300) && !kgame::talk_input_locked() &&
        kgame::talk.waiting<0 && app.streams.len==2,"ending voice altered existing jobs");
    app.messages.clear();
    app.streams.clear();
    kgame::out_line("PASS reply and first prompt ownership, ending voice without altering pending jobs");
}
fn busy_call(app:kgame::AppState&) {
    app.streams.clear();
    app.messages.clear();
    app.sessions[0].status=kgame::AgentStatus.Working;
    kgame::editor_set(kgame::ED_COMPOSER,"");
    listen(app,true);
    kgame::talk.continuous=true;
    kgame::talk.voice_path=app.put_txt(".");
    app.streams.push(kgame::LiveAiStream {session_id:41,backend:5,msg_id:73,kar_turn:11,
        cwd_path:kgame::talk.voice_path,model_name:kgame::talk.voice_model,..});
    kgame::talk_sent(app);
    check(kgame::talk_following(app) && kgame::talk_hands_free(app),"busy call lost its own turn");
}
fn queued_voice_tests(app:kgame::AppState&) {
    for text in ["停止当前任务。","停止执行！","Stop the current task.","STOP CURRENT TASK"] {
        check(kgame::talk_stop_phrase(text),"explicit stop phrase");
    }
    for text in ["停止","不要停止当前任务","停止执行后添加按钮","stop","do not stop the current task","/stop"] {
        check(!kgame::talk_stop_phrase(text),"partial or ambiguous stop phrase");
    }
    kgame::editor_set(kgame::ED_COMPOSER,"");
    listen(app,false);
    check(!commit(app,"停止当前任务") && kgame::ed_composer.text=="停止当前任务","dictation interpreted a voice command");
    busy_call(app);
    check(!commit(app,"把船改成红色") && !commit(app,"duplicate") && kgame::talk_queue.len==1 &&
        kgame::talk.resume_at>200 && kgame::ed_composer.text.len==0 && !kgame::talk_steer_step(app,220),
        "busy call dropped or dispatched a follow-up early");
    kgame::talk.phase=kgame::SPEECH_LISTENING;
    check(!commit(app,"再加两颗星") && kgame::talk_queue.len==2 && !kgame::talk_stage_next(app),
        "second instruction displaced the first");
    app.streams.clear();
    app.sessions[0].status=kgame::AgentStatus.Ready;
    app.messages.push(kgame::ChatMsg {id:73,session_id:41,kar_turn:11,kind:kgame::MsgKind.AssistantText,
        body:app.put_txt("step"),timestamp:app.put_txt("step 1"),..});
    check(kgame::talk_reply_id(app)<0,"intermediate tool step used as a final");
    app.messages.push(kgame::ChatMsg {id:77,session_id:41,kar_turn:11,kind:kgame::MsgKind.AssistantText,
        body:app.put_txt("done"),timestamp:app.put_txt("3s"),..});
    check(kgame::talk_reply_id(app)==77,"last tool continuation was lost");
    kgame::talk.waiting= -1;
    check(kgame::talk_stage_next(app) && kgame::ed_composer.text=="把船改成红色" &&
        !kgame::talk_stage_next(app),"head was staged twice");
    kgame::talk_dequeue();
    kgame::editor_set(kgame::ED_COMPOSER,"");
    check(kgame::talk_stage_next(app) && kgame::ed_composer.text=="再加两颗星","queue order");
    kgame::talk_dequeue();
    for scenario in 0..7 {
        busy_call(app);
        check(!commit(app,"保留我") && kgame::talk_queue.len==1,"expected a queued instruction");
        if scenario==0 { let _=kgame::talk_action(app,kgame::VOICE_MUTE,240); }
        if scenario==1 { app.sessions[0].permission=kgame::PermissionMode.PlanOnly; }
        if scenario==2 { app.agent_tools_enabled=false; }
        if scenario==3 { app.streams[0].kar_turn=12; }
        if scenario==4 { app.window_focused=false; }
        if scenario==5 { app.sessions[0].status=kgame::AgentStatus.NeedsYou; }
        if scenario==6 { app.streams.clear(); app.sessions[0].status=kgame::AgentStatus.Error; }
        if scenario>0 { let _=kgame::talk_tick(app,250); }
        check(kgame::talk_queue.len==0 && kgame::ed_composer.text=="保留我" && !kgame::talk.continuous &&
            !kgame::talk_listening() && kgame::talk.resume_at<0 && app.messages.len==0,
            "mute, permission change, replacement job, focus loss, approval or failure did not restore draft");
        app.sessions[0].permission=kgame::PermissionMode.FullAccess;
        app.agent_tools_enabled=true;
        app.window_focused=true;
    }
    busy_call(app);
    check(!commit(app,"第一条"),"queued owner");
    kgame::talk.phase=kgame::SPEECH_LISTENING;
    check(!commit(app,"第二条"),"queued owner second");
    kgame::bind_composer(app,42);
    app.active_tab_g0=32;
    kgame::editor_set(kgame::ED_COMPOSER,"another draft");
    let _=kgame::talk_tick(app,250);
    check(kgame::ed_composer.text=="another draft" && app.txt(app.sessions[0].draft)=="第一条\n第二条" &&
        kgame::talk_queue.len==0 && kgame::talk.owner<0,"queued voice leaked into another chat");
    app.active_tab_g0=31;
    kgame::bind_composer(app,41);
    app.sessions[0].draft=kgame::arena_empty();
    app.sessions[1].draft=kgame::arena_empty();
    busy_call(app);
    app.streams[0].kar_turn=12;
    check(kgame::talk_action(app,kgame::VOICE_CANCEL_REPLY,260) && app.streams.len==1 &&
        kgame::talk.waiting<0 && kgame::talk.muted,"stop interrupted a replacement job");
    busy_call(app);
    check(!commit(app,"/goal execute") && kgame::talk_queue.len==0 && kgame::ed_composer.text=="/goal execute",
        "a slash command reached the queue");
    for i in 0..kgame::TALK_QUEUE_LIMIT {
        if i==0 { busy_call(app); }
        kgame::talk.phase=kgame::SPEECH_LISTENING;
        check(!commit(app,"追加"),"overflow dispatched automatically");
    }
    check(kgame::talk.muted && kgame::talk_queue.len==0 &&
        kgame::ed_composer.text.len==("追加".len+1)*kgame::TALK_QUEUE_LIMIT-1,"queue overflow lost text");
    app.streams.clear();
    app.sessions[0].status=kgame::AgentStatus.Ready;
    kgame::out_line("PASS continuous voice FIFO, local interruption, approval and ownership guards, draft recovery");
}
fn steer_voice_tests(app:kgame::AppState&) {
    busy_call(app);
    let old=app.sessions[0];
    let endpoint=app.put_txt("fixture-codex");
    let thread=app.put_txt("thread");
    app.runtimes.push(kgame::DetectedRuntime {backend_id:7,available:true,bin_path:endpoint,
        cli_status:kgame::CliStatus.SignedIn,..});
    app.sessions[0].provider=kgame::ProviderKind.CodexCli;
    app.sessions[0].kar_thread_id=thread;
    kgame::talk.voice_backend=7;
    kgame::talk.voice_endpoint=endpoint;
    app.streams[0].backend=7;
    app.streams[0].thread_id=thread;
    // Only codex_queue runs. Nothing flushes or closes this inert descriptor.
    app.streams[0].codex=kgame::CodexConnection {active:true,fd:999999,stage:2,turn_id:app.put_txt("turn"),..};
    check(!commit(app,"加快速度") && kgame::talk_steer_step(app,250) && kgame::talk.steer.len>0 &&
        !kgame::talk_steer_step(app,270) && kgame::talk_queue.len==1,"unconfirmed steer was sent twice or lost");
    app.messages.push(kgame::ChatMsg {id:74,session_id:42,kar_turn:11,kind:kgame::MsgKind.UserPrompt,
        body:kgame::talk.steer,tool_offset:0,..});
    check(!kgame::talk_acked(app),"another chat confirmed the steer");
    app.messages.push(kgame::ChatMsg {id:75,session_id:41,kar_turn:11,kind:kgame::MsgKind.UserPrompt,
        body:kgame::talk.steer,tool_offset:0,..});
    app.streams[0].codex.steer_body=kgame::arena_empty();
    check(kgame::talk_steer_step(app,290) && kgame::talk_queue.len==0,"accepted steer remained queued");
    app.messages.clear();
    app.streams[0].codex.sent=app.streams[0].codex.pending.len;
    kgame::talk.phase=kgame::SPEECH_LISTENING;
    check(!commit(app,"调整跳跃") && kgame::talk_steer_step(app,300),"second steer");
    app.streams[0].codex.steer_body=kgame::arena_empty();
    check(kgame::talk_steer_step(app,320) && kgame::talk.muted && kgame::ed_composer.text=="调整跳跃" &&
        kgame::talk_queue.len==0 && !kgame::talk_steer_step(app,350),"unconfirmed steer retried or lost");
    kgame::stream_bytes.free_slice(app.streams[0].codex.pending.data);
    app.streams.clear();
    app.runtimes.clear();
    app.sessions[0]=old;
    app.sessions[0].status=kgame::AgentStatus.Ready;
    kgame::out_line("PASS same-turn voice steering, single acknowledgement and no retry after rejection");
}
fn send_tests(app:kgame::AppState&) {
    kgame::editor_set(kgame::ED_COMPOSER,"");
    listen(app,true);
    finish(app,true);
    check(kgame::talk_action(app,kgame::VOICE_SETTINGS,150) && !commit(app,"review") &&
        kgame::talk.settings && !kgame::talk.finish_send && kgame::ed_composer.text=="review" &&
        app.toast_text.len>0,"settings swallowed a voice send without offering the draft for review");
    kgame::editor_set(kgame::ED_COMPOSER,"  ");
    listen(app,false);
    finish(app,true);
    check(!commit(app,"  /multitask prompt") && kgame::ed_composer.text=="  /multitask prompt" &&
        !app.sessions[0].multitask,"spoken slash triggered a command");
    kgame::editor_set(kgame::ED_COMPOSER,"\t/di");
    listen(app,false);
    finish(app,true);
    check(!commit(app,"ff") && kgame::ed_composer.text=="\t/diff","preexisting slash executed");
    for call in [false,true] {
        kgame::editor_set(kgame::ED_COMPOSER,"");
        listen(app,call);
        finish(app,true);
        check(commit(app,"send this") && kgame::ed_composer.text=="send this" &&
            !kgame::talk.finish_send && !commit(app,"again"),"send not authorized exactly once");
        kgame::editor_set(kgame::ED_COMPOSER,"");
        listen(app,call);
        kgame::talk.finish_send=true;
        check(!commit(app,"early") && kgame::ed_composer.text=="early","unconfirmed send outside finishing phase");
        let model=app.provider_cfg.active_model;
        let endpoint=app.provider_cfg.ollama_url;
        for scenario in 0..6 {
            kgame::editor_set(kgame::ED_COMPOSER,"");
            listen(app,call);
            finish(app,true);
            if scenario==0 { app.provider_cfg.ollama_online=false; }
            if scenario==1 { app.provider_cfg.active_model=app.put_txt("other"); }
            if scenario==2 { app.provider_cfg.ollama_url=app.put_txt("changed"); }
            if scenario==3 { app.provider_cfg.active_backend=7; }
            if scenario==4 { app.sessions[0].multitask=true; }
            if scenario==5 { app.streams.push(kgame::LiveAiStream {session_id:41,msg_id:90,..}); }
            check(!commit(app,"keep me") && kgame::ed_composer.text=="keep me" &&
                !kgame::talk.finish_send,"unavailable, changed or busy target was allowed to send");
            app.provider_cfg.ollama_online=true;
            app.provider_cfg.active_model=model;
            app.provider_cfg.ollama_url=endpoint;
            app.provider_cfg.active_backend=5;
            app.sessions[0].multitask=false;
            app.streams.clear();
        }
    }
    kgame::out_line("PASS slash protection, explicit send intent and changed, unavailable or busy destinations");
}
fn voice_geometry(app:kgame::AppState&,call:bool,width:f32) {
    listen(app,call);
    kgame::heard.clear();
    app.reduced_motion=true;
    app.zh_locale=true;
    app.viewport_w=width;
    app.viewport_h=720;
    app.motion.now_ms=3100;
    kgame::talk.started=1100;
    kgame::talk.recording=100;
    var tree=kgpui::Tree {..};
    var state=kgpui::State {..};
    var els=kgpui::Elements {..};
    let th=kgame::dark_theme();
    for pass in 0..2 {
        kgame::reset_frame_uids();
        kgame::paint_clear();
        check(els.render_elements(tree,state,kgpui::Rect {0,0,width,720}) { u =>
            let root=u.child(-1,kgpui::div(1).size_full().flex_col().justify_end());
            kgame::build_composer(u,root,app,th,0,41,width,true,true,1,57,0);
            kgame::voice_options_menu(u,root,app,th);
        },"voice layout failed");
        let box=kgame::element_rect(tree,kgame::COMPOSER_BOX);
        let hint=kgame::element_rect(tree,kgame::VOICE_PREVIEW);
        check(hint.x==box.x+12 && hint.y==box.y+8 && hint.h==24,"voice placeholder left the first line");
        let meter=kgame::element_rect(tree,kgame::VOICE_WAVEFORM);
        let plus=kgame::element_rect(tree,kgame::COMPOSER_PLUS);
        check(meter.w>0 && plus.w==28 && els.element_action(tree,kgame::COMPOSER_PLUS)==kgame::DICTATE_MORE,
            "missing live meter or composer actions");
        if !call {
            let cancel=kgame::element_rect(tree,9830);
            let keep=kgame::element_rect(tree,9831);
            let send=kgame::element_rect(tree,9832);
            let stop=kgame::element_rect(tree,kgame::VOICE_STOP_GLYPH);
            check(stop.w==11.5 && stop.h==11.5 && els.element_action(tree,9831)==kgame::DICTATE_KEEP &&
                els.element_action(tree,9830)==kgame::DICTATE_DISCARD && els.element_action(tree,9832)==kgame::DICTATE_SEND,
                "dictation stop glyph or button actions changed");
            check(cancel.x>=meter.x+meter.w && keep.x-cancel.x==36 && send.x-keep.x==36 &&
                send.x+send.w==box.x+box.w-8 && send.w==28 && plus.x==box.x+8,
                "dictation control sizes or insets");
            break;
        }
        let panel=kgame::element_rect(tree,kgame::VOICE_PANEL);
        let settings=kgame::element_rect(tree,kgame::VOICE_SETTINGS_BUTTON);
        let end=kgame::element_rect(tree,9834);
        check(panel.w==box.w && panel.h==70 && box.y==panel.y+82 && (width<640 || panel.w==608) &&
            settings.w==32 && end.x-settings.x==80 && end.x+32==panel.x+panel.w-10 &&
            meter.x+meter.w<=settings.x-48,"voice panel spacing");
        if pass==0 {
            check(kgame::talk_action(app,kgame::VOICE_SETTINGS,3100),"open call settings while listening");
            kgame::talk.option_anchor=settings;
            kgame::talk.options.value=1;
        } else {
            let menu=kgame::element_rect(tree,kgame::VOICE_OPTIONS);
            check(menu.w==200 && menu.h==108 && menu.y+108==settings.y-4 &&
                kgame::element_rect(tree,9842).h==32,"voice settings dimensions");
            for i in 0..3 {
                let cmd=kgame::VOICE_MENU_VOICE+i;
                check(els.element_action(tree,9842+i)==cmd && kgame::talk_menu_action(app,cmd,3200) &&
                    kgame::talk.submenu==cmd && kgame::talk_menu_action(app,kgame::VOICE_MENU_BACK,3300) &&
                    kgame::talk.phase==kgame::SPEECH_LISTENING,"in-call menu unavailable or interrupted capture");
            }
        }
    }
}

fn voice_followup(app:kgame::AppState&,call:bool,width:f32) {
    kgame::editor_set(kgame::ED_COMPOSER,"前🙂后");
    check(kgame::ed_composer.select_range(2,1),"select follow-up insertion");
    listen(app,call);
    let revision=kgame::ed_composer.revision;
    app.viewport_w=width;
    app.viewport_h=720;
    app.reduced_motion=true;
    app.messages.push(kgame::ChatMsg {id:77,session_id:41,kind:kgame::MsgKind.AssistantText,..});
    var tree=kgpui::Tree {..};
    var state=kgpui::State {..};
    var els=kgpui::Elements {..};
    var ax=kgpui::Semantics {..};
    let th=kgame::dark_theme();
    for pass in 0..3 {
        if pass==1 { finish(app,true); }
        if pass==2 { check(kgame::ed_composer.compose("拼"),"start composition during recognition"); }
        kgame::reset_frame_uids();
        kgame::paint_clear();
        check(els.render_elements(tree,state,kgpui::Rect {0,0,width,720}) { u =>
            let root=u.child(-1,kgpui::div(1).size_full().flex_col().justify_end().accessible(kgpui::Role.Group));
            kgame::build_composer(u,root,app,th,0,41,width,false,false,0,46,0);
        },"voice follow-up layout");
        let box=kgame::element_rect(tree,kgame::COMPOSER_BOX);
        let field=kgame::element_rect(tree,kgame::VOICE_PREVIEW);
        let cancel=kgame::element_rect(tree,9830);
        check(field.w>0 && field.h>=24 && field.y==box.y+8 && field.y+field.h<=cancel.y &&
            cancel.w==28 && els.element_action(tree,9830)==kgame::DICTATE_DISCARD &&
            (kgame::element_rect(tree,9832).w>0)==(pass==0),"preview or cancel missing in a follow-up");
        if call { check(els.element_action(tree,9836)==kgame::VOICE_MUTE,"mute unavailable while finishing"); }
        check(els.describe_elements(tree,state,ax),"voice follow-up accessibility");
        var found=false;
        for node in ax.nodes {
            if node.id!=kgame::VOICE_PREVIEW { continue; }
            let want=if pass==2 { "前🙂后" } else { "前provisional后" };
            found=!node.focusable && ax.bytes[node.name..node.value]==want;
        }
        check(found && kgame::ed_composer.text=="前🙂后" && kgame::ed_composer.history.len==0 &&
            app.sessions[0].draft.len==0 && kgame::heard=="provisional","preview leaked into draft or IME");
        if pass<2 {
            check(kgame::ed_composer.revision==revision && kgame::ed_composer.selection.anchor==2 &&
                kgame::ed_composer.selection.cursor==1,"read-only preview changed the selected text");
        }
    }
    app.messages.clear();
    check(!commit(app,"late") && kgame::ed_composer.composing && kgame::ed_composer.text=="前🙂后",
        "late final displaced active IME");
    kgame::ed_composer.cancel_composition();
}

fn voice_ui_tests(app:kgame::AppState&) {
    let dark=kgame::dark_theme();
    check(kgame::voice_wave_ink(dark,true).ink.r==126 && kgame::voice_wave_ink(dark,false).ink.r==202,
        "call and dictation waveform contrast");
    check(kgame::talk_clock(2300,300)=="0:02" && kgame::talk_clock(65000,0)=="1:05","voice clock format");
    for w in [320,800] {
        voice_followup(app,false,w);
        voice_followup(app,true,w);
    }
    kgame::editor_set(kgame::ED_COMPOSER,"");
    for w in [320,800] {
        voice_geometry(app,true,w);
        voice_geometry(app,false,w);
    }
    app.window_focused=true;
    check(kgame::talk_action(app,kgame::DICTATE_MORE,3400) && !kgame::composer_menu.open &&
        !commit(app,"kept") && kgame::ed_composer.text=="kept" && kgame::composer_menu.open,
        "plus did not wait for the final draft before opening the menu");
    kgame::composer_menu_close(app);
    kgame::out_line("PASS in-call options, dictation controls, compact geometry and safe draft handoff");
}
fn main() {
    var app=kgame::AppState {..};
    setup(app);
    edit_tests(app);
    stale_tests(app);
    cancel_tests(app);
    focus_tests(app);
    send_tests(app);
    hands_free_tests(app);
    reply_tests(app);
    queued_voice_tests(app);
    steer_voice_tests(app);
    voice_ui_tests(app);
    kgame::talk_release();
    check(!kgame::speech_api.loaded && !kgame::voice_cached && app.messages.len==0 && app.streams.len==0,
        "voice regression must stay in memory");
}
