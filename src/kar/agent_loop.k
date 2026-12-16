namespace kwrok;
import os;
import json;
import std;
import math;
import kgpui;
import src.kar.tool_changes;

// Pure-K Direct-Model Autonomous Agent Loop:
// - Structured Tool-Calling schemas for Anthropic, OpenAI/OpenRouter/DeepSeek/Ollama, and Gemini
// - Streaming tool-call delta accumulation across all 6 direct HTTP backends
// - Workspace-confined built-in tools (read_file, write_file, edit_file, list_files, grep_search,
//   run_shell, git_status, git_diff, load_skill, browser_inspect, browser_navigate, orchestrate_task)
//   plus dynamic `mcp__<server>__<tool>` forwarding
// - Full PermissionMode enforcement (PlanOnly blocks mutations; AskBeforeEdits pauses for user approval
//   and resumes seamlessly after Approve / Always Allow / Reject)

let AGENT_MAX_STEPS: i64 = 12;
let AGENT_MAX_CALLS_PER_STEP: i64 = 12;
let AGENT_TOOL_OUT_LIMIT: i64 = 16384;

struct StreamToolCall {
    session_id: i64 = -1,
    index: i64 = 0,
    id: StreamBuffer,
    name: StreamBuffer,
    args: StreamBuffer,
    invalid: bool = false,
}

let STREAM_TOOL_BUF_CAP: i64 = 262144;
var stream_tool_calls: StreamToolCall[>..<] = [];

// Each field grows geometrically. Recopying every prefix of every JSON
// delta exhausted the former shared 256 KiB arena on a short file edit.
fn stc_txt(buf: StreamBuffer) -> const u8[:] {
    buf.data[..buf.len]
}

fn stc_write(index: i64, buf: StreamBuffer&, data: const u8[:], append: bool = false) {
    if !append { buf.len = 0; }
    if buf.len + data.len > STREAM_TOOL_BUF_CAP {
        stream_tool_calls[index].invalid = true;
        return;
    }
    stream_append(buf, data);
}

fn stream_tools_invalid(sid: i64) -> bool {
    for tc in stream_tool_calls {
        if tc.session_id != sid { continue; }
        if tc.invalid || tc.name.len == 0 { return true; }
        if tc.args.len > 0 {
            let payload = trim_slice(stc_txt(tc.args));
            if payload.len == 0 || payload[0] != '{' { return true; }
            var nodes: json::Node[>..] = [];
            var decoded: u8[>..] = [];
            let _, err = json::parse(payload, nodes, decoded);
            if err.len > 0 { return true; }
        }
    }
    false
}

struct AgentToolCall {
    session_id: i64 = -1,
    step: i64 = 0,
    id: Span,
    name: Span,
    args: Span,
    result: Span,
    is_error: bool = false,
    done: bool = false,
    mutating: bool = false,
    approval_msg_id: i64 = -1,
}

struct AgentStepExchange {
    session_id: i64 = -1,
    step: i64 = 0,
    assistant_text: Span,
}

struct LiveAgentLoop {
    session_id: i64 = -1,
    active: bool = false,
    waiting_approval: bool = false,
    approval_msg_id: i64 = -1,
    step: i64 = 0,
    max_steps: i64 = AGENT_MAX_STEPS,
    backend: i64 = 0,
    kar_turn: i64 = 0,
    user_msg_id: i64 = -1,
    started_ms: i64 = 0,
    chat_id: Span,
    runtime_name: Span,
    bin_name: Span,
    cwd_path: Span,
    model_name: Span,
    prompt_text: Span,
    thread_id: Span,
    tools_log: Span,
    policy:TurnPolicy,
}

fn clear_stream_tool_calls(sid: i64) {
    var keep = 0;
    for i in stream_tool_calls.len {
        let tc = stream_tool_calls[i];
        if tc.session_id == sid {
            stream_bytes.free_slice(tc.id.data);
            stream_bytes.free_slice(tc.name.data);
            stream_bytes.free_slice(tc.args.data);
        } else {
            if keep != i { stream_tool_calls[keep] = tc; }
            keep++;
        }
    }
    while stream_tool_calls.len > keep { let _ = stream_tool_calls.pop(); }
}

fn count_stream_tool_calls(sid: i64) -> i64 {
    var n: i64 = 0;
    for tc in stream_tool_calls {
        if tc.session_id == sid && tc.name.len > 0 { n++; }
    }
    n
}

fn agent_loop_idx(app: AppState&, sid: i64) -> i64 {
    for i in app.agent_loops.len {
        if app.agent_loops[i].session_id == sid && app.agent_loops[i].active { return i; }
    }
    -1
}

fn agent_tool_is_mutating(name: const u8[:]) -> bool {
    if str_eq(name, "read_file") || str_eq(name, "list_files") || str_eq(name, "grep_search") ||
       str_eq(name, "git_status") || str_eq(name, "git_diff") || str_eq(name, "load_skill") ||
       str_eq(name, "browser_inspect") {
        return false;
    }
    true
}

// Validate a relative or workspace-contained absolute path without symlink escapes.
fn agent_safe_path(cwd_path: const u8[:], raw_path: const u8[:], allow_missing: bool, out_abs: u8[>..]&) -> bool {
    out_abs.clear();
    let p = trim_slice(raw_path);
    if p.len == 0 || p.len > 2048 || !kgpui::valid_utf8(p) { return false; }
    for c in p { if c == 0 { return false; } }

    var root_real: u8[>..] = [];
    if !realpath(cwd_path, root_real) || root_real.len == 0 { return false; }

    var cand: u8[>..] = [];
    if p[0] == '/' { cand.append(p); }
    else { cand.append(root_real); cand.push('/'); cand.append(p); }

    // Reject explicit parent traversals
    if str_eq(p, "..") || str_starts_with(p, "../") || str_contains_ci(p, "/../") ||
       (p.len >= 3 && str_eq(p[p.len - 3..], "/..")) {
        return false;
    }

    var resolved: u8[>..] = [];
    let kind = stat_kind(cand, false);
    if kind == 3 { return false; } // Reject direct symlinks
    if kind != 0 {
        if !realpath(cand, resolved) { return false; }
    } else {
        if !allow_missing { return false; }
        // Verify nearest existing ancestor stays inside root_real
        var check_dir = str(cand);
        var found_parent = false;
        for _ in 0..32 {
            let next_parent = str(path_dirname(check_dir));
            if next_parent.len == 0 || str_eq(next_parent, check_dir) { break; }
            let parent_kind = stat_kind(next_parent, false);
            if parent_kind != 0 && parent_kind != 2 { return false; }
            if parent_kind == 2 {
                var par_real: u8[>..] = [];
                if !realpath(next_parent, par_real) { return false; }
                let inside = str_eq(par_real, root_real) ||
                    (str_starts_with(par_real, root_real) && par_real.len > root_real.len && par_real[root_real.len] == '/');
                if !inside { return false; }
                found_parent = true;
                break;
            }
            check_dir.clear();
            check_dir.append(next_parent);
        }
        if !found_parent { return false; }
        resolved.clear();
        resolved.append(cand);
    }
    let inside = str_eq(resolved, root_real) ||
        (str_starts_with(resolved, root_real) && resolved.len > root_real.len && resolved[root_real.len] == '/');
    if !inside { return false; }
    out_abs.append(resolved);
    true
}

// --- Tool Schema Formatting (Anthropic / OpenAI-compat / Gemini) ---

fn append_one_tool_schema(backend: i64, name: const u8[:], desc: const u8[:], params_json: const u8[:],
                          first: bool&, out: u8[>..]&) {
    if !first { out.push(','); }
    first = false;
    if backend == 0 {
        out.append("{\"name\":"); json::format_string(out, name);
        out.append(",\"description\":"); json::format_string(out, desc);
        out.append(",\"input_schema\":"); out.append(params_json);
        out.push('}');
    } else if backend == 4 {
        out.append("{\"name\":"); json::format_string(out, name);
        out.append(",\"description\":"); json::format_string(out, desc);
        out.append(",\"parameters\":"); out.append(params_json);
        out.push('}');
    } else {
        out.append("{\"type\":\"function\",\"function\":{\"name\":"); json::format_string(out, name);
        out.append(",\"description\":"); json::format_string(out, desc);
        out.append(",\"parameters\":"); out.append(params_json);
        out.append("}}");
    }
}

fn append_agent_tools_schema(app: AppState&, backend: i64, plan_only: bool, out: u8[>..]&) {
    if !app.agent_tools_enabled { return; }
    if backend == 4 {
        out.append(",\"tools\":[{\"functionDeclarations\":[");
    } else {
        out.append(",\"tools\":[");
    }
    var first = true;
    append_one_tool_schema(backend, "read_file",
        "Read a UTF-8 text file inside the active worktree with optional 1-based start_line and end_line.",
        "{\"type\":\"object\",\"properties\":{\"path\":{\"type\":\"string\"},\"start_line\":{\"type\":\"integer\"},\"end_line\":{\"type\":\"integer\"}},\"required\":[\"path\"]}",
        first, out);
    append_one_tool_schema(backend, "list_files",
        "List files and subdirectories inside a worktree directory path.",
        "{\"type\":\"object\",\"properties\":{\"path\":{\"type\":\"string\"}}}",
        first, out);
    append_one_tool_schema(backend, "grep_search",
        "Search literal text across tracked and untracked files in the active worktree.",
        "{\"type\":\"object\",\"properties\":{\"query\":{\"type\":\"string\"},\"path\":{\"type\":\"string\"}},\"required\":[\"query\"]}",
        first, out);
    append_one_tool_schema(backend, "git_status",
        "Inspect current Git branch and modified files in the active worktree.",
        "{\"type\":\"object\",\"properties\":{}}",
        first, out);
    append_one_tool_schema(backend, "git_diff",
        "Show Git unified patch for the worktree or an optional relative file path.",
        "{\"type\":\"object\",\"properties\":{\"path\":{\"type\":\"string\"}}}",
        first, out);
    append_one_tool_schema(backend, "load_skill",
        "Load the full SKILL.md instructions for an available workspace or user skill by name.",
        "{\"type\":\"object\",\"properties\":{\"name\":{\"type\":\"string\"}},\"required\":[\"name\"]}",
        first, out);
    append_one_tool_schema(backend, "browser_inspect",
        "Read the latest DOM element, CSS styles, console errors, and failed network requests from the worktree browser.",
        "{\"type\":\"object\",\"properties\":{\"selector\":{\"type\":\"string\"}}}",
        first, out);

    if !plan_only {
        append_one_tool_schema(backend, "write_file",
            "Create or atomically overwrite a UTF-8 text file inside the active worktree.",
            "{\"type\":\"object\",\"properties\":{\"path\":{\"type\":\"string\"},\"content\":{\"type\":\"string\"}},\"required\":[\"path\",\"content\"]}",
            first, out);
        append_one_tool_schema(backend, "edit_file",
            "Replace an exact target snippet in a worktree file with replacement text.",
            "{\"type\":\"object\",\"properties\":{\"path\":{\"type\":\"string\"},\"target\":{\"type\":\"string\"},\"replacement\":{\"type\":\"string\"}},\"required\":[\"path\",\"target\",\"replacement\"]}",
            first, out);
        append_one_tool_schema(backend, "run_shell",
            "Execute a shell command in the active worktree directory and return stdout, stderr, and exit code.",
            "{\"type\":\"object\",\"properties\":{\"command\":{\"type\":\"string\"}},\"required\":[\"command\"]}",
            first, out);
        append_one_tool_schema(backend, "browser_navigate",
            "Open or navigate the worktree browser to a local URL or workspace HTML path for verification.",
            "{\"type\":\"object\",\"properties\":{\"url\":{\"type\":\"string\"}},\"required\":[\"url\"]}",
            first, out);
        append_one_tool_schema(backend, "orchestrate_task",
            "Spawn a parallel child worker task in an isolated Git worktree and return its worker ID. Use role explore for read-only investigation.",
            "{\"type\":\"object\",\"properties\":{\"prompt\":{\"type\":\"string\"},\"role\":{\"type\":\"string\"}},\"required\":[\"prompt\"]}",
            first, out);

        // Append dynamically discovered MCP tools as `mcp__<server>__<tool>`
        for mt in app.mcp_tools {
            let full = str("mcp__", app.txt(mt.server_name), "__", app.txt(mt.name));
            let sch = app.txt(mt.schema_json);
            let clean_sch = if sch.len > 1 && sch[0] == '{' { sch } else { "{\"type\":\"object\",\"properties\":{}}" };
            append_one_tool_schema(backend, full, app.txt(mt.desc), clean_sch, first, out);
        }
    }

    if backend == 4 { out.append("]}]"); }
    else { out.push(']'); }
}

// --- Streaming Tool-Call Delta Parser ---

fn stream_tool_call_slot(sid: i64, index: i64) -> i64 {
    var count: i64 = 0;
    for i in stream_tool_calls.len {
        if stream_tool_calls[i].session_id == sid {
            if stream_tool_calls[i].index == index { return i; }
            count++;
        }
    }
    if count >= AGENT_MAX_CALLS_PER_STEP {
        // Never run a partial batch with missing operations.
        for i in stream_tool_calls.len {
            if stream_tool_calls[i].session_id == sid { stream_tool_calls[i].invalid = true; break; }
        }
        return -1;
    }
    stream_tool_calls.push(StreamToolCall { session_id: sid, index: index, .. });
    stream_tool_calls.len - 1
}

fn parse_sse_tool_calls(backend: i64, sid: i64, raw_line: const u8[:]) -> bool {
    let trimmed = trim_slice(raw_line);
    if trimmed.len == 0 { return false; }
    var payload = trimmed;
    if str_starts_with(trimmed, "data:") { payload = trim_slice(trimmed[5..]); }
    if payload.len < 2 || payload[0] != '{' || str_eq(payload, "[DONE]") { return false; }

    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(payload, nodes, decoded);
    if err.len > 0 { return false; }

    if backend == 0 {
        let ev = kar_json_field(root, "type");
        let idx, has_idx = json::as_i64(json::member(root, "index"));
        let slot_idx = if has_idx { idx } else { 0 };
        if str_eq(ev, "content_block_start") {
            let blk = json::member(root, "content_block");
            if str_eq(kar_json_field(blk, "type"), "tool_use") {
                let id = kar_json_field(blk, "id");
                let name = kar_json_field(blk, "name");
                let s = stream_tool_call_slot(sid, slot_idx);
                if s >= 0 {
                    stc_write(s, stream_tool_calls[s].id, id);
                    stc_write(s, stream_tool_calls[s].name, name);
                    let inp = json::member(blk, "input");
                    if inp && inp.first {
                        var abuf: u8[>..] = [];
                        json_serialize_node(inp, abuf);
                        stc_write(s, stream_tool_calls[s].args, abuf);
                    }
                    return true;
                }
            }
        } else if str_eq(ev, "content_block_delta") {
            let delta = json::member(root, "delta");
            if str_eq(kar_json_field(delta, "type"), "input_json_delta") {
                let pj = kar_json_field(delta, "partial_json");
                let s = stream_tool_call_slot(sid, slot_idx);
                if s >= 0 && pj.len > 0 {
                    stc_write(s, stream_tool_calls[s].args, pj, true);
                    return true;
                }
            }
        }
        return false;
    }

    if backend == 1 || backend == 2 || backend == 3 {
        let choices = json::member(root, "choices");
        guard choices else { return false; }
        let c0 = choices.first;
        guard c0 else { return false; }
        let tcs0 = json::member(json::member(c0, "delta"), "tool_calls");
        let tcs = if tcs0 { tcs0 } else { json::member(json::member(c0, "message"), "tool_calls") };
        guard tcs else { return false; }
        var got = false;
        var c = tcs.first;
        var seq: i64 = 0;
        while c {
            let idx, has_idx = json::as_i64(json::member(c, "index"));
            let s = stream_tool_call_slot(sid, if has_idx { idx } else { seq });
            if s >= 0 {
                let id = kar_json_field(c, "id");
                if id.len > 0 { stc_write(s, stream_tool_calls[s].id, id); }
                let fn_obj = json::member(c, "function");
                if fn_obj {
                    let name = kar_json_field(fn_obj, "name");
                    if name.len > 0 { stc_write(s, stream_tool_calls[s].name, name, true); }
                    let args_s = kar_json_field(fn_obj, "arguments");
                    if args_s.len > 0 { stc_write(s, stream_tool_calls[s].args, args_s, true); }
                }
                got = true;
            }
            seq++;
            c .= c.next;
        }
        return got;
    }

    if backend == 4 {
        let cands = json::member(root, "candidates");
        guard cands else { return false; }
        let c0 = cands.first;
        guard c0 else { return false; }
        let parts = json::member(json::member(c0, "content"), "parts");
        guard parts else { return false; }
        var p = parts.first;
        var got = false;
        var seq: i64 = count_stream_tool_calls(sid);
        while p {
            let fc = json::member(p, "functionCall");
            if fc {
                let name = kar_json_field(fc, "name");
                if name.len > 0 {
                    let s = stream_tool_call_slot(sid, seq);
                    if s >= 0 {
                        stc_write(s, stream_tool_calls[s].id, str("gem-", seq + 1));
                        stc_write(s, stream_tool_calls[s].name, name);
                        let args_n = json::member(fc, "args");
                        if args_n {
                            var abuf: u8[>..] = [];
                            json_serialize_node(args_n, abuf);
                            stc_write(s, stream_tool_calls[s].args, abuf);
                        } else { stc_write(s, stream_tool_calls[s].args, "{}"); }
                        got = true;
                        seq++;
                    }
                }
            }
            p .= p.next;
        }
        return got;
    }

    if backend == 5 {
        let tcs = json::member(json::member(root, "message"), "tool_calls");
        guard tcs else { return false; }
        var c = tcs.first;
        var got = false;
        var seq: i64 = count_stream_tool_calls(sid);
        while c {
            let fn_obj = json::member(c, "function");
            if fn_obj {
                let name = kar_json_field(fn_obj, "name");
                if name.len > 0 {
                    let s = stream_tool_call_slot(sid, seq);
                    if s >= 0 {
                        stc_write(s, stream_tool_calls[s].id, str("oll-", seq + 1));
                        stc_write(s, stream_tool_calls[s].name, name);
                        let args_n = json::member(fn_obj, "arguments");
                        if args_n {
                            var abuf: u8[>..] = [];
                            json_serialize_node(args_n, abuf);
                            stc_write(s, stream_tool_calls[s].args, abuf);
                        } else { stc_write(s, stream_tool_calls[s].args, "{}"); }
                        got = true;
                        seq++;
                    }
                }
            }
            c .= c.next;
        }
        return got;
    }
    false
}

// --- Built-in Pure-K Tool Executor ---

fn agent_ensure_dir_tree(dir: const u8[:]) {
    if dir.len == 0 || is_dir(dir) { return; }
    for i in 1..dir.len + 1 {
        if i == dir.len || dir[i] == '/' {
            let sub = dir[..i];
            if sub.len > 0 && !is_dir(sub) { let _ = make_dir(sub); }
        }
    }
}

fn agent_write_text(path: const u8[:], body: const u8[:]) -> bool {
    let kind = stat_kind(path, false);
    if kind == 0 { return write_file_atomic(path, body); }
    if kind != 1 { return false; }
    let mode = stat_mode(path, false);
    if mode < 0 || (mode & 146) == 0 { return false; }
    write_file_atomic(path, body) && chmod(path, mode & 511)
}

fn agent_exec_tool(app: AppState&, session_id: i64, cwd_path: const u8[:], name: const u8[:],
                   args_json: const u8[:], now_ms: i64, out: u8[>..]&) -> bool {
    var change=ToolChange {..};
    agent_exec_tool_observed(app,session_id,cwd_path,name,args_json,now_ms,out,change)
}

fn agent_exec_tool_observed(app:AppState&,session_id:i64,cwd_path:const u8[:],name:const u8[:],
                            args_json:const u8[:],now_ms:i64,out:u8[>..]&,change:ToolChange&) -> bool {
    out.clear();
    change=ToolChange {..};
    let si=find_session_idx(app,session_id);
    if si>=0 && agent_tool_is_mutating(name) && local_permission(app.sessions[si])==PermissionMode.PlanOnly {
        out.append("Blocked by PlanOnly permission mode.");
        return false;
    }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, parse_err = json::parse(if args_json.len > 0 { args_json } else { "{}" }, nodes, decoded);
    if parse_err.len > 0 { out.append("error: invalid tool arguments"); return false; }

    if str_eq(name, "read_file") {
        let rel = kar_json_field(root, "path");
        var abs: u8[>..] = [];
        if !agent_safe_path(cwd_path, rel, false, abs) {
            out.append("error: path rejected or does not exist inside worktree");
            return false;
        }
        let sz = stat_size(abs, false);
        if stat_kind(abs, false) != 1 || sz < 0 || sz > 2097152 {
            out.append("error: file unavailable or exceeds 2 MiB limit");
            return false;
        }
        var raw: u8[>..] = [];
        if !read_file(abs, raw) || !kgpui::valid_utf8(raw) {
            out.append("error: file is not readable UTF-8 text");
            return false;
        }
        let sl, has_sl = json::as_i64(json::member(root, "start_line"));
        let el, has_el = json::as_i64(json::member(root, "end_line"));
        let start_ln = if has_sl && sl > 0 { sl } else { 1 };
        let end_ln = if has_el && el >= start_ln { el } else { start_ln + 399 };
        var line_no: i64 = 1;
        var ls: i64 = 0;
        for i in 0..raw.len + 1 {
            if i==raw.len && ls==i { break; } // A terminal newline does not add a numbered row.
            if i == raw.len || raw[i] == '\n' {
                if line_no >= start_ln && line_no <= end_ln {
                    format(out, line_no); out.append(": ");
                    let line = raw[ls..i];
                    let room = max(0, AGENT_TOOL_OUT_LIMIT - out.len);
                    out.append(line[..utf8_limit(line, room)]);
                    out.push('\n');
                    if line.len > room || out.len >= AGENT_TOOL_OUT_LIMIT {
                        out.append("... (truncated)\n");
                        break;
                    }
                }
                line_no++;
                ls = i + 1;
                if line_no > end_ln { break; }
            }
        }
        return true;
    }

    if str_eq(name, "write_file") {
        let rel = kar_json_field(root, "path");
        let content, has_content = json::as_string(json::member(root, "content"));
        if !has_content { out.append("error: content must be a string"); return false; }
        var abs: u8[>..] = [];
        if !agent_safe_path(cwd_path, rel, true, abs) {
            out.append("error: unsafe write target outside worktree");
            return false;
        }
        let created=stat_kind(abs,false)==0;
        var original:u8[>..]=[];
        let size=stat_size(abs,false);
        let known=!created && stat_kind(abs,false)==1 && size>=0 && size<=2097152 &&
            read_file(abs,original) && original.len==size;
        let parent = path_dirname(abs);
        if parent.len > 0 && !is_dir(parent) { agent_ensure_dir_tree(parent); }
        if !agent_write_text(abs, content) {
            out.append("error: failed to write file atomically");
            return false;
        }
        if created { change=ToolChange {created:true,add:tool_created_lines(content),..}; }
        else if known { change=tool_delta(original,content); }
        schedule_git_refresh(app, now_ms);
        out.append(str("wrote ", content.len, " bytes to ", rel));
        return true;
    }

    if str_eq(name, "edit_file") {
        let rel = kar_json_field(root, "path");
        let target = kar_json_field(root, "target");
        let replacement, has_replacement = json::as_string(json::member(root, "replacement"));
        if !has_replacement { out.append("error: replacement must be a string"); return false; }
        if target.len == 0 { out.append("error: target must be non-empty"); return false; }
        var abs: u8[>..] = [];
        if !agent_safe_path(cwd_path, rel, false, abs) {
            out.append("error: target file not found inside worktree");
            return false;
        }
        var raw: u8[>..] = [];
        if stat_kind(abs, false) != 1 || stat_size(abs, false) > 2097152 || !read_file(abs, raw) || !kgpui::valid_utf8(raw) {
            out.append("error: could not read UTF-8 source file");
            return false;
        }
        var hit: i64 = -1;
        var count: i64 = 0;
        if target.len <= raw.len {
            for i in 0..raw.len - target.len + 1 {
                if str_eq(raw[i..i + target.len], target) {
                    if hit < 0 { hit = i; }
                    count++;
                }
            }
        }
        if hit < 0 {
            out.append("error: target snippet not found in file");
            return false;
        }
        var updated: u8[>..] = [];
        updated.append(raw[..hit]);
        updated.append(replacement);
        updated.append(raw[hit + target.len..]);
        if !agent_write_text(abs, updated) {
            out.append("error: failed to persist edited file");
            return false;
        }
        change=tool_delta(raw,updated);
        schedule_git_refresh(app, now_ms);
        out.append(str("edited ", rel, " (matched ", count, " occurrence(s), updated first)"));
        return true;
    }

    if str_eq(name, "list_files") {
        let rel = kar_json_field(root, "path");
        var abs: u8[>..] = [];
        let dir_ok = if rel.len == 0 || str_eq(rel, ".") {
            abs.append(cwd_path); true
        } else {
            agent_safe_path(cwd_path, rel, false, abs)
        };
        if !dir_ok || !is_dir(abs) {
            out.append("error: directory not found inside worktree");
            return false;
        }
        var entries: u8[>..] = [];
        if !list_dir(abs, entries) {
            out.append("error: failed to list directory");
            return false;
        }
        let take = utf8_limit(entries, AGENT_TOOL_OUT_LIMIT);
        out.append(entries[..take]);
        return true;
    }

    if str_eq(name, "grep_search") {
        let q = kar_json_field(root, "query");
        let sub = kar_json_field(root, "path");
        if q.len == 0 { out.append("error: empty query"); return false; }
        var o: u8[>..] = [];
        var e: u8[>..] = [];
        let code = if sub.len > 0 {
            run_cmd_sync(["/usr/bin/git", "grep", "-n", "-I", "-F", "-i", "--untracked", "--", q, sub], cwd_path, o, e, 4000)
        } else {
            run_cmd_sync(["/usr/bin/git", "grep", "-n", "-I", "-F", "-i", "--untracked", "--", q], cwd_path, o, e, 4000)
        };
        if code == 1 && o.len == 0 {
            out.append("no matches found");
            return true;
        }
        if code != 0 && o.len == 0 {
            out.append(if e.len > 0 { trim_slice(e) } else { "grep failed" });
            return false;
        }
        let take = utf8_limit(o, AGENT_TOOL_OUT_LIMIT);
        out.append(o[..take]);
        if o.len > take { out.append("\n... (truncated)"); }
        return true;
    }

    if str_eq(name, "git_status") {
        var o: u8[>..] = [];
        var e: u8[>..] = [];
        let code = run_cmd_sync(["/usr/bin/git", "status", "-sb"], cwd_path, o, e, 3000);
        if code != 0 { out.append(if e.len > 0 { trim_slice(e) } else { "git status failed" }); return false; }
        out.append(o[..utf8_limit(o, AGENT_TOOL_OUT_LIMIT)]);
        return true;
    }

    if str_eq(name, "git_diff") {
        let rel = kar_json_field(root, "path");
        var o: u8[>..] = [];
        var e: u8[>..] = [];
        let code = if rel.len > 0 {
            run_cmd_sync(["/usr/bin/git", "diff", "--", rel], cwd_path, o, e, 4000)
        } else {
            run_cmd_sync(["/usr/bin/git", "diff", "--stat"], cwd_path, o, e, 4000)
        };
        if code != 0 { out.append(if e.len > 0 { trim_slice(e) } else { "git diff failed" }); return false; }
        if o.len == 0 { out.append("(no unstaged diff)"); return true; }
        out.append(o[..utf8_limit(o, AGENT_TOOL_OUT_LIMIT)]);
        if o.len > AGENT_TOOL_OUT_LIMIT { out.append("\n... (truncated)"); }
        return true;
    }

    if str_eq(name, "run_shell") {
        let cmd = kar_json_field(root, "command");
        if cmd.len == 0 { out.append("error: empty command"); return false; }
        var o: u8[>..] = [];
        var e: u8[>..] = [];
        let code = run_cmd_sync(["/bin/sh", "-c", cmd], cwd_path, o, e, 20000);
        format(out, "exit_code="); format(out, code); out.push('\n');
        if o.len > 0 { out.append(o[..utf8_limit(o, AGENT_TOOL_OUT_LIMIT - 256)]); }
        if e.len > 0 {
            if out.len > 0 && out[out.len - 1] != '\n' { out.push('\n'); }
            out.append("[stderr]\n");
            let rem = max(0, AGENT_TOOL_OUT_LIMIT - out.len);
            if rem > 0 { out.append(e[..utf8_limit(e, rem)]); }
        }
        schedule_git_refresh(app, now_ms);
        return code == 0;
    }

    if str_eq(name, "load_skill") {
        let previous_tree=enter_turn_integrations(app,session_id,cwd_path);
        defer bind_integration_cache(app,previous_tree);
        if app.integration_tree==INTEGRATIONS_UNAVAILABLE { out.append("error: chat worktree unavailable"); return false; }
        let sname = kar_json_field(root, "name");
        if app.skills.len == 0 { discover_skills(app, cwd_path); }
        if read_skill_body(app, sname, out) { return true; }
        out.append(str("error: skill not found: ", sname));
        return false;
    }

    if str_eq(name, "browser_inspect") {
        let sel = kar_json_field(root, "selector");
        return browser_probe_summary_for_agent(app, cwd_path, sel, out);
    }

    if str_eq(name, "browser_navigate") {
        let url = kar_json_field(root, "url");
        return browser_agent_navigate(app, url, now_ms, out);
    }

    if str_eq(name, "orchestrate_task") {
        let prompt = kar_json_field(root, "prompt");
        let role = kar_json_field(root, "role");
        return orch_agent_tool_spawn(app, session_id, cwd_path, prompt, role, now_ms, out);
    }

    if str_starts_with(name, "mcp__") {
        let previous_tree=enter_turn_integrations(app,session_id,cwd_path);
        defer bind_integration_cache(app,previous_tree);
        if app.integration_tree==INTEGRATIONS_UNAVAILABLE { out.append("error: chat worktree unavailable"); return false; }
        let rest = name[5..];
        var sep: i64 = -1;
        if rest.len > 2 {
            for i in 0..rest.len - 1 {
                if rest[i] == '_' && rest[i + 1] == '_' { sep = i; break; }
            }
        }
        if sep > 0 && sep + 2 < rest.len {
            let srv = rest[..sep];
            let tool = rest[sep + 2..];
            return mcp_call_tool(app, srv, tool, args_json, cwd_path, out);
        }
    }

    out.append(str("error: unknown tool ", name));
    false
}

// --- Multi-Step Continuation Payload Appender ---

fn append_agent_loop_messages(app: AppState&, backend: i64, loop_idx: i64, out: u8[>..]&, first: bool&) {
    if loop_idx < 0 || loop_idx >= app.agent_loops.len { return; }
    let sid = app.agent_loops[loop_idx].session_id;
    for st in app.agent_loop_steps {
        if st.session_id != sid { continue; }
        var step_calls: i64 = 0;
        for tc in app.agent_loop_calls {
            if tc.session_id == sid && tc.step == st.step { step_calls++; }
        }
        if step_calls <= 0 { continue; }
        let atxt = app.txt(st.assistant_text);
        if backend == 0 {
            if !first { out.push(','); }
            first = false;
            out.append("{\"role\":\"assistant\",\"content\":[");
            var inner_first = true;
            if atxt.len > 0 {
                out.append("{\"type\":\"text\",\"text\":"); json::format_string(out, atxt); out.push('}');
                inner_first = false;
            }
            for tc in app.agent_loop_calls {
                if tc.session_id != sid || tc.step != st.step { continue; }
                if !inner_first { out.push(','); }
                inner_first = false;
                out.append("{\"type\":\"tool_use\",\"id\":"); json::format_string(out, app.txt(tc.id));
                out.append(",\"name\":"); json::format_string(out, app.txt(tc.name));
                out.append(",\"input\":");
                let a = trim_slice(app.txt(tc.args));
                out.append(if a.len > 1 && a[0] == '{' { a } else { "{}" });
                out.push('}');
            }
            out.append("]},{\"role\":\"user\",\"content\":[");
            var rf = true;
            for tc in app.agent_loop_calls {
                if tc.session_id != sid || tc.step != st.step { continue; }
                if !rf { out.push(','); }
                rf = false;
                out.append("{\"type\":\"tool_result\",\"tool_use_id\":"); json::format_string(out, app.txt(tc.id));
                out.append(",\"content\":"); json::format_string(out, app.txt(tc.result));
                if tc.is_error { out.append(",\"is_error\":true"); }
                out.push('}');
            }
            out.append("]}");
        } else if backend == 4 {
            if !first { out.push(','); }
            first = false;
            out.append("{\"role\":\"model\",\"parts\":[");
            var inner_first = true;
            if atxt.len > 0 {
                out.append("{\"text\":"); json::format_string(out, atxt); out.push('}');
                inner_first = false;
            }
            for tc in app.agent_loop_calls {
                if tc.session_id != sid || tc.step != st.step { continue; }
                if !inner_first { out.push(','); }
                inner_first = false;
                out.append("{\"functionCall\":{\"name\":"); json::format_string(out, app.txt(tc.name));
                out.append(",\"args\":");
                let a = trim_slice(app.txt(tc.args));
                out.append(if a.len > 1 && a[0] == '{' { a } else { "{}" });
                out.append("}}");
            }
            out.append("]},{\"role\":\"user\",\"parts\":[");
            var rf = true;
            for tc in app.agent_loop_calls {
                if tc.session_id != sid || tc.step != st.step { continue; }
                if !rf { out.push(','); }
                rf = false;
                out.append("{\"functionResponse\":{\"name\":"); json::format_string(out, app.txt(tc.name));
                out.append(",\"response\":{\"output\":"); json::format_string(out, app.txt(tc.result));
                out.append("}}}");
            }
            out.append("]}");
        } else {
            out.append(",{\"role\":\"assistant\",\"content\":");
            json::format_string(out, atxt);
            out.append(",\"tool_calls\":[");
            var tf = true;
            for tc in app.agent_loop_calls {
                if tc.session_id != sid || tc.step != st.step { continue; }
                if !tf { out.push(','); }
                tf = false;
                out.append("{\"id\":"); json::format_string(out, app.txt(tc.id));
                out.append(",\"type\":\"function\",\"function\":{\"name\":"); json::format_string(out, app.txt(tc.name));
                out.append(",\"arguments\":");
                let a = trim_slice(app.txt(tc.args));
                if backend == 5 {
                    out.append(if a.len > 1 && a[0] == '{' { a } else { "{}" });
                } else {
                    json::format_string(out, if a.len > 0 { a } else { "{}" });
                }
                out.append("}}");
            }
            out.append("]}");
            for tc in app.agent_loop_calls {
                if tc.session_id != sid || tc.step != st.step { continue; }
                out.append(",{\"role\":\"tool\",\"tool_call_id\":"); json::format_string(out, app.txt(tc.id));
                out.append(",\"name\":"); json::format_string(out, app.txt(tc.name));
                out.append(",\"content\":"); json::format_string(out, app.txt(tc.result));
                out.push('}');
            }
        }
    }
}

fn agent_loop_clear_state(app: AppState&, sid: i64) {
    var i = app.agent_loops.len;
    while i > 0 {
        i--;
        if app.agent_loops[i].session_id == sid {
            let last = app.agent_loops.len - 1;
            if i != last { app.agent_loops[i] = app.agent_loops[last]; }
            let _ = app.agent_loops.pop();
        }
    }
    // Keep the provider's step and call order intact when another session finishes.
    var keep = 0;
    for j in app.agent_loop_calls.len {
        if app.agent_loop_calls[j].session_id == sid { continue; }
        if keep != j { app.agent_loop_calls[keep] = app.agent_loop_calls[j]; }
        keep++;
    }
    while app.agent_loop_calls.len > keep { let _ = app.agent_loop_calls.pop(); }
    keep = 0;
    for j in app.agent_loop_steps.len {
        if app.agent_loop_steps[j].session_id == sid { continue; }
        if keep != j { app.agent_loop_steps[keep] = app.agent_loop_steps[j]; }
        keep++;
    }
    while app.agent_loop_steps.len > keep { let _ = app.agent_loop_steps.pop(); }
}

fn agent_loop_clear(app: AppState&, sid: i64) {
    clear_stream_tool_calls(sid);
    agent_loop_clear_state(app, sid);
}

fn agent_loop_begin_or_get(app: AppState&, job: LiveAiStream) -> i64 {
    let idx = agent_loop_idx(app, job.session_id);
    if idx >= 0 && app.agent_loops[idx].kar_turn == job.kar_turn { return idx; }
    // Preserve current stream's freshly parsed `stream_tool_calls` while clearing stale prior-turn loop state!
    agent_loop_clear_state(app, job.session_id);
    app.agent_loops.push(LiveAgentLoop {
        session_id: job.session_id,
        active: true,
        step: 0,
        max_steps: AGENT_MAX_STEPS,
        backend: job.backend,
        kar_turn: job.kar_turn,
        started_ms: job.started_ms,
        chat_id: job.chat_id,
        runtime_name: job.runtime_name,
        bin_name: job.bin_name,
        cwd_path: job.cwd_path,
        model_name: job.model_name,
        prompt_text: job.prompt_text,
        thread_id: job.thread_id,
        tools_log: arena_empty(),
        policy:job.policy,
        ..
    });
    app.agent_loops.len - 1
}

fn agent_loop_append_log(app: AppState&, loop_idx: i64, tname: const u8[:]) {
    let cur = app.txt(app.agent_loops[loop_idx].tools_log);
    if cur.len == 0 { app.agent_loops[loop_idx].tools_log = app.put_txt(tname); }
    else { app.agent_loops[loop_idx].tools_log = app.put_txt(str(cur, ", ", tname)); }
}

// Keep the collapsed title and its accessibility label independent of tool
// output, command text, query strings, directory prefixes and argument JSON.
fn tool_filename(path:const u8[:]) -> u8[>..] {
    let name=path_basename(path);
    if name.len==0 || name.len>255 || name=="." || name==".." || !kgpui::valid_utf8(name) { return str(""); }
    for c in name {
        if c>=128 || (c>='0' && c<='9') || (c>='a' && c<='z') || (c>='A' && c<='Z') ||
           c=='_' || c=='-' || c=='.' || c==' ' || c=='(' || c==')' { continue; }
        return str("");
    }
    str(name)
}
// Resolve against the owning session, never the currently focused pane.
// Files are opened only by a separate user action after fresh validation.
fn tool_document(app:AppState&,sid:i64,cwd:const u8[:],path:const u8[:]) -> u8[>..] {
    let si=find_session_idx(app,sid);
    if si<0 { return str(""); }
    let wi=find_worktree_idx(app,app.sessions[si].worktree_id);
    if wi<0 { return str(""); }
    let dir=app.txt(app.worktrees[wi].path);
    if dir.len==0 || !same_directory(dir,cwd) { return str(""); }
    tool_document_in(dir,path)
}

fn tool_document_in(dir:const u8[:],path:const u8[:]) -> u8[>..] {
    if dir.len==0 || path.len==0 || path.len>2048 || trim_slice(path)!=path || tool_filename(path).len==0 { return str(""); }
    for c in path { if c<32 || c==127 { return str(""); } }
    var base:u8[>..]=[];
    var file:u8[>..]=[];
    if !realpath(dir,base) || base.len==0 ||
       !agent_safe_path(dir,path,false,file) || !str_starts_with(file,str(base,"/")) { return str(""); }
    let rel=file[base.len+1..];
    if !document_path_ok(base,rel) || !kgpui::valid_utf8(rel) { return str(""); }
    str(rel)
}

fn kar_read_path(args:const u8[:]) -> u8[>..] {
    var nodes:json::Node[>..]=[];
    var decoded:u8[>..]=[];
    let root,err=json::parse(args,nodes,decoded);
    if err.len!=0 { return str(""); }
    kar_json_field(root,"path")
}

fn kar_read_subject(args:const u8[:]) -> u8[>..] {
    tool_filename(kar_read_path(args))
}

// Kar returns numbered lines. Use the first and last actually emitted
// numbers rather than the requested maximum or the configured read cap.
fn kar_read_lines(out:const u8[:]) -> i64,i64 {
    var first:i64=0;
    var last:i64=0;
    var i=0;
    while i<out.len {
        let start=i;
        while i<out.len && out[i]>='0' && out[i]<='9' { i++; }
        if i==start || i-start>9 || i+1>=out.len || out[i]!=':' || out[i+1]!=' ' { break; }
        let line=kar_parse_turn(out[start..i]);
        if line<=0 || (last>0 && line!=last+1) { break; }
        if first==0 { first=line; }
        last=line;
        while i<out.len && out[i]!='\n' { i++; }
        i++;
    }
    return first,last;
}

// Execute once for both immediate and user-approved calls. The provider
// receives its original result. The chat retains only public file metadata.
fn agent_run_call(app:AppState&,li:i64,ci:i64,provider:ProviderKind,cwd:const u8[:],
                  name:const u8[:],args:const u8[:],now:i64) {
    let sid=app.agent_loops[li].session_id;
    var out:u8[>..]=[];
    var change=ToolChange {..};
    let ok=agent_exec_tool_observed(app,sid,cwd,name,args,now,out,change);
    app.agent_loop_calls[ci].result=app.put_txt(out);
    app.agent_loop_calls[ci].is_error=!ok;
    app.agent_loop_calls[ci].done=true;
    agent_loop_append_log(app,li,name);
    let writing=name=="write_file" || name=="edit_file";
    let title=if writing { if change.created { "create_file" } else { "edit_file" } } else { name };
    var subject=arena_empty();
    var target=arena_empty();
    var first:i64=0;
    var last:i64=0;
    if ok && (name=="read_file" || writing) {
        let path=kar_read_path(args);
        let rel=tool_document(app,sid,cwd,path);
        subject=app.put_txt(tool_filename(path));
        target=app.put_txt(rel);
        if name=="read_file" {
            let start,end=kar_read_lines(out);
            first=start;
            last=end;
        }
    }
    app.messages.push(ChatMsg {
        id:alloc_id(app),session_id:sid,kar_turn:app.agent_loops[li].kar_turn,kind:MsgKind.ToolRow,provider:provider,
        title:app.put_txt(title),
        body:if name=="read_file" { app.agent_loop_calls[ci].result } else if writing && ok { arena_empty() }
             else { app.put_txt(out[..utf8_limit(out,2400)]) },
        meta:app.put_txt(if ok { "ok" } else { "error" }),
        delta_add:change.add,delta_del:change.del,timestamp:app.put_txt("tool"),expanded:false,
        tool_subject:subject,tool_path:target,tool_line:first,tool_last:last,..
    });
}

// Drive pending tool calls for `loop_idx`. Returns true if all calls completed and a follow-up step was launched.
fn agent_loop_advance(app: AppState&, loop_idx: i64, now_ms: i64) -> bool {
    if loop_idx < 0 || loop_idx >= app.agent_loops.len { return false; }
    let sid = app.agent_loops[loop_idx].session_id;
    let si = find_session_idx(app, sid);
    if si < 0 { agent_loop_clear(app, sid); return false; }
    let perm = turn_permission(app.agent_loops[loop_idx].policy,app.sessions[si]);
    let prov = app.sessions[si].provider;
    let cwd_path = str(app.txt(app.agent_loops[loop_idx].cwd_path));

    for ci in app.agent_loop_calls.len {
        let tc = app.agent_loop_calls[ci];
        if tc.session_id != sid || tc.done { continue; }
        let tname = str(app.txt(tc.name));
        let targs = str(app.txt(tc.args));
        let mutating = agent_tool_is_mutating(tname);
        app.agent_loop_calls[ci].mutating = mutating;

        if mutating && perm == PermissionMode.PlanOnly {
            let msg = "Blocked by PlanOnly permission mode.";
            app.agent_loop_calls[ci].result = app.put_txt(msg);
            app.agent_loop_calls[ci].is_error = true;
            app.agent_loop_calls[ci].done = true;
            app.messages.push(ChatMsg {
                id: alloc_id(app), session_id: sid, kar_turn: app.agent_loops[loop_idx].kar_turn, kind: MsgKind.ToolRow, provider: prov,
                title: app.put_txt(tname), body: app.put_txt(msg), meta: app.put_txt("blocked"),
                timestamp: app.put_txt("plan"), expanded: false, ..
            });
            continue;
        }

        if mutating && perm == PermissionMode.AskBeforeEdits {
            let mid = alloc_id(app);
            app.agent_loops[loop_idx].waiting_approval = true;
            app.agent_loops[loop_idx].approval_msg_id = mid;
            app.agent_loop_calls[ci].approval_msg_id = mid;
            app.messages.push(ChatMsg {
                id: mid, session_id: sid, kar_turn: app.agent_loops[loop_idx].kar_turn, kind: MsgKind.ToolApproval, provider: prov,
                title: app.put_txt(str(tr(app.zh_locale, "允许智能体调用工具 ", "Allow agent tool "), tname, "?")),
                body: app.put_txt(targs),
                meta: app.put_txt(tname),
                timestamp: app.put_txt("now"), expanded: true,
                approval_cmd: app.put_txt(str("agent_tool:", tname)), approval_state: 0, ..
            });
            app.sessions[si].status = AgentStatus.NeedsYou;
            notify_attention(app, tr(app.zh_locale, "需要确认工具调用", "Tool approval needed"),
                str(app.txt(app.sessions[si].title), " · ", tname), now_ms);
            return false;
        }

        agent_run_call(app,loop_idx,ci,prov,cwd_path,tname,targs,now_ms);
    }

    if goal_budget_exceeded(app, sid) {
        let lp = app.agent_loops[loop_idx];
        let summary = str(tr(app.zh_locale, "已达到目标 Token 预算上限，自主循环暂停。", "Goal token budget reached; autonomous loop paused."));
        var log=KarActivity {..};
        capture_kar_files(app,sid,lp.kar_turn,summary,now_ms-lp.started_ms,log);
        let saved = kar_complete_turn_activity(app.txt(app.kar_store_dir), app.txt(lp.chat_id), lp.kar_turn,
            app.txt(lp.runtime_name), app.txt(lp.bin_name), cwd_path, app.txt(lp.model_name),
            app.txt(lp.thread_id), app.txt(lp.prompt_text), summary, app.txt(lp.tools_log),
            capture_worktree_tree_sha(cwd_path, app.txt(app.kar_store_dir)),log);
        app.messages.push(ChatMsg {
            id: alloc_id(app), session_id: sid, kar_turn: lp.kar_turn, kind: MsgKind.SystemNote, provider: prov,
            title: app.put_txt(tr(app.zh_locale, "预算已达上限", "Budget limit reached")),
            body: app.put_txt(summary), meta: app.put_txt("goal"), timestamp: app.put_txt("now"), expanded: true, ..
        });
        if saved { kar_turn_saved(app, si, lp.kar_turn); }
        app.sessions[si].status = if saved { AgentStatus.NeedsYou } else { AgentStatus.Error };
        if app.sessions[si].task_group >= 0 && lp.kar_turn == 1 {
            app.sessions[si].task_status = if saved { AgentStatus.Idle } else { AgentStatus.Error };
            app.sessions[si].task_finished = true;
        }
        agent_loop_clear(app, sid);
        return false;
    }

    app.agent_loops[loop_idx].waiting_approval = false;
    app.agent_loops[loop_idx].approval_msg_id = -1;
    app.agent_loops[loop_idx].step++;
    launch_agent_continuation_step(app, loop_idx, now_ms)
}

fn agent_loop_handle_approval(app: AppState&, msg_id: i64, allow: bool, always: bool, now_ms: i64) -> bool {
    for li in app.agent_loops.len {
        if !app.agent_loops[li].active || !app.agent_loops[li].waiting_approval ||
           app.agent_loops[li].approval_msg_id != msg_id { continue; }
        let sid = app.agent_loops[li].session_id;
        // An array offset can change when another chat finishes while this
        // approval is on screen. Identify the call by its session and card.
        var ci = -1;
        for i in app.agent_loop_calls.len {
            let tc = app.agent_loop_calls[i];
            if tc.session_id == sid && tc.approval_msg_id == msg_id && !tc.done { ci = i; break; }
        }
        let si = find_session_idx(app, sid);
        if si < 0 || ci < 0 { return false; }
        if allow && turn_permission(app.agent_loops[li].policy,app.sessions[si]) == PermissionMode.PlanOnly {
            show_toast(app, tr(app.zh_locale, "仅规划模式下无法执行工具", "Cannot run tools in plan mode"), false, now_ms);
            return true;
        }

        for m in app.messages.len {
            if app.messages[m].id == msg_id { app.messages[m].approval_state = if allow { 1 } else { 2 }; break; }
        }
        if always && allow {
            app.sessions[si].permission = PermissionMode.FullAccess;
            app.agent_loops[li].policy.permission = PermissionMode.FullAccess;
            let _ = save_chat_preferences(app, si);
        }
        let tname = str(app.txt(app.agent_loop_calls[ci].name));
        let targs = str(app.txt(app.agent_loop_calls[ci].args));
        let cwd_path = str(app.txt(app.agent_loops[li].cwd_path));
        if allow {
            agent_run_call(app,li,ci,app.sessions[si].provider,cwd_path,tname,targs,now_ms);
        } else {
            let denied = "Tool execution rejected by user.";
            app.agent_loop_calls[ci].result = app.put_txt(denied);
            app.agent_loop_calls[ci].is_error = true;
            app.agent_loop_calls[ci].done = true;
        }
        app.agent_loops[li].waiting_approval = false;
        app.agent_loops[li].approval_msg_id = -1;
        let _ = agent_loop_advance(app, li, now_ms);
        return true;
    }
    handle_slash_approval(app,msg_id,allow,always,now_ms)
}
