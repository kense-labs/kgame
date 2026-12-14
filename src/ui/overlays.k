namespace kwrok;
import kgpui;
import math;
import std;
import src.ui.jump_palette;

// Orca Overlays × OpenAI Codex Tactile Sheets, Floating Popovers, Gliding Segmented Controls & Pill Toast:
// 1. Popovers (+ New Tab, Permission Mode, Provider/Model Switcher) — rounded-14 + shadow_lg + active checkmarks
// 2. Floating Real PTY Terminal Drawer (`⌘⌥A`) — rounded-16 + shadow_2xl + capsule controls + ⌘⌥A keycap
// 3. `Create worktree` Sheet Modal — rounded-18 + shadow_2xl + spring-gliding segmented Create From + spring Switch + capsule CTA
// 4. Command Palette (`⌘K`) — rounded-18 + shadow_2xl + cobalt selection highlight + keycaps
// 5. Codex Pill Toast (`rounded_full`)

fn menu_y(anchor: kgpui::Rect, height: f32, viewport: f32, progress: f32) -> f32 {
    let gap = 7.0*progress;
    if anchor.y-height >= 15.0 { return anchor.y-height-gap; }
    return clamp(anchor.y+anchor.h+gap,8.0,max(8.0,viewport-height-8.0));
}

fn build_popovers(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme) {
    let any_open = app.review.options>=0 || app.context_tab>0 || app.create_tab_menu_open || app.permission_menu_open || app.model_menu_open;
    if any_open {
        var backdrop = kgpui::div(uid())
            .absolute().top(0).left(0).size_full()
            .accessible(kgpui::Role.Button)
            .on_click(ACT_CLOSE_POPOVERS);
        backdrop.cursor = kgpui::CursorStyle.Arrow;
        let _ = ui.child(parent, backdrop, "", "Dismiss Popover");
    }

    if app.review.options>=0 { review_options(ui,parent,app,th); return; }
    if app.context_tab>0 { build_tab_context(ui,parent,app,th); return; }
    if app.create_tab_menu_open && app.motion.cur_create_tab_pop>0.03 {
        build_new_tab_menu(ui,parent,app,th);
    }

    let owner=model_owner(app);
    let fading=!any_open && owner>=0;
    if (app.permission_menu_open || fading) && app.motion.cur_perm_pop>0.001 { permission_popup(ui,parent,app,th); }
    if (app.model_menu_open || (fading && owner==app.model_menu.owner)) && app.motion.cur_model_pop>0.001 { model_popup(ui,parent,app,th); }
}

fn build_floating_terminal_drawer(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme) {
    let p = app.motion.cur_floating_drawer;
    if p < 0.03 { return; }
    let key = -app.active_worktree_id;
    let i = terminal_index(app,key);
    if i < 0 { return; }
    let running = app.terminals[i].running;
    let h = 240.0;
    let bottom_off = 32.0 - (1.0 - p) * 250.0;
    let layout=compute_effective_layout(app);
    let lw=layout.left_w;
    let rw=layout.right_w;
    let cw = max(360.0, app.viewport_w - lw - rw);
    let drawer_w = min(748.0, max(340.0, cw - 32.0));
    let left_off = clamp(lw + (cw - drawer_w) / 2.0, 16.0, max(16.0, app.viewport_w - drawer_w - 16.0));

    var drw_el = kgpui::div(uid())
        .absolute().bottom(bottom_off).left(left_off).w(drawer_w).h(h)
        .flex_col().rounded(R_XL).overflow_hidden().opacity(p)
        .bg(th.editor_surface).border_1().border_color(th.border_strong).track_pointer()
        .accessible(kgpui::Role.Region);
    if p >= 0.92 { drw_el = drw_el.shadow_2xl(); }

    let _ = ui.container(parent, drw_el, "Floating Terminal Drawer") { u, box =>
        let _ = u.container(box, kgpui::div(uid())
            .flex_row().items_center().justify_between().w_full().h(34).px(12).flex_shrink_0()
            .rounded_tl(R_XL).rounded_tr(R_XL)
            .bg(th.bg_app_canvas).border_b_1().border_color(th.border_subtle)) { u2, hdr =>
            let _ = u2.container(hdr, kgpui::div(uid()).flex_row().items_center().gap(7).flex_1().min_w(0)) { u3, l =>
                let _ = el_status_dot(u3, l, if running { AgentStatus.Ready } else { AgentStatus.Idle }, th);
                let _ = el_label_grow(u3, l, str("zsh · ",path_basename(app.terminals[i].cwd_bytes)), FS_SMALL, th.ink_primary, 600);
            };
            let _ = u2.container(hdr, kgpui::div(uid()).flex_row().items_center().gap(5).flex_shrink_0()) { u3, r =>
                let _ = el_pill_btn(u3, r, "^C", 0, th, terminal_action(PANE_LIMIT,ACT_PTY_CTRL_C), false, false, 22, "Floating Ctrl+C");
                let _ = el_pill_btn(u3, r, tr(app.zh_locale,"清屏","Clear"), 0, th, terminal_action(PANE_LIMIT,ACT_CLEAR_TERM), false, false, 22, "Floating Clear");
                if !running { let _ = el_icon_btn(u3,r,ICON_REFRESH,th,terminal_action(PANE_LIMIT,ACT_RESTART_PTY),false,22,12,"Restart drawer"); }
                let _ = el_icon_btn(u3, r, ICON_CLOSE, th, ACT_TOGGLE_FLOATING_TERM, false, 22, 11, "Close Floating Terminal");
            };
        };

        terminal_screen(u,box,app.terminals[i],th,PANE_LIMIT);

        let _ = u.container(box, kgpui::div(uid())
            .flex_row().items_center().justify_between().w_full().h(26).px(12).flex_shrink_0()
            .rounded_bl(R_XL).rounded_br(R_XL)
            .bg(th.bg_app_canvas).border_t_1().border_color(th.border_subtle)) { u2, ftr =>
            let _ = el_nowrap(u2, ftr, tr(app.zh_locale, "点击终端区域直接键入交互命令", "Click terminal area for direct live PTY keystrokes"), FS_MICRO, th.ink_faint, 400);
            let _ = el_kbd(u2, ftr, "⌘⌥A", th);
        };
    };
}

fn build_command_palette(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme) {
    let p = app.motion.cur_palette_modal;
    if p < 0.03 || app.picker==Picker.NewTab { return; }
    if app.picker==Picker.Jump {
        if app.palette_open { build_jump_palette(ui,parent,app,th,p); }
        return;
    }
    let zh = app.zh_locale;
    let title = match app.picker {
        NewTab => "",
        ReviewRecipient => tr(zh,"选择接收批注的会话或新智能体","Send notes to a chat or a new agent"),
        Pane => tr(zh,"在此面板打开智能体、终端或文件","Open an agent, terminal or file in this pane"),
        All => tr(zh, "搜索命令、对话、文件或工作树", "Search commands, chats, files and worktrees"),
        Jump => "",
        Files => tr(zh, "按文件名或路径查找，可添加 :行:列", "Find a file by name or path, optionally :line:column"),
        Mention => if app.file_picker { tr(zh,"搜索要附加的文件","Search files to attach") } else { tr(zh, "在对话中引用文件", "Mention a file in this chat") },
        Settings => tr(zh, "搜索设置", "Search settings"),
    };
    let width = min(590.0, app.viewport_w - 40.0);
    let top = min(108.0, app.viewport_h * 0.115) - 10.0 * (1.0-p);
    let _ = ui.container(parent, kgpui::div(uid()).absolute().top(0).left(0).size_full()
        .flex_col().items_center().pt(top).opacity(p).bg(th.scrim)) { u, scrim =>
        var dismiss = kgpui::div(uid()).absolute().top(0).left(0).size_full().accessible(kgpui::Role.Region).on_click(ACT_CLOSE_MODALS);
        dismiss.cursor = kgpui::CursorStyle.Arrow;
        let _ = u.child(scrim,dismiss,"","Dismiss Command Palette");
        var panel = kgpui::div(9320).relative().flex_col().w(width).rounded(14).overflow_hidden()
            .bg(th.dialog_surface).border_1().border_color(th.border_strong).track_pointer()
            .centered_scale(if app.reduced_motion { 1.0 } else { 0.98 + 0.02 * p }).accessible(kgpui::Role.Dialog);
        if p >= 0.92 { panel = panel.shadow_2xl(); }
        let _ = u.container(scrim,panel,"Command Palette Dialog") { u2, card =>
            let _ = u2.container(card,kgpui::div(uid()).flex_row().items_center().w_full().h(52).px(16).gap(10)
                .border_b_1().border_color(th.border_subtle)) { u3, hdr =>
                let _ = el_icon(u3,hdr,ICON_SEARCH,17,th.ink_secondary);
                let _ = u3.container(hdr,kgpui::div(uid()).flex_1().min_w(0)) { u4, col =>
                    let _ = el_editor_box(u4,col,ED_SEARCH,app,th,title,30,14,rgba(0,0,0,0),false);
                };
                if app.picker==Picker.Mention && app.file_picker {
                    let _=el_pill_btn(u3,hdr,tr(zh,"浏览…","Browse…"),0,th,ACT_FILE_BROWSE,false,false,26,"Browse Mac");
                }
                let _ = u3.container(hdr, kgpui::div(uid()).flex_row().items_center().justify_center().h(22).px(7).rounded(6).flex_shrink_0()
                    .bg(th.kbd_bg).border_1().border_color(th.border_subtle).hover(th.pill_hover).pressed(th.pill_pressed).on_click(ACT_CLOSE_MODALS), "Close Palette") { u4, esc =>
                    let _ = el_nowrap(u4, esc, "Esc", FS_XS, th.ink_muted, 500);
                };
            };
            let start = picker_start(app);
            let end = min(start + picker_capacity(app), app.pick_rows.len);
            let _ = u2.container(card,kgpui::div(uid()).flex_col().w_full().p(7).gap(2)) { u3, results =>
                for i in start..end {
                    let r = app.pick_rows[i];
                    let name = picker_text(app,r.label);
                    let detail = picker_text(app,r.detail);
                    let sel = i == app.palette_selected;
                    let _ = u3.container(results,kgpui::div(9330+i-start)
                        .flex_row().items_center().gap(10).w_full().min_w(0).h(34).px(11).rounded(R_MD).overflow_hidden()
                        .bg(if sel { th.bg_active } else { rgba(0,0,0,0) })
                        .hover(th.pill_hover).pressed(th.pill_pressed).accessible(kgpui::Role.MenuItem).aria_selected(sel)
                        .on_click(ACT_PICK_ROW+i-start),str(name,"  ",detail)) { u4, row =>
                        let _ = el_icon(u4,row,r.icon,15,if sel { th.ink_primary } else { th.ink_muted });
                        let _ = el_label_grow(u4,row,name,FS_BODY,if sel { th.ink_primary } else { th.ink_secondary },if sel { 550 } else { 400 });
                        if detail.len > 0 && !str_eq(detail,".") {
                            let _ = u4.child(row,kgpui::div(uid()).max_w(230).truncate().text_size(FS_SMALL).text_color(th.ink_muted),detail);
                        }
                        if sel { let _ = el_kbd(u4,row,"↵",th); }
                    };
                }
                if end == 0 {
                    let _ = u3.container(results,kgpui::div(uid()).flex_col().w_full().items_center().justify_center().h(86)) { u4, blank =>
                        let _ = el_nowrap(u4,blank,tr(zh,"没有匹配结果","No matching results"),FS_BODY,th.ink_muted);
                    };
                }
            };
            let _ = u2.container(card,kgpui::div(uid()).flex_row().items_center().gap(7).w_full().h(38).px(14)
                .border_t_1().border_color(th.border_subtle)) { u3, ft =>
                let _ = el_icon_btn(u3,ft,ICON_ARROW_LEFT,th,ACT_PICK_PREV,false,22,12,"Previous result");
                let _ = el_icon_btn(u3,ft,ICON_ARROW_RIGHT,th,ACT_PICK_NEXT,false,22,12,"Next result");
                let _ = el_label_grow(u3,ft,str(app.palette_selected+1," / ",app.pick_rows.len),FS_XS,th.ink_muted);
                if app.file_picker && app.picker==Picker.Mention {
                    let _=el_nowrap(u3,ft,tr(zh,"附加文件内容，发送前可预览","Attach contents · Preview before sending"),FS_SMALL,th.ink_primary,500);
                } else if app.picker==Picker.ReviewRecipient {
                    let _=el_nowrap(u3,ft,str(app.review_batch.len,tr(zh," 条批注   ↵ 发送"," notes   ↵ Send")),FS_SMALL,th.ink_primary,500);
                } else { let _ = el_nowrap(u3,ft,tr(zh,"↑ ↓ 选择     ↵ 确认","↑ ↓  Navigate      ↵  Select"),FS_XS,th.ink_muted); }
            };
        };
    };
}

// Codex Pill-Shaped Floating Toast Notification (`rounded_full`)
fn build_toast(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme) {
    let p = app.motion.cur_toast;
    if p < 0.03 || app.toast_text.len == 0 { return; }
    // Leave the docked chat controls free while transient messages are visible.
    let clearance=if model_owner(app)>=0 { min(app.viewport_h*0.47,app.motion.cur_composer_height+104.0) } else { 32.0 };
    var toast_el = kgpui::div(uid())
        .absolute().bottom(clearance + p * 8.0).right(18)
        .flex_row().items_center().gap(8).max_w(420).px(14).py(8).rounded_full().opacity(p)
        .bg(th.popover).border_1().border_color(if app.toast_is_warning { th.needs_you } else { th.border_strong })
        .accessible(kgpui::Role.Status);
    if p >= 0.92 { toast_el = toast_el.shadow_lg(); }
    let _ = ui.container(parent, toast_el, "Toast Notification") { u, box =>
        let _ = el_status_dot(u, box, if app.toast_is_warning { AgentStatus.NeedsYou } else { AgentStatus.Ready }, th);
        let _ = u.child(box, kgpui::div(uid()).max_w(376).text_color(th.ink_primary).text_size(FS_SMALL).font_weight(500).whitespace_nowrap().truncate(), app.txt(app.toast_text));
    };
}
