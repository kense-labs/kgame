namespace kgame;
import os;
import slice_pool;
import json;
import std;
import math;
import kgpui;
import ffi;
import src.kar.provider_login;
import src.kar.codex_stream;
import src.kar.messages_cli;

// Real Pure-K Multi-Provider Streaming AI & Agentic Tool Engine:
// - Direct HTTPS/SSE streaming via macOS `/usr/bin/curl -sS -N --no-buffer -K <cfg>` (keys never in argv!)
//   supporting Anthropic Messages, OpenAI, OpenRouter, DeepSeek (w/ reasoning_content), Google Gemini, & Ollama
// - Native local Agent CLI discovery & JSON/stream-json protocol (`claude`, `codex`) matching `kar.k`
// - Atomic Kar turn reservation (`pending`) -> live streaming tokens -> atomic commit (`completed`) / `acknowledged`
// - Real workspace tools (`/sh`, `/read`, `/grep`, `/git`, `/diff`, `/check`, `/test`, `/rollback`) with PermissionMode enforcement

// Each job owns its byte runs. Growing the transcript by one token should
// not leave a second copy of the entire answer in AppState's text arena.
var stream_bytes = slice_pool<u8> { .. };
struct StreamBuffer {
    data: u8[:] = stream_bytes.items[..0],
    len: i64 = 0,
}
fn stream_append(buf: StreamBuffer&, chunk: const u8[:]) {
    let size = buf.len + chunk.len;
    if size > buf.data.len {
        buf.data = stream_bytes.realloc_slice(buf.data,max(size,max(256,buf.data.len*2)));
    }
    for c in chunk { buf.data[buf.len] = c; buf.len++; }
}

// Keep the request's instructions and permission ceiling through tool calls.
// The current session can tighten the ceiling while a response is in flight.
struct TurnPolicy {
    mode:DraftMode=DraftMode.Normal, planning:bool=false, permission:PermissionMode=PermissionMode.FullAccess,
}
fn turn_policy(s:SessionInfo) -> TurnPolicy {
    let permission=if s.canvas_pending { PermissionMode.PlanOnly } else { local_permission(s) };
    TurnPolicy {s.draft_mode,active_plan(s),permission}
}
fn turn_permission(p:TurnPolicy,s:SessionInfo) -> PermissionMode {
    let current=local_permission(s);
    if p.permission==PermissionMode.PlanOnly || current==PermissionMode.PlanOnly { return PermissionMode.PlanOnly; }
    if p.permission==PermissionMode.AskBeforeEdits { return PermissionMode.AskBeforeEdits; }
    current
}
struct LiveAiStream {
    proc_id: i64 = -1,
    backend: i64 = 0,
    session_id: i64 = -1,
    msg_id: i64 = -1,
    think_id: i64 = -1,
    kar_turn: i64 = 0,
    started_ms: i64 = 0,
    last_progress_ms:i64=0,
    cli_timeout:bool=false,
    cli_auth_failed:bool=false,
    reasoning_since_ms:i64= -1,
    reasoning_ms:i64=0,
    out_eof: bool = false,
    err_eof: bool = false,
    failed: bool = false,
    chat_id: Span,
    runtime_name: Span,
    bin_name: Span,
    cwd_path: Span,
    model_name: Span,
    prompt_text: Span,
    thread_id: Span,
    line_buf: StreamBuffer,
    err_buf: StreamBuffer,
    answer: StreamBuffer,
    thinking: StreamBuffer,
    turn_dir: Span,
    has_attachments: bool,
    in_tokens: i64 = 0,
    out_tokens: i64 = 0,
    policy:TurnPolicy,
    tuning:ModelTuning=ModelTuning {..},
    codex:CodexConnection=CodexConnection {..},
    messages_cli:CliMessages=CliMessages {..},
    tool_rows:i64=0, active_tools:i64=0,
    tool_boundary:i64=0,
    start_tree:Span,
}

fn stream_index(app: AppState&, sid: i64) -> i64 {
    for i in app.streams.len { if app.streams[i].session_id == sid { return i; } }
    -1
}
fn session_running(app: AppState&, sid: i64) -> bool {
    stream_index(app,sid) >= 0 || agent_loop_idx(app,sid) >= 0
}
fn kar_turn_saved(app: AppState&, si: i64, turn: i64) {
    app.sessions[si].kar_turns = turn;
    app.sessions[si].last_activity_s = time_ns() / 1000000000;
}
fn first_task_turn_active(app: AppState&, s: SessionInfo) -> bool {
    if s.task_finished || s.task_group < 0 { return false; }
    let j = stream_index(app, s.id);
    if j >= 0 { return app.streams[j].kar_turn == 1; }
    let li = agent_loop_idx(app, s.id);
    li >= 0 && app.agent_loops[li].kar_turn == 1 && app.agent_loops[li].waiting_approval
}
fn expanded_macos_path() -> u8[>..] {
    var out: u8[>..] = [];
    var home: u8[>..] = [];
    let has_home = env("HOME", home) && home.len > 0;
    out.append("/opt/homebrew/bin:/usr/local/bin:");
    if has_home {
        out.append(home); out.append("/.local/bin:");
        out.append(home); out.append("/.bun/bin:");
        out.append(home); out.append("/.cargo/bin:");
        out.append(home); out.append("/.npm-global/bin:");
    }
    var cur: u8[>..] = [];
    if env("PATH", cur) && cur.len > 0 {
        out.append(cur);
    } else {
        out.append("/usr/bin:/bin:/usr/sbin:/sbin");
    }
    out
}

fn find_tool_in_path(tool: const u8[:], out_path: u8[>..]&) -> bool {
    out_path.clear();
    let full_path = expanded_macos_path();
    var start = 0;
    for i in 0..full_path.len + 1 {
        if i == full_path.len || full_path[i] == ':' {
            let dir = full_path[start..i];
            start = i + 1;
            if dir.len == 0 { continue; }
            let cand = str(dir, "/", tool);
            if file_exists(cand) && !is_dir(cand) {
                out_path.append(cand);
                return true;
            }
        }
    }
    false
}

fn provider_key_for_backend(app: AppState&, backend: i64) -> const u8[:] {
    if backend == 0 { return app.txt(app.provider_cfg.anthropic_key); }
    if backend == 1 { return app.txt(app.provider_cfg.openai_key); }
    if backend == 2 { return app.txt(app.provider_cfg.openrouter_key); }
    if backend == 3 { return app.txt(app.provider_cfg.deepseek_key); }
    if backend == 4 { return app.txt(app.provider_cfg.gemini_key); }
    ""
}

fn set_provider_key_for_backend(app: AppState&, backend: i64, key: const u8[:]) {
    let sp = app.put_txt(trim_slice(key));
    if backend == 0 { app.provider_cfg.anthropic_key = sp; }
    else if backend == 1 { app.provider_cfg.openai_key = sp; }
    else if backend == 2 { app.provider_cfg.openrouter_key = sp; }
    else if backend == 3 { app.provider_cfg.deepseek_key = sp; }
    else if backend == 4 { app.provider_cfg.gemini_key = sp; }
}

fn probe_ollama_models(base_url: const u8[:], out_first_model: u8[>..]&) -> bool {
    out_first_model.clear();
    let url = str(if base_url.len > 0 { base_url } else { "http://127.0.0.1:11434" }, "/api/tags");
    var out: u8[>..] = [];
    var err: u8[>..] = [];
    let code = run_cmd_sync(["/usr/bin/curl", "-sS", "--max-time", "1", url], "", out, err, 1400);
    if code != 0 || out.len < 2 { return false; }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, jerr = json::parse(out, nodes, decoded);
    if jerr.len > 0 { return false; }
    let models = json::member(root, "models");
    guard models else { return true; }
    var c = models.first;
    if c {
        let name = kar_json_field(c, "name");
        if name.len > 0 { out_first_model.append(name); }
    }
    true
}

fn detect_real_providers(app: AppState&) {
    // A running status probe belongs to the executable that was discovered
    // before this scan. Never apply its result to another runtime.
    if provider_login_busy() { provider_login_stop(); }
    app.runtimes.clear();

    var ollama_model: u8[>..] = [];
    let ollama_ok = probe_ollama_models(app.txt(app.provider_cfg.ollama_url), ollama_model);
    app.provider_cfg.ollama_online = ollama_ok;

    // API and local runtimes
    app.runtimes.push(DetectedRuntime {
        backend_id: 0, name: app.put_txt("Anthropic API"),
        detail: app.put_txt(if app.provider_cfg.anthropic_key.len > 0 { "API key configured" } else { "Set ANTHROPIC_API_KEY" }),
        available: app.provider_cfg.anthropic_key.len > 0, bin_path: app.put_txt("https://api.anthropic.com"),
    });
    app.runtimes.push(DetectedRuntime {
        backend_id: 1, name: app.put_txt("OpenAI API"),
        detail: app.put_txt(if app.provider_cfg.openai_key.len > 0 { "API key configured" } else { "Set OPENAI_API_KEY" }),
        available: app.provider_cfg.openai_key.len > 0, bin_path: app.put_txt("https://api.openai.com"),
    });
    app.runtimes.push(DetectedRuntime {
        backend_id: 2, name: app.put_txt("OpenRouter"),
        detail: app.put_txt(if app.provider_cfg.openrouter_key.len > 0 { "API key configured" } else { "Set OPENROUTER_API_KEY" }),
        available: app.provider_cfg.openrouter_key.len > 0, bin_path: app.put_txt("https://openrouter.ai"),
    });
    app.runtimes.push(DetectedRuntime {
        backend_id: 3, name: app.put_txt("DeepSeek API"),
        detail: app.put_txt(if app.provider_cfg.deepseek_key.len > 0 { "API key configured" } else { "Set DEEPSEEK_API_KEY" }),
        available: app.provider_cfg.deepseek_key.len > 0, bin_path: app.put_txt("https://api.deepseek.com"),
    });
    app.runtimes.push(DetectedRuntime {
        backend_id: 4, name: app.put_txt("Google Gemini"),
        detail: app.put_txt(if app.provider_cfg.gemini_key.len > 0 { "API key configured" } else { "Set GEMINI_API_KEY" }),
        available: app.provider_cfg.gemini_key.len > 0, bin_path: app.put_txt("generativelanguage.googleapis.com"),
    });
    let ollama_detail: u8[>..] = if ollama_ok {
        if ollama_model.len > 0 { str("Online · ", ollama_model) } else { str("Online at ", app.txt(app.provider_cfg.ollama_url)) }
    } else {
        str("Not running on ", app.txt(app.provider_cfg.ollama_url))
    };
    app.runtimes.push(DetectedRuntime {
        backend_id: 5, name: app.put_txt("Ollama (Local)"),
        detail: app.put_txt(ollama_detail),
        available: ollama_ok, bin_path: app.provider_cfg.ollama_url,
    });
    for b in 6..BACKEND_COUNT {
        var bin:u8[>..]=[];
        let installed=provider_cli_find(b,bin);
        app.runtimes.push(DetectedRuntime {
            backend_id:b, name:app.put_txt(if b==6 { "Claude Code CLI" } else { backend_name(b) }),
            detail:app.put_txt(if installed { bin } else { "Not installed in PATH" }),
            available:false, bin_path:app.put_txt(bin),
            cli_status:if installed { CliStatus.Pending } else { CliStatus.None },
        });
    }

    // Only pick a first-run default before the user has made a choice.
    if !app.provider_cfg.chosen && !backend_is_ready(app, app.provider_cfg.active_backend) {
        for r in app.runtimes {
            if r.available {
                app.provider_cfg.active_backend = r.backend_id;
                if r.backend_id == 5 && ollama_model.len > 0 {
                    app.provider_cfg.active_model = app.put_txt(ollama_model);
                } else {
                    app.provider_cfg.active_model = app.put_txt(backend_default_model(r.backend_id));
                }
                break;
            }
        }
    }
}

fn backend_is_ready(app: AppState&, backend: i64) -> bool {
    if backend>=0 && backend<=4 && (app.model_prefs.disabled_apis & (1<<backend))!=0 { return false; }
    for r in app.runtimes {
        if r.backend_id == backend {
            return r.available && (!provider_login_backend(backend) || r.cli_status==CliStatus.SignedIn);
        }
    }
    if backend >= 0 && backend <= 4 { return provider_key_for_backend(app, backend).len > 0; }
    if backend == 5 { return app.provider_cfg.ollama_online; }
    false
}

// Gemini's streaming endpoint includes the selected ID. Keep credentials
// out of the URL on both the initial request and subsequent tool calls.
fn gemini_stream_url(base:const u8[:],model:const u8[:]) -> u8[>..] {
    var root=str(if base.len>0 { base } else { "https://generativelanguage.googleapis.com" });
    while root.len>0 && root[root.len-1]=='/' { let _=root.pop(); }
    if !str_contains_ci(root,":streamGenerateContent") {
        if root.len<7 || root[root.len-7..]!="/models" {
            if (root.len<7 || root[root.len-7..]!="/v1beta") && (root.len<3 || root[root.len-3..]!="/v1") {
                root.append("/v1beta");
            }
            root.append("/models");
        }
        root.push('/');
        root.append(if str_starts_with(model,"models/") { model[7..] } else { model });
        root.append(":streamGenerateContent");
    }
    if !str_contains_ci(root,"alt=sse") {
        root.append(if str_contains_ci(root,"?") { "&alt=sse" } else { "?alt=sse" });
    }
    root
}

fn runtime_bin_for_backend(app: AppState&, backend: i64) -> const u8[:] {
    for r in app.runtimes {
        if r.backend_id == backend { return app.txt(r.bin_path); }
    }
    ""
}

// A chat owns its model choice. Settings supplies defaults for new chats.
// A request running in another pane retains the backend and model it started with.
fn chat_backend(app: AppState&, sid: i64) -> i64 {
    let ji = stream_index(app,sid);
    if ji >= 0 { return app.streams[ji].backend; }
    let si = find_session_idx(app,sid);
    if si >= 0 && app.sessions[si].model.len > 0 { return provider_to_backend(app.sessions[si].provider); }
    app.provider_cfg.active_backend
}

fn default_model_span(app: AppState&, backend: i64) -> Span {
    if backend == app.provider_cfg.active_backend && app.provider_cfg.active_model.len > 0 { return app.provider_cfg.active_model; }
    app.provider_cfg.models[backend]
}

fn chat_model_span(app: AppState&, sid: i64) -> Span {
    let ji = stream_index(app,sid);
    if ji >= 0 { return app.streams[ji].model_name; }
    let si = find_session_idx(app,sid);
    if si >= 0 && app.sessions[si].model.len > 0 { return app.sessions[si].model; }
    app.provider_cfg.active_model
}

fn set_chat_backend(app: AppState&, sid: i64, b: i64) -> bool {
    let si = find_session_idx(app,sid);
    if si < 0 || b < 0 || b >= BACKEND_COUNT || session_running(app,sid) { return false; }
    if app.sessions[si].provider != backend_to_provider(b) { app.sessions[si].kar_thread_id = arena_empty(); }
    app.sessions[si].provider = backend_to_provider(b);
    app.sessions[si].model_mode = 0;
    let model = default_model_span(app,b);
    app.sessions[si].model = if model.len > 0 { model } else { app.put_txt(backend_default_model(b)) };
    for i in app.tabs.len {
        if app.tabs[i].kind == PaneKind.Chat && app.tabs[i].session_id == sid { app.tabs[i].provider = app.sessions[si].provider; }
    }
    true
}

fn sync_provider_editors(app: AppState&) {
    let b=settings_backend(app);
    editor_set(ED_API_KEY, provider_key_for_backend(app, b));
    editor_set(ED_MODEL,configured_model(app,b));
    if b == 5 {
        editor_set(ED_BASE_URL, app.txt(app.provider_cfg.ollama_url));
    } else {
        editor_set(ED_BASE_URL, app.txt(app.provider_cfg.endpoints[b]));
    }
}

// --- Pure-K SSE & JSON Streaming Event Parsers (tested directly in tests/providers_git_test.k!) ---

fn parse_sse_line_delta(backend: i64, raw_line: const u8[:],
                        out_text: u8[>..]&, out_think: u8[>..]&,
                        out_thread: u8[>..]&, out_error: u8[>..]&) -> bool {
    out_text.clear();
    out_think.clear();
    out_thread.clear();
    out_error.clear();

    let trimmed = trim_slice(raw_line);
    if trimmed.len == 0 { return false; }

    var payload = trimmed;
    if str_starts_with(trimmed, "data:") {
        payload = trim_slice(trimmed[5..]);
    }
    if payload.len == 0 || str_eq(payload, "[DONE]") { return false; }
    if payload[0] != '{' { return false; }

    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(payload, nodes, decoded);
    if err.len > 0 { return false; }

    // Surface upstream API errors cleanly!
    let err_obj = json::member(root, "error");
    if err_obj {
        let em = kar_json_field(err_obj, "message");
        if em.len > 0 { out_error.append(em); return true; }
        let em_str, ok_es = json::as_string(err_obj);
        if ok_es && em_str.len > 0 { out_error.append(em_str); return true; }
    }

    if backend == 0 {
        // Anthropic Messages SSE: {"type":"content_block_delta","delta":{"type":"text_delta","text":"..."}}
        let ev_type = kar_json_field(root, "type");
        if str_eq(ev_type, "content_block_delta") {
            let delta = json::member(root, "delta");
            let dt = kar_json_field(delta, "type");
            if str_eq(dt, "thinking_delta") {
                let th = kar_json_field(delta, "thinking");
                if th.len > 0 { out_think.append(th); return true; }
            } else {
                let tx = kar_json_field(delta, "text");
                if tx.len > 0 { out_text.append(tx); return true; }
            }
        }
        return false;
    }

    if backend == 1 || backend == 2 || backend == 3 {
        // OpenAI / OpenRouter / DeepSeek SSE: {"choices":[{"delta":{"content":"...","reasoning_content":"..."}}]}
        let choices = json::member(root, "choices");
        guard choices else { return false; }
        let c0 = choices.first;
        guard c0 else { return false; }
        let delta = json::member(c0, "delta");
        let rc = kar_json_field(delta, "reasoning_content");
        if rc.len > 0 { out_think.append(rc); }
        let ct = kar_json_field(delta, "content");
        if ct.len > 0 { out_text.append(ct); }
        // Non-streaming fallback shape {"choices":[{"message":{"content":"..."}}]}
        if out_text.len == 0 {
            let msg = json::member(c0, "message");
            let mc = kar_json_field(msg, "content");
            if mc.len > 0 { out_text.append(mc); }
        }
        return out_text.len > 0 || out_think.len > 0;
    }

    if backend == 4 {
        // Google Gemini SSE: {"candidates":[{"content":{"parts":[{"text":"..."}]}}]}
        let cands = json::member(root, "candidates");
        guard cands else { return false; }
        let c0 = cands.first;
        guard c0 else { return false; }
        let content = json::member(c0, "content");
        let parts = json::member(content, "parts");
        guard parts else { return false; }
        var p = parts.first;
        while p {
            let tx = kar_json_field(p, "text");
            if tx.len > 0 { out_text.append(tx); }
            p .= p.next;
        }
        return out_text.len > 0;
    }

    if backend == 5 {
        // Ollama NDJSON: {"message":{"role":"assistant","content":"..."},"done":false}
        let msg = json::member(root, "message");
        let ct = kar_json_field(msg, "content");
        if ct.len > 0 { out_text.append(ct); return true; }
        let th = kar_json_field(msg, "thinking");
        if th.len > 0 { out_think.append(th); return true; }
        return false;
    }

    if backend == 6 {
        // Claude Code CLI JSON / stream-json (`kar.k` protocol)
        let sid = kar_json_field(root, "session_id");
        if sid.len > 0 { out_thread.append(sid); }
        let ev_type = kar_json_field(root, "type");
        if str_eq(ev_type, "result") {
            let res = kar_json_field(root, "result");
            if res.len > 0 { out_text.append(res); return true; }
        } else if str_eq(ev_type, "assistant") {
            let msg = json::member(root, "message");
            let content = json::member(msg, "content");
            if content {
                var blk = content.first;
                while blk {
                    let tx = kar_json_field(blk, "text");
                    if tx.len > 0 { out_text.append(tx); }
                    blk .= blk.next;
                }
            }
        }
        return out_text.len > 0 || out_thread.len > 0;
    }

    if backend == 7 {
        // Codex CLI JSONL (`kar.k` protocol)
        let ev_type = kar_json_field(root, "type");
        if str_eq(ev_type, "thread.started") {
            let tid = kar_json_field(root, "thread_id");
            if tid.len > 0 { out_thread.append(tid); return true; }
        } else if str_eq(ev_type, "item.completed") {
            let item = json::member(root, "item");
            let it = kar_json_field(item, "type");
            if str_eq(it, "agent_message") {
                let tx = kar_json_field(item, "text");
                if tx.len > 0 { out_text.append(tx); return true; }
            }
        }
        return false;
    }

    false
}

fn build_system_context(app: AppState&, cwd_path: const u8[:]) -> u8[>..] {
    var branch: u8[>..] = [];
    let has_b = git_branch_for_dir(cwd_path, branch);
    let dirty = git_dirty_count(cwd_path);
    var sys: u8[>..] = [];
    sys.append("You are kgame, a game development assistant. Build original games with KX. Keep gameplay in deterministic K guests executed exclusively through KRun. Support keyboard and touch, and test each available target. You are working in local repository `");
    sys.append(path_basename(cwd_path));
    sys.append("` at `");
    sys.append(cwd_path);
    sys.append("`");
    if has_b { sys.append(" on git branch `"); sys.append(branch); sys.append("`"); }
    sys.append(" (");
    format(sys, dirty);
    sys.append(" modified files). Give clear, accurate, direct technical answers.");
    if app.customize_rules_always && cwd_path.len > 0 {
        let rpath = str(cwd_path, "/.kwrok/rules.md");
        if stat_kind(rpath, false) == 1 && stat_size(rpath, false) <= 16384 {
            var rraw: u8[>..] = [];
            if read_file(rpath, rraw) && rraw.len > 0 && kgpui::valid_utf8(rraw) {
                sys.append("\n\nWorkspace Rules:\n");
                sys.append(trim_slice(rraw));
            }
        }
    }
    if app.agent_tools_enabled { append_skills_prompt(app, sys); }
    sys
}

// Only reserved provider turns belong in a model request. Local slash
// commands and their previews also use UserPrompt/AssistantText in the
// transcript, but never receive a Kar turn number.
fn in_chat_context(app: AppState&, m: ChatMsg, sid: i64) -> bool {
    if m.session_id != sid || m.kar_turn <= 0 || m.body.len == 0 ||
       (m.kind != MsgKind.UserPrompt && m.kind != MsgKind.AssistantText) { return false; }
    let status = app.txt(m.timestamp);
    // Intermediate prose is already included in the structured tool exchange.
    status != "error" && status != "streaming" && status != "stopped" && !str_starts_with(status, "step ")
}

fn build_chat_payload(app: AppState&, backend: i64, session_id: i64, model: const u8[:],
                      cwd_path: const u8[:], out: u8[>..]&) {
    build_turn_payload(app,backend,session_id,model,cwd_path,out,-1,-1,[],"");
}

// A mode belongs to the current request. Keep it out of the transcript,
// the Kar reservation and the prompt used to commit the completed turn.
fn plan_instructions() -> const u8[:] {
    "For this turn only, prepare a plan in the user's language. Respect the user's requested scope. If essential information is missing, ask a focused question instead of inventing requirements. Otherwise start directly with a short Markdown # title, then a one-sentence summary, then concrete steps with numbered items or ## headings and how to verify them. Wait for explicit approval. Do not implement the plan, execute commands, modify files, or change any external state."
}
fn turn_instructions(p:TurnPolicy) -> const u8[:] {
    if p.mode==DraftMode.Ask {
        return "For this turn only, answer the question directly in the language of the user. Use read-only inspection if needed. Do not implement changes, edit files, run commands, delegate work, or change external state.";
    }
    if p.planning { return plan_instructions(); }
    if p.mode==DraftMode.Goal {
        return "The user set the following goal. Work toward it now within the existing permissions. Check the result against the requested outcome. If blocked, explain what remains. Respect the requested response format.";
    }
    if p.mode==DraftMode.Debug {
        return "For this turn only, investigate the reported failure. Establish the symptoms, test hypotheses against evidence, identify the root cause and explain how to verify a minimal fix. Distinguish observations from assumptions. Only act within existing permissions and request any required approval before editing or running commands.";
    }
    ""
}

fn build_turn_payload(app:AppState&,backend:i64,session_id:i64,model:const u8[:],cwd_path:const u8[:],
                      out:u8[>..]&,user_msg_id:i64,turn:i64,files:const TurnFile[:],data:const u8[:]) {
    out.clear();
    let previous_tree=enter_turn_integrations(app,session_id,cwd_path);
    defer bind_integration_cache(app,previous_tree);
    var sys_prompt = build_system_context(app, cwd_path);
    let si = find_session_idx(app, session_id);
    let li = agent_loop_idx(app, session_id);
    let policy=if li>=0 { app.agent_loops[li].policy } else if si>=0 { turn_policy(app.sessions[si]) } else { TurnPolicy {..} };
    let instruction=turn_instructions(policy);
    let read_only = si >= 0 && turn_permission(policy,app.sessions[si]) == PermissionMode.PlanOnly;
    let compact_cutoff = if si >= 0 { app.sessions[si].compacted_through_turn } else { 0 };
    if si >= 0 && policy.mode!=DraftMode.Goal && app.sessions[si].goal.status == GoalStatus.Active && app.sessions[si].goal.objective.len > 0 {
        sys_prompt.append("\n\nActive Persistent Goal: ");
        sys_prompt.append(app.txt(app.sessions[si].goal.objective));
    }
    if si >= 0 && compact_cutoff > 0 && app.sessions[si].compact_summary.len > 0 {
        sys_prompt.append("\n\nCompacted Earlier Conversation Summary:\n");
        sys_prompt.append(app.txt(app.sessions[si].compact_summary));
    }
    if instruction.len>0 {
        sys_prompt.append("\n\n");
        sys_prompt.append(instruction);
    }

    if backend == 0 {
        // Anthropic Messages API
        out.append("{\"model\":"); json::format_string(out, model);
        out.append(",\"max_tokens\":4096,\"stream\":true,\"system\":");
        json::format_string(out, sys_prompt);
        append_agent_tools_schema(app, backend, read_only, out);
        out.append(",\"messages\":[");
        var first = true;
        for m in app.messages {
            if in_chat_context(app,m,session_id) && m.kar_turn > compact_cutoff {
                let body = app.txt(m.body);
                if !first { out.push(','); }
                first = false;
                out.append("{\"role\":");
                json::format_string(out, if m.kind == MsgKind.UserPrompt { "user" } else { "assistant" });
                if files.len>0 && m.kind==MsgKind.UserPrompt && m.id==user_msg_id && m.kar_turn==turn {
                    turn_content(out,backend,body,files,data);
                } else { out.append(",\"content\":"); json::format_string(out, body); }
                out.push('}');
            }
        }
        if li >= 0 { append_agent_loop_messages(app, backend, li, out, first); }
        out.append("]}");
        return;
    }

    if backend == 4 {
        // Google Gemini API
        out.append("{\"systemInstruction\":{\"parts\":[{\"text\":");
        json::format_string(out, sys_prompt);
        out.append("}]}");
        append_agent_tools_schema(app, backend, read_only, out);
        out.append(",\"contents\":[");
        var first = true;
        for m in app.messages {
            if in_chat_context(app,m,session_id) && m.kar_turn > compact_cutoff {
                let body = app.txt(m.body);
                if !first { out.push(','); }
                first = false;
                out.append("{\"role\":");
                json::format_string(out, if m.kind == MsgKind.UserPrompt { "user" } else { "model" });
                if files.len>0 && m.kind==MsgKind.UserPrompt && m.id==user_msg_id && m.kar_turn==turn {
                    turn_content(out,backend,body,files,data);
                } else { out.append(",\"parts\":[{\"text\":"); json::format_string(out, body); out.append("}]"); }
                out.push('}');
            }
        }
        if li >= 0 { append_agent_loop_messages(app, backend, li, out, first); }
        out.append("]}");
        return;
    }

    // OpenAI / OpenRouter / DeepSeek / Ollama (/chat/completions or /api/chat)
    out.append("{\"model\":"); json::format_string(out, model);
    out.append(",\"stream\":true");
    append_agent_tools_schema(app, backend, read_only, out);
    out.append(",\"messages\":[{\"role\":\"system\",\"content\":");
    json::format_string(out, sys_prompt);
    out.push('}');
    var dummy_first = false;
    for m in app.messages {
        if in_chat_context(app,m,session_id) && m.kar_turn > compact_cutoff {
            let body = app.txt(m.body);
            out.append(",{\"role\":");
            json::format_string(out, if m.kind == MsgKind.UserPrompt { "user" } else { "assistant" });
            if files.len>0 && m.kind==MsgKind.UserPrompt && m.id==user_msg_id && m.kar_turn==turn {
                turn_content(out,backend,body,files,data);
            } else { out.append(",\"content\":"); json::format_string(out, body); }
            out.push('}');
        }
    }
    if li >= 0 { append_agent_loop_messages(app, backend, li, out, dummy_first); }
    out.append("]}");
}

fn cleanup_stream(app: AppState&, job: LiveAiStream) {
    if job.codex.fd>=0 { let _=kar_c_close(job.codex.fd); }
    stream_bytes.free_slice(job.codex.input.data);
    stream_bytes.free_slice(job.codex.pending.data);
    stream_bytes.free_slice(job.messages_cli.read_args.data);
    if job.turn_dir.len>0 { turn_cleanup(app.txt(job.turn_dir)); }
    stream_bytes.free_slice(job.line_buf.data);
    stream_bytes.free_slice(job.err_buf.data);
    stream_bytes.free_slice(job.answer.data);
    stream_bytes.free_slice(job.thinking.data);
}

// Only the interval between observed reasoning and the next answer/tool
// delta is measurable. Batched events and interrupted phases have no clock.
fn stream_reasoning_start(app:AppState&,job:LiveAiStream&,now:i64) {
    if job.reasoning_since_ms<0 { job.reasoning_since_ms=now; }
    if job.think_id>=0 { return; }
    job.think_id=alloc_id(app);
    app.messages.push(ChatMsg {
        id:job.think_id, session_id:job.session_id, kar_turn:job.kar_turn,
        kind:MsgKind.ReasoningFold, provider:backend_to_provider(job.backend),
        timestamp:app.put_txt("now"), expanded:false, ..
    });
}
fn stream_reasoning_end(job:LiveAiStream&,now_ms:i64) {
    if job.reasoning_since_ms<0 { return; }
    let delta=now_ms-job.reasoning_since_ms;
    if delta<=0 || job.reasoning_ms<0 { job.reasoning_ms= -1; }
    else { job.reasoning_ms+=delta; }
    job.reasoning_since_ms= -1;
}
fn store_stream_reasoning(app:AppState&,job:LiveAiStream) {
    if job.think_id<0 { return; }
    for i in app.messages.len {
        let m=app.messages[i];
        if m.id!=job.think_id || m.session_id!=job.session_id || m.kind!=MsgKind.ReasoningFold { continue; }
        app.messages[i].body=app.put_txt(job.thinking.data[..job.thinking.len]);
        app.messages[i].reasoning_ms=if job.reasoning_since_ms<0 && job.reasoning_ms>0 { job.reasoning_ms } else { -1 };
        break;
    }
}

fn kar_file_activity(app:AppState&,m:ChatMsg) -> bool {
    if m.kind!=MsgKind.ToolRow || m.tool_item.len>0 || m.tool_subject.len==0 ||
       app.txt(m.meta)!="ok" || app.txt(m.timestamp)!="tool" { return false; }
    let title=app.txt(m.title);
    title=="read_file" || tool_change_title(title)
}

// Kar keeps a separate assistant message per step. Its saved answer contains
// only the final step, so all earlier file activity precedes byte zero.
fn capture_kar_files(app:AppState&,sid:i64,turn:i64,answer:const u8[:],worked:i64,log:KarActivity&) {
    var at=app.messages.len;
    while at>0 {
        let m=app.messages[at-1];
        if m.session_id==sid && m.kar_turn==turn && m.kind==MsgKind.UserPrompt { break; }
        at--;
    }
    if at==0 { return; }
    for i in at..app.messages.len {
        let m=app.messages[i];
        if m.session_id!=sid || m.kar_turn!=turn || !kar_file_activity(app,m) { continue; }
        if !activity_add(log,answer,app.txt(m.title),"done",app.txt(m.tool_subject),
            app.txt(m.tool_path),m.tool_line,m.tool_last,0,m.delta_add,m.delta_del) { break; }
    }
    log.worked_ms=worked;
}

fn capture_turn_activity(app:AppState&,job:LiveAiStream,answer:const u8[:],worked:i64,log:KarActivity&) {
    if answer.len==0 && !job.codex.active { return; }
    if job.tool_rows==0 && !job.codex.active {
        if job.backend<6 { capture_kar_files(app,job.session_id,job.kar_turn,answer,worked,log); }
        return;
    }
    // The placeholder is the lower bound, even if a failed reservation is
    // retried with the same turn number. Other panes may append in parallel.
    var at=app.messages.len;
    while at>0 && app.messages[at-1].id!=job.msg_id { at--; }
    if at==0 { return; }
    // Reserve room for the user's acknowledged messages before filling
    // the bounded history with optional tool metadata.
    var pending_rows=0;
    var pending_bytes=0;
    if job.codex.active {
        for i in at..app.messages.len {
            let m=app.messages[i];
            if m.session_id==job.session_id && m.kar_turn==job.kar_turn && m.kind==MsgKind.UserPrompt && m.tool_offset>=0 {
                pending_rows++;
                pending_bytes+=m.body.len+9;
            }
        }
    }
    for i in at..app.messages.len {
        let m=app.messages[i];
        if m.session_id==job.session_id && m.kar_turn==job.kar_turn && m.kind==MsgKind.UserPrompt && m.tool_offset>=0 {
            pending_rows--;
            pending_bytes-=m.body.len+9;
            let _=activity_steer(log,answer,app.txt(m.body),utf8_limit(answer,m.tool_offset));
            continue;
        }
        if answer.len==0 || m.session_id!=job.session_id || m.kar_turn!=job.kar_turn || m.kind!=MsgKind.ToolRow ||
           m.tool_item.len==0 || m.tool_offset<0 { continue; }
        let offset=utf8_limit(answer,m.tool_offset);
        let bytes=m.title.len+m.timestamp.len+m.tool_subject.len+m.tool_path.len;
        if log.rows.len+pending_rows>=128 || log.bytes.len+pending_bytes+bytes>32768 { continue; }
        let _=activity_add(log,answer,app.txt(m.title),app.txt(m.timestamp),app.txt(m.tool_subject),
                           app.txt(m.tool_path),m.tool_line,m.tool_last,offset,m.delta_add,m.delta_del);
    }
    log.worked_ms=worked;
}

fn finish_stream(app: AppState&, index: i64, now_ms: i64, stopped: bool, exit_code: i64) {
    let job = app.streams[index];
    cli_close_activity(app,job,stopped,job.failed || exit_code!=0 || job.messages_cli.stream_open);
    // Tool continuations also retire the stream buffers before returning.
    store_stream_reasoning(app,job);
    let elapsed = max(1,(now_ms-job.started_ms)/1000);
    let answer = str(job.answer.data[..job.answer.len]);
    let sidx = find_session_idx(app, job.session_id);
    let cwd_str = str(app.txt(job.cwd_path));
    let model_str = str(app.txt(job.model_name));

    // Record real or estimated token usage & cost + goal budget progress
    if sidx >= 0 {
        let in_tok = if job.in_tokens > 0 { job.in_tokens } else { estimate_tokens(app.txt(job.prompt_text).len) };
        let out_tok = if job.out_tokens > 0 { job.out_tokens } else { estimate_tokens(answer.len) };
        record_turn_tokens(app, sidx, job.backend, model_str, in_tok, out_tok);
    }

    // Autonomous Direct-Model Tool-Calling Loop continuation!
    let tc_count = count_stream_tool_calls(job.session_id);
    if tc_count>0 || stopped || job.failed || exit_code!=0 { chat_reveal_cancel(app,job.session_id); }
    let invalid_tools = job.backend < 6 && stream_tools_invalid(job.session_id);
    if !stopped && !job.failed && exit_code == 0 && !invalid_tools && job.backend < 6 && tc_count > 0 && app.agent_tools_enabled {
        let li = agent_loop_begin_or_get(app, job);
        if li >= 0 && app.agent_loops[li].step < app.agent_loops[li].max_steps {
            for i in app.messages.len {
                if app.messages[i].id == job.msg_id {
                    if answer.len > 0 { app.messages[i].body = app.put_txt(answer); }
                    // This prose precedes a tool exchange. Only the final
                    // response for the reserved turn can become a canvas.
                    app.messages[i].canvas=false;
                    app.messages[i].timestamp = app.put_txt(str("step ", app.agent_loops[li].step + 1));
                    break;
                }
            }
            let cur_step = app.agent_loops[li].step;
            var added: i64 = 0;
            for tc in stream_tool_calls {
                if tc.session_id != job.session_id || tc.name.len == 0 { continue; }
                let id_s = stc_txt(tc.id);
                let name_s = stc_txt(tc.name);
                let args_s = stc_txt(tc.args);
                let cid_str = if id_s.len > 0 { str(id_s) } else { str("call_", cur_step, "_", added) };
                app.agent_loop_calls.push(AgentToolCall {
                    session_id: job.session_id,
                    step: cur_step,
                    id: app.put_txt(cid_str),
                    name: app.put_txt(name_s),
                    args: app.put_txt(if args_s.len > 0 { args_s } else { "{}" }),
                    result: arena_empty(),
                    ..
                });
                added++;
            }
            clear_stream_tool_calls(job.session_id);
            if added > 0 {
                app.agent_loop_steps.push(AgentStepExchange {
                    session_id: job.session_id,
                    step: cur_step,
                    assistant_text: app.put_txt(answer),
                });
                cleanup_stream(app, job);
                let last = app.streams.len - 1;
                if index != last { app.streams[index] = app.streams[last]; }
                let _ = app.streams.pop();
                let _ = agent_loop_advance(app, li, now_ms);
                return;
            }
        }
    }

    // A remaining tool batch was not executed. Do not count it as a success,
    // even if the model streamed some text before sending the invalid call.
    let incomplete_tools = invalid_tools || tc_count > 0;
    let truncated=!stopped && !job.failed && exit_code==0 && job.messages_cli.stream_open;
    let failed = !stopped && (job.failed || exit_code != 0 || answer.len == 0 || incomplete_tools || truncated);
    let recheck=failed && job.backend>=6 && !job.cli_timeout && !truncated &&
        (job.cli_auth_failed || cli_auth_error(job.err_buf.data[..job.err_buf.len]));
    let unknown_model=!recheck && cli_model_error(job.err_buf.data[..job.err_buf.len]);
    let issue=if job.cli_timeout {
        tr(app.zh_locale,"CLI 已连续 180 秒没有返回有效内容，请重试。","CLI timed out after 180 seconds without progress. Please retry.")
    } else if truncated {
        tr(app.zh_locale,"CLI 输出中断，回复未完成，请重试。","CLI output ended before the response was complete. Please retry.")
    } else { "" };
    let li_done = agent_loop_idx(app, job.session_id);
    let started=if li_done>=0 && app.agent_loops[li_done].kar_turn==job.kar_turn {
        app.agent_loops[li_done].started_ms
    } else { job.started_ms };
    var tools_meta: u8[>..] = [];
    if stopped { tools_meta.append("stopped_by_user"); }
    else if failed { tools_meta.append("provider_error"); }
    else if li_done >= 0 && app.agent_loops[li_done].tools_log.len > 0 { tools_meta.append(app.txt(app.agent_loops[li_done].tools_log)); }

    let store = str(app.txt(app.kar_store_dir));
    let cid = str(app.txt(job.chat_id));
    let tree_after = if answer.len > 0 && !stopped { capture_worktree_tree_sha(cwd_str, store) } else { str("") };
    let worked=if !stopped && !failed && now_ms>=started { now_ms-started } else { -1 };
    if !stopped && !failed && job.backend==7 && job.codex.redirected.len>0 {
        reconcile_command_creation(app,job,answer,tree_after,now_ms);
    }
    var activity=KarActivity {..};
    capture_turn_activity(app,job,answer,worked,activity);
    activity.plan_prompt=job.policy.planning;
    if job.policy.planning && !stopped && !failed && canvas_end(app.txt(job.prompt_text))<0 {
        activity.plan_result=plan_ready(answer);
    }
    for m in app.messages {
        if m.session_id==job.session_id && m.kar_turn==job.kar_turn && m.kind==MsgKind.UserPrompt {
            activity.goal_prompt=m.goal_prompt;
            break;
        }
    }
    let saved = if answer.len > 0 {
        kar_complete_turn_activity(store, cid, job.kar_turn, app.txt(job.runtime_name), app.txt(job.bin_name),
            cwd_str, model_str, app.txt(job.thread_id), app.txt(job.prompt_text), answer, tools_meta, tree_after,activity)
    } else { kar_acknowledge_activity(store, cid, job.kar_turn,activity) };
    agent_loop_clear(app, job.session_id);

    if sidx >= 0 {
        if saved { kar_turn_saved(app, sidx, job.kar_turn); }
        app.sessions[sidx].status = if !saved || failed { AgentStatus.Error } else if stopped { AgentStatus.Idle } else { AgentStatus.Ready };
        // The parent task card describes its first turn, even if a user
        // subsequently continues the child chat or rolls it back.
        if app.sessions[sidx].task_group>=0 && !app.sessions[sidx].task_finished && job.kar_turn==1 {
            app.sessions[sidx].task_status=app.sessions[sidx].status;
            app.sessions[sidx].task_finished=true;
        }
        app.sessions[sidx].worked_secs += elapsed;
        let unread=!app.window_focused || model_owner(app)!=job.session_id;
        if unread || app.sessions[sidx].unread {
            app.sessions[sidx].unread=unread;
            if saved { let _=save_chat_listing(app,sidx); }
        }
        if !stopped {
            notify_attention(app,
                if failed { tr(app.zh_locale, "智能体执行出错", "Agent turn failed") }
                else { tr(app.zh_locale, "智能体已完成回复", "Agent turn complete") },
                app.txt(app.sessions[sidx].title), now_ms);
        }
    }
    let canvas_done=saved && !stopped && !failed &&
        canvas_result(app.txt(job.prompt_text),answer,"completed",tools_meta);
    if canvas_done || failed { chat_reveal_cancel(app,job.session_id); }
    // Other sessions can prune their history while this process is running.
    for i in app.messages.len {
        if app.messages[i].session_id == job.session_id && app.messages[i].kar_turn == job.kar_turn &&
           app.messages[i].kind == MsgKind.UserPrompt && (stopped || failed) { app.messages[i].timestamp = app.put_txt("error"); }
        if app.messages[i].session_id!=job.session_id || app.messages[i].kar_turn!=job.kar_turn { continue; }
        if app.messages[i].tool_offset>=0 {
            app.messages[i].tool_offset=utf8_limit(answer,app.messages[i].tool_offset);
        }
        if app.messages[i].id != job.msg_id { continue; }
        app.messages[i].worked_ms=worked;
        app.messages[i].plan_result=saved && activity.plan_result;
        app.messages[i].canvas=canvas_done;
        if answer.len > 0 { app.messages[i].body = app.put_txt(answer); }
        else if stopped { app.messages[i].body = app.put_txt(tr(app.zh_locale,"已停止生成","Stopped generating")); }
        else if issue.len>0 { app.messages[i].body=app.put_txt(issue); }
        else if invalid_tools {
            app.messages[i].body = app.put_txt(tr(app.zh_locale,"工具请求不完整或超出限制，本批工具未执行。","Invalid or oversized tool request. No tools in this batch ran."));
        } else if tc_count > 0 {
            app.messages[i].body = app.put_txt(tr(app.zh_locale,"工具已关闭或达到调用上限。","Tool use is disabled or the step limit was reached."));
        } else if job.has_attachments {
            // Provider diagnostics can echo request fields, including an
            // entire base64 image or CLI input. Never copy them into chat.
            app.messages[i].body=app.put_txt(tr(app.zh_locale,"模型未返回文本，请检查附件及模型支持。","No response. Check attachment and model support."));
        } else if job.backend>=6 {
            // CLI stderr and protocol errors can echo complete arguments.
            app.messages[i].body=app.put_txt(if recheck {
                tr(app.zh_locale,"命令行登录已失效，请重新登录。","Check your CLI sign-in and try again.")
            } else if unknown_model {
                tr(app.zh_locale,"当前模型不可用，请重新选择。","This model is unavailable. Choose another.")
            } else { tr(app.zh_locale,"命令行请求失败，请检查模型和登录状态。","CLI request failed. Check your model and sign-in.") });
        } else {
            let detail = trim_slice(job.err_buf.data[..job.err_buf.len]);
            app.messages[i].body = if detail.len > 0 { app.put_txt(str("Provider error: ",detail)) }
                else { app.put_txt(str("Provider exited with code ",exit_code," and returned no text.")) };
        }
        if !stopped && !failed && answer.len>0 { app.messages[i].sent_at_s=time_ns()/1000000000; }
        app.messages[i].timestamp = if stopped { app.put_txt("stopped") } else if failed { app.put_txt("error") } else { app.put_txt(str(elapsed,"s")) };
    }
    if !saved { show_toast(app,tr(app.zh_locale,"会话记录未写入磁盘","Could not save this turn to disk"),true,now_ms); }
    else if stopped { show_toast(app,tr(app.zh_locale,"已停止生成","Stopped generating"),false,now_ms); }
    else if issue.len>0 { show_toast(app,issue,true,now_ms); }
    if job.codex.steer_body.len>0 && !job.codex.steer_warned { codex_steer_unconfirmed(app,now_ms,job.codex.steer_owns_draft); }
    if recheck { provider_login_recheck(app,job.backend,job.bin_name,now_ms); }
    cleanup_stream(app,job);
    let last = app.streams.len - 1;
    if index != last { app.streams[index] = app.streams[last]; }
    let _ = app.streams.pop();
    // Leave a different tab, worktree, document or active search untouched.
    // A finished canvas remains available in its own worktree's list.
    if canvas_done && model_owner(app)==job.session_id && app.apps_panel_open && app.apps_tab==AppsTab.Canvas &&
       app.canvas.message<0 && !app.canvas.library && app.active_editor_id!=ED_CANVAS {
        let _=canvas_select(app,job.msg_id);
    }
}

fn stop_live_ai_stream(app: AppState&, sid: i64, now_ms: i64) {
    let i = stream_index(app,sid);
    if i < 0 {
        // Between HTTP steps an approval still owns a pending Kar turn.
        let li = agent_loop_idx(app, sid);
        if li < 0 || !app.agent_loops[li].waiting_approval { return; }
        let lp = app.agent_loops[li];
        let saved = kar_acknowledge_uncertain(app.txt(app.kar_store_dir), app.txt(lp.chat_id), lp.kar_turn);
        let si = find_session_idx(app, sid);
        if si >= 0 {
            if saved { kar_turn_saved(app, si, lp.kar_turn); }
            app.sessions[si].status = if saved { AgentStatus.Idle } else { AgentStatus.Error };
            if app.sessions[si].task_group >= 0 && lp.kar_turn == 1 {
                app.sessions[si].task_status = app.sessions[si].status;
                app.sessions[si].task_finished = true;
            }
        }
        for j in app.messages.len {
            let m = app.messages[j];
            if m.session_id != sid { continue; }
            if m.id == lp.approval_msg_id { app.messages[j].approval_state = 2; }
            if m.kar_turn == lp.kar_turn { app.messages[j].timestamp = app.put_txt("stopped"); }
        }
        agent_loop_clear(app, sid);
        if !saved { show_toast(app,tr(app.zh_locale,"会话记录未写入磁盘","Could not save this turn to disk"),true,now_ms); }
        else { show_toast(app,tr(app.zh_locale,"已停止生成","Stopped generating"),false,now_ms); }
        return;
    }
    let pid = app.streams[i].proc_id;
    if pid >= 0 {
        let _ = proc_kill(pid,9);
        let _ = proc_wait(pid);
        proc_close(pid);
    }
    finish_stream(app,i,now_ms,true,0);
}

fn cancel_pending_agent_loops(app: AppState&, now_ms: i64) {
    var i = app.agent_loops.len;
    while i > 0 {
        i--;
        let lp = app.agent_loops[i];
        if lp.waiting_approval { stop_live_ai_stream(app, lp.session_id, now_ms); }
    }
}

fn ensure_session_kar_chat(app: AppState&, sidx: i64, cwd_path: const u8[:]) -> u8[>..] {
    var cid = str(app.txt(app.sessions[sidx].kar_chat_id));
    if cid.len > 0 { return cid; }
    let store = app.txt(app.kar_store_dir);
    let b = chat_backend(app,app.sessions[sidx].id);
    let model = app.txt(app.sessions[sidx].model);
    if kar_create_chat(store, backend_name(b), runtime_bin_for_backend(app, b), cwd_path, model, cid) {
        app.sessions[sidx].kar_chat_id = app.put_txt(cid);
        let _=save_chat_preferences(app,sidx);
        app.kar_total_chats++;
    } else { cid.clear(); }
    cid
}

fn execute_shell_tool_now(app: AppState&, session_id: i64, prov: ProviderKind, sh_cmd: const u8[:], cwd_path: const u8[:], now_ms: i64) {
    let si=find_session_idx(app,session_id);
    if si<0 || local_permission(app.sessions[si])==PermissionMode.PlanOnly { return; }
    var out: u8[>..] = [];
    var err: u8[>..] = [];
    let code = run_shell_sync(sh_cmd, cwd_path, out, err, 8000);
    var exit_lbl: u8[>..] = [];
    exit_lbl.append("exit ");
    format(exit_lbl, code);
    app.messages.push(ChatMsg {
        id: alloc_id(app), session_id: session_id, kar_turn: 0, kind: MsgKind.ToolRow, provider: prov,
        title: app.put_txt("Bash"), body: app.put_txt(sh_cmd), meta: app.put_txt(exit_lbl),
        delta_add: 0, delta_del: 0, timestamp: app.put_txt("now"), expanded: false,
        approval_cmd: arena_empty(), approval_state: 0,
    });
    var clean: u8[>..] = [];
    strip_ansi(if out.len > 0 { out } else { err }, clean);
    let preview = clean[..utf8_limit(clean, 2400)];
    app.messages.push(ChatMsg {
        id: alloc_id(app), session_id: session_id, kar_turn: 0, kind: MsgKind.AssistantText, provider: prov,
        title: arena_empty(),
        body: app.put_txt(if preview.len > 0 { preview } else { "(command exited with no output)" }),
        meta: arena_empty(), delta_add: 0, delta_del: 0, timestamp: app.put_txt("now"),
        expanded: true, approval_cmd: arena_empty(), approval_state: 0,
    });
    git_refresh_changes(app, cwd_path);
    let sidx = find_session_idx(app, session_id);
    if sidx >= 0 { app.sessions[sidx].status = AgentStatus.Ready; }
    let _ = now_ms;
}

// Open the file under the canonical worktree root. Darwin O_NOFOLLOW_ANY
// rejects a symlink substituted between validation and open. O_NONBLOCK
// also keeps a substituted FIFO from hanging the UI.
fn read_tool_preview(dir:const u8[:],path:const u8[:],out:u8[>..]&) -> i64 {
    out.clear();
    if dir.len==0 || path.len==0 { return -1; }
    var base:u8[>..]=[];
    if !realpath(dir,base) { return -1; }
    var rel=path;
    if path[0]=='/' {
        var end=dir.len;
        while end>0 && dir[end-1]=='/' { end--; }
        if str_starts_with(path,str(dir[..end],"/")) { rel=path[end+1..]; }
        else if base=="/" { rel=path[1..]; }
        else if str_starts_with(path,str(base,"/")) { rel=path[base.len+1..]; }
        else { return -1; }
    }
    if !document_path_ok(base,rel) { return -1; }
    let full=str(base,"/",rel);
    let size=stat_size(full,false);
    if size<0 { return -1; }
    var name=str(full,"\0");
    let fd=kar_c_open(name[0],0x21000004); // O_NOFOLLOW_ANY | O_CLOEXEC | O_NONBLOCK
    if fd<0 { return -1; }
    defer kar_c_close(fd);
    // A single extra byte distinguishes EOF from a truncated preview.
    var buf:u8[2201]=[0;2201];
    var n=0;
    while n<buf.len {
        let got=pty_read(fd,ffi::slice_ptr(buf)+(n as u64),(buf.len-n) as u64);
        if got<0 { return -1; }
        if got==0 { break; }
        n+=got;
    }
    let end=utf8_limit(buf[..n],2200);
    if !kgpui::valid_utf8(buf[..end]) { return -1; }
    for c in buf[..end] { if c==0 { return -1; } }
    out.append(buf[..end]);
    if n>end { out.append("\n... (truncated)"); }
    size
}

fn block_read_only_slash(app:AppState&,si:i64,prompt:const u8[:]) -> bool {
    let s=app.sessions[si];
    if local_permission(s)!=PermissionMode.PlanOnly { return false; }
    var end=0;
    while end<prompt.len && prompt[end]>32 { end++; }
    let cmd=prompt[..end];
    let ask=s.draft_mode==DraftMode.Ask;
    let blocked=cmd=="/rollback" || cmd=="/merge" || cmd=="/fork" || cmd=="/adapter" ||
        (cmd=="/mcp" && trim_slice(prompt[end..]).len>0) ||
        (cmd=="/orch" && trim_slice(prompt[end..])!="status") ||
        (ask && (cmd=="/sh" || cmd=="/git" || cmd=="/test" || cmd=="/check" || cmd=="/compact" ||
            (cmd=="/goal" && trim_slice(prompt[end..]).len>0 && trim_slice(prompt[end..])!="status")));
    if !blocked { return false; }
    app.messages.push(ChatMsg {id:alloc_id(app),session_id:s.id,kind:MsgKind.SystemNote,provider:s.provider,
        title:app.put_txt(tr(app.zh_locale,"只读模式已拦截命令","Blocked in read-only mode")),
        body:app.put_txt(str(tr(app.zh_locale,"未执行命令　","Command skipped   "),cmd)),
        timestamp:app.put_txt("now"),expanded:true,..});
    if !session_running(app,s.id) { app.sessions[si].status=AgentStatus.Ready; }
    true
}

// Keep extension approvals separate from shell text. A one-time approval
// authorizes this exact command in its original worktree, not later tool calls.
fn request_slash_approval(app:AppState&,si:i64,prompt:const u8[:],cwd_path:const u8[:]) -> bool {
    let s=app.sessions[si];
    if cwd_path.len==0 {
        app.messages.push(ChatMsg {id:alloc_id(app),session_id:s.id,kind:MsgKind.SystemNote,provider:s.provider,
            title:app.put_txt(tr(app.zh_locale,"请先选择工作树","Select a worktree first")),..});
        return true;
    }
    app.messages.push(ChatMsg {id:alloc_id(app),session_id:s.id,kind:MsgKind.ToolApproval,provider:s.provider,
        title:app.put_txt(tr(app.zh_locale,"允许运行这条命令吗？","Run this command?")),
        body:app.put_txt(prompt),meta:app.put_txt(path_basename(cwd_path)),timestamp:app.put_txt("now"),
        expanded:true,slash_approval_dir:app.put_txt(cwd_path),..});
    app.sessions[si].status=AgentStatus.NeedsYou;
    true
}

fn handle_slash_approval(app:AppState&,mid:i64,allow:bool,always:bool,now_ms:i64) -> bool {
    for i in app.messages.len {
        let m=app.messages[i];
        if m.id!=mid || m.kind!=MsgKind.ToolApproval || m.approval_state!=0 || m.slash_approval_dir.len==0 { continue; }
        let si=find_session_idx(app,m.session_id);
        if !allow {
            app.messages[i].approval_state=2;
            if si>=0 && !session_running(app,m.session_id) { app.sessions[si].status=AgentStatus.Ready; }
            return true;
        }
        if si<0 || app.sessions[si].worktree_id!=app.active_worktree_id ||
           app.txt(m.slash_approval_dir)!=active_worktree_dir(app) || session_running(app,m.session_id) ||
           local_permission(app.sessions[si])==PermissionMode.PlanOnly {
            show_toast(app,tr(app.zh_locale,"请在原工作树的空闲、非只读会话中确认","Approve in the original worktree when the chat is idle and writable"),false,now_ms);
            return true;
        }
        let prompt=str(app.txt(m.body));
        let cwd_path=str(app.txt(m.slash_approval_dir));
        app.messages[i].approval_state=1;
        app.sessions[si].status=AgentStatus.Ready;
        if always {
            app.sessions[si].permission=PermissionMode.FullAccess;
            let _=save_chat_preferences(app,si);
        }
        if str_starts_with(prompt,"/orch ") {
            let _=try_handle_workspace_slash_cmd(app,m.session_id,prompt,cwd_path,now_ms,true);
        } else {
            let _=try_handle_slash_tool(app,m.session_id,prompt,cwd_path,now_ms,true);
        }
        return true;
    }
    false
}

// Run local pure-K slash tools (`/sh`, `/read`, `/grep`, `/git`, `/diff`, `/check`, `/test`, `/rollback`, `/help`).
// Returns true if handled locally as a slash tool.
fn try_handle_slash_tool(app: AppState&, session_id: i64, prompt: const u8[:], cwd_path: const u8[:], now_ms: i64, approved:bool=false) -> bool {
    let sidx = find_session_idx(app, session_id);
    if sidx<0 { return false; }
    if block_read_only_slash(app,sidx,prompt) { return true; }
    let prov = app.sessions[sidx].provider;
    let perm = local_permission(app.sessions[sidx]);

    if str_eq(prompt, "/help") {
        app.messages.push(ChatMsg {
            id: alloc_id(app), session_id: session_id, kar_turn: 0, kind: MsgKind.SystemNote, provider: prov,
            title: app.put_txt(tr(app.zh_locale, "kgame 内置纯 K 本地工具", "kgame Built-in Pure-K Local Tools")),
            body: app.put_txt(str(
                "/sh <cmd>        Run shell command in active worktree (honors Permission Mode)\n",
                "/read <path>     Read a real file from the active worktree\n",
                "/grep <query>    Search code across the active repository\n",
                "/git <args>      Run any git command (e.g. /git log -n 5 --oneline)\n",
                "/diff            Summarize unstaged and staged Git changes\n",
                "/check           Auto-detect & run build check (k build / cargo / npm)\n",
                "/orch [--backend <id>] [--model <id>] <task>    Delegate a task to an enabled model\n",
                "/orch status     Show workers, providers and results\n",
                "/rollback <N>    Restore chat and file checkpoint at turn N (requires no newer edits)"
            )),
            meta: app.put_txt("kar local"), delta_add: 0, delta_del: 0, timestamp: app.put_txt("now"),
            expanded: true, approval_cmd: arena_empty(), approval_state: 0,
        });
        if sidx >= 0 { app.sessions[sidx].status = AgentStatus.Ready; }
        return true;
    }

    // All local command launchers share the same approval and plan-mode gate.
    let shell=str_starts_with(prompt,"/sh ");
    let git=str_starts_with(prompt,"/git ");
    if shell || git || str_eq(prompt,"/check") || str_eq(prompt,"/test") {
        var sh_cmd:u8[>..]=[];
        if shell { sh_cmd.append(trim_slice(prompt[4..])); }
        else if git { sh_cmd.append("git "); sh_cmd.append(trim_slice(prompt[5..])); }
        else if file_exists(str(cwd_path, "/kgame.k")) || file_exists(str(cwd_path, "/main.k")) {
            sh_cmd.append(if str_eq(prompt,"/check") && file_exists(str(cwd_path, "/Makefile")) { "make check" }
                else { "git status -sb && ls -lh target/ 2>/dev/null || true" });
        }
        else if file_exists(str(cwd_path, "/Cargo.toml")) { sh_cmd.append("cargo check"); }
        else if file_exists(str(cwd_path, "/package.json")) { sh_cmd.append("npm test"); }
        else { sh_cmd.append("git status -sb"); }
        if perm == PermissionMode.PlanOnly {
            app.messages.push(ChatMsg {
                id: alloc_id(app), session_id: session_id, kar_turn: 0, kind: MsgKind.SystemNote, provider: prov,
                title: app.put_txt(tr(app.zh_locale, "仅规划模式已拦截命令", "Blocked by Plan Only mode")),
                body: app.put_txt(str(tr(app.zh_locale,"未执行命令　","Command skipped   "),sh_cmd)),
                meta: app.put_txt(tr(app.zh_locale,"仅规划","Plan only")), delta_add: 0, delta_del: 0, timestamp: app.put_txt("now"),
                expanded: true, approval_cmd: arena_empty(), approval_state: 0,
            });
            if sidx >= 0 { app.sessions[sidx].status = AgentStatus.Ready; }
            return true;
        }
        if perm == PermissionMode.AskBeforeEdits {
            app.messages.push(ChatMsg {
                id: alloc_id(app), session_id: session_id, kar_turn: 0, kind: MsgKind.ToolApproval, provider: prov,
                title: app.put_txt(tr(app.zh_locale, "允许运行这条命令吗？", "Run this command?")),
                body: app.put_txt(str("$ ", sh_cmd)),
                meta: app.put_txt(path_basename(cwd_path)), delta_add: 0, delta_del: 0,
                timestamp: app.put_txt("now"), expanded: true,
                approval_cmd: app.put_txt(sh_cmd), approval_state: 0,
            });
            if sidx >= 0 { app.sessions[sidx].status = AgentStatus.NeedsYou; }
            return true;
        }
        execute_shell_tool_now(app, session_id, prov, sh_cmd, cwd_path, now_ms);
        return true;
    }

    if str_starts_with(prompt, "/read ") {
        let rel = trim_slice(prompt[6..]);
        var preview: u8[>..] = [];
        let size=read_tool_preview(cwd_path,rel,preview);
        let read_meta: u8[>..] = if size>=0 { str(size, " B") } else { str("unavailable") };
        app.messages.push(ChatMsg {
            id: alloc_id(app), session_id: session_id, kar_turn: 0, kind: MsgKind.ToolRow, provider: prov,
            title: app.put_txt("Read"), body: app.put_txt(rel),
            meta: app.put_txt(read_meta),
            delta_add: 0, delta_del: 0, timestamp: app.put_txt("now"), expanded: false,
            approval_cmd: arena_empty(), approval_state: 0,
        });
        if size<0 {
            preview.append(tr(app.zh_locale,"请指定当前工作树内可读的 UTF-8 文本文件。","Choose a readable UTF-8 text file in the current worktree."));
        }
        app.messages.push(ChatMsg {
            id: alloc_id(app), session_id: session_id, kar_turn: 0, kind: MsgKind.AssistantText, provider: prov,
            title: arena_empty(), body: app.put_txt(preview), meta: arena_empty(),
            delta_add: 0, delta_del: 0, timestamp: app.put_txt("now"), expanded: true,
            approval_cmd: arena_empty(), approval_state: 0,
        });
        if sidx >= 0 { app.sessions[sidx].status = AgentStatus.Ready; }
        return true;
    }

    if str_starts_with(prompt, "/grep ") {
        let q = trim_slice(prompt[6..]);
        workspace_grep(app, cwd_path, q);
        var summary: u8[>..] = [];
        format(summary, app.search_hits.len);
        summary.append(" matches for `"); summary.append(q); summary.append("`:\n");
        let show_n = min(14, app.search_hits.len);
        for i in 0..show_n {
            let h = app.search_hits[i];
            summary.append(search_text(app,h.path)); summary.push(':'); format(summary, h.line_num);
            summary.append("  "); summary.append(search_text(app,h.preview)); summary.push('\n');
        }
        app.messages.push(ChatMsg {
            id: alloc_id(app), session_id: session_id, kar_turn: 0, kind: MsgKind.ToolRow, provider: prov,
            title: app.put_txt("Grep"), body: app.put_txt(q), meta: app.put_txt(str(app.search_hits.len, " hits")),
            delta_add: 0, delta_del: 0, timestamp: app.put_txt("now"), expanded: false,
            approval_cmd: arena_empty(), approval_state: 0,
        });
        app.messages.push(ChatMsg {
            id: alloc_id(app), session_id: session_id, kar_turn: 0, kind: MsgKind.AssistantText, provider: prov,
            title: arena_empty(), body: app.put_txt(summary), meta: arena_empty(),
            delta_add: 0, delta_del: 0, timestamp: app.put_txt("now"), expanded: true,
            approval_cmd: arena_empty(), approval_state: 0,
        });
        if sidx >= 0 { app.sessions[sidx].status = AgentStatus.Ready; }
        return true;
    }

    if str_eq(prompt, "/diff") {
        var out: u8[>..] = [];
        let ok=flow_git_report(cwd_path,FLOW_DIFF,out);
        if ok && str_eq(active_worktree_dir(app),cwd_path) { schedule_git_refresh(app,now_ms); }
        let txt_out=if !ok { str(tr(app.zh_locale,"Git 差异检查失败","Git diff failed"),"\n",trim_slice(out)) }
            else if out.len>0 { str(trim_slice(out)) }
            else { str(tr(app.zh_locale,"已跟踪文件没有暂存或未暂存的变更","No staged or unstaged changes to tracked files.")) };
        app.messages.push(ChatMsg {
            id: alloc_id(app), session_id: session_id, kar_turn: 0, kind: MsgKind.AssistantText, provider: prov,
            title: arena_empty(), body: app.put_txt(txt_out), meta: arena_empty(),
            delta_add: 0, delta_del: 0, timestamp: app.put_txt("now"), expanded: true,
            approval_cmd: arena_empty(), approval_state: 0,
        });
        if sidx >= 0 { app.sessions[sidx].status = if ok { AgentStatus.Ready } else { AgentStatus.Error }; }
        return true;
    }

    if str_eq(prompt, "/rollback") || str_starts_with(prompt, "/rollback ") {
        let target_turn = if prompt.len > 10 { kar_parse_turn(prompt[10..]) } else { -1 };
        let ok = rollback_session_to_turn(app, session_id, target_turn, now_ms);
        if !ok {
            show_toast(app, tr(app.zh_locale, "回滚失败，请检查轮次、未完成的请求和新增的本地修改", "Rollback failed. Check the turn number, pending requests and newer local edits."), true, now_ms);
        }
        if sidx >= 0 { app.sessions[sidx].status = AgentStatus.Ready; }
        return true;
    }

    if str_eq(prompt, "/skills") || str_starts_with(prompt, "/skill ") {
        let previous_tree=enter_turn_integrations(app,session_id,cwd_path);
        defer bind_integration_cache(app,previous_tree);
        if app.integration_tree==INTEGRATIONS_UNAVAILABLE {
            show_toast(app,tr(app.zh_locale,"会话工作树不可用","Chat worktree unavailable"),true,now_ms);
            return true;
        }
        discover_skills(app, cwd_path);
        var rep: u8[>..] = [];
        if str_starts_with(prompt, "/skill ") {
            let name = trim_slice(prompt[7..]);
            if !read_skill_body(app, name, rep) { rep.append(str("Skill not found: ", name)); }
        } else if app.skills.len == 0 {
            rep.append("No SKILL.md files found under `.kwrok/skills/`, `.agents/skills/`, or `~/.kwrok/skills/`.");
        } else {
            for sk in app.skills {
                rep.append(str("- ", app.txt(sk.name), if sk.enabled { " (" } else { " [disabled] (" }, if sk.scope == 0 { "project" } else { "global" }, "): ", app.txt(sk.desc), "\n"));
            }
        }
        app.messages.push(ChatMsg {
            id: alloc_id(app), session_id: session_id, kar_turn: 0, kind: MsgKind.SystemNote, provider: prov,
            title: app.put_txt("Skills"), body: app.put_txt(rep), meta: app.put_txt(str(app.skills.len, " skills")),
            timestamp: app.put_txt("now"), expanded: true, ..
        });
        return true;
    }

    if str_eq(prompt, "/mcp") || str_starts_with(prompt, "/mcp ") {
        let previous_tree=enter_turn_integrations(app,session_id,cwd_path);
        defer bind_integration_cache(app,previous_tree);
        if app.integration_tree==INTEGRATIONS_UNAVAILABLE {
            show_toast(app,tr(app.zh_locale,"会话工作树不可用","Chat worktree unavailable"),true,now_ms);
            return true;
        }
        let arg = if prompt.len > 5 { trim_slice(prompt[5..]) } else { "" };
        let execute=str_eq(arg,"refresh") || str_starts_with(arg,"call ");
        if execute && !approved && perm==PermissionMode.AskBeforeEdits {
            return request_slash_approval(app,sidx,prompt,cwd_path);
        }
        var rep: u8[>..] = [];
        if str_eq(arg, "refresh") || app.mcp_servers.len == 0 {
            load_mcp_configs(app, cwd_path);
            // Listing configured servers must not start a process in restricted chats.
            if perm==PermissionMode.FullAccess || (approved && arg=="refresh") {
                for i in app.mcp_servers.len { let _ = mcp_refresh_server_tools(app, i, cwd_path); }
            }
        }
        if str_starts_with(arg, "call ") {
            let rest = trim_slice(arg[5..]);
            var sp1: i64 = 0;
            while sp1 < rest.len && rest[sp1] != ' ' { sp1++; }
            let srv = rest[..sp1];
            let rem = trim_slice(rest[sp1..]);
            var sp2: i64 = 0;
            while sp2 < rem.len && rem[sp2] != ' ' { sp2++; }
            let tool = rem[..sp2];
            let jargs = trim_slice(rem[sp2..]);
            let _ = mcp_call_tool(app, srv, tool, jargs, cwd_path, rep);
        } else if app.mcp_servers.len == 0 {
            rep.append("No MCP servers configured in `~/.kwrok/mcp.json` or `.kwrok/mcp.json`.");
        } else {
            for srv in app.mcp_servers {
                rep.append(str("- ", app.txt(srv.name), " [", if srv.transport == 1 { "http" } else { "stdio" }, "] ",
                               if !srv.enabled { str("disabled") } else if srv.connected { str("connected · ", srv.tool_count, " tools") } else { str("configured") }, "\n"));
            }
        }
        app.messages.push(ChatMsg {
            id: alloc_id(app), session_id: session_id, kar_turn: 0, kind: MsgKind.SystemNote, provider: prov,
            title: app.put_txt("MCP Servers"), body: app.put_txt(rep), meta: app.put_txt(str(app.mcp_tools.len, " tools")),
            timestamp: app.put_txt("now"), expanded: true, ..
        });
        return true;
    }

    if command_token(prompt,"/goal") {
        let cmd=turn_command(prompt);
        if cmd.kind!=TurnPrefix.GoalControl { return false; }
        return handle_goal_slash(app, session_id, prompt[cmd.start..], cwd_path, now_ms);
    }

    if str_eq(prompt, "/compact") || str_starts_with(prompt, "/compact ") {
        let keep = if prompt.len > 9 { max(1, parse_i64_prefix(trim_slice(prompt[9..]))) } else { 2 };
        var rep: u8[>..] = [];
        let _ = compact_session_context(app, session_id, keep, rep);
        app.messages.push(ChatMsg {
            id: alloc_id(app), session_id: session_id, kar_turn: 0, kind: MsgKind.SystemNote, provider: prov,
            title: app.put_txt(tr(app.zh_locale, "上下文压缩", "Context Compaction")),
            body: app.put_txt(rep), meta: app.put_txt("compact"), timestamp: app.put_txt("now"), expanded: true, ..
        });
        return true;
    }

    if str_starts_with(prompt, "/search-chats ") {
        let q = trim_slice(prompt[14..]);
        var hits: TranscriptHit[>..<] = [];
        let n = search_kar_transcripts(app, app.txt(app.kar_store_dir), q, 20, hits);
        var rep: u8[>..] = [];
        if n == 0 { rep.append(str("No persisted Kar turns matched `", q, "`.")); }
        else {
            for h in hits {
                rep.append(str("- `", app.txt(h.chat_id), "` #", h.turn, " (", app.txt(h.model), "): ", app.txt(h.snippet), "\n"));
            }
        }
        app.messages.push(ChatMsg {
            id: alloc_id(app), session_id: session_id, kar_turn: 0, kind: MsgKind.SystemNote, provider: prov,
            title: app.put_txt(str("Transcript Search (", n, ")")), body: app.put_txt(rep), meta: app.put_txt("search"),
            timestamp: app.put_txt("now"), expanded: true, ..
        });
        return true;
    }

    if str_eq(prompt, "/web-errors") || str_eq(prompt, "/web-dom") {
        var rep: u8[>..] = [];
        let _ = browser_probe_summary_for_agent(app, cwd_path, "", rep);
        app.messages.push(ChatMsg {
            id: alloc_id(app), session_id: session_id, kar_turn: 0, kind: MsgKind.SystemNote, provider: prov,
            title: app.put_txt("Browser Diagnostics"), body: app.put_txt(rep), meta: app.put_txt("webkit"),
            timestamp: app.put_txt("now"), expanded: true, ..
        });
        return true;
    }

    if str_eq(prompt, "/adapters") || str_starts_with(prompt, "/adapter ") {
        if !approved && perm==PermissionMode.AskBeforeEdits && str_starts_with(prompt,"/adapter ") {
            return request_slash_approval(app,sidx,prompt,cwd_path);
        }
        if app.cli_adapters.len == 0 { load_cli_adapters(app); }
        var rep: u8[>..] = [];
        if str_starts_with(prompt, "/adapter ") {
            let rest = trim_slice(prompt[9..]);
            var sp: i64 = 0;
            while sp < rest.len && rest[sp] != ' ' { sp++; }
            let aid = rest[..sp];
            let subp = trim_slice(rest[sp..]);
            var ans: u8[>..] = []; var th: u8[>..] = []; var er: u8[>..] = [];
            if run_cli_adapter_once(app, aid, cwd_path, "", subp, "", ans, th, er) { rep.append(ans); }
            else { rep.append(if er.len > 0 { er } else { str("Adapter failed") }); }
        } else {
            for ad in app.cli_adapters {
                rep.append(str("- ", app.txt(ad.id), " (", app.txt(ad.name), ") [", cli_protocol_name(ad.protocol), "] ",
                               if ad.available { str("READY: ", app.txt(ad.resolved_path)) } else { str("not installed") }, "\n"));
            }
        }
        app.messages.push(ChatMsg {
            id: alloc_id(app), session_id: session_id, kar_turn: 0, kind: MsgKind.SystemNote, provider: prov,
            title: app.put_txt("CLI Adapters"), body: app.put_txt(rep), meta: app.put_txt("cli"),
            timestamp: app.put_txt("now"), expanded: true, ..
        });
        return true;
    }

    false
}

// Workspace-mutating slash commands (/fork, /merge, /orch) kept separate from try_handle_slash_tool
// so read/tool slash checks never transitively mutate editor buffers.
fn try_handle_workspace_slash_cmd(app: AppState&, session_id: i64, prompt: const u8[:], cwd_path: const u8[:], now_ms: i64, approved:bool=false) -> bool {
    let sidx = find_session_idx(app, session_id);
    if sidx < 0 { return false; }
    if block_read_only_slash(app,sidx,prompt) { return true; }
    let prov = app.sessions[sidx].provider;

    if str_eq(prompt, "/fork") || str_starts_with(prompt, "/fork ") {
        let arg = if prompt.len > 6 { trim_slice(prompt[6..]) } else { "" };
        let at = if arg.len > 0 { kar_parse_turn(arg) } else { app.sessions[sidx].kar_turns };
        var nsid: i64 = -1;
        let ok = at >= 0 && kar_fork_chat_to_worktree(app, session_id, at, -1, "", now_ms, nsid);
        if !ok { show_toast(app, tr(app.zh_locale, "分叉对话失败", "Failed to fork chat"), true, now_ms); }
        return true;
    }

    if str_eq(prompt, "/merge") || str_starts_with(prompt, "/merge ") {
        let arg = if prompt.len > 7 { trim_slice(prompt[7..]) } else { "" };
        let mode = if str_contains_ci(arg, "squash") { WT_MERGE_SQUASH }
            else if str_contains_ci(arg, "cherry") { WT_MERGE_CHERRYPICK }
            else { WT_MERGE_STANDARD };
        let cleanup = str_contains_ci(arg, "--cleanup");
        var rep: u8[>..] = [];
        let ok = worktree_merge_into_primary(app, app.active_worktree_id, mode, cleanup, now_ms, rep);
        app.messages.push(ChatMsg {
            id: alloc_id(app), session_id: session_id, kar_turn: 0, kind: MsgKind.SystemNote, provider: prov,
            title: app.put_txt(if ok { tr(app.zh_locale, "工作树合流完成", "Worktree Merged") } else { tr(app.zh_locale, "工作树合流失败", "Worktree Merge Failed") }),
            body: app.put_txt(rep), meta: app.put_txt("merge"), timestamp: app.put_txt("now"), expanded: true, ..
        });
        return true;
    }

    if str_starts_with(prompt,"/orch") && (prompt.len==5 || prompt[5]<=32) {
        let arg = trim_slice(prompt[5..]);
        var rep: u8[>..] = [];
        if str_eq(arg, "status") {
            orch_format_json(app, -1, rep);
        } else {
            var choice=ModelRef {..};
            let task=orch_slash_task(app,session_id,arg,choice);
            if task<0 {
                rep.append(tr(app.zh_locale,"请选择已启用的模型并填写任务。","Choose an enabled model and provide a task."));
                rep.append("\n/orch [--backend <id>] [--model <id>] <task>");
            } else if !approved && local_permission(app.sessions[sidx])==PermissionMode.AskBeforeEdits {
                // Pin the resolved destination in the approval. Reparse and
                // recheck it when approved, even if a default has since changed.
                let b=choice.backend;
                let cmd=if b<0 { str("/orch ",arg) } else {
                    let name=if provider_login_backend(b) { str(provider_cli_name(b)) } else { str(b) };
                    str("/orch --backend ",name," --model ",app.txt(choice.id)," -- ",arg[task..])
                };
                return request_slash_approval(app,sidx,cmd,cwd_path);
            } else {
                let _ = orch_agent_tool_spawn(app,session_id,cwd_path,arg[task..],"worker",now_ms,rep,choice);
            }
        }
        app.messages.push(ChatMsg {
            id: alloc_id(app), session_id: session_id, kar_turn: 0, kind: MsgKind.SystemNote, provider: prov,
            title: app.put_txt("Orchestrator"), body: app.put_txt(rep), meta: app.put_txt("orch"),
            timestamp: app.put_txt("now"), expanded: true, ..
        });
        return true;
    }

    false
}

fn rollback_session_to_turn(app: AppState&, session_id: i64, keep_turn: i64, now_ms: i64, restore_files: bool = true) -> bool {
    let sidx = find_session_idx(app, session_id);
    if sidx < 0 || session_running(app,session_id) || keep_turn < 0 { return false; }
    if restore_files && local_permission(app.sessions[sidx])==PermissionMode.PlanOnly { return false; }
    let cid = app.txt(app.sessions[sidx].kar_chat_id);
    if cid.len == 0 { return false; }
    let store = app.txt(app.kar_store_dir);
    let wi = find_worktree_idx(app, app.sessions[sidx].worktree_id);
    let cwd = if wi >= 0 { str(app.txt(app.worktrees[wi].path)) } else { str("") };
    var restored_sha: u8[>..] = [];
    if !kar_rollback_dual_track(store, cid, cwd, keep_turn, restore_files, restored_sha, app.sessions[sidx].kar_turns) { return false; }
    agent_loop_clear(app, session_id);
    kar_turn_saved(app, sidx, keep_turn);
    app.sessions[sidx].kar_thread_id = arena_empty();
    if app.sessions[sidx].compacted_through_turn > keep_turn {
        app.sessions[sidx].compacted_through_turn = 0;
        app.sessions[sidx].compact_summary = arena_empty();
        let _ = save_session_compaction(app, sidx);
    }
    // Remember that the truncated CLI thread must not resume after relaunch.
    if app.sessions[sidx].model.len>0 { let _=save_model_choice(app,sidx); }

    // Prune in-memory transcript messages strictly after `keep_turn` for this session
    var kept: ChatMsg[>..<] = [];
    for m in app.messages {
        if m.session_id == session_id && m.kar_turn > keep_turn { continue; }
        kept.push(m);
    }
    app.messages.clear();
    for m in kept { app.messages.push(m); }

    let zh = app.zh_locale;
    let file_note = if restored_sha.len >= 7 {
        if zh { str("工作区文件已还原到检查点 `", restored_sha[..7], "`。") }
        else { str("Workspace files restored to checkpoint `", restored_sha[..7], "`.") }
    } else { str(tr(zh, "工作区文件未改动。", "Workspace files were left unchanged.")) };
    let note = if zh { str("对话已回滚至第 ", keep_turn, " 轮。", file_note) }
        else { str("Chat rolled back to turn ", keep_turn, ". ", file_note) };
    app.messages.push(ChatMsg {
        id: alloc_id(app), session_id: session_id, kar_turn: keep_turn, kind: MsgKind.SystemNote,
        provider: app.sessions[sidx].provider,
        title: app.put_txt(tr(zh, "对话回滚完成", "Chat rollback complete")),
        body: app.put_txt(note),
        meta: app.put_txt(str("turn #", keep_turn)), delta_add: 0, delta_del: 0,
        timestamp: app.put_txt("now"), expanded: true, approval_cmd: arena_empty(), approval_state: 0,
    });
    if restored_sha.len > 0 { schedule_git_refresh(app, now_ms); }
    show_toast(app, if restored_sha.len > 0 { tr(zh, "已回滚对话并还原工作区文件", "Chat and workspace files restored") }
        else { tr(zh, "已回滚对话，工作区文件未改动", "Chat rolled back. Workspace files unchanged.") }, false, now_ms);
    true
}

// Start a REAL streaming AI turn via Kar atomic reservation + curl SSE / local Agent CLI!
fn discard_unsent_prompt(app: AppState&, sid: i64, prompt: const u8[:]) {
    let last = app.messages.len-1;
    if last < 0 { return; }
    let m = app.messages[last];
    if m.session_id == sid && m.kind == MsgKind.UserPrompt && m.kar_turn == 0 && str_eq(app.txt(m.body),prompt) {
        let _ = app.messages.pop();
    }
}

fn stream_launch_error(app: AppState&, job: LiveAiStream, mi: i64, si: i64, detail: const u8[:]) {
    cleanup_stream(app,job);
    if kar_acknowledge_uncertain(app.txt(app.kar_store_dir),app.txt(job.chat_id),job.kar_turn) {
        kar_turn_saved(app, si, job.kar_turn);
    }
    let error_stamp = app.put_txt("error");
    for i in mi {
        let m = app.messages[i];
        if m.session_id == job.session_id && m.kar_turn == job.kar_turn && m.kind == MsgKind.UserPrompt {
            app.messages[i].timestamp = error_stamp;
        }
    }
    app.messages[mi].timestamp = error_stamp;
    app.messages[mi].canvas=false;
    app.messages[mi].body = app.put_txt(detail);
    app.sessions[si].status = AgentStatus.Error;
    if app.sessions[si].task_group >= 0 && job.kar_turn == 1 {
        app.sessions[si].task_status = AgentStatus.Error;
        app.sessions[si].task_finished = true;
    }
}

fn run_assistant_turn(app: AppState&, session_id: i64, prompt: const u8[:], cwd_path: const u8[:], now_ms: i64) -> bool {
    run_turn_impl(app,session_id,prompt,cwd_path,now_ms,-1,[],"")
}

// Mode prefixes belong to the composer. Never route their body through the
// local command dispatcher, even if the first word of the task is /sh.
fn run_mode_turn(app:AppState&,sid:i64,text:const u8[:],cmd:TurnCommand,cwd:const u8[:],now:i64,
                 mid:i64,files:const TurnFile[:],data:const u8[:]) -> bool {
    let si=find_session_idx(app,sid);
    if si<0 { return false; }
    if cmd.kind==TurnPrefix.InvalidGoal {
        discard_unsent_prompt(app,sid,text);
        show_toast(app,tr(app.zh_locale,"请输入目标，预算须为正整数","Enter a goal and use a positive integer for the token budget"),true,now);
        return false;
    }
    if cmd.kind==TurnPrefix.Goal && active_plan(app.sessions[si]) {
        discard_unsent_prompt(app,sid,text);
        show_toast(app,tr(app.zh_locale,"请先退出计划模式，再设置目标","Leave Plan mode before starting a goal"),false,now);
        return false;
    }
    if cmd.kind==TurnPrefix.Goal && block_read_only_slash(app,si,text) { return true; }
    let body=text[cmd.start..cmd.end];
    let old=app.sessions[si];
    if cmd.kind==TurnPrefix.Plan {
        app.sessions[si].planning=true;
        app.sessions[si].draft_mode=DraftMode.Normal;
        if body.len==0 {
            discard_unsent_prompt(app,sid,text);
            return true;
        }
    } else {
        // Retrying the stripped Goal bubble must not silently reset its budget.
        if cmd.budget==0 && old.goal.token_budget>0 && app.txt(old.goal.objective)==body &&
           old.goal.status!=GoalStatus.Complete {
            app.sessions[si].goal.status=GoalStatus.Active;
        } else {
            app.sessions[si].goal=ChatGoal {status:GoalStatus.Active,objective:app.put_txt(body),token_budget:cmd.budget,..};
        }
        app.sessions[si].draft_mode=DraftMode.Goal;
    }
    let last=app.messages.len-1;
    if last>=0 && app.messages[last].kind==MsgKind.UserPrompt && app.messages[last].kar_turn==0 &&
       app.messages[last].session_id==sid && trim_slice(app.txt(app.messages[last].body))==text {
        app.messages[last].body=app.put_txt(body);
        app.messages[last].goal_prompt=cmd.kind==TurnPrefix.Goal;
    }
    if !run_turn_direct(app,sid,body,cwd,now,mid,files,data) {
        app.sessions[si].goal=old.goal;
        app.sessions[si].planning=old.planning;
        app.sessions[si].draft_mode=old.draft_mode;
        return false;
    }
    if cmd.kind==TurnPrefix.Goal {
        // The submitted job owns this turn's mode. Future drafts are plain
        // messages and carry the saved objective as context until paused.
        app.sessions[si].draft_mode=DraftMode.Normal;
        if !save_session_goal(app,si) {
            show_toast(app,tr(app.zh_locale,"消息已发送，目标未能保存","Message sent, but the goal could not be saved"),true,now);
        }
    }
    true
}

fn run_turn_impl(app: AppState&, session_id: i64, prompt: const u8[:], cwd_path: const u8[:], now_ms: i64,
                 user_msg_id:i64,files:const TurnFile[:],data:const u8[:]) -> bool {
    let clean_prompt = trim_slice(prompt);
    if clean_prompt.len == 0 { return false; }

    if session_running(app,session_id) {
        show_toast(app,tr(app.zh_locale,"此会话正在生成回复","This chat is already running"),false,now_ms);
        return false;
    }
    let cmd=turn_command(clean_prompt);
    if cmd.kind==TurnPrefix.Plan || cmd.kind==TurnPrefix.Goal || cmd.kind==TurnPrefix.InvalidGoal {
        return run_mode_turn(app,session_id,clean_prompt,cmd,cwd_path,now_ms,user_msg_id,files,data);
    }
    // Built-in workspace slash tools also work offline.
    if files.len == 0 && clean_prompt[0] == '/' {
        if try_handle_workspace_slash_cmd(app, session_id, clean_prompt, cwd_path, now_ms) { return true; }
        if try_handle_slash_tool(app, session_id, clean_prompt, cwd_path, now_ms) { return true; }
    }
    run_turn_direct(app, session_id, clean_prompt, cwd_path, now_ms, user_msg_id, files, data)
}

fn run_turn_direct(app: AppState&, session_id: i64, prompt: const u8[:], cwd_path: const u8[:], now_ms: i64,
                   user_msg_id:i64,files:const TurnFile[:],data:const u8[:],approved_plan:Span=Span {0,0},
                   studio_revision:i64= -1) -> bool {
    let clean_prompt = trim_slice(prompt);
    if clean_prompt.len == 0 { return false; }
    if session_running(app,session_id) {
        show_toast(app,tr(app.zh_locale,"此会话正在生成回复","This chat is already running"),false,now_ms);
        return false;
    }

    let sidx = find_session_idx(app, session_id);
    if sidx < 0 { return false; }

    let backend = chat_backend(app,session_id);
    let prov = backend_to_provider(backend);

    if !provider_turn_ready(app,backend) {
        app.sessions[sidx].status = AgentStatus.NeedsYou;
        discard_unsent_prompt(app,session_id,clean_prompt);
        let name = backend_name(backend);
        if app.messages.len > 0 {
            let prior = app.messages[app.messages.len-1];
            if prior.kind == MsgKind.SetupHint && prior.session_id == session_id && str_eq(app.txt(prior.meta),name) { return false; }
        }
        app.messages.push(ChatMsg {
            id: alloc_id(app), session_id: session_id, kind: MsgKind.SetupHint, provider: prov,
            title: app.put_txt(str(name,tr(app.zh_locale," 暂不可用"," is unavailable"))),
            body: app.put_txt(tr(app.zh_locale,
                "消息未发送。请在设置中检查服务商配置，或切换到可用模型。你也可以输入 /help 查看本地命令。",
                "Message not sent. Check provider settings or choose an available model. Type /help for local commands.")),
            meta: app.put_txt(name), timestamp: app.put_txt("now"), expanded: true, ..
        });
        return false;
    }

    if goal_budget_exceeded(app, session_id) {
        discard_unsent_prompt(app, session_id, clean_prompt);
        app.sessions[sidx].status = AgentStatus.NeedsYou;
        show_toast(app, tr(app.zh_locale, "已达目标 Token 预算上限，请用 /goal 调整预算", "Goal token budget reached; update via /goal"), true, now_ms);
        return false;
    }

    // 3. Atomic Kar turn reservation + Git tree_before snapshot (`~/.kar-k/k-v1/chat-<id>/<N>` = status: pending)
    // Text, attachments and continuations resolve the same ID as the picker.
    let model_str = str(menu_model(app,session_id,backend));
    if !usable_model_id(app,backend,model_str) {
        discard_unsent_prompt(app,session_id,clean_prompt);
        show_toast(app,tr(app.zh_locale,"请检查模型 ID","Check the model ID"),true,now_ms);
        return false;
    }
    if backend<=4 && !turn_endpoint_ok(trim_slice(app.txt(app.provider_cfg.endpoints[backend]))) {
        discard_unsent_prompt(app,session_id,clean_prompt);
        show_toast(app,tr(app.zh_locale,"请使用 HTTPS 或本机接口","Use HTTPS or a loopback endpoint"),true,now_ms);
        return false;
    }
    let same_provider=app.sessions[sidx].provider==prov;
    let thread_str=if same_provider { str(app.txt(app.sessions[sidx].kar_thread_id)) } else { str("") };
    if backend>=6 && thread_str.len>0 && !model_id_ok(thread_str) {
        discard_unsent_prompt(app,session_id,clean_prompt);
        show_toast(app,tr(app.zh_locale,"无法继续此 CLI 会话，请新建对话","Invalid CLI session ID. Start a new chat."),true,now_ms);
        return false;
    }
    if !same_provider { app.sessions[sidx].kar_thread_id=arena_empty(); }
    app.sessions[sidx].provider=prov;
    app.sessions[sidx].model = app.put_txt(model_str);
    let cid = ensure_session_kar_chat(app, sidx, cwd_path);
    let store = app.txt(app.kar_store_dir);
    let rt_name = backend_name(backend);
    let bin_str = str(runtime_bin_for_backend(app, backend));
    let tree_before = capture_worktree_tree_sha(cwd_path, store);

    let reserved_turn = if cid.len > 0 { kar_reserve_turn_with_tree(store,cid,clean_prompt,rt_name,bin_str,cwd_path,model_str,thread_str,tree_before,files.len,studio_revision) } else { -1 };
    if reserved_turn <= 0 {
        // The pending turn may still belong to another running app.
        discard_unsent_prompt(app,session_id,clean_prompt);
        if studio_revision>=0 { return false; }
        app.sessions[sidx].status = AgentStatus.NeedsYou;
        show_toast(app,tr(app.zh_locale,"无法写入此会话或仍有未完成的请求。消息未发送","Could not reserve this chat. Check pending turns and storage. Message was not sent."),true,now_ms);
        return false;
    }

    // UI callers add their prompt before launch. Headless callers may not,
    // and HTTP backends build their input entirely from the transcript.
    let last_i = app.messages.len - 1;
    if last_i >= 0 && app.messages[last_i].session_id == session_id &&
       app.messages[last_i].kind == MsgKind.UserPrompt && app.messages[last_i].kar_turn == 0 &&
       str_eq(trim_slice(app.txt(app.messages[last_i].body)), clean_prompt) {
        app.messages[last_i].kar_turn = reserved_turn;
        app.messages[last_i].plan_prompt=active_plan(app.sessions[sidx]);
        app.messages[last_i].attachment_total=files.len;
    } else if backend < 6 {
        app.messages.push(ChatMsg {
            id: alloc_id(app), session_id: session_id, kar_turn: reserved_turn, kind: MsgKind.UserPrompt, sent_at_s:time_ns()/1000000000,
            provider: prov, title: app.put_txt("You"), body: app.put_txt(clean_prompt),
            timestamp: app.put_txt("now"), expanded: true,
            goal_prompt:app.sessions[sidx].draft_mode==DraftMode.Goal, plan_prompt:active_plan(app.sessions[sidx]), attachment_total:files.len, ..
        });
    }

    // Push live streaming AssistantText placeholder message
    let msg_idx = app.messages.len;
    app.messages.push(ChatMsg {
        id: alloc_id(app), session_id: session_id, kar_turn: reserved_turn,
        kind: MsgKind.AssistantText, provider: prov,
        title: arena_empty(), body: arena_empty(), meta: app.sessions[sidx].model,
        delta_add: 0, delta_del: 0, timestamp: app.put_txt("streaming"), expanded: true,
        approval_cmd: arena_empty(), approval_state: 0, canvas:canvas_end(clean_prompt)>0,
    });
    app.sessions[sidx].status = AgentStatus.Working;

    // Validate once against this model's latest CLI catalogue. Settings
    // changed while waiting for initialize must not alter an in-flight job.
    let tuning=model_tuning(app,session_id,backend,model_str);
    var job = LiveAiStream {
        backend: backend, session_id: session_id, msg_id: app.messages[msg_idx].id,
        kar_turn: reserved_turn, started_ms: now_ms, chat_id: app.sessions[sidx].kar_chat_id,
        runtime_name: app.put_txt(rt_name), bin_name: app.put_txt(bin_str),
        cwd_path: app.put_txt(cwd_path), model_name: app.sessions[sidx].model,
        prompt_text: app.put_txt(clean_prompt), thread_id: app.sessions[sidx].kar_thread_id,
        policy:turn_policy(app.sessions[sidx]), tuning:tuning, start_tree:app.put_txt(tree_before), ..
    };

    var argv: u8[>..] = [];
    // A custom chat store may be inside the repository. Never stage
    // credentials or HTTP request bodies alongside chat records.
    // Modern Codex clients expose incremental events over local stdio.
    // Keep exec for older clients without a catalog. Never replay a failed
    // turn on a second transport, since tools might already have run.
    let rpc=backend==7 && app.codex_models.count>0;
    let private_input=backend<6 || files.len>0 || rpc || backend==GROK_BACKEND;
    let private_dir=if private_input { turn_private_dir() } else { str("") };
    if private_input {
        if private_dir.len==0 {
            stream_launch_error(app,job,msg_idx,sidx,"Could not create private request storage.");
            return false;
        }
        job.turn_dir=app.put_txt(private_dir);
        job.has_attachments=files.len>0;
    }
    if backend>=6 {
        // Finder does not inherit the interactive shell PATH. Use the same
        // interpreter lookup as the status check, keeping the caller's tools.
        var inherited:u8[>..]=[];
        var path=provider_cli_path(bin_str);
        if env("PATH",inherited) && inherited.len>0 { path.push(':'); path.append(inherited); }
        argv_push(argv,"/usr/bin/env");
        argv_push(argv,path);
    }
    // API transports include the current goal in their system context. CLI
    // sessions need the same context on follow-ups, including after switching
    // providers. Keep the reminder out of the transcript and Kar turn files.
    let goal=app.sessions[sidx].goal;
    var contextual:u8[>..]=[];
    if backend>=6 && approved_plan.len>0 && thread_str.len==0 {
        // A newly selected CLI cannot resume another provider's thread.
        contextual=str(clean_prompt,"\n\n",plan_document(app.txt(approved_plan)));
    } else if backend>=6 && goal.status==GoalStatus.Active && goal.objective.len>0 && app.txt(goal.objective)!=clean_prompt {
        contextual=str("Active user goal:\n",app.txt(goal.objective),"\n\nCurrent user message:\n",clean_prompt);
    }
    if backend>=6 && thread_str.len==0 && game_is_project(cwd_path) {
        let request=if contextual.len>0 { str(contextual) } else { str(clean_prompt) };
        contextual=str("kgame project. Keep gameplay in KX with fixed ticks. Run the Linux simulation only via KRun. Preserve native player input and snapshot compatibility. See AGENTS.md for tests.\n\n",request);
    }
    let cli_prompt=if contextual.len>0 { contextual[..] } else { clean_prompt };
    if rpc {
        if !codex_start(job,argv,private_dir,bin_str,cli_prompt,files,data) {
            stream_launch_error(app,job,msg_idx,sidx,"Could not prepare the Codex connection.");
            return false;
        }
    } else if backend>=6 {
        if !turn_cli_argv(argv,private_dir,backend,bin_str,model_str,thread_str,cli_prompt,files,data,
                          job.policy,false,job.tuning) {
            stream_launch_error(app,job,msg_idx,sidx,"Could not prepare attachments for the CLI.");
            return false;
        }
    } else {
        // Real HTTPS/SSE via `/usr/bin/curl -sS -N --no-buffer -K <cfg_file>` (API key never in argv!)
        var payload: u8[>..] = [];
        build_turn_payload(app,backend,session_id,model_str,cwd_path,payload,user_msg_id,reserved_turn,files,data);
        let req_path = str(private_dir,"/payload");
        let cfg_path = str(private_dir,"/config");
        if !write_file_atomic(req_path,payload) || !chmod(req_path,384) {
            let _ = delete_file(req_path);
            stream_launch_error(app,job,msg_idx,sidx,"error: failed to write request payload file");
            return false;
        }
        let custom_url = trim_slice(app.txt(app.provider_cfg.endpoints[backend]));
        let api_key = provider_key_for_backend(app, backend);
        var url: u8[>..] = [];
        var cfg: u8[>..] = [];
        if backend == 0 {
            url.append(if custom_url.len > 0 { custom_url } else { "https://api.anthropic.com/v1/messages" });
            cfg.append("header = \"content-type: application/json\"\n");
            cfg.append("header = \"anthropic-version: 2023-06-01\"\n");
            cfg.append("header = \"x-api-key: "); cfg.append(api_key); cfg.append("\"\n");
        } else if backend == 1 {
            url.append(if custom_url.len > 0 { custom_url } else { "https://api.openai.com/v1/chat/completions" });
            cfg.append("header = \"content-type: application/json\"\n");
            cfg.append("header = \"Authorization: Bearer "); cfg.append(api_key); cfg.append("\"\n");
        } else if backend == 2 {
            url.append(if custom_url.len > 0 { custom_url } else { "https://openrouter.ai/api/v1/chat/completions" });
            cfg.append("header = \"content-type: application/json\"\n");
            cfg.append("header = \"Authorization: Bearer "); cfg.append(api_key); cfg.append("\"\n");
            cfg.append("header = \"HTTP-Referer: https://github.com/kense-labs/kgame\"\n");
            cfg.append("header = \"X-Title: kgame\"\n");
        } else if backend == 3 {
            url.append(if custom_url.len > 0 { custom_url } else { "https://api.deepseek.com/v1/chat/completions" });
            cfg.append("header = \"content-type: application/json\"\n");
            cfg.append("header = \"Authorization: Bearer "); cfg.append(api_key); cfg.append("\"\n");
        } else if backend == 4 {
            url.append(gemini_stream_url(custom_url,model_str));
            cfg.append("header = "); json::format_string(cfg,str("x-goog-api-key: ",api_key)); cfg.push('\n');
            cfg.append("header = \"content-type: application/json\"\n");
        } else {
            let obase = app.txt(app.provider_cfg.ollama_url);
            url.append(if obase.len > 0 { obase } else { "http://127.0.0.1:11434" });
            url.append("/api/chat");
            cfg.append("header = \"content-type: application/json\"\n");
        }
        cfg.append("header = \"Expect:\"\n");
        cfg.append("url = "); json::format_string(cfg, url); cfg.push('\n');
        cfg.append("data-binary = "); json::format_string(cfg, str("@", req_path)); cfg.push('\n');
        if !write_file_atomic(cfg_path,cfg) || !chmod(cfg_path,384) {
            let _ = delete_file(cfg_path);
            let _ = delete_file(req_path);
            stream_launch_error(app,job,msg_idx,sidx,"error: failed to write curl config file");
            return false;
        }
        argv_push(argv, "/usr/bin/curl");
        argv_push(argv,"-q"); // Ignore user curl configuration for private, single-target requests.
        argv_push(argv,"--globoff");
        argv_push(argv,"--proto"); argv_push(argv,"=https,http");
        argv_push(argv, "-sS");
        argv_push(argv, "-N");
        argv_push(argv, "--no-buffer");
        argv_push(argv, "--max-time");
        argv_push(argv, "180");
        argv_push(argv, "-K");
        argv_push(argv, cfg_path);
        argv_finish(argv);
    }

    let pid = proc_spawn_ex(argv, cwd_path, "", true, "", true, true);
    if pid < 0 {
        stream_launch_error(app,job,msg_idx,sidx,"Could not launch the provider process.");
        return false;
    }

    job.proc_id = pid;
    if studio_revision<0 && app.sessions[sidx].task_group<0 && session_id==app.composer_session {
        remember_chat_model(app,backend,job.model_name);
    }
    app.streams.push(job);
    true
}

// Launch the next HTTP streaming step inside an active multi-step direct-model Agent Loop,
// reusing the same reserved Kar turn number until the model yields a final non-tool answer.
fn launch_agent_continuation_step(app: AppState&, loop_idx: i64, now_ms: i64) -> bool {
    if loop_idx < 0 || loop_idx >= app.agent_loops.len { return false; }
    let lp = app.agent_loops[loop_idx];
    let si = find_session_idx(app, lp.session_id);
    if si < 0 || lp.backend >= 6 || !backend_is_ready(app,lp.backend) { return false; }
    let cwd_path = str(app.txt(lp.cwd_path));
    let model_str = str(app.txt(lp.model_name));
    let prov = backend_to_provider(lp.backend);

    let msg_idx = app.messages.len;
    app.messages.push(ChatMsg {
        id: alloc_id(app), session_id: lp.session_id, kar_turn: lp.kar_turn,
        kind: MsgKind.AssistantText, provider: prov,
        title: arena_empty(), body: arena_empty(), meta: lp.model_name,
        timestamp: app.put_txt("streaming"), expanded: true, canvas:canvas_end(app.txt(lp.prompt_text))>0, ..
    });
    app.sessions[si].status = AgentStatus.Working;

    var job = LiveAiStream {
        backend: lp.backend, session_id: lp.session_id, msg_id: app.messages[msg_idx].id,
        kar_turn: lp.kar_turn, started_ms: now_ms, chat_id: lp.chat_id,
        runtime_name: lp.runtime_name, bin_name: lp.bin_name,
        cwd_path: lp.cwd_path, model_name: lp.model_name,
        prompt_text: lp.prompt_text, thread_id: lp.thread_id, policy:lp.policy, ..
    };

    var payload: u8[>..] = [];
    build_turn_payload(app, lp.backend, lp.session_id, model_str, cwd_path, payload, -1, lp.kar_turn, [], "");
    let private_dir = turn_private_dir();
    if private_dir.len == 0 {
        stream_launch_error(app, job, msg_idx, si, "Could not create private request storage.");
        agent_loop_clear(app, lp.session_id);
        return false;
    }
    job.turn_dir = app.put_txt(private_dir);
    let req_path = str(private_dir, "/payload");
    let cfg_path = str(private_dir, "/config");
    if !write_file_atomic(req_path, payload) || !chmod(req_path, 384) {
        let _ = delete_file(req_path);
        stream_launch_error(app, job, msg_idx, si, "error: failed to write continuation payload");
        agent_loop_clear(app, lp.session_id);
        return false;
    }
    let custom_url = trim_slice(app.txt(app.provider_cfg.endpoints[lp.backend]));
    let api_key = provider_key_for_backend(app, lp.backend);
    var url: u8[>..] = [];
    var cfg: u8[>..] = [];
    if lp.backend == 0 {
        url.append(if custom_url.len > 0 { custom_url } else { "https://api.anthropic.com/v1/messages" });
        cfg.append("header = \"content-type: application/json\"\nheader = \"anthropic-version: 2023-06-01\"\nheader = \"x-api-key: ");
        cfg.append(api_key); cfg.append("\"\n");
    } else if lp.backend == 1 {
        url.append(if custom_url.len > 0 { custom_url } else { "https://api.openai.com/v1/chat/completions" });
        cfg.append("header = \"content-type: application/json\"\nheader = \"Authorization: Bearer ");
        cfg.append(api_key); cfg.append("\"\n");
    } else if lp.backend == 2 {
        url.append(if custom_url.len > 0 { custom_url } else { "https://openrouter.ai/api/v1/chat/completions" });
        cfg.append("header = \"content-type: application/json\"\nheader = \"Authorization: Bearer ");
        cfg.append(api_key); cfg.append("\"\n");
    } else if lp.backend == 3 {
        url.append(if custom_url.len > 0 { custom_url } else { "https://api.deepseek.com/v1/chat/completions" });
        cfg.append("header = \"content-type: application/json\"\nheader = \"Authorization: Bearer ");
        cfg.append(api_key); cfg.append("\"\n");
    } else if lp.backend == 4 {
        url.append(gemini_stream_url(custom_url,model_str));
        cfg.append("header = "); json::format_string(cfg,str("x-goog-api-key: ",api_key)); cfg.push('\n');
        cfg.append("header = \"content-type: application/json\"\n");
    } else {
        let obase = app.txt(app.provider_cfg.ollama_url);
        url.append(if obase.len > 0 { obase } else { "http://127.0.0.1:11434" });
        url.append("/api/chat");
        cfg.append("header = \"content-type: application/json\"\n");
    }
    cfg.append("header = \"Expect:\"\n");
    cfg.append("url = "); json::format_string(cfg, url); cfg.push('\n');
    cfg.append("data-binary = "); json::format_string(cfg, str("@", req_path)); cfg.push('\n');
    if !write_file_atomic(cfg_path, cfg) || !chmod(cfg_path, 384) {
        let _ = delete_file(req_path); let _ = delete_file(cfg_path);
        stream_launch_error(app, job, msg_idx, si, "error: failed to write continuation curl config");
        agent_loop_clear(app, lp.session_id);
        return false;
    }
    var argv: u8[>..] = [];
    for a in ["/usr/bin/curl", "-q", "--globoff", "--proto", "=https,http", "-sS", "-N", "--no-buffer", "--max-time", "180", "-K", cfg_path] { argv_push(argv, a); }
    argv_finish(argv);
    let pid = proc_spawn_ex(argv, cwd_path, "", true, "", true, true);
    if pid < 0 {
        stream_launch_error(app, job, msg_idx, si, "Could not launch continuation step.");
        agent_loop_clear(app, lp.session_id);
        return false;
    }
    job.proc_id = pid;
    app.streams.push(job);
    true
}

fn process_stream_lines(app: AppState&, job: LiveAiStream&, chunk: const u8[:],now_ms:i64) -> bool {
    let before=job.answer.len;
    var updated = false;
    var start = 0;
    for i in chunk.len {
        if chunk[i] != '\n' { continue; }
        stream_append(job.line_buf,chunk[start..i]);
        start = i+1;
        var text: u8[>..] = []; var thought: u8[>..] = [];
        var thread: u8[>..] = []; var error_text: u8[>..] = [];
        let line_slice = job.line_buf.data[..job.line_buf.len];
        let _ = parse_sse_usage(job.backend, line_slice, job.in_tokens, job.out_tokens);
        let tool=job.backend<6 && parse_sse_tool_calls(job.backend,job.session_id,line_slice);
        var parsed=false;
        let was_failed=job.failed;
        let reasoning=job.reasoning_since_ms;
        if job.backend==7 || job.backend==6 || job.backend==GROK_BACKEND {
            var nodes:json::Node[>..]=[];
            var decoded:u8[>..]=[];
            let root,err=json::parse(line_slice,nodes,decoded);
            if err.len==0 && root {
                parsed=if job.codex.active { codex_event(app,job,root,text,thread,now_ms) }
                    else if job.backend==7 { codex_legacy_event(app,job,root,text,thread,now_ms) }
                    else { cli_message_line(app,job,root,text,thread,error_text,now_ms) };
                if job.codex.active {
                    let params=json::member(root,"params");
                    if !was_failed && job.failed {
                        // Inspect the error only, never the user's prompt or tool output.
                        job.cli_auth_failed=cli_auth_error(kar_json_field(json::member(root,"error"),"message")) ||
                            cli_auth_error(kar_json_field(json::member(params,"error"),"message")) ||
                            cli_auth_error(kar_json_field(json::member(json::member(params,"turn"),"error"),"message"));
                    } else if !job.failed && !job.codex.completed && job.codex.stage>=2 && job.thread_id.len>0 &&
                              kar_json_field(params,"threadId")==app.txt(job.thread_id) && codex_turn_matches(app,job,params) {
                        let method=kar_json_field(root,"method");
                        if ((method=="item/started" || method=="item/completed") &&
                            kar_json_field(json::member(params,"item"),"type").len>0) ||
                           (method=="item/commandExecution/outputDelta" && kar_json_field(params,"delta").len>0) {
                            job.last_progress_ms=now_ms;
                        }
                    }
                }
                if parsed { updated=true; }
            }
        } else { parsed=parse_sse_line_delta(job.backend,line_slice,text,thought,thread,error_text); }
        job.line_buf.len = 0;
        if !parsed && !tool { continue; }
        if job.backend>=6 && !job.failed && error_text.len==0 &&
           (text.len>0 || thread.len>0 || reasoning!=job.reasoning_since_ms) { job.last_progress_ms=now_ms; }
        if thread.len > 0 {
            job.thread_id = app.put_txt(thread);
            let si = find_session_idx(app,job.session_id);
            if si >= 0 && app.sessions[si].provider == backend_to_provider(job.backend) { app.sessions[si].kar_thread_id = job.thread_id; }
        }
        if error_text.len > 0 {
            if job.backend>=6 && cli_auth_error(error_text) { job.cli_auth_failed=true; }
            job.failed = true;
            if job.err_buf.len < 8192 { stream_append(job.err_buf,error_text); }
        }
        if thought.len > 0 {
            stream_reasoning_start(app,job,now_ms);
            stream_append(job.thinking,thought);
            updated = true;
        }
        if (text.len>0 || tool) && job.reasoning_since_ms>=0 {
            stream_reasoning_end(job,now_ms);
            updated=true;
        }
        if text.len > 0 {
            stream_append(job.answer,text);
            updated = true;
        }
    }
    stream_append(job.line_buf,chunk[start..]);
    if job.failed || job.active_tools>0 || job.reasoning_since_ms>=0 {
        chat_reveal_cancel(app,job.session_id);
    } else if job.answer.len>before {
        chat_reveal_batch(app,job.session_id,job.msg_id,job.kar_turn,job.answer.data[..job.answer.len],before,now_ms,job.tool_boundary);
    }
    updated
}

fn stream_timed_out(job:LiveAiStream,now:i64) -> bool {
    // HTTP has an absolute request deadline. Healthy agent turns can run
    // longer, but stderr, malformed data and open pipes are not progress.
    if job.backend<6 { return now-job.started_ms>180000; }
    now-max(job.started_ms,job.last_progress_ms)>=180000
}
fn poll_ai_stream(app: AppState&, now_ms: i64) -> bool {
    var changed = false;
    var i = app.streams.len;
    // Read one bounded batch per job per frame. Removing a finished job
    // swaps in a job that has already been polled.
    while i > 0 {
        i--;
        var job = app.streams[i];
        if job.codex.active { codex_flush(job.codex); }
        let st = proc_poll(job.proc_id,0);
        var dirty = false;
        if st > 0 && (st & 1) != 0 && !job.out_eof {
            var chunk: u8[>..] = [];
            if proc_read_out(job.proc_id,chunk,16384) > 0 { dirty = process_stream_lines(app,job,chunk,now_ms); }
            else { job.out_eof = true; }
        }
        if st > 0 && (st & 2) != 0 && !job.err_eof {
            var error_bytes: u8[>..] = [];
            if proc_read_err(job.proc_id,error_bytes,8192) <= 0 { job.err_eof = true; }
            else if job.err_buf.len < 8192 { stream_append(job.err_buf,error_bytes); }
        }
        // Clients can close both pipes before exiting. Waiting at EOF alone
        // would stall every other chat and suspend the timeout on the UI thread.
        let done = job.out_eof && job.err_eof && (st&4)!=0;
        let timeout= !done && st>=0 && stream_timed_out(job,now_ms);
        if done || st < 0 || timeout {
            if job.line_buf.len > 0 { let _ = process_stream_lines(app,job,"\n",now_ms); }
            job.cli_timeout=timeout && job.backend>=6;
            if job.codex.active && !job.codex.completed { job.failed=true; }
            if !done || st<0 { let _ = proc_kill(job.proc_id,9); job.failed = true; }
            let code = proc_wait(job.proc_id);
            proc_close(job.proc_id);
            app.streams[i] = job;
            finish_stream(app,i,now_ms,false,code);
            dirty = true;
        } else {
            // A slow acknowledgement is not a failed turn. Keep the request
            // outstanding until its reply or EOF, without replaying any bytes.
            if job.codex.steer_body.len>0 && !job.codex.steer_warned && now_ms-job.codex.steer_at>=15000 {
                job.codex.steer_warned=true;
                codex_steer_unconfirmed(app,now_ms,job.codex.steer_owns_draft);
                changed=true;
            }
            app.streams[i] = job;
        }
        if dirty {
            let si = find_session_idx(app,job.session_id);
            if si >= 0 { app.sessions[si].new_output = true; }
            changed = true;
        }
    }
    changed
}
