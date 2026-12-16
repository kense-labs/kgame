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

fn exercise_tools(backend:i64) {
    var app=kwrok::AppState {..};
    var job=kwrok::LiveAiStream {backend:backend,session_id:11,msg_id:41,kar_turn:1,thread_id:app.put_txt("mine"),..};
    defer kwrok::cleanup_stream(app,job);
    let start="{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_start\",\"content_block\":{\"type\":\"tool_use\",\"id\":\"a\",\"name\":\"Read\"}}}\n";
    let stop="{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_stop\"}}\n";
    let snapshot="{\"type\":\"assistant\",\"message\":{\"content\":[{\"type\":\"tool_use\",\"id\":\"a\",\"name\":\"Read\",\"input\":{\"file_path\":\"private-dir/文稿.md\"}},{\"type\":\"tool_use\",\"id\":\"b\",\"name\":\"Bash\",\"input\":{\"command\":\"private-command\"}}]}}\n";
    let wrong="{\"type\":\"user\",\"session_id\":\"foreign\",\"message\":{\"content\":[{\"type\":\"tool_result\",\"tool_use_id\":\"a\"}]}}\n";
    require(kwrok::process_stream_lines(app,job,str(start,stop,snapshot,snapshot,wrong),10) &&
        job.active_tools==2 && job.tool_rows==2 && app.messages.len==2 && app.txt(job.thread_id)=="mine" &&
        app.txt(app.messages[0].timestamp)=="running" && app.txt(app.messages[0].tool_subject)=="文稿.md",
        "tool block end, duplicate snapshot, filename enrichment or session isolation");
    let results="{\"type\":\"user\",\"message\":{\"content\":[{\"type\":\"tool_result\",\"tool_use_id\":\"b\",\"is_error\":true,\"content\":\"private-out\"},{\"type\":\"tool_result\",\"tool_use_id\":\"a\",\"content\":\"private-text\"}]}}\n";
    require(kwrok::process_stream_lines(app,job,str(results,results,start),20) &&
        job.active_tools==0 && app.messages.len==2 && app.txt(app.messages[0].timestamp)=="done" &&
        app.txt(app.messages[1].timestamp)=="error" && job.answer.len==0 &&
        !kwrok::str_contains_ci(app.arena_bytes,"private-"),"tool states replayed or leaked command or result content");
    let reply="{\"type\":\"assistant\",\"message\":{\"id\":\"mixed\",\"content\":[{\"type\":\"text\",\"text\":\"先读\"},{\"type\":\"tool_use\",\"id\":\"c\",\"name\":\"Read\",\"input\":{\"file_path\":\"Guide.md\",\"offset\":3,\"limit\":400}},{\"type\":\"text\",\"text\":\"完成\"}]}}\n";
    require(kwrok::process_stream_lines(app,job,reply,25) && app.messages.len==3 &&
        app.messages[2].tool_offset==6 && app.messages[2].tool_line==3 && app.messages[2].tool_last==0 &&
        app.messages[2].tool_path.len==0 && job.answer.data[..job.answer.len]=="先读完成",
        "tool location in a full assistant snapshot or guessed end line");
    let result_only="{\"type\":\"result\",\"result\":\"补充\"}\n";
    let finish="{\"type\":\"user\",\"message\":{\"content\":[{\"type\":\"tool_result\",\"tool_use_id\":\"c\"}]}}\n";
    let _=kwrok::process_stream_lines(app,job,str(finish,result_only,result_only),26);
    require(job.answer.data[..job.answer.len]=="先读完成补充" && job.active_tools==0,"result after tools lost or repeated");
    var other=kwrok::LiveAiStream {backend:backend,session_id:12,msg_id:42,kar_turn:1,..};
    defer kwrok::cleanup_stream(app,other);
    let _=kwrok::process_stream_lines(app,other,start,30);
    kwrok::cli_close_activity(app,other,true,false);
    require(app.messages.len==4 && app.txt(app.messages[3].timestamp)=="stopped" &&
        app.txt(app.messages[0].timestamp)=="done","stopping a parallel tool affected another session");
}

fn exercise_grok_reads() {
    var app=kwrok::AppState {..};
    let provider=kwrok::backend_to_provider(kwrok::GROK_BACKEND);
    app.active_worktree_id=1;
    app.sessions.push(kwrok::SessionInfo {id:11,worktree_id:1,provider:provider,..});
    let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"Reply",provider,11,-1);
    var job=kwrok::LiveAiStream {backend:kwrok::GROK_BACKEND,session_id:11,msg_id:41,kar_turn:1,..};
    defer kwrok::cleanup_stream(app,job);
    let thinking="{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_start\",\"content_block\":{\"type\":\"thinking\"}}}\n";
    let progress="{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_start\",\"content_block\":{\"type\":\"text\",\"text\":\"读取 *资料*\"}}}\n";
    let start="{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_start\",\"index\":2,\"content_block\":{\"type\":\"tool_use\",\"name\":\"read_file\",\"id\":\"a\",\"input\":{}}}}\n";
    let arg="{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_delta\",\"index\":2,\"delta\":{\"type\":\"input_json_delta\",\"partial_json\":";
    let stop="{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_stop\",\"index\":2}}\n";
    let _=kwrok::process_stream_lines(app,job,thinking,100);
    let _=kwrok::process_stream_lines(app,job,str(progress,start,arg,kwrok::kar_json_quote("{\"target_file\":\"private-dir/文"),"}}}\n"),1200);
    let before=job.answer.len;
    let _=kwrok::process_stream_lines(app,job,str(arg,kwrok::kar_json_quote("稿.md\",\"offset\":2,\"limit\":500}"),"}}}\n",stop),1210);
    require(app.messages.len==2 && app.messages[0].reasoning_ms==1100 && app.txt(app.messages[1].tool_subject)=="文稿.md" &&
        app.messages[1].tool_line==2 && app.messages[1].tool_last==0 && job.active_tools==1,
        "fragmented Grok read lost its filename, guessed a range or ended prematurely");
    let snapshot="{\"type\":\"assistant\",\"message\":{\"content\":[{\"type\":\"tool_use\",\"id\":\"a\",\"name\":\"read_file\",\"input\":{\"target_file\":\"private-dir/文稿.md\"}},{\"type\":\"tool_use\",\"id\":\"b\",\"name\":\"list_dir\",\"input\":{\"target_directory\":\"private-dir/Kwork\"}}]}}\n";
    let _=kwrok::process_stream_lines(app,job,snapshot,1300);
    require(job.active_tools==2 && app.messages.len==3 && app.messages[2].tool_offset==before &&
        job.tool_boundary==before && app.txt(app.messages[2].title)=="list_files" &&
        app.txt(app.messages[2].tool_subject)=="Kwork" && app.messages[2].tool_path.len==0,
        "Grok list_dir lost its directory or acquired a file link");
    let result=kwrok::kar_json_quote("{\"FileContent\":{\"offset\":2,\"total_lines\":10,\"content\":\"2→private-text\\n3→private-body\"}}");
    let packet=str("{\"type\":\"user\",\"message\":{\"content\":[{\"type\":\"tool_result\",\"tool_use_id\":\"b\"},{\"type\":\"tool_result\",\"tool_use_id\":\"a\",\"content\":",result,"}]}}\n");
    let _=kwrok::process_stream_lines(app,job,str(packet,thinking),1400);
    require(job.active_tools==0 && app.messages.len==4 && app.messages[1].tool_last==3 &&
        app.messages[3].id==job.think_id && !kwrok::str_contains_ci(app.arena_bytes,"private-"),
        "Grok result range, phase placement or activity privacy");
    let _=kwrok::process_stream_lines(app,job,"{\"type\":\"result\",\"result\":\"\\n\\n已读完。\"}\n",3600);
    require(job.reasoning_ms==2200,"post-tool thinking inherited an earlier phase");
    require(job.answer.data[..job.answer.len]=="读取 *资料*\n\n已读完。","post-tool text replayed the preface");
    require(kwrok::chat_reveal_end(app,11,41,1,job.answer.len)==before+2+3,
        "post-tool text skipped its first frame");
}

fn exercise_reveal(backend:i64) {
    var app=kwrok::AppState {..};
    let provider=kwrok::backend_to_provider(backend);
    app.active_worktree_id=1;
    app.sessions.push(kwrok::SessionInfo {id:11,worktree_id:1,provider:provider,..});
    let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"Reply",provider,11,-1);
    var job=kwrok::LiveAiStream {backend:backend,session_id:11,msg_id:41,kar_turn:1,..};
    defer kwrok::cleanup_stream(app,job);
    let packet=if backend==1 { "data: {\"choices\":[{\"delta\":{\"content\":\"先\"}}]}\ndata: {\"choices\":[{\"delta\":{\"content\":\"检查。\"}}]}\n" }
        else if backend==7 { "{\"type\":\"item.completed\",\"item\":{\"type\":\"agent_message\",\"text\":\"先检查。\"}}\n" }
        else { "{\"type\":\"result\",\"result\":\"先检查。\"}\n" };
    require(kwrok::process_stream_lines(app,job,packet,100) && job.answer.data[..job.answer.len]=="先检查。" &&
        job.think_id<0 && job.reasoning_since_ms<0,"snapshot altered or reasoning invented");
    let size=job.answer.len;
    require(kwrok::chat_reveal_end(app,11,41,1,size)==3 && kwrok::chat_reveal_end(app,11,41,2,size)==size &&
        !kwrok::chat_reveal_tick(app,101,false),"first Chinese cluster or wrong turn");
    require(kwrok::chat_reveal_tick(app,160,false) && kwrok::chat_reveal_end(app,11,41,1,size)==6 &&
        app.sessions[0].new_output,"reply frame or follow signal missing");
    require(kwrok::chat_reveal_tick(app,500,false) && kwrok::chat_reveal_end(app,11,41,1,size)==size &&
        !kwrok::chat_reveal_tick(app,501,false),"snapshot did not settle");
    let cluster="👩‍💻";
    let joined=str(cluster,"你好");
    kwrok::chat_reveal_batch(app,11,42,2,joined,0,600);
    require(kwrok::chat_reveal_end(app,11,42,2,joined.len)==cluster.len &&
        kwrok::chat_reveal_tick(app,601,true) && app.chat_reveal.session<0,"split emoji or selection kept animating");
    kwrok::chat_reveal_batch(app,11,43,3,"[link](a.md)",0,700);
    require(app.chat_reveal.session<0,"partial file link painted");
    kwrok::chat_reveal_batch(app,11,44,4,"你好",0,800);
    kwrok::chat_reveal_batch(app,11,44,4,"你好世界",6,820);
    require(kwrok::chat_reveal_tick(app,855,false) && kwrok::chat_reveal_end(app,11,44,4,12)==6,
        "back-to-back packets replayed or starved");
    kwrok::chat_reveal_cancel(app,11);
    require(kwrok::chat_reveal_end(app,11,44,4,12)==12,"stop left a partial reply");
    var prose=str("第一段。\n\n");
    for _ in 0..260 { prose.append("第二段。"); }
    kwrok::chat_reveal_batch(app,11,47,6,prose,0,860);
    kwrok::chat_reveal_batch(app,12,47,6,"后台",0,861);
    require(kwrok::chat_reveal_end(app,12,47,6,6)==6 && kwrok::chat_reveal_end(app,11,47,6,prose.len)==3 &&
        kwrok::chat_reveal_tick(app,1060,false),"background session displaced long snapshot");
    let partial=kwrok::chat_reveal_end(app,11,47,6,prose.len);
    require(partial>3 && partial<prose.len && partial%3==2 &&
        kwrok::chat_reveal_tick(app,1260,false) && app.chat_reveal.session<0,"long snapshot or UTF-8 boundary");
    app.reduced_motion=true;
    kwrok::chat_reveal_batch(app,11,45,5,"你好世界",0,900);
    require(app.chat_reveal.session<0,"reduced motion ignored");
    if backend==7 {
        let start="{\"type\":\"item.started\",\"item\":{\"type\":\"reasoning\"}}\n";
        let done="{\"type\":\"item.completed\",\"item\":{\"type\":\"reasoning\",\"text\":\"private-marker\"}}\n";
        require(kwrok::process_stream_lines(app,job,start,1000) && job.reasoning_since_ms==1000 &&
            kwrok::process_stream_lines(app,job,done,1200) && job.reasoning_ms==200 &&
            job.thinking.len==0 && !kwrok::str_contains_ci(app.arena_bytes,"private-marker"),
            "legacy Codex reasoning signal or privacy");
    }
}

fn test_messages_cli() {
    exercise_grok_reads();
    for backend in [1,6,7,kwrok::GROK_BACKEND] { exercise_reveal(backend); }
    kwrok::out_line("PASS CLI snapshot presentation, Unicode, reduced motion and interruption");
    require(kwrok::cli_auth_error("401 Unauthorized") && kwrok::cli_auth_error("Please log out and sign in again.") &&
        !kwrok::cli_auth_error("403 Forbidden: model not allowed"),"CLI authorization error classification");
    for backend in [6,kwrok::GROK_BACKEND] {
        exercise_messages(backend);
        exercise_tools(backend);
        exercise_fallback(backend);
        exercise_error(backend,"{\"type\":\"result\",\"is_error\":true,\"result\":\"session expired\"}\n","session expired");
        exercise_error(backend,"{\"type\":\"result\",\"errors\":[\"offline\",{\"message\":\"quota exceeded\"}],\"result\":\"discard\"}\n","quota exceeded");
        exercise_error(backend,"{\"type\":\"stream_event\",\"event\":{\"type\":\"error\",\"error\":{\"message\":\"unavailable\"}}}\n","unavailable");
    }
    kwrok::out_line("PASS Claude/Grok tool starts, snapshots, results, cancellation and privacy");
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
    require(!kwrok::str_contains_ci(app.txt(app.messages[app.messages.len-1].body),"model not allowed"),
        "CLI diagnostics leaked into assistant text");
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

fn exercise_writes(store:const u8[:],backend:i64) {
    let dir=str(store,"/cli-write-",backend);
    require(make_dir(dir),"CLI write fixture directory");
    var app=kwrok::AppState {..};
    app.worktrees.push(kwrok::WorktreeInfo {id:1,path:app.put_txt(dir),..});
    app.sessions.push(kwrok::SessionInfo {id:2,worktree_id:1,..});
    var job=kwrok::LiveAiStream {backend:backend,session_id:2,msg_id:303,kar_turn:1,cwd_path:app.put_txt(dir),..};
    defer kwrok::cleanup_stream(app,job);
    let start="{\"type\":\"assistant\",\"message\":{\"content\":[{\"type\":\"tool_use\",\"name\":\"Write\",\"id\":\"write\",\"input\":{\"file_path\":\"Guide.md\",\"content\":\"private-body\"}}]}}\n";
    let done="{\"type\":\"user\",\"message\":{\"content\":[{\"type\":\"tool_result\",\"tool_use_id\":\"write\",\"content\":\"private-output\"}]}}\n";
    require(kwrok::process_stream_lines(app,job,start,1) && app.messages.len==1 && app.messages[0].tool_path.len==0 &&
        write_file(str(dir,"/Guide.md"),"private-body\nsecond"),"pending write linked or ignored");
    require(kwrok::process_stream_lines(app,job,done,2) && app.txt(app.messages[0].title)=="create_file" &&
        app.txt(app.messages[0].tool_path)=="Guide.md" && app.messages[0].delta_add==2,"write result or unterminated line count");
    let edit="{\"type\":\"assistant\",\"message\":{\"content\":[{\"type\":\"tool_use\",\"name\":\"Edit\",\"id\":\"edit\",\"input\":{\"file_path\":\"Guide.md\"}}]}}\n";
    let edited="{\"type\":\"user\",\"tool_use_result\":{\"filePath\":\"Guide.md\",\"structuredPatch\":[{\"lines\":[\" private-body\",\"-second\",\"+third\",\"+fourth\"]}]},\"message\":{\"content\":[{\"type\":\"tool_result\",\"tool_use_id\":\"edit\"}]}}\n";
    require(kwrok::process_stream_lines(app,job,str(edit,edited),3) && app.messages.len==2 &&
        app.txt(app.messages[1].title)=="edit_file" && app.txt(app.messages[1].tool_path)=="Guide.md" &&
        app.messages[1].delta_add==2 && app.messages[1].delta_del==1 && !kwrok::str_contains_ci(app.arena_bytes,"private-"),
        "edit counts or leaked patch");
    let create="{\"type\":\"assistant\",\"message\":{\"content\":[{\"type\":\"tool_use\",\"name\":\"Write\",\"id\":\"batch\",\"input\":{\"file_path\":\"Batch.md\"}}]}}\n";
    let result="{\"type\":\"user\",\"tool_use_result\":{\"type\":\"create\",\"filePath\":\"Batch.md\",\"content\":\"first\\nsecond\"},\"message\":{\"content\":[{\"type\":\"tool_result\",\"tool_use_id\":\"batch\"}]}}\n";
    require(kwrok::process_stream_lines(app,job,create,4) && write_file(str(dir,"/Batch.md"),"first\nsecond\nthird") &&
        kwrok::process_stream_lines(app,job,result,5) && app.messages.len==3 &&
        app.messages[2].delta_add==2,"late create used the current file instead of its original result");
}
