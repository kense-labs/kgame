namespace kwrok;
import os;
import std;
import math;
import kgpui;
import gfx;
import src.ui.github_login;
import src.kar.github_keychain;
import src.kar.github_login;

let ACT_GH_OPEN_LOGIN: i64   = 4970;
let ACT_GH_CLOSE_LOGIN: i64  = 4971;
let ACT_GH_SUBMIT_TOKEN: i64 = 4972;
let ACT_GH_IMPORT_LOCAL: i64 = 4973;
let ACT_GH_CREATE_TOKEN: i64 = 4974;
let ACT_GH_OPEN_PROFILE: i64 = 4975;
let ACT_GH_REFRESH: i64      = 4976;
let ACT_GH_SIGN_OUT: i64     = 4977;
let ACT_GH_DEVICE: i64       = 4978;
let ACT_GH_COPY_CODE: i64    = 4979;
let ACT_GH_OPEN_DEVICE: i64  = 4980;
let ACT_GH_SETUP_CLIENT: i64 = 4981;
let ACT_GH_SAVE_CLIENT: i64  = 4982;
let ACT_GH_BACK: i64         = 4983;
let ACT_GH_CANCEL: i64       = 4984;
let ACT_GH_END: i64          = 4985;

let GITHUB_DEVICE_URL = "https://github.com/login/device";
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
    expires_at: i64 = 0,
    keychain_id: Span = Span { 0, 0 },
    legacy: bool = false,
    error: Span = Span { 0, 0 },
}

var github_api_base_override: u8[>..] = [];
var github_auth_path_override: u8[>..] = [];

fn github_token_syntax_ok(tok: const u8[:]) -> bool {
    if tok.len < 6 || tok.len > 512 { return false; }
    for b in tok {
        if b <= 32 || b >= 127 || b == '"' || b == '\\' { return false; }
    }
    true
}

fn github_display_name(app: AppState&) -> const u8[:] {
    if !app.github_account.signed_in { return "Kwork"; }
    let nm = trim_slice(app.txt(app.github_account.name));
    if nm.len > 0 { return nm; }
    let lg = trim_slice(app.txt(app.github_account.login));
    if lg.len > 0 { return lg; }
    "GitHub"
}

fn github_avatar_initial(app: AppState&, out: u8[>..]&) {
    out.clear();
    if !app.github_account.signed_in {
        out.push('K');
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
    if !str_starts_with(url, "https://github.com/") { return false; }
    var o: u8[>..] = [];
    var e: u8[>..] = [];
    run_cmd_sync(["/usr/bin/open", url], "", o, e, 2500) == 0
}

fn github_expired(app: AppState&) -> bool {
    app.github_account.signed_in && app.github_account.expires_at > 0 &&
        time_ns() / 1000000000 >= app.github_account.expires_at
}

// Expiration and background refresh can change the account while a menu
// is open. Keep the selected action only if it still exists.
fn refresh_github_actions(app: AppState&) {
    if grok_pop.kind == GROK_POP_ACCOUNT {
        let i = grok_pop.cursor;
        let old = if i >= 0 && i < workspace_rows.len { workspace_rows[i] } else { -1 };
        workspace_choices(app);
        grok_pop.cursor = workspace_row_index(old);
    }
    if app.palette_open && app.picker == Picker.All && app.palette_tab == 0 {
        let i = app.palette_selected;
        let old = if i >= 0 && i < app.pick_rows.len { app.pick_rows[i].action } else { -1 };
        picker_refresh(app, true);
        if (old == ACT_GH_SIGN_OUT && !app.github_account.signed_in) ||
           (old == ACT_GH_OPEN_LOGIN && app.github_account.signed_in) { app.palette_selected = -1; }
    }
}

fn github_clear_account(app: AppState&) -> bool {
    let removed = github_remove_auth(app);
    let tok = app.github_account.token;
    if tok.len > 0 && str_eq(app.txt(app.forge_cfg.github_token), app.txt(tok)) {
        app.forge_cfg.github_token = arena_empty();
    }
    for i in tok.len { app.arena_bytes[tok.start + i] = 0; }
    app.github_account = GitHubAccount { .. };
    refresh_github_actions(app);
    removed
}

fn github_reset_field(app: AppState&, setup: bool) {
    app.github_job.client_setup = setup;
    app.github_job.client_repair = false;
    app.github_job.client_revision = 0;
    app.github_job.button_focus = 0;
    app.github_account.error = arena_empty();
    app.text_drag.id = ED_NONE;
    for i in ed_github_token.text.len { ed_github_token.text[i] = 0; }
    for i in ed_github_token.bytes.len { ed_github_token.bytes[i] = 0; }
    for i in ed_github_token.preedit.len { ed_github_token.preedit[i] = 0; }
    editor_set(ED_GITHUB_TOKEN, "");
    field_offsets[ED_GITHUB_TOKEN] = 0;
    app.active_editor_id = ED_GITHUB_TOKEN;
}

fn github_close_modal(app: AppState&, now: i64) {
    if !app.github_login_open { return; }
    app.github_login_open = false;
    github_reset_field(app, false);
    restore_workspace_focus(app, now);
}

fn github_open_modal(app: AppState&) {
    cancel_tab_drag(app);
    close_popovers(app);
    app.palette_open = false;
    app.create_modal_open = false;
    app.github_login_open = true;
    github_reset_field(app, false);
    app.pty_focused = false;
    github_read_client(app);
}

fn github_auth_dispatch(app: AppState&, act: i64, now: i64) -> bool {
    let zh = app.zh_locale;
    if act == ACT_GH_CLOSE_LOGIN || act == ACT_GH_CANCEL {
        if !app.github_login_open { return false; }
        cancel_github_login(app);
        github_close_modal(app, now);
        return true;
    }
    if act == ACT_GH_SIGN_OUT {
        if !app.github_account.signed_in { return false; }
        cancel_github_login(app);
        let removed = github_clear_account(app);
        show_toast(app, if removed { tr(zh, "已退出 GitHub 登录", "Signed out of GitHub") }
            else { tr(zh, "本次会话已退出，无法完全删除本地登录记录", "Signed out for this session. Local cleanup failed.") }, !removed, now);
        return true;
    }
    if act == ACT_GH_OPEN_PROFILE && app.github_account.signed_in {
        if !github_open_external_url(app.txt(app.github_account.html_url)) {
            show_toast(app, tr(zh, "无法打开 GitHub 主页", "Could not open your GitHub profile."), true, now);
        }
        return true;
    }
    if app.github_login_open && app.github_job.stage == GitHubStage.Poll {
        if act == ACT_GH_COPY_CODE {
            let copied = gfx::set_clipboard(app.txt(app.github_job.user_code));
            show_toast(app, if copied { tr(zh, "设备码已复制", "Device code copied") }
                else { tr(zh, "无法复制，请手动输入", "Could not copy. Enter the code manually.") }, !copied, now);
            return true;
        }
        if act == ACT_GH_OPEN_DEVICE {
            if !github_open_external_url(GITHUB_DEVICE_URL) {
                show_toast(app, tr(zh, "请访问 github.com/login/device", "Visit github.com/login/device"), true, now);
            }
            return true;
        }
    }
    if app.github_job.stage != GitHubStage.Idle { return false; }
    if app.github_login_open && app.github_job.client_setup {
        if act == ACT_GH_BACK {
            github_reset_field(app, false);
            github_read_client(app);
            return true;
        }
        if act != ACT_GH_SAVE_CLIENT { return false; }
        app.github_job.button_focus = 0;
        app.active_editor_id = ED_GITHUB_TOKEN;
        let id = trim_slice(ed_github_token.text);
        if !github_public_client_id(id) {
            app.github_account.error = app.put_txt(tr(zh, "请填写 20 位 OAuth App Client ID，勿粘贴密钥或令牌。", "Enter a 20-character OAuth App Client ID, never a secret or token."));
        } else if !github_store_client(id, app.github_job.client_repair, app.github_job.client_revision) {
            app.github_account.error = app.put_txt(tr(zh, "无法保存，请检查已有配置或目录权限。", "Could not save. Check existing settings and folder permissions."));
        } else {
            github_reset_field(app, false);
            github_read_client(app);
        }
        return true;
    }
    if act == ACT_GH_REFRESH && app.github_account.signed_in {
        app.github_job.pending.legacy = app.github_account.legacy;
        let token = str(app.txt(app.github_account.token));
        let source = str(app.txt(app.github_account.source));
        show_toast(app, tr(zh, "正在刷新 GitHub 资料…", "Refreshing GitHub profile…"), false, now);
        github_verify_token(app, token, source, now);
        return true;
    }
    if app.github_account.signed_in { return false; }
    if act == ACT_GH_OPEN_LOGIN || act == ACT_GH_IMPORT_LOCAL {
        if !app.github_login_open { github_open_modal(app); }
        if act == ACT_GH_OPEN_LOGIN { return true; }
    }
    if !app.github_login_open { return false; }
    if act == ACT_GH_SETUP_CLIENT && app.github_client_id.len == 0 {
        var previous: u8[>..] = [];
        defer github_wipe(previous);
        if env("KWORK_GITHUB_CLIENT_ID", previous) && previous.len > 0 {
            app.github_account.error = app.put_txt(tr(zh, "请更正或移除 KWORK_GITHUB_CLIENT_ID 后重启。", "Fix or unset KWORK_GITHUB_CLIENT_ID and restart."));
            return true;
        }
        let path = str(config_dir_path(), "/github_client_id");
        let repair = stat_kind(path, false) != 0;
        if repair {
            if !github_client_file(path, previous) {
                app.github_account.error = app.put_txt(tr(zh, "无法安全读取 github_client_id，请检查该文件。", "Check the unreadable or unsupported github_client_id file."));
                return true;
            }
            if github_public_client_id(trim_slice(previous)) {
                github_reset_field(app, false);
                github_read_client(app);
                return true;
            }
        }
        github_reset_field(app, true);
        app.github_job.client_repair = repair;
        if repair { app.github_job.client_revision = hash(previous); }
        return true;
    }
    if act == ACT_GH_CREATE_TOKEN {
        app.github_job.button_focus = 0;
        app.active_editor_id = ED_GITHUB_TOKEN;
        let opened = github_open_external_url("https://github.com/settings/tokens/new?scopes=read:user,user:email&description=Kwork");
        if !opened { show_toast(app, tr(zh, "请访问 github.com/settings/tokens/new", "Visit github.com/settings/tokens/new"), true, now); }
        return true;
    }
    if act != ACT_GH_DEVICE && act != ACT_GH_SUBMIT_TOKEN && act != ACT_GH_IMPORT_LOCAL { return false; }
    app.github_account.error = arena_empty();
    app.github_job.button_focus = 0;
    app.active_editor_id = ED_NONE;
    app.text_drag.id = ED_NONE;
    if act == ACT_GH_DEVICE {
        if !github_request(app, GitHubStage.Device, now) {
            github_login_error(app, tr(zh, "无法启动 GitHub 设备授权", "Could not start GitHub device authorization."), now);
        }
    } else if act == ACT_GH_IMPORT_LOCAL {
        github_import_local(app, now);
    } else {
        github_verify_token(app, ed_github_token.text, "token", now);
    }
    true
}

// Use action identities rather than row numbers. Device polling may change
// the visible buttons while the user is navigating with the keyboard.
fn github_focus_target(app: AppState&) -> i64 {
    if app.active_editor_id == ED_GITHUB_TOKEN { return ACT_FOCUS_ED_BASE + ED_GITHUB_TOKEN; }
    app.github_job.button_focus
}

fn github_focus_step(app: AppState&, step: i64) -> i64 {
    let field = ACT_FOCUS_ED_BASE + ED_GITHUB_TOKEN;
    var actions: i64[>..] = [];
    actions.push(ACT_GH_CLOSE_LOGIN);
    if app.github_job.stage == GitHubStage.Poll {
        actions.push(ACT_GH_COPY_CODE);
        actions.push(ACT_GH_CANCEL);
        actions.push(ACT_GH_OPEN_DEVICE);
    } else if app.github_job.stage != GitHubStage.Idle {
        actions.push(ACT_GH_CANCEL);
    } else if app.github_job.client_setup {
        actions.push(field);
        actions.push(ACT_GH_BACK);
        actions.push(ACT_GH_SAVE_CLIENT);
    } else {
        if app.github_client_id.len > 0 { actions.push(ACT_GH_DEVICE); }
        actions.push(ACT_GH_IMPORT_LOCAL);
        actions.push(ACT_GH_CREATE_TOKEN);
        actions.push(field);
        if app.github_client_id.len == 0 { actions.push(ACT_GH_SETUP_CLIENT); }
        actions.push(ACT_GH_CANCEL);
        if trim_slice(ed_github_token.text).len > 0 { actions.push(ACT_GH_SUBMIT_TOKEN); }
    }
    let current = github_focus_target(app);
    var pos = if step < 0 { 0 } else { -1 };
    for i in actions.len {
        if actions[i] == current { pos = i; break; }
    }
    // A stale focus cannot activate a replacement control.
    if step == 0 { return if pos < 0 { 0 } else { current }; }
    let target = actions[(pos + step + actions.len) % actions.len];
    app.active_editor_id = if target == field { ED_GITHUB_TOKEN } else { ED_NONE };
    app.github_job.button_focus = if target == field { 0 } else { target };
    app.text_drag.id = ED_NONE;
    target
}

fn github_apply_field(app: AppState&, batch: gfx::Event[>..<]&) -> bool {
    if batch.len == 0 { return false; }
    let before = ed_github_token.revision;
    let changed = editor_edit_events(ED_GITHUB_TOKEN, batch);
    batch.clear();
    if ed_github_token.revision != before { app.github_account.error = arena_empty(); }
    changed
}

// The modal must own all keyboard events, even over a terminal, an open
// automation or a tab switcher. Never copy a masked credential to the clipboard.
fn github_login_events(app: AppState&, tree: kgpui::Tree&, events: const gfx::Event[:], now: i64) -> bool {
    var dirty = false;
    var batch: gfx::Event[>..<] = [];
    for e in events {
        let key = e.kind == gfx::EVENT_KEY && e.down;
        if key && e.scancode == gfx::scancode("Escape") {
            if e.repeat { continue; }
            return github_auth_dispatch(app, if app.github_job.client_setup { ACT_GH_BACK } else { ACT_GH_CLOSE_LOGIN }, now);
        }
        let plain = key && (e.mods & (gfx::MOD_GUI | gfx::MOD_CTRL | gfx::MOD_ALT)) == 0;
        if plain && e.scancode == gfx::scancode("Tab") {
            if ed_github_token.composing || e.repeat { continue; }
            let _ = github_apply_field(app, batch);
            let _ = github_focus_step(app, if (e.mods & gfx::MOD_SHIFT) != 0 { -1 } else { 1 });
            dirty = true;
            continue;
        }
        let enter = key && (e.scancode == gfx::scancode("Return") || e.scancode == gfx::scancode("KP Enter"));
        if plain && !e.repeat && !ed_github_token.composing && app.active_editor_id != ED_GITHUB_TOKEN &&
           (enter || e.scancode == gfx::scancode("Space")) {
            let target = github_focus_step(app, 0);
            if target > 0 { return github_auth_dispatch(app, target, now); }
        }
        if app.github_job.stage != GitHubStage.Idle { continue; }
        if e.kind == gfx::EVENT_MOUSE_MOTION && app.text_drag.id == ED_GITHUB_TOKEN {
            if !drag_text(app, tree, e.x, e.y) { app.text_drag.id = ED_NONE; }
            dirty = true;
        }
        if e.kind == gfx::EVENT_MOUSE_BUTTON || e.kind == gfx::EVENT_FOCUS_LOST || e.kind == gfx::EVENT_KEY || e.kind == gfx::EVENT_TEXT {
            app.text_drag.id = ED_NONE;
        }
        if e.kind == gfx::EVENT_MOUSE_BUTTON && e.down && e.button == gfx::MOUSE_LEFT {
            if point_in_editor(app, tree, e.x, e.y, max(1, e.clicks), (e.mods & gfx::MOD_SHIFT) != 0) {
                app.github_job.button_focus = 0;
                dirty = true;
            }
        }
        if app.active_editor_id != ED_GITHUB_TOKEN { continue; }
        if e.kind == gfx::EVENT_KEY && e.down {
            if (e.mods & (gfx::MOD_GUI | gfx::MOD_CTRL)) != 0 &&
               (e.scancode == gfx::scancode("C") || e.scancode == gfx::scancode("X")) { continue; }
            if enter {
                if !plain || e.repeat || ed_github_token.composing { continue; }
                let _ = github_apply_field(app, batch);
                return github_auth_dispatch(app, if app.github_job.client_setup { ACT_GH_SAVE_CLIENT } else { ACT_GH_SUBMIT_TOKEN }, now);
            }
        }
        if e.kind == gfx::EVENT_KEY || e.kind == gfx::EVENT_TEXT || e.kind == gfx::EVENT_FOCUS_LOST { batch.push(e); }
    }
    github_apply_field(app, batch) || dirty
}
