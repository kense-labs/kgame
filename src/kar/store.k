namespace kgame;
import os;
import json;
import std;

// Real Pure-K Kar Persistence Engine (ported directly from kense-labs/kar/kar.k):
// - Compatible `~/.kar-k/k-v1/chat-<id>/0,1,2...` atomic numbered turn log
// - POSIX non-blocking `flock` exclusive write locks per chat
// - Exponential + binary search `kar_last_turn(dir)`
// - Crash-safe turn reservation (`pending` -> `completed` / `acknowledged`)
// - Turn checkpoint rollback (`kar_rollback_to_turn`)
// - Real provider API key & workspace project list persistence (`~/.kwrok/providers.json`, `~/.kwrok/workspace.json`)

extern fn kar_c_open(path: u8&, flags: i32) -> i32 = "open";
extern fn kar_c_flock(fd: i32, mode: i32) -> i32 = "flock";
extern fn kar_c_close(fd: i32) -> i32 = "close";

// Kar turn records are read directly into caller buffers via `kar_read_turn`.

fn kar_json_quote(s: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    json::format_string(out, s);
    out
}

fn kar_json_field(n: json::Node?, key: const u8[:]) -> u8[>..] {
    let v, ok = json::as_string(json::member(n, key));
    if ok { str(v) } else { str("") }
}

fn kar_valid_id(s: const u8[:]) -> bool {
    if s.len == 0 || s.len > 128 || s[0] == '-' { return false; }
    for c in s {
        if !((c >= '0' && c <= '9') || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '-' || c == '_') {
            return false;
        }
    }
    true
}

// Never interpret malformed or overflowing input as a request to delete
// the entire conversation (turn zero).
fn kar_parse_turn(value: const u8[:]) -> i64 {
    let s = trim_slice(value);
    if s.len == 0 { return -1; }
    var n: i64 = 0;
    for c in s {
        if c < '0' || c > '9' { return -1; }
        let digit = (c - '0') as i64;
        if n > (9223372036854775807 - digit) / 10 { return -1; }
        n = n * 10 + digit;
    }
    n
}

fn kar_lock_dir(path: const u8[:]) -> i32 {
    var name = str(path);
    name.push(0);
    // macOS O_CLOEXEC = 0x1000000; LOCK_EX | LOCK_NB = 6
    let fd = kar_c_open(name[0], 0x1000000);
    if fd < 0 { return -1; }
    if kar_c_flock(fd, 6) != 0 {
        let _ = kar_c_close(fd);
        return -1;
    }
    fd
}

fn kar_unlock_fd(fd: i32) {
    if fd >= 0 { let _ = kar_c_close(fd); }
}

// Finalizing an existing reservation is the one operation we should
// briefly retry when another process is saving this chat's preferences.
// Keep new reservations and destructive operations non-blocking.
fn kar_lock_reserved_turn(dir: const u8[:]) -> i32 {
    var fd = kar_lock_dir(dir);
    for delay in [2, 4, 8, 16, 32] {
        if fd >= 0 { break; }
        sleep_ms(delay);
        fd = kar_lock_dir(dir);
    }
    fd
}

fn kar_store_root() -> u8[>..] {
    var env_dir: u8[>..] = [];
    if env("KAR_CHAT_DIR", env_dir) && env_dir.len > 0 {
        let _ = make_dir(env_dir);
        let base = str(env_dir, "/k-v1");
        let _ = make_dir(base);
        return base;
    }
    var home: u8[>..] = [];
    if env("HOME", home) && home.len > 0 {
        let top = str(home, "/.kar-k");
        let _ = make_dir(top);
        let base = str(top, "/k-v1");
        let _ = make_dir(base);
        return base;
    }
    let fallback = str(".kar-k");
    let _ = make_dir(fallback);
    let base = str(fallback, "/k-v1");
    let _ = make_dir(base);
    base
}

// Exponential + binary search for the final turn number in a chat directory (exact kar.k algorithm).
fn kar_last_turn(dir: const u8[:]) -> i64 {
    if !file_exists(str(dir, "/0")) { return -1; }
    var lo: i64 = 0;
    var hi: i64 = 1;
    while file_exists(str(dir, "/", hi)) {
        lo = hi;
        hi *= 2;
    }
    while hi - lo > 1 {
        let mid = lo + (hi - lo) / 2;
        if file_exists(str(dir, "/", mid)) { lo = mid; }
        else { hi = mid; }
    }
    lo
}

fn kar_create_chat(store_base: const u8[:], runtime: const u8[:], bin: const u8[:],
                   cwd_path: const u8[:], model: const u8[:], out_id: u8[>..]&) -> bool {
    out_id.clear();
    if store_base.len == 0 || !make_dir(store_base) { return false; }
    let id = str("chat-", time_ns(), "-", getpid());
    let chat_dir = str(store_base, "/", id);
    if stat_kind(chat_dir, false) != 0 || !make_dir(chat_dir) { return false; }
    let meta = str(
        "{\"chat\":", kar_json_quote(id),
        ",\"runtime\":", kar_json_quote(runtime),
        ",\"bin\":", kar_json_quote(bin),
        ",\"cwd\":", kar_json_quote(cwd_path),
        ",\"model\":", kar_json_quote(model),
        ",\"thread\":\"\",\"turn\":0,\"status\":\"ready\"}\n"
    );
    if !chmod(chat_dir, 448) || !write_file_atomic(str(chat_dir, "/0"), meta) {
        let _ = delete_dir(chat_dir);
        return false;
    }
    out_id.append(id);
    let _ = write_file_atomic(str(store_base, "/latest"), out_id);
    true
}

// Only a count belongs in the transcript. Old records lack this field, so
// their prompts cannot be assumed safe to replay without confirmation.
fn kar_attachment_count(root:json::Node?) -> i64 {
    let n,ok=json::as_i64(json::member(root,"attachment_count"));
    if ok && n>=0 && n<=ATTACHMENT_LIMIT { n } else { -1 }
}
fn kar_attachment_field(n:i64) -> u8[>..] {
    if n<0 || n>ATTACHMENT_LIMIT { return str(""); }
    str(",\"attachment_count\":",n)
}

// Reserve turn n+1 atomically as `pending` before launching any AI provider or CLI.
// Returns the reserved turn number (>0), or -1 if locked / previous turn is unresolved pending.
fn kar_reserve_turn(store_base: const u8[:], chat_id: const u8[:], prompt: const u8[:],
                    runtime: const u8[:], bin: const u8[:], cwd_path: const u8[:],
                    model: const u8[:], thread: const u8[:], tree_before: const u8[:] = "", attachment_total:i64=0,
                    expected_turn:i64= -1) -> i64 {
    if store_base.len == 0 || !kar_valid_id(chat_id) { return -1; }
    let chat_dir = str(store_base, "/", chat_id);
    let fd = kar_lock_dir(chat_dir);
    if fd < 0 { return -1; }
    defer kar_unlock_fd(fd);

    let n = kar_last_turn(chat_dir);
    // A Studio panel can outlive changes made by another app window.
    // Compare its revision while holding the same lock as the new write.
    if n < 0 || (expected_turn>=0 && n!=expected_turn) { return -1; }
    var prev_data: u8[>..] = [];
    if !read_file(str(chat_dir, "/", n), prev_data) { return -1; }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(prev_data, nodes, decoded);
    if err.len > 0 { return -1; }
    let st = kar_json_field(root, "status");
    if expected_turn>=0 {
        let turn,ok=json::as_i64(json::member(root,"turn"));
        if !ok || turn!=n || kar_json_field(root,"chat")!=chat_id || kar_json_field(root,"cwd")!=cwd_path { return -1; }
    }
    if st != "ready" && st != "completed" && st != "acknowledged" { return -1; }

    let next_n = n + 1;
    let rec = str(
        "{\"chat\":", kar_json_quote(chat_id),
        ",\"runtime\":", kar_json_quote(runtime),
        ",\"bin\":", kar_json_quote(bin),
        ",\"cwd\":", kar_json_quote(cwd_path),
        ",\"model\":", kar_json_quote(model),
        ",\"turn\":", next_n,
        ",\"prompt\":", kar_json_quote(prompt),
        kar_attachment_field(attachment_total),
        ",\"thread\":", kar_json_quote(thread),
        kar_tree_field("tree_before", tree_before),
        ",\"status\":\"pending\"}\n"
    );
    if !write_file_atomic(str(chat_dir, "/", next_n), rec) { return -1; }
    next_n
}

// Optional transcript presentation only. Never persist tool input, output,
// backend item IDs or absolute paths in this journal. The answer remains the
// only assistant text used by the provider and by older Kar clients.
struct KarActivityRow {
    kind:Span, status:Span, subject:Span, path:Span, line:i64, last:i64, offset:i64, add:i64, del:i64,
}
root struct KarActivity {
    rows:KarActivityRow[>..<], bytes:u8[>..], worked_ms:i64= -1,
    goal_prompt:bool=false, plan_prompt:bool=false, plan_result:bool=false,
}
// Presentation metadata is independent of tool events. A zero-tool reply
// can still be a plan, and a plain follow-up must not inherit a Goal token.
fn kar_turn_mode(log:KarActivity&) -> const u8[:] {
    if log.goal_prompt && log.plan_prompt { return ",\"turn_mode\":\"goal\",\"read_only_plan\":true"; }
    if log.goal_prompt { return ",\"turn_mode\":\"goal\""; }
    if log.plan_result { return ",\"turn_mode\":\"plan\""; }
    if log.plan_prompt { return ",\"read_only_plan\":true"; }
    ""
}
fn activity_put(log:KarActivity&,value:const u8[:]) -> Span {
    let start=log.bytes.len;
    log.bytes.append(value);
    Span {start,value.len}
}
fn activity_get(log:KarActivity&,field:Span) -> const u8[:] {
    log.bytes[field.start..field.start+field.len]
}

// Acknowledged user input stays separate from file targets and tool data.
fn activity_steer(log:KarActivity&,answer:const u8[:],text:const u8[:],offset:i64) -> bool {
    if text.len==0 || text.len>8192 || log.rows.len>=128 || log.bytes.len+text.len+9>32768 ||
       offset<0 || offset>answer.len || utf8_limit(answer,offset)!=offset ||
       (log.rows.len>0 && log.rows[log.rows.len-1].offset>offset) { return false; }
    log.rows.push(KarActivityRow {activity_put(log,"steer"),activity_put(log,"done"),activity_put(log,text),
        arena_empty(),0,0,offset,0,0});
    true
}

fn activity_add(log:KarActivity&,answer:const u8[:],kind:const u8[:],status:const u8[:],
                subject:const u8[:],path:const u8[:],line:i64,last:i64,offset:i64,add:i64=0,del:i64=0) -> bool {
    if log.rows.len>=128 || kind.len>24 || status.len>10 || subject.len>255 || path.len>2048 ||
       log.bytes.len+kind.len+status.len+subject.len+path.len>32768 { return false; }
    if kind!="read_file" && kind!="command" && kind!="search" && kind!="mcp" && kind!="tool" &&
       !tool_change_title(kind) && kind!="list_files" { return false; }
    if status!="done" && status!="stopped" && status!="error" { return false; }
    if offset<0 || offset>answer.len || utf8_limit(answer,offset)!=offset ||
       (log.rows.len>0 && log.rows[log.rows.len-1].offset>offset) { return false; }
    if line<0 || line>2147483647 || last<0 || last>2147483647 ||
       (last>0 && (line==0 || last<line)) { return false; }
    if kind!="read_file" && (line>0 || (!tool_change_title(kind) && (path.len>0 || (subject.len>0 && kind!="list_files")))) { return false; }
    if add<0 || del<0 || add>2097152 || del>2097152 || (kind=="create_file" && del!=0) ||
       ((add>0 || del>0) && (!tool_change_title(kind) || status!="done" || subject.len==0)) { return false; }
    if subject.len>0 && tool_filename(subject)!=subject { return false; }
    if path.len>0 && (status!="done" || path[0]=='/' || path_basename(path)!=subject ||
        str_contains_ci(str("/",path,"/"),"/../") || str_contains_ci(path,"//")) { return false; }
    for c in path { if c<32 || c==127 { return false; } }
    log.rows.push(KarActivityRow {activity_put(log,kind),activity_put(log,status),activity_put(log,subject),
        activity_put(log,path),line,last,offset,add,del});
    true
}

fn activity_field(log:KarActivity&,paths:bool=true) -> u8[>..] {
    if log.rows.len==0 { return str(""); }
    var data=str(",\"activity_v1\":{\"worked_ms\":",log.worked_ms,",\"items\":[");
    for i in log.rows.len {
        if i>0 { data.push(','); }
        let row=log.rows[i];
        if activity_get(log,row.kind)=="steer" {
            data.append(str("{\"kind\":\"steer\",\"offset\":",row.offset,",\"text\":"));
            json::format_string(data,activity_get(log,row.subject));
            data.push('}');
            continue;
        }
        data.append("{\"kind\":"); json::format_string(data,activity_get(log,row.kind));
        data.append(",\"status\":"); json::format_string(data,activity_get(log,row.status));
        data.append(str(",\"offset\":",row.offset,",\"line\":",row.line,",\"last\":",row.last));
        if row.add!=0 || row.del!=0 { data.append(str(",\"add\":",row.add,",\"del\":",row.del)); }
        data.append(",\"file\":"); json::format_string(data,activity_get(log,row.subject));
        data.append(",\"path\":"); json::format_string(data,if paths { activity_get(log,row.path) } else { "" });
        data.push('}');
    }
    data.append("]}");
    data
}

fn activity_decode(log:KarActivity&,node:json::Node?,answer:const u8[:]) -> bool {
    let ms,ok=json::as_i64(json::member(node,"worked_ms"));
    if !ok || ms< -1 || ms>31536000000 { return false; }
    let items=json::member(node,"items");
    guard items else { return false; }
    match items.val { Arr => {}, _ => { return false; }, }
    var entry=items.first;
    while entry {
        let kind,k=json::as_string(json::member(entry,"kind"));
        if k && kind=="steer" {
            let at,valid=json::as_i64(json::member(entry,"offset"));
            if !valid || !activity_steer(log,answer,kar_json_field(entry,"text"),at) { return false; }
            entry .= entry.next;
            continue;
        }
        let status,s=json::as_string(json::member(entry,"status"));
        let file,f=json::as_string(json::member(entry,"file"));
        let path,p=json::as_string(json::member(entry,"path"));
        let line,l=json::as_i64(json::member(entry,"line"));
        let last,n=json::as_i64(json::member(entry,"last"));
        let offset,o=json::as_i64(json::member(entry,"offset"));
        let add,has_add=json::as_i64(json::member(entry,"add"));
        let del,has_del=json::as_i64(json::member(entry,"del"));
        if !k || !s || !f || !p || !l || !n || !o || has_add!=has_del ||
           (json::member(entry,"add") && !has_add) || (json::member(entry,"del") && !has_del) ||
           !activity_add(log,answer,kind,status,file,path,line,last,offset,add,del) { return false; }
        entry .= entry.next;
    }
    log.worked_ms=ms;
    log.rows.len>0
}

fn kar_complete_turn(store_base: const u8[:], chat_id: const u8[:], turn_num: i64,
                     runtime: const u8[:], bin: const u8[:], cwd_path: const u8[:],
                     model: const u8[:], thread: const u8[:], prompt: const u8[:],
                     answer: const u8[:], tools_summary: const u8[:], tree_after: const u8[:] = "") -> bool {
    var log=KarActivity {..};
    kar_complete_turn_activity(store_base,chat_id,turn_num,runtime,bin,cwd_path,model,thread,prompt,
        answer,tools_summary,tree_after,log)
}

fn kar_complete_turn_activity(store_base: const u8[:], chat_id: const u8[:], turn_num: i64,
                     runtime: const u8[:], bin: const u8[:], cwd_path: const u8[:],
                     model: const u8[:], thread: const u8[:], prompt: const u8[:],
                     answer: const u8[:], tools_summary: const u8[:], tree_after: const u8[:], log:KarActivity&) -> bool {
    if store_base.len == 0 || !kar_valid_id(chat_id) { return false; }
    let chat_dir = str(store_base, "/", chat_id);
    let fd = kar_lock_reserved_turn(chat_dir);
    if fd < 0 { return false; }
    defer kar_unlock_fd(fd);

    if turn_num <= 0 || kar_last_turn(chat_dir) != turn_num { return false; }
    var data: u8[>..] = [];
    if !read_file(str(chat_dir,"/",turn_num),data) { return false; }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(data,nodes,decoded);
    if err.len > 0 || kar_json_field(root,"chat") != chat_id || kar_json_field(root,"status") != "pending" ||
        !str_eq(kar_json_field(root,"prompt"),prompt) || !str_eq(kar_json_field(root,"runtime"),runtime) { return false; }

    let rec = str(
        "{\"chat\":", kar_json_quote(chat_id),
        ",\"runtime\":", kar_json_quote(runtime),
        ",\"bin\":", kar_json_quote(bin),
        ",\"cwd\":", kar_json_quote(cwd_path),
        ",\"model\":", kar_json_quote(model),
        ",\"turn\":", turn_num,
        ",\"prompt\":", kar_json_quote(prompt),
        kar_attachment_field(kar_attachment_count(root)),
        ",\"thread\":", kar_json_quote(thread),
        kar_tree_field("tree_before", kar_json_field(root, "tree_before")),
        kar_tree_field("tree_after", tree_after),
        ",\"status\":\"completed\"",
        ",\"tools\":", kar_json_quote(tools_summary),
        kar_turn_mode(log),
        activity_field(log),
        ",\"answer\":", kar_json_quote(answer), "}\n"
    );
    let ok = write_file_atomic(str(chat_dir, "/", turn_num), rec);
    if ok { let _ = write_file_atomic(str(store_base, "/latest"), chat_id); }
    ok
}

fn kar_acknowledge_uncertain(store_base: const u8[:], chat_id: const u8[:], turn_num: i64) -> bool {
    var log=KarActivity {..};
    kar_acknowledge_activity(store_base,chat_id,turn_num,log)
}

// An interrupted turn has no final assistant answer. It can still have
// user messages confirmed by the CLI before the first answer delta.
fn kar_acknowledge_activity(store_base: const u8[:], chat_id: const u8[:], turn_num: i64, log:KarActivity&) -> bool {
    if store_base.len == 0 || !kar_valid_id(chat_id) { return false; }
    let chat_dir = str(store_base, "/", chat_id);
    let fd = kar_lock_reserved_turn(chat_dir);
    if fd < 0 { return false; }
    defer kar_unlock_fd(fd);

    let n = kar_last_turn(chat_dir);
    if n <= 0 || n != turn_num { return false; }
    var data: u8[>..] = [];
    if !read_file(str(chat_dir, "/", n), data) { return false; }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(data, nodes, decoded);
    if err.len > 0 { return false; }
    if kar_json_field(root, "chat") != chat_id || kar_json_field(root, "status") != "pending" { return false; }

    let rec = str(
        "{\"chat\":", kar_json_quote(kar_json_field(root, "chat")),
        ",\"runtime\":", kar_json_quote(kar_json_field(root, "runtime")),
        ",\"bin\":", kar_json_quote(kar_json_field(root, "bin")),
        ",\"cwd\":", kar_json_quote(kar_json_field(root, "cwd")),
        ",\"model\":", kar_json_quote(kar_json_field(root, "model")),
        ",\"turn\":", n,
        ",\"prompt\":", kar_json_quote(kar_json_field(root, "prompt")),
        kar_attachment_field(kar_attachment_count(root)),
        ",\"thread\":", kar_json_quote(kar_json_field(root, "thread")),
        kar_tree_field("tree_before", kar_json_field(root, "tree_before")),
        kar_turn_mode(log),activity_field(log),
        ",\"status\":\"acknowledged\"}\n"
    );
    write_file_atomic(str(chat_dir, "/", n), rec)
}

// Checkpoint Rollback: delete turns strictly after `keep_turn` (preserving contiguous 0..keep_turn).
fn kar_rollback_to_turn(store_base: const u8[:], chat_id: const u8[:], keep_turn: i64) -> bool {
    var unused: u8[>..] = [];
    kar_rollback_dual_track(store_base, chat_id, "", keep_turn, false, unused)
}

fn kar_read_turn(chat_dir: const u8[:], turn_num: i64, out_prompt: u8[>..]&, out_answer: u8[>..]&,
                 out_status: u8[>..]&, out_thread: u8[>..]&, out_model: u8[>..]&,
                 out_runtime: u8[>..]&, out_cwd: u8[>..]&, out_tools: u8[>..]&) -> bool {
    var ignored:i64= -1;
    kar_read_turn_with_count(chat_dir,turn_num,out_prompt,out_answer,out_status,out_thread,out_model,
                             out_runtime,out_cwd,out_tools,ignored)
}

fn kar_read_turn_with_count(chat_dir: const u8[:], turn_num: i64, out_prompt: u8[>..]&, out_answer: u8[>..]&,
                            out_status: u8[>..]&, out_thread: u8[>..]&, out_model: u8[>..]&,
                            out_runtime: u8[>..]&, out_cwd: u8[>..]&, out_tools: u8[>..]&, attachment_total:i64&) -> bool {
    var log=KarActivity {..};
    kar_read_turn_activity(chat_dir,turn_num,out_prompt,out_answer,out_status,out_thread,out_model,
                           out_runtime,out_cwd,out_tools,attachment_total,log,false)
}

fn kar_read_turn_activity(chat_dir: const u8[:], turn_num: i64, out_prompt: u8[>..]&, out_answer: u8[>..]&,
                            out_status: u8[>..]&, out_thread: u8[>..]&, out_model: u8[>..]&,
                            out_runtime: u8[>..]&, out_cwd: u8[>..]&, out_tools: u8[>..]&, attachment_total:i64&,
                            log:KarActivity&,with_activity:bool=true) -> bool {
    log.rows.clear();
    log.bytes.clear();
    log.worked_ms= -1;
    var data: u8[>..] = [];
    if !read_file(str(chat_dir, "/", turn_num), data) { return false; }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(data, nodes, decoded);
    if err.len > 0 { return false; }
    attachment_total=kar_attachment_count(root);
    out_prompt.clear(); out_prompt.append(kar_json_field(root, "prompt"));
    out_answer.clear(); out_answer.append(kar_json_field(root, "answer"));
    out_status.clear(); out_status.append(kar_json_field(root, "status"));
    out_thread.clear(); out_thread.append(kar_json_field(root, "thread"));
    out_model.clear(); out_model.append(kar_json_field(root, "model"));
    out_runtime.clear(); out_runtime.append(kar_json_field(root, "runtime"));
    out_cwd.clear(); out_cwd.append(kar_json_field(root, "cwd"));
    out_tools.clear(); out_tools.append(kar_json_field(root, "tools"));
    log.goal_prompt=false;
    log.plan_prompt=false;
    log.plan_result=false;
    if with_activity && ((out_status=="completed" && out_answer.len>0) || (out_status=="acknowledged" && out_answer.len==0)) {
        let mode=kar_json_field(root,"turn_mode");
        let planning,known=json::as_bool(json::member(root,"read_only_plan"));
        log.goal_prompt=mode=="goal";
        log.plan_prompt=mode=="plan" || (known && planning);
        log.plan_result=mode=="plan" && out_answer.len>0 && out_tools!="provider_error" && out_tools!="stopped_by_user";
        let extra=json::member(root,"activity_v1");
        if extra {
            let t,ok=json::as_i64(json::member(root,"turn"));
            if !ok || t!=turn_num || kar_json_field(root,"chat")!=path_basename(chat_dir) ||
               !activity_decode(log,extra,out_answer) {
                log.rows.clear();
                log.bytes.clear();
                log.worked_ms= -1;
            }
        }
    }
    true
}

// --- Real Provider Keys & Workspace Projects Config (`~/.kwrok/`) ---

fn kgame_providers_path() -> u8[>..] {
    let dir = config_dir_path();
    let _ = make_dir(dir);
    str(dir, "/providers.json")
}

fn kgame_projects_path() -> u8[>..] {
    let dir = config_dir_path();
    let _ = make_dir(dir);
    str(dir, "/projects.json")
}

// Persistent API provider credentials (written with owner-readable JSON in ~/.kwrok/providers.json).
struct ProviderConfig {
    active_backend: i64 = 0, // 0=Anthropic, 1=OpenAI, 2=OpenRouter, 3=DeepSeek, 4=Gemini, 5=Ollama, 6=Claude CLI, 7=Codex CLI, 8=Grok CLI
    anthropic_key: Span = Span { 0, 0 },
    openai_key: Span = Span { 0, 0 },
    openrouter_key: Span = Span { 0, 0 },
    deepseek_key: Span = Span { 0, 0 },
    gemini_key: Span = Span { 0, 0 },
    endpoints: Span[BACKEND_COUNT] = [Span { 0,0 };BACKEND_COUNT],
    models: Span[BACKEND_COUNT] = [Span { 0,0 };BACKEND_COUNT],
    chosen: bool = false,
    ollama_url: Span = Span { 0, 0 },
    active_model: Span = Span { 0, 0 },
    ollama_online: bool = false,
}

fn save_provider_config(app: AppState&, cfg: ProviderConfig) -> bool {
    var out: u8[>..] = [];
    out.append("{\n");
    out.append("  \"active_backend\": "); json::format_int(out, cfg.active_backend); out.append(",\n");
    out.append("  \"anthropic_key\": "); json::format_string(out, app.txt(cfg.anthropic_key)); out.append(",\n");
    out.append("  \"openai_key\": "); json::format_string(out, app.txt(cfg.openai_key)); out.append(",\n");
    out.append("  \"openrouter_key\": "); json::format_string(out, app.txt(cfg.openrouter_key)); out.append(",\n");
    out.append("  \"deepseek_key\": "); json::format_string(out, app.txt(cfg.deepseek_key)); out.append(",\n");
    out.append("  \"gemini_key\": "); json::format_string(out, app.txt(cfg.gemini_key)); out.append(",\n");
    for i in 0..BACKEND_COUNT {
        out.append("  "); json::format_string(out,str("endpoint_",i)); out.append(": ");
        json::format_string(out,app.txt(cfg.endpoints[i])); out.append(",\n");
        out.append("  "); json::format_string(out,str("model_",i)); out.append(": ");
        json::format_string(out,app.txt(cfg.models[i])); out.append(",\n");
    }
    out.append("  \"ollama_url\": "); json::format_string(out, app.txt(cfg.ollama_url)); out.append(",\n");
    out.append("  \"active_model\": "); json::format_string(out, app.txt(cfg.active_model)); out.append("\n");
    out.append("}\n");
    let path = kgame_projects_path_sibling("providers.json");
    write_file_atomic(path,out) && chmod(path,384)
}

fn kgame_projects_path_sibling(name: const u8[:]) -> u8[>..] {
    let dir = config_dir_path();
    let _ = make_dir(dir);
    str(dir, "/", name)
}

fn load_provider_config(app: AppState&, cfg: ProviderConfig&) {
    // Default URLs and environment variable auto-import first
    cfg.ollama_url = app.put_txt("http://127.0.0.1:11434");
    cfg.active_model = app.put_txt("claude-sonnet-4-5");
    var tmp: u8[>..] = [];
    if env("ANTHROPIC_API_KEY", tmp) && tmp.len > 0 { cfg.anthropic_key = app.put_txt(tmp); cfg.active_backend = 0; }
    tmp.clear();
    if env("OPENAI_API_KEY", tmp) && tmp.len > 0 { cfg.openai_key = app.put_txt(tmp); if cfg.anthropic_key.len == 0 { cfg.active_backend = 1; cfg.active_model = app.put_txt("gpt-4.1"); } }
    tmp.clear();
    if env("OPENROUTER_API_KEY", tmp) && tmp.len > 0 { cfg.openrouter_key = app.put_txt(tmp); }
    tmp.clear();
    if env("DEEPSEEK_API_KEY", tmp) && tmp.len > 0 { cfg.deepseek_key = app.put_txt(tmp); }
    tmp.clear();
    if env("GEMINI_API_KEY", tmp) && tmp.len > 0 { cfg.gemini_key = app.put_txt(tmp); }

    var raw: u8[>..] = [];
    if !read_file(kgame_providers_path(), raw) { return; }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(raw, nodes, decoded);
    if err.len > 0 { return; }

    let ab, ok_ab = json::as_i64(json::member(root, "active_backend"));
    if ok_ab && ab >= 0 && ab < BACKEND_COUNT { cfg.active_backend = ab; cfg.chosen = true; }
    let ak = kar_json_field(root, "anthropic_key");
    if ak.len > 0 { cfg.anthropic_key = app.put_txt(ak); }
    let ok = kar_json_field(root, "openai_key");
    if ok.len > 0 { cfg.openai_key = app.put_txt(ok); }
    let ork = kar_json_field(root, "openrouter_key");
    if ork.len > 0 { cfg.openrouter_key = app.put_txt(ork); }
    let dk = kar_json_field(root, "deepseek_key");
    if dk.len > 0 { cfg.deepseek_key = app.put_txt(dk); }
    let gk = kar_json_field(root, "gemini_key");
    if gk.len > 0 { cfg.gemini_key = app.put_txt(gk); }
    let cu = kar_json_field(root, "custom_base_url");
    // Older files stored one override. Never share it with another provider.
    if cu.len > 0 && cfg.active_backend < 4 { cfg.endpoints[cfg.active_backend] = app.put_txt(cu); }
    for i in 0..BACKEND_COUNT {
        let endpoint = kar_json_field(root,str("endpoint_",i));
        let model = kar_json_field(root,str("model_",i));
        if endpoint.len > 0 { cfg.endpoints[i] = app.put_txt(endpoint); }
        cfg.models[i] = app.put_txt(model);
    }
    let ou = kar_json_field(root, "ollama_url");
    if ou.len > 0 { cfg.ollama_url = app.put_txt(ou); }
    let am = kar_json_field(root, "active_model");
    cfg.active_model = if am.len > 0 { app.put_txt(am) } else { app.put_txt(backend_default_model(cfg.active_backend)) };
    cfg.models[cfg.active_backend] = cfg.active_model;
}

fn save_project_paths(app: AppState&) -> bool {
    var out: u8[>..] = [];
    out.append("[\n");
    var first=true;
    for proj in app.projects {
        if proj.member_only { continue; }
        if !first { out.append(",\n"); }
        first=false;
        out.append("  ");
        json::format_string(out,app.txt(proj.path));
    }
    if !first { out.push('\n'); }
    out.append("]\n");
    write_file_atomic(kgame_projects_path(), out)
}

fn load_saved_project_paths(out_paths: u8[>..]& ) -> bool {
    out_paths.clear();
    var raw: u8[>..] = [];
    if !read_file(kgame_projects_path(), raw) { return false; }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(raw, nodes, decoded);
    if err.len > 0 { return false; }
    guard root else { return false; }
    var c = root.first;
    var count = 0;
    while c {
        let s, ok = json::as_string(c);
        if ok && s.len > 0 && is_dir(s) {
            out_paths.append(s);
            out_paths.push('\n');
            count++;
        }
        c .= c.next;
    }
    count > 0
}

// Machine-only compatibility for v0.3 account identifiers and installation
// receipts. These values are never used as application labels.
fn v3_storage_slug() -> u8[>..] { str("k","work") }
fn v3_storage_title() -> u8[>..] { str("K","work") }
