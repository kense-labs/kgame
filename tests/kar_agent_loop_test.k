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

fn occurrences(hay: const u8[:], needle: const u8[:]) -> i64 {
    var n = 0;
    for i in hay.len { if kwrok::str_starts_with(hay[i..], needle) { n++; } }
    n
}

// Pure-K loopback mock HTTP server for BOTH MCP HTTP JSON-RPC and multi-step OpenAI SSE Tool-Calling!
fn run_mock_http_server(port_file: const u8[:], mode: const u8[:]) -> i64 {
    let listener = net::listen_tcp("127.0.0.1", 0);
    if listener <= 0 { return 1; }
    defer net::close(listener);
    let port = net::local_port(listener);
    let _ = write_file_atomic(port_file, str(port));

    var served: i64 = 0;
    var initialized=false;
    let deadline = clock_ns() + 30000000000;
    while clock_ns() < deadline && served < 24 {
        let client = net::accept(listener, 50);
        if client <= 0 { continue; }
        var req: u8[>..] = [];
        var hdr_end: i64 = -1;
        var content_len: i64 = -1;
        let read_deadline = clock_ns() + 2000000000;
        while clock_ns() < read_deadline {
            if net::poll_read(client, 50) > 0 {
                var chunk: u8[>..] = [];
                let n = net::read_some(client, chunk, 65536);
                if n <= 0 { break; }
                req.append(chunk);
            }
            if hdr_end < 0 && req.len >= 4 {
                for i in 0..req.len - 3 {
                    if req[i] == '\r' && req[i + 1] == '\n' && req[i + 2] == '\r' && req[i + 3] == '\n' {
                        hdr_end = i + 4;
                        break;
                    }
                }
                if hdr_end >= 0 {
                    let hdrs = req[..hdr_end];
                    if contains(hdrs, "100-continue") {
                        let _ = net::write_all(client, "HTTP/1.1 100 Continue\r\n\r\n");
                    }
                    // Parse Content-Length
                    var ls: i64 = 0;
                    for j in 0..hdrs.len {
                        if hdrs[j] == '\n' {
                            let line = kwrok::trim_slice(hdrs[ls..j]);
                            ls = j + 1;
                            if line.len > 15 && contains(line[..15], "content-length:") {
                                content_len = kwrok::parse_i64_prefix(kwrok::trim_slice(line[15..]));
                            }
                        }
                    }
                }
            }
            if hdr_end >= 0 && (content_len <= 0 || req.len - hdr_end >= content_len) { break; }
        }

        if kwrok::str_eq(mode, "mcp") {
            var body: u8[>..] = [];
            let init=contains(req,"\"initialize\"");
            if init {
                initialized=false;
                body.append("{\"jsonrpc\":\"2.0\",\"id\":1,\"result\":{\"protocolVersion\":\"2025-03-26\",\"capabilities\":{\"tools\":{}}}}");
            } else if !contains(req,"Mcp-Session-Id: local-test") || !contains(req,"MCP-Protocol-Version: 2025-03-26") {
                body.append("{\"jsonrpc\":\"2.0\",\"id\":2,\"error\":{\"message\":\"Missing session or negotiated version\"}}");
            } else if contains(req,"\"notifications/initialized\"") {
                initialized=true;
            } else if !initialized {
                body.append("{\"jsonrpc\":\"2.0\",\"id\":2,\"error\":{\"message\":\"Missing initialized notification\"}}");
            } else if contains(req, "\"tools/list\"") {
                body.append("{\"jsonrpc\":\"2.0\",\"id\":2,\"result\":{\"tools\":[{\"name\":\"http_ping\",\"description\":\"HTTP MCP ping tool\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"msg\":{\"type\":\"string\"}}}}]}}");
            } else if contains(req, "\"tools/call\"") {
                body.append("{\"jsonrpc\":\"2.0\",\"id\":2,\"result\":{\"content\":[{\"type\":\"text\",\"text\":\"http-pong-ok\"}]}}");
            } else {
                body.append("{\"jsonrpc\":\"2.0\",\"id\":0,\"result\":{}}");
            }
            let status=if body.len==0 { "202 Accepted" } else { "200 OK" };
            let session=if init { "Mcp-Session-Id: local-test\r\n" } else { "" };
            let resp = str("HTTP/1.1 ",status,"\r\n",session,"Content-Type: application/json\r\nContent-Length: ", body.len, "\r\nConnection: close\r\n\r\n", body);
            let _ = net::write_all(client, resp);
        } else {
            // Mock OpenAI-compatible SSE server driving a real 2-step Agent Loop!
            var sse: u8[>..] = [];
            if occurrences(req, "\"role\":\"user\"") != 1 {
                sse.append("data: {\"error\":{\"message\":\"expected exactly one prompt\"}}\n\n");
            } else if contains(req, "\"role\":\"tool\"") {
                // Step 2: tool result arrived -> respond with final answer + usage!
                if occurrences(req, "Editing hello.txt...") != 1 {
                    sse.append("data: {\"error\":{\"message\":\"duplicate intermediate text\"}}\n\n");
                } else if contains(req, "Blocked by PlanOnly") {
                    sse.append("data: {\"choices\":[{\"delta\":{\"content\":\"PlanOnly blocked the edit as expected.\"}}]}\n\n");
                } else if contains(req, "Tool execution rejected by user") {
                    sse.append("data: {\"choices\":[{\"delta\":{\"content\":\"Understood, no changes.\"}}]}\n\n");
                } else {
                    sse.append("data: {\"choices\":[{\"delta\":{\"content\":\"Edited hello.txt via autonomous tool loop!\"}}]}\n\n");
                }
                sse.append("data: {\"usage\":{\"prompt_tokens\":140,\"completion_tokens\":25}}\n\n");
                sse.append("data: [DONE]\n\n");
            } else {
                // Step 1: verify tools schema was included, emit chunked tool_calls delta for edit_file!
                if !contains(req, "\"edit_file\"") && !contains(req, "\"read_file\"") {
                    sse.append("data: {\"choices\":[{\"delta\":{\"content\":\"MISSING_TOOLS_SCHEMA\"}}]}\n\n");
                } else {
                    sse.append("data: {\"choices\":[{\"delta\":{\"content\":\"Editing hello.txt...\",\"tool_calls\":[{\"index\":0,\"id\":\"call_e1\",\"type\":\"function\",\"function\":{\"name\":\"edit_file\",\"arguments\":\"{\\\"path\\\":\\\"hello.txt\\\",\"}}]}}]}\n\n");
                    sse.append("data: {\"choices\":[{\"delta\":{\"tool_calls\":[{\"index\":0,\"function\":{\"arguments\":\"\\\"target\\\":\\\"OLD_VALUE\\\",\\\"replacement\\\":\\\"NEW_VALUE\\\"}\"}}]}}]}\n\n");
                }
                sse.append("data: {\"usage\":{\"prompt_tokens\":90,\"completion_tokens\":30}}\n\n");
                sse.append("data: [DONE]\n\n");
            }
            let resp = str("HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nCache-Control: no-cache\r\nContent-Length: ", sse.len, "\r\nConnection: close\r\n\r\n", sse);
            let _ = net::write_all(client, resp);
        }
        net::close(client);
        served++;
    }
    0
}

fn wait_port_file(path: const u8[:]) -> i64 {
    for _ in 0..100 {
        var raw: u8[>..] = [];
        if read_file(path, raw) && raw.len > 0 {
            let p = kwrok::parse_i64_prefix(kwrok::trim_slice(raw));
            if p > 0 { return p; }
        }
        sleep_ms(20);
    }
    -1
}

fn run_git(dir: const u8[:], args: const u8[:][:]) {
    var o: u8[>..] = [];
    var e: u8[>..] = [];
    let code = kwrok::run_cmd_sync(args, dir, o, e, 10000);
    assert_true(code == 0, str("git failed (code=", code, " dir=", dir, "): ", e, " | ", o));
}

fn test_skills(app: kwrok::AppState&, repo: const u8[:], home: const u8[:]) {
    let p_skill_dir = str(repo, "/.kwrok/skills/deploy-check");
    let g_skill_dir = str(home, "/.kwrok/skills/global-helper");
    let g_override_dir = str(home, "/.kwrok/skills/deploy-check");
    kwrok::agent_ensure_dir_tree(p_skill_dir);
    kwrok::agent_ensure_dir_tree(g_skill_dir);
    kwrok::agent_ensure_dir_tree(g_override_dir);

    assert_true(write_file_atomic(str(p_skill_dir, "/SKILL.md"),
        "---\nname: deploy-check\ndescription: Verify release checklist before shipping\n---\n\n# Deploy Check\nAlways run make check and verify tests.\n"),
        "write project SKILL.md");
    assert_true(write_file_atomic(str(g_skill_dir, "/SKILL.md"),
        "---\nname: global-helper\ndescription: Shared global coding guide\n---\n\n# Global Helper\nKeep functions small.\n"),
        "write global SKILL.md");
    assert_true(write_file_atomic(str(g_override_dir, "/SKILL.md"),
        "---\nname: deploy-check\ndescription: Global fallback should be shadowed\n---\n\nGlobal body\n"),
        "write shadowed global SKILL.md");

    kwrok::discover_skills(app, repo);
    assert_true(app.skills.len >= 2, "discover_skills should find project + global skills");
    var found_proj = false;
    var found_glob = false;
    var proj_count: i64 = 0;
    for sk in app.skills {
        let nm = app.txt(sk.name);
        if kwrok::str_eq(nm, "deploy-check") {
            proj_count++;
            assert_true(sk.scope == 0, "project skill must shadow global skill");
            assert_true(contains(app.txt(sk.desc), "release checklist"), "frontmatter description parsed");
            found_proj = true;
        }
        if kwrok::str_eq(nm, "global-helper") {
            assert_true(sk.scope == 1, "global skill scope");
            found_glob = true;
        }
    }
    assert_true(found_proj && found_glob && proj_count == 1, "skills discovery + shadowing");

    var body: u8[>..] = [];
    assert_true(kwrok::read_skill_body(app, "deploy-check", body), "read_skill_body");
    assert_true(contains(body, "Always run make check") && !contains(body, "description:"), "frontmatter stripped from body");

    var prompt_buf: u8[>..] = [];
    kwrok::append_skills_prompt(app, prompt_buf);
    assert_true(contains(prompt_buf, "deploy-check") && contains(prompt_buf, "global-helper"), "append_skills_prompt");
    kwrok::out_line("PASS skills discovery, frontmatter parsing, project shadowing & prompt injection");
}

fn test_mcp_stdio_and_http(app: kwrok::AppState&, self_bin: const u8[:], repo: const u8[:]) {
    // 1. Real stdio JSON-RPC 2.0 MCP server script
    let stdio_sh = str(repo, "/mock_mcp_stdio.sh");
    let script = "#!/bin/sh\nwhile IFS= read -r line; do\n  case \"$line\" in\n    *initialize*) echo '{\"jsonrpc\":\"2.0\",\"id\":1,\"result\":{\"protocolVersion\":\"2024-11-05\",\"capabilities\":{\"tools\":{}}}}' ;;\n    *tools/list*) echo '{\"jsonrpc\":\"2.0\",\"id\":2,\"result\":{\"tools\":[{\"name\":\"add_numbers\",\"description\":\"Add two integers\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"a\":{\"type\":\"integer\"},\"b\":{\"type\":\"integer\"}}}}]}}' ;;\n    *tools/call*) echo '{\"jsonrpc\":\"2.0\",\"id\":2,\"result\":{\"content\":[{\"type\":\"text\",\"text\":\"stdio-sum=42\"}]}}' ;;\n  esac\ndone\n";
    assert_true(write_file_atomic(stdio_sh, script), "write mock stdio mcp");
    let _ = chmod(stdio_sh, 493); // 0755

    // 2. Spawn pure-K loopback HTTP MCP server
    let port_file = str(repo, "/mcp_http_port.txt");
    let _ = delete_file(port_file);
    var argv_mcp: u8[>..] = [];
    kwrok::argv_push(argv_mcp, self_bin);
    kwrok::argv_push(argv_mcp, "--mock-http");
    kwrok::argv_push(argv_mcp, port_file);
    kwrok::argv_push(argv_mcp, "mcp");
    kwrok::argv_finish(argv_mcp);
    let pid = proc_spawn_ex(argv_mcp, repo, "", true, "", false, false);
    assert_true(pid > 0, "spawn mock HTTP MCP server");
    let port = wait_port_file(port_file);
    assert_true(port > 0, "HTTP MCP server listening");

    let cfg_dir = str(repo, "/.kwrok");
    let _ = make_dir(cfg_dir);
    let mcp_json = str("{\"mcpServers\":{\"math\":{\"command\":\"", stdio_sh, "\"},\"web\":{\"url\":\"http://127.0.0.1:", port, "/mcp\"}}}");
    assert_true(write_file_atomic(str(cfg_dir, "/mcp.json"), mcp_json), "write .kwrok/mcp.json");

    app.integration_tree=app.active_worktree_id;
    kwrok::load_mcp_configs(app, repo);
    assert_true(app.mcp_servers.len >= 2, "loaded stdio + HTTP MCP server configs");

    for si in app.mcp_servers.len {
        assert_true(kwrok::mcp_refresh_server_tools(app, si, repo), str("mcp refresh server ", app.txt(app.mcp_servers[si].name)));
        assert_true(app.mcp_servers[si].connected && app.mcp_servers[si].tool_count == 1, "MCP server connected with 1 tool");
    }

    let view=app.top_view;
    app.top_view=kwrok::TopView.Customize;
    kwrok::customize_select_tab(app,1);
    let web=kwrok::mcp_server_index(app,"web");
    let now=clock_ns()/1000000;
    let old_count=app.mcp_tools.len;
    assert_true(web>=0 && kwrok::mcp_probe_begin(app,web,now) && kwrok::mcp_probe.pid>=0,"start desktop HTTP discovery");
    let deadline=clock_ns()+5000000000;
    while kwrok::mcp_probe.pid>=0 && clock_ns()<deadline {
        let _=kwrok::poll_mcp_probe(app,clock_ns()/1000000);
        sleep_ms(5);
    }
    assert_true(kwrok::mcp_probe.index<0 && app.mcp_servers[web].connected &&
        app.mcp_servers[web].tool_count==1 && app.mcp_tools.len==old_count,"async HTTP refresh replaces one server's tools");
    app.top_view=view;
    var stdio_res: u8[>..] = [];
    assert_true(kwrok::mcp_call_tool(app, "math", "add_numbers", "{\"a\":19,\"b\":23}", repo, stdio_res), "stdio mcp_call_tool");
    assert_true(contains(stdio_res, "stdio-sum=42"), str("unexpected stdio mcp result: ", stdio_res));

    var http_res: u8[>..] = [];
    assert_true(kwrok::mcp_call_tool(app, "web", "http_ping", "{\"msg\":\"hi\"}", repo, http_res), "HTTP mcp_call_tool");
    assert_true(contains(http_res, "http-pong-ok"), str("unexpected HTTP mcp result: ", http_res));

    let _ = proc_kill(pid, 15);
    let _ = proc_wait(pid);
    proc_close(pid);
    kwrok::out_line("PASS real stdio & HTTP MCP JSON-RPC 2.0 (initialize, tools/list, tools/call)");
}

fn test_schemas_sse_and_sandbox(app: kwrok::AppState&, repo: const u8[:]) {
    // 1. Tool schemas across Anthropic, OpenAI, Gemini + PlanOnly filtering
    var s_anth: u8[>..] = [];
    kwrok::append_agent_tools_schema(app, 0, false, s_anth);
    assert_true(contains(s_anth, "\"input_schema\"") && contains(s_anth, "mcp__math__add_numbers") && contains(s_anth, "edit_file"), "Anthropic tool schema");

    var s_plan: u8[>..] = [];
    kwrok::append_agent_tools_schema(app, 1, true, s_plan);
    assert_true(contains(s_plan, "read_file") && !contains(s_plan, "edit_file") && !contains(s_plan, "run_shell"), "PlanOnly excludes mutating tools");

    var s_gem: u8[>..] = [];
    kwrok::append_agent_tools_schema(app, 4, false, s_gem);
    assert_true(contains(s_gem, "\"functionDeclarations\""), "Gemini tool schema");

    // 2. Streaming tool-call delta parsing across Anthropic, OpenAI, and Gemini
    kwrok::clear_stream_tool_calls(701);
    assert_true(kwrok::parse_sse_tool_calls(0, 701, "data: {\"type\":\"content_block_start\",\"index\":0,\"content_block\":{\"type\":\"tool_use\",\"id\":\"tu_1\",\"name\":\"read_file\",\"input\":{}}}"), "Anthropic tool_use start");
    assert_true(kwrok::parse_sse_tool_calls(0, 701, "data: {\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"input_json_delta\",\"partial_json\":\"{\\\"path\\\":\\\"a.txt\\\"}\"}}"), "Anthropic input_json_delta");
    assert_true(kwrok::count_stream_tool_calls(701) == 1, "Anthropic parsed 1 call");
    kwrok::clear_stream_tool_calls(701);

    kwrok::clear_stream_tool_calls(702);
    assert_true(kwrok::parse_sse_tool_calls(1, 702, "data: {\"choices\":[{\"delta\":{\"tool_calls\":[{\"index\":0,\"id\":\"oa_1\",\"function\":{\"name\":\"grep_search\",\"arguments\":\"{\\\"query\\\":\"}}]}}]}"), "OpenAI delta 1");
    assert_true(kwrok::parse_sse_tool_calls(1, 702, "data: {\"choices\":[{\"delta\":{\"tool_calls\":[{\"index\":0,\"function\":{\"arguments\":\"\\\"hello\\\"}\"}}]}}]}"), "OpenAI delta 2");
    assert_true(kwrok::count_stream_tool_calls(702) == 1, "OpenAI parsed 1 call");
    kwrok::clear_stream_tool_calls(702);

    kwrok::clear_stream_tool_calls(703);
    assert_true(kwrok::parse_sse_tool_calls(4, 703, "data: {\"candidates\":[{\"content\":{\"parts\":[{\"functionCall\":{\"name\":\"git_status\",\"args\":{}}}]}}]}"), "Gemini functionCall");
    assert_true(kwrok::count_stream_tool_calls(703) == 1, "Gemini parsed 1 call");
    kwrok::clear_stream_tool_calls(703);

    // An ordinary file streamed in many tiny deltas must not exhaust a
    // shared arena or lose arguments from another concurrent stream.
    let prefix = "data: {\"choices\":[{\"delta\":{\"tool_calls\":[{\"index\":0,\"function\":{\"arguments\":";
    let suffix = "}}]}}]}";
    for sid in [704, 705] {
        assert_true(kwrok::parse_sse_tool_calls(1, sid,
            "data: {\"choices\":[{\"delta\":{\"tool_calls\":[{\"index\":0,\"function\":{\"name\":\"write_file\",\"arguments\":\"{\\\"content\\\":\\\"\"}}]}}]}"), "split tool prefix");
    }
    for _ in 0..512 {
        assert_true(kwrok::parse_sse_tool_calls(1, 705, str(prefix, "\"示例文本\"", suffix)), "split tool content");
    }
    assert_true(kwrok::stream_tools_invalid(704), "truncated tool request must not run");
    kwrok::clear_stream_tool_calls(704);
    assert_true(kwrok::parse_sse_tool_calls(1, 705, str(prefix, "\"\\\"}\"", suffix)) &&
        !kwrok::stream_tools_invalid(705), "completed tool arguments remain valid");
    let call = kwrok::stream_tool_calls[kwrok::stream_tool_call_slot(705, 0)];
    assert_true(occurrences(kwrok::stc_txt(call.args), "示例文本") == 512, "no argument truncation or cross-session corruption");
    kwrok::clear_stream_tool_calls(705);

    // 3. Workspace path confinement & built-in tools
    var abs: u8[>..] = [];
    assert_true(!kwrok::agent_safe_path(repo, "../escape.txt", true, abs), "reject parent traversal");
    assert_true(!kwrok::agent_safe_path(repo, "/etc/passwd", false, abs), "reject outside absolute path");
    assert_true(kwrok::agent_safe_path(repo, "sub/new.txt", true, abs), "allow new file in workspace");
    assert_true(symlink(kwrok::path_dirname(repo), str(repo, "/outside-link")) &&
        !kwrok::agent_safe_path(repo, "outside-link/new-folder/write.txt", true, abs), "reject missing child under an external symlink");

    var out: u8[>..] = [];
    assert_true(kwrok::agent_exec_tool(app, 10, repo, "write_file", "{\"path\":\"sub/demo.txt\",\"content\":\"line1\\nline2\\nline3\\n\"}", 100, out), "write_file tool");
    assert_true(!kwrok::agent_exec_tool(app, 10, repo, "write_file", "{\"path\":\"sub/demo.txt\"}", 100, out) &&
        !kwrok::agent_exec_tool(app, 10, repo, "edit_file", "{\"path\":\"sub/demo.txt\",\"target\":\"line2\"}", 100, out),
        "missing content/replacement must not erase existing text");
    assert_true(chmod(str(repo, "/sub/demo.txt"), 448), "mark test file executable");
    assert_true(kwrok::agent_exec_tool(app, 10, repo, "read_file", "{\"path\":\"sub/demo.txt\",\"start_line\":2,\"end_line\":2}", 100, out), "read_file line range");
    assert_true(contains(out, "line2") && !contains(out, "line1"), str("read_file slice wrong: ", out));
    assert_true(kwrok::agent_exec_tool(app, 10, repo, "edit_file", "{\"path\":\"sub/demo.txt\",\"target\":\"line2\",\"replacement\":\"LINE_TWO\"}", 100, out), "edit_file tool");
    assert_true((stat_mode(str(repo, "/sub/demo.txt"), false) & 511) == 448, "editing preserves executable permissions");
    assert_true(kwrok::agent_exec_tool(app, 10, repo, "grep_search", "{\"query\":\"LINE_TWO\"}", 100, out), "grep_search tool");
    assert_true(contains(out, "demo.txt"), "grep_search matched edited file");
    assert_true(kwrok::agent_exec_tool(app, 10, repo, "load_skill", "{\"name\":\"deploy-check\"}", 100, out), "load_skill tool");
    assert_true(contains(out, "Always run make check"), "load_skill returned body");
    assert_true(kwrok::agent_exec_tool(app, 10, repo, "mcp__math__add_numbers", "{\"a\":1,\"b\":2}", 100, out), "mcp__ tool forwarding");
    assert_true(contains(out, "stdio-sum=42"), "mcp__ tool returned stdio result");

    kwrok::out_line("PASS tool schemas, SSE tool-call deltas (Anthropic/OpenAI/Gemini), sandbox & built-in tools");
}

fn pump_streams_until_idle(app: kwrok::AppState&, max_iters: i64) {
    for _ in 0..max_iters {
        let now_ms = clock_ns() / 1000000;
        let _ = kwrok::poll_ai_stream(app, now_ms);
        if app.streams.len == 0 { return; }
        sleep_ms(20);
    }
}

fn private_http_step_dir(app: kwrok::AppState&) -> u8[>..] {
    assert_true(app.streams.len == 1, "one model step is active");
    let dir = str(app.txt(app.streams[0].turn_dir));
    assert_true(kwrok::str_starts_with(dir, "/tmp/kwork-turn-") && (stat_mode(dir, false) & 511) == 448 &&
        (stat_mode(str(dir, "/config"), false) & 511) == 384 &&
        (stat_mode(str(dir, "/payload"), false) & 511) == 384, "private request files outside the chat store");
    dir
}

fn paused_chat(app: kwrok::AppState&, repo: const u8[:], prompt: const u8[:]) -> i64 {
    let sid = kwrok::alloc_id(app);
    app.sessions.push(kwrok::SessionInfo {
        id: sid, worktree_id: app.active_worktree_id, provider: kwrok::ProviderKind.OpenAI,
        model: app.put_txt("gpt-4o-mini"), title: app.put_txt(prompt),
        permission: kwrok::PermissionMode.AskBeforeEdits, task_group: 800, ..
    });
    assert_true(kwrok::run_assistant_turn(app, sid, prompt, repo, clock_ns() / 1000000), "start approval turn");
    let request = private_http_step_dir(app);
    pump_streams_until_idle(app, 250);
    assert_true(!is_dir(request), "request files removed before waiting for approval");
    let li = kwrok::agent_loop_idx(app, sid);
    let si = kwrok::find_session_idx(app, sid);
    assert_true(li >= 0 && app.agent_loops[li].waiting_approval && kwrok::session_running(app, sid) &&
        kwrok::first_task_turn_active(app, app.sessions[si]), "waiting for approval still owns the first task turn");
    sid
}

fn test_parallel_approvals(app: kwrok::AppState&, repo: const u8[:]) {
    let target = str(repo, "/hello.txt");
    assert_true(write_file_atomic(target, "before OLD_VALUE after\n"), "seed concurrent edits");
    let left = paused_chat(app, repo, "Left pending");
    let right = paused_chat(app, repo, "Right pending");
    let ls = kwrok::find_session_idx(app, left);
    let rs = kwrok::find_session_idx(app, right);
    let lid = app.agent_loops[kwrok::agent_loop_idx(app, left)].approval_msg_id;
    let rid = app.agent_loops[kwrok::agent_loop_idx(app, right)].approval_msg_id;
    assert_true(!kwrok::run_assistant_turn(app, right, "Do not overlap", repo, 4), "reject overlapping prompt");
    assert_true(kwrok::handle_action(app, kwrok::ACT_STOP_TASK_BASE + left, 5) && app.sessions[ls].task_finished &&
        app.sessions[ls].task_status == kwrok::AgentStatus.Idle && !kwrok::session_running(app, left) &&
        !kwrok::agent_loop_handle_approval(app, lid, true, false, 6), "cancel one task and invalidate its approval");
    var raw: u8[>..] = [];
    let cid = str(app.txt(app.sessions[ls].kar_chat_id));
    assert_true(read_file(str(app.txt(app.kar_store_dir), "/", cid, "/1"), raw) &&
        contains(raw, "\"status\":\"acknowledged\"") && contains(raw, "tree_before"), "cancel releases reservation and preserves checkpoint");
    app.sessions[rs].planning = true;
    assert_true(kwrok::agent_loop_handle_approval(app, rid, true, true, 7) &&
        app.sessions[rs].permission == kwrok::PermissionMode.AskBeforeEdits && kwrok::agent_loop_idx(app, right) >= 0,
        "switching to plan mode blocks an old Always Run action");
    var before: u8[>..] = [];
    assert_true(read_file(target, before) && contains(before, "OLD_VALUE"), "neither pending edit ran");
    app.sessions[rs].planning = false;
    assert_true(kwrok::agent_loop_handle_approval(app, rid, true, false, clock_ns() / 1000000), "approve after another chat finished");
    let continuation = private_http_step_dir(app);
    pump_streams_until_idle(app, 250);
    assert_true(!is_dir(continuation), "continuation request files removed after completion");
    var after: u8[>..] = [];
    assert_true(read_file(target, after) && contains(after, "NEW_VALUE") && app.sessions[rs].task_finished &&
        app.sessions[rs].task_status == kwrok::AgentStatus.Ready, "surviving tool call executed and resumed");
    assert_true(!kwrok::agent_loop_handle_approval(app, rid, true, false, 9), "a completed card cannot run twice");

    let quit_sid = paused_chat(app, repo, "Pending at exit");
    let qs = kwrok::find_session_idx(app, quit_sid);
    let quit_cid = str(app.txt(app.sessions[qs].kar_chat_id));
    kwrok::cancel_pending_agent_loops(app, clock_ns() / 1000000);
    assert_true(app.agent_loops.len == 0 && app.agent_loop_calls.len == 0 && app.agent_loop_steps.len == 0, "no leaked approvals after exit");
    var resumed = kwrok::AppState { .. };
    resumed.kar_store_dir = resumed.put_txt(app.txt(app.kar_store_dir));
    resumed.active_worktree_id = 600;
    resumed.worktrees.push(kwrok::WorktreeInfo { id: 600, path: resumed.put_txt(repo), .. });
    let _ = kwrok::load_kar_chats_for_worktree(resumed, 600, repo);
    var retry = -1;
    for s in resumed.sessions {
        if resumed.txt(s.kar_chat_id) == quit_cid { retry = s.id; break; }
    }
    let si = kwrok::find_session_idx(resumed, retry);
    assert_true(si >= 0 && resumed.sessions[si].kar_turns == 1 &&
        resumed.sessions[si].permission == kwrok::PermissionMode.AskBeforeEdits, "reloaded interrupted chat with approval policy");
    resumed.provider_cfg.endpoints[1] = resumed.put_txt(app.txt(app.provider_cfg.endpoints[1]));
    kwrok::set_provider_key_for_backend(resumed, 1, "sk-local-test-key");
    resumed.agent_tools_enabled = true;
    assert_true(kwrok::run_assistant_turn(resumed, retry, "After restart", repo, clock_ns() / 1000000), "turn 2 starts after interrupted approval");
    pump_streams_until_idle(resumed, 250);
    let li = kwrok::agent_loop_idx(resumed, retry);
    assert_true(li >= 0 && kwrok::agent_loop_handle_approval(resumed, resumed.agent_loops[li].approval_msg_id,
        false, false, clock_ns() / 1000000), "reject tool after restart");
    pump_streams_until_idle(resumed, 250);
    var payload: u8[>..] = [];
    kwrok::build_chat_payload(resumed, 1, retry, "gpt-4o-mini", repo, payload);
    assert_true(resumed.sessions[si].kar_turns == 2 && resumed.sessions[si].status == kwrok::AgentStatus.Ready &&
        contains(payload, "Understood, no changes.") && contains(payload, "After restart") &&
        !contains(payload, "Pending at exit") && !contains(payload, "Editing hello.txt..."), "cancelled and intermediate text excluded from context");
    kwrok::out_line("PASS independent approvals, stop, shutdown, reload, retry, denial and continued Kar history");
}

fn test_live_autonomous_agent_loop(app: kwrok::AppState&, self_bin: const u8[:], repo: const u8[:]) {
    let port_file = str(repo, "/llm_http_port.txt");
    let _ = delete_file(port_file);
    var argv_llm: u8[>..] = [];
    kwrok::argv_push(argv_llm, self_bin);
    kwrok::argv_push(argv_llm, "--mock-http");
    kwrok::argv_push(argv_llm, port_file);
    kwrok::argv_push(argv_llm, "llm");
    kwrok::argv_finish(argv_llm);
    let pid = proc_spawn_ex(argv_llm, repo, "", true, "", false, false);
    assert_true(pid > 0, "spawn mock LLM SSE server");
    let port = wait_port_file(port_file);
    assert_true(port > 0, "mock LLM server listening");

    // Configure OpenAI backend (id=1) to point at our loopback pure-K SSE server
    app.provider_cfg.active_backend = 1;
    app.provider_cfg.active_model = app.put_txt("gpt-4o-mini");
    app.provider_cfg.models[1] = app.put_txt("gpt-4o-mini");
    app.provider_cfg.endpoints[1] = app.put_txt(str("http://127.0.0.1:", port, "/v1/chat/completions"));
    kwrok::set_provider_key_for_backend(app, 1, "sk-local-test-key");
    app.agent_tools_enabled = true;

    let target_file = str(repo, "/hello.txt");
    assert_true(write_file_atomic(target_file, "before OLD_VALUE after\n"), "seed hello.txt");

    // Case A: FullAccess -> multi-step autonomous edit + final answer!
    let sid_a = kwrok::alloc_id(app);
    app.sessions.push(kwrok::SessionInfo {
        id: sid_a, worktree_id: app.active_worktree_id, provider: kwrok::ProviderKind.OpenAI,
        model: app.put_txt("gpt-4o-mini"), title: app.put_txt("Loop FullAccess"),
        permission: kwrok::PermissionMode.FullAccess, ..
    });
    assert_true(kwrok::run_assistant_turn(app, sid_a, "Update hello.txt", repo, clock_ns() / 1000000), "launch FullAccess turn");
    pump_streams_until_idle(app, 250);
    var content_a: u8[>..] = [];
    assert_true(read_file(target_file, content_a), "read hello.txt after FullAccess");
    assert_true(contains(content_a, "NEW_VALUE"), str("FullAccess agent loop did not edit file: ", content_a));
    var saw_final_a = false;
    for m in app.messages {
        if m.session_id == sid_a && m.kind == kwrok::MsgKind.AssistantText && contains(app.txt(m.body), "Edited hello.txt via autonomous tool loop!") {
            saw_final_a = true;
        }
    }
    assert_true(saw_final_a, "FullAccess step 2 final assistant text missing");

    // Case B: AskBeforeEdits -> pauses with ToolApproval card, then resumes cleanly after approval!
    assert_true(write_file_atomic(target_file, "before OLD_VALUE after\n"), "reset hello.txt");
    let sid_b = kwrok::alloc_id(app);
    app.sessions.push(kwrok::SessionInfo {
        id: sid_b, worktree_id: app.active_worktree_id, provider: kwrok::ProviderKind.OpenAI,
        model: app.put_txt("gpt-4o-mini"), title: app.put_txt("Loop AskBeforeEdits"),
        permission: kwrok::PermissionMode.AskBeforeEdits, ..
    });
    assert_true(kwrok::run_assistant_turn(app, sid_b, "Edit hello.txt with approval", repo, clock_ns() / 1000000), "launch AskBeforeEdits turn");
    pump_streams_until_idle(app, 250);

    let li_b = kwrok::agent_loop_idx(app, sid_b);
    assert_true(li_b >= 0 && app.agent_loops[li_b].waiting_approval, "AskBeforeEdits must suspend awaiting approval");
    var content_paused: u8[>..] = [];
    assert_true(read_file(target_file, content_paused) && contains(content_paused, "OLD_VALUE"), "file untouched while awaiting approval");
    let approval_mid = app.agent_loops[li_b].approval_msg_id;
    assert_true(approval_mid > 0, "approval message created");

    // Approve and resume loop!
    assert_true(kwrok::agent_loop_handle_approval(app, approval_mid, true, false, clock_ns() / 1000000), "approve agent tool call");
    pump_streams_until_idle(app, 250);
    var content_b: u8[>..] = [];
    assert_true(read_file(target_file, content_b) && contains(content_b, "NEW_VALUE"), "file edited after approval resume");

    // Case C: PlanOnly -> mutating tool blocked & file untouched!
    assert_true(write_file_atomic(target_file, "before OLD_VALUE after\n"), "reset hello.txt for PlanOnly");
    let sid_c = kwrok::alloc_id(app);
    app.sessions.push(kwrok::SessionInfo {
        id: sid_c, worktree_id: app.active_worktree_id, provider: kwrok::ProviderKind.OpenAI,
        model: app.put_txt("gpt-4o-mini"), title: app.put_txt("Loop PlanOnly"),
        permission: kwrok::PermissionMode.PlanOnly, ..
    });
    assert_true(kwrok::run_assistant_turn(app, sid_c, "Try editing under PlanOnly", repo, clock_ns() / 1000000), "launch PlanOnly turn");
    pump_streams_until_idle(app, 250);
    var content_c: u8[>..] = [];
    assert_true(read_file(target_file, content_c) && contains(content_c, "OLD_VALUE") && !contains(content_c, "NEW_VALUE"), "PlanOnly must never mutate files");
    assert_true(app.sessions[kwrok::find_session_idx(app, sid_c)].status == kwrok::AgentStatus.Ready, "PlanOnly loop answered");
    // A model can request an unadvertised tool. Even if the draft changes
    // while the HTTP response is outstanding, its original ceiling must hold.
    let sid_d=kwrok::alloc_id(app);
    app.sessions.push(kwrok::SessionInfo {
        id:sid_d,worktree_id:app.active_worktree_id,provider:kwrok::ProviderKind.OpenAI,
        model:app.put_txt("gpt-4o-mini"),title:app.put_txt("Ask once"),
        permission:kwrok::PermissionMode.FullAccess,draft_mode:kwrok::DraftMode.Ask,..
    });
    let sd=kwrok::find_session_idx(app,sid_d);
    assert_true(kwrok::run_assistant_turn(app,sid_d,"Ask without edits",repo,clock_ns()/1000000),"launch Ask turn");
    app.sessions[sd].draft_mode=kwrok::DraftMode.Normal;
    pump_streams_until_idle(app,250);
    var content_d:u8[>..]=[];
    assert_true(read_file(target_file, content_d), "ask read");
    assert_true(contains(content_d,"OLD_VALUE") && !contains(content_d,"NEW_VALUE") &&
        app.sessions[sd].status==kwrok::AgentStatus.Ready,"Ask tool escaped during mode change");
    test_parallel_approvals(app, repo);

    let _ = proc_kill(pid, 15);
    let _ = proc_wait(pid);
    proc_close(pid);
    kwrok::out_line("PASS live multi-step Autonomous Agent Loop (FullAccess, AskBeforeEdits suspend/resume, PlanOnly block)");
}

fn main() {
    let argv = args();
    if argv.len >= 4 && kwrok::str_eq(argv[1], "--mock-http") {
        let _ = run_mock_http_server(argv[2], argv[3]);
        return;
    }

    var home: u8[>..] = [];
    assert_true(env("HOME", home) && home.len > 0, "HOME set");
    let root_raw = str(home, "/agent_loop_repo_", time_ns() % 1000000);
    kwrok::agent_ensure_dir_tree(root_raw);
    var root: u8[>..] = [];
    if !realpath(root_raw, root) { root.append(root_raw); }
    run_git(root, ["/usr/bin/git", "init", "-b", "main"]);
    run_git(root, ["/usr/bin/git", "config", "user.email", "test@kwork.local"]);
    run_git(root, ["/usr/bin/git", "config", "user.name", "Kwork Test"]);
    assert_true(write_file_atomic(str(root, "/README.md"), "# Demo\n"), "seed README");
    run_git(root, ["/usr/bin/git", "add", "."]);
    run_git(root, ["/usr/bin/git", "commit", "-m", "init"]);

    var self_abs: u8[>..] = [];
    if !realpath(argv[0], self_abs) { self_abs.append(argv[0]); }

    var app = kwrok::AppState { .. };
    kwrok::init_editors();
    let store = str(home, "/.kar-store");
    kwrok::agent_ensure_dir_tree(store);
    app.kar_store_dir = app.put_txt(store);
    let pid = kwrok::alloc_id(app);
    let wid = kwrok::alloc_id(app);
    app.projects.push(kwrok::ProjectInfo { id: pid, name: app.put_txt("agent_repo"), path: app.put_txt(root), is_git: true, collapsed: false });
    app.worktrees.push(kwrok::WorktreeInfo { id: wid, project_id: pid, name: app.put_txt("main"), branch: app.put_txt("main"), path: app.put_txt(root), is_primary: true, .. });
    app.active_project_id = pid;
    app.active_worktree_id = wid;

    test_skills(app, root, home);
    test_mcp_stdio_and_http(app, self_abs, root);
    test_schemas_sse_and_sandbox(app, root);
    test_live_autonomous_agent_loop(app, self_abs, root);
    kwrok::out_line("PASS kar_agent_loop_test: ALL Capability 1 checks passed!");
}
