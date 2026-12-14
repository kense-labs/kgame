namespace kwrok;
import kgpui;
import std;

let SIDEBAR_WORKTREE_NODE:i64=76000000;
let SIDEBAR_TOOLS:i64=88000100;
let SIDEBAR_ROOT:i64=9634;
let PROJECT_TOOLS:i64=9635;

// The row can be outside the mask until the project has been expanded and
// laid out. Read its unclipped bounds, then move only as far as necessary.
fn reveal_sidebar_worktree(app:AppState&,tree:kgpui::Tree&) {
    if app.sidebar_reveal<0 { return; }
    let id=app.sidebar_reveal;
    app.sidebar_reveal= -1;
    if app.top_view!=TopView.Workspace || id!=app.active_worktree_id { return; }
    let index=tree.ids.get(SIDEBAR_WORKTREE_NODE+id);
    guard index else { return; }
    let row=tree.nodes[index].bounds;
    let box=app.sidebar_scroll.bounds(tree);
    if box.h<=0 { return; }
    let dy=if row.y<box.y { row.y-box.y } else { max(0.0,row.y+row.h-box.y-box.h) };
    if dy!=0 {
        let _=app.sidebar_scroll.set_offset(tree,kgpui::Point {0,app.sidebar_scroll.offset(tree).y-dy});
    }
}

let SIDEBAR_FOOT_TOOLS:i64=9636;
let SIDEBAR_PROJECT_NODE:i64=77000000;
let SIDEBAR_SESSION_NODE:i64=78000000;

// All sidebar rows share a 20pt leading column. The labels stay at x=44
// when a status changes between idle, unread, running and failed.
fn sidebar_icon(ui:kgpui::Elements&,parent:i64,icon:i64,ink:kgpui::Rgba,size:f32=17) {
    let _=ui.container(parent,kgpui::div(uid()).w(20).h(20).flex_shrink_0().items_center().justify_center()) { u,slot =>
        let _=el_icon(u,slot,icon,size,ink);
    };
}
fn sidebar_row(id:i64,th:Theme,selected:bool=false) -> kgpui::Element {
    kgpui::div(id).flex_row().items_center().w_full().min_w(0).h(32).px(8).gap(8)
        .flex_shrink_0().rounded(8).bg(if selected { th.bg_active } else { rgba(0,0,0,0) })
        .hover(if selected { th.bg_active } else { th.bg_hover }).pressed(th.bg_active)
}
fn sidebar_project(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,proj:ProjectInfo) {
    var single= -1;
    var count=0;
    for wi in app.worktrees.len {
        if app.worktrees[wi].project_id==proj.id { single=wi; count++; }
    }
    // A standalone repository is already its own worktree. Keep one row
    // and the worktree reveal target, without repeating its folder name.
    let merged=count==1;
    let id=if merged { SIDEBAR_WORKTREE_NODE+app.worktrees[single].id } else { SIDEBAR_PROJECT_NODE+proj.id };
    let action=if merged { ACT_SELECT_WT_BASE+app.worktrees[single].id } else { ACT_TOGGLE_PROJ_BASE+proj.id };
    let name=app.txt(proj.name);
    let selected=merged && app.worktrees[single].id==app.active_worktree_id && app.top_view==TopView.Workspace &&
        model_owner(app)<0 && !app.palette_open && !app.create_modal_open && !app.floating_terminal_open;
    let _=ui.container(parent,sidebar_row(id,th,selected).on_click(action),str("Project: ",name)) { u,row =>
        if merged {
            // The icon shares the row's click owner and focus stop. Keep the
            // worktree accessible by its original name after merging rows.
            let _=u.container(row,kgpui::div(SIDEBAR_PROJECT_NODE+proj.id).w(20).h(20)
                .flex_shrink_0().items_center().justify_center().track_pointer().accessible(kgpui::Role.Button),
                str("Worktree: ",app.txt(app.worktrees[single].name))) { a,slot =>
                let _=el_icon(a,slot,ICON_FOLDER,17,th.ink_muted);
            };
        } else { sidebar_icon(u,row,ICON_FOLDER,th.ink_muted); }
        let _=el_label_grow(u,row,name,14,if selected { th.accent_bg } else { th.ink_secondary },418);
        if merged {
            let wt=app.worktrees[single];
            if wt.branch.len>0 { let _=u.aria_description(row,app.txt(wt.branch)); }
            if wt.changed_files>0 { let _=el_nowrap(u,row,str(wt.changed_files),13,th.ink_muted,418); }
        } else {
            let _=el_icon(u,row,if proj.collapsed { ICON_CHEVRON_RIGHT } else { ICON_CHEVRON_DOWN },14,th.ink_muted);
        }
    };
    if merged || proj.collapsed { return; }
    for wt in app.worktrees {
        if wt.project_id!=proj.id { continue; }
        let active=app.top_view==TopView.Workspace && app.active_worktree_id==wt.id;
        let branch=app.txt(wt.branch);
        let title=if wt.is_primary && branch.len>0 { branch } else { app.txt(wt.name) };
        let _=ui.container(parent,sidebar_row(SIDEBAR_WORKTREE_NODE+wt.id,th).pl(24)
            .on_click(ACT_SELECT_WT_BASE+wt.id),str("Worktree: ",app.txt(wt.name))) { u,row =>
            sidebar_icon(u,row,ICON_BRANCH,th.ink_muted,15);
            let _=el_label_grow(u,row,title,14,if active { th.ink_primary } else { th.ink_secondary },418);
            if wt.changed_files>0 { let _=el_nowrap(u,row,str(wt.changed_files),13,th.ink_muted,418); }
            if active { let _=el_icon(u,row,ICON_CHECK,14,th.ink_muted); }
            if branch.len>0 && title!=branch { let _=u.aria_description(row,branch); }
        };
    }
}

fn sidebar_chat(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,s:SessionInfo,current:i64,empty:bool) {
    let wi=find_worktree_idx(app,s.worktree_id);
    if wi<0 { return; }
    let wt=app.worktrees[wi];
    let active=current==s.id && app.top_view==TopView.Workspace && !empty;
    let name=app.txt(s.title);
    let draft=if s.id==app.composer_session { ed_composer.text.len>0 } else { s.draft.len>0 };
    let generated=!s.custom_title && s.kar_turns==0 && (name.len==0 || name==str(app.txt(wt.name)," session") ||
        name==str(path_basename(app.txt(wt.path))," session"));
    let title=if generated { tr(app.zh_locale,"新聊天","New chat") } else { name };
    let menu=(grok_pop.kind==GROK_POP_CHAT || grok_pop.kind==GROK_POP_RENAME) && grok_pop.owner==s.id;
    let _=ui.container(parent,sidebar_row(SIDEBAR_SESSION_NODE+s.id,th,active || menu)
        .aria_selected(active).on_click(ACT_SELECT_SESS_BASE+s.id),str("Session: ",name)) { u,row =>
        let _=u.container(row,kgpui::div(uid()).w(20).h(20).items_center().justify_center().flex_shrink_0()) { a,slot =>
            if s.status==AgentStatus.Working { let _=el_spinner(a,slot,14,th.working); }
            else if s.unread || s.status==AgentStatus.NeedsYou || s.status==AgentStatus.Error {
                let _=el_status_dot(a,slot,if s.unread { AgentStatus.Ready } else { s.status },th);
            } else {
                let _=el_icon(a,slot,if s.pinned { ICON_PIN } else if draft { ICON_EDIT } else if s.task_group>=0 { ICON_TASKS } else { ICON_MSG_SQUARE },
                    16,th.ink_muted);
            }
        };
        let _=el_label_grow(u,row,title,14,if active { th.accent_bg } else { th.ink_secondary },if s.unread { 500 } else { 418 });
        if menu || app.sidebar_hover_session==s.id || current==s.id {
            let _=el_icon_btn(u,row,ICON_MORE_H,th,ACT_CHAT_OPTIONS+s.id,menu,22,13,
                str("Chat options: ",name),CHAT_OPTIONS_NODE+s.id);
        } else if s.worktree_id!=app.active_worktree_id {
            let _=u.child(row,kgpui::div(uid()).max_w(68).min_w(0).text_size(12).text_color(th.ink_muted).truncate(),app.txt(wt.name));
        } else if draft && s.id!=current {
            let _=el_nowrap(u,row,tr(app.zh_locale,"草稿","Draft"),13,th.ink_muted,418);
        }
        let _=u.aria_description(row,str(app.txt(wt.name)," · ",app.txt(s.model)));
    };
}

fn sidebar_footer(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let acc_open = grok_pop.kind == GROK_POP_ACCOUNT;
    let filt_open = grok_pop.kind == GROK_POP_SIDEBAR;
    let filt_active = app.sidebar_chat_filter != 0 || !app.sidebar_show_projects;
    let bar_col = if filt_active { th.codex_accent } else if filt_open { th.ink_primary } else { th.ink_muted };
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().w_full().h(52).pl(8).pr(7).flex_shrink_0()) { u,ft =>
        let _=u.container(ft,kgpui::div(SIDEBAR_TOOLS+3).flex_row().items_center().gap(8).h(36).pl(6).pr(4).flex_1().min_w(0)
            .rounded(8).bg(if acc_open { th.bg_active } else { rgba(0,0,0,0) }).hover(th.bg_hover).pressed(th.bg_active)
            .aria_expanded(acc_open).on_click(ACT_GROK_ACCOUNT),"Kwork Home") { v,row =>
            let _=v.container(row,kgpui::div(uid()).w(24).h(24).flex_shrink_0().rounded_full()
                .bg(if th.dark { c_rgb(0x20302f) } else { c_rgb(0xdcece9) }).items_center().justify_center()) { a,avatar =>
                let _=el_nowrap(a,avatar,"K",11,if th.dark { c_rgb(0x8cd5c7) } else { c_rgb(0x24685c) },500);
            };
            let _=el_label_grow(v,row,"Kwork",14,if acc_open { th.ink_primary } else { th.ink_secondary },418);
        };
        let _=u.container(ft,kgpui::div(SIDEBAR_FOOT_TOOLS).flex_row().items_center().gap(2).flex_shrink_0()
            .opacity(if app.top_view==TopView.Tasks { 1 } else { app.motion.project_tools.strength })) { v,row =>
            let _=el_icon_btn(v,row,ICON_TASKS,th,ACT_NAV_TASKS,app.top_view==TopView.Tasks,24,14,"Tasks",SIDEBAR_TOOLS+10);
            let _=el_icon_btn(v,row,ICON_CROSSHAIR,th,ACT_REVEAL_CURRENT,false,24,14,"Reveal Current Workspace",SIDEBAR_TOOLS+11);
        };
        let _=u.container(ft,kgpui::div(SIDEBAR_TOOLS+4).w(28).h(28).flex_col().items_center().justify_center().gap(3).flex_shrink_0()
            .rounded(7).bg(if filt_open { th.bg_active } else { rgba(0,0,0,0) }).hover(th.bg_hover).pressed(th.bg_active)
            .aria_expanded(filt_open).on_click(ACT_GROK_SIDEBAR),"Customize Sidebar") { v,settings =>
            for w in [12,8,3] {
                let _=v.child(settings,kgpui::div(uid()).w(w).h(1.25).rounded_full().bg(bar_col));
            }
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
        // Keep four navigation targets past the native traffic lights even
        // at the minimum 190pt sidebar width. Collapse only during animation.
        let space=clamp((sw-190.0)/43.0,0.0,1.0);
        let icon_button=24.0+2.0*space;
        let icon_gap=1.0+5.0*space;
        let pl_inset=if eff.traffic_in_sidebar { 83.0+6.5*space } else { 10.0 };
        let _ = u.container(sb, kgpui::div(if eff.traffic_in_sidebar { ID_TITLE_DRAG } else { uid() })
            .flex_row().items_center().justify_between().w_full().h(HEADER_H).pl(pl_inset).pr(6.0+2.0*space).pt(0.5).flex_shrink_0()) { u2, hdr =>
            let _ = u2.container(hdr, kgpui::div(uid()).flex_row().items_center().gap(icon_gap).min_w(0)) { u3, left =>
                let _=el_icon_btn(u3,left,ICON_SIDEBAR_LEFT,th,ACT_TOGGLE_SIDEBAR,false,icon_button,14,"Toggle Left Sidebar",SIDEBAR_TOOLS+0);
                let _=el_icon_btn(u3,left,ICON_SEARCH,th,ACT_OPEN_PALETTE,false,icon_button,14,"Search",SIDEBAR_TOOLS+1);
            };
            if sw >= 190.0 {
                let _ = u2.container(hdr, kgpui::div(uid()).flex_row().items_center().gap(icon_gap).flex_shrink_0()) { u3, nav =>
                    for i in 0..2 {
                        let target=if i==0 { app.wt_history_prev } else { app.wt_history_next };
                        let available=target>0 && find_worktree_idx(app,target)>=0;
                        let action=if i==0 { ACT_WT_BACK } else { ACT_WT_FORWARD };
                        let button=kgpui::div(9630+i).flex_row().items_center().justify_center().w(icon_button).h(icon_button)
                            .rounded(6).hover(th.bg_hover).pressed(th.bg_active);
                        let _=u3.container(nav,el_maybe_click(button,if available { action } else { 0 }),
                            if i==0 { "Back Worktree" } else { "Forward Worktree" }) { u4,b =>
                            let _=el_icon(u4,b,if i==0 { ICON_ARROW_LEFT } else { ICON_ARROW_RIGHT },16,th.ink_muted);
                        };
                    }
                };
            }
        };

        let active=find_tab_idx(app,active_tab_id_for_group(app,app.focused_group));
        let current=if active>=0 && app.tabs[active].kind==PaneKind.Chat { app.tabs[active].session_id } else { -1 };
        var empty=app.top_view==TopView.Workspace && current>=0;
        if empty { for msg in app.messages { if msg.session_id==current { empty=false; break; } } }
        let _=u.container(sb,kgpui::div(uid()).flex_col().w_full().pl(8).pr(2.5).pt(8).pb(11).gap(1).flex_shrink_0()) { v,nav =>
            let titles=[tr(app.zh_locale,"新建聊天","New chat"),tr(app.zh_locale,"自动化","Automations"),tr(app.zh_locale,"自定义","Customize")];
            let labels=["New chat","Automations","Customize"];
            let actions=[ACT_NEW_KAR_SESSION,ACT_NAV_AUTOMATIONS,ACT_NAV_SETTINGS];
            let icons=[ICON_NEW_CHAT,ICON_AGENT_TASK,ICON_CUSTOMIZE];
            for i in 0..3 {
                let on=if i==0 { empty } else if i==1 { app.top_view==TopView.Automations } else { app.top_view==TopView.Settings };
                let ic_col=if on { th.ink_primary } else if th.dark { c_rgb(0xa8a8a8) } else { th.ink_muted };
                let _=v.container(nav,sidebar_row(SIDEBAR_TOOLS+5+i,th,on).on_click(actions[i]),labels[i]) { a,row =>
                    sidebar_icon(a,row,icons[i],ic_col);
                    let _=el_label_grow(a,row,titles[i],14,if on { th.accent_bg } else { th.ink_secondary },if on { 500 } else { 418 });
                };
            }
        };

        // A shared scroll region keeps both lists reachable on short windows.
        let _=u.container(sb,kgpui::div(9001).track_scroll(app.sidebar_scroll)
            .flex_col().flex_1().min_h(0).w_full().pl(8).pr(2.5).pb(12).overflow_hidden()) { v,sc =>
            if app.sidebar_show_projects {
                let _=v.container(sc,kgpui::div(uid()).flex_row().items_center().w_full().h(32).pl(10).pr(4).flex_shrink_0()) { a,head =>
                    let _=el_label_grow(a,head,tr(app.zh_locale,"项目","Projects"),13,th.ink_muted,500);
                    let _=a.container(head,kgpui::div(PROJECT_TOOLS).flex_row().items_center().gap(2).flex_shrink_0()
                        .opacity(if app.top_view==TopView.Worktrees { 1 } else { app.motion.project_tools.strength })) { b,acts =>
                        let _=el_icon_btn(b,acts,ICON_SLIDERS,th,ACT_NAV_WORKTREES,app.top_view==TopView.Worktrees,24,15,"Worktrees Board",SIDEBAR_TOOLS+12);
                        let _=el_icon_btn(b,acts,ICON_FOLDER_PLUS,th,ACT_OPEN_FOLDER,false,24,15,"Open Folder",SIDEBAR_TOOLS+13);
                        let _=el_icon_btn(b,acts,ICON_PLUS,th,ACT_OPEN_CREATE_MODAL,false,24,15,"Create Worktree",SIDEBAR_TOOLS+14);
                    };
                };
                let _=v.container(sc,kgpui::div(uid()).flex_col().gap(1).w_full().flex_shrink_0()) { a,projects =>
                    if app.projects.len==0 {
                        let _=a.container(projects,sidebar_row(SIDEBAR_TOOLS+8,th).on_click(ACT_OPEN_FOLDER),"Add project") { b,row =>
                            sidebar_icon(b,row,ICON_PLUS,th.ink_faint);
                            let _=el_label_grow(b,row,tr(app.zh_locale,"新建项目","New project"),14,th.ink_muted,418);
                        };
                    }
                    for proj in app.projects { sidebar_project(a,projects,app,th,proj); }
                };
            }
            let _=v.container(sc,kgpui::div(uid()).flex_row().items_center().w_full().h(32).mt(if app.sidebar_show_projects { 12 } else { 0 }).pl(10).pr(4).gap(4).flex_shrink_0()) { a,head =>
                let _=el_label_grow(a,head,tr(app.zh_locale,"聊天","Chats"),13,th.ink_muted,500);
                if app.sidebar_chat_filter != 0 {
                    let flbl = if app.sidebar_chat_filter == 1 { tr(app.zh_locale,"当前","Local") }
                        else if app.sidebar_chat_filter==3 { tr(app.zh_locale,"已归档","Archived") }
                        else { tr(app.zh_locale,"未读","Active") };
                    let _=a.container(head,kgpui::div(uid()).flex_row().items_center().h(20).px(6).gap(3).rounded_full()
                        .bg(th.codex_accent_soft).hover(th.bg_hover).on_click(ACT_GROK_FILTER_ALL),"Clear chat filter") { b,pill =>
                        let _=el_nowrap(b,pill,flbl,11,th.codex_accent,500);
                        let _=el_icon(b,pill,ICON_CLOSE,9,th.codex_accent);
                    };
                }
                let _=el_icon_btn(a,head,ICON_FOLDER_PLUS,th,ACT_NEW_KAR_SESSION,false,24,15,"New session",SIDEBAR_TOOLS+15);
            };
            let _=v.container(sc,kgpui::div(uid()).flex_col().gap(1).w_full().min_w(0).flex_shrink_0()) { a,chats =>
                var shown = 0;
                for pass in 0..3 {
                    for i in app.sessions.len {
                        let s=app.sessions[app.sessions.len-1-i];
                        if s.archived!=(app.sidebar_chat_filter==3) { continue; }
                        let bucket=if s.pinned { 0 } else if s.worktree_id==app.active_worktree_id { 1 } else { 2 };
                        if bucket!=pass || find_worktree_idx(app,s.worktree_id)<0 { continue; }
                        if app.sidebar_chat_filter == 1 && s.worktree_id != app.active_worktree_id { continue; }
                        if app.sidebar_chat_filter == 2 && !s.unread && s.status != AgentStatus.Working && s.status != AgentStatus.NeedsYou { continue; }
                        sidebar_chat(a,chats,app,th,s,current,empty);
                        shown++;
                    }
                }
                if shown == 0 && app.sidebar_chat_filter != 0 {
                    let _=a.container(chats,kgpui::div(uid()).flex_row().items_center().w_full().h(30).px(10)) { b,empty_row =>
                        let _=el_nowrap(b,empty_row,tr(app.zh_locale,"无匹配的聊天","No matching chats"),FS_SMALL,th.ink_faint,400);
                    };
                }
            };
        };
        sidebar_footer(u,sb,app,th);
    };
}
