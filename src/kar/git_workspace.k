namespace kgame;
import os;
import kgpui;
import dictionary;
import net;
import std;
import math;

// Real Pure-K Git Worktree, File/Code Editor, Workspace Grep, Listening Ports,
// Kar Chat Store Hydration, and Local Companion HTTP Server.
// ZERO fake demo projects, ZERO fake bots, ZERO fake quotas, ZERO fake terminal replies!

var companion_listener: i64 = -1;

fn str_eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len {
        if a[i] != b[i] { return false; }
    }
    true
}

fn str_starts_with(s: const u8[:], prefix: const u8[:]) -> bool {
    if prefix.len > s.len { return false; }
    for i in prefix.len {
        if s[i] != prefix[i] { return false; }
    }
    true
}

fn str_contains_ci(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if needle.len > hay.len { return false; }
    for i in 0..(hay.len - needle.len + 1) {
        var ok = true;
        for j in needle.len {
            var a = hay[i + j];
            var b = needle[j];
            if a >= 'A' && a <= 'Z' { a += 32; }
            if b >= 'A' && b <= 'Z' { b += 32; }
            if a != b { ok = false; break; }
        }
        if ok { return true; }
    }
    false
}

fn trim_slice(s: const u8[:]) -> const u8[:] {
    var a = 0;
    var b = s.len;
    while a < b && (s[a] == ' ' || s[a] == '\t' || s[a] == '\r' || s[a] == '\n') { a++; }
    while b > a && (s[b - 1] == ' ' || s[b - 1] == '\t' || s[b - 1] == '\r' || s[b - 1] == '\n') { b--; }
    s[a..b]
}

fn path_basename(p: const u8[:]) -> const u8[:] {
    var end = p.len;
    while end > 1 && p[end - 1] == '/' { end--; }
    var i = end - 1;
    while i >= 0 {
        if p[i] == '/' { return p[i + 1..end]; }
        i--;
    }
    p[..end]
}

fn path_dirname(p: const u8[:]) -> const u8[:] {
    var end = p.len;
    while end > 1 && p[end - 1] == '/' { end--; }
    var i = end - 1;
    while i >= 0 {
        if p[i] == '/' { return if i == 0 { "/" } else { p[..i] }; }
        i--;
    }
    "."
}

fn strip_ansi(src: const u8[:], out: u8[>..]&) {
    out.clear();
    var i = 0;
    while i < src.len {
        if src[i] == 27 && i + 1 < src.len && src[i + 1] == '[' {
            i += 2;
            while i < src.len && !((src[i] >= 'A' && src[i] <= 'Z') || (src[i] >= 'a' && src[i] <= 'z')) {
                i++;
            }
            if i < src.len { i++; }
            continue;
        }
        if src[i] != '\r' { out.push(src[i]); }
        i++;
    }
}

fn argv_push(buf: u8[>..]&, arg: const u8[:]) {
    buf.append(arg);
    buf.push(0);
}

fn argv_finish(buf: u8[>..]&) {
    buf.push(0);
}

fn parse_i64_prefix(s: const u8[:]) -> i64 {
    var v: i64 = 0;
    for c in s {
        if c >= '0' && c <= '9' { v = v * 10 + (c - '0'); }
        else { break; }
    }
    v
}

fn classify_term_tone(line: const u8[:]) -> i64 {
    if str_contains_ci(line, "error") || str_contains_ci(line, "fatal") || str_contains_ci(line, "failed") { return 3; }
    if str_contains_ci(line, "warning") || str_contains_ci(line, "warn") { return 4; }
    if str_contains_ci(line, "pass") || str_contains_ci(line, "ok") || str_contains_ci(line, "done") || str_contains_ci(line, "success") { return 2; }
    0
}

fn is_hidden_personal_file(name: const u8[:]) -> bool {
    str_contains_ci(name, ".docx") || str_starts_with(name, "\xe6\x9c\xb1")
}

fn run_cmd_sync(args: const u8[:][:], cwd_path: const u8[:], out_buf: u8[>..]&, err_buf: u8[>..]&,
                timeout_ms: i64 = 3000, stdin_data: const u8[:] = "") -> i32 {
    out_buf.clear();
    err_buf.clear();
    var argv: u8[>..] = [];
    for a in args { argv_push(argv, a); }
    argv_finish(argv);
    let pid = proc_spawn_ex(argv, cwd_path, "", true, stdin_data, true, true);
    if pid < 0 { return -1; }
    let deadline = clock_ns() + timeout_ms * 1000000;
    var out_eof = false;
    var err_eof = false;
    while !out_eof || !err_eof {
        let st = proc_poll(pid, 20);
        if st < 0 { break; }
        if (st & 1) != 0 && !out_eof {
            let n = proc_read_out(pid, out_buf, 65536);
            if n <= 0 { out_eof = true; }
        }
        if (st & 2) != 0 && !err_eof {
            let n = proc_read_err(pid, err_buf, 65536);
            if n <= 0 { err_eof = true; }
        }
        if clock_ns() >= deadline {
            let _ = proc_kill(pid, 9);
            break;
        }
    }
    let code = proc_wait(pid);
    proc_close(pid);
    code
}

fn run_shell_sync(cmd: const u8[:], cwd_path: const u8[:], out_buf: u8[>..]&, err_buf: u8[>..]&, timeout_ms: i64 = 5000) -> i32 {
    run_cmd_sync(["/bin/zsh", "-c", cmd], cwd_path, out_buf, err_buf, timeout_ms)
}

fn git_branch_for_dir(dir: const u8[:], out: u8[>..]&) -> bool {
    var err: u8[>..] = [];
    let code = run_cmd_sync(["/usr/bin/git", "rev-parse", "--abbrev-ref", "HEAD"], dir, out, err, 1500);
    if code != 0 { return false; }
    let trimmed = trim_slice(out);
    if trimmed.len == 0 { return false; }
    var tmp: u8[>..] = [];
    tmp.append(trimmed);
    out.clear();
    out.append(tmp);
    true
}

fn git_dirty_count(dir: const u8[:]) -> i64 {
    var out: u8[>..] = [];
    var err: u8[>..] = [];
    let code = run_cmd_sync(["/usr/bin/git", "--no-optional-locks", "status", "--porcelain=v1", "-z", "--no-renames", "-uall", "--", "."], dir, out, err, 1500);
    if code != 0 { return 0; }
    var count: i64 = 0;
    var start = 0;
    for i in 0..out.len + 1 {
        if i == out.len || out[i] == 0 {
            if i - start >= 4 {
                let rel = out[start + 3..i];
                if rel.len > 0 && !is_hidden_personal_file(rel) { count++; }
            }
            start = i + 1;
        }
    }
    count
}

struct ChangeStats { added: i64, deleted: i64 }

fn change_counts(raw: const u8[:], counts: dictionary<const u8[:], ChangeStats>&) {
    var start = 0;
    var first = -1;
    var second = -1;
    for i in raw.len {
        if raw[i] == '\t' {
            if first < 0 { first = i; }
            else if second < 0 { second = i; }
        } else if raw[i] == 0 {
            if first > start && second > first && i > second+1 {
                let path = raw[second+1..i];
                let adds = parse_i64_prefix(raw[start..first]);
                let dels = parse_i64_prefix(raw[first+1..second]);
                let _ = counts.insert(path, ChangeStats { adds, dels });
            }
            first = -1; second = -1; start = i+1;
        }
    }
}

fn git_refresh_changes(app: AppState&, dir: const u8[:]) {
    // File saves and completed turns can refresh Git while the user types.
    // Reuse the monitor's deferred refresh so the patch stays bound to the draft.
    if review_draft_pending(app) { schedule_git_refresh(app,app.motion.now_ms); return; }
    let root = str(dir);
    cancel_git_monitor(app);
    var out: u8[>..] = [];
    var err: u8[>..] = [];
    let code = run_cmd_sync(["/usr/bin/git","--no-optional-locks","status","--porcelain=v1","-z","--no-renames","-uall","--","."],root,out,err,4000);
    if code != 0 { apply_git_status(app,"","",""); return; }
    // Both streams use NUL termination. Exact keys keep files like a.k and ba.k distinct.
    var unstaged: u8[>..] = [];
    var staged: u8[>..] = [];
    let _ = run_cmd_sync(["/usr/bin/git","diff","--no-renames","--numstat","-z","--relative","--","."],root,unstaged,err,4000);
    let _ = run_cmd_sync(["/usr/bin/git","diff","--cached","--no-renames","--numstat","-z","--relative","--","."],root,staged,err,4000);
    apply_git_status(app,out,unstaged,staged);
    if app.review.all { begin_review(app,app.active_diff_file); }
    else if app.diff_files.len > 0 { let _ = git_load_diff_for_file(app, root, app.active_diff_file); }
}

fn apply_git_status(app: AppState&, out: const u8[:], unstaged: const u8[:], staged: const u8[:]) {
    stop_review(app);
    reset_review_rows(app);
    // Reuse the arena spans of paths that survived the previous scan.
    var known = dictionary<const u8[:],Span> { .. };
    for f in app.diff_files { let _ = known.insert(app.txt(f.path),f.path); }
    var prev: u8[>..] = [];
    if app.active_diff_file >= 0 && app.active_diff_file < app.diff_files.len && app.diff_files[app.active_diff_file].worktree_id == app.active_worktree_id {
        prev.append(app.txt(app.diff_files[app.active_diff_file].path));
    }
    app.diff_files.clear();
    app.active_diff_file = 0;
    app.changes_page = 0;
    app.diff_annotating_line = -1;
    for i in app.diff_notes.len { app.diff_notes[i].file_idx = -1; }
    var work = dictionary<const u8[:], ChangeStats> { .. };
    var index = dictionary<const u8[:], ChangeStats> { .. };
    change_counts(unstaged,work);
    change_counts(staged,index);
    var start = 0;
    for i in out.len {
        if out[i] != 0 { continue; }
        let record = out[start..i];
        start = i+1;
        if record.len < 4 { continue; }
        let rel = record[3..];
        if is_hidden_personal_file(rel) || !kgpui::valid_utf8(rel) { continue; }
        let x = record[0];
        let y = record[1];
        let is_staged = x != ' ' && x != '?';
        let state = if y != ' ' { y } else { x };
        let a = work.get(rel);
        let b = index.get(rel);
        var adds = 0;
        var dels = 0;
        if a { adds += a.added; dels += a.deleted; }
        if b { adds += b.added; dels += b.deleted; }
        let n = app.diff_files.len;
        if str_eq(rel,prev) { app.active_diff_file = n; }
        for j in app.diff_notes.len {
            let note = app.diff_notes[j];
            if note.owner == app.active_worktree_id && str_eq(rel,app.txt(note.path)) { app.diff_notes[j].file_idx = n; }
        }
        let old = known.get(rel);
        let key: Span = if old { old } else { app.put_txt(rel) };
        app.diff_files.push(DiffFile { app.active_worktree_id, key, state, adds, dels, is_staged, y != ' ', x });
    }
    update_file_marks(app);
    app.changes_page = app.active_diff_file / CHANGE_PAGE_SIZE;
    let widx = find_worktree_idx(app, app.active_worktree_id);
    if widx >= 0 { app.worktrees[widx].changed_files = app.diff_files.len; }
}

// Keep diff payloads out of the long-lived session arena.
fn save_diff_text(app: AppState&, text: const u8[:]) -> Span {
    let location = Span { app.diff_bytes.len, text.len };
    app.diff_bytes.append(text);
    location
}

fn diff_text(app: AppState&, location: Span) -> const u8[:] {
    app.diff_bytes[location.start..location.start+location.len]
}

fn git_load_diff_for_file(app: AppState&, dir: const u8[:], file_idx: i64) -> bool {
    stop_review(app);
    app.review.all=false;
    reset_review_rows(app);
    if file_idx<0 || file_idx>=app.diff_files.len { return false; }
    app.active_diff_file=file_idx;
    let f=app.diff_files[file_idx];
    let path=app.txt(f.path);
    if path.len==0 { return false; }
    for staged in [true,false] {
        if !(if staged { f.staged } else { f.working }) { continue; }
        var raw:u8[>..]=[];
        var err:u8[>..]=[];
        var code:i32=0;
        if picture_path(path) { add_review_part(app,dir,file_idx,staged,""); continue; }
        if staged {
            code=run_cmd_sync(["/usr/bin/git","--literal-pathspecs","diff","--cached","--no-ext-diff","--no-textconv","--no-renames","--no-color","-U3","--",path],dir,raw,err,3000);
        } else if f.status_code!='?' {
            code=run_cmd_sync(["/usr/bin/git","--literal-pathspecs","diff","--no-ext-diff","--no-textconv","--no-renames","--no-color","-U3","--",path],dir,raw,err,3000);
        }
        add_review_part(app,dir,file_idx,staged,raw,code!=0);
    }
    app.diff_lines.len>0
}

fn apply_git_patch(app: AppState&, dir: const u8[:], file_idx: i64, out: const u8[:]) -> bool {
    let first=app.diff_lines.len;
    let f = app.diff_files[file_idx];
    let rel = app.txt(f.path);
    if out.len > 0 && kgpui::valid_utf8(out) {
        var old_ln: i64 = 1;
        var new_ln: i64 = 1;
        var start = 0;
        var in_hunk = false;
        for i in 0..out.len + 1 {
            if i == out.len || out[i] == '\n' {
                let line = out[start..i];
                start = i + 1;
                if line.len == 0 || line[0] == '\\' { continue; }
                if str_starts_with(line,"@@@") { return false; }
                if str_starts_with(line, "@@ ") {
                    in_hunk = true;
                    var minus_pos = -1;
                    var plus_pos = -1;
                    for k in line.len {
                        if line[k] == '-' && minus_pos < 0 { minus_pos = k; }
                        else if line[k] == '+' && plus_pos < 0 { plus_pos = k; break; }
                    }
                    if minus_pos >= 0 && minus_pos + 1 < line.len { old_ln = max(1, parse_i64_prefix(line[minus_pos + 1..])); }
                    if plus_pos >= 0 && plus_pos + 1 < line.len { new_ln = max(1, parse_i64_prefix(line[plus_pos + 1..])); }
                    app.diff_lines.push(DiffLine { file_idx: file_idx, old_line: 0, new_line: 0, kind: DiffLineKind.HunkHeader, text: save_diff_text(app,line) });
                    continue;
                }
                if !in_hunk { continue; }
                if line.len > 0 && line[0] == '+' {
                    app.diff_lines.push(DiffLine { file_idx: file_idx, old_line: 0, new_line: new_ln, kind: DiffLineKind.Added, text: save_diff_text(app,line[1..]) });
                    new_ln++;
                } else if line.len > 0 && line[0] == '-' {
                    app.diff_lines.push(DiffLine { file_idx: file_idx, old_line: old_ln, new_line: 0, kind: DiffLineKind.Removed, text: save_diff_text(app,line[1..]) });
                    old_ln++;
                } else {
                    let body = if line.len > 0 && line[0] == ' ' { line[1..] } else { line };
                    app.diff_lines.push(DiffLine { file_idx: file_idx, old_line: old_ln, new_line: new_ln, kind: DiffLineKind.Context, text: save_diff_text(app,body) });
                    old_ln++;
                    new_ln++;
                }
            }
        }
        return app.diff_lines.len>first;
    }

    // Untracked / staged new file fallback: show lines directly from disk
    var raw: u8[>..] = [];
    if f.status_code == '?' && document_path_ok(dir, rel) && stat_size(str(dir,"/",rel),false) <= 4194304 && read_file(str(dir, "/", rel), raw) && raw.len > 0 && kgpui::valid_utf8(raw) {
        for c in raw { if c == 0 { return false; } }
        app.diff_lines.push(DiffLine { file_idx: file_idx, old_line: 0, new_line: 0, kind: DiffLineKind.HunkHeader, text: save_diff_text(app,"@@ -0,0 +1 @@ new / untracked file") });
        var ln: i64 = 1;
        var start = 0;
        for i in 0..raw.len + 1 {
            if i == raw.len || raw[i] == '\n' {
                if start == raw.len { break; }
                app.diff_lines.push(DiffLine { file_idx: file_idx, old_line: 0, new_line: ln, kind: DiffLineKind.Added, text: save_diff_text(app,raw[start..i]) });
                ln++;
                start = i + 1;
            }
        }
        return true;
    }
    false
}

fn git_stage_toggle_file(app: AppState&, dir: const u8[:], file_idx: i64, now_ms: i64) {
    if file_idx < 0 || file_idx >= app.diff_files.len { return; }
    let rel = str(app.txt(app.diff_files[file_idx].path));
    var out: u8[>..] = [];
    var err: u8[>..] = [];
    if app.diff_files[file_idx].staged {
        let code = run_cmd_sync(["/usr/bin/git", "--literal-pathspecs", "reset", "--", rel], dir, out, err, 2000);
        if code == 0 {
            git_refresh_changes(app, dir);
            show_toast(app, tr(app.zh_locale, "已取消暂存", "Unstaged file"), false, now_ms);
        }
    } else {
        let code = run_cmd_sync(["/usr/bin/git", "--literal-pathspecs", "add", "--", rel], dir, out, err, 2000);
        if code == 0 {
            git_refresh_changes(app, dir);
            show_toast(app, tr(app.zh_locale, "已暂存更改", "Staged file"), false, now_ms);
        }
    }
}

fn git_commit_staged(app: AppState&, dir: const u8[:], msg: const u8[:], now_ms: i64) -> bool {
    let clean = trim_slice(msg);
    if clean.len == 0 {
        show_toast(app, tr(app.zh_locale, "请输入提交说明", "Enter a commit message first"), true, now_ms);
        return false;
    }
    var out: u8[>..] = [];
    var err: u8[>..] = [];
    let code = run_cmd_sync(["/usr/bin/git", "commit", "-m", clean], dir, out, err, 4000);
    if code == 0 {
        git_refresh_changes(app, dir);
        show_toast(app, tr(app.zh_locale, "Git 提交成功", "Committed changes to Git"), false, now_ms);
        return true;
    }
    let detail = trim_slice(if err.len > 0 { err } else { out });
    show_toast(app, if detail.len > 0 { detail } else { "git commit failed (stage files first)" }, true, now_ms);
    false
}

fn sanitize_branch_slug(raw: const u8[:], out: u8[>..]&) {
    out.clear();
    for c in raw {
        if (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-' || c == '_' || c == '/' || c >= 128 { out.push(c); }
        else if c >= 'A' && c <= 'Z' { out.push(c + 32); }
        else if c == ' ' || c == '.' { if out.len > 0 && out[out.len - 1] != '-' { out.push('-'); } }
        if out.len >= 48 && kgpui::valid_utf8(out) { break; }
    }
    var end = out.len;
    while end > 0 && (out[end - 1] == '-' || out[end - 1] == '/') { end--; }
    if end == 0 {
        out.clear(); out.append("worktree-task");
    } else if end < out.len {
        var tmp: u8[>..] = []; tmp.append(out[..end]);
        out.clear(); out.append(tmp);
    }
}

// Parse real `git worktree list --porcelain` for a project and add its real worktrees!
fn hydrate_project_worktrees(app: AppState&, proj_id: i64, proj_path: const u8[:], is_git: bool) -> i64 {
    var first_wt_id: i64 = -1;
    if is_git {
        var out: u8[>..] = [];
        var err: u8[>..] = [];
        let code = run_cmd_sync(["/usr/bin/git", "worktree", "list", "--porcelain"], proj_path, out, err, 2000);
        if code == 0 && out.len > 0 {
            var cur_path: u8[>..] = [];
            var cur_branch: u8[>..] = [];
            var wt_count = 0;
            var start = 0;
            for i in 0..out.len + 1 {
                if i == out.len || out[i] == '\n' {
                    let line = trim_slice(out[start..i]);
                    start = i + 1;
                    if str_starts_with(line, "worktree ") {
                        cur_path.clear(); cur_path.append(trim_slice(line[9..]));
                        cur_branch.clear();
                    } else if str_starts_with(line, "branch ") {
                        let b = trim_slice(line[7..]);
                        let short_b = if str_starts_with(b, "refs/heads/") { b[11..] } else { b };
                        cur_branch.clear(); cur_branch.append(short_b);
                    } else if (line.len == 0 || i == out.len) && cur_path.len > 0 {
                        let wt_id = alloc_id(app);
                        if first_wt_id < 0 { first_wt_id = wt_id; }
                        let is_prim = wt_count == 0;
                        let bname = if cur_branch.len > 0 { str(cur_branch) } else { str("detached") };
                        let wname = if is_prim { str(path_basename(cur_path)) } else { str(bname) };
                        let dirty = git_dirty_count(cur_path);
                        app.worktrees.push(WorktreeInfo {
                            id: wt_id, project_id: proj_id,
                            name: app.put_txt(wname), branch: app.put_txt(bname), path: app.put_txt(cur_path),
                            is_primary: is_prim, status: AgentStatus.Ready, changed_files: dirty, collapsed: false,
                        });
                        wt_count++;
                        cur_path.clear();
                        cur_branch.clear();
                    }
                }
            }
            if wt_count > 0 { return first_wt_id; }
        }
    }

    // Non-git folder or single fallback
    let wt_id = alloc_id(app);
    var branch: u8[>..] = [];
    let has_b = is_git && git_branch_for_dir(proj_path, branch);
    let dirty = if is_git { git_dirty_count(proj_path) } else { 0 };
    app.worktrees.push(WorktreeInfo {
        id: wt_id, project_id: proj_id,
        name: app.put_txt(path_basename(proj_path)),
        branch: app.put_txt(if has_b { branch } else { "local" }),
        path: app.put_txt(proj_path),
        is_primary: true, status: AgentStatus.Ready, changed_files: dirty, collapsed: false,
    });
    wt_id
}

// An old turn cannot activate paths in a different tree. Recheck the
// canonical relative target both here and again when a link is clicked.
fn activity_target(dir:const u8[:],path:const u8[:]) -> u8[>..] {
    if path.len==0 || path[0]=='/' { return str(""); }
    let actual=tool_document_in(dir,path);
    if actual!=path { return str(""); }
    str(actual)
}
fn restore_turn_activity(app:AppState&,sid:i64,turn:i64,dir:const u8[:],provider:ProviderKind,log:KarActivity&,user_only:bool=false) {
    for i in log.rows.len {
        let row=log.rows[i];
        if activity_get(log,row.kind)=="steer" {
            app.messages.push(ChatMsg {id:alloc_id(app),session_id:sid,kar_turn:turn,kind:MsgKind.UserPrompt,provider:provider,
                title:app.put_txt("You"),body:app.put_txt(activity_get(log,row.subject)),expanded:true,tool_offset:row.offset,..});
            continue;
        }
        if user_only { continue; }
        let path=activity_target(dir,activity_get(log,row.path));
        app.messages.push(ChatMsg {
            id:alloc_id(app),session_id:sid,kar_turn:turn,kind:MsgKind.ToolRow,provider:provider,
            title:app.put_txt(activity_get(log,row.kind)),delta_add:row.add,delta_del:row.del,timestamp:app.put_txt(activity_get(log,row.status)),
            tool_item:app.put_txt(str("saved-",i)),tool_subject:app.put_txt(activity_get(log,row.subject)),
            tool_path:app.put_txt(path),tool_line:row.line,tool_last:row.last,tool_offset:row.offset,..
        });
    }
}

fn load_kar_chats_for_worktree(app: AppState&, wt_id: i64, wt_path: const u8[:]) -> i64 {
    let store = app.txt(app.kar_store_dir);
    var entries: u8[>..] = [];
    var loaded_sess_id: i64 = -1;
    let layout = saved_layout_index(app,wt_path);
    let prior = app.sessions.len;

    if list_dir(store, entries) {
        var start = 0;
        for i in 0..entries.len + 1 {
            if i == entries.len || entries[i] == '\n' {
                let name = entries[start..i];
                start = i + 1;
                if !str_starts_with(name, "chat-") || !kar_valid_id(name) { continue; }
                let in_layout = layout_includes_chat(app,layout,name);
                let cdir = str(store, "/", name);
                let listed=stat_kind(str(cdir,"/sidebar.json"),false)==1;
                if app.sessions.len-prior>=32 && !in_layout && !listed { continue; }
                if !is_dir(cdir) { continue; }
                let last_t = kar_last_turn(cdir);
                if last_t < 0 { continue; }

                var p0: u8[>..] = []; var a0: u8[>..] = []; var st0: u8[>..] = []; var th0: u8[>..] = [];
                var mod0: u8[>..] = []; var rt0: u8[>..] = []; var cwd0: u8[>..] = []; var tl0: u8[>..] = [];
                if !kar_read_turn(cdir, 0, p0, a0, st0, th0, mod0, rt0, cwd0, tl0) { continue; }
                if !same_directory(cwd0,wt_path) { continue; }

                // Skip empty 0-turn chats if we already loaded one for this worktree
                if last_t == 0 && loaded_sess_id > 0 && !in_layout && !listed { continue; }

                let sid = alloc_id(app);
                if loaded_sess_id < 0 { loaded_sess_id = sid; }
                var title_buf: u8[>..] = [];
                var latest_thread: u8[>..] = [];
                var latest_model: u8[>..] = [];
                var latest_backend=stored_backend(rt0);
                if latest_backend<0 { latest_backend=app.provider_cfg.active_backend; }
                latest_model.append(if mod0.len>0 { mod0 } else { configured_model(app,latest_backend) });

                // Track the first uninterrupted turn using the final provider
                // and model while loading history. Gaps invalidate older labels.
                var model_since:i64=1;
                for t in 1..last_t + 1 {
                    var tp: u8[>..] = []; var ta: u8[>..] = []; var tst: u8[>..] = []; var tth: u8[>..] = [];
                    var tmod: u8[>..] = []; var trt: u8[>..] = []; var tcwd: u8[>..] = []; var ttl: u8[>..] = [];
                    var attachment_total:i64= -1;
                    var timeline=KarActivity {..};
                    if !kar_read_turn_activity(cdir, t, tp, ta, tst, tth, tmod, trt, tcwd, ttl, attachment_total,timeline) {
                        model_since=t+1;
                        continue;
                    }
                    let caption=if attachment_total!=0 { attachment_note_caption(app,tp) } else { arena_empty() };
                    if title_buf.len == 0 && tp.len > 0 {
                        let title=if caption.len>0 { app.txt(caption) } else { canvas_user_text(tp) };
                        let lim = utf8_limit(title, 38);
                        title_buf.append(title[..lim]);
                    }
                    latest_thread.clear();
                    let recorded=stored_backend(trt);
                    if recorded<0 || tmod.len==0 || (tst!="completed" && tst!="acknowledged") {
                        model_since=t+1;
                    } else if recorded!=latest_backend || !str_eq(tmod,latest_model) { model_since=t; }
                    if recorded>=0 {
                        if recorded!=latest_backend {
                            latest_backend=recorded;
                            latest_model.clear();
                            latest_model.append(configured_model(app,recorded));
                        }
                        latest_thread.append(tth);
                    }
                    if tmod.len > 0 { latest_model.clear(); latest_model.append(tmod); }
                    if tp.len > 0 {
                        app.messages.push(ChatMsg {
                            id: alloc_id(app), session_id: sid, kar_turn: t, kind: MsgKind.UserPrompt,
                            provider: backend_to_provider(latest_backend),
                            title: app.put_txt("You"), body: app.put_txt(tp), meta: app.put_txt(str("#", t)),
                            delta_add: 0, delta_del: 0, timestamp: if str_eq(tst,"completed") && !str_eq(ttl,"stopped_by_user") && !str_eq(ttl,"provider_error") { app.put_txt(str("turn ", t)) } else { app.put_txt("error") },
                            expanded:true,goal_prompt:timeline.goal_prompt,plan_prompt:timeline.plan_prompt,approval_cmd:arena_empty(),approval_state:0,
                            attachment_total:attachment_total,attachment_caption:caption,
                        });
                    }
                    let display=timeline.rows.len>0 && same_directory(tcwd,wt_path);
                    if ta.len > 0 {
                        let canvas=canvas_result(tp,ta,tst,ttl) && !canvas_hidden(cdir,t,ta);
                        app.messages.push(ChatMsg {
                            id: alloc_id(app), session_id: sid, kar_turn: t, kind: MsgKind.AssistantText,
                            sent_at_s: if tst=="completed" && ttl!="provider_error" && ttl!="stopped_by_user" { max(0,stat_mtime(str(cdir,"/",t),false)) } else { 0 },
                            provider: backend_to_provider(latest_backend),
                            title: arena_empty(), body: app.put_txt(ta), meta: app.put_txt(latest_model),
                            delta_add: 0, delta_del: 0, timestamp: if str_eq(ttl,"stopped_by_user") { app.put_txt("stopped") } else if str_eq(ttl,"provider_error") { app.put_txt("error") } else { app.put_txt(tst) },
                            expanded:true,worked_ms:if display { timeline.worked_ms } else { -1 },
                            plan_result:timeline.plan_result,approval_cmd:arena_empty(),approval_state:0,canvas:canvas,..
                        });
                    }
                    if display { restore_turn_activity(app,sid,t,wt_path,backend_to_provider(latest_backend),timeline,ta.len==0); }
                }

                if title_buf.len == 0 {
                    let wi_t = find_worktree_idx(app, wt_id);
                    if wi_t >= 0 { title_buf.append(app.txt(app.worktrees[wi_t].branch)); title_buf.append(" chat"); }
                    else { title_buf.append(path_basename(wt_path)); }
                }
                let activity=stat_mtime(str(cdir,"/",last_t),false);
                app.sessions.push(SessionInfo {
                    id: sid, worktree_id: wt_id,
                    kar_chat_id: app.put_txt(name), kar_thread_id: app.put_txt(latest_thread), kar_turns: last_t,
                    provider: backend_to_provider(latest_backend),
                    model: app.put_txt(latest_model), title: app.put_txt(title_buf),
                    age: app.put_txt("new"), last_activity_s: max(0,activity),
                    status: AgentStatus.Ready, permission: PermissionMode.FullAccess, worked_secs: 0, unread: false,
                });
                restore_model_choice(app,app.sessions.len-1,cdir,model_since);
                restore_chat_preferences(app,app.sessions.len-1,cdir);
                if listed { restore_chat_listing(app,app.sessions.len-1,cdir); }
                load_session_usage(app, app.sessions.len - 1);
                load_session_goal(app, app.sessions.len - 1);
                load_session_compaction(app, app.sessions.len - 1);
            }
        }
    }

    if loaded_sess_id < 0 {
        let sid = alloc_id(app);
        let b = new_chat_backend(app);
        let model_s = str(new_chat_model(app,b));
        var new_cid: u8[>..] = [];
        let _ = kar_create_chat(store, backend_name(b), runtime_bin_for_backend(app, b), wt_path, model_s, new_cid);
        app.sessions.push(SessionInfo {
            id: sid, worktree_id: wt_id,
            kar_chat_id: app.put_txt(new_cid), kar_thread_id: arena_empty(), kar_turns: 0,
            provider: backend_to_provider(b), model: app.put_txt(model_s), model_mode:0,
            title: app.put_txt(str(path_basename(wt_path), " session")),
            age: app.put_txt("new"), last_activity_s: time_ns()/1000000000, status: AgentStatus.Ready,
            permission: PermissionMode.FullAccess, worked_secs: 0, unread: false,
        });
        let _=save_chat_preferences(app,app.sessions.len-1);
        loaded_sess_id = sid;
    }
    loaded_sess_id
}

fn count_kar_store_chats(store: const u8[:]) -> i64 {
    var entries: u8[>..] = [];
    if !list_dir(store, entries) { return 0; }
    var count: i64 = 0;
    var start = 0;
    for i in 0..entries.len + 1 {
        if i == entries.len || entries[i] == '\n' {
            if str_starts_with(entries[start..i], "chat-") { count++; }
            start = i + 1;
        }
    }
    count
}

fn add_or_activate_project(app: AppState&, raw_path: const u8[:], now_ms: i64, spawn_live_pty: bool, record_visit:bool=true) -> i64 {
    if protect_review_draft(app,now_ms) { return -1; }
    let dir = trim_slice(raw_path);
    if dir.len == 0 || !is_dir(dir) { return -1; }

    // Already open? Just switch to its primary worktree!
    for i in app.projects.len {
        let p=app.projects[i];
        if same_directory(app.txt(p.path),dir) {
            app.projects[i].member_only=false;
            app.active_project_id = p.id;
            for w in app.worktrees {
                if w.project_id == p.id {
                    switch_active_worktree(app, w.id, now_ms, spawn_live_pty,record_visit);
                    return p.id;
                }
            }
            return p.id;
        }
    }

    let pid = alloc_id(app);
    let is_git = is_dir(str(dir, "/.git")) || file_exists(str(dir, "/.git"));
    app.projects.push(ProjectInfo {
        id: pid, name: app.put_txt(path_basename(dir)), path: app.put_txt(dir),
        is_git: is_git, collapsed: false,
    });
    let wt_id = hydrate_project_worktrees(app, pid, dir, is_git);
    // Load Kar chats for every discovered worktree of this project
    for w in app.worktrees {
        if w.project_id == pid {
            let _ = load_kar_chats_for_worktree(app, w.id, app.txt(w.path));
        }
    }
    app.active_project_id = pid;
    if wt_id > 0 {
        switch_active_worktree(app, wt_id, now_ms, spawn_live_pty,record_visit);
    }
    pid
}

// Worktree ids live only for this app session. PaneMemory restores the
// selected tab and draft when the user goes back to an earlier worktree.
fn push_worktree_visit(stack:i64[>..<]&,id:i64) {
    if id<=0 || (stack.len>0 && stack[stack.len-1]==id) { return; }
    if stack.len>=256 {
        for i in 1..stack.len { stack[i-1]=stack[i]; }
        let _=stack.pop();
    }
    stack.push(id);
}
fn drop_worktree_visits(stack:i64[>..<]&,removed:i64) {
    var n=0;
    for i in stack.len {
        let id=stack[i];
        if id==removed || (n>0 && stack[n-1]==id) { continue; }
        stack[n]=id;
        n++;
    }
    while stack.len>n { let _=stack.pop(); }
}
fn worktree_history_target(app:AppState&,forward:bool) -> i64 {
    loop {
        let n=if forward { app.wt_forward.len } else { app.wt_back.len };
        if n==0 { return -1; }
        let id=if forward { app.wt_forward[n-1] } else { app.wt_back[n-1] };
        let wi=find_worktree_idx(app,id);
        if id!=app.active_worktree_id && wi>=0 && is_dir(app.txt(app.worktrees[wi].path)) { return id; }
        if forward { let _=app.wt_forward.pop(); } else { let _=app.wt_back.pop(); }
    }
}
fn sync_worktree_history(app:AppState&) {
    app.wt_history_prev=worktree_history_target(app,false);
    app.wt_history_next=worktree_history_target(app,true);
}
fn step_worktree_history(app:AppState&,forward:bool,now:i64) -> bool {
    if protect_review_draft(app,now) { return false; }
    let target=worktree_history_target(app,forward);
    if target<0 { sync_worktree_history(app); return false; }
    if forward {
        let _=app.wt_forward.pop();
        push_worktree_visit(app.wt_back,app.active_worktree_id);
    } else {
        let _=app.wt_back.pop();
        push_worktree_visit(app.wt_forward,app.active_worktree_id);
    }
    app.top_view=TopView.Workspace;
    switch_active_worktree(app,target,now,true,false);
    let pi=find_project_idx(app,app.active_project_id);
    if pi>=0 { app.projects[pi].collapsed=false; }
    true
}

fn switch_commit_draft(app: AppState&, target_idx: i64) {
    // The previous tree may already have been removed. Never save to a reused index.
    let previous = find_worktree_idx(app, app.active_worktree_id);
    if previous >= 0 {
        if !str_eq(app.txt(app.worktrees[previous].commit_draft), ed_commit.text) {
            app.worktrees[previous].commit_draft = app.put_txt(ed_commit.text);
        }
        app.worktrees[previous].commit_cursor = ed_commit.selection;
    }
    // Loading also clears IME preedit and undo/redo, even for identical drafts.
    let selection = app.worktrees[target_idx].commit_cursor;
    let _ = ed_commit.load_text(app.txt(app.worktrees[target_idx].commit_draft));
    let _ = ed_commit.select_range(selection.anchor, selection.cursor);
    field_offsets[ED_COMMIT] = 0;
    if app.text_drag.id == ED_COMMIT { app.text_drag.id = ED_NONE; }
}

fn switch_active_worktree(app: AppState&, wt_id: i64, now_ms: i64, spawn_live_pty: bool, record_visit:bool=true) {
    if protect_review_draft(app,now_ms) { return; }
    let widx = find_worktree_idx(app, wt_id);
    if widx < 0 { return; }
    if app.active_worktree_id > 0 { remember_groups(app); }
    cancel_tab_drag(app);
    close_popovers(app);
    if wt_id != app.active_worktree_id {
        app.context_panel=ContextPanel {..};
        app.apps_open_mask &= ~(1<<5);
        if app.apps_tab==AppsTab.Context { app.apps_tab=AppsTab.Empty; }
        chat_git_cancel(app);
        switch_commit_draft(app, widx);
        if app.customize_rules_worktree>=0 { unbind_rules(app,true); }
        if record_visit {
            if find_worktree_idx(app,app.active_worktree_id)>=0 { push_worktree_visit(app.wt_back,app.active_worktree_id); }
            app.wt_forward.clear();
        }
        app.floating_terminal_open = false;
        app.split_layout=SplitLayout.Single;
        app.pane_tree=PaneTree { .. };
        app.drag_target=DragTarget.None;
        for g in 0..PANE_LIMIT { set_active_tab_for_group(app,g,-1); }
        web_park(app);
        bind_terminal_input(app,0);
        park_document(app);
        app.search_hits.clear();
        app.searched = false;
        app.search_page = 0;
        app.diff_lines.clear();
        app.review.all=false;
        stop_review(app);
    }
    app.active_editor_id = ED_COMPOSER;
    app.pty_focused = false;
    select_integrations(app,wt_id,app.active_worktree_id!=wt_id || app.integration_tree!=wt_id);
    app.active_worktree_id = wt_id;
    app.game_project=game_is_project(active_worktree_dir(app));
    app.active_project_id = app.worktrees[widx].project_id;
    sync_worktree_history(app);
    let dir = str(app.txt(app.worktrees[widx].path));

    // Find or load a session for this worktree
    var sid: i64 = -1;
    for s in app.sessions {
        if s.worktree_id == wt_id { sid = s.id; break; }
    }
    if sid < 0 { sid = load_kar_chats_for_worktree(app, wt_id, dir); }

    if !app.worktrees[widx].panes.saved { let _ = restore_layout_from_disk(app,widx,sid); }
    if app.worktrees[widx].panes.saved {
        scan_workspace_files(app,dir);
        git_refresh_changes(app,dir);
        restore_groups(app,widx);
        return;
    }
    // Pure Grok workspace: bind ONLY the primary Chat session cleanly (zero Orca starter zsh/Diff tabs).
    var chat_tab: i64 = -1;
    for t in app.tabs {
        if t.worktree_id == wt_id && t.group == 0 && t.kind == PaneKind.Chat {
            chat_tab = t.id;
            break;
        }
    }
    let sidx = find_session_idx(app, sid);
    let prov = if sidx >= 0 { app.sessions[sidx].provider } else { ProviderKind.Anthropic };
    let title = if sidx >= 0 { str(app.txt(app.sessions[sidx].title)) } else { str(path_basename(dir)) };
    if chat_tab < 0 {
        chat_tab = alloc_id(app);
        app.tabs.push(TabItem {
            id: chat_tab, group: 0, worktree_id: wt_id, kind: PaneKind.Chat,
            provider: prov, status: AgentStatus.Ready, title: app.put_txt(title),
            session_id: sid, file_idx: -1, pinned: false,
        });
    }
    app.active_tab_g0 = chat_tab;
    app.focused_group = 0;
    bind_composer(app,active_session_id(app));

    // Refresh real files and git status!
    scan_workspace_files(app, dir);
    git_refresh_changes(app, dir);
}

fn hydrate_real_workspace(app: AppState&, now_ms: i64, spawn_live_pty: bool) {
    app.wt_back.clear();
    app.wt_forward.clear();
    sync_worktree_history(app);
    let store = kar_store_root();
    app.kar_store_dir = app.put_txt(store);
    load_provider_config(app, app.provider_cfg);
    detect_real_providers(app);
    sync_provider_editors(app);

    load_project_sets(app);
    // Load saved real project directories from ~/.kwrok/projects.json
    var saved: u8[>..] = [];
    var loaded_any = false;
    if load_saved_project_paths(saved) {
        var start = 0;
        for i in 0..saved.len + 1 {
            if i == saved.len || saved[i] == '\n' {
                let p = trim_slice(saved[start..i]);
                start = i + 1;
                if p.len > 0 && is_dir(p) {
                    let _ = add_or_activate_project(app, p, now_ms, false,false);
                    loaded_any = true;
                }
            }
        }
    }

    if !loaded_any {
        // Default to current real workspace directory (or ~/Documents/Kgame if running from /Applications/Kgame.app!)
        var cwd_buf: u8[>..] = [];
        let _ = cwd(cwd_buf);
        var default_dir: u8[>..] = [];
        if is_dir(str(cwd_buf, "/.git")) || file_exists(str(cwd_buf, "/kgame.k")) {
            default_dir.append(cwd_buf);
        } else {
            var home: u8[>..] = [];
            if env("HOME", home) && is_dir(str(home, "/Documents/kgame")) {
                default_dir.append(home); default_dir.append("/Documents/kgame");
            } else if home.len>0 && is_dir(str(home, "/Documents/Kgame")) {
                default_dir.append(home); default_dir.append("/Documents/Kgame");
            } else if home.len > 0 {
                default_dir.append(home);
            } else {
                default_dir.append(".");
            }
        }
        let _ = add_or_activate_project(app, default_dir, now_ms, false,false);
    }

    // Restore only a directory that is still in the current project list.
    if app.worktrees.len > 0 {
        var target = app.worktrees[0].id;
        for tree in app.worktrees {
            if app.last_tree.len>0 && same_directory(app.txt(tree.path),app.txt(app.last_tree)) { target = tree.id; break; }
        }
        switch_active_worktree(app,target,now_ms,spawn_live_pty,false);
    }
    app.kar_total_chats = count_kar_store_chats(store);
    load_cli_adapters(app);
    load_forge_config(app);
    load_github_auth(app);
    load_orchestrations(app);
    load_event_rules(app);
    scan_listening_ports(app);
}

// Git may no longer list a worktree removed by another client. Its sessions
// still own the path. Compare the parent too when the leaf no longer exists
// and the project uses an alias such as /tmp for /private/tmp.
fn worktree_path_registered(app:AppState&,target:const u8[:],now:i64) -> bool {
    let parent=path_dirname(target);
    for i in app.worktrees.len {
        let path=app.txt(app.worktrees[i].path);
        if path_basename(path)!=path_basename(target) { continue; }
        let old_parent=path_dirname(path);
        if same_directory(old_parent,parent) || (path_basename(old_parent)==path_basename(parent) &&
            same_directory(path_dirname(old_parent),path_dirname(parent))) {
            show_toast(app,tr(app.zh_locale,"已有工作树关联此目录，请先检查工作树路径","A worktree already uses this folder. Check its path."),true,now);
            return true;
        }
    }
    false
}

fn git_create_worktree_core(app: AppState&, proj_idx: i64, raw_name: const u8[:], title_hint: const u8[:],
                            backend_id: i64, source: CreateFromTab, now_ms: i64,
                            out_sess_id: i64&, out_dir: u8[>..]&, out_branch: u8[>..]&,
                            fork_source: const u8[:] = "", direct_pick:bool=false,
                            parent_session:i64= -1, existing_only:bool=false) -> i64 {
    out_sess_id = -1;
    out_dir.clear();
    out_branch.clear();
    if protect_review_draft(app,now_ms) { return -1; }
    if proj_idx < 0 || proj_idx >= app.projects.len { return -1; }
    var permission=PermissionMode.FullAccess;
    if parent_session>=0 {
        let si=find_session_idx(app,parent_session);
        if si<0 { let _=branch_unavailable(app,now_ms); return -1; }
        permission=app.sessions[si].permission;
    }
    let proj = app.projects[proj_idx];
    let proj_path = str(app.txt(proj.path));

    if !proj.is_git {
        show_toast(app,tr(app.zh_locale,"请选择 Git 仓库来创建隔离工作树","Select a Git repository to create a worktree"),true,now_ms);
        return -1;
    }
    let name = trim_slice(raw_name);
    var slug: u8[>..] = [];
    var branch: u8[>..] = [];
    var base: u8[>..] = [];
    var out: u8[>..] = [];
    var err: u8[>..] = [];
    tree_names(source,name,trim_slice(title_hint),app.next_id,slug,branch);
    let issue=tree_name_problem(app.zh_locale,source,branch);
    if issue.len>0 {
        show_toast(app,issue,true,now_ms);
        return -1;
    }
    if run_cmd_sync(["/usr/bin/git","check-ref-format","--branch",branch],proj_path,out,err,1500)!=0 {
        show_toast(app,tr(app.zh_locale,"分支名无效","Invalid branch name"),true,now_ms);
        return -1;
    }
    let existing=source==CreateFromTab.Branch &&
        run_cmd_sync(["/usr/bin/git","show-ref","--verify","--quiet",str("refs/heads/",branch)],proj_path,out,err,1500)==0;
    // Selection from a branch snapshot is never an instruction to create a
    // new branch, even if the reference vanished after the picker opened.
    if (direct_pick || existing_only) && !existing {
        show_toast(app,tr(app.zh_locale,"本地分支已不可用，请重新选择","Local branch unavailable. Choose another branch."),true,now_ms);
        return -1;
    }
    // Pin a verified commit for new branches. No implicit fetch or fallback.
    if !existing {
        let ref=if fork_source.len>0 { str("HEAD") }
            else if source==CreateFromTab.GitHub { str("refs/pull/",tree_pr_id(name),"/head") }
            else if app.create_base.len>0 { str(app.create_base) } else { str("HEAD") };
        let ref_dir=if fork_source.len>0 { fork_source } else { proj_path[..] };
        if (!str_eq(ref,"HEAD") && !str_starts_with(ref,"refs/heads/") && !str_starts_with(ref,"refs/remotes/") && !tree_commit_id(ref) && source!=CreateFromTab.GitHub) ||
           run_cmd_sync(["/usr/bin/git","rev-parse","--verify","--end-of-options",str(ref,"^{commit}")],ref_dir,out,err,1500)!=0 {
            show_toast(app,str(tr(app.zh_locale,"本地找不到提交  ","Cannot resolve local commit  "),ref),true,now_ms);
            return -1;
        }
        base.append(trim_slice(out));
    }
    let wt_dir=tree_destination(proj_path,slug);
    if worktree_path_registered(app,wt_dir,now_ms) { return -1; }
    let _=make_dir(path_dirname(wt_dir));
    let code = if existing {
        run_cmd_sync(["/usr/bin/git","worktree","add","--",wt_dir,branch],proj_path,out,err,5000)
    } else {
        run_cmd_sync(["/usr/bin/git","worktree","add","-b",branch,"--",wt_dir,base],proj_path,out,err,5000)
    };
    if code != 0 {
        show_toast(app,if err.len>0 { trim_slice(err) } else { "git worktree add failed" },true,now_ms);
        return -1;
    }

    let wt_id = alloc_id(app);
    // Git lists physical paths (e.g. /private/tmp on macOS). Use that identity
    // from the first session so rehydrating the worktree cannot orphan a chat.
    var target_dir:u8[>..]=[];
    if !realpath(wt_dir,target_dir) { target_dir.clear(); target_dir.append(wt_dir); }
    var setup_log: u8[>..] = [];
    // Picker activation has no setup confirmation. A configured project
    // goes through the normal reviewed worktree form instead.
    if !direct_pick { let _=worktree_run_setup_hooks(proj_path,target_dir,setup_log); }
    app.worktrees.push(WorktreeInfo {
        id: wt_id, project_id: proj.id,
        name: app.put_txt(branch), branch: app.put_txt(branch), path: app.put_txt(target_dir),
        is_primary: false, status: AgentStatus.Ready, changed_files: 0, collapsed: false,
    });
    out_dir.append(target_dir);
    out_branch.append(branch);
    // Forking supplies the session after its checkpoint has been restored.
    // Switching now would create a second, empty chat and focus it.
    if fork_source.len > 0 { return wt_id; }

    let store = app.txt(app.kar_store_dir);
    let chosen_model = default_model_span(app,backend_id);
    let model_s = if chosen_model.len > 0 { str(app.txt(chosen_model)) } else { str(backend_default_model(backend_id)) };
    var cid: u8[>..] = [];
    let _ = kar_create_chat(store, backend_name(backend_id), runtime_bin_for_backend(app, backend_id), target_dir, model_s, cid);
    app.kar_total_chats = count_kar_store_chats(store);

    let sess_id = alloc_id(app);
    let prov = backend_to_provider(backend_id);
    app.sessions.push(SessionInfo {
        id: sess_id, worktree_id: wt_id,
        kar_chat_id: app.put_txt(cid), kar_thread_id: arena_empty(), kar_turns: 0,
        provider: prov, model: app.put_txt(model_s),
        title: app.put_txt(if trim_slice(title_hint).len > 0 { trim_slice(title_hint) } else { slug }),
        age: app.put_txt("now"), status: AgentStatus.Ready, permission: permission,
        worked_secs: 0, unread: false,
    });

    let _=save_chat_preferences(app,app.sessions.len-1);
    app.projects[proj_idx].collapsed=false;
    switch_active_worktree(app, wt_id, now_ms, true);
    app.top_view = TopView.Workspace;
    out_sess_id = sess_id;
    wt_id
}

fn git_create_worktree_real(app: AppState&, proj_idx: i64, raw_name: const u8[:], prompt: const u8[:], backend_id: i64, now_ms: i64) -> i64 {
    var sess_id: i64 = -1;
    var target_dir: u8[>..] = [];
    var branch: u8[>..] = [];
    // Renaming permits an explicit new branch, while the originating chat's
    // permission still applies before preferences or the first turn are sent.
    let pick=app.create_selection;
    let parent=if app.create_modal_open { pick.session_id } else { -1 };
    let selected=parent>=0 && app.create_from_tab==CreateFromTab.Branch &&
        proj_idx>=0 && proj_idx<app.projects.len && app.projects[proj_idx].id==pick.project_id &&
        trim_slice(raw_name)==app.txt(pick.name);
    let wt_id = git_create_worktree_core(app, proj_idx, raw_name, prompt, backend_id, app.create_from_tab,
        now_ms, sess_id, target_dir, branch, "", false, parent, selected);
    if wt_id <= 0 { return wt_id; }

    let prov = backend_to_provider(backend_id);
    if trim_slice(prompt).len > 0 {
        app.messages.push(ChatMsg {
            id: alloc_id(app), session_id: sess_id, kar_turn: 0, kind: MsgKind.UserPrompt,
            provider: prov, title: app.put_txt("You"), body: app.put_txt(trim_slice(prompt)),
            meta: arena_empty(), delta_add: 0, delta_del: 0, timestamp: app.put_txt("now"),
            expanded: true, approval_cmd: arena_empty(), approval_state: 0,
        });
        if !run_assistant_turn(app,sess_id,trim_slice(prompt),target_dir,now_ms) {
            if app.composer_session==sess_id { editor_set(ED_COMPOSER,trim_slice(prompt)); }
            show_toast(app,tr(app.zh_locale,"工作树已创建，未发送的消息保留在输入框中","Worktree created. Unsent message kept as draft."),true,now_ms);
            return wt_id;
        }
    }

    show_toast(app, str(tr(app.zh_locale, "已创建工作树  ", "Worktree created  "),branch), false, now_ms);
    wt_id
}

fn git_remove_worktree_real(app: AppState&, wt_id: i64, now_ms: i64, force: bool = false) -> bool {
    if wt_id==app.active_worktree_id && protect_review_draft(app,now_ms) { return false; }
    let widx = find_worktree_idx(app, wt_id);
    if widx < 0 || app.worktrees[widx].is_primary {
        show_toast(app, tr(app.zh_locale, "无法删除主工作树", "Cannot remove the primary worktree"), true, now_ms);
        return false;
    }
    // A checkout owns both trees before its child session exists. Keep the
    // source chat available for recovery and never run teardown during setup.
    for job in app.checkouts {
        if checkout_pending(job) && (job.source==wt_id || job.target==wt_id) {
            show_toast(app,tr(app.zh_locale,"请等待并行任务初始化完成，或先取消任务","Wait for parallel task setup to finish or cancel it first"),true,now_ms);
            return false;
        }
    }
    for s in app.sessions {
        if s.worktree_id != wt_id { continue; }
        let draft = if app.composer_session == s.id { ed_composer.text.len } else { s.draft.len };
        if draft > 0 || session_running(app,s.id) {
            show_toast(app,tr(app.zh_locale,"请先处理工作树中的聊天草稿或正在生成的回复","Resolve chat drafts and running replies before removing this worktree"),true,now_ms);
            return false;
        }
    }
    let pending_commit = if app.active_worktree_id == wt_id {
        ed_commit.composing || trim_slice(ed_commit.text).len > 0
    } else {
        trim_slice(app.txt(app.worktrees[widx].commit_draft)).len > 0
    };
    if pending_commit {
        show_toast(app, tr(app.zh_locale, "请先提交或清空该工作树的提交说明", "Commit or clear the commit message before removing this worktree"), true, now_ms);
        return false;
    }
    if rules_pending(app,widx) {
        show_toast(app,tr(app.zh_locale,"请先保存或放弃该工作树的规则更改","Save or discard this worktree’s rule changes first"),true,now_ms);
        return false;
    }
    let wt_path = str(app.txt(app.worktrees[widx].path));
    for d in app.documents {
        if str_eq(app.txt(d.dir), wt_path) && (d.dirty || (app.editor_file_dirty && d.path.start == app.editor_file_path.start)) {
            show_toast(app,tr(app.zh_locale,"请先保存工作树中的更改","Save your edits before removing this worktree"),true,now_ms);
            return false;
        }
    }
    let pidx = find_project_idx(app, app.worktrees[widx].project_id);
    let proj_path = if pidx >= 0 { str(app.txt(app.projects[pidx].path)) } else { str(".") };
    var td_log: u8[>..] = [];
    let _ = worktree_run_teardown_hooks(proj_path, wt_path, td_log);
    var out: u8[>..] = [];
    var err: u8[>..] = [];
    let code = if force {
        run_cmd_sync(["/usr/bin/git", "worktree", "remove", "--force", wt_path], proj_path, out, err, 4000)
    } else {
        run_cmd_sync(["/usr/bin/git", "worktree", "remove", wt_path], proj_path, out, err, 4000)
    };
    if code != 0 {
        show_toast(app, trim_slice(if err.len > 0 { err } else { "git worktree remove failed" }), true, now_ms);
        return false;
    }
    release_web(app,wt_id);
    close_terminals(app,wt_id);
    drop_worktree_visits(app.wt_back,wt_id);
    drop_worktree_visits(app.wt_forward,wt_id);
    // Drop references to the removed worktree from navigation. The Kar
    // history on disk stays intact.
    var ti = app.tabs.len;
    while ti > 0 {
        ti--;
        if app.tabs[ti].worktree_id == wt_id { remove_tab_at(app.tabs,ti); }
    }
    var si = app.sessions.len;
    while si > 0 {
        si--;
        if app.sessions[si].worktree_id != wt_id { continue; }
        for j in si..app.sessions.len-1 { app.sessions[j] = app.sessions[j+1]; }
        let _ = app.sessions.pop();
    }
    // Remove worktree from slice
    if app.customize_rules_worktree==wt_id { unbind_rules(app,false); }
    forget_integrations(app,wt_id);
    for i in widx..app.worktrees.len - 1 { app.worktrees[i] = app.worktrees[i + 1]; }
    let _ = app.worktrees.pop();
    if app.active_worktree_id == wt_id && app.worktrees.len > 0 {
        var fallback = app.worktrees[0].id;
        for wt in app.worktrees { if wt.project_id == app.active_project_id && wt.is_primary { fallback = wt.id; break; } }
        switch_active_worktree(app,fallback,now_ms,true,false);
    } else { sync_worktree_history(app); }
    show_toast(app, tr(app.zh_locale, "已移除 Git Worktree", "Removed Git worktree"), false, now_ms);
    true
}

fn tree_text(app: AppState&, sp: Span) -> const u8[:] {
    app.tree_bytes[sp.start..sp.start+sp.len]
}

fn open_folder_idx(app: AppState&, path: const u8[:]) -> i64 {
    for i in app.tree_open.len { if str_eq(app.txt(app.tree_open[i]),path) { return i; } }
    -1
}

fn toggle_folder(app: AppState&, path: const u8[:]) {
    let i = open_folder_idx(app,path);
    if i < 0 { app.tree_open.push(app.put_txt(path)); }
    else {
        app.tree_open[i] = app.tree_open[app.tree_open.len-1];
        let _ = app.tree_open.pop();
    }
    scan_workspace_files(app,str(active_worktree_dir(app)));
}

// Visit only expanded directories. Keep the visible rows in a disposable
// arena so opening or refreshing a folder does not retain every old listing.
fn scan_workspace_files(app: AppState&, dir: const u8[:]) {
    app.watch_reset = true;
    if app.tree_owner != app.active_worktree_id {
        app.tree_owner = app.active_worktree_id;
        app.tree_open.clear();
        app.tree_page = 0;
    }
    app.files.clear();
    app.tree_bytes.clear();
    var pending: FileEntry[>..<] = [];
    pending.push(FileEntry { depth: -1, is_dir: true, .. });
    while pending.len > 0 {
        let entry = pending[pending.len-1];
        let _ = pending.pop();
        if entry.depth >= 0 {
            app.files.push(entry);
            if !entry.is_dir || open_folder_idx(app,tree_text(app,entry.path)) < 0 { continue; }
        }
        let parent = if entry.depth < 0 { str("") } else { str(tree_text(app,entry.path),"/") };
        var names: u8[>..] = [];
        if !list_dir(str(dir,"/",parent),names) { continue; }
        var children: FileEntry[>..<] = [];
        var start = 0;
        for i in 0..names.len+1 {
            if i < names.len && names[i] != '\n' { continue; }
            let name = names[start..i];
            start = i+1;
            // Only the Files tree can expose an ordinary Word document.
            // Its stem must still pass every personal-name and UTF-8 check.
            let indexed = index_name_ok(name);
            if !indexed && (name.len<=5 || !str_contains_ci(name[name.len-5..],".docx") ||
                            !index_name_ok(name[..name.len-5])) { continue; }
            let kind = stat_kind(str(dir,"/",parent,name),false);
            if !indexed && kind!=1 { continue; }
            if kind != 1 && kind != 2 { continue; }
            if kind == 2 && !index_dir_ok(name) { continue; }
            let rel = Span { app.tree_bytes.len, parent.len+name.len };
            app.tree_bytes.append(parent);
            app.tree_bytes.append(name);
            children.push(FileEntry { worktree_id: app.active_worktree_id, path: rel, name: Span { rel.start+parent.len,name.len },
                depth: entry.depth+1, is_dir: kind == 2, git_code: 0 });
        }
        order_files(app,children);
        for pass in 0..2 {
            for j in children.len {
                let child = children[children.len-1-j];
                if child.is_dir == (pass == 1) { pending.push(child); }
            }
        }
    }
    update_file_marks(app);
    app.tree_page = min(app.tree_page,max(0,app.files.len-1)/CHANGE_PAGE_SIZE);
}

fn document_path_ok(dir: const u8[:], rel: const u8[:]) -> bool {
    if rel.len == 0 || rel[0] == '/' || str_contains_ci(str("/",rel,"/"),"/../") { return false; }
    for c in rel { if c == 0 { return false; } }
    let path = str(dir, "/", rel);
    var base: u8[>..] = [];
    var full: u8[>..] = [];
    stat_kind(path, false) == 1 && realpath(dir, base) && realpath(path, full) &&
        (str_eq(base, "/") || str_starts_with(full, str(base, "/")))
}

fn search_text(app: AppState&, sp: Span) -> const u8[:] {
    app.search_bytes[sp.start..sp.start+sp.len]
}

fn store_hit(app: AppState&, text: const u8[:]) -> Span {
    let sp = Span { app.search_bytes.len,text.len };
    app.search_bytes.append(text);
    sp
}

fn workspace_grep(app: AppState&, dir: const u8[:], query: const u8[:]) {
    app.search_hits.clear();
    app.search_bytes.clear();
    app.search_page = 0;
    app.reset_changes_scroll = true;
    app.grep_failed = false;
    let q = trim_slice(query);
    app.searched = q.len > 0;
    if !app.searched { return; }
    var out: u8[>..] = [];
    var err: u8[>..] = [];
    // Literal search, including new source files. NUL fields preserve paths
    // containing colons and tabs and make the line number unambiguous.
    let code = run_cmd_sync(["/usr/bin/git","grep","--no-index","--exclude-standard","-n","-z","-I","-F","-i","-e",q,
        "--",".",":!target",":!node_modules",":!.git",":!.kar-desktop-chats"],dir,out,err,4500);
    if code != 0 { app.grep_failed = code != 1; return; }
    var start = 0;
    var end_path = -1;
    var end_line = -1;
    for i in out.len {
        if end_path < 0 { if out[i] == 0 { end_path = i; } continue; }
        if end_line < 0 { if out[i] == 0 { end_line = i; } continue; }
        if out[i] != '\n' { continue; }
        let rel = out[start..end_path];
        let ln = parse_i64_prefix(out[end_path+1..end_line]);
        let prev = trim_slice(out[end_line+1..i]);
        if !is_hidden_personal_file(path_basename(rel)) && kgpui::valid_utf8(rel) && kgpui::valid_utf8(prev) {
            let lim = utf8_limit(prev,140);
            app.search_hits.push(SearchHit { store_hit(app,rel),max(1,ln),store_hit(app,prev[..lim]) });
        }
        start = i+1;
        end_path = -1;
        end_line = -1;
    }
}

// Listening TCP sockets are hints only. Never send a probe to a local process.
fn web_port_rank(process:const u8[:], port:i64) -> i64 {
    if str_eq(process,"ControlCe") || str_eq(process,"rapportd") { return 0; }
    let runtime=str_eq(process,"node") || str_eq(process,"bun") || str_eq(process,"deno") ||
        str_starts_with(process,"next-serv") || str_starts_with(process,"python") || str_starts_with(process,"Python") ||
        str_eq(process,"ruby") || str_eq(process,"php") || str_eq(process,"uvicorn") || str_eq(process,"vite");
    let common=port==80 || (port>=3000 && port<=3010) || port==4173 || port==4200 || port==4321 ||
        port==5000 || (port>=5173 && port<=5180) || port==5500 || port==6006 || port==8000 || port==8080 || port==8888;
    if runtime && common { return 3; }
    if common { return 2; }
    if runtime { return 1; }
    0
}

// Retain the best twelve candidates, including servers started after system services.
fn record_listener(app:AppState&, process:const u8[:], port:i64, pid:i64) {
    let rank=web_port_rank(process,port);
    var at=app.ports.len;
    for j in app.ports.len {
        let p=app.ports[j];
        if p.port==port { return; }
        if j<at && web_port_rank(app.txt(p.process),p.port)<rank { at=j; }
    }
    if at>=12 { return; }
    if app.ports.len<12 { app.ports.push(PortEntry { .. }); }
    var pos=app.ports.len-1;
    while pos>at { app.ports[pos]=app.ports[pos-1]; pos--; }
    app.ports[at]=PortEntry {port:port,process:app.put_txt(process),url:app.put_txt(str("http://localhost:",port)),pid:pid};
}

fn scan_listening_ports(app: AppState&) {
    app.ports.clear();
    var out: u8[>..] = [];
    var err: u8[>..] = [];
    let code = run_cmd_sync(["/usr/sbin/lsof", "-nP", "-iTCP", "-sTCP:LISTEN"], "", out, err, 1200);
    if code != 0 || out.len == 0 { return; }
    var start = 0;
    var row = 0;
    for i in 0..out.len + 1 {
        if i == out.len || out[i] == '\n' {
            let line = out[start..i];
            start = i + 1;
            row++;
            if row == 1 || line.len < 12 { continue; }
            var sp1 = 0;
            while sp1 < line.len && line[sp1] != ' ' { sp1++; }
            let proc_name = line[..sp1];
            var sp2 = sp1;
            while sp2 < line.len && line[sp2] == ' ' { sp2++; }
            let pid_val = parse_i64_prefix(line[sp2..]);
            var colon = -1;
            var j = line.len - 1;
            while j >= 0 {
                if line[j] == ':' { colon = j; break; }
                j--;
            }
            if colon > 0 && colon + 1 < line.len {
                let port = parse_i64_prefix(line[colon + 1..]);
                if port > 0 && port < 65536 {
                    record_listener(app,proc_name,port,pid_val);
                }
            }
        }
    }
}

fn companion_toggle(app: AppState&, now_ms: i64) {
    if app.companion_running {
        if companion_listener > 0 { net::close(companion_listener); companion_listener = -1; }
        app.companion_running = false;
        app.companion_url = arena_empty();
        app.companion_web_url = arena_empty();
        show_toast(app, tr(app.zh_locale, "已停止移动伴侣服务", "Stopped Mobile Companion server"), false, now_ms);
        return;
    }
    companion_ensure_token(app);
    let bind_host = if app.companion_lan_mode { "0.0.0.0" } else { "127.0.0.1" };
    let handle = net::listen_tcp(bind_host, app.companion_port as! i32);
    if handle > 0 {
        companion_listener = handle;
        let bound = net::local_port(handle);
        if bound > 0 { app.companion_port = bound; }
        app.companion_running = true;
        companion_refresh_urls(app);
        show_toast(app, tr(app.zh_locale, "移动伴侣服务已启动", "Mobile Companion server listening"), false, now_ms);
    } else {
        show_toast(app, tr(app.zh_locale, "端口被占用，无法启动服务", "Could not bind companion port"), true, now_ms);
    }
}

fn companion_poll_once(app: AppState&) {
    if !app.companion_running || companion_listener <= 0 { return; }
    let client = net::accept(companion_listener, 0);
    if client <= 0 { return; }
    var req: u8[>..] = [];
    let _ = net::poll_read(client, 150);
    let _ = net::read_some(client, req, 32768);
    companion_handle_http(app, client, req, app.motion.now_ms);
    net::close(client);
}
