import kgpui from "../vendor/kgpui";
import ui from "../vendor/ui";
import kwrok from "..";
import net;
import os;
import std;
import json;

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

// Single-threaded synchronous HTTP roundtrip against live loopback companion listener!
fn companion_roundtrip(app: kwrok::AppState&, port: i64, req: const u8[:], out: u8[>..]&) {
    out.clear();
    let cli = net::connect_tcp("127.0.0.1", port as i32, 2000);
    assert_true(cli > 0, "connect_tcp to companion");
    defer net::close(cli);
    assert_true(net::write_all(cli, req), "write companion request");
    for _ in 0..8 {
        kwrok::companion_poll_once(app);
        if net::poll_read(cli, 30) > 0 { break; }
    }
    var buf: u8[>..] = [];
    for _ in 0..16 {
        buf.clear();
        let n = net::read_some(cli, buf, 16384);
        if n <= 0 { break; }
        out.append(buf);
        if net::poll_read(cli, 10) <= 0 { break; }
    }
}

fn test_browser_probe(app: kwrok::AppState&, repo: const u8[:]) {
    // Prepare browser tab + chat session in the active worktree
    let sid = app.sessions[0].id;
    app.composer_session = sid;
    let tid = kwrok::ensure_pane_tab(app, 0, kwrok::PaneKind.Browser, "Preview", kwrok::ProviderKind.Shell, sid, -1, true);
    app.web_tabs.push(kwrok::WebTab { tab: tid, owner: app.active_worktree_id, url: app.put_txt("http://127.0.0.1:5173/dashboard"), .. });
    let wti = app.web_tabs.len - 1;

    // Verify JS bootstrap & inspection scripts contain expected hooks
    assert_true(contains(kwrok::web_probe_bootstrap_js(), "__kworkCollectDiagnostics"), "bootstrap JS has diagnostics");
    assert_true(contains(kwrok::web_probe_inspect_point_js(0.4, 0.6), "__kworkInspectAt"), "point probe JS");
    assert_true(contains(kwrok::web_probe_inspect_selector_js("#checkout-btn"), "__kworkInspectSelector"), "selector probe JS");

    // Feed real DOM + Computed CSS + Console + Failed Network JSON payload
    let probe_json = "{\"url\":\"http://127.0.0.1:5173/dashboard\",\"title\":\"Dashboard\",\"element\":{\"selector\":\"button#checkout-btn\",\"tag\":\"button\",\"html\":\"<button id=\\\"checkout-btn\\\" class=\\\"cta\\\">Pay</button>\",\"styles\":{\"display\":\"flex\",\"color\":\"rgb(255, 255, 255)\",\"backgroundColor\":\"rgb(220, 38, 38)\"}},\"console\":[{\"level\":\"error\",\"msg\":\"TypeError: Cannot read properties of undefined (reading total)\",\"ts\":1001},{\"level\":\"warn\",\"msg\":\"Deprecated prop iconSize\",\"ts\":1002},{\"level\":\"error\",\"msg\":\"UnhandledRejection: API 500\",\"ts\":1003}],\"network\":[{\"kind\":\"fetch\",\"method\":\"POST\",\"url\":\"/api/checkout\",\"status\":500,\"ts\":1004},{\"kind\":\"xhr\",\"method\":\"GET\",\"url\":\"/api/cart\",\"status\":404,\"error\":\"Not Found\",\"ts\":1005}]}";
    assert_true(kwrok::web_probe_apply_json(app, wti, probe_json, 2000), "web_probe_apply_json");
    assert_true(app.web_tabs[wti].probe.error_count == 2, "probe counted 2 console errors");
    assert_true(app.web_tabs[wti].probe.warn_count == 1, "probe counted 1 console warning");
    assert_true(app.web_tabs[wti].probe.net_fail_count == 2, "probe counted 2 failed network requests");
    assert_true(kwrok::str_eq(app.txt(app.web_tabs[wti].probe.selector), "button#checkout-btn"), "probe parsed CSS selector");

    var ctx: u8[>..] = [];
    kwrok::web_probe_format_context(app, wti, true, true, ctx);
    assert_true(contains(ctx, "button#checkout-btn") && contains(ctx, "rgb(220, 38, 38)") &&
                contains(ctx, "TypeError: Cannot read properties") && contains(ctx, "POST /api/checkout -> HTTP 500"),
                str("probe formatted context incomplete: ", ctx));

    kwrok::editor_set(kwrok::ED_COMPOSER, "Fix this button:");
    assert_true(kwrok::web_probe_send_to_draft(app, wti, true, true, 2100), "web_probe_send_to_draft");
    assert_true(contains(kwrok::ed_composer.text, "button#checkout-btn") && contains(kwrok::ed_composer.text, "HTTP 500"),
                "probe diagnostics appended to chat draft");

    var agent_rep: u8[>..] = [];
    assert_true(kwrok::browser_probe_summary_for_agent(app, repo, "", agent_rep), "browser_probe_summary_for_agent");
    assert_true(contains(agent_rep, "POST /api/checkout"), "agent browser_inspect summary has failed fetch");

    var nav_rep: u8[>..] = [];
    assert_true(kwrok::browser_agent_navigate(app, "http://127.0.0.1:5173/settings", 2200, nav_rep), "browser_agent_navigate");
    assert_true(contains(nav_rep, "http://127.0.0.1:5173/settings"), "browser_agent_navigate confirmed URL");

    kwrok::out_line("PASS Capability 4: WKWebView JS probe (DOM/CSS/Console/Network), draft attach & agent browser tools");
}

// Stop a worker from its own chat. The test uses a real Kar reservation
// and an in-memory partial response, without starting a provider process.
fn test_orch_child_stop(app: kwrok::AppState&, index: i64) {
    let worker = app.orch_workers[index];
    let sid = worker.session_id;
    let si = kwrok::find_session_idx(app, sid);
    assert_true(si >= 0 && worker.phase == kwrok::OrchPhase.Queued, "expected an offline worker");
    let runtime = kwrok::backend_name(worker.backend);
    let turn = kwrok::kar_reserve_turn(app.txt(app.kar_store_dir), app.txt(worker.kar_chat_id),
        app.txt(worker.prompt), runtime, "", app.txt(worker.worktree_path), app.txt(worker.model), "");
    assert_true(turn == 1, "reserve delegated turn");
    let mid = kwrok::alloc_id(app);
    app.messages.push(kwrok::ChatMsg { id: mid, session_id: sid, kar_turn: turn,
        kind: kwrok::MsgKind.AssistantText, timestamp: app.put_txt("streaming"), .. });
    var job = kwrok::LiveAiStream { backend: worker.backend, session_id: sid, msg_id: mid, kar_turn: turn,
        chat_id: worker.kar_chat_id, runtime_name: app.put_txt(runtime), cwd_path: worker.worktree_path,
        model_name: worker.model, prompt_text: worker.prompt, .. };
    var partial: u8[>..] = [];
    for _ in 0..534 { partial.append("测"); }
    kwrok::stream_append(job.answer, partial);
    app.streams.push(job);
    app.sessions[si].status = kwrok::AgentStatus.Working;
    app.orch_workers[index].phase = kwrok::OrchPhase.Running;
    assert_true(!kwrok::orch_sync_workers(app, 3322), "active worker settled prematurely");
    kwrok::stop_live_ai_stream(app, sid, 3323);
    assert_true(app.sessions[si].task_finished && app.sessions[si].task_status == kwrok::AgentStatus.Idle,
        "individual stop did not end the delegated turn");
    let before = app.messages.len;
    assert_true(kwrok::orch_sync_workers(app, 3324) &&
        app.orch_workers[index].phase == kwrok::OrchPhase.Cancelled && app.messages.len == before + 1,
        "individually stopped worker reported as completed");
    let note = app.messages[before];
    assert_true(note.session_id == worker.parent_sid && contains(app.txt(note.body), "(cancelled)") &&
        kgpui::valid_utf8(app.txt(note.body)) && contains(app.txt(note.body), partial[..318]),
        "parent report lost the cancellation or split a character at 320 bytes");
    app.orch_runs.clear();
    app.orch_workers.clear();
    kwrok::load_orchestrations(app);
    assert_true(app.orch_workers.len > index && app.orch_workers[index].phase == kwrok::OrchPhase.Cancelled &&
        app.txt(app.orch_workers[index].summary) == partial[..1599],
        "cancelled worker and UTF-8 summary did not survive reload");
}

fn test_orchestrator(app: kwrok::AppState&, repo: const u8[:]) {
    let pid = app.active_project_id;
    let pwt = app.active_worktree_id;
    let psid = app.sessions[0].id;

    let rid = kwrok::orch_create_run(app, pid, pwt, psid, "Parallel auth & docs sweep", 3000);
    assert_true(rid > 0 && app.orch_runs.len >= 1, "orch_create_run");

    var w1: i64 = -1;
    var w2: i64 = -1;
    let before=app.sessions.len;
    let worktrees=app.worktrees.len;
    app.sessions[0].draft_mode=kwrok::DraftMode.Ask;
    assert_true(!kwrok::orch_spawn_worker(app,rid,"blocked","read-only task",1,"gpt-4o",3050,w1) &&
        app.sessions.len==before && app.worktrees.len==worktrees,"read-only parent cannot create a worktree");
    app.sessions[0].draft_mode=kwrok::DraftMode.Normal;
    assert_true(kwrok::orch_spawn_worker(app, rid, "backend", "Implement token rotation", 1, "gpt-4o", 3100, w1), "spawn worker 1");
    app.sessions[0].permission=kwrok::PermissionMode.AskBeforeEdits;
    app.sessions[0].draft_mode=kwrok::DraftMode.Debug;
    assert_true(kwrok::orch_spawn_worker(app, rid, "docs", "Document CLI endpoints", 1, "gpt-4o", 3200, w2), "spawn worker 2");
    assert_true(w1 > 0 && w2 > 0 && w1 != w2, "distinct worker IDs");
    assert_true(app.orch_workers.len >= 2, "workers tracked in AppState");
    assert_true(app.orch_workers[0].worktree_id != pwt && app.orch_workers[1].worktree_id != pwt, "workers isolated in own worktrees");
    let worker=kwrok::find_session_idx(app,app.orch_workers[1].session_id);
    assert_true(worker>=0 && app.sessions.len==before+2 && app.active_worktree_id==pwt &&
        app.sessions[worker].permission==kwrok::PermissionMode.AskBeforeEdits &&
        app.sessions[worker].draft_mode==kwrok::DraftMode.Debug,"worker did not inherit the policy or added an empty chat");
    var prefs:u8[>..]=[];
    assert_true(read_file(str(app.txt(app.kar_store_dir),"/",app.txt(app.sessions[worker].kar_chat_id),"/preferences.json"),prefs) &&
        contains(prefs,"\"permission\":\"ask\""),"worker permission was not preserved on disk");
    app.sessions[worker].draft_mode=kwrok::DraftMode.Normal;
    for backend in [6,7] {
        var argv:u8[>..]=[];
        assert_true(kwrok::turn_cli_argv(argv,repo,backend,"fixture","model","","task",[],"",
            kwrok::turn_policy(app.sessions[worker])) && contains(argv,if backend==6 { "--permission-mode" } else { "--sandbox" }),
            "noninteractive background CLI must not silently skip approvals");
    }

    // Persistence roundtrip through ~/.kwrok/orchestrations.json!
    assert_true(kwrok::save_orchestrations(app), "save_orchestrations");
    app.orch_runs.clear();
    app.orch_workers.clear();
    kwrok::load_orchestrations(app);
    assert_true(app.orch_runs.len == 1 && app.orch_workers.len == 2, "orchestrations persisted & reloaded cleanly");

    // Verify JSON control plane & markdown report collection
    var js: u8[>..] = [];
    kwrok::orch_format_json(app, rid, js);
    assert_true(contains(js, "\"backend\"") && contains(js, "\"docs\"") && contains(js, "Parallel auth"), str("orch JSON malformed: ", js));
    var rep: u8[>..] = [];
    kwrok::orch_collect_report(app, rid, rep);
    assert_true(contains(rep, "backend") && contains(rep, "docs"), str("orch report incomplete: ", rep));

    // Cancel run cleanly
    assert_true(kwrok::orch_cancel_run(app, rid, 3300), "orch_cancel_run");
    assert_true(app.orch_runs[0].completed && app.orch_workers[0].phase == kwrok::OrchPhase.Cancelled, "run marked Cancelled");
    let i=app.messages.len;
    // One ASCII byte shifts the 42- and 120-byte boundaries into a CJK character.
    var prompt = str("x");
    for _ in 0..40 { prompt.append("审"); }
    assert_true(kwrok::run_turn_impl(app,psid,str("/orch ",prompt),repo,3310,0,[],"") &&
        app.messages[i].kind==kwrok::MsgKind.ToolApproval && app.worktrees.len==worktrees+2 && app.orch_runs.len==1,
        "slash delegation must pause before worktree creation");
    let approval=app.messages[i].id;
    assert_true(kwrok::ui_action(app,kwrok::ACT_APPROVE_MSG_BASE+approval,3320) && app.messages[i].approval_state==1 &&
        app.orch_workers.len==3 && app.worktrees.len==worktrees+3 && app.sessions.len==before+3 &&
        app.sessions[before+2].permission==kwrok::PermissionMode.AskBeforeEdits &&
        app.sessions[0].permission==kwrok::PermissionMode.AskBeforeEdits &&
        !kwrok::agent_loop_handle_approval(app,approval,true,false,3321),"one delegation must not elevate or run twice");
    assert_true(app.orch_runs.len == 2 && app.txt(app.orch_runs[1].objective) == prompt[..118] &&
        app.txt(app.sessions[before+2].title) == str("[worker] ",prompt[..40]),
        "worker objective or title split a character at the byte limit");
    assert_true(contains(app.txt(app.messages[app.messages.len-1].body),"\"status\":\"queued\"") &&
        app.txt(app.sessions[before+2].draft)==prompt,"offline worker did not preserve its queued prompt");
    test_orch_child_stop(app, 2);
    app.sessions[0].permission=kwrok::PermissionMode.FullAccess;
    app.sessions[0].draft_mode=kwrok::DraftMode.Normal;
    // Switch back to primary worktree for subsequent tests
    kwrok::switch_active_worktree(app, pwt, 3400, true);
    kwrok::out_line("PASS Capability 5: Multi-Agent Orchestration tree, isolated worktrees, JSON persistence, report & cancel");
}

fn test_forge_github_linear(app: kwrok::AppState&) {
    // 1. Remote URL parser (SSH + HTTPS)
    var slug: u8[>..] = [];
    assert_true(kwrok::forge_parse_github_remote("git@github.com:leon/Kwork.git", slug) && kwrok::str_eq(slug, "leon/Kwork"), "parse SSH GitHub remote");
    assert_true(kwrok::forge_parse_github_remote("https://github.com/google/klang.git", slug) && kwrok::str_eq(slug, "google/klang"), "parse HTTPS GitHub remote");

    // 2. Parse GitHub Issues & PRs
    app.forge_items.clear();
    let gh_issues = "[{\"number\":42,\"title\":\"Add MCP stdio support\",\"body\":\"Implement JSON-RPC 2.0 client\",\"state\":\"open\",\"html_url\":\"https://github.com/leon/Kwork/issues/42\",\"user\":{\"login\":\"leon\"}}]";
    assert_true(kwrok::forge_parse_github_items(app, gh_issues, false) == 1, "parse GitHub issue");
    let gh_prs = "[{\"number\":77,\"title\":\"Fix PTY alt screen\",\"body\":\"2D buffer\",\"state\":\"open\",\"headRefName\":\"fix/pty-alt\",\"url\":\"https://github.com/leon/Kwork/pull/77\",\"author\":{\"login\":\"alice\"}}]";
    assert_true(kwrok::forge_parse_github_items(app, gh_prs, true) == 1, "parse GitHub PR");

    // 3. Parse Linear GraphQL issues
    let lin_json = "{\"data\":{\"issues\":{\"nodes\":[{\"identifier\":\"ENG-108\",\"title\":\"Build mobile companion\",\"description\":\"Token-auth web control plane\",\"branchName\":\"eng-108-mobile-companion\",\"url\":\"https://linear.app/team/issue/ENG-108\",\"state\":{\"name\":\"In Progress\"},\"assignee\":{\"name\":\"Bob\"}}]}}}";
    assert_true(kwrok::forge_parse_linear_items(app, lin_json) == 1, "parse Linear GraphQL issue");
    assert_true(app.forge_items.len == 3, "3 forge items parsed");
    assert_true(kwrok::str_eq(app.txt(app.forge_items[2].key), "ENG-108"), "Linear identifier parsed");
    assert_true(kwrok::str_eq(app.txt(app.forge_items[2].branch), "eng-108-mobile-companion"), "Linear branchName parsed");

    // 4. One-click start Linear issue -> creates isolated worktree + seeds chat draft!
    let pwt = app.active_worktree_id;
    var issue_wt: i64 = -1;
    assert_true(kwrok::forge_start_item(app, 2, 4000, issue_wt) && issue_wt > 0 && issue_wt != pwt, "forge_start_item created worktree");
    let new_sid = kwrok::active_session_id(app);
    let nsi = kwrok::find_session_idx(app, new_sid);
    assert_true(nsi >= 0 && contains(app.txt(app.sessions[nsi].title), "ENG-108") &&
                contains(app.txt(app.sessions[nsi].draft), "Token-auth web control plane"), "forge_start_item seeded chat title + spec draft");

    // 5. Import PR inline review comments -> persisted DiffNotes!
    let pr_comments = "[{\"path\":\"src/kar/pty.k\",\"line\":412,\"side\":\"RIGHT\",\"body\":\"Guard row bounds before moving.\",\"user\":{\"login\":\"reviewer1\"}},{\"path\":\"src/kar/pty.k\",\"original_line\":99,\"side\":\"LEFT\",\"body\":\"Old buffer leak here.\",\"user\":{\"login\":\"reviewer2\"}}]";
    let before_notes = app.diff_notes.len;
    assert_true(kwrok::forge_import_pr_comments_json(app, pr_comments) == 2, "import 2 PR review comments");
    assert_true(app.diff_notes.len == before_notes + 2, "diff_notes grew by 2");
    assert_true(!app.diff_notes[before_notes].removed && app.diff_notes[before_notes].line_num == 412 &&
                contains(app.txt(app.diff_notes[before_notes].body), "@reviewer1"), "RIGHT PR comment mapped");
    assert_true(app.diff_notes[before_notes + 1].removed && app.diff_notes[before_notes + 1].line_num == 99 &&
                contains(app.txt(app.diff_notes[before_notes + 1].body), "@reviewer2"), "LEFT PR comment mapped");

    kwrok::switch_active_worktree(app, pwt, 4100, true);
    kwrok::out_line("PASS Capability 6: GitHub/Linear parsers, one-click worktree+context seeding & PR comments -> DiffNotes");
}

fn test_inbox_and_companion(app: kwrok::AppState&) {
    let pwt = app.active_worktree_id;
    // Set up 4 distinct attention signals across sessions + automations
    let s_unread = kwrok::alloc_id(app);
    app.sessions.push(kwrok::SessionInfo { id: s_unread, worktree_id: pwt, title: app.put_txt("Done Task"), status: kwrok::AgentStatus.Ready, unread: true, .. });
    let s_err = kwrok::alloc_id(app);
    app.sessions.push(kwrok::SessionInfo { id: s_err, worktree_id: pwt, title: app.put_txt("Broken Stream"), status: kwrok::AgentStatus.Error, .. });
    let s_appr = kwrok::alloc_id(app);
    app.sessions.push(kwrok::SessionInfo { id: s_appr, worktree_id: pwt, title: app.put_txt("Needs Approval"), status: kwrok::AgentStatus.NeedsYou, .. });

    let appr_mid = kwrok::alloc_id(app);
    app.messages.push(kwrok::ChatMsg {
        id: appr_mid, session_id: s_appr, kind: kwrok::MsgKind.ToolApproval,
        title: app.put_txt("Run shell command?"), body: app.put_txt("echo hello"),
        meta: app.put_txt("run_shell"), approval_cmd: app.put_txt("echo hello"), approval_state: 0, ..
    });
    app.flow_runs.push(kwrok::FlowRun { id: kwrok::alloc_id(app), name: app.put_txt("Nightly Check"), detail: app.put_txt("exit 1"), pending: false, ok: false, .. });

    var items: kwrok::InboxItem[>..<] = [];
    kwrok::collect_attention_inbox(app, items);
    assert_true(items.len >= 4, str("expected >= 4 inbox items, got ", items.len));
    assert_true(items[0].kind == kwrok::InboxKind.Approval && items[0].priority == 100, "Approval must rank #1");
    assert_true(items[1].kind == kwrok::InboxKind.Error && items[1].priority == 80, "Error must rank #2");
    assert_true(items[2].kind == kwrok::InboxKind.AutomationFail && items[2].priority == 60, "AutomationFail must rank #3");
    assert_true(items[3].kind == kwrok::InboxKind.UnreadDone && items[3].priority == 40, "UnreadDone must rank #4");

    assert_true(kwrok::inbox_jump_to(app, s_unread, 5000), "inbox_jump_to unread session");
    let ui = kwrok::find_session_idx(app, s_unread);
    assert_true(ui >= 0 && !app.sessions[ui].unread, "inbox_jump_to cleared unread flag");

    // Live loopback Mobile Web Companion HTTP server tests!
    app.companion_port = 0; // bind ephemeral port or pick a free high port
    // Find an unused port first
    let probe_l = net::listen_tcp("127.0.0.1", 0);
    assert_true(probe_l > 0, "find free port");
    let free_port = net::local_port(probe_l);
    net::close(probe_l);
    app.companion_port = free_port;

    kwrok::companion_toggle(app, 5100);
    assert_true(app.companion_running && app.companion_token.len == 32, "companion running with 128-bit hex token");
    assert_true(kwrok::str_eq(app.txt(app.companion_url), str("http://127.0.0.1:", free_port, "/status")), "backward-compatible /status URL");
    assert_true(contains(app.txt(app.companion_web_url), str("?token=", app.txt(app.companion_token))), "tokenized companion_web_url");
    let tok1 = str(app.txt(app.companion_token));

    var resp: u8[>..] = [];
    // 1. Public /status remains 200 OK
    companion_roundtrip(app, free_port, "GET /status HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n", resp);
    assert_true(contains(resp, "200 OK") && contains(resp, "Kwork") && contains(resp, "kar-pure-k"), str("/status failed: ", resp));

    // 2. Unauthorized /api/state MUST return 401!
    companion_roundtrip(app, free_port, "GET /api/state HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n", resp);
    assert_true(contains(resp, "401 Unauthorized"), str("unauth /api/state must be 401: ", resp));

    // 3. Authorized GET /?token=<tok> serves Mobile Web App HTML!
    companion_roundtrip(app, free_port, str("GET /?token=", tok1, " HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n"), resp);
    assert_true(contains(resp, "200 OK") && contains(resp, "text/html") && contains(resp, "Kwork Mobile Companion"), "Mobile Web UI served");

    // 4. Authorized GET /api/state returns sessions & pending approval!
    companion_roundtrip(app, free_port, str("GET /api/state HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer ", tok1, "\r\n\r\n"), resp);
    assert_true(contains(resp, "200 OK") && contains(resp, "Needs Approval") && contains(resp, "Run shell command?"), str("auth /api/state missing data: ", resp));

    // 5. Authorized POST /api/approve resolves ToolApproval remotely!
    let appr_body = str("{\"msg_id\":", appr_mid, ",\"allow\":true,\"always\":false}");
    companion_roundtrip(app, free_port, str("POST /api/approve HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer ", tok1, "\r\nContent-Length: ", appr_body.len, "\r\n\r\n", appr_body), resp);
    assert_true(contains(resp, "200 OK") && contains(resp, "\"ok\":true"), str("/api/approve failed: ", resp));
    var resolved_state: i64 = 0;
    for m in app.messages { if m.id == appr_mid { resolved_state = m.approval_state; } }
    assert_true(resolved_state == 1, "ToolApproval state resolved to approved via mobile API");

    // 5b. Authorized POST /api/send dispatches remote prompt!
    let send_body = str("{\"session_id\":", s_unread, ",\"prompt\":\"/diff\"}");
    companion_roundtrip(app, free_port, str("POST /api/send HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer ", tok1, "\r\nContent-Length: ", send_body.len, "\r\n\r\n", send_body), resp);
    assert_true(contains(resp, "200 OK") && contains(resp, "\"ok\":true"), str("/api/send failed: ", resp));

    // 6. Token rotation invalidates old token & accepts new token!
    kwrok::companion_rotate_token(app, 5200);
    let tok2 = str(app.txt(app.companion_token));
    assert_true(!kwrok::str_eq(tok1, tok2) && tok2.len == 32, "token rotated");
    companion_roundtrip(app, free_port, str("GET /api/state HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer ", tok1, "\r\n\r\n"), resp);
    assert_true(contains(resp, "401 Unauthorized"), "old token rejected after rotation");
    companion_roundtrip(app, free_port, str("GET /api/state HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer ", tok2, "\r\n\r\n"), resp);
    assert_true(contains(resp, "200 OK"), "new token accepted after rotation");

    kwrok::companion_toggle(app, 5300);
    assert_true(!app.companion_running, "companion stopped cleanly");
    kwrok::out_line("PASS Capability 7: Unified Attention Inbox priority ranking + Auth-protected Mobile Web Companion API");
}

fn main() {
    var home: u8[>..] = [];
    assert_true(env("HOME", home) && home.len > 0, "HOME set");
    let root_raw = str(home, "/pofc_repo_", clock_ns() % 100000);
    let _ = make_dir(root_raw);
    var root: u8[>..] = [];
    if !realpath(root_raw, root) { root.append(root_raw); }

    run_git(root, ["/usr/bin/git", "init", "-b", "main"]);
    run_git(root, ["/usr/bin/git", "config", "user.email", "test@kwork.local"]);
    run_git(root, ["/usr/bin/git", "config", "user.name", "Kwork Test"]);
    assert_true(write_file_atomic(str(root, "/index.html"), "<h1>Hi</h1>\n"), "seed index.html");
    run_git(root, ["/usr/bin/git", "add", "."]);
    run_git(root, ["/usr/bin/git", "commit", "-m", "init"]);

    var app = kwrok::AppState { .. };
    kwrok::init_editors();
    let store = str(home, "/.kar-k/k-v1");
    kwrok::agent_ensure_dir_tree(store);
    assert_true(is_dir(store),"create isolated Kar store");
    app.kar_store_dir = app.put_txt(store);
    let pid = kwrok::alloc_id(app);
    let wid = kwrok::alloc_id(app);
    let sid = kwrok::alloc_id(app);
    app.projects.push(kwrok::ProjectInfo { id: pid, name: app.put_txt("pofc_repo"), path: app.put_txt(root), is_git: true, collapsed: false });
    app.worktrees.push(kwrok::WorktreeInfo { id: wid, project_id: pid, name: app.put_txt("main"), branch: app.put_txt("main"), path: app.put_txt(root), is_primary: true, .. });
    app.sessions.push(kwrok::SessionInfo { id: sid, worktree_id: wid, provider: kwrok::ProviderKind.OpenAI, model: app.put_txt("gpt-4o"), title: app.put_txt("Main Chat"), .. });
    app.active_project_id = pid;
    app.active_worktree_id = wid;
    let _ = kwrok::ensure_pane_tab(app, 0, kwrok::PaneKind.Chat, "Main Chat", kwrok::ProviderKind.OpenAI, sid, -1, true);

    test_browser_probe(app, root);
    test_orchestrator(app, root);
    test_forge_github_linear(app);
    test_inbox_and_companion(app);
    kwrok::out_line("PASS kar_probe_orch_forge_companion_test: ALL Capability 4, 5, 6 & 7 checks passed!");
}
