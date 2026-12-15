// No actual provider, model, key or network. Only locally generated PNG,
// text, in-memory requests and two short-lived private fixture commands.
import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import ui from "../vendor/ui";
import gfx;
import json;
import std;
import os;
import base64;
import kwrok from "..";

fn check(ok:bool,why:const u8[:]) { if !ok { abort(why); } }
fn put(data:u8[>..]&,bytes:const u8[:]) -> kwrok::Span {
    let span=kwrok::Span {data.len,bytes.len};
    data.append(bytes);
    span
}
fn item(data:u8[>..]&,name:const u8[:],mime:const u8[:],bytes:const u8[:]) -> kwrok::TurnFile {
    let label=put(data,name);
    let kind=put(data,mime);
    let body=put(data,bytes);
    kwrok::TurnFile {label,kind,body}
}
fn count(src:const u8[:],s:const u8[:]) -> i64 {
    var n=0;
    for i in src.len { if kwrok::str_starts_with(src[i..],s) { n++; } }
    n
}
fn check_json(s:const u8[:]) {
    var nodes:json::Node[>..]=[];
    var decoded:u8[>..]=[];
    let root,error=json::parse(s,nodes,decoded);
    check(error.len==0,"invalid request JSON");
}
fn init_app(app:kwrok::AppState&,dir:const u8[:],b:i64) {
    app.next_id=100;
    app.composer_session=10;
    app.active_worktree_id=20;
    app.kar_store_dir=app.put_txt(dir);
    app.worktrees.push(kwrok::WorktreeInfo {id:20,path:app.put_txt(dir),..});
    app.sessions.push(kwrok::SessionInfo {id:10,worktree_id:20,provider:kwrok::backend_to_provider(b),
        model:app.put_txt(if b==5 { "llava:7b" } else { kwrok::backend_default_model(b) }),..});
    if b<5 { kwrok::set_provider_key_for_backend(app,b,"fixture"); }
    if b==5 { app.provider_cfg.ollama_online=true; }
}
fn test_http(dir:const u8[:],files:const kwrok::TurnFile[:],data:const u8[:]) {
    var encoded:u8[>..]=[];
    base64::encode(encoded,kwrok::turn_bytes(data,files[1].bytes));
    for b in 0..6 {
        var app=kwrok::AppState {..};
        init_app(app,dir,b);
        check(kwrok::turn_files_error(app,10,files[..1],data)=="","UTF-8 files must work on all text backends");
        check((kwrok::turn_files_error(app,10,files,data).len==0)==(b!=3),"vision capability");
        app.messages.push(kwrok::ChatMsg {id:1,session_id:10,kar_turn:1,kind:kwrok::MsgKind.UserPrompt,body:app.put_txt("previous"),..});
        app.messages.push(kwrok::ChatMsg {id:2,session_id:10,kar_turn:1,kind:kwrok::MsgKind.AssistantText,body:app.put_txt("prior-answer"),..});
        app.messages.push(kwrok::ChatMsg {id:3,session_id:10,kar_turn:2,kind:kwrok::MsgKind.UserPrompt,body:app.put_txt("current"),..});
        app.messages.push(kwrok::ChatMsg {id:4,session_id:10,kar_turn:2,kind:kwrok::MsgKind.AssistantText,
            body:app.put_txt("placeholder"),timestamp:app.put_txt("streaming"),..});
        app.messages.push(kwrok::ChatMsg {id:5,session_id:11,kar_turn:2,kind:kwrok::MsgKind.UserPrompt,body:app.put_txt("other-session"),..});
        var payload:u8[>..]=[];
        let submitted=if b==3 { files[..1] } else { files };
        kwrok::build_turn_payload(app,b,10,"model",dir,payload,3,2,submitted,data);
        check_json(payload);
        check(count(payload,"private-text")==1 && count(payload,"note.txt")==1 &&
            count(payload,"prior-answer")==1 && count(payload,"other-session")==0 &&
            count(payload,"placeholder")==0 && count(payload,encoded)==(if b==3 { 0 } else { 2 }),"attachments not isolated");
        if b==0 { check(count(payload,"\"source\":{\"type\":\"base64\"")==2,"anthropic images"); }
        if b==1 || b==2 { check(count(payload,"data:image/png;base64,")==2,"openai images"); }
        if b==4 { check(count(payload,"\"inlineData\"")==2,"gemini images"); }
        if b==5 { check(count(payload,"\"images\"")==1,"ollama images"); }
        kwrok::build_turn_payload(app,b,10,"model",dir,payload,3,1,submitted,data);
        check(count(payload,"private-text")==0 && count(payload,encoded)==0,"wrong turn");
        kwrok::build_chat_payload(app,b,10,"model",dir,payload);
        check_json(payload);
        check(count(payload,"private-text")==0 && count(payload,encoded)==0 && count(payload,"\"current\"")==1,"subsequent request repeated a file");
    }
    kwrok::out_line("PASS six offline HTTP bodies, mixed text and images, history, wrong turn and session isolation");
}
fn test_rejected(dir:const u8[:],files:const kwrok::TurnFile[:],data:const u8[:]) {
    var app=kwrok::AppState {..};
    init_app(app,dir,3);
    app.messages.push(kwrok::ChatMsg {id:91,session_id:10,kind:kwrok::MsgKind.UserPrompt,body:app.put_txt("prior"),..});
    app.messages.push(kwrok::ChatMsg {id:92,session_id:10,kind:kwrok::MsgKind.UserPrompt,body:app.put_txt("test"),..});
    check(!kwrok::run_attached_turn(app,10,"test",dir,1,92,files,data) && app.messages.len==1 &&
        app.messages[0].id==91 && app.sessions[0].kar_chat_id.len==0 && app.streams.len==0,"unsupported model accepted");
    app.messages.push(kwrok::ChatMsg {id:94,session_id:10,kind:kwrok::MsgKind.UserPrompt,body:app.put_txt("/help"),..});
    check(!kwrok::run_attached_turn(app,10,"/help",dir,1,94,files[..1],data) && app.messages.len==1,"slash executed");
    app.messages.push(kwrok::ChatMsg {id:96,session_id:10,kind:kwrok::MsgKind.UserPrompt,body:app.put_txt("test"),..});
    app.composer_session=11;
    check(!kwrok::run_attached_turn(app,10,"test",dir,1,96,files[..1],data) && app.messages.len==1,"stale composer");
    app.composer_session=10;
    app.provider_cfg.endpoints[3]=app.put_txt("http://remote.invalid");
    check(kwrok::turn_files_error(app,10,files[..1],data).len>0,"plain HTTP");
    app.provider_cfg.endpoints[3]=app.put_txt("http://localhost:123/api");
    check(kwrok::turn_files_error(app,10,files[..1],data).len==0,"loopback");
    var malformed=files[0];
    malformed.bytes=kwrok::Span {9223372036854775807,1};
    check(kwrok::turn_files_error(app,10,[malformed],data).len>0,"overflowing span");
    malformed.bytes=kwrok::Span {0,-1};
    check(kwrok::turn_files_error(app,10,[malformed],data).len>0,"negative span");
    var invalid:u8[>..]=[];
    let traversal=item(invalid,"../x","text/plain","text");
    let binary=item(invalid,"x","text/plain","a\0b");
    let utf8=item(invalid,"bad","text/plain","\xff");
    let disguised=item(invalid,"x.png","image/png","not an image");
    for f in [traversal,binary,utf8,disguised] {
        check(kwrok::turn_files_error(app,10,[f],invalid).len>0,"invalid file");
    }
    let many:kwrok::TurnFile[9]=[files[0];9];
    check(kwrok::turn_files_error(app,10,many,data).len>0,"too many files");
    var large:u8[>..]=[];
    let text_name=put(large,"report.txt");
    let text_mime=put(large,"text/plain");
    let photo_name=put(large,"image.png");
    let photo_mime=put(large,"image/png");
    let start=large.len;
    large.resize(start+131073,'a');
    let fits=kwrok::TurnFile {text_name,text_mime,kwrok::Span {start,131072}};
    let over=kwrok::TurnFile {text_name,text_mime,kwrok::Span {start,131073}};
    check(kwrok::turn_files_error(app,10,[fits],large)=="" && kwrok::turn_files_error(app,10,[over],large)!="","128 KiB text limit");
    app.sessions[0].provider=kwrok::backend_to_provider(1);
    app.sessions[0].model=app.put_txt("gpt-4.1");
    kwrok::set_provider_key_for_backend(app,1,"fixture");
    check(kwrok::turn_files_error(app,10,[disguised],invalid)!="","rejected fake PNG");
    let image_start=large.len;
    let source=kwrok::turn_bytes(data,files[1].bytes);
    large.append(source[..33]);
    kwrok::push_be32(large,8388608-57);
    large.append("IDAT");
    large.resize(image_start+8388608-12,0);
    large.append(source[source.len-12..]);
    large.push(0);
    let photo=kwrok::TurnFile {photo_name,photo_mime,kwrok::Span {image_start,8388608}};
    let too_big=kwrok::TurnFile {photo_name,photo_mime,kwrok::Span {image_start,8388609}};
    check(kwrok::turn_files_error(app,10,[photo],large)=="" &&
        kwrok::turn_files_error(app,10,[too_big],large)!="" &&
        kwrok::turn_files_error(app,10,[photo,photo],large)!="","8 MiB image and 12 MiB total limits");
    kwrok::set_provider_key_for_backend(app,1,"");
    check(kwrok::turn_files_error(app,10,files[..1],data).len>0,"missing provider");
    kwrok::out_line("PASS refusal before reservation, draft identity, MIME, spans, file names and endpoint policy");
}
fn test_cli(dir:const u8[:],b:i64,files:const kwrok::TurnFile[:],data:const u8[:]) {
    var app=kwrok::AppState {..};
    init_app(app,dir,b);
    let bin=str(dir,"/fixture ",b);
    let script=str("#!/bin/sh\n",
        "printf '%s\\n' \"$@\" > args\n",
        "/bin/cat > body\n",
        "if [ -f hold ]; then exec /bin/sleep 20; fi\n",
        "if [ -f error ]; then echo private-diagnostic >&2; exit 5; fi\n",
        "if [ \"$1\" = exec ]; then\n",
        "printf '%s\\n' '{\"type\":\"thread.started\",\"thread_id\":\"fixture-thread\"}' '{\"type\":\"item.completed\",\"item\":{\"type\":\"agent_message\",\"text\":\"done\"}}'\n",
        "else\n",
        "printf '%s\\n' '{\"type\":\"result\",\"session_id\":\"fixture-thread\",\"result\":\"done\"}'\n",
        "fi\n");
    check(write_file(bin,script) && chmod(bin,448),"fixture executable");
    app.runtimes.push(kwrok::DetectedRuntime {backend_id:b,available:true,bin_path:app.put_txt(bin),cli_status:kwrok::CliStatus.SignedIn,..});
    check(kwrok::turn_files_error(app,10,files,data).len>0,"passively detected CLI accepted attachments");
    app.provider_cfg.models[b]=app.sessions[0].model;
    for attempt in 0..4 {
        if attempt==2 { check(write_file(str(dir,"/error"),""),"fixture error"); }
        if attempt==3 { check(delete_file(str(dir,"/error")) && write_file(str(dir,"/hold"),""),"fixture hold"); }
        let id=kwrok::alloc_id(app);
        app.messages.push(kwrok::ChatMsg {id:id,session_id:10,kind:kwrok::MsgKind.UserPrompt,body:app.put_txt("private-prompt"),..});
        check(kwrok::run_attached_turn(app,10,"private-prompt",dir,2,id,files,data),"fixture launch");
        let job=app.streams[0];
        let tmp=str(app.txt(job.turn_dir));
        check(tmp.len>0 && (stat_mode(tmp,false)&511)==448 && (stat_mode(str(tmp,"/input"),false)&511)==384,"private staging modes");
        if b==7 {
            for i in [1,2] {
                var read:u8[>..]=[];
                let path=str(tmp,"/",i,".png");
                check((stat_mode(path,false)&511)==384 && read_file(path,read) && read==kwrok::turn_bytes(data,files[i].bytes),"image staging");
            }
        }
        if attempt==3 { kwrok::stop_live_ai_stream(app,10,3); }
        for _ in 0..200 {
            if app.streams.len==0 { break; }
            let _=kwrok::poll_ai_stream(app,4);
            sleep_ms(5);
        }
        check(app.streams.len==0 && !is_dir(tmp),"transport cleanup");
        var turn:u8[>..]=[];
        check(read_file(str(dir,"/",app.txt(job.chat_id),"/",job.kar_turn),turn) && count(turn,"private-prompt")==1 &&
            count(turn,"private-text")==0 && count(turn,".png")==0 && count(turn,"note.txt")==0,"file content or paths persisted");
        if attempt>=2 {
            check(count(app.arena_bytes,"private-diagnostic")==0,"provider stderr leaked");
            continue;
        }
        var argv:u8[>..]=[];
        var input:u8[>..]=[];
        check(read_file(str(dir,"/args"),argv) && read_file(str(dir,"/body"),input) &&
            count(argv,"private-")==0 && count(argv,"note.txt")==0 &&
            count(input,"private-text")==1 && count(input,"private-prompt")==1 &&
            count(app.arena_bytes,"private-text")==0,"argv exposure or missing data");
        check(count(argv,"fixture-thread")==attempt,"thread resume");
        if b==6 {
            check_json(input);
            check(count(argv,"--input-format")==1 && count(input,"\"media_type\":\"image/png\"")==2,"Claude input");
        } else {
            check(count(argv,"--image")==2 && count(argv,"\n--\n")==1 && count(argv,"\n-\n")==1,"Codex input");
        }
    }
    check(delete_file(str(dir,"/hold")),"clean hold");
    kwrok::out_line(str("PASS fixture CLI ",b," initial/resume, redirected stdin, private PNG snapshots, error and cancellation cleanup"));
}
fn main() {
    let dir=kwrok::turn_private_dir();
    check(dir.len>0,"temporary folder");
    defer {
        var out:u8[>..]=[];
        var err:u8[>..]=[];
        let _=kwrok::run_cmd_sync(["/bin/rm","-rf",dir],"",out,err,2000);
    }
    let path=str(dir,"/seed.png");
    check(kwrok::write_rgba_png(path,1,1,[17,25,63,255]),"fixture PNG");
    var image:u8[>..]=[];
    check(read_file(path,image) && kwrok::turn_png(image),"normalized PNG");
    var data:u8[>..]=[];
    let t=item(data,"note.txt","text/plain","private-text\n说明 \"quoted\"");
    let a=item(data,"first.png","image/png",image);
    let b=item(data,"second.png","image/png",image);
    let files=[t,a,b];
    test_http(dir,files,data);
    test_rejected(dir,files,data);
    test_cli(dir,6,files,data);
    test_cli(dir,7,files,data);
}
