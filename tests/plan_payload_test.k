// Build HTTP bodies in memory. For CLI turns this binary is the only
// registered executable and re-enters the fixture branch below.
import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import json;
import os;
import std;
import kgame from "..";

fn check(ok:bool,why:const u8[:]) { if !ok { abort(why); } }
fn count(text:const u8[:],part:const u8[:]) -> i64 {
    var n=0;
    for i in text.len { if kgame::str_starts_with(text[i..],part) { n++; } }
    n
}
fn put(data:u8[>..]&,part:const u8[:]) -> kgame::Span {
    let pos=kgame::Span {data.len,part.len};
    data.append(part);
    pos
}
fn file(data:u8[>..]&,name:const u8[:],mime:const u8[:],body:const u8[:]) -> kgame::TurnFile {
    let a=put(data,name);
    let b=put(data,mime);
    let c=put(data,body);
    kgame::TurnFile {a,b,c}
}
fn test_slash(dir:const u8[:]) {
    let markdown="# 排版\r\n\r\n保留原有段落。\r\n\r\n## 先梳理\n\n1. 草拟标题。";
    check(kgame::plan_ready(markdown) && kgame::plan_excerpt(markdown,false)=="排版" &&
        kgame::plan_excerpt(markdown,true)=="保留原有段落。","proposal preview must use actual Markdown");
    let stream=str("我先把计划写入计划文件。",markdown);
    check(kgame::plan_ready(stream) && kgame::plan_document(stream)==markdown &&
        kgame::plan_excerpt(stream,false)=="排版","CLI tool preamble became the plan title");
    check(!kgame::plan_ready("What format should I use?") && !kgame::plan_ready("# 说明\n需要哪种格式？") &&
        !kgame::plan_ready("```\n1. first\n2. second\n```") && !kgame::plan_ready("需要确认：\n1. 颜色？\n2. 尺寸？") &&
        !kgame::plan_ready("```text\n1. first\n2. second\n```"),"do not promote questions or code to approved plans");
    var app=kgame::AppState {..};
    app.sessions.push(kgame::SessionInfo {id:5,permission:kgame::PermissionMode.AskBeforeEdits,planning:true,..});
    for cmd in ["/sh echo test","/git status","/check","/test"] {
        check(kgame::try_handle_slash_tool(app,5,cmd,dir,1) &&
            app.messages[app.messages.len-1].kind==kgame::MsgKind.SystemNote,"planning must block command launchers");
    }
    check(app.sessions[0].permission==kgame::PermissionMode.AskBeforeEdits,"mode changed saved permission");
    app.sessions[0].planning=false;
    check(kgame::try_handle_slash_tool(app,5,"/sh echo test",dir,2) &&
        app.messages[app.messages.len-1].kind==kgame::MsgKind.ToolApproval,"closing plan did not restore approval");
    app.sessions[0].permission=kgame::PermissionMode.PlanOnly;
    check(kgame::try_handle_slash_tool(app,5,"/sh echo test",dir,3) &&
        app.messages[app.messages.len-1].kind==kgame::MsgKind.SystemNote,"manual plan-only bypass");
    check(!kgame::try_handle_slash_tool(app,42,"/sh echo test",dir,4),"unknown chat cannot run tools");
    app.sessions[0].permission=kgame::PermissionMode.FullAccess;
    app.sessions[0].draft_mode=kgame::DraftMode.Ask;
    for cmd in ["/sh echo test","/git status","/check","/test","/rollback 0","/merge","/fork","/orch test",
                "/mcp call x y {}","/adapter custom command","/compact","/goal set test"] {
        check(kgame::try_handle_slash_tool(app,5,cmd,dir,5) &&
            app.txt(app.messages[app.messages.len-1].title)==kgame::tr(app.zh_locale,"只读模式已拦截命令","Blocked in read-only mode"),
            "Ask mode allowed a local mutation");
    }
    check(kgame::try_handle_slash_tool(app,5,"/help",dir,6) && app.sessions[0].permission==kgame::PermissionMode.FullAccess,
        "Ask mode changed saved permission");
    check(kgame::run_assistant_turn(app,5,"/goal /goal blocked",dir,7) &&
        app.sessions[0].goal.status==kgame::GoalStatus.None && app.streams.len==0,"goal bypassed Ask");
    check(kgame::turn_command("/goals").kind==kgame::TurnPrefix.None &&
        kgame::turn_command("/plan.md").kind==kgame::TurnPrefix.None,"prefix consumed an unrelated path");
    let request="/goal\t/goal set --budget 900\n写一篇文章";
    let parsed=kgame::turn_command(request);
    check(parsed.kind==kgame::TurnPrefix.Goal && parsed.budget==900 && request[parsed.start..]=="写一篇文章",
        "goal normalization or budget");
    let trailing="/goal 写一篇文章 --budget 900";
    let tail=kgame::turn_command(trailing);
    check(tail.budget==900 && trailing[tail.start..tail.end]=="写一篇文章","trailing budget leaked into objective");
    check(kgame::turn_command("/goal --budget=900 x").budget==900 &&
          kgame::turn_command("/goal x --budget=900").budget==900,"equals budget silently lost");
    for bad in ["/goal --budget= x","/goal x --budget=0","/goal --budget -5 x","/goal --budget 2k x","/goal --budget 400","/goal set",
                "/goal foo --budget","/goal --budget 500 x --budget 30","/goal x --budget 9223372036854775808"] {
        check(kgame::turn_command(bad).kind==kgame::TurnPrefix.InvalidGoal,"invalid budget silently became unlimited");
    }
}
fn test_extension_approvals(dir:const u8[:]) {
    var app=kgame::AppState {..};
    app.active_worktree_id=20;
    app.composer_session=10;
    app.worktrees.push(kgame::WorktreeInfo {id:20,path:app.put_txt(dir),..});
    app.sessions.push(kgame::SessionInfo {id:10,worktree_id:20,permission:kgame::PermissionMode.AskBeforeEdits,
        draft_mode:kgame::DraftMode.Debug,..});
    let marker=str(dir,"/executions");
    let adapter=str(dir,"/adapter");
    let server=str(dir,"/server");
    defer { let _=delete_file(marker); let _=delete_file(adapter); let _=delete_file(server); }
    check(write_file_atomic(adapter,"#!/bin/sh\nprintf '%s\\n' \"$1\" >> executions\necho adapter-result\n") &&
        write_file_atomic(server,"#!/bin/sh\necho mcp >> executions\nwhile IFS= read -r line; do\ncase \"$line\" in\n*tools/call*) echo '{\"jsonrpc\":\"2.0\",\"id\":2,\"result\":{\"content\":[{\"type\":\"text\",\"text\":\"rpc-result\"}]}}';;\nesac\ndone\n"),
        "write approval fixtures");
    let _=chmod(adapter,448);
    let _=chmod(server,448);
    app.cli_adapters.push(kgame::CliAdapter {id:app.put_txt("offline"),resolved_path:app.put_txt(adapter),
        args_template:app.put_txt("{prompt}"),available:true,..});
    app.mcp_servers.push(kgame::McpServerCfg {name:app.put_txt("fixture"),command:app.put_txt(server),..});
    for mode in [kgame::DraftMode.Ask,kgame::DraftMode.Debug] {
        app.sessions[0].draft_mode=mode;
        let queries=["/orch status","/mcp","/adapters"];
        for n in queries.len {
            let cmd=str(queries[n]);
            check(kgame::run_turn_impl(app,10,cmd,dir,1,0,[],"") &&
                app.messages[app.messages.len-1].kind==kgame::MsgKind.SystemNote &&
                count(app.txt(app.messages[app.messages.len-1].title),"Blocked")==0,"status query unavailable");
        }
    }
    let rejected=["/orch prepare","/mcp refresh","/mcp call fixture ping {}","/adapter offline denied"];
    for n in rejected.len {
        let cmd=str(rejected[n]);
        let i=app.messages.len;
        check(kgame::run_turn_impl(app,10,cmd,dir,2,0,[],"") && app.messages.len==i+1 &&
            app.messages[i].kind==kgame::MsgKind.ToolApproval && app.txt(app.messages[i].body)==cmd &&
            app.messages[i].approval_cmd.len==0,"extension must await explicit approval without becoming shell input");
        let mid=app.messages[i].id;
        check(kgame::ui_action(app,kgame::ACT_REJECT_MSG_BASE+mid,3) && app.messages[i].approval_state==2 &&
            !kgame::agent_loop_handle_approval(app,mid,true,false,4),"rejected card must stay rejected");
    }
    check(!file_exists(marker) && app.orch_runs.len==0 && app.sessions.len==1,"a rejected command executed");
    let allowed=["/mcp call fixture ping {}","/adapter offline once"];
    for n in allowed.len {
        let cmd=str(allowed[n]);
        let i=app.messages.len;
        check(kgame::run_turn_impl(app,10,cmd,dir,5,0,[],"") && app.messages[i].kind==kgame::MsgKind.ToolApproval,
            "missing approval");
        let mid=app.messages[i].id;
        app.active_worktree_id=21;
        let _=kgame::ui_action(app,kgame::ACT_APPROVE_MSG_BASE+mid,6);
        check(app.messages[i].approval_state==0,"wrong worktree ran command");
        app.active_worktree_id=20;
        app.sessions[0].draft_mode=kgame::DraftMode.Ask;
        let _=kgame::ui_action(app,kgame::ACT_APPROVE_ALWAYS_BASE+mid,7);
        check(app.messages[i].approval_state==0 && app.sessions[0].permission==kgame::PermissionMode.AskBeforeEdits,
            "old card elevated a read-only chat");
        app.sessions[0].draft_mode=kgame::DraftMode.Debug;
        check(kgame::ui_action(app,kgame::ACT_APPROVE_MSG_BASE+mid,8) && app.messages[i].approval_state==1 &&
            app.sessions[0].permission==kgame::PermissionMode.AskBeforeEdits &&
            count(app.txt(app.messages[app.messages.len-1].body),if cmd=="/adapter offline once" { "adapter-result" } else { "rpc-result" })==1,
            "one-time extension approval did not execute the correct command");
        let _=kgame::ui_action(app,kgame::ACT_APPROVE_MSG_BASE+mid,9);
    }
    check(kgame::run_turn_impl(app,10,"/adapter offline always",dir,10,0,[],"") &&
        kgame::ui_action(app,kgame::ACT_APPROVE_ALWAYS_BASE+app.messages[app.messages.len-1].id,11) &&
        app.sessions[0].permission==kgame::PermissionMode.FullAccess &&
        kgame::run_turn_impl(app,10,"/adapter offline full",dir,12,0,[],""),"always approve and full access");
    var log:u8[>..]=[];
    check(read_file(marker,log) && log=="mcp\nonce\nalways\nfull\n","wrong order or repeated extension invocation");
}
fn check_system(b:i64,body:const u8[:],instruction:const u8[:]) {
    var nodes:json::Node[>..]=[];
    var decoded:u8[>..]=[];
    let root,err=json::parse(body,nodes,decoded);
    check(err.len==0,"invalid HTTP JSON");
    check(count(body,instruction)==1 && count(body,"prior-response")==1 &&
        count(body,"current-question")==1 && count(body,"foreign-question")==0,"turn/context leakage");
    if b==0 {
        check(count(kgame::kar_json_field(root,"system"),instruction)==1,"Anthropic system");
    } else if b==4 {
        let parts=json::member(json::member(root,"systemInstruction"),"parts");
        guard parts else { abort("Gemini system instruction missing"); }
        check(count(kgame::kar_json_field(parts.first,"text"),instruction)==1,"Gemini instruction");
    } else {
        let messages=json::member(root,"messages");
        guard messages else { abort("messages missing"); }
        check(kgame::kar_json_field(messages.first,"role")=="system" &&
            count(kgame::kar_json_field(messages.first,"content"),instruction)==1,"chat system instruction");
    }
}
fn test_http(dir:const u8[:],files:const kgame::TurnFile[:],data:const u8[:]) {
    var app=kgame::AppState {..};
    app.composer_session=11;
    app.agent_tools_enabled=true;
    app.sessions.push(kgame::SessionInfo {id:10,..});
    app.sessions.push(kgame::SessionInfo {id:11,..});
    app.messages.push(kgame::ChatMsg {id:1,session_id:10,kar_turn:1,kind:kgame::MsgKind.UserPrompt,body:app.put_txt("prior-question"),..});
    app.messages.push(kgame::ChatMsg {id:2,session_id:10,kar_turn:1,kind:kgame::MsgKind.AssistantText,body:app.put_txt("prior-response"),..});
    app.messages.push(kgame::ChatMsg {id:3,session_id:10,kar_turn:2,kind:kgame::MsgKind.UserPrompt,body:app.put_txt("current-question"),..});
    app.messages.push(kgame::ChatMsg {id:4,session_id:11,kar_turn:1,kind:kgame::MsgKind.UserPrompt,body:app.put_txt("foreign-question"),..});
    for b in 0..6 {
        var body:u8[>..]=[];
        app.sessions[0].planning=true;
        kgame::build_chat_payload(app,b,10,"model",dir,body);
        check_system(b,body,kgame::plan_instructions());
        let submitted=if b==3 { files[..1] } else { files };
        kgame::build_turn_payload(app,b,10,"model",dir,body,3,2,submitted,data);
        check_system(b,body,kgame::plan_instructions());
        check(count(body,"private-note")==1 && count(body,"iVBOR")== (if b==3 { 0 } else { 1 }),"missing attachment");
        kgame::build_chat_payload(app,b,11,"model",dir,body);
        check(count(body,kgame::plan_instructions())==0 && count(body,"foreign-question")==1,"mode crossed sessions");
        app.sessions[0].goal=kgame::ChatGoal {status:kgame::GoalStatus.Active,objective:app.put_txt("persistent-objective"),..};
        kgame::build_chat_payload(app,b,10,"model",dir,body);
        check(count(body,"persistent-objective")==1 && count(body,kgame::plan_instructions())==1,"HTTP goal lost plan restrictions");
        kgame::build_chat_payload(app,b,11,"model",dir,body);
        check(count(body,"persistent-objective")==0,"goal leaked to another chat");
        app.sessions[0].goal=kgame::ChatGoal {..};
        app.sessions[0].planning=false;
        app.sessions[0].permission=kgame::PermissionMode.PlanOnly;
        kgame::build_chat_payload(app,b,10,"model",dir,body);
        check(count(body,kgame::plan_instructions())==0 && count(body,"private-note")==0 &&
            count(body,"current-question")==1,"mode persisted into history or manual policy triggered plan mode");
        for mode in [kgame::DraftMode.Ask,kgame::DraftMode.Debug,kgame::DraftMode.Goal] {
            app.sessions[0].draft_mode=mode;
            for perm in [kgame::PermissionMode.FullAccess,kgame::PermissionMode.PlanOnly] {
                app.sessions[0].permission=perm;
                let policy=kgame::turn_policy(app.sessions[0]);
                let instruction=kgame::turn_instructions(policy);
                let blocked=mode==kgame::DraftMode.Ask || perm==kgame::PermissionMode.PlanOnly;
                kgame::build_turn_payload(app,b,10,"model",dir,body,3,2,submitted,data);
                check_system(b,body,instruction);
                check((count(body,"write_file")==0)==blocked && count(body,"read_file")>0,"HTTP mode tool policy");
                for cli in [6,7] {
                    var args:u8[>..]=[];
                    check(kgame::turn_cli_argv(args,dir,cli,"fixture","model","thread","current-question",[],"",policy) &&
                        count(args,instruction)==1 && count(args,"current-question")==1,"CLI mode prompt");
                    check((count(args,if cli==6 { "--permission-mode" } else { "--sandbox" })==1)==blocked &&
                        count(args,if cli==6 { "--append-system-prompt" } else { "developer_instructions=" })==1,"CLI mode policy");
                }
                check(count(app.arena_bytes,instruction)==0,"draft instructions entered chat history");
            }
        }
        app.sessions[0].draft_mode=kgame::DraftMode.Normal;
    }
    check(app.txt(app.messages[2].body)=="current-question" && count(app.arena_bytes,kgame::plan_instructions())==0,
        "HTTP instruction leaked into local history");
}

let PROPOSAL="# 提取标题\n\n分两步完成。\n\n1. 阅读正文。\n2. 提取标题。";
fn cli_fixture() {
    let argv=args();
    let claude=argv[1]=="--model";
    let plan=kgame::plan_instructions();
    let goal=kgame::turn_instructions(kgame::TurnPolicy {mode:kgame::DraftMode.Goal,..});
    var input:u8[>..]=[];
    var model=0;
    var attached=false;
    var resume=false;
    var goal_count=0;
    for i in argv.len {
        goal_count+=count(argv[i],goal);
        if argv[i]=="--model" { model=i; }
        if argv[i]=="--image" || argv[i]=="--input-format" { attached=true; }
        if argv[i]=="offline-thread" { resume=true; }
        check(count(argv[i],"private-note")==0,"attachment exposed through CLI arguments");
    }
    let planning=!resume || attached;
    if attached { read_stdin(input); }
    if claude {
        let p=if goal_count>0 { 9 } else { 7 };
        if !planning {
            check(argv[3]=="--permission-mode" && argv[4]=="plan" && argv[5]=="--tools" &&
                argv[6]=="Read,Glob,Grep","Claude resume must preserve the edit-confirmation boundary");
        }
        if planning {
            check(argv[3]=="--permission-mode" && argv[4]=="plan" && argv[5]=="--append-system-prompt" &&
                argv[6]==plan,"Claude plan settings");
        }
        check(argv[p]=="-p" && argv[2]=="sonnet","Claude print/model");
        if planning && !attached {
            check(argv[argv.len-2]=="--","leading dash must not become a Claude option");
            input.append(argv[argv.len-1]);
        } else if !attached { input.append(argv[p+1]); }
        else { check(count(input,"\"media_type\":\"image/png\"")==1,"Claude missing image"); }
        check(count(input,plan)==0,"Claude duplicated system prompt");
    } else {
        check(argv[1]=="exec" && argv[model+1]=="gpt-4.1","Codex exec/model");
        check(argv[2]=="--sandbox" && argv[3]=="read-only","Codex must stay read-only until edits are approved");
        if !planning {
            let at=if goal_count>0 { 6 } else { 4 };
            check(argv[at]=="resume" && model==at+1,"Codex retained mode instructions after exit");
        }
        if resume { check(argv[model-1]=="resume","Codex resume"); }
        if !attached { input.append(argv[argv.len-1]); }
        else { check(argv[argv.len-1]=="-" && count(input,"Attached files")==1,"Codex stdin"); }
        check(count(input,plan)==(if planning { 1 } else { 0 }),"Codex mode scope");
    }
    if attached { check(resume && count(input,"private-note")==1,"attached turn must resume"); }
    check(goal_count==(if input=="帮我写一篇作文吧" { 1 } else { 0 }),"Goal instruction missing or persisted into a follow-up");
    if count(input,"帮我写一篇作文吧")>0 {
        check(count(input,"帮我写一篇作文吧")==1 && count(input,"/goal")==0,"duplicate goal or command leaked to CLI");
        if count(input,"续写第二段")>0 {
            check(count(input,"续写第二段")==1 && count(input,"Active user goal")==1,"missing follow-up goal context");
        } else { check(input=="帮我写一篇作文吧","first goal was not executed as the request"); }
    } else if input=="Implement the plan above locally and verify the result." {
        check(resume && !planning && !attached && !claude,"approval must continue the exact plan thread in ordinary mode");
    } else {
        let expected=if attached { "附图规划" } else if resume { "普通续聊" } else { "- 初始规划" };
        check(count(input,expected)==1 && count(input,"/plan")==0 && count(input,"Active user goal")==0,"CLI changed question");
    }
    if claude {
        write_stdout("{\"type\":\"result\",\"session_id\":\"offline-thread\",\"result\":\"ok\"}\n");
    } else {
        write_stdout("{\"type\":\"thread.started\",\"thread_id\":\"offline-thread\"}\n");
        write_stdout(str("{\"type\":\"item.completed\",\"item\":{\"type\":\"agent_message\",\"text\":",
            kgame::kar_json_quote(if attached { PROPOSAL } else { "ok" }),"}}\n"));
    }
}
fn test_cli(dir:const u8[:],b:i64,files:const kgame::TurnFile[:],data:const u8[:]) {
    let argv=args();
    var exe:u8[>..]=[];
    check(realpath(argv[0],exe) && exe.len>1,"locate test binary");
    var app=kgame::AppState {..};
    app.kar_store_dir=app.put_txt(dir);
    app.zh_locale=false;
    app.active_worktree_id=20;
    app.composer_session=10;
    app.worktrees.push(kgame::WorktreeInfo {id:20,path:app.put_txt(dir),..});
    app.sessions.push(kgame::SessionInfo {id:10,worktree_id:20,provider:kgame::backend_to_provider(b),
        model:app.put_txt(if b==6 { "sonnet" } else { "gpt-4.1" }),permission:kgame::PermissionMode.AskBeforeEdits,..});
    app.provider_cfg.models[b]=app.sessions[0].model;
    app.runtimes.push(kgame::DetectedRuntime {backend_id:b,available:true,bin_path:app.put_txt(exe),cli_status:kgame::CliStatus.SignedIn,..});
    let cid=kgame::ensure_session_kar_chat(app,0,dir);
    check(cid.len>0,"create offline chat");
    let store=str(dir,"/",cid);
    let _=kgame::ensure_pane_tab(app,0,kgame::PaneKind.Chat,"Plan",kgame::backend_to_provider(b),10,-1);
    app.active_editor_id=kgame::ED_COMPOSER;
    var host=desktop::Host {..};
    var tree=kgpui::Tree {..};
    let shift_tab=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Tab") as i32,mods:gfx::MOD_SHIFT,down:true,..};
    let tab=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Tab") as i32,down:true,..};
    let back=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Backspace") as i32,down:true,..};
    kgame::editor_set(kgame::ED_COMPOSER,"/goal");
    check(kgame::slash_show(app,1) && kgame::slash_menu.count==1 &&
        kgame::dispatch_input(app,host,tree,[tab,gfx::Event {kind:gfx::EVENT_TEXT,codepoint:65,..}],[],"",false,2) &&
        kgame::ed_composer.text=="A" && app.sessions[0].draft_mode==kgame::DraftMode.Goal &&
        !kgame::slash_menu.open,"Tab goal lost batched typing or left a literal slash");
    let _=kgame::ed_composer.select_range(0,0);
    check(kgame::dispatch_input(app,host,tree,[back],[],"",false,3) &&
        app.sessions[0].draft_mode==kgame::DraftMode.Normal && kgame::ed_composer.text=="A",
        "Backspace before a nonempty draft should remove only the Goal token");
    check(kgame::handle_action(app,kgame::ACT_GOAL_MODE,3),"re-enter Goal");
    kgame::editor_set(kgame::ED_COMPOSER,"");
    check(kgame::dispatch_input(app,host,tree,[back],[],"",false,3) &&
        app.sessions[0].draft_mode==kgame::DraftMode.Normal && app.messages.len==0,"Backspace must remove the Goal token");
    defer {
        for name in ["0","1","2","3","4","5","6","goal.json","usage.json","preferences.json"] { let _=delete_file(str(store,"/",name)); }
        let _=delete_file(str(dir,"/latest"));
        let _=delete_dir(store);
    }
    for turn in 1..7 {
        let build=turn==3 && b==7;
        if (turn==1 && b==6) || (turn==3 && b==6) {
            check(kgame::dispatch_input(app,host,tree,[shift_tab],[],"",false,turn*100),"Shift+Tab");
        }
        check(kgame::active_plan(app.sessions[0])==(turn==2 || (turn==1 && b==6) || build) &&
            app.sessions[0].permission==kgame::PermissionMode.AskBeforeEdits,"mode scope after Shift+Tab");
        let prompt=if build { "Implement the plan above locally and verify the result." }
            else if turn==1 { "- 初始规划" } else if turn==2 { "附图规划" }
            else if turn==4 { "帮我写一篇作文吧" } else if turn==5 { "续写第二段" } else { "普通续聊" };
        let i=app.messages.len;
        var sent=false;
        if build {
            let mi=i-1;
            let o=kgame::chat_owner(app,0,app.messages[mi],-1);
            let cmd=kgame::plan_toggle(app,0,mi);
            kgame::chat_begin(0);
            let open=kgame::chat_bind(kgame::ChatCommand {owner:o,op:kgame::ChatOp.OpenPlan,..});
            let fold=kgame::chat_bind(cmd);
            let submit=kgame::chat_bind(kgame::ChatCommand {owner:o,op:kgame::ChatOp.BuildPlan,..});
            kgame::chat_end(0);
            check(kgame::ui_action(app,fold,301) && kgame::chat_folded(cmd) &&
                kgame::ui_action(app,fold,302) && !kgame::chat_folded(cmd),"Plan collapse and expand");
            check(kgame::ui_action(app,open,303) && kgame::canvas_plan_index(app)==mi && app.apps_panel_open &&
                app.apps_tab==kgame::AppsTab.Canvas && kgame::apps_tab_title(app,6)=="提取标题" &&
                app.streams.len==0 && !app.messages[mi].canvas,"review must open the actual plan, not execute or create a file");
            app.sessions[0].permission=kgame::PermissionMode.PlanOnly;
            check(!kgame::ui_action(app,submit,304) && app.streams.len==0 && app.messages.len==i,"plan approval changed manual read-only policy");
            app.sessions[0].permission=kgame::PermissionMode.AskBeforeEdits;
            kgame::editor_set(kgame::ED_COMPOSER,"unsent draft");
            sent=kgame::ui_action(app,kgame::ACT_PLAN_DETAIL_BUILD,305);
            check(kgame::ed_composer.text=="unsent draft" && !kgame::active_plan(app.sessions[0]) &&
                !kgame::ui_action(app,submit,306) && app.streams.len==1,"approval consumed draft, changed modes incorrectly or ran twice");
            kgame::editor_set(kgame::ED_COMPOSER,"");
        } else if turn==2 {
            let id=kgame::alloc_id(app);
            let draft=str("/plan ",prompt);
            app.messages.push(kgame::ChatMsg {id:id,session_id:10,kind:kgame::MsgKind.UserPrompt,body:app.put_txt(draft),..});
            sent=kgame::run_attached_turn(app,10,draft,dir,1,id,files,data);
        } else {
            if turn==4 && b==6 {
                kgame::editor_set(kgame::ED_COMPOSER,"/goal");
                check(kgame::slash_show(app,401) && kgame::slash_choose(app,0,false,402) &&
                    app.sessions[0].draft_mode==kgame::DraftMode.Goal && kgame::ed_composer.text.len==0 &&
                    app.messages.len==i,"goal selection should enter draft mode without sending");
            }
            if turn==6 {
                check(kgame::ui_action(app,kgame::ACT_PAUSE_GOAL,601) &&
                    app.sessions[0].goal.status==kgame::GoalStatus.Paused,"goal dismiss did not pause the objective");
            }
            let draft=if turn==1 { str("/plan /plan ",prompt) } else if turn==4 && b==7 { str("/goal /goal ",prompt) }
                else { str(prompt) };
            kgame::editor_set(kgame::ED_COMPOSER,draft);
            sent=kgame::ui_action(app,kgame::ACT_SEND_CHAT,turn*100+5);
            check(kgame::ed_composer.text.len==0,"submitted draft remained visible");
        }
        check(sent && app.streams.len==1 && app.txt(app.streams[0].prompt_text)==prompt,"wrong live prompt");
        check(app.streams[0].policy.planning==(turn<3),"typed plan was not applied before dispatch");
        let end=clock_ns()+5000000000;
        while app.streams.len>0 && clock_ns()<end {
            let _=kgame::poll_ai_stream(app,10);
            sleep_ms(2);
        }
        if app.streams.len>0 { kgame::stop_live_ai_stream(app,10,100); abort("CLI fixture timeout"); }
        let proposal=turn==2 && b==7;
        check(app.txt(app.messages[i].body)==prompt && app.txt(app.messages[i+1].body)==(if proposal { PROPOSAL } else { "ok" }) &&
            app.messages[i].goal_prompt==(turn==4) && app.messages[i+1].plan_result==proposal,"CLI transport, mode or prompt");
        var record:u8[>..]=[];
        check(read_file(str(store,"/",turn),record) && count(record,prompt)==1 &&
            count(record,kgame::plan_instructions())==0 && count(record,"private-note")==0 &&
            count(record,"Active user goal")==0 && count(record,"/goal ")==0 && count(record,"/plan ")==0,"Kar stored transient context");
        check(count(record,"\"turn_mode\":\"goal\"")==(if turn==4 { 1 } else { 0 }) &&
            count(record,"\"turn_mode\":\"plan\"")==(if proposal { 1 } else { 0 }),"Kar lost display mode or leaked it into follow-ups");
        if turn>=4 {
            let g=app.sessions[0].goal;
            check(app.txt(g.objective)=="帮我写一篇作文吧" && g.turns_run==min(turn-3,2) &&
                app.sessions[0].draft_mode==kgame::DraftMode.Normal,"goal was lost or follow-up replaced it");
            app.sessions[0].goal=kgame::ChatGoal {..};
            kgame::load_session_goal(app,0);
            check(app.sessions[0].goal.status==g.status && app.txt(app.sessions[0].goal.objective)==app.txt(g.objective),
                "goal did not persist");
        }
        var restored=kgame::AppState {..};
        restored.sessions.push(kgame::SessionInfo {..});
        kgame::restore_chat_preferences(restored,0,store);
        check(!restored.sessions[0].planning && restored.sessions[0].permission==kgame::PermissionMode.AskBeforeEdits,
            "temporary mode persisted over the saved local policy");
    }
    app.runtimes[0].available=false;
    for n in 0..2 {
        let draft=if n==0 { "/goal 新目标" } else { "/plan 未发送" };
        kgame::editor_set(kgame::ED_COMPOSER,draft);
        check(kgame::ui_action(app,kgame::ACT_SEND_CHAT,710) && kgame::ed_composer.text==draft && app.streams.len==0 &&
            app.sessions[0].goal.status==kgame::GoalStatus.Paused && !kgame::active_plan(app.sessions[0]) &&
            app.messages[app.messages.len-1].kind==kgame::MsgKind.SetupHint,"failed request lost draft or changed goal/mode");
    }
    kgame::editor_set(kgame::ED_COMPOSER,"");
}
fn main() {
    let argv=args();
    if argv.len>1 { cli_fixture(); return; }
    kgame::init_editors();
    let dir=kgame::turn_private_dir();
    check(dir.len>0,"temporary test folder");
    defer { let _=delete_dir(dir); }
    let path=str(dir,"/seed.png");
    var png:u8[>..]=[];
    check(kgame::write_rgba_png(path,1,1,[10,20,30,255]) && read_file(path,png) && delete_file(path),"PNG fixture");
    var data:u8[>..]=[];
    let t=file(data,"note.txt","text/plain","private-note");
    let image=file(data,"image.png","image/png",png);
    let files=[t,image];
    test_slash(dir);
    test_extension_approvals(dir);
    test_http(dir,files,data);
    test_cli(dir,6,files,data);
    test_cli(dir,7,files,data);
    write_stdout("PASS plan scope, local approvals, six HTTP formats, two offline CLI fixtures, attachments and Kar history\n");
}
