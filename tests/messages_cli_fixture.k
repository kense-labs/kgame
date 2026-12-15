namespace messages_cli_fixture;
import kwrok;
import std;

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
    require(job.thinking.len==0 && job.answer.len==0 && job.reasoning_since_ms==130 &&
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
    require(job.answer.data[..job.answer.len]=="哈哈！","lost a repeated token or replayed a full packet");
    let tool="{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_start\",\"content_block\":{\"type\":\"tool_use\"}}}\n";
    let args="{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_delta\",\"delta\":{\"type\":\"input_json_delta\",\"partial_json\":\"private-marker\",\"text\":\"private-marker\"}}}\n";
    let child="{\"type\":\"assistant\",\"session_id\":\"other-session\",\"parent_tool_use_id\":\"tool1\",\"message\":{\"content\":[{\"type\":\"text\",\"text\":\"private-marker\"}]}}\n";
    let _=kwrok::process_stream_lines(app,job,str(tool,args,stop,child),530);
    let second="{\"type\":\"stream_event\",\"event\":{\"type\":\"message_start\",\"message\":{\"id\":\"m2\"}}}\n";
    let tail="{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_delta\",\"delta\":{\"type\":\"text_delta\",\"text\":\"收到\"}}}\n";
    let packet="{\"type\":\"assistant\",\"message\":{\"id\":\"m2\",\"content\":[{\"type\":\"text\",\"text\":\"收到\"}]}}\n";
    let final="{\"type\":\"result\",\"is_error\":false,\"result\":\"收到\"}\n";
    let _=kwrok::process_stream_lines(app,job,str(second,open,tail,stop,packet,final),540);
    require(job.answer.data[..job.answer.len]=="哈哈！收到" && job.thinking.len==0 && !job.failed &&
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
    require(job.answer.data[..job.answer.len]=="first answer","assistant snapshot fallback");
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
}

fn test_messages_cli() {
    for backend in [6,kwrok::GROK_BACKEND] {
        exercise_messages(backend);
        exercise_fallback(backend);
        exercise_error(backend,"{\"type\":\"result\",\"is_error\":true,\"result\":\"session expired\"}\n","session expired");
        exercise_error(backend,"{\"type\":\"result\",\"errors\":[\"offline\",{\"message\":\"quota exceeded\"}],\"result\":\"discard\"}\n","quota exceeded");
        exercise_error(backend,"{\"type\":\"stream_event\",\"event\":{\"type\":\"error\",\"error\":{\"message\":\"unavailable\"}}}\n","unavailable");
    }
    kwrok::out_line("PASS offline Claude/Grok deltas, snapshots, duration signals, errors and session isolation");
}
