import kgpui from "../vendor/kgpui";
import ui from "../vendor/ui";
import kwrok from "..";
import os;
import std;

fn assert_true(cond: bool, msg: const u8[:]) {
    if !cond {
        kwrok::out_line(str("FAIL: ", msg));
        abort(msg);
    }
}

fn contains(hay: const u8[:], needle: const u8[:]) -> bool {
    kwrok::str_contains_ci(hay, needle)
}

fn run_git(dir: const u8[:], args: const u8[:][:]) {
    var o: u8[>..] = [];
    var e: u8[>..] = [];
    let code = kwrok::run_cmd_sync(args, dir, o, e, 10000);
    assert_true(code == 0, str("git failed: ", e));
}

fn test_governance_and_adapters(app: kwrok::AppState&, store: const u8[:], repo: const u8[:], home: const u8[:]) {
    // 1. SSE Token Usage parsing across Anthropic, OpenAI, Gemini, Ollama
    var tin: i64 = 0;
    var tout: i64 = 0;
    assert_true(kwrok::parse_sse_usage(0, "data: {\"type\":\"message_start\",\"message\":{\"usage\":{\"input_tokens\":320,\"output_tokens\":12}}}", tin, tout) && tin == 320, "Anthropic usage parse");
    tin = 0; tout = 0;
    assert_true(kwrok::parse_sse_usage(1, "data: {\"usage\":{\"prompt_tokens\":410,\"completion_tokens\":88}}", tin, tout) && tin == 410 && tout == 88, "OpenAI usage parse");
    tin = 0; tout = 0;
    assert_true(kwrok::parse_sse_usage(4, "data: {\"usageMetadata\":{\"promptTokenCount\":150,\"candidatesTokenCount\":45}}", tin, tout) && tin == 150 && tout == 45, "Gemini usage parse");
    tin = 0; tout = 0;
    assert_true(kwrok::parse_sse_usage(5, "{\"prompt_eval_count\":200,\"eval_count\":60,\"done\":true}", tin, tout) && tin == 200 && tout == 60, "Ollama usage parse");

    let cost_u = kwrok::estimate_cost_micro_usd(0, "claude-sonnet-4-5", 1000000, 1000000);
    assert_true(cost_u > 0 && contains(kwrok::format_cost_usd(cost_u), "$"), "USD cost estimation & formatting");

    // 2. Create 2 Kar chats with multiple turns for Compaction, Usage, Goal, and Cross-Project Search
    var cid1: u8[>..] = [];
    var cid2: u8[>..] = [];
    assert_true(kwrok::kar_create_chat(store, "openai", "", repo, "gpt-4o", cid1), "create chat 1");
    assert_true(kwrok::kar_create_chat(store, "anthropic", "", str(home, "/other_proj"), "claude-sonnet-4-5", cid2), "create chat 2");

    for k in 1..6 {
        let p_str = str("Prompt ", k, " about quantum compiler optimization");
        let a_str = str("Answer ", k, " describing pure K allocation strategies");
        let tn = kwrok::kar_reserve_turn(store, cid1, p_str, "openai", "", repo, "gpt-4o", "");
        assert_true(tn == k, "reserve chat1 turn");
        assert_true(kwrok::kar_complete_turn(store, cid1, tn, "openai", "", repo, "gpt-4o", "", p_str, a_str, ""), "complete chat1 turn");
    }
    let p2 = "Inspect quantum cache invalidation across projects";
    let a2 = "Fixed cross-project cache key collision";
    let tn2 = kwrok::kar_reserve_turn(store, cid2, p2, "anthropic", "", str(home, "/other_proj"), "claude-sonnet-4-5", "");
    assert_true(tn2 == 1, "reserve chat2 turn");
    assert_true(kwrok::kar_complete_turn(store, cid2, tn2, "anthropic", "", str(home, "/other_proj"), "claude-sonnet-4-5", "", p2, a2, ""), "complete chat2 turn");

    let sid = kwrok::alloc_id(app);
    app.sessions.push(kwrok::SessionInfo {
        id: sid, worktree_id: app.active_worktree_id, kar_chat_id: app.put_txt(cid1), kar_turns: 5,
        provider: kwrok::ProviderKind.OpenAI, model: app.put_txt("gpt-4o"), title: app.put_txt("Gov Chat"), ..
    });
    let sidx = app.sessions.len - 1;

    // Usage persistence roundtrip
    kwrok::record_turn_tokens(app, sidx, 1, "gpt-4o", 1200, 300);
    assert_true(app.sessions[sidx].tokens_in == 1200 && app.sessions[sidx].tokens_out == 300 && app.sessions[sidx].cost_micro_usd > 0, "tokens & cost recorded");
    app.sessions[sidx].tokens_in = 0; app.sessions[sidx].tokens_out = 0; app.sessions[sidx].cost_micro_usd = 0;
    kwrok::load_session_usage(app, sidx);
    assert_true(app.sessions[sidx].tokens_in == 1200 && app.sessions[sidx].tokens_out == 300, "usage.json persisted & reloaded");

    // /goal persistence + token budget guard!
    assert_true(kwrok::handle_goal_slash(app, sid, "set --budget 1000 Ship all 9 pure-K features", repo, 1000), "/goal set");
    assert_true(app.sessions[sidx].goal.status == kwrok::GoalStatus.Active && app.sessions[sidx].goal.token_budget == 1000, "goal state active");
    app.sessions[sidx].goal = kwrok::ChatGoal { .. };
    kwrok::load_session_goal(app, sidx);
    assert_true(app.sessions[sidx].goal.status == kwrok::GoalStatus.Active && contains(app.txt(app.sessions[sidx].goal.objective), "Ship all 9"), "goal.json persisted & reloaded");
    assert_true(!kwrok::goal_budget_exceeded(app, sid), "goal not exceeded before tokens recorded");
    kwrok::record_turn_tokens(app, sidx, 1, "gpt-4o", 700, 400);
    assert_true(kwrok::goal_budget_exceeded(app, sid), "goal token budget guard tripped at 1100 >= 1000");
    assert_true(kwrok::handle_goal_slash(app, sid, "clear", repo, 1100), "/goal clear");
    assert_true(!kwrok::goal_budget_exceeded(app, sid), "goal budget guard cleared");

    // Seed messages for turns 1..5 in app.messages so compact_session_context & build_turn_payload process them!
    for k in 1..6 {
        app.messages.push(kwrok::ChatMsg {
            id: kwrok::alloc_id(app), session_id: sid, kar_turn: k, kind: kwrok::MsgKind.UserPrompt,
            provider: kwrok::ProviderKind.OpenAI, body: app.put_txt(str("Prompt ", k, " about quantum compiler optimization")), ..
        });
        app.messages.push(kwrok::ChatMsg {
            id: kwrok::alloc_id(app), session_id: sid, kar_turn: k, kind: kwrok::MsgKind.AssistantText,
            provider: kwrok::ProviderKind.OpenAI, body: app.put_txt(str("Answer ", k, " describing pure K allocation strategies")), ..
        });
    }

    // Context Compaction (/compact) + compaction.json persistence + verifying compacted prompt payload!
    var comp_rep: u8[>..] = [];
    assert_true(kwrok::compact_session_context(app, sid, 2, comp_rep), "compact_session_context");
    assert_true(app.sessions[sidx].compacted_through_turn == 3 && app.sessions[sidx].compact_summary.len > 0, "compacted turns 1..3");
    app.sessions[sidx].compacted_through_turn = 0; app.sessions[sidx].compact_summary = kwrok::arena_empty();
    kwrok::load_session_compaction(app, sidx);
    assert_true(app.sessions[sidx].compacted_through_turn == 3 && contains(app.txt(app.sessions[sidx].compact_summary), "Prompt 1"), "compaction.json reloaded");

    var payload: u8[>..] = [];
    kwrok::build_turn_payload(app, 1, sid, "gpt-4o", repo, payload, -1, 6, [], "");
    assert_true(contains(payload, "Compacted Earlier Conversation Summary") && contains(payload, "Prompt 4") && contains(payload, "Prompt 5") &&
                !contains(payload, "{\"role\":\"user\",\"content\":\"Prompt 1"),
                str("compacted summary + recent turns 4..5 mismatch in payload: ", payload));

    // Cross-Project Full-Text Transcript Search
    var hits: kwrok::TranscriptHit[>..<] = [];
    let n_hits = kwrok::search_kar_transcripts(app, store, "quantum cache", 20, hits);
    assert_true(n_hits == 1 && kwrok::str_eq(app.txt(hits[0].chat_id), cid2), "multi-term cross-project transcript search");
    let n_all = kwrok::search_kar_transcripts(app, store, "quantum", 20, hits);
    assert_true(n_all >= 6, str("expected >= 6 cross-project hits for 'quantum', got ", n_all));

    // Bounded summaries must not skip unseen turns or split Chinese text.
    var long_text: u8[>..] = [];
    for _ in 0..100 { long_text.append("测试"); }
    for k in 6..31 {
        let question = str("question-", k, " ", long_text);
        let response = str("response-", k, " ", long_text);
        let n = kwrok::kar_reserve_turn(store, cid1, question, "openai", "", repo, "gpt-4o", "");
        assert_true(n == k && kwrok::kar_complete_turn(store, cid1, n, "openai", "", repo, "gpt-4o", "", question, response, ""), "long history");
        app.messages.push(kwrok::ChatMsg { id: kwrok::alloc_id(app), session_id: sid, kar_turn: k,
            kind: kwrok::MsgKind.UserPrompt, body: app.put_txt(question), .. });
        app.messages.push(kwrok::ChatMsg { id: kwrok::alloc_id(app), session_id: sid, kar_turn: k,
            kind: kwrok::MsgKind.AssistantText, body: app.put_txt(response), .. });
    }
    app.sessions[sidx].kar_turns = 30;
    assert_true(kwrok::compact_session_context(app, sid, 2, comp_rep), "compact long multilingual conversation");
    let through = app.sessions[sidx].compacted_through_turn;
    assert_true(through > 3 && through < 28 && kgpui::valid_utf8(app.txt(app.sessions[sidx].compact_summary)), "valid summary with actual cutoff");
    kwrok::build_chat_payload(app, 1, sid, "gpt-4o", repo, payload);
    assert_true(contains(payload, str("question-", through + 1, " ")) && contains(payload, "response-28 ") &&
        kgpui::valid_utf8(payload), "context after summary limit retained");
    assert_true(kwrok::rollback_session_to_turn(app, sid, 2, 1101), "truncate compacted history");
    kwrok::load_session_compaction(app, sidx);
    assert_true(app.sessions[sidx].compacted_through_turn == 0 && app.sessions[sidx].compact_summary.len == 0,
        "rollback cannot revive a summary of removed turns");

    test_cli_adapters(repo,home);
    kwrok::out_line("PASS Capability 8: Usage/Cost, /goal budget guard, /compact, cross-project transcript search & CLI/ACP adapters");
}

fn fixture_adapter(app:kwrok::AppState&,id:const u8[:],path:const u8[:]) -> bool {
    for ad in app.cli_adapters {
        if app.txt(ad.id)==id { return ad.available && app.txt(ad.resolved_path)==path; }
    }
    false
}

fn test_cli_adapters(repo:const u8[:],prior_home:const u8[:]) {
    var app=kwrok::AppState {..};
    let home=str(repo,"/adapter-fixture");
    let local=str(home,"/.local");
    let bin=str(local,"/bin");
    let config=str(home,"/.kwrok");
    let managed=str(config,"/bin");
    let claude=str(bin,"/claude");
    let codex=str(bin,"/codex");
    let grok=str(bin,"/grok");
    let replacement=str(managed,"/grok");
    let used=str(home,"/used");
    let generic=str(home,"/generic");
    let acp_sh=str(home,"/mock_acp_cli.sh");
    let registry=str(config,"/cli_adapters.json");
    assert_true(make_dir(home) && make_dir(local) && make_dir(bin) && make_dir(config) && make_dir(managed) &&
        setenv("HOME",home),"isolated adapter HOME");
    defer {
        let _=setenv("HOME",prior_home);
        for path in [acp_sh[..],generic[..],used[..],claude[..],codex[..],grok[..],replacement[..],registry[..]] { let _=delete_file(path); }
        for path in [bin[..],local[..],managed[..],config[..],home[..]] { let _=delete_dir(path); }
    }
    // Detection must be local. Only the selected tool is present, and its
    // launcher must win over any system command of the same name.
    let cli_root=str(config,"/cli");
    let qwen_dir=str(cli_root,"/qwen");
    let qwen_bin=str(qwen_dir,"/bin");
    let qwen=str(qwen_bin,"/qwen");
    assert_true(make_dir(cli_root) && make_dir(qwen_dir) && make_dir(qwen_bin) &&
        write_file(qwen,"#!/bin/sh\n[ \"$#\" = 2 ] && [ \"$1\" = -p ] && [ \"$2\" = 'hello world' ] || exit 7\necho QWEN_OK\n") && chmod(qwen,448),"managed terminal fixture");
    defer {
        let _=delete_file(qwen);
        let _=delete_dir(qwen_bin);
        let _=delete_dir(qwen_dir);
        let _=delete_dir(cli_root);
    }
    let native=str("#!/bin/sh\nset -eu\n",
        "case \"$0\" in\n",
        "*/codex)\n",
        "  [ \"$1\" = exec ] || exit 10\n",
        "  if [ \"$2\" = resume ]; then\n",
        "    [ \"$#\" = 8 ] && [ \"$3\" = --model ] && [ \"$4\" = picked ] && [ \"$5\" = --json ] && [ \"$6\" = old ] && [ \"$7\" = -- ] && [ \"$8\" = 'hello world' ] || exit 11\n",
        "  else [ \"$#\" = 4 ] && [ \"$2\" = --json ] && [ \"$3\" = -- ] && [ \"$4\" = 'hello world' ] || exit 12; fi\n",
        "  echo '{\"type\":\"thread.started\",\"thread_id\":\"fixture\"}'\n",
        "  echo '{\"type\":\"item.completed\",\"item\":{\"type\":\"agent_message\",\"text\":\"hello\"}}'\n  exit 0;;\n",
        "*/claude)\n",
        "  [ \"$1\" = -p ] && [ \"$2\" = 'hello world' ] && [ \"$3\" = --output-format ] && [ \"$4\" = stream-json ] || exit 13;;\n",
        "*/grok)\n",
        "  [ \"$1\" = --output-format ] && [ \"$2\" = streaming-messages-json ] || exit 14\n",
        "  while [ \"$1\" != --prompt-file ]; do [ \"$1\" != --model ] && [ \"$1\" != 'hello world' ] || exit 15; shift; done\n",
        "  [ \"$#\" = 2 ] && [ \"$(cat \"$2\")\" = 'hello world' ] || exit 16\n",
        "  printf '%s' \"$2\" > \"$HOME/used\"\n",
        "  echo '{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_delta\",\"delta\":{\"type\":\"text_delta\",\"text\":\"hel\"}}}'\n  ;;\n",
        "*) exit 17;;\nesac\n",
        "echo '{\"type\":\"assistant\",\"session_id\":\"fixture\",\"message\":{\"content\":[{\"type\":\"text\",\"text\":\"hello\"}]}}'\n",
        "printf '%s' '{\"type\":\"result\",\"result\":\"hello\",\"is_error\":false}'\n");
    for path in [claude[..],codex[..],grok[..]] {
        assert_true(write_file(path,native) && chmod(path,448),"offline CLI executable");
    }
    let custom=str("#!/bin/sh\ncase \"$1\" in\n",
        "fail) echo partial; exit 7;;\n",
        "hang) exec /bin/sleep 5 >/dev/null 2>&1;;\n",
        "empty) exit 0;;\n",
        "*) printf '%s\\n' \"$@\";;\nesac\n");
    assert_true(write_file(generic,custom) && chmod(generic,448),"custom adapter");
    assert_true(write_file_atomic(acp_sh, "#!/bin/sh\necho '{\"jsonrpc\":\"2.0\",\"method\":\"session/update\",\"params\":{\"sessionId\":\"acp-9\",\"update\":{\"sessionUpdate\":\"agent_message_chunk\",\"content\":{\"text\":\"ACP_OK_RESPONSE\"}}}}'\n"), "write mock acp adapter");
    let _ = chmod(acp_sh, 493);
    let ad_json=str("{\"adapters\":[{\"id\":\"mock-acp\",\"binary\":",kwrok::kar_json_quote(acp_sh),
        ",\"protocol\":\"acp-jsonrpc\",\"args_template\":\"{prompt}\"},{\"id\":\"generic\",\"binary\":",
        kwrok::kar_json_quote(generic),",\"args_template\":\"--model {model} -m {model} {prompt}\"}]}");
    assert_true(write_file_atomic(registry,ad_json),"write fixture registry");

    kwrok::load_cli_adapters(app);
    assert_true(fixture_adapter(app,"claude",claude) && fixture_adapter(app,"codex",codex) &&
        fixture_adapter(app,"grok",grok) && fixture_adapter(app,"mock-acp",acp_sh) &&
        fixture_adapter(app,"generic",generic),"refuse to invoke any non-fixture adapter");

    var p_ans: u8[>..] = []; var p_th: u8[>..] = []; var p_tid: u8[>..] = [];
    assert_true(kwrok::parse_cli_adapter_line(kwrok::CliProtocol.ClaudeStreamJson, "{\"type\":\"assistant\",\"session_id\":\"cl-1\",\"message\":{\"content\":[{\"type\":\"text\",\"text\":\"hi claude\"}]}}", p_ans, p_th, p_tid) && contains(p_ans, "hi claude"), "parse Claude adapter line");
    p_ans.clear();
    assert_true(kwrok::parse_cli_adapter_line(kwrok::CliProtocol.CodexJsonl, "{\"type\":\"item.completed\",\"item\":{\"type\":\"agent_message\",\"text\":\"hi codex\"}}", p_ans, p_th, p_tid) && contains(p_ans, "hi codex"), "parse Codex adapter line");
    p_ans.clear();
    assert_true(kwrok::parse_cli_adapter_line(kwrok::CliProtocol.GeminiJson, "{\"type\":\"message\",\"content\":\"hi gemini\"}", p_ans, p_th, p_tid) && contains(p_ans, "hi gemini"), "parse Gemini adapter line");
    p_ans.clear();
    assert_true(kwrok::parse_cli_adapter_line(kwrok::CliProtocol.OpenCodeJson, "{\"type\":\"text\",\"part\":{\"text\":\"hi opencode\"}}", p_ans, p_th, p_tid) && contains(p_ans, "hi opencode"), "parse OpenCode adapter line");
    p_ans.clear();

    var exec_ans: u8[>..] = []; var exec_th: u8[>..] = []; var exec_err: u8[>..] = [];
    for id in kwrok::adapter_ids {
        assert_true(kwrok::adapter_index(app,id)>=0,"missing terminal CLI");
        assert_true(kwrok::adapter_managed(id)==(id!="aider" && id!="cursor"),"install choice");
    }
    assert_true(!kwrok::adapter_managed("../qwen") && !kwrok::adapter_managed("generic") &&
        !kwrok::adapter_action(app,kwrok::ADAPTER_INSTALL,100),"untrusted install target");
    assert_true(fixture_adapter(app,"qwen",qwen) && stat_kind(str(cli_root,"/gemini"),false)==0 &&
        kwrok::run_cli_adapter_once(app,"qwen",repo,"","hello world","",exec_ans,exec_th,exec_err) &&
        contains(exec_ans,"QWEN_OK"),"selected terminal tool dispatch");
    assert_true(kwrok::run_cli_adapter_once(app, "mock-acp", repo, "", "ping", "", exec_ans, exec_th, exec_err), str("run custom ACP adapter failed: ", exec_err));
    assert_true(contains(exec_ans, "ACP_OK_RESPONSE"), str("unexpected ACP output: ", exec_ans));

    for test_id in 0..3 {
        let name=if test_id==0 { "claude" } else if test_id==1 { "codex" } else { "grok" };
        assert_true(kwrok::run_cli_adapter_once(app,name,repo,"","hello world","",exec_ans,exec_th,exec_err) &&
            exec_ans=="hello" && exec_th=="fixture" && exec_err.len==0,str("default model or stream replay: ",name," ",exec_err));
    }
    var private_file:u8[>..]=[];
    assert_true(read_file(used,private_file) && private_file.len>0 && stat_kind(private_file,false)==0,
        "Grok prompt file not cleaned up");
    assert_true(kwrok::run_cli_adapter_once(app,"codex",repo,"picked","hello world","old",exec_ans,exec_th,exec_err) &&
        exec_ans=="hello","explicit model and resume ordering");
    var normal:u8[>..]=[];
    assert_true(!kwrok::turn_cli_argv(normal,"",7,codex,"","","question",[],"",kwrok::TurnPolicy {..}),
        "empty model accepted on normal turn");
    assert_true(kwrok::run_cli_adapter_once(app,"generic",repo,"","hello world","",exec_ans,exec_th,exec_err) &&
        exec_ans=="hello world","dangling custom model flags");
    assert_true(kwrok::run_cli_adapter_once(app,"generic",repo,"picked","hello world","",exec_ans,exec_th,exec_err) &&
        exec_ans=="--model\npicked\n-m\npicked\nhello world","explicit template arguments");
    for test_id in 0..2 {
        let prompt=if test_id==0 { "fail" } else { "empty" };
        assert_true(!kwrok::run_cli_adapter_once(app,"generic",repo,"",prompt,"",exec_ans,exec_th,exec_err) &&
            exec_ans.len==0 && exec_th.len==0 && exec_err.len>0,"failed command accepted as a reply");
    }
    let start=clock_ns();
    assert_true(!kwrok::run_cli_adapter_once(app,"generic",repo,"","hang","",exec_ans,exec_th,exec_err,150) &&
        contains(exec_err,"timed out") && clock_ns()-start<3000000000,"unbounded wait after early EOF");
    // Use a local, absent Ollama fixture when exercising the same Rescan action as Settings.
    app.provider_cfg.ollama_url=app.put_txt(str("file://",home));
    assert_true(write_file(replacement,native) && chmod(replacement,448) && delete_file(grok) &&
        kwrok::handle_action(app,kwrok::ACT_REFRESH_PROVIDERS,1102) &&
        fixture_adapter(app,"grok",replacement),"rescan retained a stale adapter path");
    kwrok::out_line("PASS isolated adapter defaults, explicit models, stream replay, failures, timeout and rescan");
}

fn test_event_automations_and_launchd(app: kwrok::AppState&, repo: const u8[:]) {
    // Seed a watched file + add FileChange and GitCommit event rules
    let watch_f = str(repo, "/watched.txt");
    assert_true(write_file_atomic(watch_f, "initial-state\n"), "write watched.txt");
    run_git(repo, ["/usr/bin/git", "add", "watched.txt"]);
    run_git(repo, ["/usr/bin/git", "commit", "-m", "add watched"]);

    app.event_rules.clear();
    app.event_rules.push(kwrok::EventRule {
        id: 1, name: app.put_txt("Watch file edit"), dir: app.put_txt(repo), trigger: kwrok::EVENT_FILE_CHANGE,
        target_path: app.put_txt("watched.txt"), prompt: app.put_txt("/diff"), enabled: true, ..
    });
    app.event_rules.push(kwrok::EventRule {
        id: 2, name: app.put_txt("On git commit"), dir: app.put_txt(repo), trigger: kwrok::EVENT_GIT_COMMIT,
        target_path: kwrok::arena_empty(), prompt: app.put_txt("/diff"), enabled: true, ..
    });
    assert_true(kwrok::save_event_rules(app), "save_event_rules");
    app.event_rules.clear();
    kwrok::load_event_rules(app);
    assert_true(app.event_rules.len == 2, "event_rules persisted & reloaded");

    // Poll 1: baseline capture ONLY (must NOT spuriously fire!)
    assert_true(kwrok::poll_event_rules(app, 10000) == 0, "baseline poll must fire 0 rules");
    assert_true(app.event_rules[0].last_marker.len > 0 && app.event_rules[1].last_marker.len > 0, "baseline markers saved");

    // Mutate watched file + commit -> BOTH rules must fire!
    assert_true(write_file_atomic(watch_f, "changed-content-longer-bytes\n"), "modify watched.txt");
    run_git(repo, ["/usr/bin/git", "add", "watched.txt"]);
    run_git(repo, ["/usr/bin/git", "commit", "-m", "trigger commit event"]);
    let fired = kwrok::poll_event_rules(app, 20000);
    assert_true(fired == 2 && app.event_rules[0].fire_count == 1 && app.event_rules[1].fire_count == 1,
                str("expected 2 event rules fired, got ", fired));

    // macOS launchd plist generation + install/uninstall in isolated test HOME (load_now=false!)
    let xml = kwrok::build_launchd_plist_xml("/usr/local/bin/kwrok", 120);
    assert_true(contains(xml, "ai.kense.kwork.automations") && contains(xml, "<integer>120</integer>") && contains(xml, "--cli"), "launchd plist XML valid");
    var plist_path: u8[>..] = [];
    assert_true(kwrok::install_launchd_agent("/usr/local/bin/kwrok", 120, false, plist_path), "install_launchd_agent");
    assert_true(stat_kind(plist_path, false) == 1, "plist file written in isolated HOME");
    assert_true(kwrok::uninstall_launchd_agent(false), "uninstall_launchd_agent");
    assert_true(stat_kind(plist_path, false) == 0, "plist removed cleanly");

    kwrok::out_line("PASS Capability 9A: Event-Driven Automations (FileChange/GitCommit) & macOS launchd plist lifecycle");
}

fn test_vt100_scrollback_and_pty_daemon(self_bin: const u8[:], repo: const u8[:]) {
    // 1. Enhanced VT100/xterm 2D alternate screen buffer, SGR 256/truecolor, OSC 0/7, scrollback restore
    var pty = kwrok::LivePty { key: 99, worktree_id: 1, rows: 6, cols: 40, .. };
    defer kwrok::pty_release(pty);
    kwrok::pty_feed_bytes(pty, "MAIN_LINE_1\r\nMAIN_LINE_2\r\n");
    assert_true(!pty.alt_screen && pty.count >= 2, "main screen scrollback recorded");

    // Enter alt screen (?1049h), position cursor (CUP), truecolor SGR, OSC 0 title + OSC 7 cwd
    kwrok::pty_feed_bytes(pty, "\x1b[?1049h\x1b[2;5H\x1b[38;2;255;40;40mALT_ROW_2\x1b[0m\x1b[1;1HTOP_BAR\x1b]0;VimDemo\x07\x1b]7;file://localhost/tmp/kwork_osc\x07");
    assert_true(pty.alt_screen, "alt_screen entered via ?1049h");
    assert_true(kwrok::str_eq(pty.title_bytes, "VimDemo"), str("OSC 0 title wrong: ", pty.title_bytes));
    assert_true(kwrok::str_eq(pty.cwd_bytes, "/tmp/kwork_osc"), str("OSC 7 cwd wrong: ", pty.cwd_bytes));
    assert_true(pty.count == 5, "alt screen allocates rows-1 history rows + cur_line");
    let row0 = pty.history[(pty.first + 0) % pty.history.len].text;
    let row1 = pty.history[(pty.first + 1) % pty.history.len].text;
    assert_true(contains(row0, "TOP_BAR"), str("alt screen row 0 wrong: ", row0));
    assert_true(contains(row1, "    ALT_ROW_2"), str("alt screen row 1 CUP col 5 wrong: ", row1));

    // Scroll up 1 line inside alt screen (CSI S) -> TOP_BAR scrolls out, ALT_ROW_2 moves to row 0!
    kwrok::pty_feed_bytes(pty, "\x1b[1S");
    let scrolled_row0 = pty.history[(pty.first + 0) % pty.history.len].text;
    assert_true(contains(scrolled_row0, "ALT_ROW_2"), str("CSI S scroll up failed: ", scrolled_row0));

    // Leave alt screen (?1049l) -> original main scrollback restored intact!
    kwrok::pty_feed_bytes(pty, "\x1b[?1049l");
    assert_true(!pty.alt_screen && pty.count >= 2, "alt_screen exited");
    let restored_m0 = pty.history[(pty.first + 0) % pty.history.len].text;
    assert_true(contains(restored_m0, "MAIN_LINE_1"), str("main scrollback not restored: ", restored_m0));

    // 2. Scrollback snapshot save/restore roundtrip
    assert_true(kwrok::pty_save_scrollback(pty, "test-term-snap"), "pty_save_scrollback");
    var pty2 = kwrok::LivePty { key: 100, worktree_id: 1, rows: 6, cols: 40, .. };
    defer kwrok::pty_release(pty2);
    assert_true(kwrok::pty_restore_scrollback(pty2, "test-term-snap"), "pty_restore_scrollback");
    assert_true(pty2.count >= 2 && contains(pty2.history[pty2.first % pty2.history.len].text, "MAIN_LINE_1"), "scrollback restored in fresh PTY");

    // 3. Live Detachable Background PTY Host Daemon!
    var argv_d: u8[>..] = [];
    kwrok::argv_push(argv_d, self_bin);
    kwrok::argv_push(argv_d, "--pty-daemon");
    kwrok::argv_push(argv_d, "bg-demo-1");
    kwrok::argv_push(argv_d, repo);
    kwrok::argv_finish(argv_d);
    let d_pid = proc_spawn_ex(argv_d, repo, "", true, "", false, false);
    assert_true(d_pid > 0, "spawn background PTY daemon");

    // Wait for daemon metadata socket file to appear
    var listed: u8[>..] = [];
    var ready = false;
    for _ in 0..80 {
        listed.clear();
        if kwrok::pty_daemon_list(listed) > 0 && contains(listed, "bg-demo-1") { ready = true; break; }
        sleep_ms(30);
    }
    assert_true(ready, "pty_daemon_list discovered live background PTY daemon");

    var resp: u8[>..] = [];
    assert_true(kwrok::pty_daemon_request("bg-demo-1", "send", "echo PURE_K_PTY_DAEMON_99\n", resp), "send command to PTY daemon");
    var got_out = false;
    for _ in 0..60 {
        resp.clear();
        if kwrok::pty_daemon_request("bg-demo-1", "attach", "", resp) && contains(resp, "PURE_K_PTY_DAEMON_99") {
            got_out = true;
            break;
        }
        sleep_ms(40);
    }
    assert_true(got_out, str("PTY daemon attach did not return command output: ", resp));

    assert_true(kwrok::pty_daemon_request("bg-demo-1", "kill", "", resp), "kill PTY daemon cleanly");
    let _ = proc_kill(d_pid, 15);
    let _ = proc_wait(d_pid);
    proc_close(d_pid);

    kwrok::out_line("PASS Capability 9B: VT100/xterm 2D alt-screen + OSC 0/7 + scrollback persistence + live PTY Host Daemon");
}

fn main() {
    let argv = args();
    if argv.len >= 4 && kwrok::str_eq(argv[1], "--pty-daemon") {
        let _ = kwrok::pty_daemon_serve(argv[2], argv[3], 12000);
        return;
    }

    var home: u8[>..] = [];
    assert_true(env("HOME", home) && home.len > 0, "HOME set");
    let root_raw = str(home, "/gov_pty_repo_", clock_ns() % 100000);
    let _ = make_dir(root_raw);
    var root: u8[>..] = [];
    if !realpath(root_raw, root) { root.append(root_raw); }

    run_git(root, ["/usr/bin/git", "init", "-b", "main"]);
    run_git(root, ["/usr/bin/git", "config", "user.email", "test@kwork.local"]);
    run_git(root, ["/usr/bin/git", "config", "user.name", "Kwork Test"]);
    assert_true(write_file_atomic(str(root, "/README.md"), "# Gov PTY\n"), "seed README");
    run_git(root, ["/usr/bin/git", "add", "."]);
    run_git(root, ["/usr/bin/git", "commit", "-m", "init"]);

    var self_abs: u8[>..] = [];
    if !realpath(argv[0], self_abs) { self_abs.append(argv[0]); }

    var app = kwrok::AppState { .. };
    kwrok::init_editors();
    let store = str(root, "/.kar-store");
    kwrok::agent_ensure_dir_tree(store);
    app.kar_store_dir = app.put_txt(store);
    let pid = kwrok::alloc_id(app);
    let wid = kwrok::alloc_id(app);
    app.projects.push(kwrok::ProjectInfo { id: pid, name: app.put_txt("gov_repo"), path: app.put_txt(root), is_git: true, collapsed: false });
    app.worktrees.push(kwrok::WorktreeInfo { id: wid, project_id: pid, name: app.put_txt("main"), branch: app.put_txt("main"), path: app.put_txt(root), is_primary: true, .. });
    app.active_project_id = pid;
    app.active_worktree_id = wid;

    test_governance_and_adapters(app, store, root, home);
    test_event_automations_and_launchd(app, root);
    test_vt100_scrollback_and_pty_daemon(self_abs, root);
    kwrok::out_line("PASS kar_governance_daemon_pty_test: ALL Capability 8 & 9 checks passed!");
}
