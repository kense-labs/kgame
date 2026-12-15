namespace messages_cli_fixture;
import kwrok;
import std;
import os;

fn require(ok:bool,why:const u8[:]) { if !ok { abort(why); } }

// Synthetic NDJSON through the same read buffer as a CLI subprocess. No
// executable, user session, network connection or on-disk conversation.
fn exercise_messages(backend:i64) {
    var app=kwrok::AppState {..};
    app.sessions.push(kwrok::SessionInfo {id:11,provider:kwrok::backend_to_provider(backend),..});
    var job=kwrok::LiveAiStream {backend:backend,session_id:11,msg_id:41,kar_turn:1,..};
    defer kwrok::cleanup_stream(app,job);
    let init="{\"type\":\"system\",\"subtype\":\"init\",\"session_id\":\"fixture-session\"}\n";
    let _=kwrok::process_stream_lines(app,job,init,100);
    require(app.txt(job.thread_id)=="fixture-session" && app.txt(app.sessions[0].kar_thread_id)=="fixture-session",
        "CLI session was not bound to its owner");
    let begin="{\"type\":\"stream_event\",\"event\":{\"type\":\"message_start\",\"message\":{\"id\":\"m1\"}}}\n";
    let thinking="{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_start\",\"content_block\":{\"type\":\"thinking\"}}}\n";
    require(kwrok::process_stream_lines(app,job,str(begin,thinking),130),"thinking event did not refresh the view");
    let private_delta="{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_delta\",\"delta\":{\"type\":\"thinking_delta\",\"thinking\":\"private-marker\",\"text\":\"private-marker\"}}}\n";
    let _=kwrok::process_stream_lines(app,job,private_delta,310);
    require(job.thinking.len==0 && job.answer.len==0 && job.reasoning_since_ms==130 && job.last_progress_ms==310 &&
        app.messages.len==1 && app.messages[0].kind==kwrok::MsgKind.ReasoningFold,
        "thinking content retained or timer reset");
    let stop="{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_stop\"}}\n";
    let _=kwrok::process_stream_lines(app,job,stop,480);
    kwrok::store_stream_reasoning(app,job);
    require(job.reasoning_since_ms<0 && app.messages[0].reasoning_ms==350 && app.messages[0].body.len==0,
        "duration-only CLI event was not measured");
    let open="{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_start\",\"content_block\":{\"type\":\"text\"}}}\n";
    let one="{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_delta\",\"delta\":{\"type\":\"text_delta\",\"text\":\"哈\"}}}\n";
    let _=kwrok::process_stream_lines(app,job,open,490);
    let split=one.len-6;
    let _=kwrok::process_stream_lines(app,job,one[..split],491);
    require(job.answer.len==0,"partial JSON was presented before its newline");
    require(kwrok::process_stream_lines(app,job,one[split..],495) && job.answer.data[..job.answer.len]=="哈",
        "first token was buffered until the final packet");
    let full="{\"type\":\"assistant\",\"message\":{\"id\":\"m1\",\"content\":[{\"type\":\"thinking\",\"thinking\":\"private-marker\",\"text\":\"private-marker\"},{\"type\":\"text\",\"text\":\"哈哈！\"}]}}\n";
    let _=kwrok::process_stream_lines(app,job,str(one,stop,full,full),520);
    require(job.answer.data[..job.answer.len]=="哈哈！" && job.messages_cli.stream_open,
        "lost a repeated token, replayed a full packet or closed a message at block end");
    let tool="{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_start\",\"content_block\":{\"type\":\"tool_use\"}}}\n";
    let args="{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_delta\",\"delta\":{\"type\":\"input_json_delta\",\"partial_json\":\"private-marker\",\"text\":\"private-marker\"}}}\n";
    let child="{\"type\":\"assistant\",\"session_id\":\"other-session\",\"parent_tool_use_id\":\"tool1\",\"message\":{\"content\":[{\"type\":\"text\",\"text\":\"private-marker\"}]}}\n";
    let _=kwrok::process_stream_lines(app,job,str(tool,args,stop,child),530);
    let second="{\"type\":\"stream_event\",\"event\":{\"type\":\"message_start\",\"message\":{\"id\":\"m2\"}}}\n";
    let tail="{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_delta\",\"delta\":{\"type\":\"text_delta\",\"text\":\"收到\"}}}\n";
    let packet="{\"type\":\"assistant\",\"message\":{\"id\":\"m2\",\"content\":[{\"type\":\"text\",\"text\":\"收到\"}]}}\n";
    let final="{\"type\":\"result\",\"is_error\":false,\"result\":\"收到\"}\n";
    let _=kwrok::process_stream_lines(app,job,str(second,open,tail,stop,packet,final),540);
    require(job.answer.data[..job.answer.len]=="哈哈！收到" && job.thinking.len==0 && !job.failed && !job.messages_cli.stream_open &&
        app.txt(job.thread_id)=="fixture-session" && !kwrok::str_contains_ci(app.arena_bytes,"private-marker"),
        "nested output, repeated result or hidden content leaked into the session");
}

fn exercise_fallback(backend:i64) {
    var app=kwrok::AppState {..};
    var job=kwrok::LiveAiStream {backend:backend,session_id:11,..};
    defer kwrok::cleanup_stream(app,job);
    let full="{\"type\":\"assistant\",\"message\":{\"id\":\"m1\",\"content\":[{\"type\":\"text\",\"text\":\"first \"},{\"type\":\"tool_use\",\"text\":\"ignore\"},{\"type\":\"text\",\"text\":\"answer\"}]}}\n";
    let result="{\"type\":\"result\",\"is_error\":false,\"result\":\"first answer\"}\n";
    let _=kwrok::process_stream_lines(app,job,str(full,result),1);
    require(job.answer.data[..job.answer.len]=="first answer" && !job.messages_cli.stream_open,"assistant snapshot fallback");
    let next_message="{\"type\":\"stream_event\",\"event\":{\"type\":\"message_start\",\"message\":{\"id\":\"m2\"}}}\n";
    let final="{\"type\":\"result\",\"result\":\"完成\"}\n";
    let _=kwrok::process_stream_lines(app,job,str(next_message,final,final),2);
    require(job.answer.data[..job.answer.len]=="first answer完成","missing or replayed final message after tool");
    var result_only=kwrok::LiveAiStream {backend:backend,session_id:11,..};
    defer kwrok::cleanup_stream(app,result_only);
    let _=kwrok::process_stream_lines(app,result_only,result,2);
    require(result_only.answer.data[..result_only.answer.len]=="first answer","result-only fallback");
}

fn exercise_error(backend:i64,line:const u8[:],expected:const u8[:]) {
    var app=kwrok::AppState {..};
    var job=kwrok::LiveAiStream {backend:backend,session_id:11,..};
    defer kwrok::cleanup_stream(app,job);
    require(kwrok::process_stream_lines(app,job,line,1) && job.failed && job.answer.len==0 &&
        kwrok::str_contains_ci(job.err_buf.data[..job.err_buf.len],expected),"CLI error displayed as an assistant reply");
    let _=kwrok::process_stream_lines(app,job,
        "{\"type\":\"stream_event\",\"event\":{\"type\":\"message_start\",\"message\":{\"id\":\"retry\"}}}\n",150000);
    require(job.last_progress_ms==0 && kwrok::stream_timed_out(job,180000),"failed CLI extended its deadline");
}

fn test_messages_cli() {
    require(kwrok::cli_auth_error("401 Unauthorized") && kwrok::cli_auth_error("Please log out and sign in again.") &&
        !kwrok::cli_auth_error("403 Forbidden: model not allowed"),"CLI authorization error classification");
    for backend in [6,kwrok::GROK_BACKEND] {
        exercise_messages(backend);
        exercise_fallback(backend);
        exercise_error(backend,"{\"type\":\"result\",\"is_error\":true,\"result\":\"session expired\"}\n","session expired");
        exercise_error(backend,"{\"type\":\"result\",\"errors\":[\"offline\",{\"message\":\"quota exceeded\"}],\"result\":\"discard\"}\n","quota exceeded");
        exercise_error(backend,"{\"type\":\"stream_event\",\"event\":{\"type\":\"error\",\"error\":{\"message\":\"unavailable\"}}}\n","unavailable");
    }
    kwrok::out_line("PASS offline Claude/Grok deltas, snapshots, duration signals, errors and session isolation");
}

fn run_case(app:kwrok::AppState&,dir:const u8[:],mode:const u8[:]) {
    require(kwrok::run_assistant_turn(app,311,mode,dir,100),"offline CLI case did not launch");
    for i in 0..300 {
        let _=kwrok::poll_ai_stream(app,120+i*10);
        if app.streams.len==0 { return; }
        sleep_ms(5);
    }
    abort("CLI fixture did not exit");
}

fn verify_probe(app:kwrok::AppState&) {
    require(kwrok::provider_login_busy() && kwrok::model_configured(app,6),
        "rechecking credentials disabled the current model before confirmation");
    for i in 0..300 {
        let _=kwrok::provider_login_tick(app,3500+i*10);
        if !kwrok::provider_login_busy() { return; }
        sleep_ms(5);
    }
    abort("offline login recheck did not exit");
}

fn test_cli_failures(store:const u8[:]) {
    let dir=str(store,"/cli-failures");
    let exe=str(dir,"/claude");
    let unknown=str(exe,".unknown");
    let signed=str(exe,".signed");
    let program=str("#!/bin/sh\n",
        "if [ \"$1\" = auth ]; then\n",
        "  [ \"$2\" = status ] || exit 3\n",
        "  if [ -f \"$0.unknown\" ]; then exit 2; fi\n",
        "  if [ -f \"$0.signed\" ]; then exit 0; fi\n",
        "  exit 1\nfi\n",
        "case \"$4\" in\n",
        "  auth) echo '{\"type\":\"result\",\"is_error\":true,\"result\":\"session expired\"}'; exit 1 ;;\n",
        "  network) echo '{\"type\":\"result\",\"is_error\":true,\"result\":\"network unavailable\"}'; exit 1 ;;\n",
        "  reject) echo '{\"type\":\"result\",\"is_error\":true,\"result\":\"model not allowed\"}'; exit 1 ;;\n",
        "esac\n",
        "echo '{\"type\":\"stream_event\",\"event\":{\"type\":\"message_start\",\"message\":{\"id\":\"m1\"}}}'\n",
        "echo '{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_delta\",\"delta\":{\"type\":\"text_delta\",\"text\":\"partial\"}}}'\n",
        "if [ \"$4\" = complete ]; then echo '{\"type\":\"stream_event\",\"event\":{\"type\":\"message_stop\"}}'; fi\n",
        "exit 0\n");
    require(make_dir(dir) && write_file(exe,program) && chmod(exe,448) && kwrok::provider_cli_valid(6,exe),
        "offline CLI failure fixture");
    defer kwrok::provider_login_stop();
    var app=kwrok::AppState {..};
    app.kar_store_dir=app.put_txt(dir);
    app.enabled_clis=1;
    app.provider_cfg.active_backend=0;
    app.provider_cfg.models[6]=app.put_txt("fixture");
    app.runtimes.push(kwrok::DetectedRuntime {backend_id:6,available:true,bin_path:app.put_txt(exe),
        cli_status:kwrok::CliStatus.SignedIn,..});
    app.sessions.push(kwrok::SessionInfo {id:311,provider:kwrok::backend_to_provider(6),model:app.put_txt("fixture"),..});
    run_case(app,dir,"complete");
    require(app.sessions[0].status==kwrok::AgentStatus.Ready && !kwrok::provider_login_busy(),"message_stop failed");
    run_case(app,dir,"interrupted");
    let last=app.messages[app.messages.len-1];
    require(app.sessions[0].status==kwrok::AgentStatus.Error && app.txt(last.body)=="partial" &&
        app.txt(last.timestamp)=="error" && !last.canvas && app.toast_is_warning &&
        kwrok::str_contains_ci(app.txt(app.toast_text),"CLI") && !kwrok::provider_login_busy(),
        "truncated stream reported success or lost the partial answer");
    run_case(app,dir,"network");
    require(!kwrok::provider_login_busy() && kwrok::model_configured(app,6),"network failure changed CLI login");
    run_case(app,dir,"reject");
    require(!kwrok::provider_login_busy() && kwrok::model_configured(app,6),"model denial changed CLI login");
    require(write_file(unknown,"1"),"mark an inconclusive check");
    run_case(app,dir,"auth");
    verify_probe(app);
    require(kwrok::model_configured(app,6) && delete_file(unknown) && write_file(signed,"1"),
        "inconclusive recheck discarded the login");
    run_case(app,dir,"auth");
    verify_probe(app);
    require(kwrok::model_configured(app,6) && delete_file(signed),"valid CLI login discarded");
    run_case(app,dir,"auth");
    verify_probe(app);
    require(!kwrok::model_configured(app,6) && app.runtimes[0].cli_status==kwrok::CliStatus.SignedOut &&
        app.enabled_clis==1 && app.provider_cfg.active_backend==0 && kwrok::chat_backend(app,311)==6,
        "expired login remained usable or switched providers");
    kwrok::provider_login_recheck(app,6,app.runtimes[0].bin_path,7000);
    require(!kwrok::provider_login_busy(),"signed-out CLI was reactivated");
    kwrok::out_line("PASS offline CLI truncated streams, login expiry and inconclusive credential rechecks");
}
