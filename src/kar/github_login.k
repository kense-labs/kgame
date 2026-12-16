namespace kgame;
import os;
import json;
import std;
import math;
import kgpui;

// One cancellable operation per app. Only /user can authenticate a session.
// A missing, inaccessible or malformed optional /user/emails is not fatal.
enum GitHubStage { Idle, Cli, Keychain, Device, Poll, Profile, Emails }
struct GitHubJob {
    stage: GitHubStage = GitHubStage.Idle,
    client_setup: bool = false,
    client_repair: bool = false,
    client_revision: u64 = 0,
    button_focus: i64 = 0,
    focus_node: i64 = 0,
    pid: i64 = -1,
    deadline: i64,
    stdout_done: bool,
    stderr_done: bool,
    pending: GitHubAccount = GitHubAccount { .. },
    user_code: Span,
    poll_at: i64,
    interval_ms: i64,
    device_expiry: i64,
}

// Public OAuth App IDs use the Ov… format or the legacy 20 hex digits.
// In particular a PAT, client secret or arbitrary credential must never
// be written to the public settings file.
fn github_public_client_id(id: const u8[:]) -> bool {
    if id.len != 20 { return false; }
    let modern = str_starts_with(id, "Ov");
    for c in id {
        if c >= '0' && c <= '9' { continue; }
        if modern && ((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z')) { continue; }
        if !modern && c >= 'a' && c <= 'f' { continue; }
        return false;
    }
    true
}

fn github_client_file(path: const u8[:], client: u8[>..]&) -> bool {
    if stat_kind(path, false) != 1 { return false; }
    let size = stat_size(path, false);
    size >= 0 && size <= 128 && read_file(path, client) && client.len == size
}

fn github_store_client(id: const u8[:], repair: bool = false, revision: u64 = 0) -> bool {
    if !github_public_client_id(id) { return false; }
    var override: u8[>..] = [];
    if env("KGAME_GITHUB_CLIENT_ID", override) && override.len > 0 { return false; }
    let path = kgame_projects_path_sibling("github_client_id");
    let lock = kar_lock_reserved_turn(path_dirname(path));
    if lock < 0 { return false; }
    defer kar_unlock_fd(lock);
    if repair {
        // Repair only the invalid configuration the user agreed to replace.
        // A new or valid value written by another window always wins.
        var current: u8[>..] = [];
        defer github_wipe(current);
        if !github_client_file(path, current) || github_public_client_id(trim_slice(current)) ||
           hash(current) != revision { return false; }
    } else if stat_kind(path, false) != 0 { return false; }
    let tmp = str(path, ".", random_seed());
    defer { let _ = delete_file(tmp); }
    write_file_atomic(tmp, str(id, "\n")) && chmod(tmp, 384) && rename_file(tmp, path)
}

fn github_read_client(app: AppState&) {
    var client: u8[>..] = [];
    defer github_wipe(client);
    if !env("KGAME_GITHUB_CLIENT_ID", client) || client.len == 0 {
        let path = str(config_dir_path(), "/github_client_id");
        if !github_client_file(path, client) { app.github_client_id = arena_empty(); return; }
    }
    let id = trim_slice(client);
    app.github_client_id = if github_public_client_id(id) { app.put_txt(id) } else { arena_empty() };
}

fn github_wipe(buf: u8[>..]&) {
    for i in buf.len { buf[i] = 0; }
    buf.clear();
}

fn github_stop_process(app: AppState&) {
    let pid = app.github_job.pid;
    if pid >= 0 {
        let _ = proc_kill(pid, 9);
        let _ = proc_wait(pid);
        proc_close(pid);
        app.github_job.pid = -1;
    }
}

fn cancel_github_login(app: AppState&) {
    github_stop_process(app);
    github_wipe(app.github_reply);
    github_wipe(app.github_pending_token);
    github_wipe(app.github_device_code);
    app.github_job = GitHubJob { .. };
}

fn github_login_error(app: AppState&, msg: const u8[:], now: i64) {
    cancel_github_login(app);
    app.github_account.error = app.put_txt(msg);
    if app.github_login_open {
        app.active_editor_id = ED_GITHUB_TOKEN;
    } else {
        show_toast(app, msg, true, now);
    }
}

fn github_start(app: AppState&, stage: GitHubStage, args: const u8[:][:], input: const u8[:], now: i64) -> bool {
    var argv: u8[>..] = [];
    for a in args { argv_push(argv, a); }
    argv_finish(argv);
    github_wipe(app.github_reply);
    app.github_job.stage = stage;
    app.github_job.stdout_done = false;
    app.github_job.stderr_done = false;
    app.github_job.deadline = now + (if stage == GitHubStage.Cli || stage == GitHubStage.Keychain { 4000 } else { 14000 });
    app.github_job.pid = proc_spawn_ex(argv, "/", "", true, input, true, true);
    app.github_job.pid >= 0
}

fn github_request(app: AppState&, stage: GitHubStage, now: i64) -> bool {
    var cfg: u8[>..] = [];
    defer github_wipe(cfg);
    let oauth = stage == GitHubStage.Device || stage == GitHubStage.Poll;
    // The loopback override is set in-process only by the isolated tests.
    let base = if github_api_base_override.len > 0 { github_api_base_override[..] }
        else if oauth { "https://github.com" } else { "https://api.github.com" };
    let path = if stage == GitHubStage.Device { "/login/device/code" }
        else if stage == GitHubStage.Poll { "/login/oauth/access_token" }
        else if stage == GitHubStage.Emails { "/user/emails" } else { "/user" };
    cfg.append("url = "); json::format_string(cfg, str(base, path)); cfg.push('\n');
    cfg.append("header = \"User-Agent: kgame-Kar/0.4.3\"\nheader = \"Accept: application/json\"\n");
    if oauth {
        let client = app.txt(app.github_client_id);
        if !github_public_client_id(client) { return false; }
        cfg.append("data-urlencode = \"client_id="); cfg.append(client); cfg.append("\"\n");
        if stage == GitHubStage.Device {
            cfg.append("data-urlencode = \"scope=read:user user:email\"\n");
        } else {
            cfg.append("data-urlencode = \"device_code="); cfg.append(app.github_device_code); cfg.append("\"\n");
            cfg.append("data-urlencode = \"grant_type=urn:ietf:params:oauth:grant-type:device_code\"\n");
        }
    } else {
        cfg.append("header = \"X-GitHub-Api-Version: 2026-03-10\"\n");
        cfg.append("header = \"Authorization: Bearer "); cfg.append(app.github_pending_token); cfg.append("\"\n");
    }
    // stdin avoids both process-list disclosure and durable curl config files.
    return github_start(app, stage, ["/usr/bin/curl", "-q", "-sS", "--max-time", "12",
        "--max-filesize", "262144", "--write-out", "%{http_code}", "-K", "-"], cfg, now);
}

fn github_network_error(app: AppState&, now: i64) {
    github_login_error(app, tr(app.zh_locale, "无法连接 GitHub，请检查网络后重试", "Unable to reach GitHub. Check your connection and retry."), now);
}

fn github_verify_token(app: AppState&, raw_token: const u8[:], source: const u8[:], now: i64) {
    let tok = trim_slice(raw_token);
    if !github_token_syntax_ok(tok) {
        github_login_error(app, tr(app.zh_locale, "请输入有效的 GitHub 访问令牌", "Enter a valid GitHub access token."), now);
        return;
    }
    app.github_pending_token.append(tok);
    app.github_job.pending.source = app.put_txt(source);
    github_wipe(app.github_device_code);
    if !github_request(app, GitHubStage.Profile, now) { github_network_error(app, now); }
}

fn github_local_missing(app: AppState&, now: i64) {
    github_login_error(app, tr(app.zh_locale, "未找到本机 GitHub 凭据，请改用其他登录方式", "No local GitHub credentials found. Try another sign-in method."), now);
}

fn github_local_keychain(app: AppState&, now: i64) {
    if !github_start(app, GitHubStage.Keychain, ["/usr/bin/git", "credential-osxkeychain", "get"],
        "protocol=https\nhost=github.com\n\n", now) { github_local_missing(app, now); }
}

fn github_import_local(app: AppState&, now: i64) {
    var tmp: u8[>..] = [];
    if !env("GITHUB_TOKEN", tmp) || !github_token_syntax_ok(trim_slice(tmp)) {
        tmp.clear();
        let _ = env("GH_TOKEN", tmp);
    }
    if github_token_syntax_ok(trim_slice(tmp)) { github_verify_token(app, tmp, "env", now); return; }
    var bin: u8[>..] = [];
    if find_tool_in_path("gh", bin) && bin.len > 0 && bin[0] == '/' {
        let gh: const u8[:] = bin[..];
        if github_start(app, GitHubStage.Cli, [gh, "auth", "token", "--hostname", "github.com"], "", now) { return; }
    }
    github_local_keychain(app, now);
}

fn github_login_done(app: AppState&, now: i64) {
    let refreshed = app.github_account.signed_in;
    var acct = app.github_job.pending;
    acct.signed_in = true;
    acct.verified_at = time_ns() / 1000000000;
    if refreshed {
        acct.keychain_id = app.github_account.keychain_id;
        acct.token = app.github_account.token;
        acct.expires_at = app.github_account.expires_at;
    } else {
        acct.token = app.put_txt(app.github_pending_token);
    }
    app.github_account = acct;
    app.forge_cfg.github_token = acct.token;
    cancel_github_login(app);
    let saved = save_github_auth(app);
    github_close_modal(app, now);
    refresh_github_actions(app);
    let status = if !saved && acct.keychain_id.len == 0 { tr(app.zh_locale, "无法保存到钥匙串，仅本次登录", "Keychain unavailable. Signed in for this session only.") }
        else if !saved { tr(app.zh_locale, "无法保存更新后的 GitHub 资料", "Could not save the updated GitHub profile.") }
        else if refreshed { tr(app.zh_locale, "已刷新 GitHub 资料", "GitHub profile refreshed") }
        else { tr(app.zh_locale, "已登录 GitHub", "Signed in to GitHub") };
    show_toast(app, str(status, "  @", app.txt(acct.login)), !saved, now);
}

fn github_pick_email(app: AppState&, raw: const u8[:]) {
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(raw, nodes, decoded);
    if err.len > 0 || !root { return; }
    var c = root.first;
    while c {
        let email = kar_json_field(c, "email");
        let primary, has_primary = json::as_bool(json::member(c, "primary"));
        let verified, has_verified = json::as_bool(json::member(c, "verified"));
        if email.len > 0 && email.len <= 320 && has_primary && primary && has_verified && verified {
            app.github_job.pending.email = app.put_txt(email);
            return;
        }
        c .= c.next;
    }
}

fn github_profile(app: AppState&, raw: const u8[:], now: i64) {
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(raw, nodes, decoded);
    let invalid = tr(app.zh_locale, "GitHub 返回了无效的用户资料", "GitHub returned an invalid profile.");
    if err.len > 0 || !root { github_login_error(app, invalid, now); return; }
    let login = kar_json_field(root, "login");
    let name = kar_json_field(root, "name");
    let email = kar_json_field(root, "email");
    let avatar = kar_json_field(root, "avatar_url");
    if !kar_valid_id(login) || name.len > 1024 || email.len > 320 || avatar.len > 4096 {
        github_login_error(app, invalid, now);
        return;
    }
    let repos, ok = json::as_i64(json::member(root, "public_repos"));
    let plan = json::member(root, "plan");
    app.github_job.pending.login = app.put_txt(login);
    app.github_job.pending.name = app.put_txt(if name.len > 0 { name[..] } else { login[..] });
    app.github_job.pending.email = app.put_txt(email);
    app.github_job.pending.avatar_url = app.put_txt(avatar);
    app.github_job.pending.html_url = app.put_txt(str("https://github.com/", login));
    app.github_job.pending.public_repos = if ok && repos > 0 { repos } else { 0 };
    if plan { app.github_job.pending.plan = app.put_txt(kar_json_field(plan, "name")); }
    if email.len == 0 && github_request(app, GitHubStage.Emails, now) { return; }
    github_login_done(app, now);
}

fn github_device_expired(app: AppState&, now: i64) {
    github_login_error(app, tr(app.zh_locale, "设备码已过期，请重新登录", "Device code expired. Sign in again."), now);
}

fn github_device_response(app: AppState&, raw: const u8[:], status: i64, now: i64) {
    let zh = app.zh_locale;
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(raw, nodes, decoded);
    if err.len > 0 || !root { github_network_error(app, now); return; }
    let error = kar_json_field(root, "error");
    let ttl, has_ttl = json::as_i64(json::member(root, "expires_in"));
    let interval, has_interval = json::as_i64(json::member(root, "interval"));
    let delay = if has_interval && interval > 0 && interval <= 900 { interval * 1000 } else { 5000 };
    if app.github_job.stage == GitHubStage.Device && status == 200 && error.len == 0 {
        let device = kar_json_field(root, "device_code");
        let code = kar_json_field(root, "user_code");
        let url = kar_json_field(root, "verification_uri");
        if !kar_valid_id(device) || !kar_valid_id(code) || code.len > 16 || !str_eq(url, GITHUB_DEVICE_URL) ||
           !has_ttl || ttl <= 0 || ttl > 900 {
            github_login_error(app, tr(zh, "GitHub 返回了无效的设备码", "GitHub returned an invalid device code."), now);
            return;
        }
        app.github_device_code.append(device);
        app.github_job.user_code = app.put_txt(code);
        app.github_job.device_expiry = now + ttl * 1000;
        app.github_job.interval_ms = delay;
        app.github_job.poll_at = now + delay;
        app.github_job.stage = GitHubStage.Poll;
        return;
    }
    if app.github_job.stage == GitHubStage.Poll {
        if str_eq(error, "authorization_pending") || str_eq(error, "slow_down") {
            if str_eq(error, "slow_down") {
                app.github_job.interval_ms = max(app.github_job.interval_ms + 5000, delay);
            }
            app.github_job.poll_at = now + app.github_job.interval_ms;
            return;
        }
        if str_eq(error, "access_denied") {
            github_login_error(app, tr(zh, "GitHub 授权已取消，可重新登录", "Authorization declined. You can try again."), now);
            return;
        }
        if str_eq(error, "expired_token") { github_device_expired(app, now); return; }
        let tok = kar_json_field(root, "access_token");
        if status == 200 && error.len == 0 && github_token_syntax_ok(tok) {
            if has_ttl && ttl > 0 && ttl <= 31536000 { app.github_job.pending.expires_at = time_ns() / 1000000000 + ttl; }
            github_verify_token(app, tok, "device", now);
            return;
        }
    }
    github_login_error(app, tr(zh, "GitHub 授权失败，请检查 Client ID 和设备授权设置", "GitHub authorization failed. Check the client ID and device flow settings."), now);
}

fn github_process_result(app: AppState&, code: i32, now: i64) {
    let stage = app.github_job.stage;
    var body = str(app.github_reply);
    defer github_wipe(body);
    if stage == GitHubStage.Cli {
        if code == 0 && github_token_syntax_ok(trim_slice(body)) { github_verify_token(app, body, "gh", now); }
        else { github_local_keychain(app, now); }
        return;
    }
    if stage == GitHubStage.Keychain {
        var start = 0;
        for i in body.len + 1 {
            if i == body.len || body[i] == '\n' {
                let line = trim_slice(body[start..i]);
                if code == 0 && str_starts_with(line, "password=") && github_token_syntax_ok(line[9..]) {
                    github_verify_token(app, line[9..], "keychain", now);
                    return;
                }
                start = i + 1;
            }
        }
        github_local_missing(app, now);
        return;
    }
    let n = max(0, body.len - 3);
    let http = if code == 0 && body.len >= 3 { parse_i64_prefix(body[n..]) } else { 0 };
    let valid = http > 0 && kgpui::valid_utf8(body[..n]);
    if stage == GitHubStage.Emails {
        if valid && http == 200 { github_pick_email(app, body[..n]); }
        github_login_done(app, now);
    } else if !valid || http >= 500 {
        github_network_error(app, now);
    } else if stage == GitHubStage.Device || stage == GitHubStage.Poll {
        github_device_response(app, body[..n], http, now);
    } else if http == 200 {
        github_profile(app, body[..n], now);
    } else if http == 401 {
        if app.github_account.signed_in && !github_clear_account(app) {
            github_login_error(app, tr(app.zh_locale, "凭据失效，无法完全移除本地登录记录", "Credential expired. Could not fully remove the local session."), now);
            return;
        }
        github_login_error(app, tr(app.zh_locale, "GitHub 凭据无效或已过期（HTTP 401）", "Invalid or expired GitHub credential (HTTP 401)."), now);
    } else if http == 403 || http == 429 {
        github_login_error(app, tr(app.zh_locale, "GitHub 拒绝访问或触发限流，请稍后重试", "Access denied or rate limited. Try again later."), now);
    } else { github_network_error(app, now); }
}

fn poll_github_login(app: AppState&, now: i64) -> bool {
    if github_expired(app) {
        cancel_github_login(app);
        let removed = github_clear_account(app);
        show_toast(app, if removed { tr(app.zh_locale, "GitHub 登录已过期，请重新登录", "GitHub session expired. Sign in again.") }
            else { tr(app.zh_locale, "GitHub 登录已过期，无法完全清除本地记录", "GitHub session expired. Local cleanup failed.") }, true, now);
        return true;
    }
    let stage = app.github_job.stage;
    if stage == GitHubStage.Idle { return false; }
    if stage == GitHubStage.Poll && now >= app.github_job.device_expiry {
        github_device_expired(app, now);
        return true;
    }
    let pid = app.github_job.pid;
    if pid < 0 {
        if stage == GitHubStage.Poll && now >= app.github_job.poll_at {
            if !github_request(app, GitHubStage.Poll, now) { github_network_error(app, now); }
            return true;
        }
        return false;
    }
    // Bound work per frame, including on an unexpectedly large response.
    for _ in 0..4 {
        let flags = proc_poll(pid, 0);
        if flags < 0 || now >= app.github_job.deadline || app.github_reply.len > 262147 {
            github_stop_process(app);
            github_process_result(app, -1, now);
            return true;
        }
        if flags == 0 { return false; }
        if !app.github_job.stdout_done && (flags & 1) != 0 && proc_read_out(pid, app.github_reply, 16384) <= 0 { app.github_job.stdout_done = true; }
        if !app.github_job.stderr_done && (flags & 2) != 0 {
            var discard: u8[>..] = [];
            if proc_read_err(pid, discard, 4096) <= 0 { app.github_job.stderr_done = true; }
        }
        if app.github_job.stdout_done && app.github_job.stderr_done && (flags & 4) != 0 {
            let rc = proc_wait(pid);
            proc_close(pid);
            app.github_job.pid = -1;
            github_process_result(app, rc, now);
            if app.github_job.pid < 0 { github_wipe(app.github_reply); }
            return true;
        }
    }
    false
}
