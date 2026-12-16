namespace codex_stream_fixture;
import kwrok;
import os;
import std;

fn require(ok:bool,why:const u8[:]) { if !ok { abort(why); } }

// Exercise the actual asynchronous transport including flush, stream
// partials, resume and shutdown. The executable cannot access a model.
fn test_legacy_tools() {
    var app=kwrok::AppState {..};
    var job=kwrok::LiveAiStream {backend:7,session_id:8,msg_id:31,kar_turn:1,..};
    defer kwrok::cleanup_stream(app,job);
    let init="{\"type\":\"thread.started\",\"thread_id\":\"test-thread\"}\n";
    let read="{\"type\":\"item.started\",\"item\":{\"type\":\"command_execution\",\"id\":\"r1\",\"command\":\"hidden-input\",\"command_actions\":[{\"type\":\"read\",\"path\":\"hidden-path/story.txt\"}]}}\n";
    let done="{\"type\":\"item.completed\",\"item\":{\"type\":\"command_execution\",\"id\":\"r1\",\"exit_code\":2,\"aggregated_output\":\"hidden-output\"}}\n";
    let cancel="{\"type\":\"item.completed\",\"item\":{\"type\":\"mcp_tool_call\",\"id\":\"m1\",\"status\":\"canceled\"}}\n";
    let failed="{\"type\":\"item.completed\",\"item\":{\"type\":\"dynamic_tool_call\",\"id\":\"d1\",\"success\":false}}\n";
    require(kwrok::process_stream_lines(app,job,str(init,read,done,cancel,failed),10) &&
        app.messages.len==3 && job.active_tools==0 && job.answer.len==0 &&
        app.txt(app.messages[0].tool_subject)=="story.txt" && app.txt(app.messages[0].timestamp)=="error" &&
        app.txt(app.messages[1].timestamp)=="stopped" && app.txt(app.messages[2].timestamp)=="error" &&
        !kwrok::str_contains_ci(app.arena_bytes,"hidden-"),"legacy Codex tool states or redaction");
}

fn test_read_links(dir:const u8[:]) {
    let file=str(dir,"/Guide.md");
    require(write_file(file,"alpha\nbeta\ngamma\ndelta\n"),"guide fixture");
    defer delete_file(file);
    var app=kwrok::AppState {..};
    app.worktrees.push(kwrok::WorktreeInfo {id:3,path:app.put_txt(dir),..});
    app.sessions.push(kwrok::SessionInfo {id:9,worktree_id:3,..});
    app.active_worktree_id=42;
    require(kwrok::tool_document(app,9,dir,file)=="Guide.md" && kwrok::tool_document(app,9,dir,"./Guide.md")=="Guide.md" &&
        kwrok::tool_document(app,9,dir,"missing.md").len==0 && kwrok::tool_document(app,9,dir,"../Guide.md").len==0 &&
        kwrok::tool_document(app,9,dir,"/etc/hosts").len==0 && kwrok::tool_document(app,42,dir,file).len==0,
        "read links crossed the owning worktree or pointed to a missing file");
    var out:u8[>..]=[];
    require(kwrok::agent_exec_tool(app,9,dir,"read_file","{\"path\":\"Guide.md\",\"start_line\":2,\"end_line\":10}",1,out),
        "read fixture range");
    let first,last=kwrok::kar_read_lines(out);
    require(first==2 && last==4,"Kar counted a terminal newline or an unreturned line");
    var job=kwrok::LiveAiStream {backend:7,session_id:9,msg_id:21,kar_turn:1,cwd_path:app.put_txt(dir),..};
    defer kwrok::cleanup_stream(app,job);
    let text="{\"type\":\"item.completed\",\"item\":{\"type\":\"agent_message\",\"text\":\"先检查。\"}}\n";
    let read="{\"type\":\"item.started\",\"item\":{\"type\":\"command_execution\",\"id\":\"read\",\"command_actions\":[{\"type\":\"read\",\"path\":\"Guide.md\",\"startLine\":1,\"endLine\":4}]}}\n";
    let done="{\"type\":\"item.completed\",\"item\":{\"type\":\"command_execution\",\"id\":\"read\",\"exit_code\":0}}\n";
    require(kwrok::process_stream_lines(app,job,str(text,read,done),100) && app.messages.len==1 &&
        app.txt(app.messages[0].tool_path)=="Guide.md" && app.messages[0].tool_line==1 && app.messages[0].tool_last==4 &&
        app.messages[0].tool_offset==12 && app.messages[0].body.len==0,"read file target, range or byte offset");
    var other=kwrok::LiveAiStream {backend:7,session_id:9,msg_id:22,kar_turn:2,cwd_path:app.put_txt(dir),..};
    defer kwrok::cleanup_stream(app,other);
    require(make_dir(str(dir,"/sub")) && write_file(str(dir,"/sub/Guide.md"),"other"),"second file fixture");
    defer delete_dir(str(dir,"/sub"));
    defer delete_file(str(dir,"/sub/Guide.md"));
    let changed="{\"type\":\"item.completed\",\"item\":{\"type\":\"command_execution\",\"id\":\"read\",\"command_actions\":[{\"type\":\"read\",\"path\":\"sub/Guide.md\",\"startLine\":9}]}}\n";
    let _=kwrok::process_stream_lines(app,other,str(read,changed),115);
    require(app.messages.len==2 && app.messages[1].tool_path.len==0 && app.messages[1].tool_line==0,
        "a conflicting completed read kept a link to its earlier namesake");
    other.kar_turn=3;
    let _=kwrok::process_stream_lines(app,other,read,120);
    kwrok::cli_close_activity(app,other,true,false);
    require(app.messages.len==3 && app.messages[2].tool_path.len==0 && app.messages[2].tool_line==0 &&
        app.txt(app.messages[0].tool_path)=="Guide.md","cancelled read retained a link or invalidated a previous turn");
}

fn test_codex(store:const u8[:]) {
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
        "read -r turn\ncase \"$turn\" in *KWORK_INPUT*) ;; *) exit 5 ;; esac\n",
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
    var app=kwrok::AppState {..};
    app.kar_store_dir=app.put_txt(dir);
    app.active_worktree_id=3;
    app.provider_cfg.models[7]=app.put_txt("gpt-GreenTeam");
    app.codex_models.count=1;
    app.codex_models.entries[0].slug=app.provider_cfg.models[7];
    app.runtimes.push(kwrok::DetectedRuntime {backend_id:7,available:true,bin_path:app.put_txt(bin),cli_status:kwrok::CliStatus.SignedIn,..});
    app.sessions.push(kwrok::SessionInfo {id:103,worktree_id:3,provider:kwrok::ProviderKind.CodexCli,
        model:app.provider_cfg.models[7],permission:kwrok::PermissionMode.AskBeforeEdits,..});
    let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"CLI",kwrok::ProviderKind.CodexCli,103,-1);
    for attempt in 0..3 {
        if attempt==1 {
            require(kwrok::choose_model(app,103,7,"gpt-BlueTeam",4010) &&
                kwrok::model_choice_label(app,103)=="gpt-BlueTeam" && kwrok::configured_model(app,7)=="gpt-GreenTeam" &&
                app.txt(app.sessions[0].kar_thread_id)=="local-id","chat override changed default or lost Codex resume ID");
            require(kwrok::context_usage(app,103).limit==0,"model switch retained another model's usage");
        }
        app.sessions[0].permission=if attempt==1 { kwrok::PermissionMode.FullAccess } else { kwrok::PermissionMode.AskBeforeEdits };
        if attempt==2 { require(write_file(str(dir,"/.blocked"),"test"),"approval marker"); }
        let mi=app.messages.len;
        require(kwrok::run_assistant_turn(app,103,"KWORK_INPUT",dir,1),"launch Codex transport");
        let tmp=str(app.txt(app.streams[0].turn_dir));
        var first=false;
        var second=false;
        for tick in 0..500 {
            let _=kwrok::poll_ai_stream(app,2+tick*10);
            if app.streams.len==0 { break; }
            let job=app.streams[0];
            let answer=job.answer.data[..job.answer.len];
            if answer=="哈" { first=true; }
            if answer=="哈哈" { second=true; }
            sleep_ms(10);
        }
        require(app.streams.len==0 && tmp.len>0 && !is_dir(tmp),"Codex subprocess or FIFO leak");
        if attempt==2 {
            require(app.sessions[0].status==kwrok::AgentStatus.Error && !file_exists(str(dir,"/.approved")),
                "unsolicited tool request must not be approved");
        } else {
            require(app.messages.len==mi+5 && app.txt(app.messages[mi+2].title)=="read_file" &&
                app.txt(app.messages[mi+2].tool_subject)=="文稿.md" && app.txt(app.messages[mi+2].timestamp)=="done" &&
                app.txt(app.messages[mi+3].timestamp)=="error" && app.txt(app.messages[mi+4].timestamp)=="stopped",
                "Codex activity must reconcile events once per item and retire unfinished tools");
            for marker in ["private-dir","private-command","private-out","private-args","other-item","prior-turn"] {
                require(!kwrok::str_contains_ci(app.arena_bytes,marker),"Codex activity leaked raw data or another thread");
            }
            let usage=kwrok::context_usage(app,103);
            let bar=kwrok::context_track(usage,500);
            require(usage.external && usage.total==600 && usage.limit==10000 && bar.reported==30 && bar.remaining==470,
                "Codex occupancy should use the latest matching window, not cumulative or foreign totals");
            for part in usage.parts { require(part==0,"CLI categories must remain unknown"); }
            require(app.messages[mi].worked_ms>0 && app.messages[mi+2].tool_offset==0 &&
                app.messages[mi+2].tool_path.len==0 && app.messages[mi+2].tool_last==0,"turn duration or unreported file details");
            require(first && second && app.txt(app.messages[mi].body)=="哈哈！" &&
                app.sessions[0].status==kwrok::AgentStatus.Ready && app.txt(app.sessions[0].kar_thread_id)=="local-id",
                "Codex deltas, final reconciliation or resume failed");
            require(app.messages[mi+1].reasoning_ms>0 && app.messages[mi+1].body.len==0 &&
                !kwrok::str_contains_ci(app.arena_bytes,"private-marker"),"reasoning timing leaked content");
        }
    }
    kwrok::out_line("PASS Codex stdio deltas, UTF-8, completion, resume, approval refusal and cleanup");
}

// Input and output use only temporary fixture files. Neither the patch nor
// its absolute path belongs in a chat message, even when the event replays.
fn test_file_changes(dir:const u8[:]) {
    let file=str(dir,"/新文稿.md");
    let other=str(dir,"/second.txt");
    var app=kwrok::AppState {..};
    app.worktrees.push(kwrok::WorktreeInfo {id:3,path:app.put_txt(dir),..});
    app.sessions.push(kwrok::SessionInfo {id:9,worktree_id:3,..});
    app.active_worktree_id=42;
    var job=kwrok::LiveAiStream {backend:7,session_id:9,msg_id:321,kar_turn:1,cwd_path:app.put_txt(dir),..};
    defer kwrok::cleanup_stream(app,job);
    let changes=str("\"changes\":[{\"path\":",kwrok::kar_json_quote(file),",\"kind\":{\"type\":\"add\"},\"diff\":\"private-write\"},",
        "{\"path\":\"second.txt\",\"kind\":{\"type\":\"update\"},\"diff\":\"--- a\\n+++ b\\n@@ -1 +1,2 @@\\n-private-old\\n+new\\n+two\\n\"}]");
    let start=str("{\"type\":\"item.started\",\"item\":{\"type\":\"fileChange\",\"id\":\"files\",",changes,"}}\n");
    let done=str("{\"type\":\"item.completed\",\"item\":{\"type\":\"fileChange\",\"id\":\"files\",",changes,"}}\n");
    require(write_file(other,"private-old\n"),"prepare update");
    defer delete_file(other);
    require(kwrok::process_stream_lines(app,job,start,1) && job.active_tools==2 && app.messages.len==2 &&
        app.messages[0].tool_path.len==0 && app.messages[1].tool_path.len==0,"pending write published a file link");
    require(write_file(file,"private-write\n\nthird\n") && write_file(other,"new\ntwo\n"),"create and update");
    defer delete_file(file);
    let _=kwrok::process_stream_lines(app,job,str(done,done),2);
    require(job.active_tools==0 && job.tool_rows==2 && app.messages.len==2 &&
        app.txt(app.messages[0].title)=="create_file" && app.txt(app.messages[0].tool_path)=="新文稿.md" &&
        app.txt(app.messages[0].tool_subject)=="新文稿.md" && app.messages[0].delta_add==3 && app.messages[0].delta_del==0 &&
        app.txt(app.messages[1].title)=="edit_file" && app.txt(app.messages[1].tool_path)=="second.txt" &&
        app.messages[1].delta_add==2 && app.messages[1].delta_del==1 && !kwrok::str_contains_ci(app.arena_bytes,"private-"),
        "multi-file changes, counts, duplicate completion or patch redaction");
    let error="{\"type\":\"item.completed\",\"item\":{\"type\":\"file_change\",\"id\":\"failed\",\"status\":\"failed\",\"changes\":[{\"kind\":\"add\",\"path\":\"second.txt\"}]}}\n";
    let outside="{\"type\":\"item.completed\",\"item\":{\"type\":\"file_change\",\"id\":\"outside\",\"changes\":[{\"kind\":\"add\",\"path\":\"../second.txt\"}]}}\n";
    require(kwrok::process_stream_lines(app,job,str(error,outside),3) && app.messages.len==4 &&
        app.messages[2].tool_path.len==0 && app.messages[2].delta_add==0 && app.messages[3].tool_path.len==0 &&
        app.messages[3].delta_add==0,"failed or unrelated write became clickable");
    // Both completions arrive after all three lines are already on disk.
    let add="{\"type\":\"item.completed\",\"item\":{\"type\":\"file_change\",\"id\":\"batch-add\",\"changes\":[{\"kind\":\"add\",\"path\":\"新文稿.md\",\"diff\":\"@@ -0,0 +1,2 @@\\n+private-write\\n+\\n\"}]}}\n";
    let append="{\"type\":\"item.completed\",\"item\":{\"type\":\"file_change\",\"id\":\"batch-edit\",\"changes\":[{\"kind\":\"update\",\"path\":\"新文稿.md\",\"diff\":\"@@ -2,0 +3 @@\\n+third\\n\"}]}}\n";
    require(kwrok::process_stream_lines(app,job,str(add,append),4) && app.messages.len==6 &&
        app.messages[4].delta_add==2 && app.messages[5].delta_add==1,"late create counted the subsequent edit twice");
}
