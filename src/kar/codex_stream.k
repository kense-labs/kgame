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
    turn_id:Span,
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
    codex_queue(job.codex,"{\"id\":1,\"method\":\"initialize\",\"params\":{\"clientInfo\":{\"name\":\"kwork\",\"title\":\"Kwork\",\"version\":\"0.3.1\"}}}");
    true
}

fn codex_fail(job:LiveAiStream&,msg:const u8[:]) -> bool {
    job.failed=true;
    if job.err_buf.len==0 { stream_append(job.err_buf,msg); }
    codex_close(job.codex);
    true
}

fn codex_turn_matches(app:AppState&,job:LiveAiStream,params:json::Node?) -> bool {
    if job.codex.turn_id.len==0 { return true; }
    let id=kar_json_field(params,"turnId");
    if id.len>0 && id!=app.txt(job.codex.turn_id) { return false; }
    let nested=kar_json_field(json::member(params,"turn"),"id");
    nested.len==0 || nested==app.txt(job.codex.turn_id)
}

fn codex_activity_state(item:json::Node?,done:bool) -> const u8[:] {
    let status=kar_json_field(item,"status");
    if status=="interrupted" || status=="cancelled" || status=="canceled" { return "stopped"; }
    let code,has_code=json::as_i64(json::member(item,"exitCode"));
    let legacy,has_legacy=json::as_i64(json::member(item,"exit_code"));
    let ok,has_ok=json::as_bool(json::member(item,"success"));
    let err=json::member(item,"error");
    if err {
        match err.val { Null => {}, _ => { return "error"; }, }
    }
    if (has_code && code!=0) || (has_legacy && legacy!=0) || (has_ok && !ok) ||
       status=="failed" || status=="declined" || status=="error" { return "error"; }
    if !done { return "running"; }
    if status=="completed" || status=="success" || status=="succeeded" || status=="" { return "done"; }
    "stopped"
}

// Only consume structured actions. In particular never infer file reads by
// parsing shell source, or copy item.command, arguments or output into chat.
fn codex_activity(app:AppState&,job:LiveAiStream&,item:json::Node?,kind:const u8[:],done:bool,now:i64) -> bool {
    let id=kar_json_field(item,"id");
    let state=codex_activity_state(item,done);
    var title=str("tool");
    var file=str("");
    var first:i64=0;
    var last:i64=0;
    if kind=="commandExecution" || kind=="command_execution" {
        title=str("command");
        let actions=json::member(item,if kind=="command_execution" { "command_actions" } else { "commandActions" });
        if actions {
            let action=actions.first;
            // A composite command must not be described as a single read.
            if action && !action.next {
                let op=kar_json_field(action,"type");
                if op=="read" {
                    title=str("read_file");
                    let path=kar_json_field(action,"path");
                    let cwd=kar_json_field(item,"cwd");
                    if path.len>0 && path[0]!='/' && cwd.len>0 {
                        file=str(cwd,"/",path);
                    } else { file=str(path); }
                    let begin,end=cli_read_lines(action);
                    first=begin;
                    last=end;
                } else if op=="search" { title=str("search"); }
                else if op=="listFiles" || op=="list_files" { title=str("list_files"); }
            }
        }
    } else if kind=="webSearch" || kind=="web_search" { title=str("search"); }
    else if kind=="fileChange" || kind=="file_change" {
        let changes=json::member(item,"changes");
        var count=0;
        var updated=false;
        if changes {
            var entry=changes.first;
            while entry && count<128 {
                let spec=json::member(entry,"kind");
                let explicit=kar_json_field(spec,"type");
                let simple=kar_json_field(entry,"kind");
                let op=if explicit.len>0 { explicit[..] } else { simple[..] };
                let moved=kar_json_field(spec,"movePath");
                let dest=kar_json_field(spec,"move_path");
                let path=kar_json_field(entry,"path");
                let target=if moved.len>0 { moved[..] } else if dest.len>0 { dest[..] } else { path[..] };
                let title=if op=="add" || op=="create" { "create_file" } else { "edit_file" };
                let diff,_=json::as_string(json::member(entry,"diff"));
                // An add can arrive after a later edit already reached disk.
                // Trust only a creation hunk, not arbitrary raw file contents.
                let creation=op=="add" || op=="create";
                var counts=if state=="done" && (op=="update" || creation) { tool_patch_delta(diff) } else { ToolChange {..} };
                if creation && (counts.del!=0 || counts.add==0 ||
                    !(str_contains_ci(diff,str("@@ -0,0 +1,",counts.add," @@")) ||
                      (counts.add==1 && str_contains_ci(diff,"@@ -0,0 +1 @@")))) { counts=ToolChange {..}; }
                let file=if op=="add" || op=="create" || op=="update" { target } else { "" };
                if cli_activity(app,job,id,title,file,state,now,0,0, -1,count,counts) { updated=true; }
                count++;
                entry .= entry.next;
            }
        }
        // The final packet may omit a list that appeared only at start.
        if state!="running" && count<128 {
            for part in count..128 {
                if !cli_activity(app,job,id,"","",state,now,0,0, -1,part) { break; }
                updated=true;
            }
        }
        if count>0 || updated { return updated; }
        title=str("edit_file");
    }
    else if kind=="mcpToolCall" || kind=="mcp_tool_call" { title=str("mcp"); }
    else if kind!="dynamicToolCall" && kind!="dynamic_tool_call" { return false; }
    cli_activity(app,job,id,title,file,state,now,first,last)
}

// Older installations already stream exec --json over a dedicated pipe.
fn codex_legacy_event(app:AppState&,job:LiveAiStream&,root:json::Node?,text:u8[>..]&,thread:u8[>..]&,now:i64) -> bool {
    let event=kar_json_field(root,"type");
    let tid=kar_json_field(root,"thread_id");
    if job.failed || (tid.len>0 && job.thread_id.len>0 && tid!=app.txt(job.thread_id)) { return false; }
    if event=="thread.started" {
        if !model_id_ok(tid) { return false; }
        thread.append(tid);
        return true;
    }
    if event=="turn.failed" { job.failed=true; return true; }
    if event!="item.started" && event!="item.updated" && event!="item.completed" { return false; }
    let item=json::member(root,"item");
    let kind=kar_json_field(item,"type");
    if kind=="reasoning" {
        // Legacy JSONL also reports reasoning starts. Never copy its text.
        if event=="item.completed" { stream_reasoning_end(job,now); }
        else { stream_reasoning_start(app,job,now); }
        return true;
    }
    if kind=="agent_message" && event=="item.completed" {
        text.append(kar_json_field(item,"text"));
        return text.len>0;
    }
    codex_activity(app,job,item,kind,event=="item.completed",now)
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
        } else {
            // New projects can default to read-only. Scope normal editing
            // to this worktree and leave any additional approval to Codex.
            line.append(",\"sandbox\":\"workspace-write\"");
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
    if number && result && id==3 {
        let turn=kar_json_field(json::member(result,"turn"),"id");
        if model_id_ok(turn) { job.codex.turn_id=app.put_txt(turn); }
        return false;
    }
    let tid=kar_json_field(params,"threadId");
    if tid.len==0 || tid!=app.txt(job.thread_id) || !codex_turn_matches(app,job,params) { return false; }
    if method=="turn/started" {
        let turn=kar_json_field(json::member(params,"turn"),"id");
        if job.codex.turn_id.len==0 && model_id_ok(turn) { job.codex.turn_id=app.put_txt(turn); }
        return false;
    }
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
    if (method=="item/started" || method=="item/completed") && kind!="reasoning" && kind!="agentMessage" {
        return codex_activity(app,job,item,kind,method=="item/completed",now);
    }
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
            // A corrected snapshot can have the original byte length but
            // different UTF-8 boundaries. Retire the old display offsets.
            if !str_starts_with(full,prior) { chat_reveal_cancel(app,job.session_id); }
            job.answer.len=job.codex.message_start;
            text.append(full);
            return true;
        }
    }
    false
}
