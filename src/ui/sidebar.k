namespace kgame;
import kgpui;
import std;
import os;
import math;

// Pure Grok (Molten / Glass) Left Sidebar (`248px` default, `210..400px`):
// Pixel-matched to local Grok (`grok-local.png`):
//   - 44px Header: Traffic lights inset | [Hide Sidebar] [Search] | spacer | [Back] [Forward]
//   - Primary Nav: New Chat / Task board / Automations (robot) / Customize (extensions)
//   - Projects: `项目` header + `+ 新建项目` + clean project/worktree rows (ZERO Orca 3-icon toolbar!)
//   - Chats: `聊天` header + single right `[folder-plus]` Open Workspace button + clean chat rows
//   - 52px Footer: [Avatar + Account Name] left | ONLY [funnel-simple] Customize Sidebar right (ZERO Tasks/Crosshair!)

let SIDEBAR_WORKTREE_NODE: i64 = 76000000;
let SIDEBAR_TOOLS: i64 = 88000100;
let SIDEBAR_ROOT: i64 = 9634;
let SIDEBAR_PROJECT_NODE: i64 = 77000000;
let SIDEBAR_SESSION_NODE: i64 = 78000000;

fn sidebar_icon(ui: kgpui::Elements&, parent: i64, icon: i64, ink: kgpui::Rgba, size: f32 = 14) {
    let _ = ui.container(parent, kgpui::div(uid()).w(20).h(20).flex_shrink_0().items_center().justify_center()) { u, slot =>
        let _ = el_icon(u, slot, icon, size, ink);
    };
}

fn sidebar_row(id: i64, th: Theme, selected: bool = false) -> kgpui::Element {
    kgpui::div(id).flex_row().items_center().w_full().min_w(0).h(32).px(8).gap(8)
        .flex_shrink_0().rounded(8).bg(if selected { th.bg_active } else { rgba(0, 0, 0, 0) })
        .hover(if selected { th.bg_active_hover } else { th.bg_hover }).pressed(th.bg_active)
}

fn sidebar_project(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, proj: ProjectInfo) {
    var single = -1;
    var count = 0;
    for wi in app.worktrees.len {
        if app.worktrees[wi].project_id == proj.id { single = wi; count++; }
    }
    let merged = count == 1;
    let id = if merged { SIDEBAR_WORKTREE_NODE + app.worktrees[single].id } else { SIDEBAR_PROJECT_NODE + proj.id };
    let action = if merged { ACT_SELECT_WT_BASE + app.worktrees[single].id } else { ACT_TOGGLE_PROJ_BASE + proj.id };
    let name = app.txt(proj.name);
    let selected = merged && app.worktrees[single].id == app.active_worktree_id && app.top_view == TopView.Workspace &&
        model_owner(app) < 0 && !app.palette_open && !app.create_modal_open && !app.floating_terminal_open;
    let _ = ui.container(parent, sidebar_row(id, th, selected).on_click(action), str("Project: ", name)) { u, row =>
        sidebar_icon(u, row, ICON_FOLDER, if selected { th.ink_primary } else { th.ink_muted }, 14);
        let _ = el_label_grow(u, row, name, 14, if selected { th.ink_primary } else { th.ink_secondary }, 418);
        if !merged {
            let _ = el_icon(u, row, if proj.collapsed { ICON_CHEVRON_RIGHT } else { ICON_CHEVRON_DOWN }, 12, th.ink_muted);
        } else if app.worktrees[single].branch.len > 0 {
            let _ = u.aria_description(row, app.txt(app.worktrees[single].branch));
        }
    };
    if merged || proj.collapsed { return; }
    for wt in app.worktrees {
        if wt.project_id != proj.id { continue; }
        let active = app.top_view == TopView.Workspace && app.active_worktree_id == wt.id;
        let branch = app.txt(wt.branch);
        let title = if wt.is_primary && branch.len > 0 { branch } else { app.txt(wt.name) };
        let _ = ui.container(parent, sidebar_row(SIDEBAR_WORKTREE_NODE + wt.id, th, active).pl(24)
            .on_click(ACT_SELECT_WT_BASE + wt.id), str("Worktree: ", app.txt(wt.name))) { u, row =>
            sidebar_icon(u, row, ICON_BRANCH, if active { th.ink_primary } else { th.ink_muted }, 13);
            let _ = el_label_grow(u, row, title, 14, if active { th.ink_primary } else { th.ink_secondary }, 418);
            if active { let _ = el_icon(u, row, ICON_CHECK, 12, th.ink_muted); }
        };
    }
}

let SB_GROUP_RECENT:i64=0;
let SB_GROUP_REPO:i64=1;
let SB_GROUP_WORKSPACE:i64=2;
// ID 3 was the old flat list.
let SB_GROUP_STATUS:i64=4;
let SB_GROUP_ENV:i64=5;
let SB_GROUP_SOURCE:i64=6;
let SB_DETAIL_ENV:i64=1;
let SB_DETAIL_PR:i64=2;
let SB_DETAIL_WORKSPACE:i64=4;
let SB_DETAIL_BRANCH:i64=8;
let SB_DETAIL_MACHINE:i64=16;
let SB_DETAIL_SOURCE:i64=32;

// The same live state drives the filter, group heading and sort order.
fn sidebar_status(app:AppState&,s:SessionInfo) -> i64 {
    let badge=jump_chat_badge(app,s);
    if badge==JumpBadge.Question { return 0; }
    if badge==JumpBadge.Failed { return 1; }
    if badge==JumpBadge.Unread { return 2; }
    if badge==JumpBadge.Busy { return 3; }
    if badge==JumpBadge.Idle || chat_has_draft(app,s) { 4 } else { 5 }
}
fn sidebar_status_label(zh:bool,i:i64) -> const u8[:] {
    let labels=[tr(zh,"需要关注","Needs attention"),tr(zh,"出错","Failed"),tr(zh,"未读","Unread"),
        tr(zh,"运行中","Running"),tr(zh,"草稿","Draft"),tr(zh,"已完成","Completed")];
    labels[i]
}
fn sidebar_status_mask(app:AppState&) -> i64 {
    // Translate the original mutually exclusive filters on first edit.
    let legacy=app.sidebar_chat_filter;
    if legacy==2 { return 13; } // Needs attention, unread or running.
    if legacy>=4 && legacy<=7 {
        let single=[4,8,1,2];
        return single[legacy-4];
    }
    app.sidebar_statuses
}
fn sidebar_source_label(zh:bool,i:i64) -> const u8[:] {
    let labels=[tr(zh,"全部来源","All sources"),tr(zh,"自动化","Automation"),
        tr(zh,"多任务","Multitask"),tr(zh,"其他聊天","Other chats")];
    labels[i]
}
fn sidebar_env_label(zh:bool,i:i64) -> const u8[:] {
    let labels=[tr(zh,"全部工作树","All worktrees"),tr(zh,"仅当前工作树","Current worktree"),
        tr(zh,"主工作树","Primary worktrees"),tr(zh,"关联工作树","Linked worktrees")];
    labels[i]
}
struct SidebarEntry { index:i64, bucket:i64, activity:i64, group_id:i64, priority:i64 }
fn sidebar_filtered(app:AppState&) -> bool {
    app.sidebar_chat_filter!=0 || app.sidebar_statuses!=63 || app.sidebar_pull_filter!=0 ||
        app.sidebar_environment!=0 || app.sidebar_source!=0
}
fn sidebar_environment_filter(app:AppState&) -> i64 {
    if app.sidebar_chat_filter==1 { 1 } else { app.sidebar_environment }
}
fn sidebar_local_pr(branch:const u8[:]) -> bool {
    // tree_names creates review/pr-<number> from a local refs/pull ref.
    // Branch names tell us nothing about review status on GitHub.
    let prefix="review/pr-";
    if !str_starts_with(branch,prefix) || branch.len<=prefix.len || branch.len>prefix.len+10 || branch[prefix.len]=='0' { return false; }
    for b in branch[prefix.len..] { if b<'0' || b>'9' { return false; } }
    true
}
fn sidebar_chat_source(app:AppState&,s:SessionInfo) -> i64 {
    if s.task_group>=0 { return 2; }
    if s.kar_chat_id.len>0 {
        for r in app.flow_runs {
            if r.chat.len>0 && app.txt(r.chat)==app.txt(s.kar_chat_id) { return 1; }
        }
    }
    3
}
fn sidebar_matches(app:AppState&,s:SessionInfo,wi:i64) -> bool {
    let status=app.sidebar_chat_filter;
    if s.archived!=(status==3) { return false; }
    if app.sidebar_statuses!=63 && (app.sidebar_statuses & (1<<sidebar_status(app,s)))==0 { return false; }
    if status==2 && !s.unread && s.status!=AgentStatus.NeedsYou && jump_chat_badge(app,s)!=JumpBadge.Busy { return false; }
    if (status==4 && !s.unread) || (status==5 && jump_chat_badge(app,s)!=JumpBadge.Busy) ||
       (status==6 && s.status!=AgentStatus.NeedsYou) || (status==7 && s.status!=AgentStatus.Error) { return false; }
    let env=sidebar_environment_filter(app);
    if (env==1 && s.worktree_id!=app.active_worktree_id) ||
       (env==2 && !app.worktrees[wi].is_primary) || (env==3 && app.worktrees[wi].is_primary) { return false; }
    if app.sidebar_pull_filter!=0 && sidebar_local_pr(app.txt(app.worktrees[wi].branch))!=(app.sidebar_pull_filter==1) { return false; }
    app.sidebar_source==0 || sidebar_chat_source(app,s)==app.sidebar_source
}
// Selection affects the highlight only. An existing empty chat must keep
// its place when opened, including before its first prompt is sent.
fn sidebar_entries(app:AppState&,current:i64,rows:SidebarEntry[>..<]&) -> bool {
    rows.clear();
    var current_listed=false;
    let grouping=app.sidebar_group;
    let recent=grouping==SB_GROUP_RECENT;
    let now=time_ns()/1000000000;
    let today=if recent { sidebar_midnight(now,0) } else { 0 };
    let yesterday=if recent { sidebar_midnight(now,1) } else { 0 };
    let week=if recent { sidebar_midnight(now,6) } else { 0 };
    for i in app.sessions.len {
        let s=app.sessions[i];
        let wi=find_worktree_idx(app,s.worktree_id);
        if wi<0 || !sidebar_matches(app,s,wi) { continue; }
        // A fresh workspace creates a single starter session automatically.
        if app.sessions.len==1 && app.messages.len==0 && s.kar_turns==0 && s.listing_revision==0 &&
           !s.custom_title && !s.pinned && !s.archived && !s.unread && s.status==AgentStatus.Ready &&
           jump_chat_badge(app,s)!=JumpBadge.Busy && attachment_count(app,s.id)==0 &&
           app.txt(s.title)==str(path_basename(app.txt(app.worktrees[wi].path)), " session") {
            let draft=if s.id==app.composer_session { ed_composer.text.len>0 } else { s.draft.len>0 };
            if !draft { continue; }
        }
        if s.id==current { current_listed=true; }
        let bucket=if s.pinned { 0 } else if recent && s.worktree_id!=app.active_worktree_id { 2 } else { 1 };
        let status=if app.sidebar_sort_status || grouping==SB_GROUP_STATUS { sidebar_status(app,s) } else { 0 };
        // Keep date sections contiguous even when sorting by status within each one.
        let activity=s.last_activity_s;
        let group_id=if bucket!=1 { 0 }
            else if grouping==SB_GROUP_REPO { app.worktrees[wi].project_id }
            else if grouping==SB_GROUP_WORKSPACE { s.worktree_id }
            else if grouping==SB_GROUP_STATUS { status }
            else if grouping==SB_GROUP_ENV { if app.worktrees[wi].is_primary { 2 } else { 3 } }
            else if grouping==SB_GROUP_SOURCE { sidebar_chat_source(app,s) }
            else if activity<=0 { 4 } else if activity>=today { 0 } else if activity>=yesterday { 1 }
            else if activity>=week { 2 } else { 3 };
        rows.push(SidebarEntry {i,bucket,activity,group_id,if app.sidebar_sort_status { status } else { 0 }});
    }
    let oldest=app.sidebar_oldest_first;
    sort(rows) { a,b =>
        if a.bucket!=b.bucket { a.bucket<b.bucket }
        else if a.group_id!=b.group_id { if recent && oldest { a.group_id>b.group_id } else { a.group_id<b.group_id } }
        else if a.priority!=b.priority { a.priority<b.priority }
        else if a.activity!=b.activity { if oldest { a.activity<b.activity } else { a.activity>b.activity } }
        else if oldest { a.index<b.index } else { a.index>b.index }
    };
    current_listed
}
fn sidebar_age(activity:i64,now:i64,zh:bool) -> u8[>..] {
    let elapsed=max(0,now-activity);
    if elapsed<60 { return str(tr(zh,"刚刚","now")); }
    if elapsed<3600 { return str(elapsed/60,"m"); }
    if elapsed<86400 { return str(elapsed/3600,"h"); }
    if elapsed<604800 { return str(elapsed/86400,"d"); }
    if elapsed<2592000 { return str(elapsed/604800,"w"); }
    if elapsed<31536000 { return str(elapsed/2592000,"mo"); }
    str(elapsed/31536000,"y")
}
// Normalize civil dates in the system time zone, including 23/25-hour days.
extern fn sidebar_mktime(fields:i32&) -> i64 = "mktime";
fn sidebar_midnight(now:i64,days_ago:i32) -> i64 {
    var t=now;
    var tm:i32[32]=[0;32];
    if flow_localtime(t,tm[0])==0 { return now-now%86400-days_ago*86400; }
    tm[0]=0; tm[1]=0; tm[2]=0; tm[3]-=days_ago; tm[8]= -1;
    sidebar_mktime(tm[0])
}
fn sidebar_section(app:AppState&,entry:SidebarEntry,zh:bool) -> const u8[:] {
    if entry.bucket==0 { return tr(zh,"置顶","Pinned"); }
    if app.sidebar_group==SB_GROUP_REPO {
        let pi=find_project_idx(app,entry.group_id);
        if pi>=0 { return app.txt(app.projects[pi].name); }
        return tr(zh,"其他仓库","Other repositories");
    }
    if app.sidebar_group==SB_GROUP_WORKSPACE {
        let wi=find_worktree_idx(app,entry.group_id);
        if wi>=0 { return app.txt(app.worktrees[wi].name); }
        return tr(zh,"其他工作区","Other workspaces");
    }
    if app.sidebar_group==SB_GROUP_STATUS { return sidebar_status_label(zh,entry.group_id); }
    if app.sidebar_group==SB_GROUP_ENV { return sidebar_env_label(zh,entry.group_id); }
    if app.sidebar_group==SB_GROUP_SOURCE { return sidebar_source_label(zh,entry.group_id); }
    if entry.bucket==2 { return tr(zh,"其他工作区","Other workspaces"); }
    let labels=[tr(zh,"今天","Today"),tr(zh,"昨天","Yesterday"),tr(zh,"过去 7 天","Previous 7 days"),
        tr(zh,"更早","Earlier"),tr(zh,"聊天","Chats")];
    labels[entry.group_id]
}

fn sidebar_detail(out:u8[>..]&,value:const u8[:]) {
    if value.len==0 { return; }
    if out.len>0 { out.append(" · "); }
    out.append(value);
}
fn sidebar_chat_details(app:AppState&,s:SessionInfo,wt:WorktreeInfo) -> u8[>..] {
    let zh=app.zh_locale;
    let enabled=app.sidebar_details;
    let branch=app.txt(wt.branch);
    var out:u8[>..]=[];
    // A lone local checkout is implicit. Distinguish additional environments
    // without repeating the same label on every row of a new workspace.
    if (enabled & SB_DETAIL_ENV)!=0 && (!wt.is_primary || app.worktrees.len>1) {
        sidebar_detail(out,sidebar_env_label(zh,if wt.is_primary { 2 } else { 3 }));
    }
    if (enabled & SB_DETAIL_PR)!=0 && sidebar_local_pr(branch) {
        let prefix="review/pr-";
        sidebar_detail(out,str("PR #",branch[prefix.len..]));
    }
    if (enabled & SB_DETAIL_WORKSPACE)!=0 { sidebar_detail(out,app.txt(wt.name)); }
    if (enabled & SB_DETAIL_BRANCH)!=0 { sidebar_detail(out,branch); }
    if (enabled & SB_DETAIL_MACHINE)!=0 { sidebar_detail(out,tr(zh,"这台 Mac","This Mac")); }
    if (enabled & SB_DETAIL_SOURCE)!=0 { sidebar_detail(out,sidebar_source_label(zh,sidebar_chat_source(app,s))); }
    out
}
fn sidebar_chat(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, s: SessionInfo, current: i64, empty: bool, now:i64) {
    let wi = find_worktree_idx(app, s.worktree_id);
    if wi < 0 { return; }
    let wt = app.worktrees[wi];
    let active = current == s.id && app.top_view == TopView.Workspace;
    let name = app.txt(s.title);
    let draft = if s.id == app.composer_session { ed_composer.text.len > 0 } else { s.draft.len > 0 };
    let generated = !s.custom_title && s.kar_turns == 0 && (name.len == 0 || str_starts_with(name,"Chat #") || name == str(app.txt(wt.name), " session") ||
        name == str(path_basename(app.txt(wt.path)), " session"));
    let title = if generated { tr(app.zh_locale, "新聊天", "New chat") } else { name };
    let menu = (grok_pop.kind == GROK_POP_CHAT || grok_pop.kind == GROK_POP_RENAME) && grok_pop.owner == s.id;
    let details=sidebar_chat_details(app,s,wt);
    let _ = ui.container(parent, sidebar_row(SIDEBAR_SESSION_NODE + s.id, th, active || menu).h(if details.len>0 { 46 } else { 32 })
        .aria_selected(active).on_click(ACT_SELECT_SESS_BASE + s.id), str("Session: ", name)) { u, row =>
        let _ = u.container(row, kgpui::div(uid()).w(20).h(20).items_center().justify_center().flex_shrink_0()) { a, slot =>
            if jump_chat_badge(app,s)==JumpBadge.Busy { let _ = el_spinner(a, slot, 13, th.working, SPINNER_CHAT); }
            else if s.unread || s.status == AgentStatus.NeedsYou || s.status == AgentStatus.Error {
                let _ = el_status_dot(a, slot, if s.unread { AgentStatus.Ready } else { s.status }, th);
            } else if s.pinned || draft {
                let _ = el_icon(a, slot, if s.pinned { ICON_PIN } else { ICON_EDIT }, 14, if active { th.ink_primary } else { th.ink_muted });
            } else {
                let _ = a.child(slot, kgpui::div(uid()).w(6).h(6).rounded_full().bg(th.border_strong));
            }
        };
        let ink=if active { th.ink_primary } else { th.ink_secondary };
        let weight=if s.unread { 500 } else { 418 };
        if details.len>0 {
            let _=u.container(row,kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(1)) { v,labels =>
                let _=el_text(v,labels,title,14,ink,weight);
                let _=el_text(v,labels,details,12,th.ink_muted,418);
            };
        } else { let _ = el_label_grow(u,row,title,14,ink,weight); }
        if menu || app.sidebar_hover_session == s.id || (current == s.id && empty) {
            let _ = el_icon_btn(u, row, ICON_MORE_H, th, ACT_CHAT_OPTIONS + s.id, menu, 22, 13,
                str("Chat options: ", name), CHAT_OPTIONS_NODE + s.id);
        } else if draft && s.id != current {
            let _ = el_nowrap(u, row, tr(app.zh_locale, "草稿", "Draft"), 12, th.ink_muted, 400);
        } else if app.sidebar_show_time && s.last_activity_s>0 {
            let _ = el_nowrap(u,row,sidebar_age(s.last_activity_s,now,app.zh_locale),13,th.ink_muted,418);
        } else if app.sidebar_show_time && s.age.len>0 && app.txt(s.age)!="new" && app.txt(s.age)!="now" {
            let _ = el_nowrap(u,row,app.txt(s.age),13,th.ink_muted,418);
        }
        let _ = u.aria_description(row, str(app.txt(wt.name), " · ", model_label(app,provider_to_backend(s.provider),app.txt(s.model)),
            if details.len>0 { " · " } else { "" },details));
    };
}

fn sidebar_footer(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme) {
    let acc_open = grok_pop.kind == GROK_POP_ACCOUNT;
    let filt_open = grok_pop.kind == GROK_POP_SIDEBAR;
    let filt_active = sidebar_filtered(app) || !app.sidebar_show_projects || !app.sidebar_show_time ||
        app.sidebar_group!=SB_GROUP_RECENT || app.sidebar_oldest_first || app.sidebar_sort_status || app.sidebar_details!=3;
    let bar_col = if filt_active { th.codex_accent } else if filt_open { th.ink_primary } else if th.dark { c_rgb(0xacacac) } else { th.ink_muted };
    let gh_on = app.github_account.signed_in;
    var av_init: u8[>..] = [];
    github_avatar_initial(app, av_init);
    let footer_label: u8[>..] = if gh_on { str(github_display_name(app)) }
        else { str(tr(app.zh_locale, "登录 GitHub", "Sign in with GitHub")) };
    let _ = ui.container(parent, kgpui::div(uid()).flex_row().items_center().w_full().h(SIDEBAR_FOOTER_H).px(12).gap(6).flex_shrink_0()) { u, ft =>
        // Left: GitHub Account (signed-in monogram + name, or signed-out Octocat + Sign in with GitHub)
        let _ = u.container(ft, kgpui::div(SIDEBAR_TOOLS + 3).flex_row().items_center().gap(8).h(32).pl(2).pr(6).flex_1().min_w(0)
            .rounded(8).hover(th.bg_hover).pressed(th.bg_active)
            .aria_expanded(acc_open).on_click(ACT_GROK_ACCOUNT), "Account Menu") { v, row =>
            if gh_on {
                let _ = v.container(row, kgpui::div(uid()).w(24).h(24).flex_shrink_0().rounded_full()
                    .bg(if th.dark { c_rgb(0x1a2624) } else { c_rgb(0xdcece5) }).items_center().justify_center()) { a, avatar =>
                    let _ = el_nowrap(a, avatar, av_init, 10, if th.dark { c_rgb(0x98d1c6) } else { c_rgb(0x1f6b52) }, 600);
                };
            } else {
                let _ = v.container(row, kgpui::div(uid()).w(24).h(24).flex_shrink_0().rounded_full()
                    .bg(if th.dark { c_rgb(0x282828) } else { c_rgb(0xe8e8e8) }).items_center().justify_center()) { a, avatar =>
                    let _ = el_icon(a, avatar, ICON_GITHUB, 13, th.ink_primary);
                };
            }
            let _ = el_label_grow(v, row, footer_label, 14, th.ink_primary, 500);
            let _ = v.aria_description(row, footer_label);
        };
        // Right: ONLY Customize Sidebar (`funnel-simple`) — ZERO Orca Tasks or Crosshair buttons!
        let _ = u.container(ft, kgpui::div(SIDEBAR_TOOLS + 4).w(28).h(28).flex_row().items_center().justify_center().flex_shrink_0()
            .rounded(8).bg(if filt_open { th.bg_active } else { rgba(0, 0, 0, 0) }).hover(th.bg_hover).pressed(th.bg_active)
            .aria_expanded(filt_open).on_click(ACT_GROK_SIDEBAR), "Customize Sidebar") { v, btn =>
            let _ = el_icon(v, btn, ICON_FILTER, 14, bar_col);
        };
    };
}

fn build_left_sidebar(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, eff: EffectiveLayout) {
    let sw = eff.left_w;
    if sw < 4.0 { return; }

    let outer = kgpui::div(SIDEBAR_ROOT).track_pointer()
        .flex_col().w(sw).h_full().flex_shrink_0().overflow_hidden()
        .bg(th.bg_shell);

    let _ = ui.container(parent, outer) { u, sb =>
        // 44px Header: Traffic lights inset | [Hide Sidebar] [Search] | spacer | [Back] [Forward]
        // Each button pair occupies 60pt. Reduce the trailing inset smoothly
        // once the history controls reach the fixed search button.
        let history_inset=clamp(sw-title_tools_left(app)-120.0,0.0,12.0);
        let _ = u.container(sb, kgpui::div(if eff.traffic_in_sidebar { ID_TITLE_DRAG } else { uid() })
            .flex_row().items_center().justify_between().w_full().h(HEADER_H).pr(history_inset).flex_shrink_0()) { u2, hdr =>
            let _=u2.child(hdr,kgpui::div(uid()).flex_1().min_w(0));
            if sw >= SIDEBAR_MIN_W {
                let _ = u2.container(hdr, kgpui::div(uid()).flex_row().items_center().gap(4).flex_shrink_0()) { u3, nav =>
                    for i in 0..2 {
                        let target = if i == 0 { app.wt_history_prev } else { app.wt_history_next };
                        let available = target > 0 && find_worktree_idx(app, target) >= 0;
                        let action = if i == 0 { ACT_WT_BACK } else { ACT_WT_FORWARD };
                        let button = kgpui::div(9630 + i).flex_row().items_center().justify_center().w(28).h(28)
                            .rounded(8).hover(th.bg_hover).pressed(th.bg_active);
                        let _ = u3.container(nav, el_maybe_click(button, if available { action } else { 0 }),
                            if i == 0 { "Back Worktree" } else { "Forward Worktree" }) { u4, b =>
                            let _ = el_icon(u4, b, if i == 0 { ICON_ARROW_LEFT } else { ICON_ARROW_RIGHT }, 14, if available { th.ink_secondary } else { th.ink_faint });
                        };
                    }
                };
            }
        };

        // Keep each row bound to its original node id across sidebar changes.
        let current = chat_session_for_group(app, app.focused_group);
        let empty = is_home_empty(app,current);
        var rows:SidebarEntry[>..<]=[];
        let listed = sidebar_entries(app,current,rows);
        let _ = u.container(sb, kgpui::div(uid()).flex_col().w_full().px(8).pt(8).pb(11).gap(1).flex_shrink_0()) { v, nav =>
            let titles = [tr(app.zh_locale, "新建聊天", "New Chat"), tr(app.zh_locale,"任务看板","Task board"), tr(app.zh_locale, "自动化", "Automations"), tr(app.zh_locale, "自定义", "Customize")];
            let labels = ["New chat", "Task board", "Automations", "Customize"];
            let actions = [ACT_NEW_KAR_SESSION, ACT_NAV_CREW, ACT_NAV_AUTOMATIONS, ACT_NAV_CUSTOMIZE];
            let icons = [ICON_NEW_CHAT, ICON_KANBAN, ICON_AGENT_TASK, ICON_CUSTOMIZE];
            let ids = [SIDEBAR_TOOLS+5,CREW_NAV_NODE,SIDEBAR_TOOLS+6,SIDEBAR_TOOLS+7];
            for i in 0..4 {
                let on = if i == 0 { app.top_view==TopView.Workspace && empty && !listed } else if i==1 { app.top_view==TopView.Crew } else if i == 2 { app.top_view == TopView.Automations } else { app.top_view == TopView.Customize };
                let ic_col = if on { th.ink_secondary } else { th.ink_muted };
                let _ = v.container(nav, sidebar_row(ids[i], th, on).on_click(actions[i]), labels[i]) { a, row =>
                    sidebar_icon(a, row, icons[i], ic_col, 16);
                    let _ = el_label_grow(a, row, titles[i], 14, if on { th.ink_primary } else { th.ink_secondary }, 418);
                };
            }
        };

        // Scrollable Projects + Chats lists
        let _ = u.container(sb, kgpui::div(9001).track_scroll(app.sidebar_scroll)
            .flex_col().flex_1().min_h(0).w_full().px(8).pb(12).overflow_hidden()) { v, sc =>
            let _ = v.container(sc, kgpui::div(SIDEBAR_TOOLS+9).flex_row().items_center().w_full().h(32).pl(10).pr(8).flex_shrink_0()
                .rounded(8).hover(th.bg_hover).aria_expanded(app.sidebar_show_projects).on_click(ACT_GROK_TOGGLE_PROJECTS),
                "Sidebar Toggle Projects") { a, head =>
                let _ = el_label_grow(a, head, tr(app.zh_locale, "项目", "Projects"), 13, th.ink_muted, 418);
                if !app.sidebar_show_projects { let _=el_icon(a,head,ICON_CHEVRON_RIGHT,12,th.ink_muted); }
            };
            if app.sidebar_show_projects {
                let _ = v.container(sc, kgpui::div(uid()).flex_col().gap(1).w_full().flex_shrink_0()) { a, projects =>
                    let _ = a.container(projects, sidebar_row(SIDEBAR_TOOLS + 8, th).on_click(PROJECT_NEW), "New project") { b, row =>
                        sidebar_icon(b, row, ICON_PLUS, th.ink_muted, 16);
                        let _ = el_label_grow(b, row, tr(app.zh_locale, "新建项目", "New Project"), 14, th.ink_muted, 418);
                    };
                    sidebar_project_sets(a,projects,app,th);
                    for proj in app.projects { if !proj.member_only { sidebar_project(a, projects, app, th, proj); } }
                };
            }

            let now=time_ns()/1000000000;
            let heading=if rows.len>0 { sidebar_section(app,rows[0],app.zh_locale) } else { tr(app.zh_locale,"聊天","Chats") };
            let _ = v.container(sc, kgpui::div(uid()).flex_row().items_center().w_full().h(32).mt(if app.sidebar_show_projects { 12 } else { 0 }).pl(10).pr(4).gap(4).flex_shrink_0()) { a, head =>
                let _ = el_label_grow(a, head, heading, 13, th.ink_muted, 418);
                if sidebar_filtered(app) {
                    let flbl = if app.sidebar_pull_filter!=0 || app.sidebar_source!=0 || app.sidebar_environment!=0 { tr(app.zh_locale,"已筛选","Filtered") }
                        else if app.sidebar_chat_filter == 1 { tr(app.zh_locale, "当前", "Local") }
                        else if app.sidebar_chat_filter == 3 { tr(app.zh_locale, "已归档", "Archived") }
                        else if app.sidebar_chat_filter==4 { tr(app.zh_locale,"未读","Unread") }
                        else if app.sidebar_chat_filter==2 { tr(app.zh_locale,"活跃","Active") }
                        else { tr(app.zh_locale,"已筛选","Filtered") };
                    let _ = a.container(head, kgpui::div(uid()).flex_row().items_center().h(20).px(6).gap(3).rounded_full()
                        .bg(th.codex_accent_soft).hover(lerp_rgba(th.codex_accent_soft, th.codex_accent, 0.18))
                        .pressed(lerp_rgba(th.codex_accent_soft, th.codex_accent, 0.28)).on_click(ACT_GROK_FILTER_ALL), "Clear chat filter") { b, pill =>
                        let _ = el_nowrap(b, pill, flbl, 11, th.codex_accent, 500);
                        let _ = el_icon(b, pill, ICON_CLOSE, 9, th.codex_accent);
                    };
                }
                let _ = el_icon_btn(a, head, ICON_FOLDER_PLUS, th, ACT_OPEN_FOLDER, false, 24, 14, "Open Workspace", SIDEBAR_TOOLS + 15);
            };
            let _ = v.container(sc, kgpui::div(uid()).flex_col().gap(1).w_full().min_w(0).flex_shrink_0()) { a, chats =>
                for i in rows.len {
                    if i>0 && (rows[i].bucket!=rows[i-1].bucket || rows[i].group_id!=rows[i-1].group_id) {
                        let title=sidebar_section(app,rows[i],app.zh_locale);
                        let _=a.container(chats,kgpui::div(uid()).flex_row().items_center().w_full().pl(10).h(32).mt(10).flex_shrink_0()) { b,section =>
                            let _=el_label_grow(b,section,title,13,th.ink_muted,418);
                        };
                    }
                    sidebar_chat(a,chats,app,th,app.sessions[rows[i].index],current,empty,now);
                }
                if rows.len == 0 && sidebar_filtered(app) {
                    let _ = a.container(chats, kgpui::div(uid()).flex_row().items_center().w_full().h(30).pl(11).pr(8)) { b, row =>
                        let _ = el_nowrap(b, row,
                            if app.sidebar_chat_filter==3 && app.sidebar_statuses==63 && app.sidebar_environment==0 &&
                                app.sidebar_pull_filter==0 && app.sidebar_source==0 {
                                tr(app.zh_locale, "暂无已归档对话", "No archived chats")
                            }
                            else { tr(app.zh_locale, "没有匹配的对话", "No matching chats") },
                            12, th.ink_faint, 400);
                    };
                }
            };
        };

        sidebar_footer(u, sb, app, th);
    };
}
