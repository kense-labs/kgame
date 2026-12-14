namespace kwrok;
import os;
import net;
import json;
import std;
import kgpui;

// Pure-K Authenticated Mobile Web Companion Server:
// - Preserves `GET /status` loopback JSON for full compatibility with existing tests
// - Generates a 128-bit cryptographic pairing token (`os::random_bytes`) with rotate support
// - Supports optional LAN/Tailscale binding (`0.0.0.0`) with mandatory Bearer/query token auth
// - Serves a responsive Mobile Web App (`GET /`) plus JSON control APIs:
//     GET  /api/state    -> inbox, projects, worktrees, sessions, messages, approvals, orchestrations
//     POST /api/approve  -> approve / always-allow / reject pending tool approval
//     POST /api/send     -> send follow-up message or start a new turn remotely
//     POST /api/stop     -> stop a running agent stream remotely

fn companion_generate_token(out: u8[>..]&) {
    out.clear();
    var raw: u8[16] = [0; 16];
    let hex = "0123456789abcdef";
    if !random_bytes(raw) {
        let seed = random_seed() ^ (time_ns() as u64);
        for i in 0..16 { raw[i] = ((seed >> (((i % 8) * 8) as u64)) ^ ((i * 37) as u64)) as u8; }
    }
    for b in raw {
        out.push(hex[(b >> 4) & 15]);
        out.push(hex[b & 15]);
    }
}

fn companion_ensure_token(app: AppState&) {
    if app.companion_token.len >= 16 { return; }
    var tok: u8[>..] = [];
    companion_generate_token(tok);
    app.companion_token = app.put_txt(tok);
}

fn companion_rotate_token(app: AppState&, now_ms: i64) {
    var tok: u8[>..] = [];
    companion_generate_token(tok);
    app.companion_token = app.put_txt(tok);
    companion_refresh_urls(app);
    show_toast(app, tr(app.zh_locale, "已重置配对令牌", "Rotated pairing token"), false, now_ms);
}

fn companion_refresh_urls(app: AppState&) {
    if !app.companion_running || app.companion_port <= 0 {
        app.companion_url = arena_empty();
        app.companion_web_url = arena_empty();
        return;
    }
    app.companion_url = app.put_txt(str("http://127.0.0.1:", app.companion_port, "/status"));
    var host: u8[>..] = [];
    if app.companion_lan_mode && net::outbound_ip(host) && host.len > 0 {
        app.companion_web_url = app.put_txt(str("http://", host, ":", app.companion_port, "/?token=", app.txt(app.companion_token)));
    } else {
        app.companion_web_url = app.put_txt(str("http://127.0.0.1:", app.companion_port, "/?token=", app.txt(app.companion_token)));
    }
}

fn companion_const_time_eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len == 0 || a.len != b.len { return false; }
    var diff: u8 = 0;
    for i in a.len { diff |= a[i] ^ b[i]; }
    diff == 0
}

fn companion_req_authorized(app: AppState&, req: const u8[:], path_and_query: const u8[:]) -> bool {
    let expected = app.txt(app.companion_token);
    if expected.len == 0 { return false; }

    // 1. Check Authorization: Bearer <token> header
    var start: i64 = 0;
    for i in 0..req.len + 1 {
        if i == req.len || req[i] == '\n' {
            var line = req[start..i];
            if line.len > 0 && line[line.len - 1] == '\r' { line = line[..line.len - 1]; }
            start = i + 1;
            if line.len == 0 { break; }
            if line.len > 21 && str_contains_ci(line[..21], "authorization: bearer") {
                let got = trim_slice(line[21..]);
                if companion_const_time_eq(got, expected) { return true; }
            }
        }
    }

    // 2. Check ?token=<token> query parameter
    let qkey = "token=";
    if path_and_query.len > qkey.len {
        for i in 0..path_and_query.len - qkey.len {
            if str_eq(path_and_query[i..i + qkey.len], qkey) {
                var end = i + qkey.len;
                while end < path_and_query.len && path_and_query[end] != '&' && path_and_query[end] != ' ' { end++; }
                if companion_const_time_eq(path_and_query[i + qkey.len..end], expected) { return true; }
            }
        }
    }
    false
}

fn companion_http_reply(client: i64, status: const u8[:], content_type: const u8[:], body: const u8[:]) {
    var resp: u8[>..] = [];
    resp.append("HTTP/1.1 "); resp.append(status);
    resp.append("\r\nContent-Type: "); resp.append(content_type);
    resp.append("\r\nCache-Control: no-store\r\nContent-Length: ");
    format(resp, body.len);
    resp.append("\r\nConnection: close\r\n\r\n");
    resp.append(body);
    let _ = net::write_all(client, resp);
}

fn companion_build_state_json(app: AppState&, out: u8[>..]&) {
    out.clear();
    var inbox: InboxItem[>..<] = [];
    collect_attention_inbox(app, inbox);

    out.append("{\"app\":\"Kwork\",\"version\":\"0.3.0\",\"active_worktree\":");
    format(out, app.active_worktree_id);
    out.append(",\"inbox_count\":"); format(out, inbox.len);
    out.append(",\"inbox\":[");
    for i in inbox.len {
        let it = inbox[i];
        if i > 0 { out.push(','); }
        let k = match it.kind { Approval => "approval", Error => "error", UnreadDone => "done", AutomationFail => "automation" };
        out.append("{\"kind\":"); json::format_string(out, k);
        out.append(",\"session_id\":"); format(out, it.session_id);
        out.append(",\"msg_id\":"); format(out, it.msg_id);
        out.append(",\"title\":"); json::format_string(out, app.txt(it.title));
        out.append(",\"detail\":"); json::format_string(out, app.txt(it.detail));
        out.push('}');
    }
    out.append("],\"worktrees\":[");
    for i in app.worktrees.len {
        let wt = app.worktrees[i];
        if i > 0 { out.push(','); }
        out.append("{\"id\":"); format(out, wt.id);
        out.append(",\"name\":"); json::format_string(out, app.txt(wt.name));
        out.append(",\"branch\":"); json::format_string(out, app.txt(wt.branch));
        out.append(",\"changed\":"); format(out, wt.changed_files);
        out.push('}');
    }
    out.append("],\"sessions\":[");
    for i in app.sessions.len {
        let s = app.sessions[i];
        if i > 0 { out.push(','); }
        let st = match s.status { Idle => "idle", Working => "working", NeedsYou => "needs_you", Ready => "ready", Error => "error" };
        out.append("{\"id\":"); format(out, s.id);
        out.append(",\"worktree_id\":"); format(out, s.worktree_id);
        out.append(",\"title\":"); json::format_string(out, app.txt(s.title));
        out.append(",\"model\":"); json::format_string(out, app.txt(s.model));
        out.append(",\"status\":"); json::format_string(out, st);
        out.append(",\"turns\":"); format(out, s.kar_turns);
        out.append(",\"tokens\":"); format(out, s.tokens_in + s.tokens_out);
        out.push('}');
    }
    out.append("],\"approvals\":[");
    var first_a = true;
    for m in app.messages {
        if m.kind != MsgKind.ToolApproval || m.approval_state != 0 { continue; }
        if !first_a { out.push(','); }
        first_a = false;
        out.append("{\"msg_id\":"); format(out, m.id);
        out.append(",\"session_id\":"); format(out, m.session_id);
        out.append(",\"title\":"); json::format_string(out, app.txt(m.title));
        out.append(",\"body\":"); json::format_string(out, app.txt(m.body));
        out.push('}');
    }
    out.append("],\"recent_messages\":[");
    let start_m = if app.messages.len > 24 { app.messages.len - 24 } else { 0 };
    var first_m = true;
    for i in start_m..app.messages.len {
        let m = app.messages[i];
        if !first_m { out.push(','); }
        first_m = false;
        let k = match m.kind {
            UserPrompt => "user", ReasoningFold => "thinking", AssistantText => "assistant",
            ToolRow => "tool", ToolApproval => "approval", SetupHint => "hint", SystemNote => "system",
        };
        let b = app.txt(m.body);
        out.append("{\"id\":"); format(out, m.id);
        out.append(",\"session_id\":"); format(out, m.session_id);
        out.append(",\"kind\":"); json::format_string(out, k);
        out.append(",\"title\":"); json::format_string(out, app.txt(m.title));
        out.append(",\"body\":"); json::format_string(out, b[..min(b.len, 600)]);
        out.push('}');
    }
    out.append("]}\n");
}

fn companion_mobile_html() -> const u8[:] {
    "<!doctype html><html><head><meta charset='utf-8'><meta name='viewport' content='width=device-width,initial-scale=1'><title>Kwork Mobile Companion</title><style>body{font-family:-apple-system,system-ui,sans-serif;background:#121316;color:#eceef2;margin:0;padding:14px}h1{font-size:18px;margin:0 0 10px}.card{background:#1c1e24;border:1px solid #2b2f3a;border-radius:12px;padding:12px;margin-bottom:10px}.row{display:flex;justify-content:space-between;align-items:center;gap:8px}button{background:#2d6cdf;color:#fff;border:0;border-radius:8px;padding:7px 12px;font-weight:600}button.alt{background:#2d313d}button.bad{background:#c53b42}input,select{width:100%;box-sizing:border-box;background:#121316;color:#fff;border:1px solid #303543;border-radius:8px;padding:8px;margin-top:6px}.muted{color:#9aa1b2;font-size:12px}pre{white-space:pre-wrap;font-size:12px;background:#111216;padding:8px;border-radius:8px;overflow:auto}</style></head><body><h1>Kwork Mobile Companion</h1><div id='inbox'></div><div class='card'><b>Send Remote Prompt</b><select id='sid'></select><input id='prompt' placeholder='Message to Kar agent...'/><div class='row' style='margin-top:8px'><button onclick='sendMsg()'>Send</button><button class='bad' onclick='stopCur()'>Stop</button><button class='alt' onclick='refresh()'>Refresh</button></div></div><div id='msgs'></div><script>const T=new URLSearchParams(location.search).get('token')||'';async function api(p,o){const r=await fetch(p+(p.includes('?')?'&':'?')+'token='+encodeURIComponent(T),o||{});return r.json();}async function refresh(){const d=await api('/api/state');const ib=document.getElementById('inbox');ib.innerHTML=(d.approvals||[]).map(a=>`<div class='card'><b>Approval: ${a.title}</b><pre>${a.body}</pre><div class='row'><button onclick='act(${a.msg_id},true,false)'>Allow</button><button class='alt' onclick='act(${a.msg_id},true,true)'>Always</button><button class='bad' onclick='act(${a.msg_id},false,false)'>Deny</button></div></div>`).join('')+(d.inbox_count===0?\"<div class='card muted'>Inbox clear · \"+d.sessions.length+\" sessions</div>\":'');const sel=document.getElementById('sid');const prev=sel.value;sel.innerHTML=(d.sessions||[]).map(s=>`<option value='${s.id}'>[${s.status}] ${s.title} (${s.model})</option>`).join('');if(prev)sel.value=prev;document.getElementById('msgs').innerHTML=(d.recent_messages||[]).slice(-10).reverse().map(m=>`<div class='card'><div class='muted'>${m.kind} · session ${m.session_id}</div><pre>${m.body}</pre></div>`).join('');}async function act(id,allow,always){await api('/api/approve',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({msg_id:id,allow,always})});refresh();}async function sendMsg(){const sid=Number(document.getElementById('sid').value);const p=document.getElementById('prompt').value;if(!p)return;await api('/api/send',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({session_id:sid,prompt:p})});document.getElementById('prompt').value='';refresh();}async function stopCur(){const sid=Number(document.getElementById('sid').value);await api('/api/stop',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({session_id:sid})});refresh();}refresh();setInterval(refresh,3000);</script></body></html>"
}

fn companion_handle_http(app: AppState&, client: i64, req: const u8[:], now_ms: i64) {
    // Parse request line: METHOD TARGET HTTP/1.x
    var line_end: i64 = 0;
    while line_end < req.len && req[line_end] != '\r' && req[line_end] != '\n' { line_end++; }
    let rline = req[..line_end];
    var sp1: i64 = 0;
    while sp1 < rline.len && rline[sp1] != ' ' { sp1++; }
    let method = rline[..sp1];
    var sp2 = sp1 + 1;
    while sp2 < rline.len && rline[sp2] != ' ' { sp2++; }
    let target = if sp1 + 1 < rline.len { rline[sp1 + 1..sp2] } else { "" };

    // Extract path without query
    var qpos = target.len;
    for i in target.len { if target[i] == '?' { qpos = i; break; } }
    let path = target[..qpos];

    // Public loopback status check (100% compatible with existing providers_git_test.k!)
    if str_eq(method, "GET") && str_eq(path, "/status") {
        var body: u8[>..] = [];
        body.append("{\"app\":\"Kwork\",\"version\":\"0.3.0\",\"engine\":\"kar-pure-k\",\"projects\":");
        format(body, app.projects.len);
        body.append(",\"worktrees\":"); format(body, app.worktrees.len);
        body.append(",\"sessions\":"); format(body, app.sessions.len);
        body.append(",\"kar_chats\":"); format(body, app.kar_total_chats);
        body.append(",\"pty_running\":"); body.append(if live_terminal_count(app) > 0 { "true" } else { "false" });
        body.append(",\"terminals\":"); format(body, live_terminal_count(app));
        body.append(",\"inbox\":"); format(body, attention_inbox_count(app));
        body.append(",\"mobile_auth\":true}\n");
        companion_http_reply(client, "200 OK", "application/json", body);
        return;
    }

    // All remote companion UI and control endpoints require the 128-bit pairing token
    if !companion_req_authorized(app, req, target) {
        companion_http_reply(client, "401 Unauthorized", "application/json", "{\"error\":\"unauthorized: valid pairing token required\"}\n");
        return;
    }

    if str_eq(method, "GET") && (str_eq(path, "/") || str_eq(path, "/app")) {
        companion_http_reply(client, "200 OK", "text/html; charset=utf-8", companion_mobile_html());
        return;
    }

    if str_eq(method, "GET") && str_eq(path, "/api/state") {
        var body: u8[>..] = [];
        companion_build_state_json(app, body);
        companion_http_reply(client, "200 OK", "application/json", body);
        return;
    }

    // Find HTTP body after \r\n\r\n
    var body_start: i64 = req.len;
    if req.len >= 4 {
        for i in 0..req.len - 3 {
            if req[i] == '\r' && req[i + 1] == '\n' && req[i + 2] == '\r' && req[i + 3] == '\n' {
                body_start = i + 4;
                break;
            }
        }
    }
    let req_body = if body_start < req.len { req[body_start..] } else { "" };
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, _ = json::parse(req_body, nodes, decoded);

    if str_eq(method, "POST") && str_eq(path, "/api/approve") {
        let mid, ok_m = json::as_i64(json::member(root, "msg_id"));
        let allow, _ = json::as_bool(json::member(root, "allow"));
        let always, _ = json::as_bool(json::member(root, "always"));
        var handled = false;
        if ok_m && mid > 0 {
            if agent_loop_handle_approval(app, mid, allow, always, now_ms) {
                handled = true;
            } else {
                let act = if !allow { ACT_REJECT_MSG_BASE + mid }
                    else if always { ACT_APPROVE_ALWAYS_BASE + mid }
                    else { ACT_APPROVE_MSG_BASE + mid };
                handled = handle_action(app, act, now_ms);
            }
        }
        companion_http_reply(client, "200 OK", "application/json",
            if handled { "{\"ok\":true}\n" } else { "{\"ok\":false,\"error\":\"approval not found\"}\n" });
        return;
    }

    if str_eq(method, "POST") && str_eq(path, "/api/send") {
        let sid, ok_s = json::as_i64(json::member(root, "session_id"));
        let prompt = kar_json_field(root, "prompt");
        var ok = false;
        if ok_s && prompt.len > 0 {
            let si = find_session_idx(app, sid);
            if si >= 0 {
                let wi = find_worktree_idx(app, app.sessions[si].worktree_id);
                let dir = if wi >= 0 { str(app.txt(app.worktrees[wi].path)) } else { str(active_worktree_dir(app)) };
                app.messages.push(ChatMsg {
                    id: alloc_id(app), session_id: sid, kar_turn: 0, kind: MsgKind.UserPrompt,
                    provider: app.sessions[si].provider, title: arena_empty(),
                    body: app.put_txt(prompt), meta: app.put_txt("mobile"), timestamp: app.put_txt("now"), expanded: true, ..
                });
                ok = try_handle_slash_tool(app, sid, prompt, dir, now_ms) || run_assistant_turn(app, sid, prompt, dir, now_ms);
            }
        }
        companion_http_reply(client, "200 OK", "application/json",
            if ok { "{\"ok\":true}\n" } else { "{\"ok\":false}\n" });
        return;
    }

    if str_eq(method, "POST") && str_eq(path, "/api/stop") {
        let sid, ok_s = json::as_i64(json::member(root, "session_id"));
        if ok_s && sid > 0 {
            stop_live_ai_stream(app, sid, now_ms);
            agent_loop_clear(app, sid);
            companion_http_reply(client, "200 OK", "application/json", "{\"ok\":true}\n");
            return;
        }
        companion_http_reply(client, "400 Bad Request", "application/json", "{\"ok\":false}\n");
        return;
    }

    companion_http_reply(client, "404 Not Found", "application/json", "{\"error\":\"not found\"}\n");
}
