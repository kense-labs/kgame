namespace kwrok;
import dictionary;
import std;

// One desktop event loop, like ed_search. Keep only ephemeral activity metadata:
// SessionInfo.age is a turn count, TabItem.visited an ordinal, and a running
// PTY may just be sitting at its prompt. None of those is a wall-clock age.
struct JumpActivity {
    at:i64= -1,
    revision:i64= -1,
    status:AgentStatus=AgentStatus.Idle,
    unread:bool=false,
}
var jump_activity=dictionary<i64,JumpActivity> {..};
struct JumpObservation {
    now:i64= -1, tree:i64= -1, tab:i64= -1, visit:i64= -1,
    streams:i64=0, messages:i64= -1, sessions:i64= -1,
}
var jump_last=JumpObservation {..};

fn jump_record(action:i64) -> JumpActivity {
    let old=jump_activity.get(action);
    if old { old } else { JumpActivity {..} }
}
fn jump_note(action:i64,now:i64) {
    var m=jump_record(action);
    m.at=now;
    let _=jump_activity.insert(action,m);
}

// Call after polling streams and before clearing new_output. Loading an old
// session, restoring a layout, and opening the picker are not activity.
fn jump_observe(app:AppState&,now:i64) {
    if now<jump_last.now || app.visit_order<jump_last.visit {
        jump_activity.clear();
        jump_last=JumpObservation {..};
    }
    let tree=app.active_worktree_id;
    let tid=active_tab_id_for_group(app,app.focused_group);
    let visible=app.top_view==TopView.Workspace && !app.floating_terminal_open && !app.palette_open && app.window_focused;
    if visible && tree>0 {
        if tree!=jump_last.tree { jump_note(ACT_SELECT_WT_BASE+tree,now); }
        if tid>0 && (tid!=jump_last.tab || app.visit_order!=jump_last.visit) {
            let i=find_tab_idx(app,tid);
            if i>=0 && app.tabs[i].worktree_id==tree {
                jump_note(ACT_SELECT_TAB_BASE+tid,now);
                if app.tabs[i].kind==PaneKind.Chat { jump_note(ACT_SELECT_SESS_BASE+app.tabs[i].session_id,now); }
            }
        }
        jump_last.tree=tree;
        jump_last.tab=tid;
    }
    if app.streams.len>0 || jump_last.streams>0 || app.sessions.len!=jump_last.sessions || app.messages.len!=jump_last.messages {
        for s in app.sessions {
            let action=ACT_SELECT_SESS_BASE+s.id;
            var m=jump_record(action);
            if s.new_output || (m.revision>=0 && (s.status!=m.status || s.kar_turns!=m.revision)) { m.at=now; }
            if s.new_output || m.revision!=s.kar_turns || s.status!=m.status {
                m.revision=s.kar_turns;
                m.status=s.status;
                let _=jump_activity.insert(action,m);
            }
        }
    }
    for p in app.terminals {
        if p.key<=0 { continue; } // Floating drawers aren't tabs.
        let action=ACT_SELECT_SHELL+p.key;
        var m=jump_record(action);
        if m.revision==p.revision && !m.unread { continue; }
        let seen=visible && p.worktree_id==tree && selected_shell(app,tid)==p.key;
        if m.revision==p.revision && !seen { continue; }
        if m.revision>=0 && m.revision!=p.revision && (p.count>0 || p.used>0) {
            m.at=now;
            m.unread=true;
        }
        if seen { m.unread=false; }
        m.revision=p.revision;
        let _=jump_activity.insert(action,m);
    }
    jump_last.now=now;
    jump_last.visit=app.visit_order;
    jump_last.streams=app.streams.len;
    jump_last.sessions=app.sessions.len;
    jump_last.messages=app.messages.len;
}

enum JumpBadge { Idle, Done, Unread, Busy, Question, Failed }
fn jump_chat_badge(app:AppState&,s:SessionInfo) -> JumpBadge {
    if s.status==AgentStatus.NeedsYou { return JumpBadge.Question; }
    if s.status==AgentStatus.Error { return JumpBadge.Failed; }
    if s.status==AgentStatus.Working || session_running(app,s.id) { return JumpBadge.Busy; }
    if s.unread || s.new_output { return JumpBadge.Unread; }
    if s.status==AgentStatus.Ready && (s.worked_secs>0 || s.task_finished || s.kar_turns>0) { return JumpBadge.Done; }
    JumpBadge.Idle
}
fn jump_terminal_badge(app:AppState&,t:TabItem) -> JumpBadge {
    if t.status==AgentStatus.NeedsYou { return JumpBadge.Question; }
    let key=selected_shell(app,t.id);
    let i=terminal_index(app,key);
    if t.status==AgentStatus.Error || (i>=0 && app.terminals[i].attempted && !app.terminals[i].running) { return JumpBadge.Failed; }
    if t.status==AgentStatus.Working { return JumpBadge.Busy; }
    if jump_record(ACT_SELECT_SHELL+key).unread { return JumpBadge.Unread; }
    JumpBadge.Idle
}
fn jump_badge(app:AppState&,action:i64) -> JumpBadge {
    var sid= -1;
    if action>=ACT_SELECT_TAB_BASE && action<ACT_CLOSE_TAB_BASE {
        let i=find_tab_idx(app,action-ACT_SELECT_TAB_BASE);
        if i>=0 {
            let t=app.tabs[i];
            if t.kind==PaneKind.Terminal { return jump_terminal_badge(app,t); }
            if t.kind==PaneKind.Chat { sid=t.session_id; }
        }
    } else if action>=ACT_SELECT_SESS_BASE && action<ACT_SELECT_TAB_BASE { sid=action-ACT_SELECT_SESS_BASE; }
    if sid>0 {
        let i=find_session_idx(app,sid);
        if i>=0 { return jump_chat_badge(app,app.sessions[i]); }
    }
    JumpBadge.Idle
}
fn jump_priority(b:JumpBadge) -> i64 {
    match b {
        Question => 5, Failed => 4, Unread => 3, Busy => 2, Done => 1, Idle => 0,
    }
}
