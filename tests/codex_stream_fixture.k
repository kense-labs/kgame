namespace codex_stream_fixture;
import kwrok;
import os;
import std;

fn require(ok:bool,why:const u8[:]) { if !ok { abort(why); } }

// Exercise the actual asynchronous transport including flush, stream
// partials, resume and shutdown. The executable cannot access a model.
fn test_codex(store:const u8[:]) {
    let dir=str(store,"/codex-stream");
    require(make_dir(dir),"Codex fixture directory");
    let bin=str(dir,"/codex");
    let program=str("#!/bin/sh\nset -eu\n",
        "[ \"$#\" -eq 2 ] && [ \"$1\" = app-server ] && [ \"$2\" = --stdio ] || exit 1\n",
        "case \"$PATH\" in \"${0%/*}\":/opt/homebrew/bin:* ) ;; *) exit 9 ;; esac\n",
        "read -r init\ncase \"$init\" in *initialize*) ;; *) exit 2 ;; esac\n",
        "echo '{\"id\":1,\"result\":{}}'\n",
        "read -r ready\nread -r open\n",
        "case \"$open\" in *read-only*) ;; *) exit 3 ;; esac\n",
        "if test -f .seen; then case \"$open\" in *thread/resume*gpt-BlueTeam*local-id*) ;; *) exit 4 ;; esac\n",
        "else case \"$open\" in *thread/start*gpt-GreenTeam*) ;; *) exit 10 ;; esac; fi\n",
        "echo '{\"id\":2,\"result\":{\"thread\":{\"id\":\"local-id\"}}}'\n",
        "read -r turn\ncase \"$turn\" in *KWORK_INPUT*) ;; *) exit 5 ;; esac\n",
        "echo '{\"id\":3,\"result\":{}}'\n",
        "if test -f .blocked; then echo '{\"id\":4,\"method\":\"item/commandExecution/requestApproval\",\"params\":{}}'; if read -r reply; then echo unexpected > .approved; fi; exit 0; fi\n",
        "echo '{\"method\":\"item/started\",\"params\":{\"threadId\":\"local-id\",\"item\":{\"type\":\"reasoning\"}}}'\n",
        "sleep 0.1\n",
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
            let usage=kwrok::context_usage(app,103);
            let bar=kwrok::context_track(usage,500);
            require(usage.external && usage.total==600 && usage.limit==10000 && bar.reported==30 && bar.remaining==470,
                "Codex occupancy should use the latest matching window, not cumulative or foreign totals");
            for part in usage.parts { require(part==0,"CLI categories must remain unknown"); }
            require(first && second && app.txt(app.messages[mi].body)=="哈哈！" &&
                app.sessions[0].status==kwrok::AgentStatus.Ready && app.txt(app.sessions[0].kar_thread_id)=="local-id",
                "Codex deltas, final reconciliation or resume failed");
            require(app.messages[mi+1].reasoning_ms>0 && app.messages[mi+1].body.len==0 &&
                !kwrok::str_contains_ci(app.arena_bytes,"private-marker"),"reasoning timing leaked content");
        }
    }
    kwrok::out_line("PASS Codex stdio deltas, UTF-8, completion, resume, approval refusal and cleanup");
}
