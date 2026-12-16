import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import os;
import net;
import kgame from "..";
import grok_login_fixture;
import messages_cli_fixture;
import codex_stream_fixture;
import chat_git_fixture;

fn assert_true(cond: bool, msg: const u8[:]) {
    if !cond { abort(msg); }
}

fn test_local_context() {
    let root=str("/tmp/kgame-context-",getpid(),"-",time_ns());
    let repo=str(root,"/repo");
    let text=str(repo,"/local note.txt");
    let outside=str(root,"/outside.txt");
    var out:u8[>..]=[];
    var err:u8[>..]=[];
    assert_true(make_dir(root) && make_dir(repo),"context fixture");
    defer { let _=kgame::run_cmd_sync(["/bin/rm","-rf",root],"",out,err,2000); }
    assert_true(kgame::run_cmd_sync(["/usr/bin/git","init","-b","main"],repo,out,err,3000)==0,"context git");
    assert_true(write_file(text,"private-preview") && write_file(outside,"private-outside"),"context files");
    assert_true(kgame::run_cmd_sync(["/usr/bin/git","add","local note.txt"],repo,out,err,3000)==0,"stage fixture");
    var app=kgame::AppState {..};
    app.sessions.push(kgame::SessionInfo {id:101,worktree_id:11,..});
    for cmd in ["/read local note.txt","/grep private-preview","/diff","/sh printf private-shell"] {
        app.messages.push(kgame::ChatMsg {session_id:101,kind:kgame::MsgKind.UserPrompt,body:app.put_txt(cmd),..});
        assert_true(kgame::try_handle_slash_tool(app,101,cmd,repo,1),"local command unhandled");
        let msg=app.messages[app.messages.len-1];
        let expected=if cmd=="/diff" { "local note.txt" } else if cmd=="/sh printf private-shell" { "private-shell" } else { "private-preview" };
        assert_true(msg.kind==kgame::MsgKind.AssistantText && msg.kar_turn==0 &&
            kgame::str_contains_ci(app.txt(msg.body),expected),"tool preview missing from local transcript");
    }
    app.messages.push(kgame::ChatMsg {session_id:101,kar_turn:1,kind:kgame::MsgKind.UserPrompt,body:app.put_txt("previous-question"),..});
    app.messages.push(kgame::ChatMsg {session_id:101,kar_turn:1,kind:kgame::MsgKind.AssistantText,body:app.put_txt("previous-answer"),..});
    app.messages.push(kgame::ChatMsg {session_id:101,kar_turn:2,kind:kgame::MsgKind.UserPrompt,body:app.put_txt("current-task"),..});
    app.messages.push(kgame::ChatMsg {session_id:101,kar_turn:2,kind:kgame::MsgKind.ToolRow,body:app.put_txt("private-tool"),..});
    for status in ["streaming","error","stopped"] {
        app.messages.push(kgame::ChatMsg {session_id:101,kar_turn:2,kind:kgame::MsgKind.AssistantText,
            body:app.put_txt("private-failed"),timestamp:app.put_txt(status),..});
    }
    for b in 0..6 {
        var payload:u8[>..]=[];
        kgame::build_chat_payload(app,b,101,"fixture",repo,payload);
        for word in ["private-preview","local note.txt","private-shell","private-failed","private-tool","/read ","/grep ","/diff","/sh "] {
            assert_true(!kgame::str_contains_ci(payload,word),str("private local data in provider ",b));
        }
        for word in ["previous-question","previous-answer","current-task"] {
            assert_true(kgame::str_contains_ci(payload,word),str("missing conversation in provider ",b));
        }
    }
    kgame::out_line("PASS local commands and previews excluded from all six HTTP payloads, including follow-up turns");

    var preview:u8[>..]=[];
    assert_true(kgame::read_tool_preview(repo,text,preview)==15 && preview=="private-preview","absolute path inside workspace");
    assert_true(symlink(outside,str(repo,"/link")) && symlink(root,str(repo,"/escape")),"make links");
    assert_true(write_file(str(repo,"/binary"),"a\0b") && write_file(str(repo,"/invalid"),"a\xffb"),"binary fixtures");
    for path in ["","..","../outside.txt",outside,"link","escape/outside.txt","binary","invalid","local note.txt\0suffix"] {
        var blocked:u8[>..]=[];
        assert_true(kgame::read_tool_preview(repo,path,blocked)<0 && blocked.len==0,"unsafe path or invalid text");
    }
    var large:u8[>..]=[];
    for _ in 0..2199 { large.push('a'); }
    large.append("结束");
    for _ in 0..8000 { large.append("abcdefghijklmnop"); }
    assert_true(write_file(text,large) && kgame::read_tool_preview(repo,"local note.txt",preview)==large.len &&
        preview==str(large[..2199],"\n... (truncated)"),"bounded UTF-8 preview");
    assert_true(write_file(text,large[..2199]) && kgame::read_tool_preview(repo,"local note.txt",preview)==2199 &&
        preview==large[..2199],"short text was truncated");
    kgame::out_line("PASS bounded worktree preview, absolute and relative paths, symlinks and binary rejection");
}

// Offline fixture only. No credentials, model process or network needed.
fn test_concurrent(store: const u8[:]) {
    var app = kgame::AppState { .. };
    app.kar_store_dir = app.put_txt(store);
    app.provider_cfg.active_backend = 7;
    // A provider-specific choice can precede a pinned per-chat ID.
    app.provider_cfg.models[7]=app.put_txt("fixture-model");
    let exe = str(store,"/fixture");
    let script = str("#!/bin/sh\n",
        "[ \"$1\" = exec ] && [ \"$2\" = --model ] && [ \"$3\" = fixture-model ] && [ \"$4\" = --json ] && [ \"$5\" = -- ] || exit 7\n",
        "for prompt in \"$@\"; do :; done\n",
        "if [ \"$prompt\" = silent ]; then echo noise; echo warning >&2; exec /bin/sleep 10; fi\n",
        "printf '{\"type\":\"thread.started\",\"thread_id\":\"t-%s\"}\\n' \"$prompt\"\n",
        "printf '{\"type\":\"item.completed\",\"item\":{\"type\":\"agent_message\",\"text\":\"%s一\"}}\\n' \"$prompt\"\n",
        "if [ \"$prompt\" = fail ]; then exit 4; fi\n",
        "if [ \"$prompt\" = pipes ]; then exec 1>&- 2>&-; exec /bin/sleep 1; fi\n",
        "if [ \"$prompt\" = long ]; then i=0; while [ ! -f resume-long ] && [ $i -lt 120 ]; do /bin/sleep 0.02; i=$((i+1)); done; fi\n",
        "printf '{\"type\":\"item.completed\",\"item\":{\"type\":\"agent_message\",'\n",
        "i=0; while [ ! -e release ] && [ $i -lt 120 ]; do /bin/sleep 0.02; i=$((i+1)); done\n",
        "printf '\"text\":\"%s二\"}}' \"$prompt\"\n");
    assert_true(write_file(exe,script) && chmod(exe,448),"fixture file");
    app.runtimes.push(kgame::DetectedRuntime { backend_id: 7, available: true, bin_path: app.put_txt(exe), cli_status:kgame::CliStatus.SignedIn, .. });
    for i in 0..4 { app.sessions.push(kgame::SessionInfo { id: 100+i, .. }); }
    let _ = kgame::run_assistant_turn(app,100,"A",store,1);
    let _ = kgame::run_assistant_turn(app,101,"B",store,1);
    let _ = kgame::run_assistant_turn(app,100,"C",store,1);
    assert_true(app.streams.len == 2 && app.messages.len == 2,"simultaneous requests and duplicate protection");
    for _ in 0..100 {
        let _ = kgame::poll_ai_stream(app,2);
        if app.streams.len != 2 || (app.streams[0].answer.len > 0 && app.streams[1].answer.len > 0) { break; }
        sleep_ms(10);
    }
    assert_true(app.streams.len == 2 && app.streams[0].answer.len == 4 && app.streams[1].answer.len == 4,"interleaved initial chunks");
    assert_true(kgame::str_eq(app.txt(app.sessions[0].kar_thread_id),"t-A") && kgame::str_eq(app.txt(app.sessions[1].kar_thread_id),"t-B"),"thread ownership");
    assert_true(!kgame::rollback_session_to_turn(app,101,0,3),"rollback of a live request");
    assert_true(!kgame::set_chat_backend(app,101,2),"changing provider during a live request");
    app.composer_session = 101;
    let _ = kgame::handle_action(app,kgame::ACT_STOP_SESSION_BASE+100,4);
    assert_true(app.streams.len == 1 && kgame::session_running(app,101) && kgame::str_eq(app.txt(app.messages[0].body),"A一"),"stop from inactive pane");
    var prompt: u8[>..] = []; var answer: u8[>..] = []; var status: u8[>..] = []; var thread: u8[>..] = [];
    var model: u8[>..] = []; var runtime: u8[>..] = []; var cwd: u8[>..] = []; var meta: u8[>..] = [];
    assert_true(kgame::kar_read_turn(str(store,"/",app.txt(app.sessions[0].kar_chat_id)),1,prompt,answer,status,thread,model,runtime,cwd,meta)
        && kgame::str_eq(answer,"A一") && kgame::str_eq(meta,"stopped_by_user"),"partial turn");
    assert_true(kgame::rollback_session_to_turn(app,100,0,5),"rollback independent chat");
    let _ = kgame::run_assistant_turn(app,102,"fail",store,6);
    app.provider_cfg.active_backend = 0;
    assert_true(write_file(str(store,"/release"),"ok"),"release");
    for _ in 0..150 {
        let _ = kgame::poll_ai_stream(app,7);
        if app.streams.len == 0 { break; }
        sleep_ms(10);
    }
    assert_true(app.streams.len == 0 && app.sessions[1].status == kgame::AgentStatus.Ready && app.sessions[2].status == kgame::AgentStatus.Error,"partial failures and clean exit");
    assert_true(kgame::str_eq(app.txt(app.messages[0].body),"B一B二") && kgame::str_eq(app.txt(app.messages[2].body),"fail一"),"reindexed messages after other chat rollback");
    assert_true(kgame::kar_read_turn(str(store,"/",app.txt(app.sessions[1].kar_chat_id)),1,prompt,answer,status,thread,model,runtime,cwd,meta)
        && kgame::str_eq(prompt,"B") && kgame::str_eq(answer,"B一B二") && kgame::str_eq(thread,"t-B") && kgame::str_eq(runtime,"Codex CLI"),"independent saved turns");
    app.provider_cfg.active_backend = 7;
    app.sessions.push(kgame::SessionInfo {id:104,..});
    assert_true(kgame::run_assistant_turn(app,104,"pipes",store,8),"start early EOF fixture");
    for _ in 0..150 {
        let _=kgame::poll_ai_stream(app,9);
        if app.streams.len==0 || (app.streams[0].out_eof && app.streams[0].err_eof) { break; }
        sleep_ms(3);
    }
    assert_true(app.streams.len==1 && app.streams[0].out_eof && app.streams[0].err_eof,"early EOF blocked polling until process exit");
    let _=kgame::poll_ai_stream(app,180009);
    assert_true(app.streams.len==0 && app.sessions[4].status==kgame::AgentStatus.Error &&
        app.toast_is_warning && kgame::str_contains_ci(app.txt(app.toast_text),"180") &&
        kgame::kar_read_turn(str(store,"/",app.txt(app.sessions[4].kar_chat_id)),1,prompt,answer,status,thread,model,runtime,cwd,meta) &&
        answer=="pipes一" && meta=="provider_error","timeout after early EOF lost the partial answer or warning");
    app.sessions.push(kgame::SessionInfo {id:105,..});
    assert_true(kgame::run_assistant_turn(app,105,"long",store,1000),"start long turn");
    for _ in 0..150 {
        let _=kgame::poll_ai_stream(app,150000);
        if app.streams.len==0 || app.streams[0].answer.len>0 { break; }
        sleep_ms(5);
    }
    let _=kgame::poll_ai_stream(app,210000);
    assert_true(app.streams.len==1 && app.streams[0].last_progress_ms==150000 &&
        write_file(str(store,"/resume-long"),""),"active CLI killed at the original request deadline");
    for _ in 0..150 {
        let _=kgame::poll_ai_stream(app,240000);
        if app.streams.len==0 { break; }
        sleep_ms(5);
    }
    assert_true(app.streams.len==0 && app.sessions[5].status==kgame::AgentStatus.Ready &&
        app.txt(app.messages[app.messages.len-1].body)=="long一long二","long turn lost its final packet");
    app.sessions.push(kgame::SessionInfo {id:106,..});
    assert_true(kgame::run_assistant_turn(app,106,"silent",store,1000),"start idle turn");
    for _ in 0..150 {
        let _=kgame::poll_ai_stream(app,140000);
        if app.streams.len==0 || app.streams[0].err_buf.len>0 { break; }
        sleep_ms(5);
    }
    assert_true(app.streams.len==1 && app.streams[0].err_buf.len>0 && app.streams[0].last_progress_ms==0,
        "stderr or malformed stdout extended the timeout");
    let _=kgame::poll_ai_stream(app,181001);
    assert_true(app.streams.len==0 && app.sessions[6].status==kgame::AgentStatus.Error &&
        kgame::str_contains_ci(app.txt(app.messages[app.messages.len-1].body),"180"),"silent CLI timeout lacked a visible reason");
    assert_true(kgame::stream_timed_out(kgame::LiveAiStream {backend:1,started_ms:1000,last_progress_ms:150000,..},181001),
        "API request deadline changed");
    let chat = kgame::ensure_session_kar_chat(app,3,store);
    assert_true(kgame::kar_reserve_turn(store,chat,"other","test",exe,store,"","") == 1,"external reservation");
    let _ = kgame::run_assistant_turn(app,103,"do not start",store,8);
    assert_true(app.streams.len == 0 && kgame::kar_read_turn(str(store,"/",chat),1,prompt,answer,status,thread,model,runtime,cwd,meta) && kgame::str_eq(status,"pending"),"external pending turn was overwritten");
    assert_true(kgame::set_chat_backend(app,100,1) && kgame::set_chat_backend(app,101,3),"local provider choice");
    assert_true(kgame::chat_backend(app,100)==1 && kgame::chat_backend(app,101)==3 && app.provider_cfg.active_backend==7,"backend crossed sessions");
    assert_true(app.sessions[1].kar_thread_id.len==0,"stale CLI thread after switching");
    app.messages.push(kgame::ChatMsg { id: 889,session_id: 100,kar_turn:1,kind: kgame::MsgKind.UserPrompt,body: app.put_txt("only-this-chat"), .. });
    app.messages.push(kgame::ChatMsg { id: 890,session_id: 100,kar_turn:1,kind: kgame::MsgKind.AssistantText,body: app.put_txt("unfinished placeholder"),timestamp: app.put_txt("streaming"), .. });
    for backend in [0,1,4,5] {
        var payload: u8[>..] = [];
        kgame::build_chat_payload(app,backend,100,"model",store,payload);
        assert_true(kgame::str_contains_ci(payload,"only-this-chat") && !kgame::str_contains_ci(payload,"unfinished placeholder") && !kgame::str_contains_ci(payload,"B一B二"),"payload crossed sessions");
    }
    kgame::out_line("PASS concurrent streams, inactive pane stop, independent rollback, partial failure, pending turn lock");
}

fn finish_review(app:kgame::AppState&) {
    let deadline=clock_ns()+10000000000;
    while app.review.owner>=0 && clock_ns()<deadline { let _=kgame::poll_review(app); sleep_ms(2); }
    assert_true(app.review.pid<0 && app.review.owner<0,"combined review timeout");
}

fn test_review(repo:const u8[:],store:const u8[:]) {
    var app=kgame::AppState { .. };
    app.kar_store_dir=app.put_txt(store);
    app.viewport_w=1450;
    app.viewport_h=870;
    defer kgame::stop_review(app);
    defer kgame::close_watches(app);
    defer kgame::release_web(app);
    let _=kgame::add_or_activate_project(app,repo,0,false);
    var out:u8[>..]=[];
    var err:u8[>..]=[];
    assert_true(write_file(str(repo,"/hello.k"),"fn staged() {}\n"),"staged fixture");
    assert_true(kgame::run_cmd_sync(["/usr/bin/git","add","--","hello.k"],repo,out,err)==0,"stage review");
    assert_true(write_file(str(repo,"/hello.k"),"fn working() {}\n"),"mixed fixture");
    assert_true(write_file(str(repo,"/临时 page.html"),"<title>Review</title>\n"),"preview fixture");
    kgame::git_refresh_changes(app,repo);
    assert_true(app.parts.len==2 && app.parts[0].staged && !app.parts[1].staged,"mixed single-file patch");
    assert_true(kgame::handle_action(app,kgame::REVIEW_ALL,1),"view all");
    finish_review(app);
    assert_true(app.parts.len==3 && app.parts[0].file==0 && app.parts[1].file==0 && app.parts[2].file==1,"missing combined sections");
    assert_true(app.parts[0].end==app.parts[1].start && app.parts[1].end==app.parts[2].start,"section bounds");
    let old=app.parts[1].start+1;
    let added=old+1;
    assert_true(kgame::str_eq(kgame::diff_text(app,app.diff_lines[old].text),"fn staged() {}") &&
        kgame::str_eq(kgame::diff_text(app,app.diff_lines[added].text),"fn working() {}"),"mixed worktree bytes");
    assert_true(kgame::jump_change(app,1) && kgame::jump_change(app,1) && app.review.cursor==old,"F7 change positions");
    assert_true(kgame::jump_change(app,-1) && app.review.cursor==1,"reverse change");
    assert_true(kgame::handle_action(app,kgame::review_action(0,kgame::REVIEW_LINE,old),10),"note original");
    kgame::editor_set(kgame::ED_NOTE,"old value");
    let _=kgame::handle_action(app,kgame::review_action(0,kgame::REVIEW_FILE,1),10);
    let _=kgame::handle_action(app,kgame::ACT_DIFF_FILE_BASE+1,10);
    assert_true(app.active_diff_file==0 && app.diff_annotating_line==1 && kgame::str_eq(kgame::ed_note.text,"old value"),"draft retargeted");
    assert_true(kgame::handle_action(app,kgame::ACT_DIFF_SAVE_NOTE,10),"save");
    assert_true(kgame::review_note_matches(app.diff_notes[0],app.diff_lines[old]) &&
        !kgame::review_note_matches(app.diff_notes[0],app.diff_lines[added]) &&
        !kgame::review_note_matches(app.diff_notes[0],app.diff_lines[1]),"wrong side or patch");
    let note=app.diff_notes[0].id;
    assert_true(kgame::handle_action(app,kgame::review_action(0,kgame::REVIEW_EDIT,0),11) && kgame::str_eq(kgame::ed_note.text,"old value"),"note did not restore");
    kgame::editor_set(kgame::ED_NOTE,"edited text");
    assert_true(kgame::handle_action(app,kgame::ACT_DIFF_SAVE_NOTE,12) && app.diff_notes.len==1 &&
        app.diff_notes[0].id==note && kgame::str_eq(app.txt(app.diff_notes[0].body),"edited text"),"note edit duplicated");
    assert_true(kgame::handle_action(app,kgame::review_action(0,kgame::REVIEW_FOLD,0),13) && app.parts[0].folded && !app.parts[1].folded,"fold");
    app.review.tree_width=246;
    for action in [kgame::REVIEW_SPACES,kgame::REVIEW_WRAP,kgame::REVIEW_COLLAPSE,kgame::REVIEW_LINES_OPTION] {
        assert_true(kgame::handle_action(app,action,14),"option");
    }
    var cold=kgame::AppState { .. };
    assert_true(kgame::apply_state_json(cold,kgame::serialize_state_json(app)) && cold.review.spaces && cold.review.wrap &&
        !cold.review.numbers && cold.review.collapse && cold.review.tree_width==246,"cold review preferences");
    let another=app.parts[2].start+1;
    assert_true(kgame::start_review_note(app,app.diff_lines[another]),"second file");
    kgame::editor_set(kgame::ED_NOTE,"other note");
    assert_true(kgame::save_review_note(app,14),"save HTML note");
    app.diff_notes.push(kgame::DiffNote { owner:999999,id:900001,file_idx:0,body:app.put_txt("private note"), .. });
    app.sessions.push(kgame::SessionInfo {id:900002,worktree_id:999999,title:app.put_txt("other tree"), ..});
    assert_true(kgame::handle_action(app,kgame::review_action(0,kgame::REVIEW_RESOLVE,0),15),"resolve note");
    assert_true(kgame::handle_action(app,kgame::ACT_DIFF_SEND_ALL_NOTES,16) && app.palette_open && app.review_batch.len==1,"resolved note not excluded");
    assert_true(kgame::handle_action(app,kgame::ACT_CLOSE_MODALS,17) && app.streams.len==0 && !app.diff_notes[1].sent,"cancel sent notes");
    assert_true(kgame::handle_action(app,kgame::review_action(0,kgame::REVIEW_RESOLVE,0),18),"reopen note");
    // Stand-in executable consumes a local fixture only. No model invocation.
    let exe=str(store,"/review-agent");
    assert_true(write_file(exe,"#!/bin/sh\n[ \"$2\" = --model ] && [ \"$3\" = fixture ] || exit 7\nfor prompt in \"$@\"; do :; done\nprintf '%s' \"$prompt\" > review-received\nprintf '{\"type\":\"item.completed\",\"item\":{\"type\":\"agent_message\",\"text\":\"done\"}}\\n'\n") && chmod(exe,448),"review fixture");
    app.runtimes.clear();
    app.runtimes.push(kgame::DetectedRuntime { backend_id:7,available:true,bin_path:app.put_txt(exe),cli_status:kgame::CliStatus.SignedIn, ..});
    app.provider_cfg.models[7]=app.put_txt("fixture");
    let test_sid=kgame::alloc_id(app);
    app.sessions.push(kgame::SessionInfo {id:test_sid,worktree_id:app.active_worktree_id,provider:kgame::ProviderKind.CodexCli,model:app.put_txt("fixture"),title:app.put_txt("Local Review"), ..});
    assert_true(kgame::handle_action(app,kgame::ACT_DIFF_SEND_ALL_NOTES,19) && app.review_batch.len==2,"open batch");
    for item in app.pick_rows { assert_true(item.action!=kgame::ACT_SELECT_SESS_BASE+900002,"leaked session"); }
    kgame::editor_set(kgame::ED_SEARCH,"Local Review");
    kgame::picker_refresh(app);
    assert_true(app.pick_rows.len==1 && app.pick_rows[0].action==kgame::ACT_SELECT_SESS_BASE+test_sid,"recipient search");
    assert_true(kgame::handle_action(app,kgame::ACT_PICK_ROW,20) && app.streams.len==1 && kgame::active_session_id(app)==test_sid,"target session");
    for _ in 0..200 {
        let _=kgame::poll_ai_stream(app,24);
        if app.streams.len==0 { break; }
        sleep_ms(10);
    }
    var received:u8[>..]=[];
    assert_true(read_file(str(repo,"/review-received"),received) && kgame::str_contains_ci(received,"hello.k (working tree, original line 1)") &&
        kgame::str_contains_ci(received,"edited text") && kgame::str_contains_ci(received,"临时 page.html") && kgame::str_contains_ci(received,"other note") &&
        !kgame::str_contains_ci(received,"private note") && app.diff_notes[0].sent && app.diff_notes[1].sent && !app.diff_notes[2].sent,"wrong batch content");
    let _=delete_file(str(repo,"/review-received"));
    let _=delete_file(exe);
    let _=kgame::ensure_pane_tab(app,0,kgame::PaneKind.Diff,"Diff",kgame::ProviderKind.OpenAI,test_sid,-1);
    kgame::out_line("PASS resolve/reopen, cancel, recipient scope and selected local process received one cross-file prompt");
    let before_preview=app.split_layout;
    assert_true(kgame::handle_action(app,kgame::review_action(0,kgame::REVIEW_PREVIEW,1),15) && app.web_tabs.len==1 &&
        app.split_layout==before_preview && app.apps_tab==kgame::AppsTab.Browser &&
        kgame::str_eq(app.txt(app.web_tabs[0].url),"临时 page.html"),"local HTML preview");
    kgame::begin_review(app,0);
    let _=kgame::poll_review(app);
    kgame::stop_review(app);
    assert_true(app.review.pid<0 && app.review.owner<0,"abort stale git read");
    assert_true(kgame::run_cmd_sync(["/usr/bin/git","restore","--staged","--worktree","--","hello.k"],repo,out,err)==0,"restore test fixture");
    let _=delete_file(str(repo,"/临时 page.html"));
    app.diff_notes.clear();
    let _=kgame::persist_review_notes(app);
    kgame::out_line("PASS mixed index + worktree, untracked HTML preview, next/previous change, side-specific notes, editing, options, cancellation");
}

fn test_chat_preferences(store:const u8[:]) {
    let path=str(store,"/preferences");
    assert_true(make_dir(path),"preference fixtures");
    var app=kgame::AppState { .. };
    app.kar_store_dir=app.put_txt(path);
    app.active_worktree_id=10;
    let sid=kgame::load_kar_chats_for_worktree(app,10,path);
    assert_true(kgame::handle_action(app,kgame::ACT_SET_PERM_BASE+1,1),"ask before commands");
    for cmd in ["/sh echo ok","/git status","/test","/check"] {
        assert_true(kgame::try_handle_slash_tool(app,sid,cmd,path,2) &&
            app.messages[app.messages.len-1].kind==kgame::MsgKind.ToolApproval,"approval bypass");
    }
    let mid=app.messages[0].id;
    assert_true(kgame::handle_action(app,kgame::ACT_SET_PERM_BASE+2,3) &&
        kgame::handle_action(app,kgame::ACT_APPROVE_MSG_BASE+mid,4) &&
        app.messages[0].approval_state==0 && app.messages.len==4,"stale approval ran in plan mode");
    var restored=kgame::AppState { .. };
    restored.kar_store_dir=restored.put_txt(path);
    let next=kgame::load_kar_chats_for_worktree(restored,10,path);
    assert_true(restored.sessions[0].permission==kgame::PermissionMode.PlanOnly &&
        kgame::str_eq(app.txt(app.sessions[0].title),restored.txt(restored.sessions[0].title)),"changed empty chat name or permission");
    for cmd in ["/sh echo ok","/git status","/test","/check"] {
        assert_true(kgame::try_handle_slash_tool(restored,next,cmd,path,6) &&
            restored.messages[restored.messages.len-1].kind==kgame::MsgKind.SystemNote,"plan mode bypass");
    }
    kgame::out_line("PASS plan mode persists across restarts and blocks local commands and stale approvals");
}

fn finish_cli_check(app:kgame::AppState&) {
    for i in 0..300 {
        let _=kgame::provider_login_tick(app,1000+10*i);
        if !kgame::provider_login_busy() { return; }
        sleep_ms(10);
    }
    abort("CLI status did not settle");
}

fn test_cli_login(store:const u8[:]) {
    let dir=str(store,"/CLI fixture 认证");
    assert_true(make_dir(dir),"CLI fixture directory");
    assert_true(make_dir(str(dir,"/Helpers")),"CLI fixture helpers");
    for b in [6,7,kgame::GROK_BACKEND] {
        let binary=str(dir,"/Helpers/",kgame::provider_cli_name(b));
        assert_true(kgame::provider_packaged_cli(dir,b).len==0,"missing bundled CLI");
        assert_true(write_file(binary,"#!/bin/sh\nexit 0\n") && chmod(binary,448) &&
            kgame::provider_packaged_cli(dir,b)==binary,"CLI bundle path with spaces");
        assert_true(chmod(binary,384) && kgame::provider_packaged_cli(dir,b).len==0,"non-executable helper");
    }
    assert_true(kgame::provider_packaged_cli(dir,1).len==0,"API providers have no bundled CLI");
    defer kgame::provider_login_stop();
    let fake=str("#!/bin/sh\n",
        "[ \"$PWD\" = / ] || exit 4\n",
        "printf 'private-cli-output' >&2\n",
        "printf 'private-cli-output'\n",
        "case \"$0:$*\" in\n",
        "  */claude:auth\\ status|*/codex:login\\ status) [ -f \"$0.signed\" ] ;;\n",
        "  */claude:auth\\ login|*/codex:login) [ -f \"$0.skip\" ] || : > \"$0.signed\" ;;\n",
        "  *) exit 5 ;;\nesac\n");
    var svg=kgpui::SvgPath {..};
    for b in 0..kgame::BACKEND_COUNT {
        let icon=kgame::provider_icon(kgame::backend_to_provider(b));
        assert_true(kgame::icon_stroke(icon)==0 && svg.svg_path(kgame::icon_svg_path(icon),4),"invalid provider mark");
        for j in 0..b {
            assert_true(icon!=kgame::provider_icon(kgame::backend_to_provider(j)),"duplicate provider mark");
        }
    }
    for b in 6..8 {
        let exe=str(dir,"/",if b==6 { "claude" } else { "codex" });
        assert_true(write_file(exe,fake) && chmod(exe,448) && kgame::provider_cli_valid(b,exe) &&
            !kgame::provider_cli_valid(b,"./codex"),"invalid CLI discovery");
        var app=kgame::AppState { .. };
        app.github_account.signed_in=true;
        app.runtimes.push(kgame::DetectedRuntime {backend_id:b,bin_path:app.put_txt(exe),cli_status:kgame::CliStatus.Pending,..});
        app.active_worktree_id=37;
        app.sessions.push(kgame::SessionInfo {id:72,worktree_id:37,model:app.put_txt(kgame::backend_default_model(0)),..});
        let _=kgame::ensure_pane_tab(app,0,kgame::PaneKind.Chat,"New",kgame::ProviderKind.Anthropic,72,-1);
        let login=kgame::CLI_LOGIN+b;
        assert_true(!kgame::ui_action(app,login,100) && !kgame::provider_login_tick(app,101),"silent login outside settings");
        app.top_view=kgame::TopView.Settings;
        app.settings_section=kgame::SettingsSection.Providers;
        finish_cli_check(app);
        assert_true(!kgame::backend_is_ready(app,b) && app.runtimes[0].cli_status==kgame::CliStatus.SignedOut,
            "installed CLI was reported as signed in");
        assert_true(write_file(str(exe,".skip"),"") && kgame::ui_action(app,login,200) &&
            !kgame::ui_action(app,login,201),"duplicate CLI authorization");
        finish_cli_check(app);
        assert_true(!kgame::backend_is_ready(app,b) && kgame::chat_backend(app,72)==0,"login success without status confirmation");
        assert_true(delete_file(str(exe,".skip")) && kgame::ui_action(app,login,300),"start CLI browser login");
        finish_cli_check(app);
        assert_true(kgame::model_configured(app,b) && app.provider_cfg.active_backend==0 &&
            kgame::chat_backend(app,72)==b && kgame::model_choice_label(app,72)==kgame::model_label(app,b,kgame::menu_model(app,72,b)) &&
            app.runtimes[0].cli_status==kgame::CliStatus.SignedIn &&
            !kgame::ui_action(app,login,400) && app.github_account.signed_in &&
            !kgame::str_contains_ci(app.arena_bytes,"private-cli-output"),"CLI leaked output or changed GitHub login");
        var passive=kgame::AppState {..};
        passive.top_view=kgame::TopView.Settings;
        passive.settings_section=kgame::SettingsSection.Providers;
        passive.runtimes.push(kgame::DetectedRuntime {backend_id:b,bin_path:passive.put_txt(exe),cli_status:kgame::CliStatus.Pending,..});
        finish_cli_check(passive);
        assert_true(kgame::backend_is_ready(passive,b) && !kgame::model_configured(passive,b) &&
            passive.enabled_clis==0,"viewing settings enabled a CLI without consent");
        passive.kar_store_dir=passive.put_txt(dir);
        passive.sessions.push(kgame::SessionInfo {id:99,kar_thread_id:passive.put_txt("thread"),
            provider:kgame::backend_to_provider(b),model:passive.put_txt("Private-A"),..});
        assert_true(!kgame::run_assistant_turn(passive,99,"keep local",dir,20) &&
            passive.streams.len==0 && passive.sessions[0].kar_chat_id.len==0 &&
            passive.txt(passive.sessions[0].kar_thread_id)=="thread" && passive.messages.len==1 &&
            passive.messages[0].kind==kgame::MsgKind.SetupHint,"a restored chat enabled a passive CLI");
        assert_true(delete_file(str(exe,".signed")) && kgame::ui_action(app,kgame::CLI_CHECK+b,500),"refresh CLI login");
        finish_cli_check(app);
        assert_true(!kgame::backend_is_ready(app,b) && kgame::ui_action(app,login,600) &&
            kgame::ui_action(app,kgame::CLI_CANCEL+b,601),"sign-out or cancel");
        finish_cli_check(app);
        assert_true(!kgame::provider_login_busy(),"cancel left a running CLI");
    }
    kgame::out_line("PASS provider marks and offline Claude/Codex login, verification, cancellation and refresh");
}

fn test_cli_model_args(store:const u8[:]) {
    let path=str(store,"/cli-arguments");
    assert_true(make_dir(path),"fixture folder");
    let exe=str(path,"/arguments");
    let fixture=str("#!/bin/sh\n",
        "case \"$1\" in\n",
        "  --model) [ \"$8\" = --resume ] && [ \"$9\" = local-thread ] || exit 3\n",
        "    if [ \"$2\" = claude-TeamA ]; then [ \"$3\" = -p ] && [ \"$4\" = 'offline prompt' ] || exit 3\n",
        "    else [ \"$2\" = grok-TeamC ] && [ \"${10}\" = --prompt-file ] && [ \"$(cat \"${11}\")\" = 'offline prompt' ] || exit 6; fi\n",
        "    printf '%s\\n' '{\"type\":\"result\",\"session_id\":\"local-thread\",\"result\":\"checked\"}' ;;\n",
        "  exec) [ \"$2\" = resume ] && [ \"$3\" = --model ] && [ \"$4\" = gpt-TeamB ] && [ \"$5\" = --json ] && [ \"$6\" = local-thread ] && [ \"$7\" = -- ] && [ \"$8\" = 'offline prompt' ] || exit 4\n",
        "    printf '%s\\n' '{\"type\":\"item.completed\",\"item\":{\"type\":\"agent_message\",\"text\":\"checked\"}}' ;;\n",
        "  *) exit 5 ;;\nesac\n");
    assert_true(write_file(exe,fixture) && chmod(exe,448),"fixture executable");
    for b in 6..kgame::BACKEND_COUNT {
        var app=kgame::AppState { .. };
        app.kar_store_dir=app.put_txt(path);
        app.provider_cfg.models[b]=app.put_txt("different-default");
        app.runtimes.push(kgame::DetectedRuntime {backend_id:b,available:true,bin_path:app.put_txt(exe),cli_status:kgame::CliStatus.SignedIn, ..});
        let id=if b==6 { "claude-TeamA" } else if b==7 { "gpt-TeamB" } else { "grok-TeamC" };
        app.sessions.push(kgame::SessionInfo {id:101,provider:kgame::backend_to_provider(b),
            model:app.put_txt(id),model_mode:2, ..});
        assert_true(kgame::model_choice_label(app,101)==id,"custom model ID was reformatted");
        app.sessions[0].kar_thread_id=app.put_txt("--help");
        assert_true(!kgame::run_assistant_turn(app,101,"offline prompt",path,1) && app.sessions[0].kar_chat_id.len==0 &&
            app.streams.len==0,"invalid CLI resume ID reached the transport");
        let _=kgame::ensure_session_kar_chat(app,0,path);
        app.sessions[0].kar_thread_id=app.put_txt("local-thread");
        assert_true(kgame::run_assistant_turn(app,101,"offline prompt",path,1),"start fixture");
        for _ in 0..150 {
            let _=kgame::poll_ai_stream(app,2);
            if app.streams.len==0 { break; }
            sleep_ms(10);
        }
        assert_true(app.streams.len==0 && app.sessions[0].status==kgame::AgentStatus.Ready &&
            app.txt(app.sessions[0].model)==id && app.txt(app.sessions[0].kar_thread_id)=="local-thread" &&
            kgame::str_eq(app.txt(app.messages[0].body),"checked"),"missing model or resume arguments");
    }
    kgame::out_line("PASS offline Claude, Codex and Grok case-sensitive model and resume arguments");
}

fn test_tool_activity_store(store:const u8[:]) {
    let path=str(store,"/activity-records");
    let source=str(store,"/activity-project");
    let other=str(store,"/unrelated-project");
    assert_true(make_dir(path) && make_dir(source) && make_dir(other) &&
        write_file(str(source,"/Guide.md"),"source-only") && write_file(str(other,"/Guide.md"),"other"),"activity fixtures");
    var cid:u8[>..]=[];
    let answer="先看文件。完成";
    assert_true(kgame::kar_create_chat(path,"Codex CLI","fixture",source,"model",cid) &&
        kgame::kar_reserve_turn(path,cid,"check","Codex CLI","fixture",source,"model","")==1,"activity reservation");
    var live=kgame::AppState {..};
    live.messages.push(kgame::ChatMsg {id:31,session_id:4,kar_turn:1,kind:kgame::MsgKind.AssistantText,..});
    for owner in [5,4] {
        live.messages.push(kgame::ChatMsg {id:40+owner,session_id:owner,kar_turn:1,kind:kgame::MsgKind.ToolRow,
            title:live.put_txt("read_file"),body:live.put_txt("private-output"),timestamp:live.put_txt("done"),
            tool_item:live.put_txt("private-id"),tool_subject:live.put_txt("Guide.md"),tool_path:live.put_txt("Guide.md"),
            tool_line:1,tool_last:4,tool_offset:15,..});
    }
    let job=kgame::LiveAiStream {backend:7,session_id:4,msg_id:31,kar_turn:1,tool_rows:1,..};
    var log=kgame::KarActivity {..};
    kgame::capture_turn_activity(live,job,answer,6350,log);
    assert_true(log.rows.len==1 && kgame::kar_complete_turn_activity(path,cid,1,"Codex CLI","fixture",source,"model",
        "thread","check",answer,"","",log),"capture cli activity");
    var raw:u8[>..]=[];
    assert_true(read_file(str(path,"/",cid,"/1"),raw) && kgame::str_contains_ci(raw,"activity_v1") &&
        !kgame::str_contains_ci(raw,"private-") && !kgame::str_contains_ci(raw,"source-only"),"activity persisted raw data or identifiers");
    var restored=kgame::AppState {..};
    restored.kar_store_dir=restored.put_txt(path);
    let _=kgame::load_kar_chats_for_worktree(restored,20,source);
    assert_true(restored.messages.len==3 && restored.messages[1].worked_ms==6350 &&
        restored.txt(restored.messages[1].body)==answer && restored.messages[2].tool_offset==15 &&
        restored.messages[2].tool_line==1 && restored.messages[2].tool_last==4 &&
        restored.txt(restored.messages[2].tool_path)=="Guide.md" && restored.messages[2].body.len==0,
        "restored answer, timing or read target differs from the completed turn");
    var fork:u8[>..]=[];
    var loose:u8[>..]=[];
    assert_true(kgame::kar_clone_chat_history(path,cid,1,source,"Codex CLI","fixture","model",fork) &&
        kgame::kar_clone_chat_history(path,cid,1,other,"Codex CLI","fixture","model",loose),"activity history clone");
    var elsewhere=kgame::AppState {..};
    elsewhere.kar_store_dir=elsewhere.put_txt(path);
    let _=kgame::load_kar_chats_for_worktree(elsewhere,21,other);
    assert_true(elsewhere.messages.len==3 && elsewhere.messages[2].tool_path.len==0 &&
        elsewhere.messages[2].tool_offset==15,"unrelated project inherited a clickable path or lost the answer boundary");
    var invalid=str("{\"chat\":",kgame::kar_json_quote(cid),",\"turn\":1,\"cwd\":",kgame::kar_json_quote(source),
        ",\"status\":\"completed\",\"prompt\":\"check\",\"answer\":",kgame::kar_json_quote(answer),
        ",\"activity_v1\":{\"worked_ms\":3,\"items\":[{\"kind\":\"read_file\",\"status\":\"done\",\"file\":\"Guide.md\",",
        "\"path\":\"Guide.md\",\"line\":1,\"last\":4,\"offset\":1}]}}");
    assert_true(write_file(str(path,"/",cid,"/1"),invalid),"malformed activity fixture");
    var again=kgame::AppState {..};
    again.kar_store_dir=again.put_txt(path);
    let _=kgame::load_kar_chats_for_worktree(again,20,source);
    var good=0;
    var plain=0;
    var linked=0;
    for msg in again.messages {
        if msg.kind==kgame::MsgKind.AssistantText && again.txt(msg.body)==answer {
            if msg.worked_ms==6350 { good++; } else if msg.worked_ms<0 { plain++; }
        }
        if msg.kind==kgame::MsgKind.ToolRow && again.txt(msg.tool_path)=="Guide.md" { linked++; }
    }
    assert_true(good==1 && plain==1 && linked==1,"malformed UTF-8 offset damaged a reply or same-project fork lost metadata");
    var limited=kgame::KarActivity {..};
    for i in 0..129 {
        let accepted=kgame::activity_add(limited,answer,"tool","done","","",0,0,0);
        assert_true(accepted==(i<128),"unbounded activity rows");
    }
    kgame::out_line("PASS bounded CLI activity restore, private data exclusion, malformed offset, same and unrelated project forks");
}

fn test_model_restore(store:const u8[:]) {
    let path=str(store,"/choices");
    assert_true(make_dir(path),"model fixtures");
    var cid:u8[>..]=[];
    assert_true(kgame::kar_create_chat(path,"Claude CLI","fixture",path,"first",cid),"start chat");
    assert_true(kgame::kar_reserve_turn(path,cid,"hello","Codex CLI","fixture",path,"custom-id","")==1 &&
        kgame::kar_complete_turn(path,cid,1,"Codex CLI","fixture",path,"custom-id","thread-A","hello","done",""),"persist model and thread");
    var restored=kgame::AppState { .. };
    restored.kar_store_dir=restored.put_txt(path);
    restored.provider_cfg.active_backend=1;
    restored.provider_cfg.active_model=restored.put_txt("different-default");
    let sid=kgame::load_kar_chats_for_worktree(restored,20,path);
    assert_true(kgame::chat_backend(restored,sid)==7 && kgame::str_eq(restored.txt(restored.sessions[0].model),"custom-id") &&
        kgame::str_eq(restored.txt(restored.sessions[0].kar_thread_id),"thread-A") &&
        restored.messages[1].provider==kgame::ProviderKind.CodexCli,"restored wrong provider, model or thread");
    assert_true(kgame::set_chat_backend(restored,sid,6),"switch before sending");
    restored.sessions[0].model=restored.put_txt("second-id");
    assert_true(kgame::save_model_choice(restored,0),"persist pending model");
    var changed=kgame::AppState { .. };
    changed.kar_store_dir=changed.put_txt(path);
    let next=kgame::load_kar_chats_for_worktree(changed,20,path);
    assert_true(kgame::chat_backend(changed,next)==6 && kgame::str_eq(changed.txt(changed.sessions[0].model),"second-id") &&
        changed.sessions[0].kar_thread_id.len==0 && changed.messages[1].provider==kgame::ProviderKind.CodexCli,"provider leaked across turns");
    assert_true(kgame::kar_reserve_turn(path,cid,"next","OpenAI","fixture",path,"third-id","")==2 &&
        !kgame::save_model_choice(restored,0),"overwrote a newer chat");
    var newer=kgame::AppState { .. };
    newer.kar_store_dir=newer.put_txt(path);
    let fresh=kgame::load_kar_chats_for_worktree(newer,20,path);
    assert_true(kgame::chat_backend(newer,fresh)==1 && kgame::str_eq(newer.txt(newer.sessions[0].model),"third-id"),"stale model selection");
    kgame::out_line("PASS model persistence and independent thread ownership");
}

fn test_commit_drafts(app:kgame::AppState&,repo:const u8[:]) {
    let primary=app.active_worktree_id;
    let first="primary-only 草稿";
    let second="branch-only 提交";
    assert_true(kgame::ed_commit.insert_text(first) && kgame::ed_commit.select_range(6,2),"primary commit draft");
    kgame::switch_active_worktree(app,primary,0,false);
    assert_true(kgame::ed_commit.undo() && kgame::ed_commit.redo() &&
        kgame::ed_commit.select_range(6,2),"same worktree lost commit history");
    let wt_id=kgame::git_create_worktree_real(app,0,"feat-wt-test","",0,0);
    assert_true(wt_id>0 && app.worktrees.len==2 && app.active_worktree_id==wt_id,"git_create_worktree_real failed");
    assert_true(kgame::ed_commit.text.len==0 && !kgame::ed_commit.undo() && !kgame::ed_commit.redo(),"new tree inherited commit text or history");
    assert_true(kgame::ed_commit.insert_text(second) && kgame::ed_commit.select_range(1,5),"branch commit draft");
    assert_true(!kgame::git_remove_worktree_real(app,wt_id,0),"removed tree with live commit draft");
    assert_true(kgame::ed_commit.compose("预编辑") && kgame::handle_action(app,kgame::ACT_WT_BACK,0) &&
        app.active_worktree_id==primary && !kgame::ed_commit.composing && kgame::ed_commit.text==first &&
        kgame::ed_commit.selection.anchor==6 && kgame::ed_commit.selection.cursor==2 &&
        !kgame::ed_commit.undo(),"commit draft or selection crossed worktrees");
    assert_true(!kgame::git_remove_worktree_real(app,wt_id,0),"removed tree with parked commit draft");
    let state=kgame::serialize_state_json(app);
    assert_true(!kgame::str_contains_ci(state,"primary-only") && !kgame::str_contains_ci(state,"branch-only"),"commit draft persisted in workspace state");
    assert_true(kgame::handle_action(app,kgame::ACT_WT_FORWARD,0) && app.active_worktree_id==wt_id &&
        kgame::ed_commit.text==second && kgame::ed_commit.selection.anchor==1 &&
        kgame::ed_commit.selection.cursor==5 && !kgame::ed_commit.redo(),"branch draft did not restore");

    let dir=str(kgame::active_worktree_dir(app));
    assert_true(write_file(str(dir,"/branch-only.txt"),"branch edit\n"),"branch edit");
    kgame::git_refresh_changes(app,dir);
    assert_true(app.diff_files.len==1,"branch change missing");
    kgame::git_stage_toggle_file(app,dir,0,0);
    app.apps_panel_open=true;
    app.apps_tab=kgame::AppsTab.Changes;
    assert_true(kgame::handle_action(app,kgame::ACT_GIT_COMMIT,0) && kgame::ed_commit.text.len==0,"branch commit failed");
    app.apps_panel_open=false;
    var out:u8[>..]=[]; var err:u8[>..]=[];
    assert_true(kgame::run_cmd_sync(["/usr/bin/git","log","-1","--format=%s"],dir,out,err)==0 &&
        kgame::trim_slice(out)==second,"wrong branch commit message");
    assert_true(kgame::run_cmd_sync(["/usr/bin/git","log","-1","--format=%s"],repo,out,err)==0 &&
        kgame::trim_slice(out)=="update greeting","branch commit changed primary history");
    kgame::switch_active_worktree(app,primary,0,false);
    assert_true(kgame::ed_commit.text==first,"branch commit cleared primary draft");
    kgame::switch_active_worktree(app,wt_id,0,false);
    assert_true(kgame::ed_commit.text.len==0,"committed draft returned");
    kgame::editor_set(kgame::ED_COMMIT,"clear me");
    kgame::switch_active_worktree(app,primary,0,false);
    kgame::switch_active_worktree(app,wt_id,0,false);
    kgame::editor_set(kgame::ED_COMMIT,"");
    assert_true(kgame::git_remove_worktree_real(app,wt_id,0) && app.worktrees.len==1 &&
        app.active_worktree_id==primary && kgame::ed_commit.text==first,"cleared draft blocked removal or fallback lost its draft");
    for tab in app.tabs { assert_true(tab.worktree_id!=wt_id,"stale tab"); }
    kgame::editor_set(kgame::ED_COMMIT,"");
    kgame::out_line("PASS in-memory worktree commit drafts, selection, history, commit ownership and removal");
}

fn main() {
    test_local_context();
    let argv=args();
    if argv.len==2 && argv[1]=="--context-only" { return; }
    // 1. Multi-provider SSE / NDJSON / CLI JSON parsers
    var tx: u8[>..] = []; var th: u8[>..] = []; var tid: u8[>..] = []; var er: u8[>..] = [];

    // Anthropic text_delta & thinking_delta
    assert_true(kgame::parse_sse_line_delta(0, "data: {\"type\":\"content_block_delta\",\"delta\":{\"type\":\"text_delta\",\"text\":\"Hello Kar\"}}", tx, th, tid, er), "anthropic text parse failed");
    assert_true(kgame::str_eq(tx, "Hello Kar"), "anthropic text mismatch");
    assert_true(kgame::parse_sse_line_delta(0, "data: {\"type\":\"content_block_delta\",\"delta\":{\"type\":\"thinking_delta\",\"thinking\":\"step 1\"}}", tx, th, tid, er), "anthropic think parse failed");
    assert_true(kgame::str_eq(th, "step 1"), "anthropic think mismatch");

    // OpenAI / DeepSeek delta with reasoning_content + content
    assert_true(kgame::parse_sse_line_delta(3, "data: {\"choices\":[{\"delta\":{\"reasoning_content\":\"plan\",\"content\":\"done\"}}]}", tx, th, tid, er), "deepseek parse failed");
    assert_true(kgame::str_eq(th, "plan") && kgame::str_eq(tx, "done"), "deepseek delta mismatch");

    // Google Gemini SSE
    assert_true(kgame::parse_sse_line_delta(4, "data: {\"candidates\":[{\"content\":{\"parts\":[{\"text\":\"gem_ok\"}]}}]}", tx, th, tid, er), "gemini parse failed");
    assert_true(kgame::str_eq(tx, "gem_ok"), "gemini text mismatch");

    // Ollama NDJSON
    assert_true(kgame::parse_sse_line_delta(5, "{\"message\":{\"role\":\"assistant\",\"content\":\"local_ok\"},\"done\":false}", tx, th, tid, er), "ollama parse failed");
    assert_true(kgame::str_eq(tx, "local_ok"), "ollama text mismatch");

    // Claude CLI & Codex CLI JSON protocols
    assert_true(kgame::parse_sse_line_delta(6, "{\"type\":\"result\",\"session_id\":\"sess-99\",\"result\":\"cli_ok\"}", tx, th, tid, er), "claude cli parse failed");
    assert_true(kgame::str_eq(tid, "sess-99") && kgame::str_eq(tx, "cli_ok"), "claude cli fields mismatch");
    assert_true(kgame::parse_sse_line_delta(7, "{\"type\":\"thread.started\",\"thread_id\":\"th-42\"}", tx, th, tid, er), "codex thread parse failed");
    assert_true(kgame::str_eq(tid, "th-42"), "codex thread mismatch");
    assert_true(kgame::parse_sse_line_delta(7, "{\"type\":\"item.completed\",\"item\":{\"type\":\"agent_message\",\"text\":\"codex_ok\"}}", tx, th, tid, er), "codex msg parse failed");
    assert_true(kgame::str_eq(tx, "codex_ok"), "codex text mismatch");

    // Upstream API error extraction
    assert_true(kgame::parse_sse_line_delta(1, "{\"error\":{\"message\":\"invalid_api_key\"}}", tx, th, tid, er), "error json parse failed");
    assert_true(kgame::str_eq(er, "invalid_api_key"), "error message mismatch");

    // 2. Real isolated Git repository: diff, stage, commit, worktree add/remove, grep, code save!
    let repo = str("/tmp/kgame_git_test_", getpid());
    let _ = make_dir(repo);
    var out: u8[>..] = []; var err: u8[>..] = [];
    assert_true(kgame::run_cmd_sync(["/usr/bin/git", "init", "-b", "main"], repo, out, err, 3000) == 0, "git init failed");
    let _ = kgame::run_cmd_sync(["/usr/bin/git", "config", "user.email", "test@kgame.dev"], repo, out, err, 2000);
    let _ = kgame::run_cmd_sync(["/usr/bin/git", "config", "user.name", "Kgame Test"], repo, out, err, 2000);
    assert_true(write_file_atomic(str(repo, "/hello.k"), "fn greet() {\n    // alpha\n}\n"), "write hello.k failed");
    assert_true(kgame::run_cmd_sync(["/usr/bin/git", "add", "hello.k"], repo, out, err, 2000) == 0, "git add failed");
    assert_true(kgame::run_cmd_sync(["/usr/bin/git", "commit", "-m", "init"], repo, out, err, 3000) == 0, "git commit init failed");

    let kar_tmp = str("/tmp/kgame_git_kar_", getpid());
    let _ = make_dir(kar_tmp);
    var app = kgame::AppState { .. };
    kgame::init_editors();
    kgame::editor_set(kgame::ED_COMMIT,"unbound draft");
    app.kar_store_dir = app.put_txt(kar_tmp);
    let pid = kgame::add_or_activate_project(app, repo, 0, false);
    assert_true(pid > 0 && app.worktrees.len == 1, "add_or_activate_project failed");
    assert_true(kgame::ed_commit.text.len==0,"initial workspace inherited an unbound draft");

    test_review(repo,kar_tmp);
    // Modify via real Code Editor save_active_code_file!
    assert_true(kgame::load_file_into_code_editor(app, repo, "hello.k"), "load_file_into_code_editor failed");
    kgame::editor_set(kgame::ED_CODE, "fn greet() {\n    // beta_token_77\n}\n");
    assert_true(kgame::save_active_code_file(app, repo, 0), "save_active_code_file failed");
    assert_true(app.diff_files.len == 1, "modified hello.k must show in git changes");
    assert_true(kgame::git_load_diff_for_file(app, repo, 0), "git_load_diff_for_file failed");
    assert_true(app.diff_lines.len >= 3, "diff hunks missing");

    // Workspace grep finds new token!
    kgame::workspace_grep(app, repo, "beta_token_77");
    assert_true(app.search_hits.len == 1, "workspace_grep failed to find beta_token_77");

    // Stage & commit via pure K
    kgame::git_stage_toggle_file(app, repo, 0, 0);
    var hidden_tree=kgpui::Tree {..};
    var hidden_host=desktop::Host {..};
    app.apps_panel_open=true;
    app.apps_tab=kgame::AppsTab.Changes;
    app.active_editor_id=kgame::ED_COMMIT;
    kgame::editor_set(kgame::ED_COMMIT,"unfinished");
    kgame::ed_commit.composing=true;
    assert_true(!kgame::handle_action(app,kgame::ACT_GIT_COMMIT,0),"commit button accepted marked text");
    kgame::ed_commit.composing=false;
    let enter_hidden=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Return") as i32,down:true,..};
    let _=kgame::handle_shortcuts_and_events(app,hidden_host,hidden_tree,[enter_hidden],false,0);
    assert_true(app.active_editor_id!=kgame::ED_COMMIT && kgame::str_eq(kgame::ed_commit.text,"unfinished") &&
        kgame::run_cmd_sync(["/usr/bin/git","rev-list","--count","HEAD"],repo,out,err,3000)==0 &&
        kgame::str_eq(kgame::trim_slice(out),"1"),"hidden commit field handled Return");
    app.apps_panel_open=false;
    kgame::editor_set(kgame::ED_COMMIT,"");
    assert_true(kgame::git_commit_staged(app, repo, "update greeting", 0), "git_commit_staged failed");
    assert_true(app.diff_files.len == 0, "working tree must be clean after commit");

    test_commit_drafts(app,repo);
    assert_true(kgame::run_cmd_sync(["/usr/bin/git","branch","Review/已有","HEAD~1"],repo,out,err,2000)==0,"existing branch");
    app.create_from_tab = kgame::CreateFromTab.Branch;
    let from_branch = kgame::git_create_worktree_real(app,0,"Review/已有","",0,0);
    assert_true(from_branch > 0 && kgame::str_eq(app.txt(app.worktrees[1].branch),"Review/已有"),"existing branch case");
    var existing: u8[>..] = [];
    assert_true(read_file(str(kgame::active_worktree_dir(app),"/hello.k"),existing) && kgame::str_contains_ci(existing,"alpha"),"wrong base commit");
    assert_true(kgame::git_remove_worktree_real(app,from_branch,0),"clean existing branch");
    // Unlike "existing branch", starting a new branch keeps the selected source intact.
    app.create_from_tab=kgame::CreateFromTab.Smart;
    app.create_base.append("refs/heads/Review/已有");
    let stacked=kgame::git_create_worktree_real(app,0,"stacked changes","",0,0);
    existing.clear();
    assert_true(stacked>0 && read_file(str(kgame::active_worktree_dir(app),"/hello.k"),existing) &&
        kgame::str_contains_ci(existing,"alpha") && kgame::str_eq(app.txt(app.worktrees[1].branch),"feat/stacked-changes"),"wrong local branch base");
    assert_true(kgame::handle_action(app,kgame::ACT_REMOVE_WT_BASE+stacked,1) && app.remove_target==stacked && app.worktrees.len==2,"removal without confirmation");
    assert_true(kgame::handle_action(app,kgame::TREE_CANCEL_REMOVE,2) && app.remove_target<0 && app.worktrees.len==2,"cancel removal");
    kgame::editor_set(kgame::ED_COMPOSER,"draft");
    assert_true(!kgame::git_remove_worktree_real(app,stacked,3),"draft removal");
    kgame::editor_set(kgame::ED_COMPOSER,"");
    let _=kgame::handle_action(app,kgame::ACT_REMOVE_WT_BASE+stacked,4);
    assert_true(kgame::handle_action(app,kgame::TREE_CONFIRM_REMOVE,5) && app.remove_target<0 && app.worktrees.len==1,"confirmed removal");
    app.create_base.clear();
    assert_true(kgame::run_cmd_sync(["/usr/bin/git","rev-parse","HEAD~1"],repo,out,err)==0,"resolve sha");
    app.create_base.append(kgame::trim_slice(out));
    let revision=kgame::git_create_worktree_real(app,0,"sha-check","",0,0);
    existing.clear();
    assert_true(revision>0 && read_file(str(kgame::active_worktree_dir(app),"/hello.k"),existing) && kgame::str_contains_ci(existing,"alpha"),"wrong SHA");
    assert_true(kgame::git_remove_worktree_real(app,revision,6),"remove SHA fixture");
    app.create_base.clear();
    app.create_base.append("refs/heads/does-not-exist");
    assert_true(kgame::git_create_worktree_real(app,0,"not-on-head","",0,7)<0 && app.worktrees.len==1,"missing base fell back to HEAD");
    app.create_base.clear();
    kgame::out_line("PASS selected branch, SHA, missing ref, cancel, draft protection and confirmed removal");
    app.create_from_tab = kgame::CreateFromTab.GitHub;
    assert_true(kgame::git_create_worktree_real(app,0,"#42","",0,0)<0 && app.worktrees.len == 1,"missing PR ref accepted");
    assert_true(kgame::run_cmd_sync(["/usr/bin/git","update-ref","refs/pull/42/head","HEAD~1"],repo,out,err,2000)==0,"local PR ref");
    let pr = kgame::git_create_worktree_real(app,0,"#42","",0,0);
    existing.clear();
    assert_true(pr > 0 && read_file(str(kgame::active_worktree_dir(app),"/hello.k"),existing) && kgame::str_contains_ci(existing,"alpha"),"PR not based on ref");
    assert_true(kgame::git_remove_worktree_real(app,pr,0),"remove PR");
    app.create_from_tab = kgame::CreateFromTab.Smart;
    app.projects[0].is_git = false;
    assert_true(kgame::git_create_worktree_real(app,0,"no-git","",0,0)<0 && app.worktrees.len==1,"false isolation");
    app.projects[0].is_git = true;
    kgame::out_line("PASS existing Unicode branch, local PR base, missing ref and non-Git refusal");

    // Verify exact, NUL-delimited paths, staged stats, and navigation beyond 96 rows.
    for i in 0..121 {
        assert_true(write_file(str(repo,"/extra-",i,".txt"),"one\n"),"untracked fixture");
    }
    assert_true(write_file(str(repo,"/中文 file.k"),"one\ntwo\n"),"unicode fixture");
    assert_true(write_file(str(repo,"/zhello.k"),"x\ny\nz\n"),"suffix fixture");
    assert_true(write_file(str(repo,"/hello.k"),"changed\n"),"tracked fixture");
    let _ = kgame::run_cmd_sync(["/usr/bin/git","add","--","中文 file.k","zhello.k"],repo,out,err,2000);
    kgame::git_refresh_changes(app,repo);
    assert_true(app.diff_files.len == 124 && kgame::git_dirty_count(repo) == 124,"incomplete changes");
    assert_true(kgame::handle_action(app,kgame::REVIEW_ALL,1),"batch picker");
    finish_review(app);
    assert_true(app.parts.len==8,"first file batch");
    kgame::focus_review_file(app,123);
    finish_review(app);
    assert_true(app.review.tree_page==2 && app.parts.len==4 && app.parts[3].file==123,"combined last batch");
    let last=app.parts[3];
    app.review.cursor=last.start+1;
    assert_true(kgame::jump_change(app,1),"advance from last file");
    finish_review(app);
    assert_true(app.review.batch==0 && app.active_diff_file==0 && app.review.cursor>0,"F7 wrap to first batch");
    assert_true(kgame::jump_change(app,-1),"reverse from first file");
    finish_review(app);
    assert_true(app.active_diff_file==123 && app.review.cursor>0,"shift F7 wrap to final file");
    assert_true(kgame::open_diff_file(app,0) && !app.review.all,"leave combined diff");
    kgame::out_line("PASS cross-batch file selection, F7 wrap and reverse wrap on 124 changed paths");
    var exact = 0;
    for f in app.diff_files {
        if kgame::str_eq(app.txt(f.path),"中文 file.k") && f.staged && f.additions == 2 { exact++; }
        if kgame::str_eq(app.txt(f.path),"hello.k") && !f.staged && f.additions == 1 { exact++; }
        if kgame::str_eq(app.txt(f.path),"zhello.k") && f.staged && f.additions == 3 { exact++; }
    }
    assert_true(exact == 3,"incorrect per-path stats");
    for _ in 0..4 { let _ = kgame::handle_action(app,kgame::ACT_CHANGE_NEXT,0); }
    assert_true(app.changes_page == 2, "last page");
    assert_true(kgame::handle_action(app,kgame::ACT_DIFF_FILE_BASE+123,0) && app.active_diff_file == 123,"open final diff");
    app.diff_annotating_line = 1;
    kgame::editor_set(kgame::ED_NOTE,"check this");
    assert_true(kgame::handle_action(app,kgame::ACT_DIFF_SAVE_NOTE,0),"save note");
    let _ = delete_file(str(repo,"/extra-0.txt"));
    kgame::git_refresh_changes(app,repo);
    assert_true(app.active_diff_file == 122 && app.diff_notes[0].file_idx == 122,"note moved to wrong file");
    kgame::out_line("PASS 124 changes, Unicode staged stats, paging and stable diff notes");

    kgame::scan_workspace_files(app,repo);
    let _ = kgame::poll_workspace(app,100);
    assert_true(write_file(str(repo,"/async-check.k"),"hello\n"),"async fixture");
    for i in 0..90 {
        let _ = kgame::poll_workspace(app,200+i*160);
        if app.refresh_git_at>0 { break; }
        sleep_ms(8);
    }
    assert_true(app.refresh_git_at>0,"tree did not schedule git refresh");
    let start_at = app.refresh_git_at;
    let _ = kgame::poll_git_refresh(app,start_at);
    assert_true(app.monitor.process>=0 && app.diff_files.len==123,"background process failed to start");
    for i in 0..500 {
        let _ = kgame::poll_git_refresh(app,start_at+i*10);
        if app.monitor.process<0 { break; }
        sleep_ms(8);
    }
    assert_true(app.monitor.process<0 && app.diff_files.len==124 && app.changes_page==2,"background status or visible page");
    assert_true(app.diff_lines.len>0 && app.diff_notes[0].file_idx==app.active_diff_file,"async patch not restored");
    var marked = 0;
    for file in app.files {
        if kgame::str_eq(kgame::tree_text(app,file.name),"async-check.k") && file.git_code=='?' { marked++; }
        if kgame::str_eq(kgame::tree_text(app,file.name),"hello.k") && file.git_code=='M' { marked++; }
        if kgame::str_eq(kgame::tree_text(app,file.name),"中文 file.k") && file.git_code=='S' { marked++; }
    }
    assert_true(marked==3,"tree status mismatch");
    let size_before = app.arena_bytes.len;
    kgame::git_refresh_changes(app,repo);
    assert_true(app.arena_bytes.len==size_before,"unchanged path storage grew");
    kgame::schedule_git_refresh(app,20000);
    let _ = kgame::poll_git_refresh(app,20500);
    kgame::git_refresh_changes(app,repo);
    assert_true(app.monitor.process<0 && app.refresh_git_at==0,"obsolete job survived refresh");
    kgame::close_watches(app);
    let _ = delete_file(str(repo,"/async-check.k"));
    kgame::out_line("PASS event-driven background Git status, staged and unstaged marks, diff selection and cancellation");
    var long_text: u8[>..] = [];
    for i in 0..480 { long_text.append(str("line ",i,"\n")); }
    long_text.append("++ literal\nlast");
    assert_true(write_file(str(repo,"/extra-1.txt"),long_text),"long untracked file");
    assert_true(write_file(str(repo,"/hello.k"),long_text),"long modified file");
    kgame::git_refresh_changes(app,repo);
    var verified = 0;
    for i in app.diff_files.len {
        let rel = app.txt(app.diff_files[i].path);
        if !kgame::str_eq(rel,"hello.k") && !kgame::str_eq(rel,"extra-1.txt") { continue; }
        assert_true(kgame::git_load_diff_for_file(app,repo,i) && app.diff_page == 0,"reset diff");
        let n = app.diff_lines.len;
        assert_true(n >= 483 && app.diff_lines[n-1].new_line == 482,"truncated diff or wrong line number");
        assert_true(kgame::str_eq(kgame::diff_text(app,app.diff_lines[n-2].text),"++ literal"),"misread hunk content as header");
        assert_true(kgame::str_eq(kgame::diff_text(app,app.diff_lines[n-1].text),"last"),"missing final line");
        for _ in 0..5 { let _ = kgame::handle_action(app,kgame::ACT_DIFF_NEXT,0); }
        assert_true(app.diff_page == 3,"diff last page");
        let _ = kgame::handle_action(app,kgame::ACT_DIFF_PREV,0);
        assert_true(app.diff_page == 2,"diff previous page");
        verified++;
    }
    assert_true(verified == 2,"expected both tracked and untracked files");

    kgame::scan_workspace_files(app,repo);
    for _ in 0..4 { let _ = kgame::handle_action(app,kgame::ACT_INSPECT_NEXT,0); }
    assert_true(app.files.len == 123 && app.tree_page == 2,"file tree pagination");
    assert_true(write_file(str(repo,"/中文:test.k"),long_text),"colon file");
    kgame::workspace_grep(app,repo,"line ");
    assert_true(!app.grep_failed && app.search_hits.len == 1440,"workspace grep pagination");
    kgame::workspace_grep(app,repo,"++ literal");
    assert_true(app.search_page == 0 && app.search_hits.len == 3,"literal result");
    var matched = false;
    for hit in app.search_hits {
        if kgame::str_eq(kgame::search_text(app,hit.path),"中文:test.k") && hit.line_num == 481 { matched = true; }
    }
    assert_true(matched,"colon path and line");
    kgame::out_line("PASS 482-line diffs, 123 visible files and 1440 grep results");

    // 3. Live local Companion HTTP server roundtrip
    app.companion_port = 0; // ephemeral free port
    kgame::companion_toggle(app, 0);
    assert_true(app.companion_running && app.companion_port > 0, "companion server failed to start");
    assert_true(kgame::str_eq(app.txt(app.companion_url),str("http://127.0.0.1:",app.companion_port,"/status")),"incorrect status URL");
    let client = net::connect_tcp("127.0.0.1", app.companion_port as! i32, 2000);
    assert_true(client > 0, "companion TCP connect failed");
    let _ = net::write_all(client, "GET /status HTTP/1.1\r\nHost: localhost\r\n\r\n");
    for _ in 0..10 {
        sleep_ms(10);
        kgame::companion_poll_once(app);
    }
    var resp: u8[>..] = [];
    for _ in 0..10 {
        let n = net::read_some(client, resp, 4096);
        if n > 0 && kgame::str_contains_ci(resp, "kar-pure-k") { break; }
        sleep_ms(10);
    }
    net::close(client);
    assert_true(kgame::str_contains_ci(resp,"Kgame"),"application identity");
    kgame::companion_toggle(app, 0);
    assert_true(kgame::str_contains_ci(resp, "kar-pure-k"), str("companion HTTP response missing kar-pure-k: got=", resp));

    test_concurrent(kar_tmp);
    test_model_restore(kar_tmp);
    test_tool_activity_store(kar_tmp);
    test_kar_write_activity(kar_tmp);
    chat_git_fixture::test_chat_git(kar_tmp);
    test_cli_login(kar_tmp);
    grok_login_fixture::test_grok_login(kar_tmp);
    messages_cli_fixture::test_messages_cli();
    for backend in [6,kgame::GROK_BACKEND] { messages_cli_fixture::exercise_writes(kar_tmp,backend); }
    messages_cli_fixture::test_cli_failures(kar_tmp);
    codex_stream_fixture::test_codex(kar_tmp);
    test_cli_model_args(kar_tmp);
    test_chat_preferences(kar_tmp);
    // Cleanup temp repo, kar dir & worktrees folder
    let _ = kgame::run_cmd_sync(["/bin/rm", "-rf", repo, kar_tmp], "", out, err, 2000);
    kgame::out_line("PASS providers_git_test: 6 SSE/CLI protocols + real Git diff/stage/commit/worktree + grep + editor save + Companion HTTP!");
}

fn test_kar_write_activity(store:const u8[:]) {
    let path=str(store,"/write-activity");
    let dir=str(store,"/write-source");
    let other=str(store,"/write-other");
    require_write_fixture_dirs(path,dir,other);
    var cid:u8[>..]=[];
    assert_true(kgame::kar_create_chat(path,"OpenAI","fixture",dir,"model",cid) &&
        kgame::kar_reserve_turn(path,cid,"write","OpenAI","fixture",dir,"model","")==1,"write activity reservation");
    var app=kgame::AppState {..};
    defer kgame::cancel_git_monitor(app);
    app.worktrees.push(kgame::WorktreeInfo {id:1,path:app.put_txt(dir),..});
    app.sessions.push(kgame::SessionInfo {id:2,worktree_id:1,..});
    app.agent_loops.push(kgame::LiveAgentLoop {session_id:2,active:true,kar_turn:1,..});
    app.messages.push(kgame::ChatMsg {id:11,session_id:2,kar_turn:1,kind:kgame::MsgKind.UserPrompt,..});
    app.agent_loop_calls.push(kgame::AgentToolCall {session_id:2,..});
    app.agent_loop_calls.push(kgame::AgentToolCall {session_id:2,..});
    let create="{\"path\":\"Guide.md\",\"content\":\"private-old\\nsecond\\nthird\\n\"}";
    let edit="{\"path\":\"Guide.md\",\"target\":\"private-old\",\"replacement\":\"private-new\\nextra\"}";
    kgame::agent_run_call(app,0,0,kgame::ProviderKind.OpenAI,dir,"write_file",create,1);
    kgame::agent_run_call(app,0,1,kgame::ProviderKind.OpenAI,dir,"edit_file",edit,2);
    assert_true(app.messages.len==3 && app.txt(app.messages[1].title)=="create_file" &&
        app.txt(app.messages[1].tool_subject)=="Guide.md" && app.messages[1].delta_add==3 &&
        app.txt(app.messages[2].tool_path)=="Guide.md" && app.messages[2].delta_add==2 && app.messages[2].delta_del==1 &&
        app.messages[1].body.len==0 && app.messages[2].body.len==0,"Kar operation delta or clickable target");
    var log=kgame::KarActivity {..};
    kgame::capture_kar_files(app,2,1,"done",13400,log);
    assert_true(log.rows.len==2 && kgame::kar_complete_turn_activity(path,cid,1,"OpenAI","fixture",dir,"model","","write",
        "done","","",log),"write activity persistence");
    var raw:u8[>..]=[];
    assert_true(read_file(str(path,"/",cid,"/1"),raw) && !kgame::str_contains_ci(raw,"private-"),"write content entered history");
    var fork:u8[>..]=[];
    var loose:u8[>..]=[];
    assert_true(kgame::kar_clone_chat_history(path,cid,1,dir,"OpenAI","fixture","model",fork) &&
        kgame::kar_clone_chat_history(path,cid,1,other,"OpenAI","fixture","model",loose),"fork write history");
    var restored=kgame::AppState {..};
    restored.kar_store_dir=restored.put_txt(path);
    let _=kgame::load_kar_chats_for_worktree(restored,1,dir);
    var count=0;
    for m in restored.messages {
        if m.kind!=kgame::MsgKind.ToolRow { continue; }
        assert_true(restored.txt(m.tool_path)=="Guide.md" && m.tool_offset==0 && restored.txt(m.timestamp)=="done" &&
            ((restored.txt(m.title)=="create_file" && m.delta_add==3 && m.delta_del==0) ||
             (restored.txt(m.title)=="edit_file" && m.delta_add==2 && m.delta_del==1)),"fork or restored write metadata");
        count++;
    }
    assert_true(count==4,"saved changes missing from original or fork");
    var elsewhere=kgame::AppState {..};
    elsewhere.kar_store_dir=elsewhere.put_txt(path);
    let _=kgame::load_kar_chats_for_worktree(elsewhere,2,other);
    assert_true(elsewhere.messages.len==4 && elsewhere.messages[2].tool_path.len==0 && elsewhere.messages[3].tool_path.len==0,
        "cross-project write activated unrelated file");
    kgame::out_line("PASS Kar create, edit, private output exclusion, same and unrelated project forks");
}

fn require_write_fixture_dirs(path:const u8[:],dir:const u8[:],other:const u8[:]) {
    assert_true(make_dir(path) && make_dir(dir) && make_dir(other) &&
        write_file(str(other,"/Guide.md"),"unrelated"),"write activity fixture directories");
}
