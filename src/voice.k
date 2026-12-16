namespace kgame;
import kgpui;
import kgpui.macos;
import gfx;
import std;
import math;

let DICTATE:i64=1900;
let DICTATE_DISCARD:i64=1901;
let DICTATE_KEEP:i64=1902;
let DICTATE_SEND:i64=1903;
let VOICE_OPEN:i64=1904;
let VOICE_START:i64=1905;
let VOICE_END:i64=1906;
let VOICE_MUTE:i64=1907;
let VOICE_SETTINGS:i64=1908;
let VOICE_TRANSCRIPT:i64=1909;
let VOICE_PRIVACY:i64=1910;
let VOICE_DISMISS:i64=1911;
let VOICE_RESUME:i64=1912;
let VOICE_REPLAY:i64=1913;
let VOICE_CANCEL_REPLY:i64=1914;
let VOICE_SETTINGS_CLOSE:i64=1915;
let VOICE_MENU_VOICE:i64=1916;
let VOICE_MENU_RATE:i64=1917;
let VOICE_MENU_LANG:i64=1918;
let VOICE_MENU_BACK:i64=1919;
let DICTATE_MORE:i64=1920;
let VOICE_WAVEFORM:i64=9820;
let VOICE_PANEL:i64=9821;
let VOICE_SETTINGS_BUTTON:i64=9822;
let VOICE_OPTIONS:i64=9823;
let VOICE_ERROR:i64=9824;
let VOICE_TRANSCRIPT_LIST:i64=9825;
let VOICE_PANEL_CTA:i64=9826;
let VOICE_PREVIEW:i64=9827;
let VOICE_STOP_GLYPH:i64=9828;

// One live recorder, one owner. Provisional speech never enters the editor,
// undo stack, saved drafts or provider before the user's decision.
struct TalkState {
    owner:i64= -1, worktree:i64= -1, revision:i64= -1,
    selection:kgpui::Selection, phase:i64=0, error:i64=0,
    call:bool=false, joined:bool=false, muted:bool=false, finish_send:bool=false,
    settings:bool=false, submenu:i64=0, menu_index:i64= -1, menu_page:i64=0, transcript:bool=false, reading:bool=false, read_pending:bool=false,
    panel_h:f32=0, reveal:bool=false, started:i64= -1, recording:i64= -1, pending:i64= -1, last_second:i64= -1,
    waiting:i64= -1, waiting_turn:i64= -1, first_message:i64= -1, last_reply:i64= -1,
    waiting_since:i64= -1, drain_reply:bool=false, steer:Span,
    push_key:bool=false, pressed:i64= -1, press_owner:i64= -1, long_press:bool=false, suppress_until:i64= -1,
    delay_call:i64= -1, option_anchor:kgpui::Rect, opened_at:i64= -1,
    wave:f32[160]=[0;160], head:i64=0, peak:f32=0, wave_at:i64= -1,
    voice_backend:i64= -1, voice_model:Span, voice_endpoint:Span, options:MenuMotion,
    voice_path:Span, voice_chat:Span, policy:TurnPolicy, tools:bool=true,
    finish_more:bool=false,
    continuous:bool=false, resume_at:i64= -1, changed_at:i64= -1,
    last_sound:i64= -1, last_buffer:i64= -1, empty_retries:i64=0,
}
var talk=TalkState {..};
struct TalkExit {
    owner:i64= -1, since:i64= -1, height:f32=0, joined:bool=false, model:Span,
}
var talk_exit=TalkExit {..};
fn talk_exit_progress(now:i64) -> f32 {
    if talk_exit.owner<0 { return 0; }
    1.0-cubic_progress((now-talk_exit.since)/150.0,0.165,0.84,0.44,1)
}
var heard:u8[>..]=[];
var speech_sample:u8[>..]=[];
var speech_levels:f32[>..]=[];
// Only confirmed final text enters this FIFO. Its head stays here until
// the original Codex turn acknowledges a steer or a new turn starts.
let TALK_QUEUE_LIMIT:i64=8;
var talk_queue:Span[>..]=[];

fn talk_listening() -> bool {
    talk.phase==SPEECH_PENDING || talk.phase==SPEECH_LISTENING || talk.phase==SPEECH_FINISHING
}
fn talk_current(app:AppState&) -> bool {
    talk.owner>=0 && talk.owner==app.composer_session && app.active_worktree_id==talk.worktree &&
    model_owner(app)==talk.owner && find_session_idx(app,talk.owner)>=0 && !task_review_open(app,talk.owner)
}
fn talk_input_locked() -> bool { talk_listening() || (talk.call && talk.joined && talk.waiting>=0) }
fn talk_matches_draft(app:AppState&) -> bool {
    talk_current(app) && ed_composer.revision==talk.revision && !ed_composer.composing &&
        ed_composer.selection.anchor==talk.selection.anchor && ed_composer.selection.cursor==talk.selection.cursor
}
fn talk_acked(app:AppState&) -> bool {
    if talk.steer.len==0 { return false; }
    var i=app.messages.len;
    while i>0 {
        i--;
        let m=app.messages[i];
        if m.id==talk.waiting { break; }
        if m.session_id==talk.owner && m.kar_turn==talk.waiting_turn && m.kind==MsgKind.UserPrompt &&
           m.tool_offset>=0 && m.body==talk.steer { return true; }
    }
    false
}
fn talk_dequeue() {
    if talk_queue.len>0 {
        for i in 1..talk_queue.len { talk_queue[i-1]=talk_queue[i]; }
        let _=talk_queue.pop();
    }
    talk.steer=arena_empty();
}
fn talk_restore_queue(app:AppState&,now:i64) {
    if talk_acked(app) { talk_dequeue(); }
    if talk_queue.len==0 { return; }
    let si=find_session_idx(app,talk.owner);
    if si<0 || app.sessions[si].worktree_id!=talk.worktree { return; }
    var saved:u8[>..]=[];
    for entry in talk_queue {
        if saved.len>0 { saved.push('\n'); }
        saved.append(app.txt(entry));
    }
    if app.composer_session==talk.owner && !ed_composer.composing {
        if ed_composer.text.len>0 { saved.push('\n'); }
        let _=ed_composer.select_range(0,0);
        let _=ed_composer.insert_text(saved);
    } else {
        if app.sessions[si].draft.len>0 { saved.push('\n'); saved.append(app.txt(app.sessions[si].draft)); }
        app.sessions[si].draft=app.put_txt(saved);
    }
    show_toast(app,if talk.steer.len>0 { tr(app.zh_locale,"引导尚未确认，已保留草稿，请核对后再发送","Steer unconfirmed. Check the draft before resending.") }
        else { tr(app.zh_locale,"未发送的语音指令已放回原会话草稿","Unsent voice instructions returned to the original draft.") },false,now);
    talk_queue.clear();
    talk.steer=arena_empty();
}
fn talk_release() {
    if talk_listening() { speech_cancel(); }
    voice_silence();
    heard.clear(); speech_sample.clear(); speech_levels.clear(); talk_queue.clear();
    talk=TalkState {..};
}
fn talk_close(app:AppState&,now:i64) {
    let focus=talk_current(app);
    talk_restore_queue(app,now);
    if focus && talk.call && !app.reduced_motion && talk.panel_h>0 {
        talk_exit=TalkExit {talk.owner,now,talk.panel_h,talk.joined,talk.voice_model};
    }
    talk_release();
    talk.delay_call=now+500;
    if focus { app.active_editor_id=ED_COMPOSER; app.pty_focused=false; }
}
fn talk_failure(app:AppState&,code:i64,now:i64) {
    if talk_listening() { speech_cancel(); }
    talk_restore_queue(app,now);
    talk.phase=SPEECH_IDLE;
    talk.continuous=false; talk.resume_at= -1;
    talk.error=code;
    talk.finish_send=false;
    talk.finish_more=false;
    talk.drain_reply=false;
    talk.recording= -1;
    talk.muted=true;
    talk.delay_call=now+500;
    heard.clear();
    app.active_editor_id=ED_COMPOSER;
}
fn talk_error_text(zh:bool,code:i64) -> const u8[:] {
    if code==SPEECH_DENIED { return tr(zh,"请在系统设置中允许语音识别","Allow Speech Recognition in System Settings"); }
    if code==SPEECH_MIC_DENIED { return tr(zh,"请在系统设置中允许麦克风访问","Allow microphone access in System Settings"); }
    if code==SPEECH_OFFLINE_UNAVAILABLE { return tr(zh,"本机不支持所选语言的离线识别","On-device recognition is unavailable for this language"); }
    if code==SPEECH_DICTATION_DISABLED { return tr(zh,"请在系统设置的“键盘”中开启听写","Enable Dictation in System Settings › Keyboard."); }
    if code==SPEECH_SERVICE_ERROR { return tr(zh,"本机语音识别服务中断，请重试","On-device speech recognition was interrupted. Try again."); }
    if code==SPEECH_AUDIO_ERROR { return tr(zh,"无法连接麦克风，请检查输入设备","Microphone unavailable. Check the input device."); }
    if code==SPEECH_TIMEOUT { return tr(zh,"语音识别超时，请重试","Speech recognition timed out. Try again."); }
    if code==SPEECH_FAILED { return tr(zh,"未识别到语音，请重试","No speech detected. Try again."); }
    if code== -8 { return tr(zh,"当前模型不可用，请先配置服务商","Set up the selected model before starting."); }
    if code== -9 { return tr(zh,"无法朗读，请检查系统音色","Cannot play speech. Check installed voices."); }
    tr(zh,"当前系统或应用包不支持设备端听写","On-device dictation unavailable on this system or build")
}
fn talk_access_settings() -> bool {
    if !macos::load_appkit() { return false; }
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    let key=if talk.error==SPEECH_MIC_DENIED { "Privacy_Microphone" } else { "Privacy_SpeechRecognition" };
    let url=macos::call(macos::cls("NSURL"),"URLWithString:",macos::string(str("x-apple.systempreferences:com.apple.preference.security?",key)));
    let ws=macos::get(macos::cls("NSWorkspace"),"sharedWorkspace");
    url!=0 && ws!=0 && macos::flag1(macos::system.msg,ws,macos::selector("openURL:"),url)!=0
}
fn talk_capture(app:AppState&,now:i64) {
    if !talk_current(app) || talk_listening() || ed_composer.composing { return; }
    if talk.reading { voice_silence(); talk.reading=false; }
    talk.revision=ed_composer.revision;
    talk.selection=ed_composer.selection;
    talk.pending=now;
    talk.drain_reply=false;
    talk.resume_at= -1; talk.changed_at= -1; talk.last_sound= -1; talk.last_buffer= -1;
    talk.recording= -1;
    talk.muted=false;
    talk.error=0;
    talk.finish_send=false;
    talk.finish_more=false;
    talk.wave=[0;160]; talk.peak=0; talk.head=0; talk.wave_at=now;
    heard.clear();
    app.active_editor_id=ED_NONE;
    app.text_drag.id=ED_NONE;
    let result=speech_start(if voice_uses_zh(app) { "zh-CN" } else { "en-US" });
    if result<0 { talk_failure(app,result,now); return; }
    talk.phase=result;
    if result==SPEECH_LISTENING { talk.recording=now; }
}
fn talk_begin(app:AppState&,call:bool,now:i64) -> bool {
    let sid=model_owner(app);
    let si=find_session_idx(app,sid);
    if sid<0 || si<0 || sid!=app.composer_session || task_review_open(app,sid) || talk_listening() ||
       ed_composer.composing || composer_menu.open || app.permission_menu_open || app.model_menu_open { return false; }
    if call && attachment_count(app,sid)>0 { return false; }
    if call && (talk.delay_call>now || ed_composer.text.len>0 || app.sessions[si].multitask ||
        app.sessions[si].canvas_pending || app.sessions[si].draft_mode==DraftMode.Goal) { return false; }
    let wait=talk.delay_call;
    talk_release();
    talk_exit=TalkExit {..};
    talk.owner=sid;
    talk.worktree=app.active_worktree_id;
    talk.policy=turn_policy(app.sessions[si]);
    talk.tools=app.agent_tools_enabled;
    talk.voice_chat=app.sessions[si].kar_chat_id;
    talk.voice_path=app.put_txt(str(active_worktree_dir(app)));
    talk.call=call;
    talk.opened_at=now;
    talk.delay_call=wait;
    let b=chat_backend(app,sid);
    if b>=0 && b<BACKEND_COUNT {
        talk.voice_backend=b;
        talk.voice_model=app.put_txt(str(menu_model(app,sid,b)));
        talk.voice_endpoint=app.put_txt(str(task_endpoint(app,b)));
    }
    if call {
        // First click opens the call panel. Access starts only through
        // its separate Start button, after the user sees the destination.
        talk.muted=true;
        if b<0 || b>=BACKEND_COUNT { talk_failure(app,-8,now); return true; }
    } else { talk_capture(app,now); }
    true
}
fn talk_target(app:AppState&) -> bool {
    if !talk_current(app) || ed_composer.composing { return false; }
    let si=find_session_idx(app,talk.owner);
    if si<0 || app.sessions[si].worktree_id!=talk.worktree || app.sessions[si].multitask ||
       app.sessions[si].archived || attachment_count(app,talk.owner)>0 ||
       turn_policy(app.sessions[si])!=talk.policy || app.agent_tools_enabled!=talk.tools ||
       (talk.voice_chat.len>0 && app.txt(talk.voice_chat)!=app.txt(app.sessions[si].kar_chat_id)) ||
       (talk.call && app.sessions[si].canvas_pending) ||
       (talk.voice_path.len>0 && app.txt(talk.voice_path)!=active_worktree_dir(app)) { return false; }
    let b=talk.voice_backend;
    b>=0 && b<BACKEND_COUNT && backend_is_ready(app,b) && chat_backend(app,talk.owner)==b &&
        str_eq(app.txt(talk.voice_model),menu_model(app,talk.owner,b)) &&
        str_eq(app.txt(talk.voice_endpoint),task_endpoint(app,b))
}
fn talk_can_submit(app:AppState&) -> bool {
    !session_running(app,talk.owner) && talk_target(app)
}
fn talk_same_job(app:AppState&,ji:i64) -> bool {
    if ji<0 || ji>=app.streams.len { return false; }
    let job=app.streams[ji];
    let si=find_session_idx(app,talk.owner);
    if si<0 || job.session_id!=talk.owner || job.kar_turn<=0 || job.msg_id<0 ||
       job.backend!=talk.voice_backend || job.policy!=talk.policy ||
       app.txt(job.model_name)!=app.txt(talk.voice_model) || app.txt(job.cwd_path)!=app.txt(talk.voice_path) ||
       app.txt(job.chat_id)!=app.txt(app.sessions[si].kar_chat_id) { return false; }
    // HTTP tool continuations use another message in the same reserved turn.
    talk.waiting<0 || (job.kar_turn==talk.waiting_turn && (job.msg_id==talk.waiting || job.backend<6))
}
fn talk_following(app:AppState&) -> bool {
    talk.waiting>=0 && talk_same_job(app,stream_index(app,talk.owner))
}
fn talk_request_finish(send:bool) {
    if talk.phase!=SPEECH_LISTENING { return; }
    talk.finish_send=send;
    speech_finish();
    talk.phase=SPEECH_FINISHING;
}
fn talk_delivery_open(app:AppState&) -> bool {
    !talk.settings && app.window_focused && !app.pty_focused &&
        (app.active_editor_id==ED_NONE || app.active_editor_id==ED_COMPOSER) &&
        app.top_view==TopView.Workspace && !app.palette_open && !app.create_modal_open &&
        !app.github_login_open && !app.file_view.open && !app.floating_terminal_open &&
        !composer_menu.open && !app.model_menu_open && !app.permission_menu_open &&
        !grok_pop_open() && !mention_menu.open && !slash_menu.open && app.remove_target<0 &&
        file_sheet.panel==0 && !app.apps_fullscreen && !app.web_edit_target
}
fn talk_needs_approval(app:AppState&) -> bool {
    let li=agent_loop_idx(app,talk.owner);
    if li>=0 && app.agent_loops[li].waiting_approval { return true; }
    let si=find_session_idx(app,talk.owner);
    si>=0 && app.sessions[si].status==AgentStatus.NeedsYou
}
// A started call can finish one utterance on a pause. Plain dictation
// still needs an explicit Send. Never include text typed before a voice turn.
fn talk_hands_free(app:AppState&) -> bool {
    talk.call && talk.joined && talk.continuous && talk_delivery_open(app) &&
        ed_composer.text.len==0 && talk_target(app) && !talk_needs_approval(app) &&
        (!session_running(app,talk.owner) || talk_following(app))
}
fn talk_quiet(now:i64) -> bool {
    talk.phase==SPEECH_LISTENING && talk.changed_at>=0 && now-talk.changed_at>=1400 &&
        talk.last_buffer>=talk.changed_at && now-talk.last_buffer<800 &&
        (talk.last_sound<0 || now-talk.last_sound>=900) && trim_slice(heard).len>0
}
// A local interruption is deliberately a complete, short utterance.
// Never interpret provisional speech, ordinary dictation or a substring.
fn talk_stop_phrase(raw:const u8[:]) -> bool {
    let text=trim_slice(raw);
    if text.len==0 || text.len>32 { return false; }
    var n=text.len;
    for mark in ["。","！",".","!"] {
        if n>=mark.len && text[n-mark.len..n]==mark { n-=mark.len; break; }
    }
    var normalized:u8[>..]=[];
    for c in trim_slice(text[..n]) { normalized.push(if c>='A' && c<='Z' { c|32 } else { c }); }
    normalized=="停止当前任务" || normalized=="停止执行" ||
        normalized=="stop current task" || normalized=="stop the current task"
}

fn talk_pause(app:AppState&,now:i64) {
    if talk_listening() { speech_cancel(); }
    talk.phase=SPEECH_IDLE; talk.muted=true; talk.continuous=false;
    talk.resume_at= -1; talk.recording= -1; talk.drain_reply=false;
    talk.finish_send=false; talk.finish_more=false;
    heard.clear();
    talk_restore_queue(app,now);
    if talk_current(app) && app.active_editor_id==ED_NONE { app.active_editor_id=ED_COMPOSER; }
}
// Require the final recognition result and a matching owner. No slash commands.
fn talk_commit(app:AppState&,text:const u8[:],now:i64) -> bool {
    if talk.phase!=SPEECH_LISTENING && talk.phase!=SPEECH_FINISHING { return false; }
    let final=trim_slice(text);
    if !talk_matches_draft(app) {
        talk_close(app,now); return false;
    }
    let more=talk.finish_more && talk.phase==SPEECH_FINISHING;
    if final.len==0 && !more { talk_failure(app,SPEECH_FAILED,now); return false; }
    // A pause requests a final transcript, never unconditional delivery.
    // Recheck hands-free eligibility before inserting the recognized text.
    let natural=talk_hands_free(app);
    let foreground=talk_delivery_open(app);
    let requested=talk.phase==SPEECH_FINISHING && talk.finish_send;
    if natural && !more && talk_stop_phrase(final) {
        if talk.waiting>=0 { let _=talk_action(app,VOICE_CANCEL_REPLY,now); }
        else {
            talk_pause(app,now);
            show_toast(app,tr(app.zh_locale,"当前会话没有运行中的任务","No running task in this chat."),false,now);
        }
        return false;
    }
    if !more && talk.call && talk.joined && talk.waiting>=0 && (natural || requested) &&
       foreground && ed_composer.text.len==0 && talk_target(app) && !talk_needs_approval(app) &&
       (!session_running(app,talk.owner) || talk_following(app)) && final.len>0 && final[0]!='/' {
        talk_queue.push(app.put_txt(str(final)));
        talk.phase=SPEECH_IDLE; talk.recording= -1; talk.finish_send=false; talk.drain_reply=false;
        heard.clear();
        if talk_queue.len>=TALK_QUEUE_LIMIT || !talk.continuous {
            talk_pause(app,now);
        } else {
            talk.resume_at=now+180;
            talk.reveal=true;
        }
        return false;
    }
    if final.len>0 && !ed_composer.insert_text(final) { talk_failure(app,SPEECH_FAILED,now); return false; }
    let clean=trim_slice(ed_composer.text);
    let send=!more && foreground && (natural || requested) && talk.waiting<0 &&
        clean.len>0 && clean[0]!='/' && talk_can_submit(app) && !talk_needs_approval(app);
    if !send { talk.continuous=false; }
    if (natural || talk.finish_send) && !send {
        show_toast(app,tr(app.zh_locale,"已保留文字，请检查后手动发送","Text kept. Review it before sending."),false,now);
    }
    talk.phase=SPEECH_IDLE;
    talk.finish_send=false;
    talk.finish_more=false;
    talk.drain_reply=false;
    talk.recording= -1;
    talk.delay_call=now+500;
    // The button reflects whether the mic will reopen after the reply.
    talk.muted=!talk.continuous;
    if !send { talk_restore_queue(app,now); }
    if foreground { app.active_editor_id=ED_COMPOSER; }
    heard.clear();
    if !talk.call { talk_close(app,now); }
    if more && app.window_focused && !composer_menu.open && !talk.settings {
        let _=composer_menu_dispatch(app,ACT_COMPOSER_MENU,now);
    }
    send
}
fn talk_sent(app:AppState&) {
    if !talk.call || !talk.joined || !talk_current(app) { return; }
    let ji=stream_index(app,talk.owner);
    if ji<0 { return; }
    if talk.voice_chat.len==0 { talk.voice_chat=app.streams[ji].chat_id; }
    talk.waiting=app.streams[ji].msg_id;
    talk.waiting_turn=app.streams[ji].kar_turn;
    talk.waiting_since= -1;
    talk.reveal=true;
    if talk.first_message<0 {
        for i in app.messages.len {
            let m=app.messages[i];
            if m.id==talk.waiting && i>0 {
                var j=i;
                while j>0 {
                    j--;
                    if app.messages[j].session_id==talk.owner && app.messages[j].kind==MsgKind.UserPrompt {
                        talk.first_message=app.messages[j].id; break;
                    }
                }
            }
        }
    }
}
// The existing Codex transport validates the thread, turn, policy and
// request size. A failed or ambiguous acknowledgement is never retried.
fn talk_steer_step(app:AppState&,now:i64) -> bool {
    if talk_queue.len==0 { return false; }
    let ji=stream_index(app,talk.owner);
    if talk.steer.len>0 {
        if talk_acked(app) { talk_dequeue(); return true; }
        if !talk_following(app) || app.streams[ji].codex.steer_body!=talk.steer || app.streams[ji].codex.steer_warned {
            talk_pause(app,now); return true;
        }
        return false;
    }
    if !talk_hands_free(app) || !talk_following(app) || !codex_steer_ready(app,talk.owner) { return false; }
    let text=str(app.txt(talk_queue[0]));
    if !codex_steer(app,talk.owner,text,now) { return false; }
    talk.steer=app.streams[ji].codex.steer_body;
    true
}
fn talk_submit(app:AppState&,now:i64,queued:bool) {
    let _=handle_action(app,ACT_SEND_CHAT,now);
    if !talk.call { return; }
    if talk.waiting<0 {
        if queued && talk_queue.len>0 && ed_composer.text==app.txt(talk_queue[0]) { editor_set(ED_COMPOSER,""); }
        talk_pause(app,now);
        return;
    }
    if queued { talk_dequeue(); }
    if talk.continuous { talk.resume_at=now+180; }
}
fn talk_stage_next(app:AppState&) -> bool {
    if talk_queue.len==0 || talk.steer.len>0 || talk.waiting>=0 || talk_listening() || talk.reading ||
       !talk_hands_free(app) || !talk_can_submit(app) { return false; }
    let text=trim_slice(app.txt(talk_queue[0]));
    text.len>0 && text[0]!='/' && ed_composer.insert_text(text)
}
fn talk_reply_id(app:AppState&) -> i64 {
    let si=find_session_idx(app,talk.owner);
    if si<0 || app.sessions[si].status!=AgentStatus.Ready { return -1; }
    var i=app.messages.len;
    while i>0 {
        i--;
        let m=app.messages[i];
        if m.session_id!=talk.owner || m.kind!=MsgKind.AssistantText { continue; }
        if m.id!=talk.waiting && (talk.waiting_turn<=0 || m.kar_turn!=talk.waiting_turn) { return -1; }
        let stamp=app.txt(m.timestamp);
        if m.body.len==0 || stamp=="stopped" || stamp=="error" || stamp=="streaming" || str_starts_with(stamp,"step ") { return -1; }
        return m.id;
    }
    -1
}
fn talk_read(app:AppState&,mid:i64,now:i64) {
    if !talk_current(app) || mid<0 || talk_listening() { return; }
    for m in app.messages {
        if m.id!=mid || m.session_id!=talk.owner || m.kind!=MsgKind.AssistantText || m.body.len==0 { continue; }
        if str_eq(app.txt(m.timestamp),"stopped") || str_eq(app.txt(m.timestamp),"error") { return; }
        talk.last_reply=mid;
        talk.reading=voice_say(app.txt(m.body),voice_uses_zh(app),app.chat.voice,voice_speed(app));
        talk.read_pending=talk.reading;
        if !talk.reading { talk_failure(app,-9,now); }
        return;
    }
}
fn talk_action(app:AppState&,act:i64,now:i64) -> bool {
    if act==VOICE_OPEN && talk.call { return false; }
    if act==VOICE_OPEN { return talk_begin(app,true,now); }
    if act==DICTATE {
        if talk.long_press || talk.suppress_until>now { return false; }
        if talk.call { return false; }
        if talk.phase==SPEECH_LISTENING { talk_request_finish(false); return true; }
        return talk_begin(app,false,now);
    }
    if !talk_current(app) { return false; }
    if act==VOICE_END { talk_close(app,now); return true; }
    if act==VOICE_PRIVACY && (talk.error==SPEECH_MIC_DENIED || talk.error==SPEECH_DENIED) {
        if !talk_access_settings() { show_toast(app,tr(app.zh_locale,"无法打开系统设置","Cannot open System Settings"),true,now); }
        return true;
    }
    if act==VOICE_DISMISS {
        talk.error=0;
        if !talk.call { talk_close(app,now); }
        return true;
    }
    if act==DICTATE_DISCARD {
        if talk.call {
            talk_pause(app,now);
        } else { talk_close(app,now); }
        return true;
    }
    if act==DICTATE_KEEP || act==DICTATE_SEND || act==DICTATE_MORE {
        if talk.phase!=SPEECH_LISTENING { return false; }
        if act!=DICTATE_SEND { talk.continuous=false; }
        talk.finish_more=act==DICTATE_MORE;
        talk_request_finish(act==DICTATE_SEND); return true;
    }
    if !talk.call { return false; }
    if act==VOICE_SETTINGS || act==VOICE_TRANSCRIPT || act==VOICE_SETTINGS_CLOSE {
        if act==VOICE_TRANSCRIPT { talk.transcript=!talk.transcript; talk.reveal=talk.transcript; }
        talk.settings=act==VOICE_SETTINGS && !talk.settings;
        talk.submenu=0; talk.menu_index= -1; talk.menu_page=0;
        return true;
    }
    if act==VOICE_REPLAY {
        if talk_listening() || talk.waiting>=0 { return false; }
        if talk.reading {
            voice_silence(); talk.reading=false;
            if talk_hands_free(app) { talk.resume_at=now+350; }
        } else {
            talk.continuous=false; talk.resume_at= -1; talk.muted=true;
            talk_read(app,talk.last_reply,now);
        }
        return true;
    }
    if act==VOICE_CANCEL_REPLY && talk.waiting>=0 {
        let li=agent_loop_idx(app,talk.owner);
        let pending=li>=0 && app.agent_loops[li].waiting_approval &&
            app.agent_loops[li].kar_turn==talk.waiting_turn && app.agent_loops[li].policy==talk.policy;
        let stop=talk_following(app) || (pending && stream_index(app,talk.owner)<0);
        talk_pause(app,now);
        if stop { stop_live_ai_stream(app,talk.owner,now); }
        talk.waiting= -1; talk.waiting_turn= -1;
        if !stop { show_toast(app,tr(app.zh_locale,"原任务已结束","The original task has already ended."),false,now); }
        return true;
    }
    if act==VOICE_MUTE && !talk_listening() && (talk.waiting>=0 || talk.reading) {
        // Do not capture the response itself. Recheck the destination,
        // focus and draft before opening the microphone after playback.
        if !talk.muted { talk_pause(app,now); return true; }
        if !talk_delivery_open(app) || !talk_target(app) || talk_needs_approval(app) || ed_composer.text.len>0 { return false; }
        talk.continuous=true; talk.muted=false;
        if talk_following(app) { talk.resume_at=now+180; }
        return true;
    }
    if act==VOICE_MUTE && (talk_listening() || talk.resume_at>=0) {
        talk.continuous=false; talk.resume_at= -1;
        talk.finish_send=false;
        talk.muted=true;
        if !talk_listening() || heard.len==0 || talk.phase==SPEECH_PENDING { talk_pause(app,now); return true; }
        talk_request_finish(false); return true;
    }
    if act==VOICE_START || act==VOICE_RESUME || act==VOICE_MUTE {
        if talk.waiting>=0 || talk_listening() { return false; }
        if talk_needs_approval(app) {
            show_toast(app,tr(app.zh_locale,"请先在会话中处理授权请求","Review the approval request in this chat first."),false,now);
            return true;
        }
        let running=session_running(app,talk.owner);
        if !talk_target(app) || (running && !talk_same_job(app,stream_index(app,talk.owner))) {
            talk_failure(app,-8,now); return true;
        }
        if !talk.joined { talk.started=now; talk.joined=true; }
        if running { talk_sent(app); }
        talk.continuous=ed_composer.text.len==0;
        talk.empty_retries=0;
        talk_capture(app,now);
        return true;
    }
    false
}
fn talk_wave(now:i64,level:f32) {
    talk.peak=max(talk.peak,clamp(level,0.0,1.0));
    if now-talk.wave_at<42 { return; }
    talk.wave[talk.head]=talk.peak;
    talk.head=(talk.head+1)%160;
    talk.wave_at=now;
    talk.peak=0;
}
fn talk_tick(app:AppState&,now:i64) -> bool {
    if talk.pressed>=0 && !talk.long_press && !talk.call && now-talk.pressed>=250 {
        if talk.press_owner!=model_owner(app) || !app.window_focused { talk.pressed= -1; return false; }
        let down=talk.pressed;
        if talk_begin(app,false,now) {
            talk.long_press=true; talk.pressed=down;
            return true;
        }
        talk.pressed= -1;
    }
    if talk_exit.owner>=0 {
        if app.reduced_motion || model_owner(app)!=talk_exit.owner || now-talk_exit.since>=150 { talk_exit=TalkExit {..}; }
        return true;
    }
    if talk.owner<0 { return false; }
    if !talk_current(app) { talk_close(app,now); return true; }
    if talk.call && talk.joined && talk.waiting>=0 && session_running(app,talk.owner) {
        if talk_needs_approval(app) {
            if talk.continuous || talk_listening() || talk_queue.len>0 {
                talk_pause(app,now);
                show_toast(app,tr(app.zh_locale,"语音已暂停，请手动确认授权","Voice paused. Review the approval in chat."),false,now);
                return true;
            }
        } else if !talk_following(app) {
            talk_close(app,now); return true;
        }
    }
    if talk.call && talk.joined && !talk_target(app) && !ed_composer.composing {
        talk_close(app,now);
        return true;
    }
    if talk.continuous && !talk_delivery_open(app) && talk.phase!=SPEECH_PENDING {
        if talk.waiting>=0 || talk_queue.len>0 { talk_pause(app,now); return true; }
        talk.continuous=false; talk.resume_at= -1;
        talk.finish_send=false;
        if !talk_listening() { talk.muted=true; }
    }
    if (!app.window_focused || app.top_view!=TopView.Workspace) && talk_listening() {
        // macOS permission sheets temporarily own focus. Do not start the
        // engine while the user is in a different window.
        if talk.phase==SPEECH_PENDING && now-talk.pending<120000 { return false; }
        return talk_action(app,DICTATE_DISCARD,now);
    }
    let old=talk.options.value;
    var dirty=menu_step(talk.options,talk.settings,now,app.reduced_motion);
    if old!=talk.options.value { dirty=true; }
    if talk_queue.len>0 && talk_steer_step(app,now) { dirty=true; }
    if talk.waiting>=0 && !session_running(app,talk.owner) {
        let mid=talk_reply_id(app);
        if mid<0 || !talk_delivery_open(app) || !talk_target(app) {
            talk_pause(app,now); talk.waiting= -1; talk.waiting_turn= -1;
            return true;
        }
        if talk_listening() {
            // Do not clip speech already in progress or let the microphone
            // hear the assistant. Drain a quiet input before starting TTS.
            if talk.waiting_since<0 { talk.waiting_since=now; }
            if talk.phase==SPEECH_LISTENING && heard.len==0 && now-talk.waiting_since>=700 &&
               (talk.last_sound<0 || now-talk.last_sound>=900) {
                talk.drain_reply=true;
                talk_request_finish(false);
            }
        } else {
            talk.waiting= -1; talk.waiting_turn= -1; talk.resume_at= -1;
            talk.reveal=true;
            if talk_queue.len>0 {
                if talk_stage_next(app) { talk_submit(app,now,true); }
                else { talk_pause(app,now); }
                return true;
            }
            talk_read(app,mid,now);
            if !talk.reading { talk.muted=true; talk.continuous=false; }
            dirty=true;
        }
    }
    if talk.reading {
        if !talk.read_pending && !voice_speaking() {
            voice_silence(); talk.reading=false; dirty=true;
            if talk_hands_free(app) { talk.resume_at=now+350; }
            else { talk.muted=true; talk.continuous=false; }
        }
        talk.read_pending=false;
    }
    if talk.resume_at>=0 && now>=talk.resume_at {
        talk.resume_at= -1;
        if talk_hands_free(app) && !talk.reading && !talk_listening() {
            talk_capture(app,now);
            return true;
        }
        talk.continuous=false; talk.muted=true;
    }
    if talk_listening() {
        let phase=speech_poll(speech_sample,speech_levels);
        if phase==SPEECH_FAILED && talk.drain_reply && heard.len==0 {
            talk.phase=SPEECH_IDLE; talk.drain_reply=false; talk.recording= -1;
            return true;
        }
        if phase==SPEECH_FAILED && talk.finish_more && talk.phase==SPEECH_FINISHING && heard.len==0 {
            let _=talk_commit(app,"",now);
            return true;
        }
        if phase==SPEECH_DONE {
            let final=str(speech_sample);
            if talk_commit(app,final,now) { talk_submit(app,now,false); }
            return true;
        }
        if phase<0 || phase==SPEECH_IDLE {
            // The recognizer ends an idle segment even while audio flows.
            // Re-arm a started foreground call, never a muted or failed input.
            if phase==SPEECH_FAILED && talk.phase==SPEECH_LISTENING && heard.len==0 &&
               talk.last_buffer>=0 && now-talk.last_buffer<1200 && talk.recording>=0 &&
               now-talk.recording>=3000 && talk.empty_retries<2 && talk_hands_free(app) {
                talk.phase=SPEECH_IDLE; talk.resume_at=now+350; talk.empty_retries++;
                return true;
            }
            let missing_audio=(phase==SPEECH_FAILED || phase==SPEECH_IDLE || phase==SPEECH_TIMEOUT) &&
                talk.phase==SPEECH_LISTENING && talk.recording>=0 &&
                now-talk.recording>=3500 && talk.last_buffer<0 && heard.len==0;
            talk_failure(app,if missing_audio { SPEECH_AUDIO_ERROR } else if phase<0 { phase } else { SPEECH_FAILED },now);
            return true;
        }
        if phase==SPEECH_LISTENING && talk.recording<0 { talk.recording=now; }
        if phase!=talk.phase || !str_eq(heard,speech_sample) { dirty=true; }
        talk.phase=phase;
        if !str_eq(heard,speech_sample) {
            heard.clear(); heard.append(speech_sample);
            talk.changed_at=now; talk.empty_retries=0;
        }
        let wave_at=talk.wave_at;
        for level in speech_levels {
            talk.last_buffer=now;
            if level>=0.18 { talk.last_sound=now; }
            talk_wave(now,level);
        }
        if talk_quiet(now) && talk_hands_free(app) && talk_matches_draft(app) {
            talk_request_finish(false);
            return true;
        }
        if wave_at!=talk.wave_at || (!app.reduced_motion && talk.recording>=0) { dirty=true; }
        if talk.phase==SPEECH_PENDING && now-talk.pending<360 { dirty=true; }
    }
    if now/1000!=talk.last_second && (talk.joined || talk_listening()) {
        talk.last_second=now/1000;
        dirty=true;
    }
    dirty || (talk.call && now-talk.opened_at<170)
}

// Release can arrive after the toolbar has already switched to a meter.
// Use the original owner and swallow the click the OS emits on button-up.
fn talk_button(app:AppState&,down:bool,captured:i64,now:i64) -> bool {
    if down {
        if captured==COMPOSER_MIC+app.focused_group && !talk.call && !talk_listening() && app.window_focused {
            talk.pressed=now;
            talk.press_owner=model_owner(app);
            talk.long_press=false;
        }
        return false;
    }
    if talk.pressed<0 { return false; }
    talk.pressed= -1;
    if !talk.long_press { return false; }
    talk.long_press=false;
    if talk.phase==SPEECH_PENDING {
        let _=talk_action(app,DICTATE_DISCARD,now);
    } else if talk.phase==SPEECH_LISTENING {
        talk_request_finish(false);
    }
    talk.suppress_until=now+500;
    true
}
fn talk_key(app:AppState&,e:gfx::Event,now:i64) -> bool {
    if e.kind!=gfx::EVENT_KEY { return false; }
    if talk.settings { return talk_menu_key(app,e,now); }
    let m=e.scancode==gfx::scancode("M");
    if !e.down {
        if m && talk.push_key {
            talk.push_key=false;
            if talk.phase==SPEECH_PENDING { return talk_action(app,DICTATE_DISCARD,now); }
            if talk.phase==SPEECH_LISTENING { talk_request_finish(false); }
            return true;
        }
        return false;
    }
    if e.repeat { return false; }
    if e.scancode==gfx::scancode("Escape") {
        if talk.phase==SPEECH_PENDING || talk.phase==SPEECH_FINISHING { return talk_action(app,DICTATE_DISCARD,now); }
        if talk.phase==SPEECH_LISTENING { return talk_action(app,DICTATE_KEEP,now); }
        if talk.call { return talk_action(app,VOICE_END,now); }
        if talk.error<0 { return talk_action(app,VOICE_DISMISS,now); }
    }
    if talk.call || !app.window_focused || app.pty_focused ||
        (!talk_listening() && app.active_editor_id!=ED_COMPOSER) { return false; }
    let mods=e.mods & (gfx::MOD_CTRL | gfx::MOD_ALT | gfx::MOD_GUI | gfx::MOD_SHIFT);
    if m && mods==gfx::MOD_CTRL && !talk_listening() {
        if !talk_begin(app,false,now) { return false; }
        talk.push_key=talk_listening();
        return true;
    }
    if e.scancode==gfx::scancode("Space") && mods==(gfx::MOD_GUI | gfx::MOD_SHIFT) {
        return talk_action(app,DICTATE,now);
    }
    false
}

fn talk_menu_size(app:AppState&) -> i64 {
    if talk.submenu==VOICE_MENU_RATE { return 4; }
    if talk.submenu==VOICE_MENU_VOICE { return 1+clamp(voice_names(voice_uses_zh(app))-talk.menu_page*VOICE_PAGE_SIZE,0,VOICE_PAGE_SIZE); }
    3
}
fn talk_menu_item(i:i64) -> i64 {
    if talk.submenu==VOICE_MENU_VOICE { return if i==0 { ACT_VOICE_DEFAULT } else { ACT_VOICE_ROW+i-1 }; }
    if talk.submenu==VOICE_MENU_RATE { return ACT_VOICE_SPEED+i; }
    if talk.submenu==VOICE_MENU_LANG { return ACT_VOICE_LANG+i; }
    VOICE_MENU_VOICE+i
}
fn talk_menu_action(app:AppState&,act:i64,now:i64) -> bool {
    if !talk.settings || !talk_current(app) { return false; }
    if act==VOICE_SETTINGS_CLOSE || act==ACT_CLOSE_MODALS || act==ACT_CLOSE_POPOVERS {
        return talk_action(app,VOICE_SETTINGS_CLOSE,now);
    }
    if talk.submenu==0 {
        if act<VOICE_MENU_VOICE || act>VOICE_MENU_LANG { return false; }
        talk.submenu=act;
        talk.menu_page=max(0,app.chat.voice)/VOICE_PAGE_SIZE;
        talk.menu_index=if act==VOICE_MENU_RATE { app.chat.speed } else if act==VOICE_MENU_LANG { app.chat.language }
            else if app.chat.voice<0 { 0 } else { app.chat.voice%VOICE_PAGE_SIZE+1 };
        return true;
    }
    if talk.submenu==VOICE_MENU_VOICE && (act==ACT_VOICE_PAGE_BACK || act==ACT_VOICE_PAGE_NEXT) {
        let next=talk.menu_page+(if act==ACT_VOICE_PAGE_BACK { -1 } else { 1 });
        if next<0 || next*VOICE_PAGE_SIZE>=voice_names(voice_uses_zh(app)) { return false; }
        talk.menu_page=next; talk.menu_index=1;
        return true;
    }
    if act!=VOICE_MENU_BACK {
        var valid=false;
        for i in talk_menu_size(app) { if talk_menu_item(i)==act { valid=true; break; } }
        if !valid { return false; }
        if talk.submenu==VOICE_MENU_VOICE {
            app.chat.page=talk.menu_page;
            app.chat.picker=true;
        }
        let zh=voice_uses_zh(app);
        if !chat_preference_action(app,act,now) { app.chat.picker=false; return false; }
        // Keep the running recognizer and its provisional draft intact.
        if talk_listening() && zh!=voice_uses_zh(app) {
            show_toast(app,tr(app.zh_locale,"下次使用麦克风时切换识别语言","Recognition language changes on the next recording."),false,now);
        }
    }
    talk.menu_index=talk.submenu-VOICE_MENU_VOICE;
    talk.submenu=0;
    true
}
fn talk_menu_key(app:AppState&,e:gfx::Event,now:i64) -> bool {
    if !e.down { return false; }
    let sc=e.scancode;
    if sc==gfx::scancode("Escape") || (sc==gfx::scancode("Left") && talk.submenu!=0) {
        return talk_menu_action(app,if talk.submenu!=0 { VOICE_MENU_BACK } else { VOICE_SETTINGS_CLOSE },now);
    }
    if sc==gfx::scancode("Up") || sc==gfx::scancode("Down") {
        let n=talk_menu_size(app);
        let up=sc==gfx::scancode("Up");
        talk.menu_index=if talk.menu_index<0 { if up { n-1 } else { 0 } }
            else { (talk.menu_index+n+(if up { -1 } else { 1 }))%n };
        return true;
    }
    if talk.submenu==VOICE_MENU_VOICE && (sc==gfx::scancode("PageDown") || sc==gfx::scancode("PageUp")) {
        return talk_menu_action(app,if sc==gfx::scancode("PageUp") { ACT_VOICE_PAGE_BACK } else { ACT_VOICE_PAGE_NEXT },now);
    }
    if !e.repeat && (sc==gfx::scancode("Return") || (sc==gfx::scancode("Right") && talk.submenu==0)) {
        return talk_menu_action(app,talk_menu_item(max(0,talk.menu_index)),now);
    }
    false
}
