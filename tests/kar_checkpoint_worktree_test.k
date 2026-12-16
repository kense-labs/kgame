import kgpui from "../vendor/kgpui";
import ui from "../vendor/ui";
import kgame from "..";
import os;
import std;

fn assert_true(cond: bool, msg: const u8[:]) {
    if !cond {
        kgame::out_line(str("FAIL: ", msg));
        abort(msg);
    }
}

fn contains(hay: const u8[:], needle: const u8[:]) -> bool {
    kgame::str_contains_ci(hay, needle)
}

fn run_git(dir: const u8[:], args: const u8[:][:], out: u8[>..]&) {
    out.clear();
    var e: u8[>..] = [];
    let code = kgame::run_cmd_sync(args, dir, out, e, 10000);
    assert_true(code == 0, str("git failed: ", e));
}

fn main() {
    var home: u8[>..] = [];
    assert_true(env("HOME", home) && home.len > 0, "HOME set");
    let root_raw = str(home, "/ckpt_wt_repo_", clock_ns() % 100000);
    let _ = make_dir(root_raw);
    var root: u8[>..] = [];
    if !realpath(root_raw, root) { root.append(root_raw); }

    var go: u8[>..] = [];
    run_git(root, ["/usr/bin/git", "init", "-b", "main"], go);
    run_git(root, ["/usr/bin/git", "config", "user.email", "test@kgame.local"], go);
    run_git(root, ["/usr/bin/git", "config", "user.name", "Kgame Test"], go);
    assert_true(write_file_atomic(str(root, "/.gitignore"), ".env\ncache_dir/\n.kwrok/\n.setup_marker\n.teardown_marker\n"), "write .gitignore");
    assert_true(write_file_atomic(str(root, "/app.txt"), "version=0\n"), "write app.txt");
    assert_true(write_file_atomic(str(root, "/.env"), "SECRET_PORT=9876\n"), "write ignored .env");
    let _ = make_dir(str(root, "/cache_dir"));
    assert_true(write_file_atomic(str(root, "/cache_dir/item.dat"), "cached-blob"), "write cache_dir/item.dat");
    assert_true(kgame::capture_worktree_tree_sha(str(root, "/cache_dir")).len == 0, "a subfolder must not snapshot its parent repository");
    run_git(root, ["/usr/bin/git", "add", ".gitignore", "app.txt"], go);
    run_git(root, ["/usr/bin/git", "commit", "-m", "initial commit"], go);

    var app = kgame::AppState { .. };
    kgame::init_editors();
    let store = str(home, "/.kar-k/k-v1");
    kgame::agent_ensure_dir_tree(store);
    app.kar_store_dir = app.put_txt(store);
    let pid = kgame::alloc_id(app);
    let wid = kgame::alloc_id(app);
    app.projects.push(kgame::ProjectInfo { id: pid, name: app.put_txt("ckpt_repo"), path: app.put_txt(root), is_git: true, collapsed: false });
    app.worktrees.push(kgame::WorktreeInfo { id: wid, project_id: pid, name: app.put_txt("main"), branch: app.put_txt("main"), path: app.put_txt(root), is_primary: true, .. });
    app.active_project_id = pid;
    app.active_worktree_id = wid;

    // --- CAPABILITY 2: Dual-Track Git Tree Checkpoints + True File+Chat Rollback + Fork to Worktree ---
    var cid: u8[>..] = [];
    assert_true(kgame::kar_create_chat(store, "openai", "", root, "gpt-4o", cid), "kar_create_chat");
    let sid = kgame::alloc_id(app);
    app.sessions.push(kgame::SessionInfo {
        id: sid, worktree_id: wid, kar_chat_id: app.put_txt(cid), kar_turns: 0,
        provider: kgame::ProviderKind.OpenAI, model: app.put_txt("gpt-4o"), title: app.put_txt("Dual Track Chat"), ..
    });

    // Turn 1: before=version=0, after=version=1 + created untracked note.txt
    let tb1 = kgame::capture_worktree_tree_sha(root);
    assert_true(tb1.len == 40, "capture before tree 1");
    let nested = str(root, "/private-chats");
    let marker = str(nested, "/keep");
    assert_true(make_dir(nested) && write_file_atomic(marker, "private") &&
        kgame::capture_worktree_tree_sha(root, nested).len == 0 &&
        !kgame::restore_worktree_tree_sha(root, tb1, nested) && file_exists(marker),
        "a nested Kar store must never be captured in Git or removed by restoring a checkpoint");
    assert_true(delete_file(marker) && delete_dir(nested) &&
        kgame::capture_worktree_tree_sha(root, store) == tb1, "external store keeps normal checkpoints enabled");
    let t1 = kgame::kar_reserve_turn_with_tree(store, cid, "Edit to v1", "openai", "", root, "gpt-4o", "", tb1);
    assert_true(t1 == 1, "reserve turn 1 with tree");
    // Verify real git index and commit count were NOT polluted!
    run_git(root, ["/usr/bin/git", "rev-list", "--count", "HEAD"], go);
    assert_true(kgame::str_eq(kgame::trim_slice(go), "1"), "checkpoint must not create git commits");
    run_git(root, ["/usr/bin/git", "diff", "--cached", "--name-only"], go);
    assert_true(kgame::trim_slice(go).len == 0, "checkpoint must not pollute .git/index");

    assert_true(write_file_atomic(str(root, "/app.txt"), "version=1\n"), "edit v1");
    assert_true(write_file_atomic(str(root, "/note.txt"), "turn1-new-file\n"), "create note.txt");
    let ta1 = kgame::capture_worktree_tree_sha(root);
    assert_true(ta1.len == 40, "capture after tree 1");
    assert_true(kgame::kar_complete_turn_with_tree(store, cid, t1, "openai", "", root, "gpt-4o", "", "Edit to v1", "Done v1", "", ta1), "complete turn 1 with tree");
    app.sessions[0].kar_turns = 1;

    // Turn 2: deletes app.txt and writes broken.txt
    let tb2 = kgame::capture_worktree_tree_sha(root);
    assert_true(tb2.len == 40, "capture before tree 2");
    let t2 = kgame::kar_reserve_turn_with_tree(store, cid, "Break app", "openai", "", root, "gpt-4o", "", tb2);
    assert_true(t2 == 2, "reserve turn 2 with tree");
    let _ = delete_file(str(root, "/app.txt"));
    assert_true(write_file_atomic(str(root, "/broken.txt"), "oops\n"), "write broken.txt");
    let ta2 = kgame::capture_worktree_tree_sha(root);
    assert_true(ta2.len == 40, "capture after tree 2");
    var blocked: u8[>..] = [];
    assert_true(!kgame::kar_rollback_dual_track(store, cid, root, 1, true, blocked) &&
        blocked.len == 0 && file_exists(str(root, "/broken.txt")) && !file_exists(str(root, "/app.txt")),
        "pending rollback must not touch worktree files");
    assert_true(!kgame::kar_clone_chat_history(store, cid, 2, root, "openai", "", "gpt-4o", blocked) &&
        blocked.len == 0 && kgame::count_kar_store_chats(store) == 1, "pending fork must not publish a new chat");
    assert_true(kgame::kar_complete_turn_with_tree(store, cid, t2, "openai", "", root, "gpt-4o", "", "Break app", "Broke it", "", ta2), "complete turn 2 with tree");
    app.sessions[0].kar_turns = 2;

    // Verify stored tree SHAs for turns 1 and 2
    let chat_dir = str(store, "/", cid);
    var sha1: u8[>..] = [];
    var sha2: u8[>..] = [];
    assert_true(kgame::kar_checkpoint_sha_at(chat_dir, 1, sha1) && sha1.len == 40, "turn 1 tree SHA");
    assert_true(kgame::kar_checkpoint_sha_at(chat_dir, 2, sha2) && sha2.len == 40 && !kgame::str_eq(sha1, sha2), "turn 2 tree SHA distinct");
    let lock = kgame::kar_lock_dir(chat_dir);
    assert_true(lock >= 0 && !kgame::kar_rollback_dual_track(store, cid, root, 1, true, blocked) &&
        blocked.len == 0 && file_exists(str(root, "/broken.txt")), "locked rollback must not mutate files");
    kgame::kar_unlock_fd(lock);
    assert_true(write_file(str(root, "/keep.txt"), "newer local edit") &&
        !kgame::kar_rollback_dual_track(store, cid, root, 1, true, blocked) &&
        file_exists(str(root, "/keep.txt")) && kgame::kar_last_turn(chat_dir) == 2, "protect edits after the latest checkpoint");
    assert_true(delete_file(str(root, "/keep.txt")), "clean up newer edit");
    for invalid in ["/rollback typo", "/rollback -1", "/rollback 1x", "/rollback 9223372036854775808"] {
        assert_true(kgame::try_handle_slash_tool(app, sid, invalid, root, 999) && kgame::kar_last_turn(chat_dir) == 2 &&
            file_exists(str(root, "/broken.txt")), "invalid rollback target must never mean turn zero");
    }
    assert_true(kgame::kar_parse_turn(" 0 ") == 0 && kgame::kar_parse_turn("12") == 12, "valid turn numbers");

    // Fork at Turn 1 into an isolated Git worktree BEFORE rolling back primary!
    var forked_sid: i64 = -1;
    let turn_path = str(chat_dir, "/1");
    var good_turn: u8[>..] = [];
    assert_true(read_file(turn_path, good_turn) && write_file_atomic(turn_path, "{"), "damaged turn fixture");
    assert_true(!kgame::kar_fork_chat_to_worktree(app, sid, 1, 0, "", 999, forked_sid) &&
        app.worktrees.len == 1 && app.sessions.len == 1 && kgame::count_kar_store_chats(store) == 1,
        "failed fork must not publish partial history or create a worktree");
    var missing = str(good_turn);
    for i in 0..missing.len-ta1.len+1 {
        if kgame::str_eq(missing[i..i+ta1.len], ta1) {
            for j in ta1.len { missing[i+j] = '0'; }
            break;
        }
    }
    assert_true(missing != good_turn && write_file_atomic(turn_path, missing), "simulate a pruned checkpoint tree");
    assert_true(!kgame::kar_fork_chat_to_worktree(app, sid, 1, 0, "", 999, forked_sid) &&
        app.worktrees.len == 1 && app.sessions.len == 1 && kgame::count_kar_store_chats(store) == 1,
        "missing Git object must abort before creating the worktree");
    run_git(root, ["/usr/bin/git", "branch", "--format=%(refname:short)"], go);
    assert_true(kgame::trim_slice(go) == "main", "missing Git object must not leave a branch behind");
    assert_true(write_file_atomic(turn_path, good_turn), "repair source fixture");
    app.sessions[0].permission = kgame::PermissionMode.AskBeforeEdits;
    assert_true(kgame::kar_fork_chat_to_worktree(app, sid, 1, 0, "claude-sonnet-4-5", 1000, forked_sid), "kar_fork_chat_to_worktree");
    assert_true(forked_sid > 0 && forked_sid != sid, "forked session created");
    assert_true(app.sessions.len == 2 && kgame::count_kar_store_chats(store) == 2 &&
        kgame::active_session_id(app) == forked_sid, "exactly one new, focused conversation per fork");
    let fsi = kgame::find_session_idx(app, forked_sid);
    assert_true(fsi >= 0 && app.sessions[fsi].kar_turns == 1 && app.sessions[fsi].worktree_id != wid, "forked session in new worktree with 1 turn");
    let fwi = kgame::find_worktree_idx(app, app.sessions[fsi].worktree_id);
    assert_true(fwi >= 0, "forked worktree exists");
    let fork_dir = str(app.txt(app.worktrees[fwi].path));
    var f_app: u8[>..] = [];
    var f_note: u8[>..] = [];
    assert_true(read_file(str(fork_dir, "/app.txt"), f_app) && kgame::str_eq(f_app, "version=1\n"), "forked worktree restored turn 1 app.txt");
    assert_true(read_file(str(fork_dir, "/note.txt"), f_note) && kgame::str_eq(f_note, "turn1-new-file\n"), "forked worktree restored turn 1 note.txt");
    assert_true(stat_kind(str(fork_dir, "/broken.txt"), false) == 0, "forked worktree does not have turn 2 broken.txt");
    var fork_meta: u8[>..] = [];
    assert_true(read_file(str(store, "/", app.txt(app.sessions[fsi].kar_chat_id), "/0"), fork_meta) && contains(fork_meta, "forked_from"), "forked_from recorded in turn 0");
    var restored = kgame::AppState { .. };
    restored.kar_store_dir = restored.put_txt(store);
    let reloaded = kgame::load_kar_chats_for_worktree(restored, 500, fork_dir);
    assert_true(reloaded > 0 && restored.sessions.len == 1 && restored.sessions[0].custom_title &&
        restored.txt(restored.sessions[0].title) == app.txt(app.sessions[fsi].title) &&
        restored.sessions[0].permission == kgame::PermissionMode.AskBeforeEdits &&
        restored.sessions[0].kar_turns == 1 && restored.messages.len == 2 &&
        restored.txt(restored.messages[1].body) == "Done v1", "fork title, permissions and exact history survive reload");
    // Confirm the message-menu rollback on a real checkpoint with both a
    // tracked edit and an untracked file. The dialog promises to keep both.
    restored.zh_locale = true;
    restored.active_worktree_id = 500;
    restored.worktrees.push(kgame::WorktreeInfo { id: 500, path: restored.put_txt(fork_dir), .. });
    let _ = kgame::ensure_pane_tab(restored, 0, kgame::PaneKind.Chat, "Fork", restored.sessions[0].provider, restored.sessions[0].id, -1);
    let owner = kgame::chat_owner(restored, 0, restored.messages[0], -1);
    let ask = kgame::chat_bind(kgame::ChatCommand { owner: owner, op: kgame::ChatOp.AskRollback, .. });
    assert_true(kgame::chat_content_action(restored, ask, 1001), "ask for UI chat rollback");
    let confirm = kgame::chat_bind(kgame::ChatCommand { owner: owner, op: kgame::ChatOp.ConfirmRollback, nonce: kgame::chat_question.nonce, .. });
    assert_true(kgame::chat_content_action(restored, confirm, 1002) && restored.sessions[0].kar_turns == 0 &&
        kgame::kar_last_turn(str(store, "/", restored.txt(restored.sessions[0].kar_chat_id))) == 0 &&
        kgame::capture_worktree_tree_sha(fork_dir) == ta1 &&
        contains(restored.txt(restored.messages[restored.messages.len-1].body), "工作区文件未改动"),
        "UI rollback must truncate only the chat and keep workspace files intact");
    let stage = str(store, "/.stage-zero");
    var zero_id: u8[>..] = [];
    var zero_tree: u8[>..] = [];
    assert_true(make_dir(stage) && kgame::kar_stage_clone(store, cid, 0, root, "openai", "", "gpt-4o", stage, zero_id, zero_tree) &&
        zero_tree == tb1 && kgame::kar_last_turn(str(stage, "/", zero_id)) == 0,
        "fork at turn zero uses turn one's pre-edit snapshot without copying turn one");
    kgame::kar_discard_clone_stage(stage, zero_id);

    // Dual-track rollback of primary session from Turn 2 -> Turn 1!
    var restored_sha: u8[>..] = [];
    assert_true(kgame::kar_rollback_dual_track(store, cid, root, 1, true, restored_sha), "kar_rollback_dual_track to turn 1");
    assert_true(kgame::str_eq(restored_sha, sha1), "restored SHA matches turn 1");
    var r_app: u8[>..] = [];
    var r_note: u8[>..] = [];
    assert_true(read_file(str(root, "/app.txt"), r_app) && kgame::str_eq(r_app, "version=1\n"), "app.txt restored after rollback");
    assert_true(read_file(str(root, "/note.txt"), r_note) && kgame::str_eq(r_note, "turn1-new-file\n"), "note.txt preserved after rollback");
    assert_true(stat_kind(str(root, "/broken.txt"), false) == 0, "turn 2 broken.txt removed by dual-track rollback");
    assert_true(kgame::kar_last_turn(chat_dir) == 1, "Kar turn count truncated to 1");
    // Clean up primary working tree back to committed state before Capability 3 merge tests
    let _ = delete_file(str(root, "/note.txt"));
    run_git(root, ["/usr/bin/git", "checkout", "--", "app.txt"], go);
    kgame::out_line("PASS Capability 2: Git tree checkpoints (zero index pollution), dual-track rollback & turn fork to worktree");

    // --- CAPABILITY 3: .kwrok/worktree.json Lifecycle Hooks + Merge / Squash / Cherry-Pick & Cleanup ---
    let _ = make_dir(str(root, "/.kwrok"));
    let wt_cfg = str("{\"copy_ignored\":[\".env\"],\"symlink_dirs\":[\"cache_dir\"],\"setup_commands\":[\"echo setup-ok > .setup_marker\"],\"teardown_commands\":[\"echo teardown-ok > \\\"", root, "/.teardown_marker\\\"\"]}");
    assert_true(write_file_atomic(str(root, "/.kwrok/worktree.json"), wt_cfg), "write .kwrok/worktree.json");

    // 3A. Create worktree & verify copy_ignored, symlink_dirs, and setup_commands!
    var s_id1: i64 = -1;
    var wt1_dir: u8[>..] = [];
    var wt1_br: u8[>..] = [];
    let wt1 = kgame::git_create_worktree_core(app, 0, "feat-squash", "", 1, kgame::CreateFromTab.Name, 2000, s_id1, wt1_dir, wt1_br);
    assert_true(wt1 > 0 && is_dir(wt1_dir), "create worktree feat-squash");
    var env_copied: u8[>..] = [];
    assert_true(read_file(str(wt1_dir, "/.env"), env_copied) && contains(env_copied, "SECRET_PORT=9876"), "copy_ignored copied .env");
    assert_true(stat_kind(str(wt1_dir, "/cache_dir"), false) == 3, "symlink_dirs created symlink for cache_dir");
    var sym_target: u8[>..] = [];
    assert_true(readlink(str(wt1_dir, "/cache_dir"), sym_target) && contains(sym_target, "cache_dir"), "cache_dir symlink target");
    var setup_mark: u8[>..] = [];
    assert_true(read_file(str(wt1_dir, "/.setup_marker"), setup_mark) && contains(setup_mark, "setup-ok"), "setup_commands ran");

    // Commit two commits on feat-squash
    assert_true(write_file_atomic(str(wt1_dir, "/feat1.txt"), "hello squash 1\n"), "write feat1.txt");
    run_git(wt1_dir, ["/usr/bin/git", "add", "feat1.txt"], go);
    run_git(wt1_dir, ["/usr/bin/git", "commit", "-m", "feat commit 1"], go);
    assert_true(write_file_atomic(str(wt1_dir, "/feat2.txt"), "hello squash 2\n"), "write feat2.txt");
    run_git(wt1_dir, ["/usr/bin/git", "add", "feat2.txt"], go);
    run_git(wt1_dir, ["/usr/bin/git", "commit", "-m", "feat commit 2"], go);

    // Dirty primary guard: modify primary file -> merge MUST refuse safely!
    assert_true(write_file_atomic(str(root, "/app.txt"), "dirty-primary\n"), "dirty primary");
    var rep: u8[>..] = [];
    assert_true(!kgame::worktree_merge_into_primary(app, wt1, kgame::WT_MERGE_SQUASH, false, 2100, rep), "dirty primary must reject merge");
    assert_true(contains(rep, "uncommitted"), str("expected dirty warning, got: ", rep));
    run_git(root, ["/usr/bin/git", "checkout", "--", "app.txt"], go);

    // The generated symlink is an untracked file (the ignore rule covers only directories).
    assert_true(delete_file(str(wt1_dir, "/cache_dir")), "remove fixture symlink before clean merge");
    assert_true(write_file_atomic(str(wt1_dir, "/local.txt"), "untracked work"), "untracked source edit");
    assert_true(!kgame::worktree_merge_into_primary(app, wt1, kgame::WT_MERGE_SQUASH, true, 2130, rep) &&
                contains(rep,"source worktree") && stat_kind(str(wt1_dir, "/local.txt"),false)==1 &&
                stat_kind(str(root,"/feat1.txt"),false)==0, "cleanup must preserve untracked source work before merge");
    run_git(wt1_dir, ["/usr/bin/git", "add", "local.txt"], go);
    assert_true(!kgame::worktree_merge_into_primary(app, wt1, kgame::WT_MERGE_SQUASH, true, 2140, rep) &&
                stat_kind(str(wt1_dir, "/local.txt"),false)==1, "cleanup must preserve staged source work");
    run_git(wt1_dir, ["/usr/bin/git", "reset", "HEAD", "--", "local.txt"], go);
    assert_true(delete_file(str(wt1_dir,"/local.txt")), "remove staged fixture");

    // Squash merge + cleanup (must also execute teardown_commands and remove worktree!)
    assert_true(kgame::worktree_merge_into_primary(app, wt1, kgame::WT_MERGE_SQUASH, true, 2200, rep), str("squash merge failed: ", rep));
    var m1: u8[>..] = [];
    var m2: u8[>..] = [];
    assert_true(read_file(str(root, "/feat1.txt"), m1) && read_file(str(root, "/feat2.txt"), m2), "squashed files landed in primary");
    assert_true(kgame::find_worktree_idx(app, wt1) < 0, "worktree removed by --cleanup");
    var td_mark: u8[>..] = [];
    assert_true(read_file(str(root, "/.teardown_marker"), td_mark) && contains(td_mark, "teardown-ok"), "teardown_commands executed on cleanup");

    // 3B. Standard merge + Cherry-Pick + Conflict safe-abort
    var s_id2: i64 = -1;
    var wt2_dir: u8[>..] = [];
    var wt2_br: u8[>..] = [];
    let wt2 = kgame::git_create_worktree_core(app, 0, "feat-std", "", 1, kgame::CreateFromTab.Name, 2300, s_id2, wt2_dir, wt2_br);
    assert_true(wt2 > 0, "create feat-std");
    assert_true(write_file_atomic(str(wt2_dir, "/std.txt"), "standard merge\n"), "write std.txt");
    run_git(wt2_dir, ["/usr/bin/git", "add", "std.txt"], go);
    run_git(wt2_dir, ["/usr/bin/git", "commit", "-m", "std commit"], go);
    assert_true(kgame::worktree_merge_into_primary(app, wt2, kgame::WT_MERGE_STANDARD, false, 2400, rep), str("standard merge failed: ", rep));
    assert_true(stat_kind(str(root, "/std.txt"), false) == 1, "std.txt landed in primary");

    // Cherry-pick another commit on wt2
    assert_true(write_file_atomic(str(wt2_dir, "/cp.txt"), "cherry-picked\n"), "write cp.txt");
    run_git(wt2_dir, ["/usr/bin/git", "add", "cp.txt"], go);
    run_git(wt2_dir, ["/usr/bin/git", "commit", "-m", "cherry commit"], go);
    assert_true(kgame::worktree_merge_into_primary(app, wt2, kgame::WT_MERGE_CHERRYPICK, false, 2500, rep), str("cherry-pick failed: ", rep));
    assert_true(stat_kind(str(root, "/cp.txt"), false) == 1, "cp.txt landed via cherry-pick");

    // Conflict safety: conflicting edits to app.txt on primary vs wt3 -> must abort cleanly!
    var s_id3: i64 = -1;
    var wt3_dir: u8[>..] = [];
    var wt3_br: u8[>..] = [];
    let wt3 = kgame::git_create_worktree_core(app, 0, "feat-conflict", "", 1, kgame::CreateFromTab.Name, 2600, s_id3, wt3_dir, wt3_br);
    assert_true(wt3 > 0, "create feat-conflict");
    assert_true(write_file_atomic(str(wt3_dir, "/app.txt"), "branch-conflict-line\n"), "branch conflict edit");
    run_git(wt3_dir, ["/usr/bin/git", "add", "app.txt"], go);
    run_git(wt3_dir, ["/usr/bin/git", "commit", "-m", "branch conflict"], go);
    assert_true(write_file_atomic(str(root, "/app.txt"), "primary-conflict-line\n"), "primary conflict edit");
    run_git(root, ["/usr/bin/git", "add", "app.txt"], go);
    run_git(root, ["/usr/bin/git", "commit", "-m", "primary conflict"], go);

    assert_true(!kgame::worktree_merge_into_primary(app, wt3, kgame::WT_MERGE_STANDARD, false, 2700, rep), "conflicting merge must fail");
    assert_true(contains(rep, "aborted"), str("expected safe abort message: ", rep));
    run_git(root, ["/usr/bin/git", "status", "--porcelain"], go);
    assert_true(kgame::trim_slice(go).len == 0, "primary worktree clean after conflict abort");

    kgame::out_line("PASS Capability 3: .kwrok/worktree.json hooks (copy_ignored/symlink/setup/teardown) & merge/squash/cherry-pick/conflict-abort");
    kgame::out_line("PASS kar_checkpoint_worktree_test: ALL Capability 2 & 3 checks passed!");
}
