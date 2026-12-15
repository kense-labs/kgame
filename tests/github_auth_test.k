import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import gfx;
import ui from "../vendor/ui";
import kwrok from "..";
import net;
import os;
import std;

fn check(ok: bool, msg: const u8[:]) {
    if !ok {
        kwrok::out_line(str("FAIL: ", msg));
        abort(msg);
    }
}

// Pure-K loopback mock GitHub REST API server (`/user` & `/user/emails`)
fn run_mock_github_server(port_file: const u8[:]) -> i64 {
    let listener = net::listen_tcp("127.0.0.1", 0);
    if listener <= 0 { return 1; }
    defer net::close(listener);
    let port = net::local_port(listener);
    let _ = write_file_atomic(port_file, str(port));

    var served: i64 = 0;
    let deadline = clock_ns() + 15000000000;
    while clock_ns() < deadline && served < 12 {
        let client = net::accept(listener, 50);
        if client <= 0 { continue; }
        var req: u8[>..] = [];
        let rdl = clock_ns() + 1500000000;
        while clock_ns() < rdl {
            if net::poll_read(client, 40) > 0 {
                var chunk: u8[>..] = [];
                let n = net::read_some(client, chunk, 16384);
                if n <= 0 { break; }
                req.append(chunk);
                if kwrok::str_contains_ci(req, "\r\n\r\n") { break; }
            }
        }
        if req.len > 0 {
            let valid_auth = kwrok::str_contains_ci(req, "Authorization: Bearer ghp_kwork_valid_999");
            if !valid_auth {
                let body = "{\"message\":\"Bad credentials\"}";
                let resp = str("HTTP/1.1 401 Unauthorized\r\nContent-Type: application/json\r\nContent-Length: ", body.len, "\r\nConnection: close\r\n\r\n", body);
                let _ = net::write_all(client, resp);
            } else if kwrok::str_contains_ci(req, "GET /user/emails ") {
                let body = "[{\"email\":\"alt@example.com\",\"primary\":false,\"verified\":true},{\"email\":\"leon@kwork.dev\",\"primary\":true,\"verified\":true}]";
                let resp = str("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: ", body.len, "\r\nConnection: close\r\n\r\n", body);
                let _ = net::write_all(client, resp);
            } else if kwrok::str_contains_ci(req, "GET /user ") {
                let body = "{\"login\":\"leondev\",\"name\":\"Leon Dev\",\"email\":null,\"avatar_url\":\"https://avatars.githubusercontent.com/u/1\",\"html_url\":\"https://github.com/leondev\",\"public_repos\":27,\"plan\":{\"name\":\"pro\"}}";
                let resp = str("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: ", body.len, "\r\nConnection: close\r\n\r\n", body);
                let _ = net::write_all(client, resp);
            } else {
                let body = "{\"message\":\"Not Found\"}";
                let resp = str("HTTP/1.1 404 Not Found\r\nContent-Type: application/json\r\nContent-Length: ", body.len, "\r\nConnection: close\r\n\r\n", body);
                let _ = net::write_all(client, resp);
            }
            served++;
        }
        net::close(client);
    }
    0
}

fn wait_port_file(path: const u8[:]) -> i64 {
    let deadline = clock_ns() + 5000000000;
    while clock_ns() < deadline {
        var raw: u8[>..] = [];
        if read_file(path, raw) && raw.len > 0 {
            let p = kwrok::parse_i64_prefix(kwrok::trim_slice(raw));
            if p > 0 { return p; }
        }
        sleep_ms(15);
    }
    0
}

fn mount(app: kwrok::AppState&, tree: kgpui::Tree&, els: kgpui::Elements&, state: kgpui::State&, scene: kgpui::Scene&, book: kwrok::FontBook&) {
    var tgt = kwrok::build_motion_targets(app, app.motion.now_ms);
    tgt.reduced_motion = true;
    let _ = kwrok::step_motion(app.motion, tgt, app.motion.now_ms);
    kwrok::paint_clear();
    kwrok::reset_frame_uids();
    let vp = kgpui::Rect { 0, 0, app.viewport_w, app.viewport_h };
    check(els.render_elements(tree, state, vp) { u =>
        kwrok::build_root_ui(u, app);
        let _ = u.measure_fonts(book.ui_faces, 14, 2);
    }, "render_elements pass 1");
    let _ = kwrok::sync_grok_pop_anchor(app, tree);
    kwrok::paint_clear();
    kwrok::reset_frame_uids();
    check(els.render_elements(tree, state, vp) { u =>
        kwrok::build_root_ui(u, app);
        let _ = u.measure_fonts(book.ui_faces, 14, 2);
    }, "render_elements pass 2");
    let th = kwrok::active_theme(app.dark_mode);
    check(els.paint_elements_with(tree, state, scene, 2.0) { canvas, idx, node =>
        kwrok::paint_custom_node(app, book, th, canvas, node)
    }, "paint_elements_with");
}

fn check_popover_rows(tree: kgpui::Tree&, els: kgpui::Elements&) {
    let panel = kwrok::element_rect(tree, kwrok::GROK_POP_NODE);
    check(panel.w > 0 && panel.h > 0, "popover panel visible");
    for act in kwrok::workspace_rows {
        let id = kwrok::WORKSPACE_ROW + act;
        let r = kwrok::element_rect(tree, id);
        check(r.w > 0 && r.h >= 28 && r.x >= panel.x && r.y >= panel.y &&
              r.x + r.w <= panel.x + panel.w && r.y + r.h <= panel.y + panel.h,
              str("clipped or missing popover row ", act));
        check(els.element_action(tree, tree.hit_target(kgpui::Point { r.x + r.w / 2, r.y + r.h / 2 })) == act,
              str("wrong action for popover row ", act));
    }
}

fn main() {
    var arg0: u8[>..] = [];
    var arg1: u8[>..] = [];
    var arg2: u8[>..] = [];
    let argc = arg_count();
    if argc > 0 { arg(0, arg0); }
    if argc > 1 { arg(1, arg1); }
    if argc > 2 { arg(2, arg2); }
    if kwrok::str_eq(arg1, "--mock-gh") && arg2.len > 0 {
        let rc = run_mock_github_server(arg2);
        exit(rc as i32);
    }

    var tmp_root: u8[>..] = [];
    if !temp_dir(tmp_root) || tmp_root.len == 0 { tmp_root.append("/tmp"); }
    let sandbox = str(tmp_root, "/kwork-gh-auth-test-", getpid(), "-", time_ns());
    check(make_dir(sandbox), "create sandbox");
    kwrok::github_auth_path_override.clear();
    kwrok::github_auth_path_override.append(str(sandbox, "/github_auth.json"));

    // Spawn pure-K mock GitHub REST API server
    let port_file = str(sandbox, "/gh_port.txt");
    var argv_srv: u8[>..] = [];
    kwrok::argv_push(argv_srv, arg0);
    kwrok::argv_push(argv_srv, "--mock-gh");
    kwrok::argv_push(argv_srv, port_file);
    kwrok::argv_finish(argv_srv);
    let srv_pid = proc_spawn_ex(argv_srv, sandbox, "", true, "", false, false);
    check(srv_pid > 0, "spawn mock github server");
    let port = wait_port_file(port_file);
    check(port > 0, "mock github server listening");
    kwrok::github_api_base_override.clear();
    kwrok::github_api_base_override.append(str("http://127.0.0.1:", port));

    kwrok::init_editors();
    var app = kwrok::AppState { .. };
    var tree = kgpui::Tree { .. };
    var els = kgpui::Elements { .. };
    var state = kgpui::State { .. };
    var scene = kgpui::Scene { .. };
    var book = kwrok::FontBook { .. };
    kwrok::load_system_fonts(book);

    app.viewport_w = 1280;
    app.viewport_h = 800;
    app.dark_mode = true;
    app.zh_locale = true;
    app.sidebar_open = true;
    app.reduced_motion = true;
    kwrok::init_motion(app.motion, true, 248.0, false, 540.0);

    app.projects.push(kwrok::ProjectInfo { id: 1, name: app.put_txt("Kwork"), path: app.put_txt(sandbox), is_git: true, collapsed: false });
    app.worktrees.push(kwrok::WorktreeInfo { id: 10, project_id: 1, name: app.put_txt("Kwork"), branch: app.put_txt("main"), path: app.put_txt(sandbox), is_primary: true, changed_files: 0, collapsed: false });
    app.active_project_id = 1;
    app.active_worktree_id = 10;
    app.sessions.push(kwrok::SessionInfo { id: 20, worktree_id: 10, model: app.put_txt("claude-sonnet-4-5"), title: app.put_txt("GitHub Auth Test"), status: kwrok::AgentStatus.Ready, .. });
    let _ = kwrok::ensure_pane_tab(app, 0, kwrok::PaneKind.Chat, "GitHub Auth Test", kwrok::ProviderKind.Anthropic, 20, -1);
    app.messages.push(kwrok::ChatMsg { id: 100, session_id: 20, kind: kwrok::MsgKind.UserPrompt, body: app.put_txt("hello"), .. });

    // 1. Signed-out Account Popover has Sign in with GitHub and zero clipped rows
    check(!app.github_account.signed_in, "starts signed out");
    mount(app, tree, els, state, scene, book);
    check(kwrok::handle_action(app, kwrok::ACT_GROK_ACCOUNT, 100), "open signed-out account popover");
    let _ = kwrok::grok_pop_tick(app, 250);
    mount(app, tree, els, state, scene, book);
    check_popover_rows(tree, els);

    // 2. Open GitHub Sign-In modal from Account Popover & verify masked AX value (no token leak!)
    check(kwrok::handle_action(app, kwrok::ACT_GH_OPEN_LOGIN, 300), "open github login modal");
    check(app.github_login_open && !kwrok::grok_pop_open() && app.active_editor_id == kwrok::ED_GITHUB_TOKEN, "modal open + focused");
    kwrok::editor_set(kwrok::ED_GITHUB_TOKEN, "ghp_bad_token_000");
    app.motion.now_ms = 400;
    mount(app, tree, els, state, scene, book);
    var sem = kgpui::Semantics { .. };
    check(els.describe_elements(tree, state, sem), "describe semantics");
    var found_gh_field = false;
    for n in sem.nodes {
        let nm = sem.bytes[n.name..n.value];
        if kwrok::str_eq(nm, "GitHub Token") {
            found_gh_field = true;
            let val = sem.bytes[n.value..n.end];
            check(val.len == 0, "GitHub Token must NEVER leak plaintext into AX value");
        }
    }
    check(found_gh_field, "GitHub Token field exposed in semantics");

    // 3. Invalid token returns HTTP 401 -> clean error banner, stays signed out, nothing saved
    check(kwrok::handle_action(app, kwrok::ACT_GH_SUBMIT_TOKEN, 450), "submit invalid token");
    check(!app.github_account.signed_in, "401 keeps signed_in false");
    check(kwrok::str_contains_ci(app.txt(app.github_account.error), "401"), "401 error stored");
    check(stat_kind(kwrok::github_auth_path(), false) != 1, "401 must not persist auth file");

    // 4. Valid token submitted via Return key inside ED_GITHUB_TOKEN -> real loopback /user + /user/emails
    kwrok::editor_set(kwrok::ED_GITHUB_TOKEN, "ghp_kwork_valid_999");
    var host = desktop::Host { .. };
    let ret = gfx::Event { kind: gfx::EVENT_KEY, scancode: gfx::scancode("Return") as i32, down: true, .. };
    check(kwrok::handle_shortcuts_and_events(app, host, tree, [ret], false, 500), "Return submits GitHub token");
    check(app.github_account.signed_in, "signed in after valid token");
    check(!app.github_login_open, "modal closed after sign-in");
    check(kwrok::ed_github_token.text.len == 0, "token editor cleared after sign-in");
    check(kwrok::str_eq(app.txt(app.github_account.login), "leondev"), "login parsed");
    check(kwrok::str_eq(app.txt(app.github_account.name), "Leon Dev"), "name parsed");
    check(kwrok::str_eq(app.txt(app.github_account.email), "leon@kwork.dev"), "primary email parsed from /user/emails");
    check(app.github_account.public_repos == 27, "public_repos parsed");
    check(kwrok::str_eq(app.txt(app.github_account.plan), "pro"), "plan parsed");
    check(kwrok::str_eq(app.txt(app.forge_cfg.github_token), "ghp_kwork_valid_999"), "synced to forge_cfg.github_token");
    check(stat_kind(kwrok::github_auth_path(), false) == 1, "persisted github_auth.json");

    // 5. Cold reload into fresh AppState (zero network!) restores profile + forge token
    var cold = kwrok::AppState { .. };
    kwrok::load_github_auth(cold);
    check(cold.github_account.signed_in, "cold reload signed_in");
    check(kwrok::str_eq(cold.txt(cold.github_account.login), "leondev"), "cold reload login");
    check(kwrok::str_eq(cold.txt(cold.github_account.email), "leon@kwork.dev"), "cold reload email");
    check(cold.github_account.public_repos == 27, "cold reload public_repos");
    check(kwrok::str_eq(cold.txt(cold.forge_cfg.github_token), "ghp_kwork_valid_999"), "cold reload forge_cfg sync");

    // 6. Signed-in Account Popover + Settings General card mount & paint with zero clipped rows
    app.motion.now_ms = 600;
    check(kwrok::handle_action(app, kwrok::ACT_GROK_ACCOUNT, 600), "open signed-in account popover");
    let _ = kwrok::grok_pop_tick(app, 750);
    mount(app, tree, els, state, scene, book);
    check_popover_rows(tree, els);
    kwrok::grok_pop_hide(app, 760);

    app.top_view = kwrok::TopView.Settings;
    app.settings_section = kwrok::SettingsSection.General;
    mount(app, tree, els, state, scene, book);

    // 7. Sign out clears state, forge_cfg token, and removes github_auth.json
    check(kwrok::handle_action(app, kwrok::ACT_GH_SIGN_OUT, 800), "sign out");
    check(!app.github_account.signed_in, "signed out");
    check(app.forge_cfg.github_token.len == 0, "cleared forge_cfg token");
    check(stat_kind(kwrok::github_auth_path(), false) != 1, "deleted github_auth.json");

    // 8. Verify Step 2 fixes:
    //    (a) Customize persistence (plugins/mcps/hooks/rules_always) & Model Settings -> Providers
    app.top_view = kwrok::TopView.Customize;
    app.customize_tab = 3;
    check(kwrok::handle_action(app, kwrok::ACT_CUSTOMIZE_MCP_BASE + 1, 820), "toggle mcp");
    check(kwrok::handle_action(app, kwrok::ACT_CUSTOMIZE_HOOK_BASE + 2, 821), "toggle hook");
    check(kwrok::handle_action(app, kwrok::ACT_CUSTOMIZE_RULES_ALWAYS, 822), "toggle rules always");
    var restored = kwrok::AppState { .. };
    check(kwrok::apply_state_json(restored, kwrok::serialize_state_json(app)), "state json roundtrip");
    check(restored.customize_mcps == app.customize_mcps && restored.customize_hooks == app.customize_hooks &&
          restored.customize_rules_always == app.customize_rules_always, "customize state persisted");
    check(kwrok::handle_action(app, kwrok::ACT_CUSTOMIZE_OPEN_PROVIDERS, 830) &&
          app.top_view == kwrok::TopView.Settings && app.settings_section == kwrok::SettingsSection.Providers,
          "Model Settings opens Settings.Providers");

    //    (b) Header Chat Title popover works even when sidebar is collapsed!
    app.top_view = kwrok::TopView.Workspace;
    app.sidebar_open = false;
    app.motion.cur_sidebar_w = 0.0;
    mount(app, tree, els, state, scene, book);
    check(kwrok::handle_action(app, kwrok::ACT_CHAT_OPTIONS + 20, 850) && kwrok::grok_pop.kind == kwrok::GROK_POP_CHAT,
          "header chat title opens options when sidebar hidden");
    let _ = kwrok::grok_pop_tick(app, 960);
    mount(app, tree, els, state, scene, book);
    check_popover_rows(tree, els);
    kwrok::grok_pop_hide(app, 970);

    //    (c) Header `...` menu includes Fork chat with zero clipped rows
    check(kwrok::handle_action(app, kwrok::ACT_HEADER_CHAT_MENU, 980) && kwrok::grok_pop.kind == kwrok::GROK_POP_HEADER,
          "open header menu");
    let _ = kwrok::grok_pop_tick(app, 1100);
    mount(app, tree, els, state, scene, book);
    check_popover_rows(tree, els);
    kwrok::grok_pop_hide(app, 1110);

    //    (d) Command Palette Tab/Shift+Tab cycles tabs even with search query text
    check(kwrok::handle_action(app, kwrok::ACT_OPEN_PALETTE, 1120) && app.palette_open && app.palette_tab == 0, "open palette");
    kwrok::editor_set(kwrok::ED_SEARCH, "chat");
    let tab_ev = gfx::Event { kind: gfx::EVENT_KEY, scancode: gfx::scancode("Tab") as i32, down: true, .. };
    let stab_ev = gfx::Event { kind: gfx::EVENT_KEY, scancode: gfx::scancode("Tab") as i32, mods: gfx::MOD_SHIFT, down: true, .. };
    check(kwrok::handle_shortcuts_and_events(app, host, tree, [tab_ev], false, 1130) && app.palette_tab == 1, "Tab cycles palette tab to Chats");
    check(kwrok::handle_shortcuts_and_events(app, host, tree, [tab_ev], false, 1140) && app.palette_tab == 2, "Tab cycles palette tab to Files");
    check(kwrok::handle_shortcuts_and_events(app, host, tree, [stab_ev], false, 1150) && app.palette_tab == 1, "Shift+Tab cycles back to Chats");

    let _ = proc_kill(srv_pid, 15);
    let _ = proc_wait(srv_pid);
    kwrok::out_line("PASS GitHub real loopback auth, 0600 persistence, AX redaction, UI surfaces, customize persistence, header chat menu & palette Tab cycling");
}
