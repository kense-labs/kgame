namespace kwrok;
import os;
import json;
import std;
import kgpui;

// Pure-K Extensible Generic CLI & ACP Adapter Registry:
// - Built-in adapters for Claude Code, Codex, Grok Build, Gemini CLI,
//   OpenCode, Cursor CLI, Aider, Copilot, Qwen, Pi and Kilo. Custom adapters can also use ACP.
// - Loads user-defined custom adapters from `~/.kwrok/cli_adapters.json`
// - Discovers installed CLIs in PATH, builds invocation argv safely, parses uniform streaming output,
//   and scans external CLI local transcript directories for resumable sessions.

enum CliProtocol { ClaudeStreamJson, CodexJsonl, GeminiJson, OpenCodeJson, AcpJsonRpc, PlainText, GrokMessagesJson }

struct CliAdapter {
    id: Span,
    name: Span,
    binary: Span,
    resolved_path: Span,
    protocol: CliProtocol = CliProtocol.PlainText,
    args_template: Span, // space-separated flags; `{model}`, `{prompt}`, `{thread}` substituted
    resume_flag: Span,
    session_dir: Span,   // optional external transcript directory relative to HOME
    available: bool = false,
    custom: bool = false,
}

struct ExternalSessionRef {
    adapter_id: Span,
    session_id: Span,
    path: Span,
    preview: Span,
    mtime: i64 = 0,
}

fn cli_protocol_name(p: CliProtocol) -> const u8[:] {
    match p {
        ClaudeStreamJson => "claude-stream-json",
        CodexJsonl => "codex-jsonl",
        GrokMessagesJson => "grok-streaming-messages-json",
        GeminiJson => "gemini-json",
        OpenCodeJson => "opencode-json",
        AcpJsonRpc => "acp-jsonrpc",
        PlainText => "plain-text",
    }
}

fn cli_parse_protocol(s: const u8[:]) -> CliProtocol {
    if str_eq(s, "claude-stream-json") { return CliProtocol.ClaudeStreamJson; }
    if str_eq(s, "codex-jsonl") { return CliProtocol.CodexJsonl; }
    if str_eq(s, "grok-streaming-messages-json") { return CliProtocol.GrokMessagesJson; }
    if str_eq(s, "gemini-json") { return CliProtocol.GeminiJson; }
    if str_eq(s, "opencode-json") { return CliProtocol.OpenCodeJson; }
    if str_eq(s, "acp-jsonrpc") { return CliProtocol.AcpJsonRpc; }
    CliProtocol.PlainText
}

fn cli_adapter_backend(proto:CliProtocol) -> i64 {
    if proto==CliProtocol.ClaudeStreamJson { return 6; }
    if proto==CliProtocol.CodexJsonl { return 7; }
    if proto==CliProtocol.GrokMessagesJson { return GROK_BACKEND; }
    -1
}

fn register_builtin_cli_adapters(app: AppState&) {
    app.cli_adapters.clear();
    let specs = [
        ["claude", "Claude Code CLI", "claude", "claude-stream-json", "-p --output-format stream-json --verbose --model {model}", "--resume", ".claude/projects"],
        ["codex", "Codex CLI", "codex", "codex-jsonl", "exec --model {model} --json", "resume", ".codex/sessions"],
        ["grok", "Grok Build CLI", "grok", "grok-streaming-messages-json", "--output-format streaming-messages-json --prompt-file", "--resume", ""],
        ["gemini", "Gemini CLI", "gemini", "gemini-json", "-p {prompt} --output-format stream-json -m {model}", "--resume", ".gemini/tmp"],
        ["opencode", "OpenCode CLI", "opencode", "opencode-json", "run --format json --model {model}", "--session", ".local/share/opencode"],
        ["cursor", "Cursor Agent CLI", "cursor-agent", "plain-text", "-p {prompt} --model {model}", "--resume", ".cursor"],
        ["aider", "Aider CLI", "aider", "plain-text", "--no-auto-commits --message {prompt} --model {model}", "", ""],
        ["copilot", "GitHub Copilot CLI", "copilot", "plain-text", "-p {prompt} --model {model}", "", ""],
        ["qwen", "Qwen Code", "qwen", "plain-text", "-p {prompt} --model {model}", "", ""],
        ["pi", "Pi", "pi", "plain-text", "-p {prompt} --model {model}", "", ""],
        ["kilo", "Kilo CLI", "kilo", "plain-text", "run --model {model}", "", ""],
    ];
    for sp in specs {
        var found: u8[>..] = [];
        let proto=cli_parse_protocol(sp[3]);
        let backend=cli_adapter_backend(proto);
        let ok=if backend>=0 { provider_cli_find(backend,found) }
            else { adapter_find(sp[2],found) };
        app.cli_adapters.push(CliAdapter {
            id: app.put_txt(sp[0]),
            name: app.put_txt(sp[1]),
            binary: app.put_txt(sp[2]),
            resolved_path: app.put_txt(found),
            protocol: proto,
            args_template: app.put_txt(sp[4]),
            resume_flag: app.put_txt(sp[5]),
            session_dir: app.put_txt(sp[6]),
            available: ok,
            custom: false,
        });
    }
}

fn load_cli_adapters(app: AppState&) {
    register_builtin_cli_adapters(app);
    let path = kwrok_projects_path_sibling("cli_adapters.json");
    if stat_kind(path, false) != 1 || stat_size(path, false) > 262144 { return; }
    var raw: u8[>..] = [];
    if !read_file(path, raw) || !kgpui::valid_utf8(raw) { return; }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(raw, nodes, decoded);
    if err.len > 0 || !root { return; }
    let list = json::member(root, "adapters");
    let head = if list { list.first } else { root.first };
    var c = head;
    while c && app.cli_adapters.len < 32 {
        let id = kar_json_field(c, "id");
        let bin = kar_json_field(c, "binary");
        if id.len > 0 && bin.len > 0 {
            let name = kar_json_field(c, "name");
            let proto = cli_parse_protocol(kar_json_field(c, "protocol"));
            let tmpl = kar_json_field(c, "args_template");
            let rflag = kar_json_field(c, "resume_flag");
            let sdir = kar_json_field(c, "session_dir");
            var found: u8[>..] = [];
            let ok = if bin[0] == '/' {
                found.append(bin); provider_cli_executable(found)
            } else { find_tool_in_path(bin, found) && provider_cli_executable(found) };
            var idx: i64 = -1;
            for i in app.cli_adapters.len {
                if str_eq(app.txt(app.cli_adapters[i].id), id) { idx = i; break; }
            }
            let entry = CliAdapter {
                id: app.put_txt(id),
                name: app.put_txt(if name.len > 0 { name } else { id }),
                binary: app.put_txt(bin),
                resolved_path: app.put_txt(found),
                protocol: proto,
                args_template: app.put_txt(tmpl),
                resume_flag: app.put_txt(rflag),
                session_dir: app.put_txt(sdir),
                available: ok,
                custom: true,
            };
            if idx >= 0 { app.cli_adapters[idx] = entry; }
            else { app.cli_adapters.push(entry); }
        }
        c .= c.next;
    }
}

// Use the normal conversation parser across the complete stream. In particular
// a Messages result can replay all the assistant text or just its final block.
// Keep tool and reasoning rows private to the parser, outside the active chat.
fn cli_adapter_stream(backend:i64,bytes:const u8[:],answer:u8[>..]&,thread:u8[>..]&,error:u8[>..]&) -> bool {
    var isolated=AppState {..};
    var job=LiveAiStream {backend:backend,..};
    defer cleanup_stream(isolated,job);
    let _=process_stream_lines(isolated,job,bytes,0);
    if job.line_buf.len>0 { let _=process_stream_lines(isolated,job,"\n",0); }
    if job.failed || job.messages_cli.stream_open {
        if job.err_buf.len>0 { error.append(job.err_buf.data[..job.err_buf.len]); }
        else { error.append("CLI request failed"); }
        return true;
    }
    answer.append(job.answer.data[..job.answer.len]);
    thread.append(isolated.txt(job.thread_id));
    answer.len>0 || thread.len>0
}

// Parse one streaming output line from any supported CLI adapter protocol.
fn parse_cli_adapter_line(proto: CliProtocol, raw_line: const u8[:],
                          out_text: u8[>..]&, out_thread: u8[>..]&, out_err: u8[>..]&) -> bool {
    out_text.clear();
    out_thread.clear();
    out_err.clear();
    let trimmed = trim_slice(raw_line);
    if trimmed.len == 0 { return false; }

    let backend=cli_adapter_backend(proto);
    if backend>=0 { return cli_adapter_stream(backend,trimmed,out_text,out_thread,out_err); }
    if proto == CliProtocol.PlainText {
        out_text.append(raw_line);
        return true;
    }

    if trimmed[0] != '{' { return false; }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(trimmed, nodes, decoded);
    if err.len > 0 { return false; }

    if proto == CliProtocol.GeminiJson {
        let sid = kar_json_field(root, "session_id");
        if sid.len > 0 { out_thread.append(sid); }
        let ev = kar_json_field(root, "type");
        if ev=="message" && kar_json_field(root,"role")=="user" { return false; }
        if str_eq(ev, "message") || str_eq(ev, "delta") || str_eq(ev, "result") {
            let content = kar_json_field(root, "content");
            let text = if content.len > 0 { str(content) } else { str(kar_json_field(root, "response")) };
            if text.len > 0 { out_text.append(text); return true; }
        }
        return out_thread.len > 0;
    }

    if proto == CliProtocol.OpenCodeJson {
        let sid = kar_json_field(root, "sessionID");
        if sid.len > 0 { out_thread.append(sid); }
        let part = json::member(root, "part");
        let text = if part { kar_json_field(part, "text") } else { kar_json_field(root, "text") };
        if text.len > 0 { out_text.append(text); return true; }
        return out_thread.len > 0;
    }

    if proto == CliProtocol.AcpJsonRpc {
        // ACP JSON-RPC 2.0 `session/update` notifications
        let method = kar_json_field(root, "method");
        if str_eq(method, "session/update") {
            let params = json::member(root, "params");
            let sid = kar_json_field(params, "sessionId");
            if sid.len > 0 { out_thread.append(sid); }
            let upd = json::member(params, "update");
            let kind = kar_json_field(upd, "sessionUpdate");
            if str_eq(kind, "agent_message_chunk") {
                let content = json::member(upd, "content");
                let tx = if content { kar_json_field(content, "text") } else { kar_json_field(upd, "text") };
                if tx.len > 0 { out_text.append(tx); return true; }
            }
        }
        let err_obj = json::member(root, "error");
        if err_obj {
            let em = kar_json_field(err_obj, "message");
            if em.len > 0 { out_err.append(em); return true; }
        }
        return out_thread.len > 0;
    }
    false
}

fn cli_adapter_argv(app:AppState&,ad:CliAdapter,argv:u8[>..]&,dir:const u8[:],
                    model:const u8[:],prompt:const u8[:],thread_id:const u8[:]) -> bool {
    let bin=app.txt(ad.resolved_path);
    let backend=cli_adapter_backend(ad.protocol);
    if !ad.custom && backend>=0 {
        // Match the provider's Finder PATH, argument ordering, prompt handling
        // and private Grok input file. A custom entry owns its own template.
        var inherited:u8[>..]=[];
        var path=provider_cli_path(bin);
        if env("PATH",inherited) && inherited.len>0 { path.push(':'); path.append(inherited); }
        argv_push(argv,"/usr/bin/env");
        argv_push(argv,path);
        return turn_cli_argv(argv,dir,backend,bin,model,thread_id,prompt,[],"",TurnPolicy {..},true);
    }
    argv_push(argv,bin);
    let tmpl = app.txt(ad.args_template);
    var prompt_injected = false;
    var thread_injected = false;
    var start: i64 = 0;
    for i in 0..tmpl.len + 1 {
        if i == tmpl.len || tmpl[i] == ' ' {
            let tok = tmpl[start..i];
            start = i + 1;
            if tok.len == 0 { continue; }
            if model.len==0 && (tok=="--model" || tok=="-m") && i<tmpl.len {
                let next=trim_slice(tmpl[start..]);
                if next=="{model}" || str_starts_with(next,"{model} ") { continue; }
            }
            if str_eq(tok, "{model}") {
                if model.len > 0 { argv_push(argv, model); }
            } else if str_eq(tok, "{prompt}") {
                argv_push(argv, prompt);
                prompt_injected = true;
            } else if str_eq(tok, "{thread}") {
                if thread_id.len > 0 { argv_push(argv, thread_id); }
                thread_injected = true;
            } else {
                argv_push(argv, tok);
            }
        }
    }
    if !thread_injected && thread_id.len > 0 && ad.resume_flag.len > 0 {
        argv_push(argv, app.txt(ad.resume_flag));
        argv_push(argv, thread_id);
    }
    if !prompt_injected { argv_push(argv, prompt); }
    argv_finish(argv);
    true
}

// Run an approved /adapter request once, with bounded output and lifetime.
fn run_cli_adapter_once(app: AppState&, adapter_id: const u8[:], cwd_path: const u8[:],
                        model: const u8[:], prompt: const u8[:], thread_id: const u8[:],
                        out_answer: u8[>..]&, out_thread: u8[>..]&, out_err: u8[>..]&,
                        timeout_ms:i64=60000) -> bool {
    out_answer.clear();
    out_thread.clear();
    out_err.clear();
    var idx: i64 = -1;
    for i in app.cli_adapters.len {
        if str_eq(app.txt(app.cli_adapters[i].id), adapter_id) { idx = i; break; }
    }
    if idx < 0 || !app.cli_adapters[idx].available ||
       !provider_cli_executable(app.txt(app.cli_adapters[idx].resolved_path)) {
        out_err.append(str("CLI adapter unavailable: ", adapter_id));
        return false;
    }
    if trim_slice(prompt).len==0 { out_err.append("Expected /adapter <id> <prompt>"); return false; }
    let ad=app.cli_adapters[idx];
    let backend=cli_adapter_backend(ad.protocol);
    let dir=if !ad.custom && backend==GROK_BACKEND { turn_private_dir() } else { str("") };
    defer turn_cleanup(dir);
    var argv:u8[>..]=[];
    if !cli_adapter_argv(app,ad,argv,dir,trim_slice(model),prompt,thread_id) {
        out_err.append("Could not prepare CLI request");
        return false;
    }
    let pid = proc_spawn_ex(argv, cwd_path, "", true, "", true, true);
    if pid < 0 { out_err.append("failed to spawn CLI adapter"); return false; }
    var raw_out: u8[>..] = [];
    var raw_err: u8[>..] = [];
    let deadline = clock_ns() + min(60000,max(1,timeout_ms))*1000000;
    var o_eof = false;
    var e_eof = false;
    var done=false;
    while clock_ns() < deadline {
        let flags = proc_poll(pid, 25);
        if flags<0 { out_err.append("CLI adapter polling failed"); break; }
        if !o_eof && (flags & 1) != 0 && proc_read_out(pid, raw_out, 32768) <= 0 { o_eof = true; }
        if !e_eof && (flags & 2) != 0 && proc_read_err(pid, raw_err, 8192) <= 0 { e_eof = true; }
        if raw_out.len>4194304 || raw_err.len>262144 {
            out_err.append("CLI adapter output limit exceeded");
            break;
        }
        // Closing both pipes does not imply the process has exited.
        if o_eof && e_eof {
            if (flags&4)!=0 { done=true; break; }
            sleep_ms(5);
        }
    }
    if !done {
        let _=proc_kill(pid,9);
        if out_err.len==0 { out_err.append("CLI adapter timed out"); }
    }
    let code = proc_wait(pid);
    proc_close(pid);
    if !done { return false; }
    if code!=0 {
        out_err.append(str("CLI adapter exited with status ",code));
        return false;
    }
    if !kgpui::valid_utf8(raw_out) { out_err.append("Invalid CLI adapter output"); return false; }
    if backend>=0 {
        let _=cli_adapter_stream(backend,raw_out,out_answer,out_thread,out_err);
    } else if ad.protocol==CliProtocol.PlainText {
        out_answer.append(trim_slice(raw_out));
    } else {
        var ls:i64=0;
        var tx:u8[>..]=[];
        var th:u8[>..]=[];
        var er:u8[>..]=[];
        for i in 0..raw_out.len+1 {
            if i<raw_out.len && raw_out[i]!='\n' { continue; }
            if parse_cli_adapter_line(ad.protocol,raw_out[ls..i],tx,th,er) {
                if er.len>0 { out_err.append(er); break; }
                out_answer.append(tx);
                if th.len>0 { out_thread.clear(); out_thread.append(th); }
            }
            ls=i+1;
        }
    }
    if out_err.len>0 || trim_slice(out_answer).len==0 {
        if out_err.len==0 { out_err.append("CLI adapter returned no answer"); }
        out_answer.clear();
        out_thread.clear();
        return false;
    }
    true
}

// Scan local transcript directories of external CLI adapters to surface resumable sessions.
fn scan_external_cli_sessions(app: AppState&, out: ExternalSessionRef[>..<]&, limit: i64 = 32) -> i64 {
    out.clear();
    var home: u8[>..] = [];
    if !env("HOME", home) || home.len == 0 { return 0; }
    for ad in app.cli_adapters {
        if out.len >= limit || ad.session_dir.len == 0 { continue; }
        let root = str(home, "/", app.txt(ad.session_dir));
        if !is_dir(root) { continue; }
        var entries: u8[>..] = [];
        if !list_dir(root, entries) { continue; }
        var start: i64 = 0;
        for i in 0..entries.len + 1 {
            if out.len >= limit { break; }
            if i == entries.len || entries[i] == '\n' {
                let name = trim_slice(entries[start..i]);
                start = i + 1;
                if name.len == 0 || name[0] == '.' { continue; }
                let full = str(root, "/", name);
                let mt = stat_mtime(full, false);
                out.push(ExternalSessionRef {
                    adapter_id: ad.id,
                    session_id: app.put_txt(name),
                    path: app.put_txt(full),
                    preview: app.put_txt(str(app.txt(ad.name), " · ", name)),
                    mtime: mt,
                });
            }
        }
    }
    out.len
}
