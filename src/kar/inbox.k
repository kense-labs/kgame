namespace kgame;
import os;
import std;
import kgpui;

// Pure-K Unified Attention Inbox & Native macOS Notification Dispatcher:
// - Aggregates NeedsYou approvals, Error sessions, unread completed chats, and failed automations
//   across all loaded projects and worktrees, ranked by urgency.
// - Dispatches rate-limited native macOS notifications when the window is unfocused (safely no-op in headless tests).

enum InboxKind { Approval, Error, UnreadDone, AutomationFail }

struct InboxItem {
    kind: InboxKind = InboxKind.UnreadDone,
    priority: i64 = 0, // higher = more urgent (100=Approval, 80=Error, 60=AutoFail, 40=Unread)
    project_id: i64 = -1,
    worktree_id: i64 = -1,
    session_id: i64 = -1,
    msg_id: i64 = -1,
    title: Span,
    detail: Span,
}

var last_notify_ms: i64 = -60000;

fn collect_attention_inbox(app: AppState&, out: InboxItem[>..<]&) {
    out.clear();
    // 1. Pending ToolApproval cards (highest urgency)
    for m in app.messages {
        if m.kind != MsgKind.ToolApproval || m.approval_state != 0 { continue; }
        let si = find_session_idx(app, m.session_id);
        if si < 0 || app.sessions[si].archived { continue; }
        let wi = find_worktree_idx(app, app.sessions[si].worktree_id);
        if wi < 0 { continue; }
        out.push(InboxItem {
            kind: InboxKind.Approval,
            priority: 100,
            project_id: app.worktrees[wi].project_id,
            worktree_id: app.worktrees[wi].id,
            session_id: m.session_id,
            msg_id: m.id,
            title: app.sessions[si].title,
            detail: m.body,
        });
    }

    // 2. Errored or Unread Completed sessions
    for s in app.sessions {
        if s.archived { continue; }
        let wi = find_worktree_idx(app, s.worktree_id);
        if wi < 0 { continue; }
        var has_approval = false;
        for item in out { if item.session_id == s.id { has_approval = true; break; } }
        if has_approval { continue; }

        if s.status == AgentStatus.Error {
            out.push(InboxItem {
                kind: InboxKind.Error,
                priority: 80,
                project_id: app.worktrees[wi].project_id,
                worktree_id: app.worktrees[wi].id,
                session_id: s.id,
                msg_id: -1,
                title: s.title,
                detail: app.worktrees[wi].branch,
            });
        } else if s.unread || s.status == AgentStatus.NeedsYou {
            out.push(InboxItem {
                kind: if s.status == AgentStatus.NeedsYou { InboxKind.Approval } else { InboxKind.UnreadDone },
                priority: if s.status == AgentStatus.NeedsYou { 90 } else { 40 },
                project_id: app.worktrees[wi].project_id,
                worktree_id: app.worktrees[wi].id,
                session_id: s.id,
                msg_id: -1,
                title: s.title,
                detail: app.worktrees[wi].branch,
            });
        }
    }

    // 3. Recent failed automations
    for r in app.flow_runs {
        if !r.pending && !r.ok {
            out.push(InboxItem {
                kind: InboxKind.AutomationFail,
                priority: 60,
                project_id: -1,
                worktree_id: -1,
                session_id: r.sid,
                msg_id: -1,
                title: r.name,
                detail: r.detail,
            });
        }
    }

    // Stable insertion sort by priority descending
    for i in 1..out.len {
        let cur = out[i];
        var j = i;
        while j > 0 && out[j - 1].priority < cur.priority {
            out[j] = out[j - 1];
            j--;
        }
        out[j] = cur;
    }
}

fn attention_inbox_count(app: AppState&) -> i64 {
    var items: InboxItem[>..<] = [];
    collect_attention_inbox(app, items);
    items.len
}

fn inbox_jump_to(app: AppState&, session_id: i64, now_ms: i64) -> bool {
    let si = find_session_idx(app, session_id);
    if si < 0 { return false; }
    let wt_id = app.sessions[si].worktree_id;
    if wt_id != app.active_worktree_id {
        switch_active_worktree(app, wt_id, now_ms, true);
        if app.active_worktree_id!=wt_id { return false; }
    }
    app.top_view = TopView.Workspace;
    app.sessions[si].unread = false;
    let tid = ensure_pane_tab(app, app.focused_group, PaneKind.Chat, app.txt(app.sessions[si].title),
                              app.sessions[si].provider, session_id, -1);
    let _ = select_tab(app, tid, now_ms);
    true
}

fn osascript_escape(s: const u8[:], out: u8[>..]&) {
    for c in s {
        if c == '"' || c == '\\' { out.push('\\'); out.push(c); }
        else if c >= 32 && c != 127 { out.push(c); }
        else { out.push(' '); }
    }
}

// Fire a native macOS Notification Center alert when notifications are enabled and window is unfocused.
fn notify_attention(app: AppState&, title: const u8[:], body: const u8[:], now_ms: i64) {
    if !app.notifications_enabled || !app.native_titlebar_active || app.window_focused { return; }
    if now_ms - last_notify_ms < 2500 { return; }
    last_notify_ms = now_ms;
    var script: u8[>..] = [];
    script.append("display notification \"");
    osascript_escape(body[..min(body.len, 160)], script);
    script.append("\" with title \"kgame · ");
    osascript_escape(title[..min(title.len, 80)], script);
    script.push('"');
    var argv: u8[>..] = [];
    argv_push(argv, "/usr/bin/osascript");
    argv_push(argv, "-e");
    argv_push(argv, script);
    argv_finish(argv);
    let pid = proc_spawn_ex(argv, "", "", true, "", false, false);
    if pid >= 0 { proc_close(pid); }
}
