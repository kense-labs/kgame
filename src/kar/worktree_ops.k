namespace kgame;
import os;
import json;
import std;
import kgpui;

// Pure-K Worktree Lifecycle Hooks (`.kwrok/worktree.json`) & Merge/Squash/Cherry-Pick Workflows:
// - On worktree creation: copies configured ignored files (e.g. `.env`), symlinks heavy cache dirs
//   (e.g. `node_modules`, `.venv`), and executes `setup_commands` safely inside the new worktree.
// - On worktree removal: executes `teardown_commands` before Git removes the directory.
// - Merge workflow: validates clean primary worktree, runs merge / squash / cherry-pick into primary,
//   aborts safely on conflicts, and optionally removes the merged worktree + branch.

let WT_MERGE_STANDARD: i64 = 0;
let WT_MERGE_SQUASH: i64 = 1;
let WT_MERGE_CHERRYPICK: i64 = 2;

fn wt_hook_safe_rel(rel: const u8[:]) -> bool {
    if rel.len == 0 || rel.len > 512 || rel[0] == '/' || rel[0] == '~' || !kgpui::valid_utf8(rel) { return false; }
    if str_eq(rel, "..") || str_starts_with(rel, "../") || str_contains_ci(rel, "/../") ||
       str_eq(rel, ".git") || str_starts_with(rel, ".git/") {
        return false;
    }
    for c in rel { if c == 0 { return false; } }
    true
}

fn wt_copy_file_tree(root_src: const u8[:], root_dst: const u8[:]) -> bool {
    var q_src: u8[>..] = [];
    var q_dst: u8[>..] = [];
    q_src.append(root_src); q_src.push('\n');
    q_dst.append(root_dst); q_dst.push('\n');
    var s_off: i64 = 0;
    var d_off: i64 = 0;
    var ok_any = false;
    var visited: i64 = 0;
    while s_off < q_src.len && d_off < q_dst.len && visited < 4096 {
        var s_end = s_off;
        while s_end < q_src.len && q_src[s_end] != '\n' { s_end++; }
        var d_end = d_off;
        while d_end < q_dst.len && q_dst[d_end] != '\n' { d_end++; }
        let src = str(q_src[s_off..s_end]);
        let dst = str(q_dst[d_off..d_end]);
        s_off = s_end + 1;
        d_off = d_end + 1;
        visited++;

        let kind = stat_kind(src, false);
        if kind == 1 {
            let parent = path_dirname(dst);
            if parent.len > 0 && !is_dir(parent) { let _ = make_dir(parent); }
            var data: u8[>..] = [];
            if stat_size(src, false) <= 16777216 && read_file(src, data) {
                if write_file_atomic(dst, data) {
                    let mode = stat_mode(src, false);
                    if mode > 0 { let _ = chmod(dst, mode & 511); }
                    ok_any = true;
                }
            }
        } else if kind == 2 {
            let _ = make_dir(dst);
            ok_any = true;
            var entries: u8[>..] = [];
            if list_dir(src, entries) {
                var start: i64 = 0;
                for i in 0..entries.len + 1 {
                    if i == entries.len || entries[i] == '\n' {
                        let name = trim_slice(entries[start..i]);
                        start = i + 1;
                        if name.len == 0 || str_eq(name, ".git") { continue; }
                        q_src.append(src); q_src.push('/'); q_src.append(name); q_src.push('\n');
                        q_dst.append(dst); q_dst.push('/'); q_dst.append(name); q_dst.push('\n');
                    }
                }
            }
        }
    }
    ok_any
}

fn worktree_run_setup_hooks(primary_dir: const u8[:], new_wt_dir: const u8[:], out_log: u8[>..]&) -> bool {
    var unused:u8[>..]=[];
    worktree_prepare_hooks(primary_dir,new_wt_dir,out_log,unused,false)
}

// Isolated tasks use the same primary configuration and file preparation
// as manual creation. Snapshot the commands once for the checkout poller.
fn worktree_prepare_hooks(primary_dir:const u8[:],new_wt_dir:const u8[:],out_log:u8[>..]&,
                          commands:u8[>..]&,defer_commands:bool) -> bool {
    out_log.clear();
    commands.clear();
    if !is_dir(primary_dir) || !is_dir(new_wt_dir) { return false; }
    let cfg_path = str(primary_dir, "/.kwrok/worktree.json");
    let kind=stat_kind(cfg_path,false);
    if kind==0 { return true; }
    if kind!=1 || stat_size(cfg_path,false)>262144 { return !defer_commands; }
    var raw: u8[>..] = [];
    if !read_file(cfg_path, raw) || !kgpui::valid_utf8(raw) { return false; }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(raw, nodes, decoded);
    if err.len > 0 {
        out_log.append("invalid .kwrok/worktree.json");
        return false;
    }

    var all_ok = true;
    // 1. copy_ignored
    let copies = json::member(root, "copy_ignored");
    if copies {
        var c = copies.first;
        while c {
            let rel, ok = json::as_string(c);
            if ok && wt_hook_safe_rel(rel) {
                let src = str(primary_dir, "/", rel);
                let dst = str(new_wt_dir, "/", rel);
                if stat_kind(src, false) != 0 && stat_kind(dst, false) == 0 {
                    if wt_copy_file_tree(src, dst) {
                        out_log.append(str("copied ", rel, "\n"));
                    } else {
                        out_log.append(str("failed copy ", rel, "\n"));
                        all_ok = false;
                    }
                }
            }
            c .= c.next;
        }
    }

    // 2. symlink_dirs
    let links = json::member(root, "symlink_dirs");
    if links {
        var c = links.first;
        while c {
            let rel, ok = json::as_string(c);
            if ok && wt_hook_safe_rel(rel) {
                let src = str(primary_dir, "/", rel);
                let dst = str(new_wt_dir, "/", rel);
                if stat_kind(src, false) != 0 && stat_kind(dst, false) == 0 {
                    let parent = path_dirname(dst);
                    if parent.len > 0 && !is_dir(parent) { let _ = make_dir(parent); }
                    if symlink(src, dst) {
                        out_log.append(str("linked ", rel, "\n"));
                    } else {
                        out_log.append(str("failed symlink ", rel, "\n"));
                        all_ok = false;
                    }
                }
            }
            c .= c.next;
        }
    }

    // 3. setup_commands
    let cmds = json::member(root, "setup_commands");
    if cmds {
        if defer_commands {
            match cmds.val { Arr => {}, _ => { return false; }, }
            if !all_ok { return false; }
        }
        var c = cmds.first;
        while c {
            let cmd, ok = json::as_string(c);
            if defer_commands && !ok { return false; }
            if ok && trim_slice(cmd).len > 0 {
                if defer_commands {
                    // Never turn an embedded NUL into a second command.
                    for byte in cmd { if byte==0 { return false; } }
                    commands.append(cmd);
                    commands.push(0);
                    c .= c.next;
                    continue;
                }
                var o: u8[>..] = [];
                var e: u8[>..] = [];
                let code = run_cmd_sync(["/bin/sh", "-c", cmd], new_wt_dir, o, e, 30000);
                out_log.append(str("$ ", cmd, " -> exit ", code, "\n"));
                if o.len > 0 { out_log.append(o[..min(o.len, 1024)]); if o[min(o.len, 1024) - 1] != '\n' { out_log.push('\n'); } }
                if code != 0 {
                    if e.len > 0 { out_log.append(e[..min(e.len, 1024)]); out_log.push('\n'); }
                    all_ok = false;
                }
            }
            c .= c.next;
        }
    }
    all_ok
}

fn worktree_run_teardown_hooks(primary_dir: const u8[:], wt_dir: const u8[:], out_log: u8[>..]&) -> bool {
    out_log.clear();
    if !is_dir(primary_dir) || !is_dir(wt_dir) { return true; }
    let cfg_path = str(primary_dir, "/.kwrok/worktree.json");
    if stat_kind(cfg_path, false) != 1 || stat_size(cfg_path, false) > 262144 { return true; }
    var raw: u8[>..] = [];
    if !read_file(cfg_path, raw) || !kgpui::valid_utf8(raw) { return true; }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(raw, nodes, decoded);
    if err.len > 0 { return true; }

    var all_ok = true;
    let cmds = json::member(root, "teardown_commands");
    if cmds {
        var c = cmds.first;
        while c {
            let cmd, ok = json::as_string(c);
            if ok && trim_slice(cmd).len > 0 {
                var o: u8[>..] = [];
                var e: u8[>..] = [];
                let code = run_cmd_sync(["/bin/sh", "-c", cmd], wt_dir, o, e, 15000);
                out_log.append(str("$ ", cmd, " -> exit ", code, "\n"));
                if code != 0 { all_ok = false; }
            }
            c .= c.next;
        }
    }
    all_ok
}

// Merge, squash-merge, or cherry-pick a secondary worktree's branch cleanly back into the project's primary worktree.
fn worktree_merge_into_primary(app: AppState&, wt_id: i64, mode: i64, cleanup_after: bool,
                               now_ms: i64, out_report: u8[>..]&) -> bool {
    out_report.clear();
    let wi = find_worktree_idx(app, wt_id);
    if wi < 0 { out_report.append("worktree not found"); return false; }
    let wt = app.worktrees[wi];
    if wt.is_primary { out_report.append("cannot merge primary worktree into itself"); return false; }
    let pi = find_project_idx(app, wt.project_id);
    if pi < 0 || !app.projects[pi].is_git { out_report.append("project is not a Git repository"); return false; }

    var pwi: i64 = -1;
    for i in app.worktrees.len {
        if app.worktrees[i].project_id == wt.project_id && app.worktrees[i].is_primary { pwi = i; break; }
    }
    if pwi < 0 { out_report.append("primary worktree not found"); return false; }

    let primary_dir = str(app.txt(app.worktrees[pwi].path));
    let wt_dir = str(app.txt(wt.path));
    let src_branch = str(app.txt(wt.branch));
    if src_branch.len == 0 { out_report.append("source worktree has detached or empty branch"); return false; }

    // Safety preflight: refuse if primary worktree has uncommitted tracked/staged edits
    var st_out: u8[>..] = [];
    var st_err: u8[>..] = [];
    if run_cmd_sync(["/usr/bin/git", "status", "--porcelain", "--untracked-files=no"], primary_dir, st_out, st_err, 2500) != 0 {
        out_report.append("failed to check primary worktree status");
        return false;
    }
    if trim_slice(st_out).len > 0 {
        out_report.append("primary worktree has uncommitted changes; commit or stash them first");
        return false;
    }
    // --cleanup must never discard local edits in the source worktree.
    // Check before merging and let Git recheck at removal time.
    if cleanup_after {
        st_out.clear(); st_err.clear();
        if run_cmd_sync(["/usr/bin/git", "status", "--porcelain", "--untracked-files=all", "--ignore-submodules=none"],
                        wt_dir, st_out, st_err, 4000) != 0 || trim_slice(st_out).len > 0 {
            out_report.append("cannot safely clean up source worktree; check for uncommitted or untracked files");
            return false;
        }
    }

    // Check commits ahead of primary HEAD
    var ahead_out: u8[>..] = [];
    var ahead_err: u8[>..] = [];
    if run_cmd_sync(["/usr/bin/git", "rev-list", "--count", str("HEAD..", src_branch)], primary_dir, ahead_out, ahead_err, 2500) != 0 {
        out_report.append(str("failed to inspect commits on ", src_branch));
        return false;
    }
    let ahead = parse_i64_prefix(trim_slice(ahead_out));
    if ahead <= 0 {
        out_report.append(str("branch ", src_branch, " has no commits ahead of primary"));
        return false;
    }

    var o: u8[>..] = [];
    var e: u8[>..] = [];
    if mode == WT_MERGE_SQUASH {
        let rc = run_cmd_sync(["/usr/bin/git", "merge", "--squash", "--", src_branch], primary_dir, o, e, 10000);
        if rc != 0 {
            let _ = run_cmd_sync(["/usr/bin/git", "reset", "--merge"], primary_dir, o, e, 4000);
            out_report.append(str("squash merge conflict with ", src_branch, ": ", trim_slice(e)));
            return false;
        }
        o.clear(); e.clear();
        let msg = str("squash: merge ", src_branch, " (", ahead, " commits)");
        if run_cmd_sync(["/usr/bin/git", "commit", "-m", msg], primary_dir, o, e, 6000) != 0 {
            let _ = run_cmd_sync(["/usr/bin/git", "reset", "--merge"], primary_dir, o, e, 4000);
            out_report.append(str("squash commit failed: ", trim_slice(e)));
            return false;
        }
        out_report.append(str("Squash-merged ", src_branch, " (", ahead, " commits) into primary."));
    } else if mode == WT_MERGE_CHERRYPICK {
        let range = str("HEAD..", src_branch);
        let rc = run_cmd_sync(["/usr/bin/git", "cherry-pick", range], primary_dir, o, e, 10000);
        if rc != 0 {
            let _ = run_cmd_sync(["/usr/bin/git", "cherry-pick", "--abort"], primary_dir, o, e, 4000);
            out_report.append(str("cherry-pick conflict on ", src_branch, ": ", trim_slice(e)));
            return false;
        }
        out_report.append(str("Cherry-picked ", ahead, " commit(s) from ", src_branch, " into primary."));
    } else {
        let msg = str("Merge worktree branch '", src_branch, "'");
        let rc = run_cmd_sync(["/usr/bin/git", "merge", "--no-ff", "-m", msg, "--", src_branch], primary_dir, o, e, 10000);
        if rc != 0 {
            let _ = run_cmd_sync(["/usr/bin/git", "merge", "--abort"], primary_dir, o, e, 4000);
            out_report.append(str("merge conflict on ", src_branch, " (aborted cleanly): ", trim_slice(e)));
            return false;
        }
        out_report.append(str("Merged ", src_branch, " (", ahead, " commits) into primary."));
    }

    if cleanup_after {
        let removed = git_remove_worktree_real(app, wt_id, now_ms);
        if removed {
            o.clear(); e.clear();
            let flag = if mode == WT_MERGE_STANDARD { "-d" } else { "-D" };
            if run_cmd_sync(["/usr/bin/git", "branch", flag, "--", src_branch], primary_dir, o, e, 3000)==0 {
                out_report.append(" Worktree and branch cleaned up.");
            } else { out_report.append(" Worktree removed. Source branch retained."); }
        } else {
            out_report.append(" Cleanup skipped. Source worktree and branch retained.");
        }
    }
    schedule_git_refresh(app, now_ms);
    true
}
