namespace kgame;
import os;
import json;
import std;
import kgpui;

// Pure-K Agent-to-Agent Orchestration Control Plane:
// - Persists parent/worker orchestration trees atomically in `~/.kwrok/orchestrations.json`
// - Spawns child workers in isolated Git worktrees (running setup hooks automatically)
// - Tracks worker completion, gathers final answers + `git diff --stat`, and posts aggregated reports
// - Callable both from UI/Agent Loop (`orchestrate_task` tool) and headless CLI (`kgame --cli orch ...`)

enum OrchPhase { Queued, Running, Completed, Failed, Cancelled }

struct OrchWorker {
    id: i64 = 0,
    run_id: i64 = 0,
    parent_sid: i64 = -1,
    role: Span,
    prompt: Span,
    worktree_id: i64 = -1,
    worktree_path: Span,
    branch: Span,
    session_id: i64 = -1,
    kar_chat_id: Span,
    backend: i64 = 0,
    model: Span,
    phase: OrchPhase = OrchPhase.Queued,
    summary: Span,
    diff_stat: Span,
    started_ms: i64 = 0,
    finished_ms: i64 = 0,
}

struct OrchRun {
    id: i64 = 0,
    project_id: i64 = -1,
    parent_worktree_id: i64 = -1,
    parent_session_id: i64 = -1,
    objective: Span,
    created_ms: i64 = 0,
    completed: bool = false,
}

fn orch_phase_str(p: OrchPhase) -> const u8[:] {
    match p {
        Queued => "queued",
        Running => "running",
        Completed => "completed",
        Failed => "failed",
        Cancelled => "cancelled",
    }
}

fn orch_parse_phase(s: const u8[:]) -> OrchPhase {
    if str_eq(s, "running") { return OrchPhase.Running; }
    if str_eq(s, "completed") { return OrchPhase.Completed; }
    if str_eq(s, "failed") { return OrchPhase.Failed; }
    if str_eq(s, "cancelled") { return OrchPhase.Cancelled; }
    OrchPhase.Queued
}

fn orch_store_path() -> u8[>..] {
    kgame_projects_path_sibling("orchestrations.json")
}

fn save_orchestrations(app: AppState&) -> bool {
    var out: u8[>..] = [];
    out.append("{\"version\":1,\"runs\":[");
    for i in app.orch_runs.len {
        let r = app.orch_runs[i];
        if i > 0 { out.push(','); }
        out.append("{\"id\":"); format(out, r.id);
        out.append(",\"project_id\":"); format(out, r.project_id);
        out.append(",\"parent_worktree_id\":"); format(out, r.parent_worktree_id);
        out.append(",\"parent_session_id\":"); format(out, r.parent_session_id);
        out.append(",\"objective\":"); json::format_string(out, app.txt(r.objective));
        out.append(",\"created_ms\":"); format(out, r.created_ms);
        out.append(",\"completed\":"); json::format_bool(out, r.completed);
        out.push('}');
    }
    out.append("],\"workers\":[");
    for i in app.orch_workers.len {
        let w = app.orch_workers[i];
        if i > 0 { out.push(','); }
        out.append("{\"id\":"); format(out, w.id);
        out.append(",\"run_id\":"); format(out, w.run_id);
        out.append(",\"parent_sid\":"); format(out, w.parent_sid);
        out.append(",\"role\":"); json::format_string(out, app.txt(w.role));
        out.append(",\"prompt\":"); json::format_string(out, app.txt(w.prompt));
        out.append(",\"worktree_id\":"); format(out, w.worktree_id);
        out.append(",\"worktree_path\":"); json::format_string(out, app.txt(w.worktree_path));
        out.append(",\"branch\":"); json::format_string(out, app.txt(w.branch));
        out.append(",\"session_id\":"); format(out, w.session_id);
        out.append(",\"kar_chat_id\":"); json::format_string(out, app.txt(w.kar_chat_id));
        out.append(",\"backend\":"); format(out, w.backend);
        out.append(",\"model\":"); json::format_string(out, app.txt(w.model));
        out.append(",\"phase\":"); json::format_string(out, orch_phase_str(w.phase));
        out.append(",\"summary\":"); json::format_string(out, app.txt(w.summary));
        out.append(",\"diff_stat\":"); json::format_string(out, app.txt(w.diff_stat));
        out.append(",\"started_ms\":"); format(out, w.started_ms);
        out.append(",\"finished_ms\":"); format(out, w.finished_ms);
        out.push('}');
    }
    out.append("]}\n");
    let path = orch_store_path();
    write_file_atomic(path, out) && chmod(path, 384)
}

fn load_orchestrations(app: AppState&) {
    app.orch_runs.clear();
    app.orch_workers.clear();
    let path = orch_store_path();
    if stat_kind(path, false) != 1 || stat_size(path, false) > 4194304 { return; }
    var raw: u8[>..] = [];
    if !read_file(path, raw) || !kgpui::valid_utf8(raw) { return; }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(raw, nodes, decoded);
    if err.len > 0 { return; }

    let runs = json::member(root, "runs");
    if runs {
        var c = runs.first;
        while c && app.orch_runs.len < 64 {
            let id, ok = json::as_i64(json::member(c, "id"));
            if ok && id > 0 {
                let pid, _ = json::as_i64(json::member(c, "project_id"));
                let pwt, _ = json::as_i64(json::member(c, "parent_worktree_id"));
                let psid, _ = json::as_i64(json::member(c, "parent_session_id"));
                let cms, _ = json::as_i64(json::member(c, "created_ms"));
                let done, _ = json::as_bool(json::member(c, "completed"));
                app.orch_runs.push(OrchRun {
                    id: id, project_id: pid, parent_worktree_id: pwt, parent_session_id: psid,
                    objective: app.put_txt(kar_json_field(c, "objective")),
                    created_ms: cms, completed: done,
                });
                if id >= app.next_id { app.next_id = id + 1; }
            }
            c .= c.next;
        }
    }

    let workers = json::member(root, "workers");
    if workers {
        var c = workers.first;
        while c && app.orch_workers.len < 256 {
            let id, ok = json::as_i64(json::member(c, "id"));
            if ok && id > 0 {
                let rid, _ = json::as_i64(json::member(c, "run_id"));
                let psid, _ = json::as_i64(json::member(c, "parent_sid"));
                let wtid, _ = json::as_i64(json::member(c, "worktree_id"));
                let sid, _ = json::as_i64(json::member(c, "session_id"));
                let bk, _ = json::as_i64(json::member(c, "backend"));
                let sm, _ = json::as_i64(json::member(c, "started_ms"));
                let fm, _ = json::as_i64(json::member(c, "finished_ms"));
                var phase = orch_parse_phase(kar_json_field(c, "phase"));
                // A worker that was running before an unclean restart becomes Failed unless its chat completed
                if phase == OrchPhase.Running { phase = OrchPhase.Failed; }
                app.orch_workers.push(OrchWorker {
                    id: id, run_id: rid, parent_sid: psid,
                    role: app.put_txt(kar_json_field(c, "role")),
                    prompt: app.put_txt(kar_json_field(c, "prompt")),
                    worktree_id: wtid,
                    worktree_path: app.put_txt(kar_json_field(c, "worktree_path")),
                    branch: app.put_txt(kar_json_field(c, "branch")),
                    session_id: sid,
                    kar_chat_id: app.put_txt(kar_json_field(c, "kar_chat_id")),
                    backend: bk,
                    model: app.put_txt(kar_json_field(c, "model")),
                    phase: phase,
                    summary: app.put_txt(kar_json_field(c, "summary")),
                    diff_stat: app.put_txt(kar_json_field(c, "diff_stat")),
                    started_ms: sm, finished_ms: fm,
                });
                if id >= app.next_id { app.next_id = id + 1; }
            }
            c .= c.next;
        }
    }
}

fn orch_create_run(app: AppState&, project_id: i64, parent_wt_id: i64, parent_sid: i64,
                   objective: const u8[:], now_ms: i64) -> i64 {
    let rid = alloc_id(app);
    app.orch_runs.push(OrchRun {
        id: rid,
        project_id: project_id,
        parent_worktree_id: parent_wt_id,
        parent_session_id: parent_sid,
        objective: app.put_txt(objective),
        created_ms: now_ms,
        completed: false,
    });
    let _ = save_orchestrations(app);
    rid
}

fn orch_spawn_worker(app: AppState&, run_id: i64, role: const u8[:], prompt: const u8[:],
                     backend: i64, model: const u8[:], now_ms: i64, out_worker_id: i64&) -> bool {
    out_worker_id = -1;
    var ridx: i64 = -1;
    for i in app.orch_runs.len { if app.orch_runs[i].id == run_id { ridx = i; break; } }
    if ridx < 0 { return false; }
    let run = app.orch_runs[ridx];
    let pi = find_project_idx(app, run.project_id);
    if pi < 0 { return false; }

    // A single approved delegation does not grant the worker unrestricted
    // access. Only standalone CLI runs have no parent session.
    let parent=find_session_idx(app,run.parent_session_id);
    if run.parent_session_id>=0 && parent<0 { return false; }
    var permission=PermissionMode.FullAccess;
    var mode=DraftMode.Normal;
    if parent>=0 {
        let s=app.sessions[parent];
        if s.worktree_id!=run.parent_worktree_id { return false; }
        let li=agent_loop_idx(app,s.id);
        let policy=if li>=0 { app.agent_loops[li].policy } else { turn_policy(s) };
        permission=turn_permission(policy,s);
        if permission==PermissionMode.PlanOnly { return false; }
        mode=policy.mode;
    }
    let parent_wi=find_worktree_idx(app,run.parent_worktree_id);
    if parent_wi<0 || app.worktrees[parent_wi].project_id!=run.project_id { return false; }
    let parent_path=str(app.txt(app.worktrees[parent_wi].path));
    if parent_path.len==0 { return false; }

    let wid = alloc_id(app);
    let eff_role = if role.len > 0 { role } else { "worker" };
    if role=="explore" || role=="Explore" {
        permission=PermissionMode.PlanOnly;
        mode=DraftMode.Ask;
    }
    let slug = str("orch-", run_id, "-", wid);
    var wt_id = run.parent_worktree_id;
    var wt_path: u8[>..] = [];
    var wt_branch: u8[>..] = [];
    if app.projects[pi].is_git {
        var tmp_sid: i64 = -1;
        var tmp_dir: u8[>..] = [];
        var tmp_br: u8[>..] = [];
        // Supply the worker session below, without activating an extra full-access chat.
        let created = git_create_worktree_core(app, pi, slug, "", backend, CreateFromTab.Name, now_ms, tmp_sid, tmp_dir, tmp_br, parent_path);
        if created <= 0 { return false; }
        wt_id = created;
    }
    let wi = find_worktree_idx(app, wt_id);
    if wi >= 0 {
        wt_path.append(app.txt(app.worktrees[wi].path));
        wt_branch.append(app.txt(app.worktrees[wi].branch));
    }

    let eff_model = if model.len > 0 { str(model) } else { str(backend_default_model(backend)) };
    let sid = alloc_id(app);
    let title = str("[", eff_role, "] ", prompt[..utf8_limit(prompt, 42)]);
    app.sessions.push(SessionInfo {
        id: sid,
        worktree_id: wt_id,
        provider: backend_to_provider(backend),
        model: app.put_txt(eff_model),
        title: app.put_txt(title),
        age: app.put_txt("now"),
        status: AgentStatus.Idle,
        permission: permission,
        draft_mode: mode,
        task_group: run_id,
        custom_title: true,
        ..
    });
    let sidx = app.sessions.len - 1;
    let cid = ensure_session_kar_chat(app, sidx, wt_path);

    var phase = OrchPhase.Queued;
    if prompt.len > 0 && backend_is_ready(app, backend) {
        let user_mid = alloc_id(app);
        app.messages.push(ChatMsg {
            id: user_mid, session_id: sid, kar_turn: 0, kind: MsgKind.UserPrompt,
            provider: backend_to_provider(backend), title: arena_empty(),
            body: app.put_txt(prompt), meta: app.put_txt(eff_role), timestamp: app.put_txt("now"), expanded: true, ..
        });
        if run_turn_direct(app, sid, prompt, wt_path, now_ms, user_mid, [], "") {
            phase = OrchPhase.Running;
        } else {
            phase = OrchPhase.Failed;
        }
    }

    if phase==OrchPhase.Queued { app.sessions[sidx].draft=app.put_txt(prompt); }
    app.orch_workers.push(OrchWorker {
        id: wid,
        run_id: run_id,
        parent_sid: run.parent_session_id,
        role: app.put_txt(eff_role),
        prompt: app.put_txt(prompt),
        worktree_id: wt_id,
        worktree_path: app.put_txt(wt_path),
        branch: app.put_txt(wt_branch),
        session_id: sid,
        kar_chat_id: app.put_txt(cid),
        backend: backend,
        model: app.put_txt(eff_model),
        phase: phase,
        started_ms: now_ms,
        ..
    });
    app.orch_runs[ridx].completed = false;
    let _ = save_orchestrations(app);
    out_worker_id = wid;
    true
}

fn orch_sync_workers(app: AppState&, now_ms: i64) -> bool {
    var changed = false;
    for i in app.orch_workers.len {
        let phase=app.orch_workers[i].phase;
        if phase!=OrchPhase.Running && phase!=OrchPhase.Queued { continue; }
        let sid = app.orch_workers[i].session_id;
        let si = find_session_idx(app, sid);
        // An offline worker waits for an explicit first send in its chat.
        if phase==OrchPhase.Queued {
            if si<0 || (!app.sessions[si].task_finished && !session_running(app,sid)) { continue; }
            app.orch_workers[i].phase=OrchPhase.Running;
            changed=true;
        }
        // The delegated turn owns the outcome, even if the user has already
        // sent a follow-up in this worker's chat before the next poll.
        let finished = si >= 0 && app.sessions[si].task_finished;
        if !finished && session_running(app, sid) { continue; }
        let status = if finished { app.sessions[si].task_status }
            else if si >= 0 { app.sessions[si].status } else { AgentStatus.Error };
        app.orch_workers[i].phase = if status == AgentStatus.Idle { OrchPhase.Cancelled }
            else if status == AgentStatus.Ready { OrchPhase.Completed } else { OrchPhase.Failed };
        app.orch_workers[i].finished_ms = now_ms;
        // Collect last assistant message as summary
        var last_ans: u8[>..] = [];
        var mi = app.messages.len;
        while mi > 0 {
            mi--;
            if app.messages[mi].session_id == sid && app.messages[mi].kind == MsgKind.AssistantText &&
               (!finished || app.messages[mi].kar_turn == 1) {
                let b = app.txt(app.messages[mi].body);
                last_ans.append(b[..utf8_limit(b, 1600)]);
                break;
            }
        }
        app.orch_workers[i].summary = app.put_txt(last_ans);
        // Collect git diff --stat in worker worktree
        let wpath = app.txt(app.orch_workers[i].worktree_path);
        if is_dir(wpath) {
            var o: u8[>..] = [];
            var e: u8[>..] = [];
            if run_cmd_sync(["/usr/bin/git", "status", "-sb"], wpath, o, e, 2000) == 0 {
                app.orch_workers[i].diff_stat = app.put_txt(trim_slice(o));
            }
        }
        changed = true;
    }

    // Check if any run has all workers settled
    for ri in app.orch_runs.len {
        if app.orch_runs[ri].completed { continue; }
        let rid = app.orch_runs[ri].id;
        var total: i64 = 0;
        var active: i64 = 0;
        for w in app.orch_workers {
            if w.run_id != rid { continue; }
            total++;
            if w.phase == OrchPhase.Running || w.phase == OrchPhase.Queued { active++; }
        }
        if total > 0 && active == 0 {
            app.orch_runs[ri].completed = true;
            var rep: u8[>..] = [];
            orch_collect_report(app, rid, rep);
            let psid = app.orch_runs[ri].parent_session_id;
            if psid >= 0 && find_session_idx(app, psid) >= 0 {
                app.messages.push(ChatMsg {
                    id: alloc_id(app), session_id: psid, kar_turn: 0, kind: MsgKind.SystemNote,
                    provider: ProviderKind.Shell,
                    title: app.put_txt(tr(app.zh_locale, "编排子任务汇总", "Orchestration summary")),
                    body: app.put_txt(rep), meta: app.put_txt(str("orch #", rid)),
                    timestamp: app.put_txt("now"), expanded: true, ..
                });
            }
            notify_attention(app, tr(app.zh_locale, "并行编排任务已结束", "Orchestration run ended"),
                app.txt(app.orch_runs[ri].objective), now_ms);
            changed = true;
        }
    }
    if changed { let _ = save_orchestrations(app); }
    changed
}

fn orch_cancel_run(app: AppState&, run_id: i64, now_ms: i64) -> bool {
    var found = false;
    for i in app.orch_workers.len {
        if app.orch_workers[i].run_id != run_id { continue; }
        found = true;
        if app.orch_workers[i].phase == OrchPhase.Running || app.orch_workers[i].phase == OrchPhase.Queued {
            stop_live_ai_stream(app, app.orch_workers[i].session_id, now_ms);
            agent_loop_clear(app, app.orch_workers[i].session_id);
            app.orch_workers[i].phase = OrchPhase.Cancelled;
            app.orch_workers[i].finished_ms = now_ms;
        }
    }
    for ri in app.orch_runs.len {
        if app.orch_runs[ri].id == run_id { app.orch_runs[ri].completed = true; found = true; }
    }
    if found { let _ = save_orchestrations(app); }
    found
}

fn orch_collect_report(app: AppState&, run_id: i64, out: u8[>..]&) {
    out.clear();
    for r in app.orch_runs {
        if r.id != run_id { continue; }
        out.append(str("### Orchestration Run #", r.id, ": ", app.txt(r.objective), "\n"));
        for w in app.orch_workers {
            if w.run_id != run_id { continue; }
            out.append(str("- **Worker #", w.id, " [", app.txt(w.role), "]** (", orch_phase_str(w.phase), ") ",
                backend_name(w.backend), " · `", app.txt(w.model), "` branch=`", app.txt(w.branch), "`\n"));
            if w.diff_stat.len > 0 { out.append(str("  Git: `", app.txt(w.diff_stat), "`\n")); }
            if w.summary.len > 0 {
                let s = app.txt(w.summary);
                out.append("  Summary: "); out.append(s[..utf8_limit(s, 320)]); out.push('\n');
            }
        }
        return;
    }
}

fn orch_format_json(app: AppState&, run_id: i64, out: u8[>..]&) {
    out.clear();
    out.append("{\"runs\":[");
    var first_r = true;
    for r in app.orch_runs {
        if run_id > 0 && r.id != run_id { continue; }
        if !first_r { out.push(','); }
        first_r = false;
        out.append("{\"id\":"); format(out, r.id);
        out.append(",\"objective\":"); json::format_string(out, app.txt(r.objective));
        out.append(",\"completed\":"); json::format_bool(out, r.completed);
        out.append(",\"workers\":[");
        var first_w = true;
        for w in app.orch_workers {
            if w.run_id != r.id { continue; }
            if !first_w { out.push(','); }
            first_w = false;
            out.append("{\"id\":"); format(out, w.id);
            out.append(",\"role\":"); json::format_string(out, app.txt(w.role));
            out.append(",\"backend\":"); format(out, w.backend);
            out.append(",\"provider\":"); json::format_string(out, backend_name(w.backend));
            out.append(",\"model\":"); json::format_string(out, app.txt(w.model));
            out.append(",\"branch\":"); json::format_string(out, app.txt(w.branch));
            out.append(",\"worktree_path\":"); json::format_string(out, app.txt(w.worktree_path));
            out.append(",\"kar_chat_id\":"); json::format_string(out, app.txt(w.kar_chat_id));
            out.append(",\"phase\":"); json::format_string(out, orch_phase_str(w.phase));
            out.append(",\"diff_stat\":"); json::format_string(out, app.txt(w.diff_stat));
            out.append(",\"summary\":"); json::format_string(out, app.txt(w.summary));
            out.push('}');
        }
        out.append("]}");
    }
    out.append("]}\n");
}

// Only explicit user commands parse routing flags. An agent's tool arguments
// are task text and cannot switch the worker to another provider.
fn orch_worker_option(app:AppState&,choice:ModelRef&,flag:const u8[:],value:const u8[:]) -> bool {
    if flag=="--backend" && choice.backend<0 {
        for b in 0..BACKEND_COUNT {
            if value==str(b) || (provider_login_backend(b) && value==provider_cli_name(b)) {
                choice.backend=b;
                return true;
            }
        }
    } else if flag=="--model" && choice.id.len==0 && model_id_ok(value) {
        choice.id=app.put_txt(value);
        return true;
    }
    false
}

fn orch_worker_model(app:AppState&,requested:ModelRef,fallback:i64) -> ModelRef {
    let backend=if requested.backend>=0 { requested.backend } else { fallback };
    if !model_configured(app,backend) { return ModelRef {..}; }
    let model=if requested.id.len>0 { requested.id } else { app.put_txt(str(configured_model(app,backend))) };
    let choice=ModelRef {backend,model};
    if settings_ref_slot(app,choice)<0 || !usable_model_id(app,backend,app.txt(model)) { return ModelRef {..}; }
    choice
}

// Return the byte offset of the task. Preserve the rest of the text exactly,
// including line breaks, and leave unqualified offline delegations queueable.
fn orch_slash_task(app:AppState&,sid:i64,arg:const u8[:],choice:ModelRef&) -> i64 {
    var pos=0;
    while str_starts_with(arg[pos..],"--") {
        let start=pos;
        while pos<arg.len && arg[pos]>32 { pos++; }
        let flag=arg[start..pos];
        while pos<arg.len && arg[pos]<=32 { pos++; }
        if flag=="--" { break; }
        let at=pos;
        while pos<arg.len && arg[pos]>32 { pos++; }
        if !orch_worker_option(app,choice,flag,arg[at..pos]) { return -1; }
        while pos<arg.len && arg[pos]<=32 { pos++; }
    }
    if pos>=arg.len { return -1; }
    if choice.backend>=0 || choice.id.len>0 {
        choice=orch_worker_model(app,choice,chat_backend(app,sid));
        if choice.backend<0 { return -1; }
    }
    pos
}

// Agent Loop bridge for `orchestrate_task` tool call
fn orch_agent_tool_spawn(app: AppState&, parent_sid: i64, cwd_path: const u8[:],
                         prompt: const u8[:], role: const u8[:], now_ms: i64, out: u8[>..]&,
                         choice:ModelRef=ModelRef {..}) -> bool {
    out.clear();
    if trim_slice(prompt).len == 0 { out.append("error: empty prompt"); return false; }
    let si = find_session_idx(app, parent_sid);
    if si<0 || local_permission(app.sessions[si])==PermissionMode.PlanOnly {
        out.append("error: a writable parent session is required");
        return false;
    }
    let wt_id = app.sessions[si].worktree_id;
    let wi = find_worktree_idx(app, wt_id);
    if wi < 0 { out.append("error: active worktree not found"); return false; }
    let proj_id = app.worktrees[wi].project_id;

    // Reuse an open run for parent_sid or create one
    var run_id: i64 = -1;
    for r in app.orch_runs {
        if r.parent_session_id == parent_sid && !r.completed { run_id = r.id; break; }
    }
    if run_id < 0 {
        run_id = orch_create_run(app, proj_id, wt_id, parent_sid, prompt[..utf8_limit(prompt, 120)], now_ms);
    }
    let explore=(role=="explore" || role=="Explore") && app.model_prefs.explore.backend>=0;
    if explore && settings_explore_slot(app)<0 {
        out.append("error: the configured Explore model is unavailable");
        return false;
    }
    let bk = if choice.backend>=0 { choice.backend } else if explore { app.model_prefs.explore.backend } else { chat_backend(app, parent_sid) };
    let model = if choice.backend>=0 { str(app.txt(choice.id)) } else if explore { str(app.txt(app.model_prefs.explore.id)) } else { str(menu_model(app, parent_sid, bk)) };
    var wid: i64 = -1;
    if !orch_spawn_worker(app, run_id, role, prompt, bk, model, now_ms, wid) {
        out.append("error: failed to spawn orchestrated worker");
        return false;
    }
    let phase=app.orch_workers[app.orch_workers.len-1].phase;
    let status=if phase==OrchPhase.Running { "spawned" } else { orch_phase_str(phase) };
    out.append(str("{\"run_id\":", run_id, ",\"worker_id\":", wid, ",\"status\":\"",status,"\"}"));
    phase==OrchPhase.Running
}
