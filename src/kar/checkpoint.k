namespace kwrok;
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
    if dir.len == 0 || !is_dir(dir) { return false; }
    var o: u8[>..] = [];
    var e: u8[>..] = [];
    run_cmd_sync(["/usr/bin/git", "rev-parse", "--is-inside-work-tree"], dir, o, e, 1500) == 0 &&
        str_eq(trim_slice(o), "true")
}

// Capture the exact working-tree snapshot (tracked + untracked non-ignored files) as a Git tree SHA
// using a private temporary index file so `.git/index` and `HEAD` are never touched.
fn capture_worktree_tree_sha(cwd_path: const u8[:]) -> u8[>..] {
    var empty: u8[>..] = [];
    if !ckpt_is_git_dir(cwd_path) { return empty; }
    var tmp: u8[>..] = [];
    if !temp_dir(tmp) || tmp.len == 0 { tmp.append("/tmp"); }
    let idx_path = str(tmp, "/kwork-ckpt-idx-", getpid(), "-", time_ns());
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

// Restore a worktree's non-ignored working files to match `tree_sha` exactly, without touching `.git/` or ignored files.
fn restore_worktree_tree_sha(cwd_path: const u8[:], tree_sha: const u8[:]) -> bool {
    if !ckpt_valid_sha(tree_sha) || !ckpt_is_git_dir(cwd_path) { return false; }
    var o: u8[>..] = [];
    var e: u8[>..] = [];
    if run_cmd_sync(["/usr/bin/git", "cat-file", "-t", tree_sha], cwd_path, o, e, 2000) != 0 ||
       !str_eq(trim_slice(o), "tree") {
        return false;
    }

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
    let _ = run_cmd_sync(["/usr/bin/git", "ls-files", "-z"], cwd_path, cur_tracked, e, 3000);
    e.clear();
    let _ = run_cmd_sync(["/usr/bin/git", "ls-files", "--others", "--exclude-standard", "-z"], cwd_path, cur_others, e, 3000);

    // 3. Checkout target tree via temporary index file
    var tmp: u8[>..] = [];
    if !temp_dir(tmp) || tmp.len == 0 { tmp.append("/tmp"); }
    let idx_path = str(tmp, "/kwork-restore-idx-", getpid(), "-", time_ns());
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
                            let _ = delete_file(abs);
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

// Reserve turn n+1 and also persist `tree_before` snapshot SHA when inside a Git worktree.
fn kar_reserve_turn_with_tree(store_base: const u8[:], chat_id: const u8[:], prompt: const u8[:],
                              runtime: const u8[:], bin: const u8[:], cwd_path: const u8[:],
                              model: const u8[:], thread: const u8[:], tree_before: const u8[:]) -> i64 {
    let n = kar_reserve_turn(store_base, chat_id, prompt, runtime, bin, cwd_path, model, thread);
    if n <= 0 || !ckpt_valid_sha(tree_before) { return n; }
    let chat_dir = str(store_base, "/", chat_id);
    let fd = kar_lock_dir(chat_dir);
    if fd < 0 { return n; }
    defer kar_unlock_fd(fd);
    let rec = str(
        "{\"chat\":", kar_json_quote(chat_id),
        ",\"runtime\":", kar_json_quote(runtime),
        ",\"bin\":", kar_json_quote(bin),
        ",\"cwd\":", kar_json_quote(cwd_path),
        ",\"model\":", kar_json_quote(model),
        ",\"turn\":", n,
        ",\"prompt\":", kar_json_quote(prompt),
        ",\"thread\":", kar_json_quote(thread),
        ",\"tree_before\":", kar_json_quote(tree_before),
        ",\"status\":\"pending\"}\n"
    );
    let _ = write_file_atomic(str(chat_dir, "/", n), rec);
    n
}

// Complete turn and preserve `tree_before` + write `tree_after` checkpoint SHA.
fn kar_complete_turn_with_tree(store_base: const u8[:], chat_id: const u8[:], turn_num: i64,
                               runtime: const u8[:], bin: const u8[:], cwd_path: const u8[:],
                               model: const u8[:], thread: const u8[:], prompt: const u8[:],
                               answer: const u8[:], tools_summary: const u8[:],
                               tree_after: const u8[:]) -> bool {
    let chat_dir = str(store_base, "/", chat_id);
    var tree_before: u8[>..] = [];
    var raw: u8[>..] = [];
    if read_file(str(chat_dir, "/", turn_num), raw) {
        var nodes: json::Node[>..] = [];
        var decoded: u8[>..] = [];
        let root, err = json::parse(raw, nodes, decoded);
        if err.len == 0 { tree_before.append(kar_json_field(root, "tree_before")); }
    }
    if !kar_complete_turn(store_base, chat_id, turn_num, runtime, bin, cwd_path, model, thread, prompt, answer, tools_summary) {
        return false;
    }
    if !ckpt_valid_sha(tree_before) && !ckpt_valid_sha(tree_after) { return true; }
    let fd = kar_lock_dir(chat_dir);
    if fd < 0 { return true; }
    defer kar_unlock_fd(fd);
    var rec: u8[>..] = [];
    rec.append("{\"chat\":"); rec.append(kar_json_quote(chat_id));
    rec.append(",\"runtime\":"); rec.append(kar_json_quote(runtime));
    rec.append(",\"bin\":"); rec.append(kar_json_quote(bin));
    rec.append(",\"cwd\":"); rec.append(kar_json_quote(cwd_path));
    rec.append(",\"model\":"); rec.append(kar_json_quote(model));
    rec.append(",\"turn\":"); format(rec, turn_num);
    rec.append(",\"prompt\":"); rec.append(kar_json_quote(prompt));
    rec.append(",\"thread\":"); rec.append(kar_json_quote(thread));
    if ckpt_valid_sha(tree_before) { rec.append(",\"tree_before\":"); rec.append(kar_json_quote(tree_before)); }
    if ckpt_valid_sha(tree_after) { rec.append(",\"tree_after\":"); rec.append(kar_json_quote(tree_after)); }
    rec.append(",\"status\":\"completed\",\"tools\":"); rec.append(kar_json_quote(tools_summary));
    rec.append(",\"answer\":"); rec.append(kar_json_quote(answer));
    rec.append("}\n");
    let _ = write_file_atomic(str(chat_dir, "/", turn_num), rec);
    true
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
                           keep_turn: i64, restore_files: bool, out_restored_sha: u8[>..]&) -> bool {
    out_restored_sha.clear();
    if keep_turn < 0 { return false; }
    let chat_dir = str(store_base, "/", chat_id);
    let last = kar_last_turn(chat_dir);
    if last < 0 || keep_turn >= last { return false; }

    var sha: u8[>..] = [];
    let has_sha = kar_checkpoint_sha_at(chat_dir, keep_turn, sha);
    if restore_files && has_sha && ckpt_is_git_dir(cwd_path) {
        if !restore_worktree_tree_sha(cwd_path, sha) { return false; }
        out_restored_sha.append(sha);
    }
    kar_rollback_to_turn(store_base, chat_id, keep_turn)
}

// Clone Kar chat turns `0..at_turn` into a fresh chat targeting `new_cwd`, `new_runtime`, and `new_model`.
fn kar_clone_chat_history(store_base: const u8[:], src_chat_id: const u8[:], at_turn: i64,
                          new_cwd: const u8[:], new_runtime: const u8[:], new_bin: const u8[:],
                          new_model: const u8[:], out_new_id: u8[>..]&) -> bool {
    out_new_id.clear();
    if at_turn < 0 { return false; }
    let src_dir = str(store_base, "/", src_chat_id);
    let last = kar_last_turn(src_dir);
    if last < 0 { return false; }
    let copy_to = min(at_turn, last);

    if !kar_create_chat(store_base, new_runtime, new_bin, new_cwd, new_model, out_new_id) {
        return false;
    }
    let dst_dir = str(store_base, "/", out_new_id);
    // Write turn 0 with explicit `forked_from` lineage metadata
    let meta = str(
        "{\"chat\":", kar_json_quote(out_new_id),
        ",\"runtime\":", kar_json_quote(new_runtime),
        ",\"bin\":", kar_json_quote(new_bin),
        ",\"cwd\":", kar_json_quote(new_cwd),
        ",\"model\":", kar_json_quote(new_model),
        ",\"forked_from\":{\"chat\":", kar_json_quote(src_chat_id), ",\"turn\":", copy_to, "}",
        ",\"thread\":\"\",\"turn\":0,\"status\":\"ready\"}\n"
    );
    if !write_file_atomic(str(dst_dir, "/0"), meta) { return false; }

    for t in 1..copy_to + 1 {
        var p: u8[>..] = []; var a: u8[>..] = []; var st: u8[>..] = []; var th: u8[>..] = [];
        var m: u8[>..] = []; var rt: u8[>..] = []; var cwd: u8[>..] = []; var tl: u8[>..] = [];
        var tb: u8[>..] = []; var ta: u8[>..] = [];
        if !kar_read_turn(src_dir, t, p, a, st, th, m, rt, cwd, tl) { break; }
        let _ = kar_read_turn_trees(src_dir, t, tb, ta);
        var rec: u8[>..] = [];
        rec.append("{\"chat\":"); rec.append(kar_json_quote(out_new_id));
        rec.append(",\"runtime\":"); rec.append(kar_json_quote(new_runtime));
        rec.append(",\"bin\":"); rec.append(kar_json_quote(new_bin));
        rec.append(",\"cwd\":"); rec.append(kar_json_quote(new_cwd));
        rec.append(",\"model\":"); rec.append(kar_json_quote(new_model));
        rec.append(",\"turn\":"); format(rec, t);
        rec.append(",\"prompt\":"); rec.append(kar_json_quote(p));
        rec.append(",\"thread\":\"\"");
        if ckpt_valid_sha(tb) { rec.append(",\"tree_before\":"); rec.append(kar_json_quote(tb)); }
        if ckpt_valid_sha(ta) { rec.append(",\"tree_after\":"); rec.append(kar_json_quote(ta)); }
        rec.append(",\"status\":"); rec.append(kar_json_quote(st));
        rec.append(",\"tools\":"); rec.append(kar_json_quote(tl));
        rec.append(",\"answer\":"); rec.append(kar_json_quote(a));
        rec.append("}\n");
        if !write_file_atomic(str(dst_dir, "/", t), rec) { return false; }
    }
    true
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

    let backend = if target_backend >= 0 && target_backend < 8 { target_backend } else { chat_backend(app, source_sid) };
    let model = if target_model.len > 0 { str(target_model) } else { str(menu_model(app, source_sid, backend)) };
    let src_dir = str(app.txt(app.worktrees[wi].path));
    let store = str(app.txt(app.kar_store_dir));
    let src_cid = str(app.txt(s.kar_chat_id));
    let turn = if at_turn >= 0 { at_turn } else { s.kar_turns };

    var dst_wt_id = s.worktree_id;
    var dst_dir = str(src_dir);
    if app.projects[pi].is_git {
        let slug = str("fork-t", turn, "-", (time_ns() / 1000000) % 100000);
        var tmp_sid: i64 = -1;
        var tmp_dir: u8[>..] = [];
        var tmp_br: u8[>..] = [];
        let new_wt = git_create_worktree_core(app, pi, slug, "", backend, CreateFromTab.Name, now_ms, tmp_sid, tmp_dir, tmp_br);
        if new_wt <= 0 { return false; }
        dst_wt_id = new_wt;
        let nwi = find_worktree_idx(app, new_wt);
        if nwi >= 0 { dst_dir = str(app.txt(app.worktrees[nwi].path)); }
        // If the source turn recorded a Git tree checkpoint, restore that exact snapshot into the forked worktree!
        if src_cid.len > 0 && store.len > 0 {
            var sha: u8[>..] = [];
            if kar_checkpoint_sha_at(str(store, "/", src_cid), turn, sha) {
                let _ = restore_worktree_tree_sha(dst_dir, sha);
            }
        }
    }

    var new_cid: u8[>..] = [];
    if src_cid.len > 0 && store.len > 0 {
        if !kar_clone_chat_history(store, src_cid, turn, dst_dir, backend_name(backend),
                                   runtime_bin_for_backend(app, backend), model, new_cid) {
            return false;
        }
    }

    let new_sid = alloc_id(app);
    let title = str(app.txt(s.title), " (fork@", turn, ")");
    app.sessions.push(SessionInfo {
        id: new_sid,
        worktree_id: dst_wt_id,
        kar_chat_id: app.put_txt(new_cid),
        kar_thread_id: arena_empty(),
        kar_turns: turn,
        provider: backend_to_provider(backend),
        model: app.put_txt(model),
        title: app.put_txt(title),
        age: app.put_txt("now"),
        status: AgentStatus.Ready,
        permission: s.permission,
        custom_title: true,
        ..
    });

    // Hydrate cloned messages into AppState for the forked session
    var src_msgs: ChatMsg[>..<] = [];
    for m in app.messages {
        if m.session_id == source_sid && m.kar_turn > 0 && m.kar_turn <= turn &&
           (m.kind == MsgKind.UserPrompt || m.kind == MsgKind.AssistantText) {
            src_msgs.push(m);
        }
    }
    for m in src_msgs {
        var copy = m;
        copy.id = alloc_id(app);
        copy.session_id = new_sid;
        copy.provider = backend_to_provider(backend);
        app.messages.push(copy);
    }

    if dst_wt_id != app.active_worktree_id {
        switch_active_worktree(app, dst_wt_id, now_ms, false);
    }
    let tid = ensure_pane_tab(app, app.focused_group, PaneKind.Chat, title, backend_to_provider(backend), new_sid, -1);
    let _ = select_tab(app, tid, now_ms);
    app.kar_total_chats++;
    out_new_sid = new_sid;
    show_toast(app, tr(app.zh_locale, "已在独立工作树分叉对话", "Forked chat into isolated worktree"), false, now_ms);
    true
}
