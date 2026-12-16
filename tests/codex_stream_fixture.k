namespace codex_stream_fixture;
import kgame;
import os;
import std;

fn require(ok:bool,why:const u8[:]) { if !ok { abort(why); } }

// Exercise the actual asynchronous transport including flush, stream
// partials, resume and shutdown. The executable cannot access a model.
fn test_legacy_tools() {
    var app=kgame::AppState {..};
    var job=kgame::LiveAiStream {backend:7,session_id:8,msg_id:31,kar_turn:1,..};
    defer kgame::cleanup_stream(app,job);
    let init="{\"type\":\"thread.started\",\"thread_id\":\"test-thread\"}\n";
    let read="{\"type\":\"item.started\",\"item\":{\"type\":\"command_execution\",\"id\":\"r1\",\"command\":\"hidden-input\",\"command_actions\":[{\"type\":\"read\",\"path\":\"hidden-path/story.txt\"}]}}\n";
    let done="{\"type\":\"item.completed\",\"item\":{\"type\":\"command_execution\",\"id\":\"r1\",\"exit_code\":2,\"aggregated_output\":\"hidden-output\"}}\n";
    let cancel="{\"type\":\"item.completed\",\"item\":{\"type\":\"mcp_tool_call\",\"id\":\"m1\",\"status\":\"canceled\"}}\n";
    let failed="{\"type\":\"item.completed\",\"item\":{\"type\":\"dynamic_tool_call\",\"id\":\"d1\",\"success\":false}}\n";
    require(kgame::process_stream_lines(app,job,str(init,read,done,cancel,failed),10) &&
        app.messages.len==3 && job.active_tools==0 && job.answer.len==0 &&
        app.txt(app.messages[0].tool_subject)=="story.txt" && app.txt(app.messages[0].timestamp)=="error" &&
        app.txt(app.messages[1].timestamp)=="stopped" && app.txt(app.messages[2].timestamp)=="error" &&
        !kgame::str_contains_ci(app.arena_bytes,"hidden-"),"legacy Codex tool states or redaction");
}

fn test_read_links(dir:const u8[:]) {
    let file=str(dir,"/Guide.md");
    require(write_file(file,"alpha\nbeta\ngamma\ndelta\n"),"guide fixture");
    defer delete_file(file);
    var app=kgame::AppState {..};
    app.worktrees.push(kgame::WorktreeInfo {id:3,path:app.put_txt(dir),..});
    app.sessions.push(kgame::SessionInfo {id:9,worktree_id:3,..});
    app.active_worktree_id=42;
    require(kgame::tool_document(app,9,dir,file)=="Guide.md" && kgame::tool_document(app,9,dir,"./Guide.md")=="Guide.md" &&
        kgame::tool_document(app,9,dir,"missing.md").len==0 && kgame::tool_document(app,9,dir,"../Guide.md").len==0 &&
        kgame::tool_document(app,9,dir,"/etc/hosts").len==0 && kgame::tool_document(app,42,dir,file).len==0,
        "read links crossed the owning worktree or pointed to a missing file");
    var out:u8[>..]=[];
    require(kgame::agent_exec_tool(app,9,dir,"read_file","{\"path\":\"Guide.md\",\"start_line\":2,\"end_line\":10}",1,out),
        "read fixture range");
    let first,last=kgame::kar_read_lines(out);
    require(first==2 && last==4,"Kar counted a terminal newline or an unreturned line");
    var job=kgame::LiveAiStream {backend:7,session_id:9,msg_id:21,kar_turn:1,cwd_path:app.put_txt(dir),..};
    defer kgame::cleanup_stream(app,job);
    let text="{\"type\":\"item.completed\",\"item\":{\"type\":\"agent_message\",\"text\":\"先检查。\"}}\n";
    let read="{\"type\":\"item.started\",\"item\":{\"type\":\"command_execution\",\"id\":\"read\",\"command_actions\":[{\"type\":\"read\",\"path\":\"Guide.md\",\"startLine\":1,\"endLine\":4}]}}\n";
    let done="{\"type\":\"item.completed\",\"item\":{\"type\":\"command_execution\",\"id\":\"read\",\"exit_code\":0}}\n";
    require(kgame::process_stream_lines(app,job,str(text,read,done),100) && app.messages.len==1 &&
        app.txt(app.messages[0].tool_path)=="Guide.md" && app.messages[0].tool_line==1 && app.messages[0].tool_last==4 &&
        app.messages[0].tool_offset==12 && app.messages[0].body.len==0,"read file target, range or byte offset");
    var other=kgame::LiveAiStream {backend:7,session_id:9,msg_id:22,kar_turn:2,cwd_path:app.put_txt(dir),..};
    defer kgame::cleanup_stream(app,other);
    require(make_dir(str(dir,"/sub")) && write_file(str(dir,"/sub/Guide.md"),"other"),"second file fixture");
    defer delete_dir(str(dir,"/sub"));
    defer delete_file(str(dir,"/sub/Guide.md"));
    let changed="{\"type\":\"item.completed\",\"item\":{\"type\":\"command_execution\",\"id\":\"read\",\"command_actions\":[{\"type\":\"read\",\"path\":\"sub/Guide.md\",\"startLine\":9}]}}\n";
    let _=kgame::process_stream_lines(app,other,str(read,changed),115);
    require(app.messages.len==2 && app.messages[1].tool_path.len==0 && app.messages[1].tool_line==0,
        "a conflicting completed read kept a link to its earlier namesake");
    other.kar_turn=3;
    let _=kgame::process_stream_lines(app,other,read,120);
    kgame::cli_close_activity(app,other,true,false);
    require(app.messages.len==3 && app.messages[2].tool_path.len==0 && app.messages[2].tool_line==0 &&
        app.txt(app.messages[0].tool_path)=="Guide.md","cancelled read retained a link or invalidated a previous turn");
}

fn test_model_tuning() {
    var app=kgame::AppState {..};
    let catalog=str("{\"models\":[{\"slug\":\"ast\",\"visibility\":\"list\",\"context_window\":272000,",
        "\"max_context_window\":872000,\"default_reasoning_level\":\"medium\",",
        "\"supported_reasoning_levels\":[{\"effort\":\"medium\"},{\"effort\":\"ultra\"},{\"effort\":\"unknown\"}],",
        "\"service_tiers\":[{\"id\":\"priority\",\"name\":\"Fast\"}]}]}");
    require(kgame::cli_catalog_response(app,7,catalog),"Codex capability discovery");
    let caps=kgame::model_caps(app,7,"ast");
    let choice=kgame::ModelTuning {effort:7,fast:1,context:872000};
    let allowed=kgame::validated_model_tuning(caps,choice);
    require(kgame::displayed_effort(7,caps,kgame::ModelTuning {..})==0 && kgame::displayed_effort(7,caps,allowed)==7,
        "model catalogue suggestion shown as an effective Codex override");
    require(caps.default_effort==3 && kgame::effort_available(caps,3) && caps.context==272000 &&
        allowed.effort==7 && allowed.fast==1 && allowed.context==872000,"discarded supported effort, fast or context");
    let invalid=kgame::validated_model_tuning(caps,kgame::ModelTuning {effort:4,fast:2,context:999999});
    require(invalid.effort==0 && invalid.fast== -1 && invalid.context==0,"invalid model tuning forwarded");
    let revision=app.codex_models.revision;
    require(!kgame::cli_catalog_response(app,7,catalog) && app.codex_models.revision==revision,"same metadata invalidated caps");
    require(kgame::cli_catalog_response(app,7,"{\"models\":[{\"slug\":\"ast\",\"visibility\":\"list\"}]}") &&
        app.codex_models.revision>revision,"same ID capability changes ignored");
    let retired=kgame::validated_model_tuning(kgame::model_caps(app,7,"ast"),choice);
    require(retired.effort==0 && retired.fast== -1 && retired.context==0,"retired settings leaked to new request");
    for i in 0..3 {
        let tmp=kgame::turn_private_dir();
        require(tmp.len>0,"tuning fixture directory");
        var job=kgame::LiveAiStream {backend:7,session_id:9,model_name:app.put_txt("ast"),turn_dir:app.put_txt(tmp),..};
        defer kgame::cleanup_stream(app,job);
        if i<2 {
            job.tuning=allowed;
            if i==1 { job.thread_id=app.put_txt("thread"); job.tuning.fast=0; }
        }
        var argv:u8[>..]=[];
        require(kgame::codex_start(job,argv,tmp,"mock","hello",[],""),"Codex tuning RPC setup");
        let _=kgame::process_stream_lines(app,job,
            "{\"id\":1,\"result\":{}}\n{\"id\":2,\"result\":{\"thread\":{\"id\":\"thread\"}}}\n",100);
        let queue=job.codex.pending.data[..job.codex.pending.len];
        require(job.codex.stage==2 && kgame::str_contains_ci(queue,"turn/start") &&
            kgame::str_contains_ci(queue,if i==1 { "thread/resume" } else { "thread/start" }),"missing RPC messages");
        require(kgame::str_contains_ci(queue,"\"model_context_window\":872000")==(i<2) &&
            kgame::str_contains_ci(queue,"\"effort\":\"ultra\"")==(i<2) &&
            kgame::str_contains_ci(queue,"\"serviceTierForTurn\":\"priority\"")==(i==0) &&
            kgame::str_contains_ci(queue,"\"serviceTierForTurn\":\"default\"")==(i==1),"RPC fields lost or leaked across turns");
    }
    var grok=kgame::GrokCatalog {count:1,present:true,..};
    grok.entries[0].slug=app.put_txt("grok-test");
    kgame::grok_caps_json(app,grok,str("{\"models\":{\"grok-test\":{\"api_key\":\"private-fixture\",",
        "\"info\":{\"id\":\"grok-test\",\"supports_reasoning_effort\":true,\"reasoning_efforts\":",
        "[{\"id\":\"high\",\"default\":true},{\"id\":\"xhigh\"}]}}}}"));
    app.grok_models=grok;
    let gcaps=kgame::model_caps(app,kgame::GROK_BACKEND,"grok-test");
    require(gcaps.default_effort==4 && kgame::effort_available(gcaps,5) && !gcaps.fast &&
        !kgame::str_contains_ci(app.arena_bytes,"private-fixture"),"Grok cache metadata isolation or default effort failed");
    let ccatalog=str("{\"type\":\"control_response\",\"response\":{\"request_id\":\"kgame\",",
        "\"subtype\":\"success\",\"response\":{\"models\":[{\"value\":\"claude-test\",",
        "\"supportsEffort\":true,\"supportedEffortLevels\":[\"medium\",\"xhigh\"]}]}}}");
    require(kgame::cli_catalog_response(app,6,ccatalog),"Claude capability discovery");
    for b in [6,kgame::GROK_BACKEND] {
        let tmp=kgame::turn_private_dir();
        require(tmp.len>0,"effort fixture directory");
        defer kgame::turn_cleanup(tmp);
        let id=if b==6 { "claude-test" } else { "grok-test" };
        let cli=kgame::validated_model_tuning(kgame::model_caps(app,b,id),kgame::ModelTuning {effort:5,..});
        var args:u8[>..]=[];
        require(kgame::turn_cli_argv(args,tmp,b,"fixture",id,"thread","hello",[],"",kgame::TurnPolicy {..},false,cli) &&
            kgame::str_contains_ci(args,if b==6 { "--effort\0xhigh\0" } else { "--reasoning-effort\0xhigh\0" }),
            "native CLI effort on resumed turns");
    }
}

// A local stdio server accepts two steers between successive deltas. RPC
// errors, a turn mismatch, duplicate acknowledgements and EOF must not send
// another turn, lose a draft, create a phantom prompt or stop generation.
fn test_codex_steer(store:const u8[:]) {
    let dir=str(store,"/codex-steer");
    let bin=str(dir,"/codex");
    let program=str("#!/bin/sh\nset -eu\n",
        "read -r init\necho '{\"id\":1,\"result\":{}}'\nread -r ready\nread -r open\n",
        "case \"$open\" in *read-only*approvalPolicy*never*) ;; *) exit 2 ;; esac\n",
        "echo '{\"id\":2,\"result\":{\"thread\":{\"id\":\"home\"}}}'\n",
        "read -r start\necho '{\"id\":3,\"result\":{\"turn\":{\"id\":\"live\"}}}'\n",
        "echo '{\"method\":\"item/agentMessage/delta\",\"params\":{\"threadId\":\"home\",\"turnId\":\"live\",\"delta\":\"先读\"}}'\n",
        "for n in 4 5 6 7 8; do\nread -r line\ncase \"$line\" in\n",
        "  *sandbox*|*approvalPolicy*|*cwd*|*model*) exit 3 ;;\n",
        "  *'\"id\":'$n,*turn/steer*'\"threadId\":\"home\"'*'\"expectedTurnId\":\"live\"'*'\"type\":\"text\"'*) ;;\n",
        "  *) exit 4 ;; esac\ncase \"$n\" in\n",
        "  4) echo '{\"id\":4,\"error\":{\"message\":\"private-rejection\"}}' ;;\n",
        "  5) echo '{\"id\":5,\"result\":{\"turnId\":\"other\"}}' ;;\n",
        "  6) echo '{\"id\":6,\"result\":{\"turnId\":\"live\"}}'\necho '{\"id\":6,\"result\":{\"turnId\":\"live\"}}' ;;\n",
        "  7) echo '{\"id\":6,\"error\":{\"message\":\"stale\"}}'\necho '{\"id\":7,\"result\":{\"turnId\":\"live\"}}' ;;\n",
        "esac\ndone\n",
        "echo '{\"method\":\"item/agentMessage/delta\",\"params\":{\"threadId\":\"home\",\"turnId\":\"live\",\"delta\":\"再写\"}}'\n",
        "echo '{\"method\":\"turn/completed\",\"params\":{\"threadId\":\"home\",\"turn\":{\"id\":\"live\",\"status\":\"completed\"}}}'\n",
        "if read -r extra; then exit 5; fi\nexit 0\n");
    require(make_dir(dir) && write_file(bin,program) && chmod(bin,448),"Codex steer fixture");
    var app=kgame::AppState {..};
    app.kar_store_dir=app.put_txt(dir);
    app.provider_cfg.models[7]=app.put_txt("gpt-test");
    app.codex_models.count=1;
    app.codex_models.entries[0].slug=app.provider_cfg.models[7];
    app.runtimes.push(kgame::DetectedRuntime {backend_id:7,available:true,bin_path:app.put_txt(bin),cli_status:kgame::CliStatus.SignedIn,..});
    app.sessions.push(kgame::SessionInfo {id:12,worktree_id:3,provider:kgame::ProviderKind.CodexCli,
        model:app.provider_cfg.models[7],permission:kgame::PermissionMode.AskBeforeEdits,..});
    app.composer_session=99;
    require(kgame::run_assistant_turn(app,12,"original",dir,1) && !kgame::codex_steer_ready(app,12),"steer before turn ID");
    var sent=0;
    let first="引导 \"A\"\n换行";
    for tick in 0..500 {
        let now=2+tick*10;
        let _=kgame::poll_ai_stream(app,now);
        if app.streams.len==0 { break; }
        if sent<5 && app.streams[0].answer.len>0 && kgame::codex_steer_ready(app,12) {
            if sent==0 {
                require(!kgame::codex_steer(app,99,"wrong chat",now) && !kgame::codex_steer(app,12,"  /plan test",now) &&
                    !kgame::codex_steer(app,12,"  ",now),"foreign, empty or command steer");
                app.attachments.push(kgame::Attachment {sid:12,worktree:3,..});
                require(!kgame::codex_steer(app,12,"attachment",now),"steered with a draft attachment");
                let _=app.attachments.pop();
            } else if sent==1 || sent==2 {
                require(app.messages.len==1 && app.txt(app.sessions[0].draft)=="rejected","failed steer cleared draft or created a bubble");
            } else if sent==3 {
                require(app.messages.len==2 && app.txt(app.sessions[0].draft)=="new draft" &&
                    app.txt(app.messages[1].body)==first && app.messages[1].tool_offset==6 &&
                    app.streams[0].tool_boundary==6,"duplicate ACK, overwritten draft or wrong offset");
            } else {
                require(app.messages.len==3 && app.sessions[0].draft.len==0,"accepted steer did not clear unchanged draft");
            }
            let text=if sent<2 { "rejected" } else if sent==2 { first } else if sent==3 { "second" } else { "unconfirmed" };
            app.sessions[0].draft=app.put_txt(text);
            require(kgame::codex_steer(app,12,text,now) && kgame::codex_steer_pending(app,12) &&
                !kgame::codex_steer(app,12,"duplicate",now),"missing steer or duplicate send while awaiting ACK");
            if sent==2 { app.sessions[0].draft=app.put_txt("new draft"); }
            sent++;
        }
        sleep_ms(10);
    }
    if app.streams.len>0 { kgame::stop_live_ai_stream(app,12,5010); }
    require(sent==5 && app.sessions[0].status==kgame::AgentStatus.Ready && app.sessions[0].kar_turns==1 &&
        app.txt(app.sessions[0].draft)=="unconfirmed" && !kgame::codex_steer_pending(app,12) &&
        app.messages.len==3 && app.txt(app.messages[0].body)=="先读再写","EOF lost draft or interrupted the original generation");
    var raw:u8[>..]=[];
    require(read_file(str(dir,"/",app.txt(app.sessions[0].kar_chat_id),"/1"),raw) &&
        kgame::str_contains_ci(raw,"activity_v1") && !kgame::str_contains_ci(raw,"rejected") &&
        !kgame::str_contains_ci(raw,"unconfirmed") && !kgame::str_contains_ci(raw,"private-rejection"),"persisted unconfirmed steer");
    var restored=kgame::AppState {..};
    restored.kar_store_dir=restored.put_txt(dir);
    let _=kgame::load_kar_chats_for_worktree(restored,3,dir);
    require(restored.messages.len==4 && restored.messages[2].kind==kgame::MsgKind.UserPrompt &&
        restored.messages[2].tool_offset==6 && restored.txt(restored.messages[2].body)==first &&
        restored.messages[3].tool_offset==6 && restored.txt(restored.messages[3].body)=="second","steer activity round trip");
}

fn test_codex(store:const u8[:]) {
    test_model_tuning();
    test_codex_steer(store);
    test_legacy_tools();
    let dir=str(store,"/codex-stream");
    require(make_dir(dir),"Codex fixture directory");
    test_read_links(dir);
    test_file_changes(dir);
    let bin=str(dir,"/codex");
    let program=str("#!/bin/sh\nset -eu\n",
        "[ \"$#\" -eq 2 ] && [ \"$1\" = app-server ] && [ \"$2\" = --stdio ] || exit 1\n",
        "case \"$PATH\" in \"${0%/*}\":/opt/homebrew/bin:* ) ;; *) exit 9 ;; esac\n",
        "read -r init\ncase \"$init\" in *initialize*) ;; *) exit 2 ;; esac\n",
        "echo '{\"id\":1,\"result\":{}}'\n",
        "read -r ready\nread -r open\n",
        "if test -f .seen && ! test -f .blocked; then\n",
        "  case \"$open\" in *approvalPolicy*|*read-only*) exit 11 ;; *workspace-write*) ;; *) exit 12 ;; esac\n",
        "else case \"$open\" in *read-only*approvalPolicy*never*) ;; *) exit 3 ;; esac; fi\n",
        "if test -f .seen; then case \"$open\" in *thread/resume*gpt-BlueTeam*local-id*) ;; *) exit 4 ;; esac\n",
        "else case \"$open\" in *thread/start*gpt-GreenTeam*) ;; *) exit 10 ;; esac; fi\n",
        "echo '{\"id\":2,\"result\":{\"thread\":{\"id\":\"local-id\"}}}'\n",
        "read -r turn\ncase \"$turn\" in *KGAME_INPUT*) ;; *) exit 5 ;; esac\n",
        "echo '{\"id\":3,\"result\":{\"turn\":{\"id\":\"current\"}}}'\n",
        "echo '{\"method\":\"item/started\",\"params\":{\"threadId\":\"local-id\",\"turnId\":\"old\",\"item\":{\"type\":\"commandExecution\",\"id\":\"prior-turn\"}}}'\n",
        "echo '{\"method\":\"turn/completed\",\"params\":{\"threadId\":\"local-id\",\"turn\":{\"id\":\"old\",\"status\":\"completed\"}}}'\n",
        "if test -f .blocked; then echo '{\"id\":4,\"method\":\"item/commandExecution/requestApproval\",\"params\":{}}'; if read -r reply; then echo unexpected > .approved; fi; exit 0; fi\n",
        "echo '{\"method\":\"item/started\",\"params\":{\"threadId\":\"local-id\",\"item\":{\"type\":\"reasoning\"}}}'\n",
        "echo '{\"method\":\"item/started\",\"params\":{\"threadId\":\"other\",\"item\":{\"type\":\"commandExecution\",\"id\":\"other-item\"}}}'\n",
        "echo '{\"method\":\"item/started\",\"params\":{\"threadId\":\"local-id\",\"item\":{\"type\":\"commandExecution\",\"id\":\"read-1\",\"command\":\"private-command\",\"commandActions\":[{\"type\":\"read\",\"path\":\"private-dir/文稿.md\"}]}}}'\n",
        "sleep 0.1\n",
        "echo '{\"method\":\"item/completed\",\"params\":{\"threadId\":\"local-id\",\"item\":{\"type\":\"commandExecution\",\"id\":\"read-1\",\"exitCode\":0,\"aggregatedOutput\":\"private-out\"}}}'\n",
        "echo '{\"method\":\"item/started\",\"params\":{\"threadId\":\"local-id\",\"item\":{\"type\":\"commandExecution\",\"id\":\"read-1\"}}}'\n",
        "echo '{\"method\":\"item/completed\",\"params\":{\"threadId\":\"local-id\",\"item\":{\"type\":\"mcpToolCall\",\"id\":\"mcp-2\",\"status\":\"failed\",\"arguments\":\"private-args\"}}}'\n",
        "echo '{\"method\":\"item/started\",\"params\":{\"threadId\":\"local-id\",\"item\":{\"type\":\"commandExecution\",\"id\":\"pending-3\"}}}'\n",
        "echo '{\"method\":\"item/completed\",\"params\":{\"threadId\":\"local-id\",\"item\":{\"type\":\"reasoning\",\"content\":\"private-marker\"}}}'\n",
        "echo '{\"method\":\"item/started\",\"params\":{\"threadId\":\"local-id\",\"item\":{\"type\":\"agentMessage\"}}}'\n",
        "echo '{\"method\":\"item/agentMessage/delta\",\"params\":{\"threadId\":\"other\",\"delta\":\"wrong\"}}'\n",
        "for i in 1 2; do echo '{\"method\":\"item/agentMessage/delta\",\"params\":{\"threadId\":\"local-id\",\"delta\":\"哈\"}}'; sleep 0.09; done\n",
        "echo '{\"method\":\"item/completed\",\"params\":{\"threadId\":\"local-id\",\"item\":{\"type\":\"agentMessage\",\"text\":\"哈哈！\"}}}'\n",
        "echo '{\"method\":\"thread/tokenUsage/updated\",\"params\":{\"threadId\":\"local-id\",\"tokenUsage\":{\"modelContextWindow\":10000,\"last\":{\"totalTokens\":1500},\"total\":{\"totalTokens\":7000}}}}'\n",
        "echo '{\"method\":\"thread/tokenUsage/updated\",\"params\":{\"threadId\":\"local-id\",\"tokenUsage\":{\"modelContextWindow\":10000,\"last\":{\"totalTokens\":600}}}}'\n",
        "echo '{\"method\":\"thread/tokenUsage/updated\",\"params\":{\"threadId\":\"other\",\"tokenUsage\":{\"modelContextWindow\":20000,\"last\":{\"totalTokens\":300}}}}'\n",
        "echo '{\"method\":\"thread/tokenUsage/updated\",\"params\":{\"threadId\":\"local-id\",\"tokenUsage\":{\"modelContextWindow\":null,\"last\":{\"totalTokens\":200}}}}'\n",
        "touch .seen\n",
        "echo '{\"method\":\"turn/completed\",\"params\":{\"threadId\":\"local-id\",\"turn\":{\"status\":\"completed\"}}}'\n",
        "if read -r extra; then exit 6; fi\nexit 0\n");
    require(write_file(bin,program) && chmod(bin,448),"Codex transport fixture");
    var app=kgame::AppState {..};
    app.kar_store_dir=app.put_txt(dir);
    app.active_worktree_id=3;
    app.provider_cfg.models[7]=app.put_txt("gpt-GreenTeam");
    app.codex_models.count=1;
    app.codex_models.entries[0].slug=app.provider_cfg.models[7];
    app.runtimes.push(kgame::DetectedRuntime {backend_id:7,available:true,bin_path:app.put_txt(bin),cli_status:kgame::CliStatus.SignedIn,..});
    app.sessions.push(kgame::SessionInfo {id:103,worktree_id:3,provider:kgame::ProviderKind.CodexCli,
        model:app.provider_cfg.models[7],permission:kgame::PermissionMode.AskBeforeEdits,..});
    let _=kgame::ensure_pane_tab(app,0,kgame::PaneKind.Chat,"CLI",kgame::ProviderKind.CodexCli,103,-1);
    for attempt in 0..3 {
        if attempt==1 {
            require(kgame::choose_model(app,103,7,"gpt-BlueTeam",4010) &&
                kgame::model_choice_label(app,103)=="gpt-BlueTeam" && kgame::configured_model(app,7)=="gpt-GreenTeam" &&
                app.txt(app.sessions[0].kar_thread_id)=="local-id","chat override changed default or lost Codex resume ID");
            require(kgame::context_usage(app,103).limit==0,"model switch retained another model's usage");
        }
        app.sessions[0].permission=if attempt==1 { kgame::PermissionMode.FullAccess } else { kgame::PermissionMode.AskBeforeEdits };
        if attempt==2 { require(write_file(str(dir,"/.blocked"),"test"),"approval marker"); }
        let mi=app.messages.len;
        require(kgame::run_assistant_turn(app,103,"KGAME_INPUT",dir,1),"launch Codex transport");
        let tmp=str(app.txt(app.streams[0].turn_dir));
        var first=false;
        var second=false;
        for tick in 0..500 {
            let _=kgame::poll_ai_stream(app,2+tick*10);
            if app.streams.len==0 { break; }
            let job=app.streams[0];
            let answer=job.answer.data[..job.answer.len];
            if answer=="哈" { first=true; }
            if answer=="哈哈" { second=true; }
            sleep_ms(10);
        }
        require(app.streams.len==0 && tmp.len>0 && !is_dir(tmp),"Codex subprocess or FIFO leak");
        if attempt==2 {
            require(app.sessions[0].status==kgame::AgentStatus.Error && !file_exists(str(dir,"/.approved")),
                "unsolicited tool request must not be approved");
        } else {
            require(app.messages.len==mi+5 && app.txt(app.messages[mi+2].title)=="read_file" &&
                app.txt(app.messages[mi+2].tool_subject)=="文稿.md" && app.txt(app.messages[mi+2].timestamp)=="done" &&
                app.txt(app.messages[mi+3].timestamp)=="error" && app.txt(app.messages[mi+4].timestamp)=="stopped",
                "Codex activity must reconcile events once per item and retire unfinished tools");
            for marker in ["private-dir","private-command","private-out","private-args","other-item","prior-turn"] {
                require(!kgame::str_contains_ci(app.arena_bytes,marker),"Codex activity leaked raw data or another thread");
            }
            let usage=kgame::context_usage(app,103);
            let bar=kgame::context_track(usage,500);
            require(usage.external && usage.total==600 && usage.limit==10000 && bar.reported==30 && bar.remaining==470,
                "Codex occupancy should use the latest matching window, not cumulative or foreign totals");
            for part in usage.parts { require(part==0,"CLI categories must remain unknown"); }
            require(app.messages[mi].worked_ms>0 && app.messages[mi+2].tool_offset==0 &&
                app.messages[mi+2].tool_path.len==0 && app.messages[mi+2].tool_last==0,"turn duration or unreported file details");
            require(first && second && app.txt(app.messages[mi].body)=="哈哈！" &&
                app.sessions[0].status==kgame::AgentStatus.Ready && app.txt(app.sessions[0].kar_thread_id)=="local-id",
                "Codex deltas, final reconciliation or resume failed");
            require(app.messages[mi+1].reasoning_ms>0 && app.messages[mi+1].body.len==0 &&
                !kgame::str_contains_ci(app.arena_bytes,"private-marker"),"reasoning timing leaked content");
        }
    }
    kgame::out_line("PASS Codex stdio deltas, UTF-8, completion, resume, approval refusal and cleanup");
}

// Input and output use only temporary fixture files. Neither the patch nor
// its absolute path belongs in a chat message, even when the event replays.
fn test_file_changes(dir:const u8[:]) {
    let file=str(dir,"/新文稿.md");
    let other=str(dir,"/second.txt");
    var app=kgame::AppState {..};
    app.worktrees.push(kgame::WorktreeInfo {id:3,path:app.put_txt(dir),..});
    app.sessions.push(kgame::SessionInfo {id:9,worktree_id:3,..});
    app.active_worktree_id=42;
    var job=kgame::LiveAiStream {backend:7,session_id:9,msg_id:321,kar_turn:1,cwd_path:app.put_txt(dir),..};
    defer kgame::cleanup_stream(app,job);
    let changes=str("\"changes\":[{\"path\":",kgame::kar_json_quote(file),",\"kind\":{\"type\":\"add\"},\"diff\":\"private-write\"},",
        "{\"path\":\"second.txt\",\"kind\":{\"type\":\"update\"},\"diff\":\"--- a\\n+++ b\\n@@ -1 +1,2 @@\\n-private-old\\n+new\\n+two\\n\"}]");
    let start=str("{\"type\":\"item.started\",\"item\":{\"type\":\"fileChange\",\"id\":\"files\",",changes,"}}\n");
    let done=str("{\"type\":\"item.completed\",\"item\":{\"type\":\"fileChange\",\"id\":\"files\",",changes,"}}\n");
    require(write_file(other,"private-old\n"),"prepare update");
    defer delete_file(other);
    require(kgame::process_stream_lines(app,job,start,1) && job.active_tools==2 && app.messages.len==2 &&
        app.messages[0].tool_path.len==0 && app.messages[1].tool_path.len==0,"pending write published a file link");
    require(write_file(file,"private-write\n\nthird\n") && write_file(other,"new\ntwo\n"),"create and update");
    defer delete_file(file);
    let _=kgame::process_stream_lines(app,job,str(done,done),2);
    require(job.active_tools==0 && job.tool_rows==2 && app.messages.len==2 &&
        app.txt(app.messages[0].title)=="create_file" && app.txt(app.messages[0].tool_path)=="新文稿.md" &&
        app.txt(app.messages[0].tool_subject)=="新文稿.md" && app.messages[0].delta_add==3 && app.messages[0].delta_del==0 &&
        app.txt(app.messages[1].title)=="edit_file" && app.txt(app.messages[1].tool_path)=="second.txt" &&
        app.messages[1].delta_add==2 && app.messages[1].delta_del==1 && !kgame::str_contains_ci(app.arena_bytes,"private-"),
        "multi-file changes, counts, duplicate completion or patch redaction");
    let error="{\"type\":\"item.completed\",\"item\":{\"type\":\"file_change\",\"id\":\"failed\",\"status\":\"failed\",\"changes\":[{\"kind\":\"add\",\"path\":\"second.txt\"}]}}\n";
    let outside="{\"type\":\"item.completed\",\"item\":{\"type\":\"file_change\",\"id\":\"outside\",\"changes\":[{\"kind\":\"add\",\"path\":\"../second.txt\"}]}}\n";
    require(kgame::process_stream_lines(app,job,str(error,outside),3) && app.messages.len==4 &&
        app.messages[2].tool_path.len==0 && app.messages[2].delta_add==0 && app.messages[3].tool_path.len==0 &&
        app.messages[3].delta_add==0,"failed or unrelated write became clickable");
    // Both completions arrive after all three lines are already on disk.
    let add="{\"type\":\"item.completed\",\"item\":{\"type\":\"file_change\",\"id\":\"batch-add\",\"changes\":[{\"kind\":\"add\",\"path\":\"新文稿.md\",\"diff\":\"@@ -0,0 +1,2 @@\\n+private-write\\n+\\n\"}]}}\n";
    let append="{\"type\":\"item.completed\",\"item\":{\"type\":\"file_change\",\"id\":\"batch-edit\",\"changes\":[{\"kind\":\"update\",\"path\":\"新文稿.md\",\"diff\":\"@@ -2,0 +3 @@\\n+third\\n\"}]}}\n";
    require(kgame::process_stream_lines(app,job,str(add,append),4) && app.messages.len==6 &&
        app.messages[4].delta_add==2 && app.messages[5].delta_add==1,"late create counted the subsequent edit twice");
}
