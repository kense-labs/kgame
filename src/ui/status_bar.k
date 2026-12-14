namespace kwrok;
import kgpui;
import std;

let STATUS_TOOLS:i64=88000200;

fn build_status_bar(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, eff: EffectiveLayout) {
    if !app.show_status_bar { return; }

    let bar = kgpui::div(uid())
        .flex_row().items_center().justify_between()
        .w_full().h(STATUSBAR_H).px(14).gap(12).flex_shrink_0().overflow_hidden()
        .bg(th.bg_shell);

    // Let secondary labels use the space left by the primary status
    // controls. Growing the window must never relocate a button in one step.
    let model_width=clamp(app.viewport_w-700.0,0.0,196.0);
    let branch_width=clamp(app.viewport_w-650.0,96.0,180.0);
    let running = live_terminal_count(app,app.active_worktree_id);
    let sid = if app.top_view == TopView.Workspace { active_session_id(app) } else { -1 };
    let b = chat_backend(app,sid);
    let ready = backend_is_ready(app, b);
    let prov = backend_to_provider(b);
    let chosen = chat_model_span(app,sid);
    let model_s = if chosen.len > 0 { app.txt(chosen) } else { backend_default_model(b) };
    let _ = ui.container(parent, bar) { u, row =>
        let _ = u.container(row, kgpui::div(uid()).flex_row().items_center().gap(14).flex_1().min_w(0).overflow_hidden()) { u2, left =>
            let _ = u2.container(left, kgpui::div(STATUS_TOOLS+0).flex_row().items_center().gap(6).h(20).px(2).rounded(4).hover(th.bg_hover).flex_shrink_0().on_click(ACT_NAV_SETTINGS), "Active Provider Status") { u3, pchip =>
                let _ = el_icon(u3, pchip, provider_icon(prov), 13, th.ink_muted);
                if app.streams.len > 0 { let _ = el_spinner(u3,pchip,10,th.working); let _ = el_nowrap(u3,pchip,str(app.streams.len),FS_XS,th.ink_secondary,500); }
                else if !ready { let _=el_status_dot(u3,pchip,AgentStatus.Idle,th); }
                let _ = el_nowrap(u3, pchip, backend_name(b), FS_XS, th.ink_secondary, 400);
                if model_width>0 {
                    let _ = u3.child(pchip,kgpui::div(uid()).max_w(model_width).text_size(FS_XS).text_color(th.ink_muted).whitespace_nowrap().truncate(),str("· ",model_s));
                }
            };

            let _ = u2.container(left, kgpui::div(STATUS_TOOLS+1).flex_row().items_center().gap(6).h(20).px(2).rounded(4).hover(th.bg_hover).flex_shrink_0().on_click(ACT_TOGGLE_FLOATING_TERM), "PTY Status") { u3, pty =>
                let _ = el_icon(u3, pty, ICON_TERMINAL, 12, th.ink_muted);
                if running>0 { let _ = el_status_dot(u3,pty,AgentStatus.Ready,th); }
                let label: u8[>..] = if running > 0 { str("zsh · ",running) } else { tr(app.zh_locale,"终端","Terminal") };
                let _ = el_nowrap(u3, pty, label, FS_XS, th.ink_muted, 400);
            };

            if app.viewport_w>=720 {
                let _ = el_nowrap(u2, left, str(app.kar_total_chats,tr(app.zh_locale," 个对话",if app.kar_total_chats==1 { " chat" } else { " chats" })), FS_XS, th.ink_faint, 400);
            }
            let _ = el_icon_btn(u2, left, ICON_REFRESH, th, ACT_REFRESH_PROVIDERS, false, 18, 11, "Refresh Providers",STATUS_TOOLS+5);
        };

        let _ = u.container(row, kgpui::div(uid()).flex_row().items_center().gap(10).flex_shrink_0()) { u2, right =>
            let widx = find_worktree_idx(app, app.active_worktree_id);
            if widx >= 0 {
                let wt = app.worktrees[widx];
                let _ = u2.container(right, kgpui::div(STATUS_TOOLS+2).flex_row().items_center().gap(4).flex_shrink_0().px(4).h(20).rounded(4).hover(th.bg_hover).pressed(th.bg_active).on_click(ACT_NAV_TASKS), "View Changes") { u3, br =>
                    let _ = el_icon(u3, br, ICON_BRANCH, 11, th.ink_faint);
                    let _ = u3.child(br,kgpui::div(uid()).max_w(branch_width).text_size(FS_XS).text_color(th.ink_muted).whitespace_nowrap().truncate(),app.txt(wt.branch));
                    if wt.changed_files > 0 {
                        let _ = el_nowrap(u3, br, str("· ", wt.changed_files), FS_XS, th.ink_faint, 400);
                    }
                };
            }
            if app.companion_running {
                let _ = u2.container(right, kgpui::div(STATUS_TOOLS+3).flex_row().items_center().gap(4).flex_shrink_0().on_click(ACT_NAV_MOBILE), "Mobile Companion Status") { u3, mb =>
                    let _ = el_status_dot(u3, mb, AgentStatus.Ready, th);
                    let _ = el_nowrap(u3, mb, str(":", app.companion_port), FS_XS, th.ready, 500);
                };
            }
            let _ = u2.container(right, kgpui::div(STATUS_TOOLS+4)
                .flex_row().items_center().justify_center().w(20).h(20).rounded(6).flex_shrink_0()
                .bg(if app.floating_terminal_open { th.codex_accent_soft } else { th.pill_bg })
                .border_1().border_color(if app.floating_terminal_open { th.codex_accent_border } else { th.border_subtle })
                .hover(th.pill_hover).pressed(th.pill_pressed)
                .on_click(ACT_TOGGLE_FLOATING_TERM), "Toggle Floating Terminal") { u3, fp =>
                let _ = el_icon(u3, fp, ICON_FLOATING_PANEL, 12, if app.floating_terminal_open { th.codex_accent } else { th.ink_secondary });
            };
        };
    };
}
