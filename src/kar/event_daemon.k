namespace kwrok;
import os;
import json;
import std;
import kgpui;

// Pure-K Background Event-Driven Automations & macOS launchd Integration:
// - Event triggers persisted in `~/.kwrok/event_rules.json`:
//     0 = GitCommit   (fires when HEAD commit SHA changes in target worktree)
//     1 = GitDirty    (fires when modified file count >= threshold)
//     2 = FileChange  (fires when a watched file's mtime advances)
//     3 = CiFailure   (fires when GitHub Actions latest run concludes failure)
//     4 = PrReview    (fires when PR comment count increases)
// - Optional schedule catch-up policy for missed runs
// - macOS LaunchAgent plist generation/install/uninstall under `~/Library/LaunchAgents/ai.kense.kwork.automations.plist`
// - Headless `automation tick` runner so background tasks run even when Kwork GUI is closed!

let EVENT_GIT_COMMIT: i64 = 0;
let EVENT_GIT_DIRTY: i64 = 1;
let EVENT_FILE_CHANGE: i64 = 2;
let EVENT_CI_FAILURE: i64 = 3;
let EVENT_PR_REVIEW: i64 = 4;

struct EventRule {
    id: i64 = 0,
    name: Span,
    dir: Span,
    trigger: i64 = 0,      // EVENT_*
    target_path: Span,     // file path for FileChange, or PR number for PrReview
    threshold: i64 = 1,    // dirty count threshold for GitDirty
    prompt: Span,          // model prompt or empty for Git report
    kind: i64 = 0,         // FLOW_STATUS, FLOW_DIFF, FLOW_AGENT
    backend: i64 = 0,
    model: Span,
    enabled: bool = true,
    catch_up: bool = false,
    last_marker: Span,     // last seen HEAD SHA / mtime / run ID / comment count
    fire_count: i64 = 0,
}

fn event_trigger_name(t: i64) -> const u8[:] {
    if t == EVENT_GIT_COMMIT { return "git_commit"; }
    if t == EVENT_GIT_DIRTY { return "git_dirty"; }
    if t == EVENT_FILE_CHANGE { return "file_change"; }
    if t == EVENT_CI_FAILURE { return "ci_failure"; }
    if t == EVENT_PR_REVIEW { return "pr_review"; }
    "unknown"
}

fn event_rules_path() -> u8[>..] {
    kwrok_projects_path_sibling("event_rules.json")
}

fn save_event_rules(app: AppState&) -> bool {
    var out: u8[>..] = [];
    out.append("{\"version\":1,\"rules\":[");
    for i in app.event_rules.len {
        let r = app.event_rules[i];
        if i > 0 { out.push(','); }
        out.append("{\"id\":"); format(out, r.id);
        out.append(",\"name\":"); json::format_string(out, app.txt(r.name));
        out.append(",\"dir\":"); json::format_string(out, app.txt(r.dir));
        out.append(",\"trigger\":"); format(out, r.trigger);
        out.append(",\"target_path\":"); json::format_string(out, app.txt(r.target_path));
        out.append(",\"threshold\":"); format(out, r.threshold);
        out.append(",\"prompt\":"); json::format_string(out, app.txt(r.prompt));
        out.append(",\"kind\":"); format(out, r.kind);
        out.append(",\"backend\":"); format(out, r.backend);
        out.append(",\"model\":"); json::format_string(out, app.txt(r.model));
        out.append(",\"enabled\":"); json::format_bool(out, r.enabled);
        out.append(",\"catch_up\":"); json::format_bool(out, r.catch_up);
        out.append(",\"last_marker\":"); json::format_string(out, app.txt(r.last_marker));
        out.append(",\"fire_count\":"); format(out, r.fire_count);
        out.push('}');
    }
    out.append("]}\n");
    let path = event_rules_path();
    write_file_atomic(path, out) && chmod(path, 384)
}

fn load_event_rules(app: AppState&) {
    app.event_rules.clear();
    let path = event_rules_path();
    if stat_kind(path, false) != 1 || stat_size(path, false) > 1048576 { return; }
    var raw: u8[>..] = [];
    if !read_file(path, raw) || !kgpui::valid_utf8(raw) { return; }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(raw, nodes, decoded);
    if err.len > 0 || !root { return; }
    let rules = json::member(root, "rules");
    guard rules else { return; }
    var c = rules.first;
    while c && app.event_rules.len < 64 {
        let id, ok = json::as_i64(json::member(c, "id"));
        if ok && id > 0 {
            let tr_val, _ = json::as_i64(json::member(c, "trigger"));
            let th_val, _ = json::as_i64(json::member(c, "threshold"));
            let kd_val, _ = json::as_i64(json::member(c, "kind"));
            let bk_val, _ = json::as_i64(json::member(c, "backend"));
            let en_val, _ = json::as_bool(json::member(c, "enabled"));
            let cu_val, _ = json::as_bool(json::member(c, "catch_up"));
            let fc_val, _ = json::as_i64(json::member(c, "fire_count"));
            app.event_rules.push(EventRule {
                id: id,
                name: app.put_txt(kar_json_field(c, "name")),
                dir: app.put_txt(kar_json_field(c, "dir")),
                trigger: clamp(tr_val, 0, 4),
                target_path: app.put_txt(kar_json_field(c, "target_path")),
                threshold: max(1, th_val),
                prompt: app.put_txt(kar_json_field(c, "prompt")),
                kind: clamp(kd_val, 0, 2),
                backend: clamp(bk_val, 0, BACKEND_COUNT-1),
                model: app.put_txt(kar_json_field(c, "model")),
                enabled: en_val,
                catch_up: cu_val,
                last_marker: app.put_txt(kar_json_field(c, "last_marker")),
                fire_count: max(0, fc_val),
            });
            if id >= app.next_id { app.next_id = id + 1; }
        }
        c .= c.next;
    }
}

fn event_probe_marker(app: AppState&, r: EventRule, out_marker: u8[>..]&) -> bool {
    out_marker.clear();
    let dir = app.txt(r.dir);
    if !is_dir(dir) { return false; }

    if r.trigger == EVENT_GIT_COMMIT {
        let sha = checkout_head(dir);
        if sha.len == 0 { return false; }
        out_marker.append(sha);
        return true;
    }
    if r.trigger == EVENT_GIT_DIRTY {
        let dirty = git_dirty_count(dir);
        if dirty < r.threshold { return false; }
        var o: u8[>..] = [];
        var e: u8[>..] = [];
        let _ = run_cmd_sync(["/usr/bin/git", "status", "--porcelain"], dir, o, e, 2000);
        format(out_marker, dirty); out_marker.push(':'); format(out_marker, hash(o));
        return true;
    }
    if r.trigger == EVENT_FILE_CHANGE {
        let rel = app.txt(r.target_path);
        var abs: u8[>..] = [];
        if !agent_safe_path(dir, rel, false, abs) { return false; }
        let mt = stat_mtime(abs, false);
        let sz = stat_size(abs, false);
        format(out_marker, mt); out_marker.push(':'); format(out_marker, sz);
        return true;
    }
    if r.trigger == EVENT_CI_FAILURE {
        var gh_bin: u8[>..] = [];
        if !find_tool_in_path("gh", gh_bin) { return false; }
        let gh: const u8[:] = gh_bin[..];
        var o: u8[>..] = [];
        var e: u8[>..] = [];
        if run_cmd_sync([gh, "run", "list", "--limit", "1", "--json", "databaseId,conclusion"], dir, o, e, 8000) != 0 {
            return false;
        }
        if str_contains_ci(o, "\"failure\"") {
            out_marker.append(trim_slice(o));
            return true;
        }
        return false;
    }
    if r.trigger == EVENT_PR_REVIEW {
        let pr_num = parse_i64_prefix(app.txt(r.target_path));
        if pr_num <= 0 { return false; }
        var gh_bin: u8[>..] = [];
        if !find_tool_in_path("gh", gh_bin) { return false; }
        let gh: const u8[:] = gh_bin[..];
        let pr_str = str(pr_num);
        var o: u8[>..] = [];
        var e: u8[>..] = [];
        if run_cmd_sync([gh, "pr", "view", pr_str, "--json", "comments,reviews"], dir, o, e, 8000) != 0 {
            return false;
        }
        format(out_marker, hash(o));
        return true;
    }
    false
}

// Evaluate all enabled event rules; fires any rule whose marker changed since last observation!
fn poll_event_rules(app: AppState&, now_ms: i64) -> i64 {
    var fired: i64 = 0;
    var dirty = false;
    for i in app.event_rules.len {
        let r = app.event_rules[i];
        if !r.enabled { continue; }
        var marker: u8[>..] = [];
        if !event_probe_marker(app, r, marker) || marker.len == 0 { continue; }
        let prev = app.txt(r.last_marker);
        if prev.len == 0 {
            // Establish initial baseline marker without spurious first-tick firing unless GitDirty
            app.event_rules[i].last_marker = app.put_txt(marker);
            dirty = true;
            if r.trigger != EVENT_GIT_DIRTY { continue; }
        } else if str_eq(prev, marker) {
            continue;
        } else {
            app.event_rules[i].last_marker = app.put_txt(marker);
            dirty = true;
        }

        // Trigger matched! Execute local Git check or spawn Kar agent turn.
        let dir = str(app.txt(r.dir));
        var detail: u8[>..] = [];
        var ok = false;
        if r.kind == FLOW_STATUS || r.kind == FLOW_DIFF {
            ok = flow_git_report(dir, r.kind, detail);
        } else {
            let prompt = str("[Event ", event_trigger_name(r.trigger), "] ", app.txt(r.prompt));
            var cid: u8[>..] = [];
            let store = str(app.txt(app.kar_store_dir));
            let model = if r.model.len > 0 { str(app.txt(r.model)) } else { str(backend_default_model(r.backend)) };
            if store.len > 0 && kar_create_chat(store, backend_name(r.backend), runtime_bin_for_backend(app, r.backend), dir, model, cid) {
                let sid = alloc_id(app);
                app.sessions.push(SessionInfo {
                    id: sid, worktree_id: app.active_worktree_id, kar_chat_id: app.put_txt(cid),
                    provider: backend_to_provider(r.backend), model: app.put_txt(model),
                    title: app.put_txt(str("[Event] ", app.txt(r.name))), age: app.put_txt("now"),
                    status: AgentStatus.Idle, permission: PermissionMode.FullAccess, custom_title: true, ..
                });
                if backend_is_ready(app, r.backend) {
                    ok = run_assistant_turn(app, sid, prompt, dir, now_ms);
                    detail.append(str("launched agent chat ", cid));
                } else {
                    detail.append(str("queued event chat ", cid, " (backend offline)"));
                    ok = true;
                }
            }
        }

        let stamp = flow_now().stamp;
        app.flow_runs.push(FlowRun {
            id: alloc_id(app),
            stamp: stamp,
            name: app.put_txt(str("[", event_trigger_name(r.trigger), "] ", app.txt(r.name))),
            dir: r.dir,
            chat: arena_empty(),
            detail: app.put_txt(detail[..min(detail.len, 1024)]),
            pending: false,
            ok: ok,
            sid: -1,
        });
        app.event_rules[i].fire_count++;
        fired++;
        dirty = true;
    }
    if dirty { let _ = save_event_rules(app); }
    fired
}

// --- macOS LaunchAgent Background Scheduler (`~/Library/LaunchAgents/ai.kense.kwork.automations.plist`) ---

fn launchd_plist_path() -> u8[>..] {
    var home: u8[>..] = [];
    if !env("HOME", home) || home.len == 0 { return str(""); }
    str(home, "/Library/LaunchAgents/ai.kense.kwork.automations.plist")
}

fn build_launchd_plist_xml(bin_path: const u8[:], interval_secs: i64) -> u8[>..] {
    let iv = max(30, interval_secs);
    var out: u8[>..] = [];
    out.append("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n");
    out.append("<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n");
    out.append("<plist version=\"1.0\"><dict>\n");
    out.append("  <key>Label</key><string>ai.kense.kwork.automations</string>\n");
    out.append("  <key>ProgramArguments</key><array>\n");
    out.append("    <string>"); out.append(bin_path); out.append("</string>\n");
    out.append("    <string>--cli</string>\n");
    out.append("    <string>automation</string>\n");
    out.append("    <string>tick</string>\n");
    out.append("  </array>\n");
    out.append("  <key>StartInterval</key><integer>"); format(out, iv); out.append("</integer>\n");
    out.append("  <key>RunAtLoad</key><true/>\n");
    out.append("</dict></plist>\n");
    out
}

fn install_launchd_agent(bin_path: const u8[:], interval_secs: i64, load_now: bool, out_path: u8[>..]&) -> bool {
    out_path.clear();
    let plist = launchd_plist_path();
    if plist.len == 0 { return false; }
    let lib_dir = path_dirname(path_dirname(plist));
    let agents_dir = path_dirname(plist);
    let _ = make_dir(lib_dir);
    let _ = make_dir(agents_dir);
    let xml = build_launchd_plist_xml(bin_path, interval_secs);
    if !write_file_atomic(plist, xml) { return false; }
    out_path.append(plist);
    if load_now {
        var o: u8[>..] = [];
        var e: u8[>..] = [];
        let _ = run_cmd_sync(["/bin/launchctl", "unload", plist], "", o, e, 3000);
        let _ = run_cmd_sync(["/bin/launchctl", "load", plist], "", o, e, 3000);
    }
    true
}

fn uninstall_launchd_agent(unload_now: bool) -> bool {
    let plist = launchd_plist_path();
    if plist.len == 0 { return false; }
    if unload_now && file_exists(plist) {
        var o: u8[>..] = [];
        var e: u8[>..] = [];
        let _ = run_cmd_sync(["/bin/launchctl", "unload", plist], "", o, e, 3000);
    }
    if file_exists(plist) { return delete_file(plist); }
    true
}
