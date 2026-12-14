namespace kwrok;
import kgpui;
import std;

fn scroll_handle_for_group(app: AppState&, group: i64) -> kgpui::ScrollHandle {
    if group == 0 { return app.chat0_scroll; }
    if group == 1 { return app.chat1_scroll; }
    if group==2 { return app.chat2_scroll; }
    kgpui::scroll_handle(scroll_id_for_group(group))
}

fn scroll_id_for_group(group: i64) -> i64 {
    if group == 0 { return 9002; }
    if group == 1 { return 9003; }
    if group==2 { return 9004; }
    70000400+group
}

let MODEL_BUTTON: i64 = 70000300;
let PERMISSION_POPOVER: i64 = 9460;
let MODEL_POPOVER: i64 = 9461;

fn build_chat_pane(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, group: i64, session_id: i64, pane_w: f32) {
    let sidx = find_session_idx(app, session_id);
    let short_pane=app.plan.frames[group].h<480;
    let compact = pane_w < 460.0;
    let is_focused_group = app.focused_group == group;
    let ji = stream_index(app,session_id);
    let is_streaming = ji >= 0;
    let multi=sidx>=0 && app.sessions[sidx].multitask;
    let mix=task_mix(app,session_id,multi,app.motion.now_ms);
    let purple=if th.dark { c_rgb(0xad90ff) } else { c_rgb(0x6c48ca) };

    let backend = chat_backend(app,session_id);
    let perm = if sidx >= 0 { app.sessions[sidx].permission } else { PermissionMode.FullAccess };

    var msg_count = 0;
    for m in app.messages {
        if m.session_id == session_id { msg_count++; }
    }

    // Keep the task and composer together on a new thread. Short splits and
    // growing drafts collapse the welcome controls before they can clip input.
    let empty_thread=msg_count==0;
    let editor_h=if is_focused_group { app.motion.cur_composer_height } else { 46.0 };
    let voice_space:f32=if !is_focused_group || talk.owner!=session_id { 0.0 }
        else { (if talk.call { if talk.transcript { 142.0+clamp(app.viewport_h*0.16,108.0,160.0) } else { 138.0 } } else { 0.0 })+
            (if talk.error<0 { 48.0 } else { 0.0 }) };
    let file_width=min(if empty_thread { 608.0 } else { 764.0 },pane_w-composer_inset(pane_w)*2);
    let file_space=attachment_height(app,session_id,file_width,group);
    let room=app.plan.frames[group].h-TABBAR_H-editor_h-voice_space-file_space;
    let welcome=empty_thread && !short_pane && room>=306;
    // The first frame of the dock animation shares the entry layout's
    // insets, toolbar and minimum height. Both shrink with the same spring.
    let h=app.plan.frames[group].h;
    let bottom_space=clamp(h*0.063+45.0,56.0,126.0);
    let phase=if !empty_thread && app.motion.dock_session==session_id && !short_pane && !app.reduced_motion {
        app.motion.cur_dock
    } else { 0.0 };
    let input_h=editor_h+max(0.0,57.0-editor_h)*(if welcome { 1.0 } else { phase });
    let settling=max(0.0,(h-app.motion.dock_header-6.0-51.0-max(57.0,editor_h)+bottom_space)*0.5-16.0)*phase;
    let ready=backend_is_ready(app,backend);
    let zh=app.zh_locale;
    let pane = kgpui::div(uid())
        .flex_col().flex_1().w_full().h_full().min_w(0).min_h(0).overflow_hidden()
        .bg(th.bg_canvas);

    let _ = ui.container(parent, pane) { u, root =>
        if multi && is_focused_group && task_review_open(app,session_id) {
            task_review_panel(u,root,app,th,pane_w,purple);
            return;
        }
        let sc_id = scroll_id_for_group(group);
        let sc_handle = scroll_handle_for_group(app, group);
        let pad_x: f32 = if compact { 14.0 } else { 28.0 };

        if empty_thread {
            let _ = u.container(root,kgpui::div(sc_id).flex_col().flex_1().w_full().min_h(0).min_w(0)
                .items_center().justify_end().overflow_hidden().on_click(ACT_FOCUS_GROUP_BASE+group)
                .accessible(kgpui::Role.Region),"Chat Empty State") { u2,top =>
                if welcome {
                    let _=u2.container(top,kgpui::div(uid()).w_full().px(composer_inset(pane_w)).items_center().flex_col().pb(2)) { v,wrap =>
                        let wi=find_worktree_idx(app,app.active_worktree_id);
                        let title=if wi>=0 && app.worktrees[wi].name.len>0 { app.txt(app.worktrees[wi].name) } else { tr(zh,"打开项目","Open project") };
                        let proj_open = grok_pop.kind == GROK_POP_PROJECT && grok_pop.group == group;
                        let env_open = grok_pop.kind == GROK_POP_ENV && grok_pop.group == group;
                        let _=v.container(wrap,kgpui::div(uid()).flex_row().items_center().w_full().max_w(608).h(26).px(6).gap(2)) { a,row =>
                            let _=a.container(row,kgpui::div(COMPOSER_PROJECT_BTN+group).flex_row().items_center().h(26).gap(4).px(6).rounded(6)
                                .bg(if proj_open { th.bg_hover } else { rgba(0,0,0,0) })
                                .hover(th.bg_hover).pressed(th.bg_active).aria_expanded(proj_open)
                                .on_click(if wi>=0 { ACT_GROK_PROJECT } else { ACT_OPEN_FOLDER }),"Choose workspace") { b,project =>
                                let _=b.child(project,kgpui::div(uid()).max_w(min(265.0,pane_w-198.0)).text_size(14).text_color(if proj_open { th.ink_primary } else { th.ink_secondary }).truncate(),title);
                                let _=el_icon(b,project,ICON_CHEVRON_DOWN,11,if proj_open { th.ink_primary } else { th.ink_muted });
                            };
                            let _=a.container(row,kgpui::div(COMPOSER_ENV_BTN+group).flex_row().items_center().gap(5).h(26).px(6).rounded(6)
                                .bg(if env_open { th.bg_hover } else { rgba(0,0,0,0) })
                                .hover(th.bg_hover).pressed(th.bg_active).aria_expanded(env_open)
                                .on_click(ACT_GROK_ENV),"Worktrees") { b,device =>
                                let _=el_icon(b,device,ICON_LAPTOP,14,if env_open { th.ink_primary } else { th.ink_muted });
                                let _=el_nowrap(b,device,tr(zh,"这台 Mac","This Mac"),14,if env_open { th.ink_primary } else { th.ink_muted });
                                let _=el_icon(b,device,ICON_CHEVRON_DOWN,11,if env_open { th.ink_primary } else { th.ink_muted });
                            };
                        };
                    };
                }
            };
        } else {
            let _ = u.container(root, kgpui::div(sc_id).track_scroll(sc_handle)
                .flex_col().items_center().flex_1().w_full().min_w(0).min_h(0).px(pad_x).py(20).overflow_hidden()
                .accessible(kgpui::Role.Region).on_click(ACT_FOCUS_GROUP_BASE + group), "Chat Transcript") { u2, sc_wrap =>
                let _ = u2.container(sc_wrap, kgpui::div(uid())
                    .flex_col().w_full().max_w(784).min_w(0).gap(20)) { u3, feed =>

                    for m in app.messages {
                        if m.session_id != session_id { continue; }
                        let m_body = if is_streaming && app.streams[ji].msg_id == m.id && app.streams[ji].answer.len > 0 {
                            app.streams[ji].answer.data[..app.streams[ji].answer.len]
                        } else if is_streaming && app.streams[ji].think_id == m.id {
                            app.streams[ji].thinking.data[..app.streams[ji].thinking.len]
                        } else { app.txt(m.body) };
                        let m_title = app.txt(m.title);
                        let m_meta = app.txt(m.meta);

                        match m.kind {
                            UserPrompt => {
                                let _ = u3.container(feed, kgpui::div(uid()).flex_row().justify_end().w_full().min_w(0)) { u4, row =>
                                    var bub_el = kgpui::div(uid())
                                        .flex_col().max_w(580).min_w(0).px(14).py(10).gap(5)
                                        .rounded(18).overflow_hidden()
                                        .bg(th.user_bubble);
                                    if !th.dark { bub_el = bub_el.border_1().border_color(th.border_subtle); }
                                    let _ = u4.container(row, bub_el) { u5, bub =>
                                        sent_attachments(u5,bub,app,th,group,session_id,m.id);
                                        let _ = u5.child(bub, kgpui::div(uid()).text_color(th.ink_primary).text_size(15).line_height(24).font_weight(400).text_left().min_w(0).whitespace_normal(), m_body);
                                        if m.kar_turn > 0 {
                                            let _ = u5.container(bub, kgpui::div(uid()).flex_row().items_center().justify_end().gap(8).pt(2)) { u6, foot =>
                                                let _ = el_nowrap(u6, foot, str("turn #", m.kar_turn), FS_MICRO, th.ink_faint, 400);
                                                let _ = u6.container(foot, kgpui::div(uid()).px(7).py(2).rounded_full().bg(th.pill_bg).hover(th.pill_hover).pressed(th.pill_pressed).on_click(ACT_ROLLBACK_MSG_BASE + m.id), "Rollback Turn") { u7, rb =>
                                                    let _ = el_nowrap(u7, rb, tr(app.zh_locale, "回滚", "Rollback"), FS_MICRO, th.ink_secondary, 500);
                                                };
                                            };
                                        }
                                    };
                                };
                            },
                            ReasoningFold => {
                                let _ = u3.container(feed, kgpui::div(uid())
                                    .flex_col().w_full().min_w(0).gap(6)
                                    .on_click(ACT_TOGGLE_MSG_BASE + m.id), "Toggle Reasoning") { u4, fold =>
                                    let _ = u4.container(fold, kgpui::div(uid())
                                        .flex_row().items_center().gap(6)) { u5, hdr =>
                                        let lbl: u8[>..] = if m_title.len > 0 { str(m_title) } else if m_meta.len > 0 { str(tr(zh, "已思考 ", "Thought for "), m_meta) } else { str(tr(zh, "思考过程", "Thought process")) };
                                        let _ = u5.container(hdr, kgpui::div(uid()).flex_row().items_center().gap(5).px(8).py(3).rounded(6).hover(th.bg_hover).pressed(th.bg_active)) { u6, pill =>
                                            let _ = el_nowrap(u6, pill, lbl, FS_SMALL, th.ink_muted, 500);
                                            let _ = el_icon(u6, pill, if m.expanded { ICON_CHEVRON_DOWN } else { ICON_CHEVRON_RIGHT }, 11, th.ink_faint);
                                        };
                                    };
                                    if m.expanded && m_body.len > 0 {
                                        let _ = u4.container(fold, kgpui::div(uid()).w_full().pl(12).ml(8).py(4).border_l_1().border_color(th.border)) { u5, rb =>
                                            let _ = el_text(u5, rb, m_body, FS_SMALL, th.ink_muted, 400, false);
                                        };
                                    }
                                };
                            },
                            ToolRow => {
                                let _ = u3.container(feed, kgpui::div(uid()).flex_col().w_full().min_w(0).gap(4)) { u4, twrap =>
                                    let _ = u4.container(twrap, kgpui::div(uid())
                                        .flex_row().items_center().justify_between().w_full().min_w(0).h(28).px(8).gap(8).rounded(8).overflow_hidden()
                                        .bg(if m.expanded { th.bg_surface } else { rgba(0, 0, 0, 0) })
                                        .hover(th.bg_hover).pressed(th.bg_active).on_click(ACT_TOGGLE_MSG_BASE + m.id), str("Tool: ", m_title, " ", m_body)) { u5, trw =>
                                        let _ = u5.container(trw, kgpui::div(uid()).flex_row().items_center().gap(7).flex_1().min_w(0)) { u6, l =>
                                            let _ = el_icon(u6, l, ICON_TERMINAL, 13, th.ink_muted);
                                            let _ = el_nowrap(u6, l, m_title, FS_SMALL, th.ink_primary, 500);
                                            let _ = el_label_grow(u6, l, m_body, FS_MONO, th.ink_muted, 400);
                                        };
                                        let _ = u5.container(trw, kgpui::div(uid()).flex_row().items_center().gap(6).flex_shrink_0()) { u6, r =>
                                            if m_meta.len > 0 {
                                                let meta_col = if m_meta[0] == '+' { th.git_added } else if m_meta[0] == '-' { th.git_deleted } else { th.ink_faint };
                                                let _ = el_nowrap(u6, r, m_meta, FS_XS, meta_col, 500);
                                            }
                                            let _ = el_icon(u6, r, if m.expanded { ICON_CHEVRON_DOWN } else { ICON_CHEVRON_RIGHT }, 11, th.ink_faint);
                                        };
                                    };
                                    if m.expanded {
                                        let _ = u4.container(twrap, kgpui::div(uid())
                                            .flex_col().w_full().min_w(0).px(12).py(9).rounded(8)
                                            .bg(th.code_bg).border_1().border_color(th.border_subtle)) { u5, det =>
                                            let det_line: u8[>..] = if m_meta.len > 0 { str(m_title, " · ", m_body, "  (", m_meta, ")") } else { str(m_title, " · ", m_body) };
                                            let _ = el_text(u5, det, det_line, FS_MONO, th.ink_secondary, 400, false);
                                        };
                                    }
                                };
                            },
                            ToolApproval => {
                                let pending=m.approval_state==0;
                                let blocked=perm==PermissionMode.PlanOnly;
                                let title=if pending { m_title } else { tr(app.zh_locale,"本地命令","Local command") };
                                let _ = u3.container(feed, kgpui::div(uid())
                                    .flex_col().w_full().min_w(0).p(14).gap(10).rounded(14).overflow_hidden()
                                    .bg(th.bg_surface).border_1().border_color(if pending { th.border_strong } else { th.border_subtle })) { u4, card =>
                                    let _ = u4.container(card, kgpui::div(uid()).flex_row().items_center().justify_between().w_full().min_w(0).gap(6)) { u5, hdr =>
                                        let _ = u5.container(hdr, kgpui::div(uid()).flex_row().items_center().gap(7).flex_1().min_w(0)) { u6, l =>
                                            let _ = el_icon(u6, l, ICON_SHIELD, 15, if pending { th.amber } else { th.ink_muted });
                                            let _ = el_label_grow(u6, l, title, FS_BODY, th.ink_primary, 550);
                                        };
                                        let _=u5.child(hdr,kgpui::div(uid()).max_w(105).text_size(FS_SM).text_color(th.ink_muted).truncate(),m_meta);
                                    };
                                    let _ = u4.container(card, kgpui::div(uid()).w_full().min_w(0).px(12).py(9).rounded(8).bg(th.code_bg).border_1().border_color(th.border_subtle)) { u5, cb =>
                                        let _ = el_text(u5, cb, str("$ ", m_body), FS_MONO, th.ink_primary, 400, false);
                                    };
                                    if pending {
                                        if blocked {
                                            let _=el_text(u4,card,tr(app.zh_locale,"仅规划模式下无法执行命令","Commands are disabled in plan mode"),FS_SM,th.ink_muted);
                                        }
                                        let _ = u4.container(card, kgpui::div(uid()).w_full().flex_row().items_center().gap(8)) { u5, btns =>
                                            let _=u5.child(btns,kgpui::div(uid()).flex_1().min_w(0),"");
                                            let _ = el_pill_btn(u5, btns, tr(app.zh_locale, "拒绝", "Reject"), 0, th, ACT_REJECT_MSG_BASE + m.id, false, false, 28, "Reject");
                                            let _ = el_pill_btn(u5, btns, tr(app.zh_locale, "允许执行", "Approve & Run"), ICON_CHECK, th, if blocked { 0 } else { ACT_APPROVE_MSG_BASE + m.id }, true, false, 28, "Approve & Run");
                                        };
                                    } else {
                                        let st_s = if m.approval_state == 1 { tr(app.zh_locale, "已批准执行", "Approved & executed") } else { tr(app.zh_locale, "已拒绝执行", "Rejected") };
                                        let _ = el_nowrap(u4, card, st_s, FS_SMALL, if m.approval_state == 1 { th.ready } else { th.ink_faint }, 500);
                                    }
                                };
                            },
                            SetupHint => {
                                let _ = u3.container(feed, kgpui::div(uid())
                                    .flex_col().w_full().min_w(0).p(15).gap(10).rounded(R_XL).overflow_hidden()
                                    .bg(th.bg_surface).border_1().border_color(th.border)) { u4, card =>
                                    let _ = u4.container(card, kgpui::div(uid()).flex_row().items_center().gap(7).min_w(0)) { u5, hdr =>
                                        let _ = el_icon(u5, hdr, ICON_SETTINGS, 14, th.needs_you);
                                        let _ = el_label_grow(u5, hdr, m_title, FS_BODY, th.ink_primary, 600);
                                    };
                                    let _ = el_text(u4, card, m_body, FS_SMALL, th.ink_muted, 400, false);
                                    let _ = u4.container(card, kgpui::div(uid()).flex_row().items_center().gap(8)) { u5, row =>
                                        let _ = el_pill_btn(u5, row, tr(app.zh_locale, "配置 Provider", "Provider Settings"), ICON_SETTINGS, th, ACT_NAV_SETTINGS, true, false, 28);
                                        let _ = el_pill_btn(u5, row, tr(app.zh_locale, "重新扫描", "Rescan"), ICON_REFRESH, th, ACT_REFRESH_PROVIDERS, false, false, 28);
                                    };
                                };
                            },
                            SystemNote => {
                                if m.task_group>0 {
                                    task_group_rows(u3,feed,app,th,m);
                                    continue;
                                }
                                let _ = u3.container(feed, kgpui::div(uid())
                                    .flex_col().w_full().min_w(0).px(14).py(11).gap(6).rounded(R_XL).overflow_hidden()
                                    .bg(th.bg_surface).border_1().border_color(th.border_subtle)) { u4, card =>
                                    let _ = u4.container(card, kgpui::div(uid()).flex_row().items_center().justify_between().w_full().min_w(0).gap(6)) { u5, hdr =>
                                        let _ = u5.container(hdr, kgpui::div(uid()).flex_row().items_center().gap(7).flex_1().min_w(0)) { u6, l =>
                                            let _ = el_icon(u6, l, provider_icon(m.provider), 13, provider_color(m.provider, th));
                                            let _ = el_label_grow(u6, l, m_title, FS_SMALL, th.ink_primary, 600);
                                        };
                                        if m_meta.len > 0 { let _ = el_nowrap(u5, hdr, m_meta, FS_MICRO, th.ink_faint, 400); }
                                    };
                                    if m_body.len > 0 {
                                        let _ = el_text(u4, card, m_body, FS_BODY, th.ink_secondary, 400, false);
                                    }
                                };
                            },
                            AssistantText => {
                                let is_streaming_here = is_streaming && str_eq(app.txt(m.timestamp), "streaming");
                                let _ = u3.container(feed, kgpui::div(uid())
                                    .flex_col().w_full().min_w(0).gap(6).py(2)) { u4, blk =>
                                    let _ = u4.child(blk, kgpui::div(uid()).text_color(th.ink_primary).text_size(15).line_height(24).font_weight(400).text_left().min_w(0).whitespace_normal(), m_body);
                                    if is_streaming_here {
                                        let _ = u4.container(blk, kgpui::div(uid()).flex_row().items_center().gap(8).pt(2)) { u5, st =>
                                            let _ = el_spinner(u5, st, 13, th.ink_secondary);
                                            let _ = el_nowrap(u5, st, tr(app.zh_locale, "思考中…", "Thinking…"), FS_SMALL, th.ink_muted, 500);
                                        };
                                    } else if app.txt(m.timestamp).len > 0 && !str_eq(app.txt(m.timestamp), "now") {
                                        let stamp = app.txt(m.timestamp);
                                        let info = if str_eq(stamp,"stopped") { tr(app.zh_locale,"已停止","Stopped") }
                                            else if str_eq(stamp,"error") { tr(app.zh_locale,"回复未完成","Incomplete response") } else { stamp };
                                        let _ = el_nowrap(u4,blk,info,FS_MICRO,if str_eq(stamp,"error") { th.danger } else { th.ink_faint },400);
                                    }
                                };
                            },
                        }
                    }
                };
            };
        }

        let comp_px=composer_inset(pane_w);
        build_composer(u,root,app,th,group,session_id,pane_w,empty_thread,welcome,phase,input_h,settling);
        if welcome {
            let _=u.container(root,kgpui::div(uid()).flex_col().items_center().w_full().px(comp_px).flex_1().min_h(0).pb(bottom_space)
                .overflow_hidden().on_click(ACT_FOCUS_GROUP_BASE+group)) { u2,lower =>
                if is_focused_group {
                    let _=u2.container(lower,kgpui::div(uid()).flex_row().pt(12).max_w(608).w_full().gap(8).min_w(0).overflow_hidden()) { v,row =>
                        let plan=perm==PermissionMode.PlanOnly;
                        let label=if plan { tr(zh,"仅规划","Plan only") } else { tr(zh,"规划新想法","Plan an idea") };
                        let _=v.container(row,kgpui::div(uid()).flex_row().items_center().h(28).gap(3).pl(10).pr(6).rounded_full().border_1().border_color(th.border)
                            .bg(if plan { th.bg_active } else { rgba(0,0,0,0) }).hover(th.bg_hover).pressed(th.bg_active).on_click(ACT_PLAN_MODE),label) { a,chip =>
                            let _=el_nowrap(a,chip,label,14,th.ink_secondary,418);
                            if !compact { let _=el_nowrap(a,chip,"⇧Tab",14,th.ink_muted); }
                        };
                        let _=v.container(row,kgpui::div(9620).flex_row().items_center().h(28).px(9).rounded_full().border_1()
                            .border_color(lerp_rgba(th.border,purple,mix*0.55)).bg(lerp_rgba(th.bg_canvas,purple,mix*0.12))
                            .hover(th.bg_hover).pressed(th.bg_active).aria_selected(multi).on_click(if multi { ACT_TASK_EXIT } else { ACT_MULTITASK }),
                            if multi { "Exit multitask" } else { "Multitask" }) { a,chip =>
                            let _=el_nowrap(a,chip,tr(zh,"多任务","Multitask"),14,lerp_rgba(th.ink_secondary,purple,mix),418);
                        };
                        if !ready && pane_w>478 { let _=el_icon_btn(v,row,ICON_SETTINGS,th,ACT_NAV_SETTINGS,false,27,14,"Set up a provider"); }
                    };
                }
            };
        } else if empty_thread && !ready && room>=146 {
            let _=u.container(root,kgpui::div(uid()).w_full().items_center().justify_center().pb(8)) { u2,foot =>
                let _=el_pill_btn(u2,foot,tr(zh,"配置模型","Set up a provider"),ICON_SETTINGS,th,ACT_NAV_SETTINGS);
            };
        }
    };
}

fn task_review_panel(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32,purple:kgpui::Rgba) {
    let zh=app.zh_locale;
    let p=app.task_preview;
    let blocked=task_blocker(app,p);
    let _=ui.container(parent,kgpui::div(9622).track_scroll(kgpui::scroll_handle(9622))
        .flex_col().flex_1().w_full().min_h(0).items_center().px(if width<460 { 12 } else { 24 }).py(18).overflow_hidden()) { u,scroll =>
        let _=u.child(scroll,kgpui::div(uid()).flex_1().min_h(0));
        let _=u.container(scroll,kgpui::div(uid()).flex_col().w_full().max_w(608).min_w(0).flex_shrink_0().p(14)
            .gap(12).bg(th.bg_composer).rounded(18).border_1().border_color(th.border)) { v,box =>
            let _=v.container(box,kgpui::div(uid()).flex_row().w_full().items_center().gap(8)) { w,title =>
                let _=el_icon(w,title,ICON_TASKS,16,purple);
                let _=el_label_grow(w,title,str(tr(zh,"确认任务","Review tasks"),"  ",p.count),15,th.ink_primary,600);
                let _=el_nowrap(w,title,permission_label(p.permission,zh),13,th.ink_muted);
            };
            let _=el_text(v,box,str(backend_name(p.backend),"  ·  ",app.txt(p.model),"  ·  ",path_basename(active_worktree_dir(app))),13,th.ink_secondary,400,false);
            let _=v.container(box,kgpui::div(uid()).flex_col().w_full().min_w(0).gap(4)) { w,list =>
                for i in p.count {
                    let _=w.container(list,kgpui::div(uid()).flex_row().items_start().w_full().min_w(0).gap(10).py(3)) { z,row =>
                        let _=el_nowrap(z,row,str(i+1,"."),14,th.ink_muted);
                        let _=z.container(row,kgpui::div(uid()).flex_col().flex_1().min_w(0)) { a,text =>
                            let _=el_text(a,text,task_line(p,i),14,th.ink_primary,400,false);
                        };
                    };
                }
            };
            let _=el_text(v,box,if blocked.len>0 { blocked } else { tr(zh,"每项任务将单独发给所选模型。所有对话共享当前工作树，命令行工具沿用自身权限。","Each task will be sent to the selected model in a separate chat. All tasks share this worktree. CLI tools retain their own permissions.") },
                13,if blocked.len>0 { th.amber } else { th.ink_muted },400,false);
            let _=v.container(box,kgpui::div(uid()).flex_row().justify_end().w_full().gap(8)) { w,row =>
                let _=el_pill_btn(w,row,tr(zh,"返回编辑","Edit"),0,th,ACT_TASK_EDIT,false,false,28,"Edit tasks",9623);
                let _=el_pill_btn(w,row,tr(zh,"开始任务","Start tasks"),0,th,if blocked.len==0 { ACT_TASK_START } else { 0 },true,false,28,"Start tasks",9624);
            };
        };
        let _=u.child(scroll,kgpui::div(uid()).flex_1().min_h(0));
    };
}

fn task_group_rows(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,m:ChatMsg) {
    let zh=app.zh_locale;
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).p(10).gap(4).rounded(12)
        .bg(th.bg_composer).border_1().border_color(th.border_subtle)) { u,box =>
        let _=u.container(box,kgpui::div(uid()).flex_row().items_center().w_full().px(6).gap(10).h(28)) { v,header =>
            let _=el_nowrap(v,header,app.txt(m.title),14,th.ink_primary,600);
            let _=el_label_grow(v,header,app.txt(m.meta),13,th.ink_muted);
        };
        for s in app.sessions {
            if s.task_group!=m.task_group { continue; }
            let job=stream_index(app,s.id);
            let busy=!s.task_finished && job>=0 && app.streams[job].kar_turn==1;
            let state=if busy { tr(zh,"运行中","Running") } else if s.task_status==AgentStatus.Ready { tr(zh,"已完成","Done") }
                else if s.task_status==AgentStatus.Idle { tr(zh,"已停止","Stopped") } else { tr(zh,"失败","Failed") };
            let _=u.container(box,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).gap(4)) { v,row =>
                let _=v.container(row,kgpui::div(uid()).flex_row().flex_1().min_w(0).items_center().gap(8).h(34).px(6).rounded(7)
                    .hover(th.bg_hover).pressed(th.bg_active).on_click(ACT_SELECT_SESS_BASE+s.id),str("Open task: ",app.txt(s.title))) { w,item =>
                    if busy { let _=el_spinner(w,item,13,th.working); } else { let _=el_status_dot(w,item,s.status,th); }
                    let _=el_label_grow(w,item,app.txt(s.title),14,th.ink_secondary);
                    let _=el_nowrap(w,item,state,13,th.ink_muted);
                    let _=el_icon(w,item,ICON_CHEVRON_RIGHT,12,th.ink_muted);
                };
                if busy { let _=el_icon_btn(v,row,ICON_STOP,th,ACT_STOP_TASK_BASE+s.id,false,26,13,str("Stop task: ",app.txt(s.title))); }
            };
        }
    };
}
