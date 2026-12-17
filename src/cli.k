namespace kgame;
import os;
import json;
import std;

// Full Headless Pure-K Kar + kgame Control Plane CLI:
//   kgame --cli status [--json]
//   kgame --cli providers [--json]
//   kgame --cli adapters
//   kgame --cli skills list
//   kgame --cli mcp list|call <server> <tool> [json_args]
//   kgame --cli worktree list|create <name> [prompt]|merge <name> [--squash|--cherry-pick] [--cleanup]
//   kgame --cli chat list|search <query>|rollback <chat_id> <turn>|fork <chat_id> <turn>
//   kgame --cli orch create <objective>|spawn <run_id> <role> <prompt> [--backend <id>] [--model <id>]
//   kgame --cli orch parallel <run_id> <role> <prompt> [options] --and <role> <prompt> [options]
//   kgame --cli orch status [run_id]|collect <run_id>|cancel <run_id>
//   kgame --cli github issues|prs|pr-comments <pr_num>|pr-create <title> [base]
//   kgame --cli linear issues
//   kgame --cli automation list|tick|install-launchd [interval_s]|uninstall-launchd
//   kgame --cli pty list|daemon <id> [cwd]|attach <id>|send <id> <text>|kill <id>
//   kgame --cli serve [port] [--lan]

fn out_line(s: const u8[:]) {
    write_stdout(s);
    write_stdout("\n");
}

fn cli_arg(argv: const u8[:][:], idx: i64) -> u8[>..] {
    if idx >= 0 && idx < argv.len { str(argv[idx]) } else { str("") }
}

fn cli_worker_model(app:AppState&,options:const u8[:][:]) -> ModelRef {
    var choice=ModelRef {..};
    var i=0;
    while i<options.len {
        if i+1>=options.len || !orch_worker_option(app,choice,options[i],options[i+1]) { return ModelRef {..}; }
        i+=2;
    }
    orch_worker_model(app,choice,app.provider_cfg.active_backend)
}

// Keep a single owner of the run file and the live pipes. Two independent
// "spawn" processes could allocate the same branch and overwrite each other.
// Validate the complete pair before starting any paid request.
fn cli_orch_workers(app:AppState&,rid:i64,offset:i64,parallel:bool) -> i32 {
    let argv=args();
    let tasks=argv[offset..];
    let count=if parallel { 2 } else { 1 };
    var offsets=[0,0];
    var choices=[ModelRef {..};2];
    var ids=[-1,-1];
    var start=0;
    var valid=rid>0;
    for i in count {
        if !valid || start+2>tasks.len { valid=false; break; }
        var end=start+2;
        while end<tasks.len && tasks[end]!="--and" { end++; }
        let choice=cli_worker_model(app,tasks[start+2..end]);
        valid=choice.backend>=0 && trim_slice(tasks[start+1]).len>0 &&
            (!parallel || (trim_slice(tasks[start]).len>0 && backend_is_ready(app,choice.backend))) &&
            (if i+1==count { end==tasks.len } else { end<tasks.len });
        choices[i]=choice;
        offsets[i]=start;
        start=end+1;
    }
    if parallel {
        // Non-Git projects share a directory, so never start simultaneous
        // writers there. A pair always gets two independent worktrees.
        var isolated=false;
        for r in app.orch_runs {
            if r.id!=rid { continue; }
            let pi=find_project_idx(app,r.project_id);
            isolated=pi>=0 && app.projects[pi].is_git;
        }
        if !valid || !isolated {
            out_line("{\"ok\":false,\"worker_ids\":[],\"error\":\"Expected a Git run and two enabled worker tasks separated by --and.\"}");
            return 1;
        }
    } else if !valid {
        out_line("{\"ok\":false,\"worker_id\":-1,\"error\":\"Expected a run ID, role and task followed by optional --backend and --model with enabled values.\"}");
        return 1;
    }
    let first=app.orch_workers.len;
    for i in count {
        let at=offsets[i];
        let choice=choices[i];
        let model=str(app.txt(choice.id));
        let role=str(tasks[at]);
        let prompt=str(tasks[at+1]);
        if !orch_spawn_worker(app,rid,role,prompt,choice.backend,model,time_ns()/1000000,ids[i]) { break; }
        if app.orch_workers[first+i].phase!=OrchPhase.Running { break; }
    }
    // Drain even a partially launched pair. Persist a fast worker's result
    // immediately, independently of its sibling's outcome and finish time.
    while app.streams.len>0 {
        let before=app.streams.len;
        let _=poll_ai_stream(app,time_ns()/1000000);
        if app.streams.len<before { let _=orch_sync_workers(app,time_ns()/1000000); }
        if app.streams.len>0 { sleep_ms(12); }
    }
    var ok=app.orch_workers.len==first+count;
    if app.orch_workers.len>first {
        let _=orch_sync_workers(app,time_ns()/1000000);
        for i in first..app.orch_workers.len {
            if app.orch_workers[i].phase!=OrchPhase.Completed { ok=false; }
        }
        if !save_orchestrations(app) { ok=false; }
    }
    let result=if ok { "true" } else { "false" };
    if parallel { out_line(str("{\"ok\":",result,",\"worker_ids\":[",ids[0],",",ids[1],"]}")); }
    else { out_line(str("{\"ok\":",result,",\"worker_id\":",ids[0],"}")); }
    if ok { 0 } else { 1 }
}

fn run_cli(start_idx: i64) -> i32 {
    let argv = args();
    if start_idx >= argv.len {
        out_line("kgame v0.4.4 (Pure K Kar Engine + KGPUI v1.0.0)");
        out_line("Usage:");
        out_line("  kgame --cli game list | game genres | game new <tide|orbit|sprout|duel|frontier|genre|2d-genre|3d-genre> [parent-directory]");
        out_line("  kgame --cli status [--json]");
        out_line("  kgame --cli providers [--json]");
        out_line("  kgame --cli adapters");
        out_line("  kgame --cli skills list");
        out_line("  kgame --cli mcp list | call <server> <tool> [json_args]");
        out_line("  kgame --cli worktree list | create <name> [prompt] | merge <branch> [--squash|--cherry-pick] [--cleanup]");
        out_line("  kgame --cli chat list | search <query> | rollback <chat_id> <turn> | fork <chat_id> <turn>");
        out_line("  kgame --cli orch create <objective> | status [run_id] | collect <run_id> | cancel <run_id>");
        out_line("  kgame --cli orch spawn <run_id> <role> <prompt> [--backend <id|claude|codex|grok>] [--model <id>]");
        out_line("  kgame --cli orch parallel <run_id> <role> <prompt> [--backend <id>] [--model <id>] --and <role> <prompt> [--backend <id>] [--model <id>]");
        out_line("  kgame --cli github issues | prs | pr-comments <num> | pr-create <title> [base]");
        out_line("  kgame --cli linear issues");
        out_line("  kgame --cli automation list | tick | install-launchd [secs] | uninstall-launchd");
        out_line("  kgame --cli pty list | daemon <id> [cwd] | attach <id> | send <id> <text> | kill <id>");
        out_line("  kgame --cli serve [port] [--lan]");
        out_line("  kgame --smoke");
        out_line("  kgame --screenshot <scene> <out.png> [width height]");
        return 0;
    }

    let cmd = cli_arg(argv, start_idx);
    let arg1 = cli_arg(argv, start_idx + 1);
    let arg2 = cli_arg(argv, start_idx + 2);
    let arg3 = cli_arg(argv, start_idx + 3);
    let arg4 = cli_arg(argv, start_idx + 4);

    if cmd=="game" { return game_cli(arg1,arg2,arg3); }

    // PTY daemon & control operate without full workspace hydration for instant response
    if str_eq(cmd, "pty") {
        let sub = if arg1.len > 0 { arg1[..] } else { "list" };
        if str_eq(sub, "list") {
            var list: u8[>..] = [];
            let n = pty_daemon_list(list);
            if n == 0 { out_line("No active background PTY sessions."); }
            else { write_stdout(list); }
            return 0;
        }
        if str_eq(sub, "daemon") && arg2.len > 0 {
            let idle = if arg4.len > 0 { parse_i64_prefix(arg4) } else { 0 };
            return pty_daemon_serve(arg2, arg3, idle);
        }
        if (str_eq(sub, "attach") || str_eq(sub, "read") || str_eq(sub, "kill")) && arg2.len > 0 {
            var resp: u8[>..] = [];
            if pty_daemon_request(arg2, sub, "", resp) { write_stdout(resp); return 0; }
            out_line("PTY session unavailable.");
            return 1;
        }
        if str_eq(sub, "send") && arg2.len > 0 {
            var resp: u8[>..] = [];
            if pty_daemon_request(arg2, "send", arg3, resp) { write_stdout(resp); return 0; }
            out_line("PTY send failed.");
            return 1;
        }
        out_line(str("Unknown pty subcommand: ", sub));
        return 1;
    }

    var app = AppState { .. };
    init_editors();
    let check_models=cmd=="providers" || cmd=="agents" || (cmd=="orch" && (arg1=="spawn" || arg1=="parallel"));
    // Resolve the same active project and disabled integrations as the desktop
    // before workspace hydration discovers skills or opens an MCP transport.
    let integrations=cmd=="skills" || cmd=="mcp" || cmd=="serve";
    if check_models || integrations || (cmd=="automation" && arg1=="tick") { let _=load_default_state(app); }
    hydrate_real_workspace(app, 0, false);
    if check_models {
        // Headless commands do not have the desktop's per-frame login poll.
        // Only verify configured CLIs. Never start an interactive login.
        let _=provider_login_tick(app,clock_ns()/1000000);
        while provider_login_busy() {
            sleep_ms(15);
            let _=provider_login_tick(app,clock_ns()/1000000);
        }
    }
    let now_ms = time_ns() / 1000000;
    let act_dir = str(active_worktree_dir(app));

    if str_eq(cmd, "status") {
        if str_eq(arg1, "--json") {
            var js: u8[>..] = [];
            companion_build_state_json(app, js);
            write_stdout(js);
            return 0;
        }
        out_line("kgame v0.4.4 — Pure K Kar Engine + KGPUI Native Metal");
        out_line(str("  Kar Store: ", app.txt(app.kar_store_dir), " (", app.kar_total_chats, " chats)"));
        out_line(str("  Projects:  ", app.projects.len));
        out_line(str("  Worktrees: ", app.worktrees.len));
        out_line(str("  Sessions:  ", app.sessions.len));
        out_line(str("  Inbox:     ", attention_inbox_count(app)));
        out_line(str("  Skills:    ", app.skills.len));
        out_line(str("  MCP Srvs:  ", app.mcp_servers.len));
        out_line(str("  Orch Runs: ", app.orch_runs.len));
        out_line(str("  Changes:   ", app.diff_files.len));
        out_line(str("  Ports:     ", app.ports.len));
        return 0;
    }

    if str_eq(cmd, "providers") || str_eq(cmd, "agents") {
        if str_eq(arg1, "--json") {
            var js: u8[>..] = [];
            js.append("{\"providers\":[");
            for i in app.runtimes.len {
                if i > 0 { js.push(','); }
                js.append("{\"id\":"); format(js, app.runtimes[i].backend_id);
                js.append(",\"name\":"); json::format_string(js, app.txt(app.runtimes[i].name));
                js.append(",\"available\":"); json::format_bool(js, app.runtimes[i].available);
                js.append(",\"detail\":"); json::format_string(js, app.txt(app.runtimes[i].detail));
                js.push('}');
            }
            js.append("]}");
            out_line(js);
            return 0;
        }
        out_line("Detected Real AI Providers & Local CLIs:");
        for rt in app.runtimes {
            out_line(str("  [", if rt.available { "READY" } else { "  -  " }, "] ", app.txt(rt.name), " — ", app.txt(rt.detail)));
        }
        return 0;
    }

    if str_eq(cmd, "adapters") {
        for ad in app.cli_adapters {
            out_line(str("  [", if ad.available { "READY" } else { "  -  " }, "] ", app.txt(ad.id),
                         " (", app.txt(ad.name), ", ", cli_protocol_name(ad.protocol), ") ", app.txt(ad.resolved_path)));
        }
        return 0;
    }

    if str_eq(cmd, "skills") {
        for sk in app.skills {
            out_line(str("  [", if sk.scope == 0 { "project" } else { "global" }, "] ", app.txt(sk.name), if sk.enabled { "" } else { " [disabled]" }, " — ", app.txt(sk.desc)));
        }
        return 0;
    }

    if str_eq(cmd, "mcp") {
        let sub = if arg1.len > 0 { arg1[..] } else { "list" };
        if str_eq(sub, "list") {
            for i in app.mcp_servers.len {
                let server = app.mcp_servers[i];
                let label = str("  ", app.txt(server.name), " [", if server.transport == 1 { "http" } else { "stdio" }, "]");
                if !server.enabled { out_line(str(label, " disabled")); continue; }
                let _ = mcp_refresh_server_tools(app, i, act_dir);
                let s = app.mcp_servers[i];
                out_line(str(label, " connected=", s.connected, " tools=", s.tool_count));
            }
            return 0;
        }
        if str_eq(sub, "call") && arg2.len > 0 && arg3.len > 0 {
            var res: u8[>..] = [];
            let ok = mcp_call_tool(app, arg2, arg3, arg4, act_dir, res);
            out_line(res);
            return if ok { 0 } else { 1 };
        }
        out_line(str("Unknown mcp subcommand: ", sub));
        return 1;
    }

    if str_eq(cmd, "worktree") {
        let sub = if arg1.len > 0 { arg1[..] } else { "list" };
        if str_eq(sub, "list") {
            for w in app.worktrees {
                out_line(str("  [", w.id, "] ", app.txt(w.name), " (", app.txt(w.branch), ") primary=", w.is_primary, " changed=", w.changed_files, " path=", app.txt(w.path)));
            }
            return 0;
        }
        if str_eq(sub, "create") {
            let name = if arg2.len > 0 { arg2[..] } else { "cli-task" };
            let id = git_create_worktree_real(app, 0, name, arg3, app.provider_cfg.active_backend, now_ms);
            out_line(str("Created worktree id=", id, " name=", name));
            return if id > 0 { 0 } else { 1 };
        }
        if str_eq(sub, "merge") && arg2.len > 0 {
            var target_id: i64 = -1;
            for w in app.worktrees {
                if str_eq(app.txt(w.branch), arg2) || str_eq(app.txt(w.name), arg2) { target_id = w.id; break; }
            }
            let mode = if str_eq(arg3, "--squash") || str_eq(arg4, "--squash") { WT_MERGE_SQUASH }
                else if str_eq(arg3, "--cherry-pick") || str_eq(arg4, "--cherry-pick") { WT_MERGE_CHERRYPICK }
                else { WT_MERGE_STANDARD };
            let cleanup = str_eq(arg3, "--cleanup") || str_eq(arg4, "--cleanup");
            var rep: u8[>..] = [];
            let ok = worktree_merge_into_primary(app, target_id, mode, cleanup, now_ms, rep);
            out_line(rep);
            return if ok { 0 } else { 1 };
        }
        out_line(str("Unknown worktree subcommand: ", sub));
        return 1;
    }

    if str_eq(cmd, "chat") {
        let sub = if arg1.len > 0 { arg1[..] } else { "list" };
        if str_eq(sub, "list") {
            for s in app.sessions {
                out_line(str("  [", s.id, "] ", app.txt(s.kar_chat_id), " turns=", s.kar_turns,
                             " tokens=", s.tokens_in + s.tokens_out, " model=", app.txt(s.model), " title=", app.txt(s.title)));
            }
            return 0;
        }
        if str_eq(sub, "search") && arg2.len > 0 {
            var hits: TranscriptHit[>..<] = [];
            let n = search_kar_transcripts(app, app.txt(app.kar_store_dir), arg2, 30, hits);
            out_line(str("Matched ", n, " Kar turn(s):"));
            for h in hits {
                out_line(str("  ", app.txt(h.chat_id), " #", h.turn, " [", app.txt(h.model), "] ", app.txt(h.snippet)));
            }
            return 0;
        }
        if str_eq(sub, "rollback") && arg2.len > 0 && arg3.len > 0 {
            let turn = kar_parse_turn(arg3);
            var sha: u8[>..] = [];
            let ok = kar_rollback_dual_track(app.txt(app.kar_store_dir), arg2, act_dir, turn, true, sha);
            if ok {
                let sha_note: u8[>..] = if sha.len > 0 { str(" (files -> ", sha[..min(7, sha.len)], ")") } else { str("") };
                out_line(str("Rolled back ", arg2, " to turn ", turn, sha_note));
            } else {
                out_line("Rollback failed");
            }
            return if ok { 0 } else { 1 };
        }
        if str_eq(sub, "fork") && arg2.len > 0 {
            let turn = if arg3.len > 0 { kar_parse_turn(arg3) } else { 0 };
            var new_cid: u8[>..] = [];
            let ok = kar_clone_chat_history(app.txt(app.kar_store_dir), arg2, turn, act_dir,
                backend_name(app.provider_cfg.active_backend), "", app.txt(app.provider_cfg.active_model), new_cid);
            if ok { out_line(str("Forked ", arg2, "@", turn, " -> ", new_cid)); }
            else { out_line("Fork failed"); }
            return if ok { 0 } else { 1 };
        }
        out_line(str("Unknown chat subcommand: ", sub));
        return 1;
    }

    if str_eq(cmd, "orch") {
        let sub = if arg1.len > 0 { arg1[..] } else { "status" };
        if str_eq(sub, "create") && arg2.len > 0 {
            let rid = orch_create_run(app, app.active_project_id, app.active_worktree_id, -1, arg2, now_ms);
            out_line(str("{\"run_id\":", rid, "}"));
            return if rid > 0 { 0 } else { 1 };
        }
        if (sub=="spawn" || sub=="parallel") && arg2.len>0 {
            return cli_orch_workers(app,kar_parse_turn(arg2),start_idx+3,sub=="parallel");
        }
        if str_eq(sub, "status") {
            let rid = if arg2.len > 0 { parse_i64_prefix(arg2) } else { -1 };
            var js: u8[>..] = [];
            orch_format_json(app, rid, js);
            write_stdout(js);
            return 0;
        }
        if str_eq(sub, "collect") && arg2.len > 0 {
            var rep: u8[>..] = [];
            orch_collect_report(app, parse_i64_prefix(arg2), rep);
            write_stdout(rep);
            return 0;
        }
        if str_eq(sub, "cancel") && arg2.len > 0 {
            let ok = orch_cancel_run(app, parse_i64_prefix(arg2), now_ms);
            out_line(if ok { "{\"ok\":true}" } else { "{\"ok\":false}" });
            return if ok { 0 } else { 1 };
        }
        out_line(str("Unknown orch subcommand: ", sub));
        return 1;
    }

    if str_eq(cmd, "github") {
        let sub = if arg1.len > 0 { arg1[..] } else { "issues" };
        var ferr: u8[>..] = [];
        if str_eq(sub, "issues") || str_eq(sub, "prs") {
            app.forge_items.clear();
            let n = forge_fetch_github(app, act_dir, str_eq(sub, "prs"), ferr);
            if n < 0 { out_line(ferr); return 1; }
            for it in app.forge_items {
                out_line(str("  ", app.txt(it.key), " [", app.txt(it.state), "] ", app.txt(it.title), " (branch=", app.txt(it.branch), ")"));
            }
            return 0;
        }
        if str_eq(sub, "pr-comments") && arg2.len > 0 {
            let n = forge_fetch_pr_comments(app, act_dir, parse_i64_prefix(arg2), ferr);
            if n < 0 { out_line(ferr); return 1; }
            out_line(str("Imported ", n, " PR review comment(s) into local review notes."));
            return 0;
        }
        if str_eq(sub, "pr-create") && arg2.len > 0 {
            var url: u8[>..] = [];
            if forge_create_pr(app, act_dir, arg2, "", arg3, url, ferr) { out_line(url); return 0; }
            out_line(ferr);
            return 1;
        }
        out_line(str("Unknown github subcommand: ", sub));
        return 1;
    }

    if str_eq(cmd, "linear") {
        var ferr: u8[>..] = [];
        app.forge_items.clear();
        let n = forge_fetch_linear(app, ferr);
        if n < 0 { out_line(ferr); return 1; }
        for it in app.forge_items {
            out_line(str("  ", app.txt(it.key), " [", app.txt(it.state), "] ", app.txt(it.title), " (branch=", app.txt(it.branch), ")"));
        }
        return 0;
    }

    if str_eq(cmd, "automation") {
        let sub = if arg1.len > 0 { arg1[..] } else { "list" };
        let _ = load_automations(app, kgame_projects_path_sibling("automations.json"));
        if str_eq(sub, "list") {
            out_line(str("Scheduled automations: ", app.flows.len, " · Event rules: ", app.event_rules.len));
            for f in app.flows {
                out_line(str("  [sched] ", app.txt(f.name), " enabled=", f.enabled, " dir=", app.txt(f.dir)));
            }
            for r in app.event_rules {
                out_line(str("  [event:", event_trigger_name(r.trigger), "] ", app.txt(r.name), " enabled=", r.enabled, " fires=", r.fire_count));
            }
            return 0;
        }
        if str_eq(sub, "tick") {
            let fired,ok=flow_cli_tick(app,time_ns()/1000000000);
            if !ok {
                out_line("Automation tick failed. Check recent runs and automation storage.");
                return 1;
            }
            out_line(str("Automation tick complete. Event rules fired: ", fired));
            return 0;
        }
        if str_eq(sub, "install-launchd") {
            let iv = if arg2.len > 0 { parse_i64_prefix(arg2) } else { 60 };
            var plist: u8[>..] = [];
            let ok = install_launchd_agent(argv[0], iv, false, plist);
            if ok { out_line(str("Installed LaunchAgent plist: ", plist)); }
            else { out_line("Failed to install LaunchAgent"); }
            return if ok { 0 } else { 1 };
        }
        if str_eq(sub, "uninstall-launchd") {
            let ok = uninstall_launchd_agent(false);
            out_line(if ok { "Removed LaunchAgent plist." } else { "Failed to remove LaunchAgent." });
            return if ok { 0 } else { 1 };
        }
        out_line(str("Unknown automation subcommand: ", sub));
        return 1;
    }

    if str_eq(cmd, "serve") {
        if arg1.len > 0 && !str_eq(arg1, "--lan") {
            let port = parse_i64_prefix(arg1);
            if port > 0 && port < 65536 { app.companion_port = port; }
        }
        if str_eq(arg1, "--lan") || str_eq(arg2, "--lan") { app.companion_lan_mode = true; }
        companion_toggle(app, now_ms);
        if !app.companion_running {
            out_line(str("Failed to start companion server on port ", app.companion_port));
            return 1;
        }
        out_line(str("kgame Mobile Companion listening: ", app.txt(app.companion_web_url)));
        out_line(str("Status endpoint: ", app.txt(app.companion_url)));
        for _ in 0..200 {
            companion_poll_once(app);
            sleep_ms(25);
        }
        companion_toggle(app, now_ms);
        return 0;
    }

    out_line(str("Unknown --cli command: ", cmd));
    1
}
