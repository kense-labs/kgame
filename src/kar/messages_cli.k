namespace kgame;
import json;
import std;
import os;

// One invocation can produce several messages and several text blocks.
// Partial read/list arguments live only until the current block closes.
struct CliMessages {
    message_id:Span, message_at:i64=0, block_at:i64=0, partial:bool=false,
    stream_open:bool=false, after_tool:bool=false,
    read_id:Span, read_index:i64= -1, listing:bool=false, read_args:StreamBuffer=StreamBuffer {..},
}

fn cli_message_snapshot(job:LiveAiStream&,snapshot:const u8[:],result:bool,text:u8[>..]&) {
    if snapshot.len==0 { return; }
    let state=job.messages_cli;
    let answer=job.answer.data[..job.answer.len];
    if answer.len==0 || (!result && state.message_at==answer.len) {
        text.append(snapshot);
        return;
    }
    // A full packet may describe the whole reply, just the current
    // message, or the most recent content block. Recover a missing suffix
    // only when we can match its prefix. Never deduplicate individual deltas.
    for start in [if result { 0 } else { state.message_at },state.message_at,state.block_at] {
        if start>=answer.len { continue; }
        let sent=answer[start..];
        if str_starts_with(snapshot,sent) {
            text.append(snapshot[sent.len..]);
            return;
        }
    }
    // Some clients start the final message after the last tool and only
    // supply its text in result. Check aggregate replay above before appending.
    if result && (state.message_at==answer.len || state.after_tool) { text.append(snapshot); return; }
    if result || state.partial || str_starts_with(answer[state.message_at..],snapshot) { return; }
    // Some CLIs only emit complete assistant blocks without stream events.
    text.append(snapshot);
}

fn cli_message_error(node:json::Node?,out:u8[>..]&) {
    let value,ok=json::as_string(node);
    if ok { out.append(value); }
    else { out.append(kar_json_field(node,"message")); }
}

// Keep explicit line numbers only. A maximum read length does not establish
// where the file actually ended, so never turn a requested limit into a range.
fn cli_read_lines(item:json::Node?) -> i64,i64 {
    let start,_=json::as_i64(json::member(item,"start_line"));
    let begin,_=json::as_i64(json::member(item,"startLine"));
    let offset,_=json::as_i64(json::member(item,"offset"));
    let end,_=json::as_i64(json::member(item,"end_line"));
    let finish,_=json::as_i64(json::member(item,"endLine"));
    let first=if start>0 { start } else if begin>0 { begin } else { offset };
    let last=if end>0 { end } else { finish };
    if first<=0 || first>2147483647 { return 0,0; }
    let valid_last=if last>=first && last<=2147483647 { last } else { 0 };
    return first,valid_last;
}

// Grok returns a JSON string per tool_result, even in a batch. Only
// measure the returned lines. Never save the raw file or the output.
fn grok_read_extent(content:const u8[:],expected:i64) -> i64,i64 {
    if content.len==0 || content.len>262144 || content[0]!='{' { return 0,0; }
    var nodes:json::Node[>..]=[];
    var decoded:u8[>..]=[];
    let root,err=json::parse(content,nodes,decoded);
    if err.len>0 || !root { return 0,0; }
    let file=json::member(root,"FileContent");
    if !file { return 0,0; }
    let offset,_=json::as_i64(json::member(file,"offset"));
    let total,_=json::as_i64(json::member(file,"total_lines"));
    let first=if offset>0 { offset } else if expected>0 { expected } else { 1 };
    if first>2147483647 || (expected>0 && expected!=first) || total<first { return 0,0; }
    let rows,_=json::as_string(json::member(file,"content"));
    let count=tool_created_lines(rows);
    if count==0 { return 0,0; }
    let last=min(total,first+count-1);
    if last>2147483647 { return 0,0; }
    return first,last;
}

// UI-only events, reconciled by tool identity within one reserved turn.
// They never enter the HTTP tool-call queue or contain a command or output.
fn cli_activity(app:AppState&,job:LiveAiStream&,id:const u8[:],name:const u8[:],
                path:const u8[:],state:const u8[:],now:i64,first:i64=0,last:i64=0,at:i64= -1,
                part:i64=0,change:ToolChange=ToolChange {..},result:const u8[:]="") -> bool {
    if job.failed || !model_id_ok(id) || part<0 || part>=128 { return false; }
    let running=state=="running";
    let failed=state=="error" || state=="stopped";
    var index:i64= -1;
    var i=app.messages.len;
    while i>0 {
        i--;
        let row=app.messages[i];
        if row.id==job.msg_id { break; }
        if row.session_id!=job.session_id || row.kar_turn!=job.kar_turn || row.kind!=MsgKind.ToolRow ||
           row.tool_item.len==0 || row.tool_part!=part || app.txt(row.tool_item)!=id { continue; }
        if app.txt(row.timestamp)!="running" { return false; }
        index=i;
        break;
    }
    if index<0 && (job.tool_rows>=128 || name.len==0) { return false; }
    let row=if index<0 { ChatMsg {..} } else { app.messages[index] };
    let old=app.txt(row.title);
    let subject=tool_filename(path);
    let writing=tool_change_title(name) || name=="write_file" || tool_change_title(old);
    let reading=name=="read_file" || old=="read_file";
    let listing=name=="list_files" || old=="list_files";
    let pending=if row.tool_candidate.len>0 { str(app.txt(row.tool_candidate)) } else { str("") };
    let cwd=str(app.txt(job.cwd_path));
    let candidate=if path.len==0 { str(pending) } else if writing || reading {
        tool_candidate(app,job.session_id,cwd,path)
    } else { str("") };
    // A result event can supply a previously unreported path. It cannot
    // replace an existing target, even with an identical basename.
    let blocked=row.tool_candidate.start<0 || (!listing && path.len>0 && (candidate.len==0 ||
        (pending.len>0 && candidate!=pending) || (row.tool_subject.len>0 && subject!=app.txt(row.tool_subject))));
    let link=if !blocked && state=="done" && candidate.len>0 {
        tool_document(app,job.session_id,cwd,candidate)
    } else { str("") };
    let linked=link.len>0 && link==candidate;
    let created=writing && (change.created || name=="create_file" || old=="create_file" ||
        (name=="write_file" && running && !blocked && candidate.len>0 && stat_kind(str(cwd,"/",candidate),false)==0));
    let title=if created { "create_file" } else if writing { "edit_file" }
        else if reading { "read_file" } else if old.len>0 { old } else { name };
    let fill=subject.len>0 && row.tool_subject.len==0 && (reading || writing || listing);
    let add_lines=reading && first>0 && row.tool_line==0;
    if running && index>=0 && !fill && !add_lines && old==title &&
       ((blocked && row.tool_candidate.start<0) || (!blocked && candidate==pending)) { return false; }
    // Prefer an operation-local creation count. Disk may already contain
    // subsequent edits, which the review card counts separately.
    let delta=if writing && linked && created {
            let lines=if change.add>0 && change.del==0 { change.add } else { tool_created_count(cwd,link) };
            ToolChange {add:lines,..}
        }
        else if writing && linked { change } else { ToolChange {..} };
    var next=row;
    if index<0 {
        job.tool_rows++;
        if running { job.active_tools++; }
        next.id=alloc_id(app);
        next.session_id=job.session_id;
        next.kar_turn=job.kar_turn;
        next.kind=MsgKind.ToolRow;
        next.provider=backend_to_provider(job.backend);
        next.tool_item=app.put_txt(id);
        next.tool_part=part;
        // A follow-up snapshot can contain just the tools and omit the
        // already streamed preface. Its relative offset must not move an
        // activity ahead of a preceding tool or replay that preface.
        next.tool_offset=max(job.tool_boundary,if at>=0 { at } else { job.answer.len });
        job.tool_boundary=next.tool_offset;
    } else if !running { job.active_tools=max(0,job.active_tools-1); }
    if index<0 || old!=title { next.title=app.put_txt(title); }
    next.timestamp=app.put_txt(state);
    if fill { next.tool_subject=app.put_txt(subject); }
    if !running { next.tool_candidate=arena_empty(); }
    else if blocked { next.tool_candidate=Span {-1,0}; }
    else if candidate.len>0 && pending.len==0 { next.tool_candidate=app.put_txt(candidate); }
    if linked { next.tool_path=app.put_txt(link); }
    if failed || (blocked && pending.len>0) {
        next.tool_line=0;
        next.tool_last=0;
    } else if add_lines {
        next.tool_line=first;
        next.tool_last=last;
    } else if reading && state=="done" && job.backend==GROK_BACKEND && next.tool_last==0 {
        let begin,end=grok_read_extent(result,next.tool_line);
        if begin>0 { next.tool_line=begin; next.tool_last=end; }
    }
    next.delta_add=delta.add;
    next.delta_del=delta.del;
    if index<0 { app.messages.push(next); } else { app.messages[index]=next; }
    // A later thinking phase belongs after this tool. Seal the completed
    // timing row now so a new phase cannot light up the old one again.
    if index<0 && (job.backend==GROK_BACKEND || job.backend==6) && job.think_id>=0 &&
       job.reasoning_since_ms<0 && job.thinking.len==0 {
        store_stream_reasoning(app,job);
        job.think_id= -1;
        job.reasoning_ms=0;
    }
    job.last_progress_ms=now;
    true
}

fn cli_close_activity(app:AppState&,job:LiveAiStream,stopped:bool,failed:bool) {
    if job.active_tools==0 { return; }
    var i=app.messages.len;
    while i>0 {
        i--;
        let row=app.messages[i];
        if row.id==job.msg_id { break; }
        if row.session_id==job.session_id && row.kar_turn==job.kar_turn && row.kind==MsgKind.ToolRow &&
           row.tool_item.len>0 && app.txt(row.timestamp)=="running" {
            app.messages[i].timestamp=app.put_txt(if failed && !stopped { "error" } else { "stopped" });
            app.messages[i].tool_path=arena_empty();
            app.messages[i].tool_candidate=arena_empty();
            app.messages[i].tool_line=0;
            app.messages[i].tool_last=0;
        }
    }
}

fn cli_file_argument(input:json::Node?) -> u8[>..] {
    var file=kar_json_field(input,"file_path");
    if file.len==0 { file=kar_json_field(input,"target_file"); }
    if file.len==0 { file=kar_json_field(input,"path"); }
    file
}
fn cli_read_input(app:AppState&,job:LiveAiStream&,id:const u8[:],input:json::Node?,
                  now:i64,at:i64,listing:bool) -> bool {
    if listing {
        let dir=kar_json_field(input,"target_directory");
        let name=if dir=="." || dir=="./" { app.txt(job.cwd_path) } else { dir[..] };
        return cli_activity(app,job,id,"list_files",name,"running",now,0,0,at);
    }
    let file=cli_file_argument(input);
    let first,last=cli_read_lines(input);
    cli_activity(app,job,id,"read_file",file,"running",now,first,last,at)
}

fn cli_read_stop(app:AppState&,job:LiveAiStream&,now:i64) -> bool {
    let args=job.messages_cli.read_args;
    job.messages_cli.read_args=StreamBuffer {..};
    defer stream_bytes.free_slice(args.data);
    let id=job.messages_cli.read_id;
    job.messages_cli.read_id=arena_empty();
    if id.len==0 || args.len==0 { return false; }
    var nodes:json::Node[>..]=[];
    var decoded:u8[>..]=[];
    let input,err=json::parse(args.data[..args.len],nodes,decoded);
    if err.len>0 || !input { return false; }
    cli_read_input(app,job,app.txt(id),input,now, -1,job.messages_cli.listing)
}

// Only allowlisted action classes and a filename derived from structured
// input are retained. A content_block_stop ends the arguments, not the tool.
fn cli_message_tool(app:AppState&,job:LiveAiStream&,item:json::Node?,now:i64,at:i64,packet:json::Node?) -> bool {
    let kind=kar_json_field(item,"type");
    if kind=="tool_result" {
        let failed,_=json::as_bool(json::member(item,"is_error"));
        let status=kar_json_field(item,"status");
        if status=="running" || status=="pending" || status=="in_progress" { return false; }
        let state=if status=="cancelled" || status=="canceled" || status=="interrupted" || status=="stopped" { "stopped" }
            else if failed || status=="error" || status=="failed" || status=="denied" || status=="declined" { "error" }
            else if status=="" || status=="done" || status=="completed" || status=="success" || status=="succeeded" { "done" }
            else { "stopped" };
        let result=json::member(packet,"tool_use_result");
        let path=kar_json_field(result,"filePath");
        var delta=tool_message_delta(result);
        delta.created=kar_json_field(result,"type")=="create";
        let content,_=json::as_string(json::member(item,"content"));
        let updated=cli_activity(app,job,kar_json_field(item,"tool_use_id"),"",path,state,now,0,0, -1,0,delta,content);
        if updated { job.messages_cli.after_tool=true; }
        return updated;
    }
    if kind!="tool_use" { return false; }
    let id=kar_json_field(item,"id");
    let name=kar_json_field(item,"name");
    let title=if name=="Read" || name=="read_file" || name=="read" { "read_file" }
        else if name=="Bash" || name=="run_shell" || name=="bash" || name=="run_terminal_cmd" { "command" }
        else if name=="Grep" || name=="Glob" || name=="WebSearch" || name=="grep_search" || name=="file_search" || name=="codebase_search" { "search" }
        else if name=="LS" || name=="list_files" || name=="list_dir" { "list_files" }
        else if name=="Write" || name=="write_file" { "write_file" }
        else if name=="create_file" || name=="Create" { "create_file" }
        else if name=="Edit" || name=="MultiEdit" || name=="edit_file" { "edit_file" }
        else if str_starts_with(name,"mcp__") { "mcp" } else { "tool" };
    if title=="read_file" || title=="list_files" {
        return cli_read_input(app,job,id,json::member(item,"input"),now,at,title=="list_files");
    }
    if title=="write_file" || tool_change_title(title) {
        let input=json::member(item,"input");
        return cli_activity(app,job,id,title,cli_file_argument(input),"running",now,0,0,at);
    }
    cli_activity(app,job,id,title,"","running",now,0,0,at)
}

// Both Claude stream-json and Grok streaming-messages-json wrap Messages
// API events. Reasoning blocks supply timing boundaries only.
fn cli_message_line(app:AppState&,job:LiveAiStream&,root:json::Node?,text:u8[>..]&,
                     thread:u8[>..]&,error_text:u8[>..]&,now_ms:i64) -> bool {
    text.clear();
    thread.clear();
    error_text.clear();
    if kar_json_field(root,"parent_tool_use_id").len>0 { return false; }
    let sid=kar_json_field(root,"session_id");
    if job.failed || (sid.len>0 && job.thread_id.len>0 && sid!=app.txt(job.thread_id)) { return false; }
    if sid.len>0 && job.thread_id.len==0 { thread.append(sid); }
    var activity=false;
    let kind=kar_json_field(root,"type");
    let was_thinking=job.reasoning_since_ms>=0;
    cli_message_error(json::member(root,"error"),error_text);
    if kind=="result" {
        job.messages_cli.stream_open=false;
        let failed,_=json::as_bool(json::member(root,"is_error"));
        let errors=json::member(root,"errors");
        if errors {
            var item=errors.first;
            while item {
                if error_text.len>0 { error_text.push('\n'); }
                cli_message_error(item,error_text);
                item .= item.next;
            }
        }
        let result=kar_json_field(root,"result");
        if failed || str_starts_with(kar_json_field(root,"subtype"),"error") || error_text.len>0 {
            if error_text.len==0 { error_text.append(result); }
            if error_text.len==0 { error_text.append(tr(app.zh_locale,"命令行请求失败","CLI request failed")); }
        } else {
            cli_message_snapshot(job,result,true,text);
        }
        stream_reasoning_end(job,now_ms);
    } else if kind=="error" || error_text.len>0 {
        if error_text.len==0 { cli_message_error(root,error_text); }
        if error_text.len==0 { error_text.append(tr(app.zh_locale,"命令行请求失败","CLI request failed")); }
    } else if kind=="stream_event" {
        if job.failed { return false; }
        let event=json::member(root,"event");
        let ty=kar_json_field(event,"type");
        let index,_=json::as_i64(json::member(event,"index"));
        if ty=="message_start" {
            let id=kar_json_field(json::member(event,"message"),"id");
            if id.len>0 && job.messages_cli.stream_open && id==app.txt(job.messages_cli.message_id) { return false; }
            stream_bytes.free_slice(job.messages_cli.read_args.data);
            job.messages_cli=CliMessages {message_id:app.put_txt(id),message_at:job.answer.len,
                block_at:job.answer.len,stream_open:true,..};
            if id.len>0 { job.last_progress_ms=now_ms; }
        } else if ty=="content_block_start" || ty=="content_block_delta" {
            let start=ty=="content_block_start";
            if start {
                job.messages_cli.block_at=job.answer.len;
                job.messages_cli.partial=false;
                job.messages_cli.read_id=arena_empty();
                job.messages_cli.read_args.len=0;
            }
            let blk=json::member(event,if start { "content_block" } else { "delta" });
            let part=kar_json_field(blk,"type");
            if part=="thinking" || part=="thinking_delta" {
                if !was_thinking { stream_reasoning_start(app,job,now_ms); }
                if kar_json_field(blk,"thinking").len>0 { job.last_progress_ms=now_ms; }
            } else if (start && part=="text") || (!start && part=="text_delta") {
                stream_reasoning_end(job,now_ms);
                text.append(kar_json_field(blk,"text"));
                if text.len>0 { job.messages_cli.partial=true; }
            } else if start { stream_reasoning_end(job,now_ms); }
            if start && (part=="tool_use" || part=="tool_result") {
                activity=cli_message_tool(app,job,blk,now_ms, -1,root);
                let name=kar_json_field(blk,"name");
                if activity && part=="tool_use" && (name=="read_file" || name=="list_dir" || name=="Read") {
                    job.messages_cli.read_id=app.put_txt(kar_json_field(blk,"id"));
                    job.messages_cli.read_index=index;
                    job.messages_cli.listing=name=="list_dir";
                }
            } else if part=="input_json_delta" && kar_json_field(blk,"partial_json").len>0 {
                job.last_progress_ms=now_ms;
                if job.messages_cli.read_id.len>0 && index==job.messages_cli.read_index {
                    let bytes=kar_json_field(blk,"partial_json");
                    if job.messages_cli.read_args.len+bytes.len<=8192 { stream_append(job.messages_cli.read_args,bytes); }
                    else { job.messages_cli.read_id=arena_empty(); }
                }
            }
        } else if ty=="content_block_stop" || ty=="message_stop" {
            if ty=="message_stop" { job.messages_cli.stream_open=false; }
            else if job.messages_cli.read_id.len>0 && index==job.messages_cli.read_index {
                activity=cli_read_stop(app,job,now_ms);
            }
            stream_reasoning_end(job,now_ms);
        } else if ty=="error" {
            cli_message_error(json::member(event,"error"),error_text);
            if error_text.len==0 { error_text.append(tr(app.zh_locale,"命令行请求失败","CLI request failed")); }
        }
    } else if kind=="user" {
        let blocks=json::member(json::member(root,"message"),"content");
        if blocks {
            var part=blocks.first;
            var total=0;
            while part {
                if kar_json_field(part,"type")=="tool_result" { total++; }
                part .= part.next;
            }
            var result=blocks.first;
            while result {
                // A single envelope cannot identify which of several results owns its patch.
                if kar_json_field(result,"type")=="tool_result" {
                    let updated=if total==1 { cli_message_tool(app,job,result,now_ms, -1,root) }
                        else { cli_message_tool(app,job,result,now_ms, -1,result) };
                    if updated { activity=true; }
                }
                result .= result.next;
            }
        }
    } else if kind=="assistant" {
        let msg=json::member(root,"message");
        let id=kar_json_field(msg,"id");
        let old=job.messages_cli.message_id;
        if id.len>0 && !str_eq(id,app.txt(old)) {
            if old.len>0 {
                job.messages_cli.message_at=job.answer.len;
                job.messages_cli.block_at=job.answer.len;
                job.messages_cli.partial=false;
            }
            job.messages_cli.message_id=app.put_txt(id);
        }
        let content=json::member(msg,"content");
        var full:u8[>..]=[];
        if content {
            var part=content.first;
            while part {
                if kar_json_field(part,"type")=="text" { full.append(kar_json_field(part,"text")); }
                else if cli_message_tool(app,job,part,now_ms,job.messages_cli.message_at+full.len,root) { activity=true; }
                part .= part.next;
            }
        }
        cli_message_snapshot(job,full,false,text);
        if text.len>0 { stream_reasoning_end(job,now_ms); }
    }
    if text.len>0 { job.messages_cli.after_tool=false; }
    activity || text.len>0 || thread.len>0 || error_text.len>0 || was_thinking!=(job.reasoning_since_ms>=0)
}
