namespace kwrok;
import ffi;
import os;
import json;
import std;
import math;

// A dedicated stdio connection per turn. No shared socket, user prompt in
// argv, or global sink that could mix deltas from different worktrees.
extern fn codex_mkfifo(path:u8&,mode:u16) -> i32 = "mkfifo";
struct CodexConnection {
    active:bool=false, completed:bool=false,
    fd:i32= -1,
    pending:StreamBuffer, sent:i64=0,
    input:StreamBuffer,
    stage:i64=0, message_start:i64=0, deltas:i64=0,
}
fn codex_close(c:CodexConnection&) {
    if c.fd>=0 { let _=kar_c_close(c.fd); c.fd= -1; }
}
fn codex_queue(c:CodexConnection&,line:const u8[:]) {
    if c.sent==c.pending.len { c.sent=0; c.pending.len=0; }
    stream_append(c.pending,line);
    stream_append(c.pending,"\n");
}
fn codex_flush(c:CodexConnection&) {
    if c.fd<0 || c.sent>=c.pending.len { return; }
    let buf=c.pending.data[c.sent..min(c.sent+16384,c.pending.len)];
    let n=pty_write(c.fd,ffi::slice_ptr(buf),buf.len as u64);
    if n>0 { c.sent+=n; }
}
fn codex_start(job:LiveAiStream&,argv:u8[>..]&,dir:const u8[:],bin:const u8[:],
               prompt:const u8[:],files:const TurnFile[:],data:const u8[:]) -> bool {
    if dir.len==0 { return false; }
    let question=turn_text(prompt,files,data);
    let instruction=turn_instructions(job.policy);
    var input=str("[{\"type\":\"text\",\"text\":");
    if instruction.len>0 { json::format_string(input,str(instruction,"\n\n",question)); }
    else { json::format_string(input,question); }
    input.push('}');
    for i in files.len {
        if turn_bytes(data,files[i].mime)!="image/png" { continue; }
        let path=str(dir,"/",i,".png");
        if !turn_write(path,turn_bytes(data,files[i].bytes)) { return false; }
        input.append(",{\"type\":\"localImage\",\"path\":");
        json::format_string(input,path); input.push('}');
    }
    input.push(']');
    let pipe=str(dir,"/input");
    var name=str(pipe,"\0");
    if codex_mkfifo(name[0],384)!=0 { return false; }
    // The parent holds both ends so a failed launch never blocks open or
    // raises SIGPIPE. Close-on-exec lets the child observe EOF on completion.
    let fd=kar_c_open(name[0],0x1000006); // macOS O_CLOEXEC | O_NONBLOCK | O_RDWR
    if fd<0 { return false; }
    job.codex.fd=fd;
    job.codex.active=true;
    stream_append(job.codex.input,input);
    for arg in ["/bin/sh","-c","exec \"$@\" < \"$0\"",pipe,bin,"app-server","--stdio"] { argv_push(argv,arg); }
    argv_finish(argv);
    codex_queue(job.codex,"{\"id\":1,\"method\":\"initialize\",\"params\":{\"clientInfo\":{\"name\":\"kwork\",\"title\":\"Kwork\",\"version\":\"0.3.0\"}}}");
    true
}

fn codex_fail(job:LiveAiStream&,msg:const u8[:]) -> bool {
    job.failed=true;
    if job.err_buf.len==0 { stream_append(job.err_buf,msg); }
    codex_close(job.codex);
    true
}

// Only render assistant text and public reasoning summaries. Never reflect
// raw reasoning, command output or server diagnostics in the conversation.
fn codex_event(app:AppState&,job:LiveAiStream&,root:json::Node?,text:u8[>..]&,thread:u8[>..]&,now:i64) -> bool {
    if job.codex.fd<0 { return false; }
    let method=kar_json_field(root,"method");
    let params=json::member(root,"params");
    let id,number=json::as_i64(json::member(root,"id"));
    let result=json::member(root,"result");
    if method.len==0 && json::member(root,"error") {
        return codex_fail(job,"Codex could not start this turn. Check the selected model, login and session.");
    }
    if method.len>0 && json::member(root,"id") {
        // A background CLI must never confirm an approval on the user's behalf.
        return codex_fail(job,"Codex requires an interactive confirmation. No approval was granted.");
    }
    if number && result && id==1 && job.codex.stage==0 {
        codex_queue(job.codex,"{\"method\":\"initialized\",\"params\":{}}");
        let resume=job.thread_id.len>0;
        var line=str("{\"id\":2,\"method\":\"thread/",if resume { "resume" } else { "start" },"\",\"params\":{\"cwd\":",kar_json_quote(app.txt(job.cwd_path)),
            ",\"model\":",kar_json_quote(app.txt(job.model_name)));
        if resume { line.append(str(",\"threadId\":",kar_json_quote(app.txt(job.thread_id)))); }
        if job.policy.permission!=PermissionMode.FullAccess || job.policy.mode==DraftMode.Ask || job.policy.planning {
            line.append(",\"sandbox\":\"read-only\",\"approvalPolicy\":\"never\"");
        }
        line.append("}}");
        codex_queue(job.codex,line);
        job.codex.stage=1;
        return false;
    }
    if number && result && id==2 && job.codex.stage==1 {
        let tid=kar_json_field(json::member(result,"thread"),"id");
        if !model_id_ok(tid) || (job.thread_id.len>0 && tid!=app.txt(job.thread_id)) {
            return codex_fail(job,"Codex returned an unexpected conversation.");
        }
        thread.append(tid);
        var line=str("{\"id\":3,\"method\":\"turn/start\",\"params\":{\"threadId\":",kar_json_quote(tid),",\"input\":");
        line.append(job.codex.input.data[..job.codex.input.len]); line.append("}}");
        codex_queue(job.codex,line);
        job.codex.stage=2;
        return true;
    }
    if job.codex.stage<2 { return false; }
    let tid=kar_json_field(params,"threadId");
    if tid.len==0 || tid!=app.txt(job.thread_id) { return false; }
    if method=="error" {
        let retry,_=json::as_bool(json::member(params,"willRetry"));
        if retry { return false; }
        return codex_fail(job,"Codex could not complete this turn.");
    }
    if method=="turn/completed" {
        let turn=json::member(params,"turn");
        if kar_json_field(turn,"status")!="completed" { return codex_fail(job,"Codex stopped before completing this turn."); }
        job.codex.completed=true;
        codex_close(job.codex);
        return true;
    }
    if method=="thread/tokenUsage/updated" {
        let counts=json::member(params,"tokenUsage");
        let usage=json::member(counts,"last");
        let in_tok,_=json::as_i64(json::member(usage,"inputTokens"));
        let out_tok,_=json::as_i64(json::member(usage,"outputTokens"));
        job.in_tokens=max(job.in_tokens,in_tok);
        job.out_tokens=max(job.out_tokens,out_tok);
        let used,has_used=json::as_i64(json::member(usage,"totalTokens"));
        let limit,has_limit=json::as_i64(json::member(counts,"modelContextWindow"));
        if !has_limit || !has_used || limit<=0 || used<0 || used>limit { return false; }
        let si=find_session_idx(app,job.session_id);
        if si<0 || app.sessions[si].provider!=ProviderKind.CodexCli || app.txt(app.sessions[si].kar_thread_id)!=tid ||
            app.txt(app.sessions[si].model)!=app.txt(job.model_name) { return false; }
        app.sessions[si].context_window=ContextWindow {thread:job.thread_id,model:job.model_name,used:used,limit:limit};
        if app.context_panel.preview==job.session_id { app.context_panel.data=reported_context(app,si); }
        if app.context_panel.report==job.session_id { app.context_panel.report_data=reported_context(app,si); }
        return true;
    }
    let item=json::member(params,"item");
    let kind=kar_json_field(item,"type");
    if kind=="reasoning" {
        if method=="item/started" { stream_reasoning_start(app,job,now); }
        else if method=="item/completed" { stream_reasoning_end(job,now); }
        return true;
    }
    if method=="item/agentMessage/delta" {
        text.append(kar_json_field(params,"delta"));
        if text.len>0 { job.codex.deltas++; }
        return text.len>0;
    }
    if kind!="agentMessage" { return false; }
    if method=="item/started" {
        if job.answer.len>0 { stream_append(job.answer,"\n\n"); }
        job.codex.message_start=job.answer.len;
    } else if method=="item/completed" {
        let full=kar_json_field(item,"text");
        if full.len>0 {
            let prior=job.answer.data[job.codex.message_start..job.answer.len];
            if prior==full { return false; }
            job.answer.len=job.codex.message_start;
            text.append(full);
            return true;
        }
    }
    false
}
