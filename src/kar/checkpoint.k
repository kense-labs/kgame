namespace kgame;
import os;
import json;
import std;
import kgpui;

// Pure-K Dual-Track Turn Checkpoints, File+Chat Rollback, and Turn Forking:
// - Zero-pollution Git tree snapshots via temporary GIT_INDEX_FILE (never mutates user's real index or git log)
// - Persists `tree_before` / `tree_after` inside `~/.kar-k/k-v1/chat-<id>/<N>` JSON
// - `kar_rollback_dual_track`: restores working tree files to target turn snapshot AND truncates Kar chat turns
// - `kar_fork_chat_to_worktree`: creates an isolated Git worktree at a turn's exact tree snapshot and clones turns 0..N

fn ckpt_valid_sha(s: const u8[:]) -> bool {
    if s.len != 40 && s.len != 64 { return false; }
    for c in s {
        let hex = (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F');
        if !hex { return false; }
    }
    true
}

fn ckpt_is_git_dir(dir: const u8[:]) -> bool {
    if dir.len == 0 || !is_dir(dir) || stat_kind(str(dir, "/.git"), false) == 0 { return false; }
    var o: u8[>..] = [];
    var e: u8[>..] = [];
    // git add -A and checkout-index -a operate on the whole repository.
    // Never snapshot or restore its parent when a subfolder was opened.
    run_cmd_sync(["/usr/bin/git", "rev-parse", "--show-toplevel"], dir, o, e, 1500) == 0 &&
        same_directory(trim_slice(o), dir)
}

// Whole-tree snapshots must never record or overwrite Kar's private files.
// Resolve symlinks before checking a custom KAR_CHAT_DIR against the worktree.
fn ckpt_store_outside(cwd_path: const u8[:], store: const u8[:]) -> bool {
    if store.len == 0 { return true; }
    var root: u8[>..] = [];
    var dir: u8[>..] = [];
    if !realpath(cwd_path, root) || !realpath(store, dir) { return false; }
    root != "/" && dir != root && !str_starts_with(dir, str(root, "/"))
}

// Capture the exact working-tree snapshot (tracked + untracked non-ignored files) as a Git tree SHA
// using a private temporary index file so `.git/index` and `HEAD` are never touched.
fn capture_worktree_tree_sha(cwd_path: const u8[:], store: const u8[:] = "") -> u8[>..] {
    var empty: u8[>..] = [];
    if !ckpt_store_outside(cwd_path, store) || !ckpt_is_git_dir(cwd_path) { return empty; }
    var tmp: u8[>..] = [];
    if !temp_dir(tmp) || tmp.len == 0 { tmp.append("/tmp"); }
    let idx_path = str(tmp, "/kgame-ckpt-idx-", getpid(), "-", time_ns());
    defer { let _ = delete_file(idx_path); }

    let env_arg = str("GIT_INDEX_FILE=", idx_path);
    var o: u8[>..] = [];
    var e: u8[>..] = [];
    // Seed temporary index from HEAD if one exists (unborn repos still work via git add -A)
    let _ = run_cmd_sync(["/usr/bin/env", env_arg, "/usr/bin/git", "read-tree", "HEAD"], cwd_path, o, e, 2500);
    o.clear(); e.clear();
    if run_cmd_sync(["/usr/bin/env", env_arg, "/usr/bin/git", "add", "-A"], cwd_path, o, e, 4000) != 0 {
        return empty;
    }
    o.clear(); e.clear();
    if run_cmd_sync(["/usr/bin/env", env_arg, "/usr/bin/git", "write-tree"], cwd_path, o, e, 3000) != 0 {
        return empty;
    }
    let sha = trim_slice(o);
    if !ckpt_valid_sha(sha) { return empty; }
    str(sha)
}

fn ckpt_list_contains(nul_list: const u8[:], target: const u8[:]) -> bool {
    var start: i64 = 0;
    for i in 0..nul_list.len + 1 {
        if i == nul_list.len || nul_list[i] == 0 {
            if i > start && str_eq(nul_list[start..i], target) { return true; }
            start = i + 1;
        }
    }
    false
}

fn ckpt_prune_empty_parents(root: const u8[:], rel: const u8[:]) {
    var cur = str(rel);
    for _ in 0..16 {
        let next_dir = str(path_dirname(cur));
        if next_dir.len == 0 || str_eq(next_dir, ".") || str_eq(next_dir, cur) { break; }
        let full = str(root, "/", next_dir);
        if !delete_dir(full) { break; }
        cur.clear();
        cur.append(next_dir);
    }
}

fn ckpt_tree_available(cwd_path: const u8[:], sha: const u8[:]) -> bool {
    if !ckpt_valid_sha(sha) || !ckpt_is_git_dir(cwd_path) { return false; }
    var o: u8[>..] = [];
    var e: u8[>..] = [];
    run_cmd_sync(["/usr/bin/git", "cat-file", "-t", sha], cwd_path, o, e, 2000) == 0 &&
        str_eq(trim_slice(o), "tree")
}

// Restore a worktree's non-ignored working files to match `tree_sha` exactly, without touching `.git/` or ignored files.
fn restore_worktree_tree_sha(cwd_path: const u8[:], tree_sha: const u8[:], store: const u8[:] = "") -> bool {
    if !ckpt_store_outside(cwd_path, store) || !ckpt_tree_available(cwd_path, tree_sha) { return false; }
    var o: u8[>..] = [];
    var e: u8[>..] = [];

    // 1. Collect files present in the target tree
    var target_files: u8[>..] = [];
    e.clear();
    if run_cmd_sync(["/usr/bin/git", "ls-tree", "-r", "--name-only", "-z", tree_sha], cwd_path, target_files, e, 3000) != 0 {
        return false;
    }

    // 2. Collect currently tracked + non-ignored untracked files
    var cur_tracked: u8[>..] = [];
    var cur_others: u8[>..] = [];
    e.clear();
    if run_cmd_sync(["/usr/bin/git", "ls-files", "-z"], cwd_path, cur_tracked, e, 3000) != 0 { return false; }
    e.clear();
    if run_cmd_sync(["/usr/bin/git", "ls-files", "--others", "--exclude-standard", "-z"], cwd_path, cur_others, e, 3000) != 0 { return false; }

    // 3. Checkout target tree via temporary index file
    var tmp: u8[>..] = [];
    if !temp_dir(tmp) || tmp.len == 0 { tmp.append("/tmp"); }
    let idx_path = str(tmp, "/kgame-restore-idx-", getpid(), "-", time_ns());
    defer { let _ = delete_file(idx_path); }
    let env_arg = str("GIT_INDEX_FILE=", idx_path);

    o.clear(); e.clear();
    if run_cmd_sync(["/usr/bin/env", env_arg, "/usr/bin/git", "read-tree", tree_sha], cwd_path, o, e, 3000) != 0 {
        return false;
    }
    o.clear(); e.clear();
    if target_files.len > 0 {
        if run_cmd_sync(["/usr/bin/env", env_arg, "/usr/bin/git", "checkout-index", "-a", "-f"], cwd_path, o, e, 4000) != 0 {
            return false;
        }
    }

    // 4. Delete files that exist now (tracked or non-ignored untracked) but did not exist in target_sha
    for list in [cur_tracked[..], cur_others[..]] {
        var start: i64 = 0;
        for i in 0..list.len + 1 {
            if i == list.len || list[i] == 0 {
                if i > start {
                    let rel = list[start..i];
                    if !ckpt_list_contains(target_files, rel) && document_path_ok(cwd_path, rel) {
                        let abs = str(cwd_path, "/", rel);
                        if stat_kind(abs, false) == 1 || stat_kind(abs, false) == 3 {
                            if !delete_file(abs) { return false; }
                            ckpt_prune_empty_parents(cwd_path, rel);
                        }
                    }
                }
                start = i + 1;
            }
        }
    }
    true
}

// Snapshots belong to the same atomic write and lock as the turn. Reopening
// the file after releasing the lock can resurrect a rolled-back turn.
fn kar_tree_field(key: const u8[:], sha: const u8[:]) -> u8[>..] {
    if !ckpt_valid_sha(sha) { return str(""); }
    str(",", kar_json_quote(key), ":", kar_json_quote(sha))
}

fn kar_reserve_turn_with_tree(store_base: const u8[:], chat_id: const u8[:], prompt: const u8[:],
                              runtime: const u8[:], bin: const u8[:], cwd_path: const u8[:],
                              model: const u8[:], thread: const u8[:], tree_before: const u8[:], attachment_total:i64=0,
                              expected_turn:i64= -1) -> i64 {
    kar_reserve_turn(store_base, chat_id, prompt, runtime, bin, cwd_path, model, thread, tree_before,attachment_total,expected_turn)
}

fn kar_complete_turn_with_tree(store_base: const u8[:], chat_id: const u8[:], turn_num: i64,
                               runtime: const u8[:], bin: const u8[:], cwd_path: const u8[:],
                               model: const u8[:], thread: const u8[:], prompt: const u8[:],
                               answer: const u8[:], tools_summary: const u8[:],
                               tree_after: const u8[:]) -> bool {
    kar_complete_turn(store_base, chat_id, turn_num, runtime, bin, cwd_path, model, thread, prompt, answer, tools_summary, tree_after)
}

fn kar_read_turn_trees(chat_dir: const u8[:], turn_num: i64,
                       out_before: u8[>..]&, out_after: u8[>..]&) -> bool {
    out_before.clear();
    out_after.clear();
    var data: u8[>..] = [];
    if !read_file(str(chat_dir, "/", turn_num), data) { return false; }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(data, nodes, decoded);
    if err.len > 0 { return false; }
    out_before.append(kar_json_field(root, "tree_before"));
    out_after.append(kar_json_field(root, "tree_after"));
    true
}

fn kar_checkpoint_sha_at(chat_dir: const u8[:], target_turn: i64, out_sha: u8[>..]&) -> bool {
    out_sha.clear();
    var tb: u8[>..] = [];
    var ta: u8[>..] = [];
    if target_turn > 0 && kar_read_turn_trees(chat_dir, target_turn, tb, ta) && ckpt_valid_sha(ta) {
        out_sha.append(ta);
        return true;
    }
    if kar_read_turn_trees(chat_dir, target_turn + 1, tb, ta) && ckpt_valid_sha(tb) {
        out_sha.append(tb);
        return true;
    }
    false
}

// Dual-track rollback: restores workspace files to turn `keep_turn` (when `restore_files` is true and a checkpoint exists)
// and truncates `~/.kar-k/k-v1/chat-<id>` turn records strictly after `keep_turn`.
fn kar_rollback_dual_track(store_base: const u8[:], chat_id: const u8[:], cwd_path: const u8[:],
                           keep_turn: i64, restore_files: bool, out_restored_sha: u8[>..]&,
                           expected_last: i64 = -1) -> bool {
    out_restored_sha.clear();
    if keep_turn < 0 || store_base.len == 0 || !kar_valid_id(chat_id) { return false; }
    let chat_dir = str(store_base, "/", chat_id);
    if stat_kind(chat_dir, false) != 2 { return false; }
    let fd = kar_lock_dir(chat_dir);
    if fd < 0 { return false; }
    defer kar_unlock_fd(fd);

    // Check the writer, identity and latest turn BEFORE touching any files.
    let last = kar_last_turn(chat_dir);
    if keep_turn >= last || (expected_last >= 0 && expected_last != last) { return false; }
    var data: u8[>..] = [];
    if !read_file(str(chat_dir, "/", last), data) { return false; }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(data, nodes, decoded);
    if err.len > 0 || kar_json_field(root, "chat") != chat_id { return false; }
    let status = kar_json_field(root, "status");
    if status != "completed" && status != "acknowledged" { return false; }
    var sha: u8[>..] = [];
    if restore_files && kar_checkpoint_sha_at(chat_dir, keep_turn, sha) {
        if !same_directory(kar_json_field(root, "cwd"), cwd_path) || !ckpt_is_git_dir(cwd_path) { return false; }
        // Preserve edits made by the user or another agent since the last
        // snapshot. A stale checkpoint must never delete new local files.
        let after = kar_json_field(root, "tree_after");
        let expected = if ckpt_valid_sha(after) { str(after) } else { kar_json_field(root, "tree_before") };
        let current = capture_worktree_tree_sha(cwd_path, store_base);
        if current != sha {
            if !ckpt_valid_sha(expected) || current != expected || !restore_worktree_tree_sha(cwd_path, sha, store_base) { return false; }
        }
        out_restored_sha.append(sha);
    }
    var k = last;
    while k > keep_turn {
        if !delete_file(str(chat_dir, "/", k)) { return false; }
        k--;
    }
    true
}

// Stage a complete copy under a private, unlisted directory. A damaged
// source, a pending turn or a failed write must not publish a partial chat.
fn kar_stage_clone(store_base: const u8[:], src_chat_id: const u8[:], at_turn: i64,
                   new_cwd: const u8[:], new_runtime: const u8[:], new_bin: const u8[:],
                   new_model: const u8[:], stage: const u8[:], out_new_id: u8[>..]&,
                   out_snapshot: u8[>..]&,project_fork:bool=false) -> bool {
    if at_turn < 0 || !kar_valid_id(src_chat_id) { return false; }
    let src_dir = str(store_base, "/", src_chat_id);
    if stat_kind(src_dir, false) != 2 { return false; }
    let lock = kar_lock_dir(src_dir);
    if lock < 0 { return false; }
    defer kar_unlock_fd(lock);
    if at_turn > kar_last_turn(src_dir) { return false; }
    // Turn zero and interrupted turns may only have a snapshot in the
    // following record's tree_before. That record is not part of the copy.
    let _ = kar_checkpoint_sha_at(src_dir, at_turn, out_snapshot);
    if !kar_create_chat(stage, new_runtime, new_bin, new_cwd, new_model, out_new_id) { return false; }
    let dst_dir = str(stage, "/", out_new_id);
    // Write turn 0 with explicit `forked_from` lineage metadata
    let meta = str(
        "{\"chat\":", kar_json_quote(out_new_id),
        ",\"runtime\":", kar_json_quote(new_runtime),
        ",\"bin\":", kar_json_quote(new_bin),
        ",\"cwd\":", kar_json_quote(new_cwd),
        ",\"model\":", kar_json_quote(new_model),
        ",\"forked_from\":{\"chat\":", kar_json_quote(src_chat_id), ",\"turn\":", at_turn, "}",
        ",\"thread\":\"\",\"turn\":0,\"status\":\"ready\"}\n"
    );
    if !write_file_atomic(str(dst_dir, "/0"), meta) { return false; }

    var source_root:u8[>..]=[];
    for t in 0..at_turn + 1 {
        var p: u8[>..] = []; var a: u8[>..] = []; var st: u8[>..] = []; var th: u8[>..] = [];
        var m: u8[>..] = []; var rt: u8[>..] = []; var cwd: u8[>..] = []; var tl: u8[>..] = [];
        var tb: u8[>..] = []; var ta: u8[>..] = [];
        var attachment_total:i64= -1;
        var timeline=KarActivity {..};
        if !kar_read_turn_activity(src_dir, t, p, a, st, th, m, rt, cwd, tl, attachment_total,timeline) { return false; }
        if t == 0 {
            if st != "ready" { return false; }
            source_root.append(cwd);
            continue;
        }
        if (st != "completed" && st != "acknowledged") || !kar_read_turn_trees(src_dir, t, tb, ta) { return false; }
        var rec: u8[>..] = [];
        rec.append("{\"chat\":"); rec.append(kar_json_quote(out_new_id));
        rec.append(",\"runtime\":"); rec.append(kar_json_quote(new_runtime));
        rec.append(",\"bin\":"); rec.append(kar_json_quote(new_bin));
        rec.append(",\"cwd\":"); rec.append(kar_json_quote(new_cwd));
        rec.append(",\"model\":"); rec.append(kar_json_quote(new_model));
        rec.append(",\"turn\":"); format(rec, t);
        rec.append(",\"prompt\":"); rec.append(kar_json_quote(p));
        rec.append(kar_attachment_field(attachment_total));
        rec.append(",\"thread\":\"\"");
        if ckpt_valid_sha(tb) { rec.append(",\"tree_before\":"); rec.append(kar_json_quote(tb)); }
        if ckpt_valid_sha(ta) { rec.append(",\"tree_after\":"); rec.append(kar_json_quote(ta)); }
        rec.append(",\"status\":"); rec.append(kar_json_quote(st));
        rec.append(",\"tools\":"); rec.append(kar_json_quote(tl));
        rec.append(kar_turn_mode(timeline));
        if timeline.rows.len>0 && same_directory(source_root,cwd) {
            rec.append(activity_field(timeline,project_fork || same_directory(source_root,new_cwd)));
        }
        rec.append(",\"answer\":"); rec.append(kar_json_quote(a));
        rec.append("}\n");
        if !write_file_atomic(str(dst_dir, "/", t), rec) { return false; }
    }
    true
}

fn kar_discard_clone_stage(stage: const u8[:], cid: const u8[:]) {
    if kar_valid_id(cid) {
        let dir = str(stage, "/", cid);
        var n = kar_last_turn(dir);
        while n >= 0 {
            let _ = delete_file(str(dir, "/", n));
            n--;
        }
        let _ = delete_file(str(dir, "/preferences.json"));
        let _ = delete_file(str(dir, "/sidebar.json"));
        let _ = delete_dir(dir);
    }
    let _ = delete_file(str(stage, "/latest"));
    let _ = delete_dir(stage);
}

fn kar_publish_clone(store: const u8[:], stage: const u8[:], cid: const u8[:]) -> bool {
    let dest = str(store, "/", cid);
    if stat_kind(dest, false) != 0 || !rename_file(str(stage, "/", cid), dest) { return false; }
    let _ = write_file_atomic(str(store, "/latest"), cid);
    true
}

fn kar_clone_chat_history(store_base: const u8[:], src_chat_id: const u8[:], at_turn: i64,
                          new_cwd: const u8[:], new_runtime: const u8[:], new_bin: const u8[:],
                          new_model: const u8[:], out_new_id: u8[>..]&) -> bool {
    out_new_id.clear();
    if store_base.len == 0 { return false; }
    let stage = str(store_base, "/.fork-", getpid(), "-", time_ns());
    if stat_kind(stage, false) != 0 || !make_dir(stage) { return false; }
    var cid: u8[>..] = [];
    var snapshot: u8[>..] = [];
    defer kar_discard_clone_stage(stage, cid);
    if !chmod(stage, 448) || !kar_stage_clone(store_base, src_chat_id, at_turn, new_cwd, new_runtime,
            new_bin, new_model, stage, cid, snapshot) || !kar_publish_clone(store_base, stage, cid) { return false; }
    out_new_id.append(cid);
    true
}

// Reuse the normal persistence formats in the staging directory before
// publishing the chat. Neither routine runs the event loop.
fn kar_stage_fork_preferences(app: AppState&, si: i64, stage: const u8[:]) -> bool {
    let store = app.kar_store_dir;
    app.kar_store_dir = app.put_txt(stage);
    defer app.kar_store_dir = store;
    save_chat_preferences(app, si) && save_chat_listing(app, si)
}

fn kar_fork_title(title: const u8[:], turn: i64, zh: bool) -> u8[>..] {
    let suffix = if zh { str(" (分支 #", turn, ")") } else { str(" (fork@", turn, ")") };
    var out: u8[>..] = [];
    for c in title[..utf8_limit(title, 240 - suffix.len)] {
        out.push(if c < 32 || c == 127 { ' ' } else { c });
    }
    out.append(suffix);
    out
}

// Fork a session at `at_turn` into a brand-new isolated Git worktree with optional new backend/model for A/B comparison.
fn kar_fork_chat_to_worktree(app: AppState&, source_sid: i64, at_turn: i64,
                             target_backend: i64, target_model: const u8[:],
                             now_ms: i64, out_new_sid: i64&) -> bool {
    out_new_sid = -1;
    let si = find_session_idx(app, source_sid);
    if si < 0 { return false; }
    let s = app.sessions[si];
    let wi = find_worktree_idx(app, s.worktree_id);
    if wi < 0 { return false; }
    let pi = find_project_idx(app, app.worktrees[wi].project_id);
    if pi < 0 { return false; }

    let backend = if target_backend >= 0 && target_backend < BACKEND_COUNT { target_backend } else { chat_backend(app, source_sid) };
    let model = if target_model.len > 0 { str(target_model) } else { str(menu_model(app, source_sid, backend)) };
    let src_dir = str(app.txt(app.worktrees[wi].path));
    let store = str(app.txt(app.kar_store_dir));
    let src_cid = str(app.txt(s.kar_chat_id));
    let turn = if at_turn >= 0 { at_turn } else { s.kar_turns };

    if at_turn < -1 || turn > s.kar_turns || store.len == 0 || !is_dir(src_dir) { return false; }
    let isolated = app.projects[pi].is_git;
    if (isolated || app.active_worktree_id!=s.worktree_id) && protect_review_draft(app,now_ms) { return false; }
    let slug = str("fork-t", turn, "-", time_ns());
    let dst_dir = if isolated { tree_destination(app.txt(app.projects[pi].path), slug) } else { str(src_dir) };
    let stage = str(store, "/.fork-", getpid(), "-", time_ns());
    if stat_kind(stage, false) != 0 || !make_dir(stage) { return false; }
    var new_cid: u8[>..] = [];
    var sha: u8[>..] = [];
    defer kar_discard_clone_stage(stage, new_cid);
    if !chmod(stage, 448) { return false; }
    let bin = runtime_bin_for_backend(app, backend);
    if src_cid.len > 0 {
        if !kar_stage_clone(store, src_cid, turn, dst_dir, backend_name(backend), bin, model, stage, new_cid, sha,true) { return false; }
    } else if turn != 0 || !kar_create_chat(stage, backend_name(backend), bin, dst_dir, model, new_cid) {
        return false;
    }

    // Dangling checkpoint trees can be pruned by Git. Check them and
    // persist the fork's preferences before creating a branch or running hooks.
    if isolated && sha.len > 0 && (!ckpt_store_outside(src_dir, store) || !ckpt_tree_available(src_dir, sha)) { return false; }
    if stat_kind(str(store, "/", new_cid), false) != 0 { return false; }
    let new_sid = alloc_id(app);
    let title = kar_fork_title(app.txt(s.title), turn, app.zh_locale);
    app.sessions.push(SessionInfo {
        id: new_sid,
        worktree_id: s.worktree_id,
        kar_chat_id: app.put_txt(new_cid),
        kar_thread_id: arena_empty(),
        kar_turns: turn,
        provider: backend_to_provider(backend),
        model: app.put_txt(model),
        title: app.put_txt(title),
        age: app.put_txt("now"),
        last_activity_s: time_ns() / 1000000000,
        status: AgentStatus.Ready,
        permission: s.permission,
        custom_title: true,
        ..
    });

    let staged = kar_stage_fork_preferences(app, app.sessions.len - 1, stage);
    var forked = app.sessions[app.sessions.len - 1];
    let _ = app.sessions.pop();
    if !staged { return false; }

    var dst_wt_id = s.worktree_id;
    if isolated {
        var tmp_sid: i64 = -1;
        var tmp_dir: u8[>..] = [];
        var tmp_br: u8[>..] = [];
        let new_wt = git_create_worktree_core(app, pi, slug, "", backend, CreateFromTab.Name, now_ms, tmp_sid, tmp_dir, tmp_br, src_dir);
        if new_wt <= 0 || !same_directory(dst_dir, tmp_dir) { return false; }
        dst_wt_id = new_wt;
        if sha.len > 0 && !restore_worktree_tree_sha(tmp_dir, sha, store) {
            return false;
        }
    }
    if !kar_publish_clone(store, stage, new_cid) { return false; }
    forked.worktree_id = dst_wt_id;
    app.sessions.push(forked);
    app.projects[pi].collapsed = false;

    // Hydrate cloned messages into AppState for the forked session
    var src_msgs: ChatMsg[>..<] = [];
    for m in app.messages {
        if m.session_id == source_sid && m.kar_turn > 0 && m.kar_turn <= turn &&
           !str_starts_with(app.txt(m.timestamp), "step ") && (m.kind == MsgKind.UserPrompt || m.kind == MsgKind.AssistantText ||
            (m.kind==MsgKind.ToolRow && m.tool_item.len>0 && m.tool_offset>=0) || kar_file_activity(app,m)) {
            src_msgs.push(m);
        }
    }
    for m in src_msgs {
        var copy = m;
        copy.id = alloc_id(app);
        copy.session_id = new_sid;
        copy.provider = backend_to_provider(backend);
        if copy.kind==MsgKind.ToolRow {
            let target=activity_target(dst_dir,app.txt(m.tool_path));
            copy.tool_path=app.put_txt(target);
            copy.tool_item=app.put_txt(str("saved-",copy.id));
            copy.tool_candidate=arena_empty();
            if kar_file_activity(app,m) {
                copy.tool_offset=0;
                copy.timestamp=app.put_txt("done");
                copy.meta=arena_empty();
            }
            copy.body=arena_empty();
        }
        app.messages.push(copy);
    }

    if dst_wt_id != app.active_worktree_id {
        switch_active_worktree(app, dst_wt_id, now_ms, false);
    }
    let tid = ensure_pane_tab(app, app.focused_group, PaneKind.Chat, title, backend_to_provider(backend), new_sid, -1);
    if !select_tab(app, tid, now_ms) { return false; }
    app.kar_total_chats++;
    out_new_sid = new_sid;
    let note = if isolated { tr(app.zh_locale, "已在独立工作树分叉对话", "Forked chat into isolated worktree") }
        else { tr(app.zh_locale, "已分叉对话", "Forked chat") };
    show_toast(app, note, false, now_ms);
    true
}
