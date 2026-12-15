namespace kwrok;
import kgpui;
import math;
import std;

fn github_login_action(ui: kgpui::Elements&, parent: i64, th: Theme, act: i64, icon: i64, title: const u8[:], label: const u8[:], primary: bool) {
    let fg = if primary { th.accent_fg } else { th.ink_primary };
    let _ = ui.container(parent, kgpui::div(uid()).flex_row().items_center().justify_center().gap(6).flex_1().min_w(0).h(34).rounded(9)
        .bg(if primary { th.accent_bg } else { th.bg_surface }).border_1().border_color(if primary { th.accent_bg } else { th.border })
        .hover(if primary { th.accent_hover } else { th.bg_hover }).pressed(if primary { th.accent_pressed } else { th.bg_active })
        .focus_visible(th.focus_ring).accessible(kgpui::Role.Button).on_click(act), label) { u, btn =>
        let _ = el_icon(u, btn, icon, 14, fg);
        let _ = el_nowrap(u, btn, title, 13, fg, 500);
    };
}

fn github_login_form(ui: kgpui::Elements&, card: i64, app: AppState&, th: Theme, compact: bool) {
    let zh = app.zh_locale;
    let oauth = app.github_client_id.len > 0;
    let _ = ui.container(card, kgpui::div(uid()).flex_row().items_center().w_full().gap(8)) { u, row =>
        if oauth {
            github_login_action(u, row, th, ACT_GH_DEVICE, ICON_GITHUB,
                if compact { tr(zh, "浏览器登录", "Browser") } else { tr(zh, "在浏览器中登录", "Sign in via browser") },
                "Start GitHub Device Login", true);
        }
        github_login_action(u, row, th, ACT_GH_IMPORT_LOCAL, ICON_SHIELD_CHECK,
            if compact { tr(zh, "本机凭据", "Use local") } else { tr(zh, "使用本机凭据", "Use local credentials") },
            "Import Local GitHub Credentials", !oauth);
    };
    let _ = ui.container(card, kgpui::div(uid()).flex_col().w_full().gap(6)) { v, grp =>
        let _ = v.container(grp, kgpui::div(uid()).flex_row().items_center().justify_between().w_full().gap(6)) { w, row =>
            let _ = el_text(w, row, tr(zh, "或使用个人访问令牌", "Or use an access token"), 12, th.ink_secondary, 500);
            let _ = w.container(row, kgpui::div(uid()).flex_row().items_center().gap(4).h(23).px(4).rounded(6).hover(th.bg_hover)
                .pressed(th.bg_active).accessible(kgpui::Role.Button).on_click(ACT_GH_CREATE_TOKEN), "Create GitHub Token in Browser") { x, link =>
                let _ = el_nowrap(x, link, tr(zh, "创建令牌", "Create token"), 12, th.ink_primary, 500);
                let _ = el_icon(x, link, ICON_EXTERNAL_LINK, 11, th.ink_secondary);
            };
        };
        let _ = el_editor_box(v, grp, ED_GITHUB_TOKEN, app, th,
            tr(zh, "粘贴 GitHub 访问令牌", "Paste a GitHub access token"), 38, 13, th.bg_background, true);
    };
    let err = app.txt(app.github_account.error);
    if err.len > 0 {
        let _ = el_text(ui, card, err, 12, th.amber, 500, false);
    } else if app.viewport_h > 300 {
        let _ = ui.container(card, kgpui::div(uid()).flex_row().items_center().gap(6).w_full()) { v, note =>
            let _ = el_icon(v, note, ICON_SHIELD, 12, th.ink_muted);
            let _ = el_text(v, note, tr(zh, "令牌保存在这台 Mac 的钥匙串中。", "Tokens are stored in this Mac’s Keychain."), 12, th.ink_muted, 400, false);
        };
    }
}

fn github_client_form(ui: kgpui::Elements&, card: i64, app: AppState&, th: Theme) {
    let zh = app.zh_locale;
    let _ = el_text(ui, card, tr(zh, "在 GitHub 的开发者设置 → OAuth Apps 中打开应用，启用 Device Flow，再粘贴公开的 Client ID。", "In GitHub Developer settings → OAuth Apps, open your app, enable Device Flow and paste the public Client ID."), 13, th.ink_secondary, 400, false);
    let _ = el_editor_box(ui, card, ED_GITHUB_TOKEN, app, th, "OAuth App Client ID", 38, 13, th.bg_background, true);
    let err = app.txt(app.github_account.error);
    if err.len > 0 {
        let _ = el_text(ui, card, err, 12, th.amber, 500, false);
    } else if app.github_job.client_repair {
        let _ = el_text(ui, card, tr(zh, "保存将替换本机无效的 Client ID。请勿输入密钥或令牌。", "Saving replaces the invalid local Client ID. Never enter a secret or token."), 12, th.amber, 500, false);
    } else {
        let _ = el_text(ui, card, tr(zh, "仅保存在本机。请勿输入 Client Secret 或令牌。按 Esc 返回。", "Saved on this Mac only. Never enter a client secret or token. Press Esc to go back."), 12, th.ink_muted, 400, false);
    }
}

fn github_login_progress(ui: kgpui::Elements&, card: i64, app: AppState&, th: Theme) {
    let zh = app.zh_locale;
    let stage = app.github_job.stage;
    if stage == GitHubStage.Poll {
        let _ = el_text(ui, card, tr(zh, "仅在 github.com/login/device 输入以下设备码", "Enter this code only at github.com/login/device"), 13, th.ink_secondary, 400, false);
        let _ = ui.container(card, kgpui::div(uid()).flex_row().items_center().justify_center().w_full().gap(12).h(56).rounded(10)
            .bg(th.bg_background).border_1().border_color(th.border)) { u, row =>
            let _ = el_nowrap(u, row, app.txt(app.github_job.user_code), 22, th.ink_primary, 600);
            let _ = el_icon_btn(u, row, ICON_COPY, th, ACT_GH_COPY_CODE, false, 28, 14, "Copy GitHub Device Code");
        };
    }
    let status = if stage == GitHubStage.Poll { tr(zh, "等待 GitHub 授权…", "Waiting for GitHub approval…") }
        else if stage == GitHubStage.Device { tr(zh, "正在获取设备码…", "Requesting a device code…") }
        else if stage == GitHubStage.Cli || stage == GitHubStage.Keychain { tr(zh, "正在读取本机凭据…", "Checking local credentials…") }
        else { tr(zh, "正在验证 GitHub 账号…", "Verifying your GitHub account…") };
    let _ = ui.container(card, kgpui::div(uid()).flex_row().items_center().gap(8).w_full().h(22)) { u, row =>
        let _ = el_spinner(u, row, 14, th.ink_muted);
        let _ = el_text(u, row, status, 13, th.ink_secondary);
    };
}

fn build_github_login_modal(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme) {
    let p = app.motion.cur_github_modal;
    if p < 0.02 && !app.github_login_open { return; }
    let zh = app.zh_locale;
    let vis = clamp(p, 0.0, 1.0);
    let width = min(448.0, app.viewport_w - 24.0);
    let compact = width < 404.0 || app.viewport_h < 360.0;
    var shade = kgpui::div(uid()).absolute().top(0).left(0).size_full()
        .bg(th.scrim.with_alpha(th.scrim.alpha * vis)).flex_col().items_center().justify_center()
        .accessible(kgpui::Role.Dialog);
    shade.paint_only = !app.github_login_open;
    let _ = ui.container(parent, shade, "GitHub Sign-In Dialog") { u, scrim =>
        var dismiss = kgpui::div(uid()).absolute().top(0).left(0).size_full().accessible(kgpui::Role.Button).on_click(ACT_GH_CLOSE_LOGIN, false);
        dismiss.cursor = kgpui::CursorStyle.Arrow;
        let _ = u.child(scrim, dismiss, "", "Dismiss GitHub Login");
        let el = el_safe_shadow(kgpui::div(GITHUB_MODAL_NODE).flex_col().w(width)
            .p(if compact { 12 } else { 20 }).gap(if compact { 8 } else { 14 }).rounded(16).overflow_hidden()
            .bg(th.dialog_surface).border_1().border_color(th.border_strong), width, 340, 16, 32, -8, 0.28)
            .opacity(vis).centered_scale(if app.reduced_motion { 1.0 } else { 0.97 + 0.03 * vis })
            .track_pointer().accessible(kgpui::Role.Dialog);
        let _ = u.container(scrim, el, "GitHub Sign-In Card") { v, card =>
            let setup = app.github_job.client_setup;
            let _ = v.container(card, kgpui::div(uid()).flex_row().items_center().w_full().gap(10)) { w, row =>
                let _ = el_icon(w, row, ICON_GITHUB, 22, th.ink_primary);
                let title = if setup { tr(zh, "设置浏览器登录", "Set up browser sign-in") } else { tr(zh, "使用 GitHub 登录", "Sign in with GitHub") };
                let _ = el_label_grow(w, row, title, 16, th.ink_primary, 600);
                let _ = el_icon_btn(w, row, ICON_CLOSE, th, ACT_GH_CLOSE_LOGIN, false, 28, 13, "Close GitHub Login");
            };
            let stage = app.github_job.stage;
            if setup { github_client_form(v, card, app, th); }
            else if stage == GitHubStage.Idle { github_login_form(v, card, app, th, compact); }
            else { github_login_progress(v, card, app, th); }
            let _ = v.container(card, kgpui::div(uid()).flex_row().items_center().justify_end().w_full().gap(8)) { w, row =>
                if !setup && stage == GitHubStage.Idle && app.github_client_id.len == 0 {
                    let _ = w.container(row, kgpui::div(uid()).flex_row().items_center().min_w(0).h(28).rounded(6).px(4).hover(th.bg_hover)
                        .pressed(th.bg_active).accessible(kgpui::Role.Button).on_click(ACT_GH_SETUP_CLIENT), "Set up GitHub browser sign-in") { x, link =>
                        let _ = el_text(x, link, tr(zh, "设置浏览器登录", "Set up browser sign-in"), 12, th.ink_secondary, 500);
                    };
                    let _ = w.child(row, kgpui::div(uid()).flex_1().min_w(0));
                }
                if setup {
                    let _ = el_pill_btn(w, row, tr(zh, "返回", "Back"), 0, th, ACT_GH_BACK, false, false, 32, "Back to GitHub Login");
                    let _ = el_pill_btn(w, row, tr(zh, "保存", "Save"), 0, th, ACT_GH_SAVE_CLIENT, true, false, 32, "Save GitHub Client ID");
                } else {
                    let _ = el_pill_btn(w, row, tr(zh, "取消", "Cancel"), 0, th, ACT_GH_CANCEL, false, false, 32, "Cancel GitHub Login");
                }
                if !setup && stage == GitHubStage.Poll {
                    let _ = el_pill_btn(w, row, tr(zh, "打开 GitHub", "Open GitHub"), ICON_EXTERNAL_LINK, th, ACT_GH_OPEN_DEVICE, true, false, 32, "Open GitHub Device Page");
                } else if !setup && stage == GitHubStage.Idle {
                    let has_token = trim_slice(ed_github_token.text).len > 0;
                    let _ = el_pill_btn(w, row, tr(zh, "登录", "Sign in"), 0, th, if has_token { ACT_GH_SUBMIT_TOKEN } else { 0 }, true, false, 32,
                        "Submit GitHub Login", GITHUB_SUBMIT_NODE);
                }
            };
            // The modal handles its own Tab key. Keep the ring local to the
            // card, including links and icon buttons, without resizing them.
            let focus = github_focus_target(app);
            app.github_job.focus_node = 0;
            if focus > 0 && app.github_login_open {
                for i in card+1..v.records.len {
                    let item = v.records[i].element;
                    if item.action != focus || item.disabled { continue; }
                    app.github_job.focus_node = item.id;
                    v.records[i].element.border = th.focus_ring;
                    if !item.layout_border { v.records[i].element.widths = kgpui::uniform_border(2); }
                    break;
                }
            }
        };
    };
}
