namespace kwrok;
import os;
import json;
import std;
import math;
import kgpui;

// Real Pure-K GitHub User Authentication:
// - Verifies GitHub tokens live against `GET <api_base>/user` & `GET <api_base>/user/emails`
//   (defaults to `https://api.github.com`; supports `KWORK_GITHUB_API_BASE` for loopback testing)
// - Supports 1-click import from local credentials (`GITHUB_TOKEN` / `GH_TOKEN`, `gh auth token`,
//   or non-interactive macOS Git credential helper `GIT_TERMINAL_PROMPT=0 git credential fill`)
// - Persists verified session atomically to `~/.kwrok/github_auth.json` with `0600` permissions
// - Strictly local read on cold startup (zero startup network calls)
// - Automatically syncs verified token into `app.forge_cfg.github_token` for PR / Issue workflows

let ACT_GH_OPEN_LOGIN: i64   = 4970;
let ACT_GH_CLOSE_LOGIN: i64  = 4971;
let ACT_GH_SUBMIT_TOKEN: i64 = 4972;
let ACT_GH_IMPORT_LOCAL: i64 = 4973;
let ACT_GH_CREATE_TOKEN: i64 = 4974;
let ACT_GH_OPEN_PROFILE: i64 = 4975;
let ACT_GH_REFRESH: i64      = 4976;
let ACT_GH_SIGN_OUT: i64     = 4977;
let ACT_GH_END: i64          = 4985;

let GITHUB_MODAL_NODE: i64   = 9496;
let GITHUB_SUBMIT_NODE: i64  = 9497;

struct GitHubAccount {
    signed_in: bool = false,
    login: Span = Span { 0, 0 },
    name: Span = Span { 0, 0 },
    email: Span = Span { 0, 0 },
    avatar_url: Span = Span { 0, 0 },
    html_url: Span = Span { 0, 0 },
    plan: Span = Span { 0, 0 },
    source: Span = Span { 0, 0 },
    token: Span = Span { 0, 0 },
    public_repos: i64 = 0,
    verified_at: i64 = 0,
    error: Span = Span { 0, 0 },
}

var github_api_base_override: u8[>..] = [];
var github_auth_path_override: u8[>..] = [];

fn github_auth_path() -> u8[>..] {
    if github_auth_path_override.len > 0 { return str(github_auth_path_override); }
    kwrok_projects_path_sibling("github_auth.json")
}

fn github_api_base(out: u8[>..]&) {
    out.clear();
    if github_api_base_override.len > 0 {
        out.append(github_api_base_override);
        return;
    }
    var ov: u8[>..] = [];
    if env("KWORK_GITHUB_API_BASE", ov) && trim_slice(ov).len > 0 {
        var base = trim_slice(ov);
        while base.len > 1 && base[base.len - 1] == '/' { base = base[..base.len - 1]; }
        out.append(base);
        return;
    }
    out.append("https://api.github.com");
}

fn github_token_syntax_ok(tok: const u8[:]) -> bool {
    if tok.len < 6 || tok.len > 512 { return false; }
    for b in tok {
        if b <= 32 || b == 127 || b == '"' || b == '\\' { return false; }
    }
    true
}

fn github_display_name(app: AppState&) -> const u8[:] {
    if !app.github_account.signed_in { return "Grok Build"; }
    let nm = trim_slice(app.txt(app.github_account.name));
    if nm.len > 0 { return nm; }
    let lg = trim_slice(app.txt(app.github_account.login));
    if lg.len > 0 { return lg; }
    "GitHub"
}

fn github_avatar_initial(app: AppState&, out: u8[>..]&) {
    out.clear();
    if !app.github_account.signed_in {
        out.push('G');
        return;
    }
    let nm = trim_slice(app.txt(app.github_account.name));
    let lg = trim_slice(app.txt(app.github_account.login));
    let src = if nm.len > 0 { nm } else { lg };
    if src.len == 0 { out.push('G'); return; }
    let b0 = src[0];
    if b0 < 128 {
        var ch = b0;
        if ch >= 'a' && ch <= 'z' { ch -= 32; }
        out.push(ch);
        return;
    }
    var n: i64 = 1;
    if (b0 & 0xe0) == 0xc0 { n = 2; }
    else if (b0 & 0xf0) == 0xe0 { n = 3; }
    else if (b0 & 0xf8) == 0xf0 { n = 4; }
    if n <= src.len && kgpui::valid_utf8(src[..n]) {
        out.append(src[..n]);
    } else {
        out.push('G');
    }
}

fn github_open_external_url(url: const u8[:]) -> bool {
    if !str_starts_with(url, "https://") && !str_starts_with(url, "http://") { return false; }
    var o: u8[>..] = [];
    var e: u8[>..] = [];
    run_cmd_sync(["/usr/bin/open", url], "", o, e, 2500) == 0
}

fn save_github_auth(app: AppState&) -> bool {
    let dir = config_dir_path();
    let _ = make_dir(dir);
    let path = github_auth_path();
    if !app.github_account.signed_in {
        let _ = delete_file(path);
        return true;
    }
    var out: u8[>..] = [];
    out.append("{\n  \"version\": 1");
    out.append(",\n  \"login\": "); json::format_string(out, app.txt(app.github_account.login));
    out.append(",\n  \"name\": "); json::format_string(out, app.txt(app.github_account.name));
    out.append(",\n  \"email\": "); json::format_string(out, app.txt(app.github_account.email));
    out.append(",\n  \"avatar_url\": "); json::format_string(out, app.txt(app.github_account.avatar_url));
    out.append(",\n  \"html_url\": "); json::format_string(out, app.txt(app.github_account.html_url));
    out.append(",\n  \"plan\": "); json::format_string(out, app.txt(app.github_account.plan));
    out.append(",\n  \"source\": "); json::format_string(out, app.txt(app.github_account.source));
    out.append(",\n  \"token\": "); json::format_string(out, app.txt(app.github_account.token));
    out.append(",\n  \"public_repos\": "); json::format_int(out, app.github_account.public_repos);
    out.append(",\n  \"verified_at\": "); json::format_int(out, app.github_account.verified_at);
    out.append("\n}\n");
    write_file_atomic(path, out) && chmod(path, 384)
}

// Strictly local cold-start load (zero network I/O on app launch).
fn load_github_auth(app: AppState&) {
    let path = github_auth_path();
    if stat_kind(path, false) != 1 || stat_size(path, false) > 65536 { return; }
    var raw: u8[>..] = [];
    if !read_file(path, raw) || !kgpui::valid_utf8(raw) { return; }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(raw, nodes, decoded);
    if err.len > 0 || !root { return; }
    let raw_login = kar_json_field(root, "login");
    let raw_tok = kar_json_field(root, "token");
    let login = trim_slice(raw_login);
    let tok = trim_slice(raw_tok);
    if login.len == 0 || !github_token_syntax_ok(tok) { return; }
    let name = kar_json_field(root, "name");
    let email = kar_json_field(root, "email");
    let avatar = kar_json_field(root, "avatar_url");
    let html_url = kar_json_field(root, "html_url");
    let plan = kar_json_field(root, "plan");
    let source = kar_json_field(root, "source");
    let repos, ok_repos = json::as_i64(json::member(root, "public_repos"));
    let verified, ok_ver = json::as_i64(json::member(root, "verified_at"));

    let eff_html_url: u8[>..] = if html_url.len > 0 { str(html_url) } else { str("https://github.com/", login) };
    app.github_account = GitHubAccount {
        signed_in: true,
        login: app.put_txt(login),
        name: app.put_txt(name),
        email: app.put_txt(email),
        avatar_url: app.put_txt(avatar),
        html_url: app.put_txt(eff_html_url),
        plan: app.put_txt(plan),
        source: app.put_txt(if source.len > 0 { source } else { "token" }),
        token: app.put_txt(tok),
        public_repos: if ok_repos && repos >= 0 { repos } else { 0 },
        verified_at: if ok_ver { verified } else { 0 },
        error: arena_empty(),
    };
    app.forge_cfg.github_token = app.github_account.token;
}

fn github_detect_local_token(out_tok: u8[>..]&, out_src: u8[>..]&) -> bool {
    out_tok.clear();
    out_src.clear();

    var tmp: u8[>..] = [];
    if env("GITHUB_TOKEN", tmp) && github_token_syntax_ok(trim_slice(tmp)) {
        out_tok.append(trim_slice(tmp));
        out_src.append("env");
        return true;
    }
    tmp.clear();
    if env("GH_TOKEN", tmp) && github_token_syntax_ok(trim_slice(tmp)) {
        out_tok.append(trim_slice(tmp));
        out_src.append("env");
        return true;
    }

    // Try `gh auth token` if GitHub CLI is installed on this Mac
    var gh_bin: u8[>..] = [];
    var has_gh = find_tool_in_path("gh", gh_bin);
    if !has_gh && stat_kind("/opt/homebrew/bin/gh", false) == 1 {
        gh_bin.append("/opt/homebrew/bin/gh");
        has_gh = true;
    } else if !has_gh && stat_kind("/usr/local/bin/gh", false) == 1 {
        gh_bin.append("/usr/local/bin/gh");
        has_gh = true;
    }
    if has_gh {
        let gh: const u8[:] = gh_bin[..];
        var o: u8[>..] = [];
        var e: u8[>..] = [];
        if run_cmd_sync([gh, "auth", "token"], "", o, e, 2500) == 0 {
            let t = trim_slice(o);
            if github_token_syntax_ok(t) {
                out_tok.append(t);
                out_src.append("gh");
                return true;
            }
        }
    }

    // Try non-interactive macOS Git Credential Helper (Keychain)
    var ko: u8[>..] = [];
    var ke: u8[>..] = [];
    let kcode = run_cmd_sync(["/bin/sh", "-c", "GIT_TERMINAL_PROMPT=0 printf 'protocol=https\\nhost=github.com\\n\\n' | /usr/bin/git credential fill 2>/dev/null"], "", ko, ke, 2500);
    if kcode == 0 && ko.len > 0 {
        var start: i64 = 0;
        for i in 0..ko.len + 1 {
            if i == ko.len || ko[i] == '\n' {
                let line = trim_slice(ko[start..i]);
                start = i + 1;
                if str_starts_with(line, "password=") {
                    let pw = trim_slice(line[9..]);
                    if github_token_syntax_ok(pw) {
                        out_tok.append(pw);
                        out_src.append("keychain");
                        return true;
                    }
                }
            }
        }
    }
    false
}

fn github_verify_token(app: AppState&, raw_token: const u8[:], source: const u8[:], now_ms: i64) -> bool {
    let zh = app.zh_locale;
    let tok = trim_slice(raw_token);
    if !github_token_syntax_ok(tok) {
        let msg = tr(zh, "请输入有效的 GitHub Personal Access Token（如 ghp_ 或 github_pat_ 开头）",
            "Enter a valid GitHub Personal Access Token (e.g. ghp_ or github_pat_)");
        app.github_account.error = app.put_txt(msg);
        show_toast(app, msg, true, now_ms);
        return false;
    }

    var base: u8[>..] = [];
    github_api_base(base);
    let auth = str("Authorization: Bearer ", tok);
    var out: u8[>..] = [];
    var err: u8[>..] = [];
    let ok = forge_https_request(str(base, "/user"), "GET", auth, "X-GitHub-Api-Version: 2022-11-28", "", out, err);
    if !ok || out.len == 0 {
        let msg = if str_contains_ci(err, "401") {
            tr(zh, "GitHub Token 无效或已过期（HTTP 401）", "GitHub token is invalid or expired (HTTP 401)")
        } else if str_contains_ci(err, "403") {
            tr(zh, "GitHub 拒绝访问或触发限流（HTTP 403）", "GitHub access denied or rate-limited (HTTP 403)")
        } else {
            tr(zh, "无法连接 GitHub API，请检查网络或代理设置", "Could not reach GitHub API; check network or proxy")
        };
        app.github_account.error = app.put_txt(msg);
        show_toast(app, msg, true, now_ms);
        return false;
    }

    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, jerr = json::parse(out, nodes, decoded);
    if jerr.len > 0 || !root {
        let msg = tr(zh, "GitHub 返回了无效的用户数据", "GitHub returned an invalid user profile");
        app.github_account.error = app.put_txt(msg);
        show_toast(app, msg, true, now_ms);
        return false;
    }
    let raw_login = kar_json_field(root, "login");
    let login = trim_slice(raw_login);
    if login.len == 0 {
        let raw_api_msg = kar_json_field(root, "message");
        let api_msg = trim_slice(raw_api_msg);
        let msg = if api_msg.len > 0 { str("GitHub: ", api_msg) }
            else { str(tr(zh, "GitHub 登录验证失败", "GitHub sign-in verification failed")) };
        app.github_account.error = app.put_txt(msg);
        show_toast(app, msg, true, now_ms);
        return false;
    }

    let raw_name = kar_json_field(root, "name");
    let name = trim_slice(raw_name);
    var email_buf: u8[>..] = [];
    let raw_email_s = kar_json_field(root, "email");
    let raw_email = trim_slice(raw_email_s);
    if raw_email.len > 0 { email_buf.append(raw_email); }
    let raw_avatar = kar_json_field(root, "avatar_url");
    let avatar_url = trim_slice(raw_avatar);
    let raw_html = kar_json_field(root, "html_url");
    let html_url = trim_slice(raw_html);
    let repos, ok_repos = json::as_i64(json::member(root, "public_repos"));
    let plan_node = json::member(root, "plan");
    let raw_plan = if plan_node { kar_json_field(plan_node, "name") } else { str("") };
    let plan_name = trim_slice(raw_plan);

    // Best-effort primary email lookup when profile email is private
    if email_buf.len == 0 {
        var em_out: u8[>..] = [];
        var em_err: u8[>..] = [];
        if forge_https_request(str(base, "/user/emails"), "GET", auth, "X-GitHub-Api-Version: 2022-11-28", "", em_out, em_err) && em_out.len > 0 {
            var em_nodes: json::Node[>..] = [];
            var em_dec: u8[>..] = [];
            let em_root, e_err = json::parse(em_out, em_nodes, em_dec);
            if e_err.len == 0 && em_root {
                var picked_prim: u8[>..] = [];
                var picked_any: u8[>..] = [];
                var c = em_root.first;
                while c {
                    let raw_addr = kar_json_field(c, "email");
                    let addr = trim_slice(raw_addr);
                    let is_prim, ok_prim = json::as_bool(json::member(c, "primary"));
                    if addr.len > 0 {
                        if picked_any.len == 0 { picked_any.append(addr); }
                        if ok_prim && is_prim && picked_prim.len == 0 { picked_prim.append(addr); }
                    }
                    c .= c.next;
                }
                if picked_prim.len > 0 { email_buf.append(picked_prim); }
                else if picked_any.len > 0 { email_buf.append(picked_any); }
            }
        }
    }

    let eff_html_url: u8[>..] = if html_url.len > 0 { str(html_url) } else { str("https://github.com/", login) };
    let eff_name: u8[>..] = if name.len > 0 { str(name) } else { str(login) };
    let eff_source: u8[>..] = if source.len > 0 { str(source) } else { str("token") };
    app.github_account = GitHubAccount {
        signed_in: true,
        login: app.put_txt(login),
        name: app.put_txt(eff_name),
        email: app.put_txt(email_buf),
        avatar_url: app.put_txt(avatar_url),
        html_url: app.put_txt(eff_html_url),
        plan: app.put_txt(plan_name),
        source: app.put_txt(eff_source),
        token: app.put_txt(tok),
        public_repos: if ok_repos && repos >= 0 { repos } else { 0 },
        verified_at: now_ms,
        error: arena_empty(),
    };
    app.forge_cfg.github_token = app.github_account.token;
    let saved = save_github_auth(app);
    editor_set(ED_GITHUB_TOKEN, "");
    app.github_login_open = false;
    restore_workspace_focus(app, now_ms);
    let toast_msg: u8[>..] = if saved { str(tr(zh, "已登录 GitHub  @", "Signed in to GitHub  @"), login) }
        else { str(tr(zh, "已登录 GitHub  @", "Signed in to GitHub  @"), login, tr(zh, "（仅本次会话）", " (session only)")) };
    show_toast(app, toast_msg, !saved, now_ms);
    true
}

fn github_sign_out(app: AppState&, now_ms: i64) {
    let prev_tok = str(app.txt(app.github_account.token));
    if prev_tok.len > 0 && str_eq(app.txt(app.forge_cfg.github_token), prev_tok) {
        app.forge_cfg.github_token = arena_empty();
    }
    app.github_account = GitHubAccount { .. };
    let _ = save_github_auth(app);
    editor_set(ED_GITHUB_TOKEN, "");
    app.github_login_open = false;
    restore_workspace_focus(app, now_ms);
    show_toast(app, tr(app.zh_locale, "已退出 GitHub 登录", "Signed out of GitHub"), false, now_ms);
}

fn github_auth_dispatch(app: AppState&, act: i64, now_ms: i64) -> bool {
    if act == ACT_GH_OPEN_LOGIN {
        cancel_tab_drag(app);
        close_popovers(app);
        app.palette_open = false;
        app.create_modal_open = false;
        app.github_login_open = true;
        app.github_account.error = arena_empty();
        app.text_drag.id = ED_NONE;
        editor_set(ED_GITHUB_TOKEN, "");
        app.active_editor_id = ED_GITHUB_TOKEN;
        app.pty_focused = false;
        return true;
    }
    if act == ACT_GH_CLOSE_LOGIN {
        if !app.github_login_open { return false; }
        app.github_login_open = false;
        app.github_account.error = arena_empty();
        app.text_drag.id = ED_NONE;
        editor_set(ED_GITHUB_TOKEN, "");
        restore_workspace_focus(app, now_ms);
        return true;
    }
    if act == ACT_GH_SUBMIT_TOKEN {
        var tok: u8[>..] = [];
        editor_text_copy(ED_GITHUB_TOKEN, tok);
        let _ = github_verify_token(app, tok, "token", now_ms);
        return true;
    }
    if act == ACT_GH_IMPORT_LOCAL {
        var tok: u8[>..] = [];
        var src: u8[>..] = [];
        if github_detect_local_token(tok, src) {
            let _ = github_verify_token(app, tok, src, now_ms);
        } else {
            let msg = tr(app.zh_locale,
                "未检测到本机 GitHub 凭据（GITHUB_TOKEN / gh / 钥匙串），请粘贴 Token 或点击“创建 Token”",
                "No local GitHub credentials found (GITHUB_TOKEN / gh / Keychain). Paste a token or click Create Token.");
            app.github_account.error = app.put_txt(msg);
            show_toast(app, msg, true, now_ms);
        }
        return true;
    }
    if act == ACT_GH_CREATE_TOKEN {
        let url = "https://github.com/settings/tokens/new?scopes=repo,read:user,user:email&description=Kwork";
        let opened = github_open_external_url(url);
        show_toast(app,
            if opened { tr(app.zh_locale, "已在浏览器中打开 GitHub Token 创建页，生成后粘贴到下方输入框", "Opened GitHub token page in browser — paste the generated token below") }
            else { tr(app.zh_locale, "无法打开浏览器，请访问 github.com/settings/tokens/new", "Could not open browser; visit github.com/settings/tokens/new") },
            !opened, now_ms);
        return true;
    }
    if act == ACT_GH_OPEN_PROFILE {
        if !app.github_account.signed_in { return false; }
        let u = app.txt(app.github_account.html_url);
        let target: u8[>..] = if u.len > 0 { str(u) } else { str("https://github.com/", app.txt(app.github_account.login)) };
        let opened = github_open_external_url(target);
        if !opened {
            show_toast(app, tr(app.zh_locale, "无法在浏览器中打开 GitHub 主页", "Could not open GitHub profile in browser"), true, now_ms);
        }
        return true;
    }
    if act == ACT_GH_REFRESH {
        if !app.github_account.signed_in { return false; }
        let tok = str(app.txt(app.github_account.token));
        let src = str(app.txt(app.github_account.source));
        let _ = github_verify_token(app, tok, src, now_ms);
        return true;
    }
    if act == ACT_GH_SIGN_OUT {
        github_sign_out(app, now_ms);
        return true;
    }
    false
}

fn build_github_login_modal(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme) {
    let p = app.motion.cur_github_modal;
    if p < 0.02 && !app.github_login_open { return; }
    let zh = app.zh_locale;
    let vis = clamp(p, 0.0, 1.0);
    let modal_w = min(464.0, max(300.0, app.viewport_w - 32.0));

    let scrim_el = kgpui::div(uid()).absolute().top(0).left(0).size_full()
        .bg(th.scrim.with_alpha(th.scrim.alpha * vis))
        .flex_col().items_center().justify_center()
        .accessible(kgpui::Role.Dialog);

    let _ = ui.container(parent, scrim_el, "GitHub Sign-In Dialog") { u, scrim =>
        if app.github_login_open {
            var dismiss = kgpui::div(uid()).absolute().top(0).left(0).size_full()
                .accessible(kgpui::Role.Button).on_click(ACT_GH_CLOSE_LOGIN, false);
            dismiss.cursor = kgpui::CursorStyle.Arrow;
            let _ = u.child(scrim, dismiss, "", "Dismiss GitHub Login");
        }

        let card_el = kgpui::div(GITHUB_MODAL_NODE)
            .flex_col().w(modal_w).p(20).gap(14).rounded(18).overflow_hidden()
            .bg(th.popover).border_1().border_color(th.border_strong)
            .opacity(vis).centered_scale(if app.reduced_motion { 1.0 } else { 0.97 + 0.03 * vis })
            .track_pointer().accessible(kgpui::Role.Dialog);

        let _ = u.container(scrim, card_el, "GitHub Sign-In Card") { u2, card =>
            let sh_a: f32 = if th.dark { 0.34 } else { 0.14 };
            let _ = u2.set_shadows(card, [kgpui::elevation(12, 32, 0, sh_a), kgpui::elevation(2, 8, 0, sh_a * 0.7)]);

            // Header: Octocat emblem + Title + Close button
            let _ = u2.container(card, kgpui::div(uid()).flex_row().items_center().w_full().gap(12)) { v, hdr =>
                let _ = v.container(hdr, kgpui::div(uid()).w(36).h(36).rounded_full().flex_shrink_0()
                    .bg(th.bg_active).border_1().border_color(th.border).items_center().justify_center()) { w, badge =>
                    let _ = el_icon(w, badge, ICON_GITHUB, 18, th.ink_primary);
                };
                let _ = v.container(hdr, kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(2)) { w, col =>
                    let _ = el_text(w, col, tr(zh, "使用 GitHub 登录", "Sign in with GitHub"), 16, th.ink_primary, 600);
                    let _ = el_text(w, col, tr(zh, "连接 GitHub 账号，同步个人资料、PR 与 Issue 工作流",
                        "Connect your GitHub account for profile, PR, and Issue sync"), 12, th.ink_muted);
                };
                let _ = el_icon_btn(v, hdr, ICON_CLOSE, th, ACT_GH_CLOSE_LOGIN, false, 28, 13, "Close GitHub Login");
            };

            // Quick Actions: 1-click Local Credential Import & Browser Token Creation
            let _ = u2.container(card, kgpui::div(uid()).flex_row().items_center().w_full().gap(8)) { v, row =>
                let _ = v.container(row, kgpui::div(uid()).flex_row().items_center().justify_center().gap(6).flex_1().h(34).px(10).rounded(10)
                    .bg(th.bg_surface).border_1().border_color(th.border).hover(th.bg_hover).pressed(th.bg_active)
                    .accessible(kgpui::Role.Button).on_click(ACT_GH_IMPORT_LOCAL), "Import Local GitHub Credentials") { w, btn =>
                    let _ = el_icon(w, btn, ICON_SHIELD_CHECK, 14, th.ink_primary);
                    let _ = el_nowrap(w, btn, tr(zh, "自动导入本机凭据", "Use Local Credentials"), 12, th.ink_primary, 500);
                };
                let _ = v.container(row, kgpui::div(uid()).flex_row().items_center().justify_center().gap(6).flex_1().h(34).px(10).rounded(10)
                    .bg(th.bg_surface).border_1().border_color(th.border).hover(th.bg_hover).pressed(th.bg_active)
                    .accessible(kgpui::Role.Button).on_click(ACT_GH_CREATE_TOKEN), "Create GitHub Token in Browser") { w, btn =>
                    let _ = el_icon(w, btn, ICON_EXTERNAL_LINK, 13, th.ink_secondary);
                    let _ = el_nowrap(w, btn, tr(zh, "在 GitHub 创建 Token", "Create Token on GitHub"), 12, th.ink_primary, 500);
                };
            };

            // Masked Personal Access Token Input
            let _ = u2.container(card, kgpui::div(uid()).flex_col().w_full().gap(6)) { v, grp =>
                let _ = v.container(grp, kgpui::div(uid()).flex_row().items_center().justify_between().w_full().gap(6)) { w, lbl =>
                    let _ = el_nowrap(w, lbl, "GitHub Personal Access Token", 12, th.ink_secondary, 500);
                    let _ = el_nowrap(w, lbl, "repo · read:user · user:email", 11, th.ink_faint, 400);
                };
                let _ = el_editor_box(v, grp, ED_GITHUB_TOKEN, app, th,
                    tr(zh, "粘贴 ghp_... 或 github_pat_... 访问令牌", "Paste ghp_... or github_pat_... access token"),
                    38, 13, th.bg_background, true);
                let _ = v.container(grp, kgpui::div(uid()).flex_row().items_center().gap(6).pt(2)) { w, note =>
                    let _ = el_icon(w, note, ICON_SHIELD, 12, th.ink_muted);
                    let _ = el_text(w, note, tr(zh, "仅以 0600 权限保存在 ~/.kwrok/github_auth.json，不写入日志或辅助功能值。",
                        "Stored locally at ~/.kwrok/github_auth.json (0600) — never exposed to logs or AX."), 11, th.ink_muted, 400, false);
                };
            };

            // Inline Error Banner (when verification failed)
            let err_s = app.txt(app.github_account.error);
            if err_s.len > 0 {
                let _ = u2.container(card, kgpui::div(uid()).flex_row().items_center().w_full().px(12).py(8).gap(8).rounded(10)
                    .bg(th.amber_bg).border_1().border_color(th.amber.with_alpha(0.45))) { v, erow =>
                    let _ = el_icon(v, erow, ICON_SHIELD, 14, th.amber);
                    let _ = el_text(v, erow, err_s, 12, th.amber, 500, false);
                };
            }

            // Footer CTA Buttons
            let has_tok = trim_slice(ed_github_token.text).len > 0;
            let _ = u2.container(card, kgpui::div(uid()).flex_row().items_center().justify_end().w_full().gap(8).pt(2)) { v, ft =>
                let _ = el_pill_btn(v, ft, tr(zh, "取消", "Cancel"), 0, th, ACT_GH_CLOSE_LOGIN, false, false, 32, "Cancel GitHub Login");
                let _ = el_pill_btn(v, ft, tr(zh, "验证并登录 GitHub", "Sign in with GitHub"), ICON_GITHUB, th,
                    if has_tok { ACT_GH_SUBMIT_TOKEN } else { 0 }, true, false, 32, "Submit GitHub Login", GITHUB_SUBMIT_NODE);
            };
        };
    };
}
