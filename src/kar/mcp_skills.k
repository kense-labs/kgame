namespace kwrok;
import os;
import json;
import std;
import kgpui;

// Pure-K MCP (Model Context Protocol, stdio & HTTP JSON-RPC 2.0) and SKILL.md discovery engine.
// Scans project & global skills directories safely without leaving workspace/home boundaries,
// and loads `~/.kwrok/mcp.json` + `<worktree>/.kwrok/mcp.json` server definitions.

let SKILL_MAX_COUNT: i64 = 64;
// Includes frontmatter and examples. Only the first 32 KiB of a selected body enters the prompt.
let SKILL_MAX_BYTES: i64 = 96 * 1024;
let MCP_MAX_SERVERS: i64 = 24;
let MCP_MAX_TOOLS: i64 = 128;

struct SkillEntry {
    name: Span,
    desc: Span,
    path: Span,
    scope: i64 = 0, // 0=project, 1=global
    enabled: bool = true,
    from_market:bool=false,
}

struct McpServerCfg {
    name: Span,
    transport: i64 = 0, // 0=stdio, 1=http
    command: Span,
    args_json: Span,    // JSON array string of argv args
    url: Span,
    headers_json: Span, // JSON object string of HTTP headers
    enabled: bool = true,
    // The preference may further restrict a server but never override
    // disabled:true in its global or project configuration.
    configured: bool = true,
    scope: i64 = 0,
    preference: Span = Span {0,0},
    connected: bool = false,
    tool_count: i64 = 0,
    last_error: Span,
}

struct McpToolInfo {
    server_idx: i64 = -1,
    server_name: Span,
    name: Span,
    desc: Span,
    schema_json: Span,
}

// Only the selected tree is visible to the UI. Park the other trees' existing
// spans, preserving server order (tool.server_idx is local to that registry).
struct ParkedIntegration<T> { tree:i64, item:T }

fn exchange_integrations<T>(live:T[>..<]&,parked:ParkedIntegration<T>[>..<]&,leave:i64,enter:i64) {
    if leave>=0 {
        for item in live { parked.push(ParkedIntegration<T> {leave,item}); }
    }
    live.clear();
    var keep=0;
    for i in parked.len {
        let row=parked[i];
        if row.tree==enter { live.push(row.item); }
        else {
            if keep!=i { parked[keep]=row; }
            keep++;
        }
    }
    while parked.len>keep { let _=parked.pop(); }
}

let INTEGRATIONS_UNAVAILABLE:i64= -2;

// Restoring a cached binding never touches disk or parses configuration.
fn bind_integration_cache(app:AppState&,tree:i64) {
    let previous=app.integration_tree;
    let enter=if tree>=0 && find_worktree_idx(app,tree)<0 { INTEGRATIONS_UNAVAILABLE } else { tree };
    if previous==enter { return; }
    let leave=if find_worktree_idx(app,previous)>=0 { previous } else { -1 };
    exchange_integrations(app.skills,app.parked_skills,leave,enter);
    exchange_integrations(app.mcp_servers,app.parked_servers,leave,enter);
    exchange_integrations(app.mcp_tools,app.parked_tools,leave,enter);
    app.integration_tree=enter;
}

fn select_integrations(app:AppState&,tree:i64,refresh:bool=false) {
    if app.integration_tree==tree && !refresh { return; }
    bind_integration_cache(app,tree);
    let wi=find_worktree_idx(app,tree);
    if wi<0 { return; }
    let path=app.worktrees[wi].path;
    let dir=str(app.txt(path));
    let same=dir.len>0 && str_eq(dir,app.txt(app.worktrees[wi].integration_path));
    if same && !refresh { return; }
    if dir.len==0 || !is_dir(dir) {
        app.skills.clear();
        app.mcp_servers.clear();
        app.mcp_tools.clear();
        app.worktrees[wi].integration_path=arena_empty();
        return;
    }
    // Do not silently change what a pending approval or tool name will call.
    if same {
        for s in app.sessions {
            if s.worktree_id==tree && session_running(app,s.id) { return; }
        }
    }
    discover_skills(app,dir);
    // Switching trees only reads configuration. Never start a server or send
    // an HTTP request here. A changed command/endpoint invalidates its tools.
    load_mcp_configs(app,dir,same);
    app.worktrees[wi].integration_path=path;
}

// A background agent may be resumed while a different workspace is visible.
// Bind only during synchronous request construction or tool execution. A stale
// session or mismatched directory gets an empty registry, never the front one.
fn enter_turn_integrations(app:AppState&,sid:i64,dir:const u8[:]) -> i64 {
    let si=find_session_idx(app,sid);
    let tree=if si>=0 { app.sessions[si].worktree_id } else { app.active_worktree_id };
    let wi=find_worktree_idx(app,tree);
    if app.integration_tree== -1 && find_worktree_idx(app,app.active_worktree_id)>=0 {
        app.integration_tree=app.active_worktree_id;
    }
    let previous=app.integration_tree;
    if (si<0 && app.sessions.len>0) || wi<0 || dir.len==0 || !same_directory(app.txt(app.worktrees[wi].path),dir) || !is_dir(dir) {
        bind_integration_cache(app,INTEGRATIONS_UNAVAILABLE);
    } else { select_integrations(app,tree); }
    previous
}

fn forget_integrations(app:AppState&,tree:i64) {
    let previous=app.integration_tree;
    if previous!=tree { bind_integration_cache(app,tree); }
    app.skills.clear();
    app.mcp_servers.clear();
    app.mcp_tools.clear();
    app.integration_tree= -1;
    if previous!=tree { bind_integration_cache(app,previous); }
}

fn kar_trim_quotes(s: const u8[:]) -> const u8[:] {
    let t = trim_slice(s);
    if t.len >= 2 && ((t[0] == '"' && t[t.len - 1] == '"') || (t[0] == '\'' && t[t.len - 1] == '\'')) {
        return t[1..t.len - 1];
    }
    t
}

fn parse_skill_frontmatter(raw: const u8[:], fallback_name: const u8[:],
                           out_name: u8[>..]&, out_desc: u8[>..]&) {
    out_name.clear();
    out_desc.clear();
    var body_start: i64 = 0;
    if str_starts_with(raw, "---\n") || str_starts_with(raw, "---\r\n") {
        var pos: i64 = if raw[3] == '\r' { 5 } else { 4 };
        var line_start = pos;
        while pos <= raw.len {
            if pos == raw.len || raw[pos] == '\n' {
                var line = raw[line_start..pos];
                if line.len > 0 && line[line.len - 1] == '\r' { line = line[..line.len - 1]; }
                if str_eq(trim_slice(line), "---") {
                    body_start = if pos < raw.len { pos + 1 } else { pos };
                    break;
                }
                let t = trim_slice(line);
                if str_starts_with(t, "name:") && out_name.len == 0 {
                    out_name.append(kar_trim_quotes(t[5..]));
                } else if str_starts_with(t, "description:") && out_desc.len == 0 {
                    out_desc.append(kar_trim_quotes(t[12..]));
                }
                line_start = pos + 1;
            }
            pos++;
        }
    }
    if out_name.len == 0 { out_name.append(fallback_name); }
    if out_desc.len == 0 {
        var pos = body_start;
        var line_start = pos;
        while pos <= raw.len {
            if pos == raw.len || raw[pos] == '\n' {
                var line = trim_slice(raw[line_start..pos]);
                if line.len > 0 && line[0] != '#' {
                    let take = min(line.len, 180);
                    out_desc.append(line[..take]);
                    break;
                }
                line_start = pos + 1;
            }
            pos++;
        }
    }
}

fn integration_disabled(app:AppState&,key:const u8[:]) -> i64 {
    for i in app.disabled_integrations.len {
        if str_eq(app.txt(app.disabled_integrations[i]),key) { return i; }
    }
    -1
}

fn scan_skills_root(app: AppState&, root_dir: const u8[:], scope: i64,previous:const SkillEntry[:]=[]) {
    if root_dir.len == 0 || !is_dir(root_dir) { return; }
    var entries: u8[>..] = [];
    if !list_dir(root_dir, entries) { return; }
    var start: i64 = 0;
    for i in 0..entries.len + 1 {
        if i == entries.len || entries[i] == '\n' {
            let entry = trim_slice(entries[start..i]);
            start = i + 1;
            if entry.len == 0 || entry[0] == '.' || app.skills.len >= SKILL_MAX_COUNT { continue; }
            let sub = str(root_dir, "/", entry);
            if !is_dir(sub) { continue; }
            let skill_file = str(sub, "/SKILL.md");
            if stat_kind(skill_file, false) != 1 || stat_size(skill_file, false) > SKILL_MAX_BYTES { continue; }
            var raw: u8[>..] = [];
            if !read_file(skill_file, raw) || raw.len == 0 || !kgpui::valid_utf8(raw) { continue; }
            var name: u8[>..] = [];
            var desc: u8[>..] = [];
            parse_skill_frontmatter(raw, entry, name, desc);
            if name.len == 0 { continue; }
            var dup = false;
            for existing in app.skills {
                if str_eq(app.txt(existing.name), name) { dup = true; break; }
            }
            if dup { continue; }
            let managed=scope==1 && str_eq(entry,name) && market_receipt_matches(sub,name,raw);
            // Revisit unchanged packages without growing the app's text arena.
            var reused=false;
            for old in previous {
                if old.scope==scope && app.txt(old.path)==skill_file && app.txt(old.name)==name && app.txt(old.desc)==desc {
                    var unchanged=old;
                    unchanged.from_market=managed;
                    app.skills.push(unchanged);
                    reused=true;
                    break;
                }
            }
            if reused { continue; }
            app.skills.push(SkillEntry {
                name: app.put_txt(name),
                desc: app.put_txt(desc),
                path: app.put_txt(skill_file),
                scope: scope,
                enabled: integration_disabled(app,skill_file)<0,
                from_market:managed,
            });
        }
    }
}

fn discover_skills(app: AppState&, cwd_path: const u8[:]) {
    var previous:SkillEntry[>..<]=[];
    for sk in app.skills { previous.push(sk); }
    app.skills.clear();
    if cwd_path.len > 0 && is_dir(cwd_path) {
        scan_skills_root(app, str(cwd_path, "/.kwrok/skills"), 0,previous);
        scan_skills_root(app, str(cwd_path, "/.agents/skills"), 0,previous);
        scan_skills_root(app, str(cwd_path, "/.claude/skills"), 0,previous);
    }
    var home: u8[>..] = [];
    if env("HOME", home) && home.len > 0 {
        scan_skills_root(app, str(home, "/.kwrok/skills"), 1,previous);
        scan_skills_root(app, str(home, "/.agents/skills"), 1,previous);
    }
}

fn read_skill_body(app: AppState&, name: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    for s in app.skills {
        if !s.enabled || !str_eq(app.txt(s.name), name) { continue; }
        let path = app.txt(s.path);
        if stat_kind(path, false) != 1 || stat_size(path, false) > SKILL_MAX_BYTES { return false; }
        var raw: u8[>..] = [];
        if !read_file(path, raw) || !kgpui::valid_utf8(raw) { return false; }
        var body: const u8[:] = raw[..];
        if str_starts_with(body, "---\n") || str_starts_with(body, "---\r\n") {
            var pos: i64 = if body[3] == '\r' { 5 } else { 4 };
            while pos < body.len {
                var end = pos;
                while end < body.len && body[end] != '\n' { end++; }
                if str_eq(trim_slice(body[pos..end]), "---") {
                    pos = if end < body.len { end + 1 } else { end };
                    while pos < body.len && (body[pos] == '\n' || body[pos] == '\r') { pos++; }
                    body = body[pos..];
                    break;
                }
                pos = end + 1;
            }
        }
        var cap = min(body.len, 32768);
        while cap>0 && cap<body.len && (body[cap]&192)==128 { cap--; }
        out.append(body[..cap]);
        return true;
    }
    false
}

fn append_skills_prompt(app: AppState&, out: u8[>..]&) {
    var count: i64 = 0;
    for s in app.skills { if s.enabled { count++; } }
    if count == 0 { return; }
    out.append("\n\nAvailable skills (call tool `load_skill` with the skill name to read full instructions):\n");
    for s in app.skills {
        if !s.enabled { continue; }
        out.append("- ");
        out.append(app.txt(s.name));
        let d = app.txt(s.desc);
        if d.len > 0 { out.append(": "); out.append(d); }
        out.push('\n');
    }
}

// --- MCP Config Loading & JSON-RPC 2.0 Client (stdio + HTTP) ---

recursive fn json_serialize_node(n: json::Node?, out: u8[>..]&) {
    guard n else { out.append("null"); return; }
    match n.val {
        Null => out.append("null"),
        Bool b => json::format_bool(out, b.v),
        Int iv => json::format_int(out, iv.v),
        Num nv => out.append(str(nv.v)),
        Str sv => json::format_string(out, sv.s),
        Arr _ => {
            out.push('[');
            var c = n.first;
            var first = true;
            while c {
                if !first { out.push(','); }
                first = false;
                json_serialize_node(c, out);
                c .= c.next;
            }
            out.push(']');
        },
        Obj _ => {
            out.push('{');
            var c = n.first;
            var first = true;
            while c {
                if !first { out.push(','); }
                first = false;
                json::format_string(out, c.key);
                out.push(':');
                json_serialize_node(c, out);
                c .= c.next;
            }
            out.push('}');
        },
    }
}

fn read_mcp_file(path:const u8[:],raw:u8[>..]&) {
    if stat_kind(path, false) != 1 || stat_size(path, false) > 262144 { return; }
    if !read_file(path,raw) || !kgpui::valid_utf8(raw) { raw.clear(); }
}

fn parse_mcp_file(app:AppState&,raw:const u8[:],source:const u8[:],scope:i64) {
    if raw.len==0 { return; }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(raw, nodes, decoded);
    if err.len > 0 { return; }
    let servers = json::member(root, "mcpServers");
    guard servers else { return; }
    var c = servers.first;
    while c && app.mcp_servers.len < MCP_MAX_SERVERS {
        let name = c.key;
        if name.len > 0 {
            let cmd = kar_json_field(c, "command");
            let url = kar_json_field(c, "url");
            let disabled, has_dis = json::as_bool(json::member(c, "disabled"));
            let enabled = if has_dis { !disabled } else { true };
            var args_buf: u8[>..] = [];
            let args_node = json::member(c, "args");
            if args_node { json_serialize_node(args_node, args_buf); }
            else { args_buf.append("[]"); }
            var hdr_buf: u8[>..] = [];
            let hdr_node = json::member(c, "headers");
            if hdr_node { json_serialize_node(hdr_node, hdr_buf); }
            else { hdr_buf.append("{}"); }
            let transport: i64 = if url.len > 0 && cmd.len == 0 { 1 } else { 0 };
            if cmd.len > 0 || url.len > 0 {
                var idx: i64 = -1;
                for j in app.mcp_servers.len {
                    if str_eq(app.txt(app.mcp_servers[j].name), name) { idx = j; break; }
                }
                // The name alone can collide with a different server in another tree.
                let key=str("mcp:",name.len,":",name,":",source);
                let entry = McpServerCfg {
                    name: app.put_txt(name),
                    transport: transport,
                    command: app.put_txt(cmd),
                    args_json: app.put_txt(args_buf),
                    url: app.put_txt(url),
                    headers_json: app.put_txt(hdr_buf),
                    enabled: enabled && integration_disabled(app,key)<0,
                    configured: enabled,
                    scope: scope,
                    preference: app.put_txt(key),
                    ..
                };
                if idx >= 0 { app.mcp_servers[idx] = entry; }
                else { app.mcp_servers.push(entry); }
            }
        }
        c .= c.next;
    }
}

fn load_mcp_configs(app: AppState&, cwd_path: const u8[:],reuse:bool=false) {
    var global_bytes:u8[>..]=[];
    var project:u8[>..]=[];
    let user_path=str(config_dir_path(),"/mcp.json");
    let project_path=str(cwd_path,"/.kwrok/mcp.json");
    read_mcp_file(user_path,global_bytes);
    if cwd_path.len > 0 && is_dir(cwd_path) {
        read_mcp_file(project_path,project);
    }
    let wi=find_worktree_idx(app,app.integration_tree);
    if wi>=0 {
        let stamp=hash_mix(hash(global_bytes)) ^ hash(project);
        if reuse && stamp==app.worktrees[wi].mcp_stamp { return; }
        app.worktrees[wi].mcp_stamp=stamp;
    }
    app.mcp_servers.clear();
    app.mcp_tools.clear();
    parse_mcp_file(app,global_bytes,user_path,1);
    parse_mcp_file(app,project,project_path,0);
}

fn mcp_parse_jsonrpc_line(raw: const u8[:], target_id: i64, out_result: u8[>..]&, out_err: u8[>..]&) -> bool {
    var start: i64 = 0;
    for i in 0..raw.len + 1 {
        if i == raw.len || raw[i] == '\n' {
            var line = trim_slice(raw[start..i]);
            start = i + 1;
            if str_starts_with(line, "data:") { line = trim_slice(line[5..]); }
            if line.len < 2 || line[0] != '{' { continue; }
            var nodes: json::Node[>..] = [];
            var decoded: u8[>..] = [];
            let root, err = json::parse(line, nodes, decoded);
            if err.len > 0 { continue; }
            let rid, has_id = json::as_i64(json::member(root, "id"));
            if !has_id || rid != target_id { continue; }
            let err_obj = json::member(root, "error");
            if err_obj {
                let em = kar_json_field(err_obj, "message");
                out_err.clear();
                out_err.append(if em.len > 0 { em } else { "MCP JSON-RPC error" });
                return true;
            }
            let res = json::member(root, "result");
            if res {
                out_result.clear();
                json_serialize_node(res, out_result);
                return true;
            }
        }
    }
    false
}

fn mcp_stdio_rpc(cmd: const u8[:], args_json: const u8[:], cwd_path: const u8[:],
                 method: const u8[:], params_json: const u8[:],
                 out_result: u8[>..]&, out_err: u8[>..]&, timeout_ms: i64 = 8000) -> bool {
    out_result.clear();
    out_err.clear();
    if cmd.len == 0 { out_err.append("empty MCP command"); return false; }
    var resolved = str(cmd);
    if cmd[0] != '/' {
        var found: u8[>..] = [];
        if find_tool_in_path(cmd, found) { resolved.clear(); resolved.append(found); }
    }
    var argv: u8[>..] = [];
    argv_push(argv, resolved);
    if args_json.len > 2 {
        var nodes: json::Node[>..] = [];
        var decoded: u8[>..] = [];
        let root, err = json::parse(args_json, nodes, decoded);
        if err.len == 0 && root {
            var c = root.first;
            while c {
                let a, ok = json::as_string(c);
                if ok { argv_push(argv, a); }
                c .= c.next;
            }
        }
    }
    argv_finish(argv);

    var stdin_buf: u8[>..] = [];
    stdin_buf.append("{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\",\"params\":{\"protocolVersion\":\"2024-11-05\",\"capabilities\":{},\"clientInfo\":{\"name\":\"kwork-kar\",\"version\":\"0.3.2\"}}}\n");
    stdin_buf.append("{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}\n");
    stdin_buf.append("{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":");
    json::format_string(stdin_buf, method);
    stdin_buf.append(",\"params\":");
    stdin_buf.append(if params_json.len > 0 { params_json } else { "{}" });
    stdin_buf.append("}\n");

    let pid = proc_spawn_ex(argv, cwd_path, "", true, stdin_buf, true, true);
    if pid < 0 { out_err.append("failed to spawn MCP stdio process"); return false; }

    var out: u8[>..] = [];
    var err_buf: u8[>..] = [];
    let deadline = clock_ns() + timeout_ms * 1000000;
    var out_eof = false;
    var err_eof = false;
    var matched = false;
    while clock_ns() < deadline {
        let flags = proc_poll(pid, 20);
        if flags > 0 {
            if (flags & 1) != 0 {
                let n = proc_read_out(pid, out, 32768);
                if n <= 0 { out_eof = true; }
                else if mcp_parse_jsonrpc_line(out, 2, out_result, out_err) {
                    matched = true;
                    break;
                }
            }
            if (flags & 2) != 0 {
                let n = proc_read_err(pid, err_buf, 8192);
                if n <= 0 { err_eof = true; }
            }
            if out_eof && err_eof { break; }
        }
    }
    if !matched { let _ = proc_kill(pid, 15); }
    let _ = proc_wait(pid);
    proc_close(pid);
    if !matched {
        if !mcp_parse_jsonrpc_line(out, 2, out_result, out_err) {
            if err_buf.len > 0 { out_err.append(trim_slice(err_buf)); }
            else { out_err.append("MCP stdio timeout or no id=2 response"); }
            return false;
        }
    }
    out_err.len == 0
}

fn mcp_http_rpc(url: const u8[:], headers_json: const u8[:], method: const u8[:],
                params_json: const u8[:], out_result: u8[>..]&, out_err: u8[>..]&) -> bool {
    out_result.clear();
    out_err.clear();
    if !web_http(url) { out_err.append("invalid MCP HTTP URL"); return false; }
    var tmp: u8[>..] = [];
    if !temp_dir(tmp) || tmp.len == 0 { tmp.append("/tmp"); }
    let stamp = time_ns();
    let req_path = str(tmp, "/kwork-mcp-req-", getpid(), "-", stamp, ".json");
    let cfg_path = str(tmp, "/kwork-mcp-cfg-", getpid(), "-", stamp, ".curl");
    defer {
        let _ = delete_file(req_path);
        let _ = delete_file(cfg_path);
    }

    var body: u8[>..] = [];
    body.append("{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":");
    json::format_string(body, method);
    body.append(",\"params\":");
    body.append(if params_json.len > 0 { params_json } else { "{}" });
    body.push('}');
    if !write_file_atomic(req_path, body) || !chmod(req_path, 384) {
        out_err.append("failed to write MCP request body");
        return false;
    }

    var cfg: u8[>..] = [];
    cfg.append("header = \"Expect:\"\n");
    cfg.append("url = "); json::format_string(cfg, url); cfg.push('\n');
    cfg.append("header = \"content-type: application/json\"\n");
    cfg.append("header = \"accept: application/json, text/event-stream\"\n");
    if headers_json.len > 2 {
        var nodes: json::Node[>..] = [];
        var decoded: u8[>..] = [];
        let root, err = json::parse(headers_json, nodes, decoded);
        if err.len == 0 && root {
            var c = root.first;
            while c {
                let v, ok = json::as_string(c);
                if ok && c.key.len > 0 {
                    cfg.append("header = ");
                    json::format_string(cfg, str(c.key, ": ", v));
                    cfg.push('\n');
                }
                c .= c.next;
            }
        }
    }
    cfg.append("data-binary = "); json::format_string(cfg, str("@", req_path)); cfg.push('\n');
    if !write_file_atomic(cfg_path, cfg) || !chmod(cfg_path, 384) {
        out_err.append("failed to write MCP curl config");
        return false;
    }

    var out: u8[>..] = [];
    var err_buf: u8[>..] = [];
    let code = run_cmd_sync(["/usr/bin/curl", "-sS", "-q", "--max-time", "12", "-K", cfg_path], "", out, err_buf, 14000);
    if code != 0 {
        out_err.append(if err_buf.len > 0 { trim_slice(err_buf) } else { "MCP HTTP request failed" });
        return false;
    }
    if !mcp_parse_jsonrpc_line(out, 2, out_result, out_err) {
        out_err.append("MCP HTTP response missing JSON-RPC result");
        return false;
    }
    out_err.len == 0
}

fn mcp_refresh_server_tools(app: AppState&, server_idx: i64, cwd_path: const u8[:]) -> bool {
    if server_idx < 0 || server_idx >= app.mcp_servers.len { return false; }
    let srv = app.mcp_servers[server_idx];
    if !srv.enabled { return false; }
    var res: u8[>..] = [];
    var err: u8[>..] = [];
    let ok = if srv.transport == 1 {
        mcp_http_rpc(app.txt(srv.url), app.txt(srv.headers_json), "tools/list", "{}", res, err)
    } else {
        mcp_stdio_rpc(app.txt(srv.command), app.txt(srv.args_json), cwd_path, "tools/list", "{}", res, err)
    };
    // Remove old tools for this server
    var keep: McpToolInfo[>..<] = [];
    for t in app.mcp_tools {
        if t.server_idx != server_idx { keep.push(t); }
    }
    app.mcp_tools.clear();
    for t in keep { app.mcp_tools.push(t); }

    if !ok {
        app.mcp_servers[server_idx].connected = false;
        app.mcp_servers[server_idx].tool_count = 0;
        app.mcp_servers[server_idx].last_error = app.put_txt(err);
        return false;
    }

    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, jerr = json::parse(res, nodes, decoded);
    if jerr.len > 0 {
        app.mcp_servers[server_idx].connected = false;
        app.mcp_servers[server_idx].last_error = app.put_txt("invalid tools/list JSON");
        return false;
    }
    let tools = json::member(root, "tools");
    var added: i64 = 0;
    if tools {
        var c = tools.first;
        while c && app.mcp_tools.len < MCP_MAX_TOOLS {
            let tname = kar_json_field(c, "name");
            let tdesc = kar_json_field(c, "description");
            var schema_buf: u8[>..] = [];
            let sch = json::member(c, "inputSchema");
            if sch { json_serialize_node(sch, schema_buf); }
            else { schema_buf.append("{\"type\":\"object\",\"properties\":{}}"); }
            if tname.len > 0 {
                app.mcp_tools.push(McpToolInfo {
                    server_idx: server_idx,
                    server_name: srv.name,
                    name: app.put_txt(tname),
                    desc: app.put_txt(tdesc),
                    schema_json: app.put_txt(schema_buf),
                });
                added++;
            }
            c .= c.next;
        }
    }
    app.mcp_servers[server_idx].connected = true;
    app.mcp_servers[server_idx].tool_count = added;
    app.mcp_servers[server_idx].last_error = arena_empty();
    true
}

fn mcp_call_tool(app: AppState&, server_name: const u8[:], tool_name: const u8[:],
                 args_json: const u8[:], cwd_path: const u8[:], out_text: u8[>..]&) -> bool {
    out_text.clear();
    var idx: i64 = -1;
    for i in app.mcp_servers.len {
        if str_eq(app.txt(app.mcp_servers[i].name), server_name) { idx = i; break; }
    }
    if idx < 0 || !app.mcp_servers[idx].enabled {
        out_text.append(str("MCP server not found or disabled: ", server_name));
        return false;
    }
    var params: u8[>..] = [];
    params.append("{\"name\":");
    json::format_string(params, tool_name);
    params.append(",\"arguments\":");
    let clean_args = trim_slice(args_json);
    params.append(if clean_args.len > 0 && clean_args[0] == '{' { clean_args } else { "{}" });
    params.push('}');

    var res: u8[>..] = [];
    var err: u8[>..] = [];
    let srv = app.mcp_servers[idx];
    let ok = if srv.transport == 1 {
        mcp_http_rpc(app.txt(srv.url), app.txt(srv.headers_json), "tools/call", params, res, err)
    } else {
        mcp_stdio_rpc(app.txt(srv.command), app.txt(srv.args_json), cwd_path, "tools/call", params, res, err)
    };
    if !ok {
        out_text.append(if err.len > 0 { err } else { "MCP tool call failed" });
        return false;
    }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, jerr = json::parse(res, nodes, decoded);
    if jerr.len == 0 && root {
        let is_err, has_err = json::as_bool(json::member(root, "isError"));
        let content = json::member(root, "content");
        if content {
            var c = content.first;
            while c {
                let tx = kar_json_field(c, "text");
                if tx.len > 0 {
                    if out_text.len > 0 { out_text.push('\n'); }
                    out_text.append(tx);
                }
                c .= c.next;
            }
        }
        if out_text.len == 0 { out_text.append(res); }
        return !(has_err && is_err);
    }
    out_text.append(res);
    true
}
