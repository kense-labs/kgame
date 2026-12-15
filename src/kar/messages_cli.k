namespace kwrok;
import json;
import std;

// Only offsets into job.answer survive a read. Each invocation can produce
// several messages (e.g. before and after a tool) and several text blocks.
struct CliMessages {
    message_id:Span, message_at:i64=0, block_at:i64=0, partial:bool=false,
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
    if result && state.message_at==answer.len { text.append(snapshot); return; }
    if result || state.partial || str_starts_with(answer[state.message_at..],snapshot) { return; }
    // Some CLIs only emit complete assistant blocks without stream events.
    text.append(snapshot);
}

fn cli_message_error(node:json::Node?,out:u8[>..]&) {
    let value,ok=json::as_string(node);
    if ok { out.append(value); }
    else { out.append(kar_json_field(node,"message")); }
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
    if sid.len>0 && !str_eq(sid,app.txt(job.thread_id)) { thread.append(sid); }
    let kind=kar_json_field(root,"type");
    let was_thinking=job.reasoning_since_ms>=0;
    cli_message_error(json::member(root,"error"),error_text);
    if kind=="result" {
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
        let event=json::member(root,"event");
        let ty=kar_json_field(event,"type");
        if ty=="message_start" {
            let id=kar_json_field(json::member(event,"message"),"id");
            job.messages_cli=CliMessages {app.put_txt(id),job.answer.len,job.answer.len,false};
        } else if ty=="content_block_start" || ty=="content_block_delta" {
            let start=ty=="content_block_start";
            if start { job.messages_cli.block_at=job.answer.len; job.messages_cli.partial=false; }
            let blk=json::member(event,if start { "content_block" } else { "delta" });
            let part=kar_json_field(blk,"type");
            if part=="thinking" || part=="thinking_delta" {
                if !was_thinking { stream_reasoning_start(app,job,now_ms); }
            } else if (start && part=="text") || (!start && part=="text_delta") {
                stream_reasoning_end(job,now_ms);
                text.append(kar_json_field(blk,"text"));
                if text.len>0 { job.messages_cli.partial=true; }
            } else if start { stream_reasoning_end(job,now_ms); }
        } else if ty=="content_block_stop" || ty=="message_stop" {
            stream_reasoning_end(job,now_ms);
        } else if ty=="error" {
            cli_message_error(json::member(event,"error"),error_text);
            if error_text.len==0 { error_text.append(tr(app.zh_locale,"命令行请求失败","CLI request failed")); }
        }
    } else if kind=="assistant" {
        let msg=json::member(root,"message");
        let id=kar_json_field(msg,"id");
        let old=job.messages_cli.message_id;
        if id.len>0 && !str_eq(id,app.txt(old)) {
            if old.len>0 { job.messages_cli=CliMessages {message_at:job.answer.len,block_at:job.answer.len,..}; }
            job.messages_cli.message_id=app.put_txt(id);
        }
        let content=json::member(msg,"content");
        var full:u8[>..]=[];
        if content {
            var part=content.first;
            while part {
                if kar_json_field(part,"type")=="text" { full.append(kar_json_field(part,"text")); }
                part .= part.next;
            }
        }
        cli_message_snapshot(job,full,false,text);
        if text.len>0 { stream_reasoning_end(job,now_ms); }
    }
    text.len>0 || thread.len>0 || error_text.len>0 || was_thinking!=(job.reasoning_since_ms>=0)
}
