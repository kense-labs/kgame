import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import ffi;
import gfx;
import ui from "../vendor/ui";
import kgame from "..";
import kstudio_fixture;
import project_store_fixture;
import project_github_fixture;
import project_dialog_fixture;
import net;
import os;
import std;

fn check(ok: bool, msg: const u8[:]) {
    if !ok {
        kgame::out_line(str("FAIL: ", msg));
        abort(msg);
    }
}

let fixture_client = "Ov23li0123456789ABCD";

fn focus_control(app: kgame::AppState&, tree: kgpui::Tree&, expected: i64, backwards: bool = false) {
    let tab = gfx::Event { kind:gfx::EVENT_KEY, scancode:gfx::scancode("Tab") as i32,
        mods:if backwards { gfx::MOD_SHIFT } else { 0 }, down:true, .. };
    check(kgame::github_login_events(app, tree, [tab], 400) && kgame::github_focus_target(app) == expected &&
        app.github_job.pid < 0, "modal Tab order or unintended login");
}

fn exercise_client_setup(app: kgame::AppState&, tree: kgpui::Tree&) {
    let space = gfx::Event { kind:gfx::EVENT_KEY, scancode:gfx::scancode("Space") as i32, down:true, .. };
    let enter = gfx::Event { kind:gfx::EVENT_KEY, scancode:gfx::scancode("Return") as i32, down:true, .. };
    let esc = gfx::Event { kind:gfx::EVENT_KEY, scancode:gfx::scancode("Escape") as i32, down:true, .. };
    let file = str(kgame::config_dir_path(), "/github_client_id");
    check(app.github_client_id.len == 0 && stat_kind(file, false) == 0, "clean setup");
    focus_control(app, tree, kgame::ACT_GH_SETUP_CLIENT);
    focus_control(app, tree, kgame::ACT_GH_CANCEL);
    focus_control(app, tree, kgame::ACT_GH_SUBMIT_TOKEN);
    var repeated = enter;
    repeated.repeat = true;
    let ignored = gfx::Event { kind:gfx::EVENT_TEXT, codepoint:65, .. };
    let _ = kgame::github_login_events(app, tree, [repeated, ignored], 400);
    check(app.github_job.pid < 0 && kgame::ed_github_token.text == "ghp_bad_token_000", "repeat or text activated a button");
    focus_control(app, tree, kgame::ACT_GH_CLOSE_LOGIN);
    focus_control(app, tree, kgame::ACT_GH_IMPORT_LOCAL);
    focus_control(app, tree, kgame::ACT_GH_CREATE_TOKEN);
    focus_control(app, tree, kgame::ACT_FOCUS_ED_BASE + kgame::ED_GITHUB_TOKEN);
    focus_control(app, tree, kgame::ACT_GH_SETUP_CLIENT);
    check(kgame::github_login_events(app, tree, [space], 400) && app.github_job.client_setup, "Space opens offline browser setup");
    check(kgame::ed_github_token.text.len == 0 && kgame::ed_github_token.history.len == 0, "no previous token in setup");
    for example in ["ghp_do_not_save_0000", "github_pat_example_00000000", "1234567890123456789012345678901234567890", "malformed", "Ov12345678901234567!"] {
        check(!kgame::github_public_client_id(example), "reject malformed client IDs and secrets");
    }
    kgame::editor_set(kgame::ED_GITHUB_TOKEN, "ghp_do_not_save_0000");
    check(kgame::github_auth_dispatch(app, kgame::ACT_GH_SAVE_CLIENT, 401), "reject malformed client ID");
    check(app.github_job.client_setup && app.github_account.error.len > 0 && stat_kind(file, false) == 0, "no secret on disk");
    check(!kgame::github_auth_dispatch(app, kgame::ACT_GH_SUBMIT_TOKEN, 402) && app.github_job.pid < 0, "setup cannot submit credentials");
    check(kgame::github_login_events(app, tree, [esc], 403) && !app.github_job.client_setup && app.github_login_open, "Esc back to sign-in");
    focus_control(app, tree, kgame::ACT_GH_SETUP_CLIENT);
    focus_control(app, tree, kgame::ACT_GH_CANCEL);
    focus_control(app, tree, kgame::ACT_GH_CLOSE_LOGIN); // empty token skips disabled submit
    focus_control(app, tree, kgame::ACT_GH_CANCEL, true);
    focus_control(app, tree, kgame::ACT_GH_SETUP_CLIENT, true);
    check(kgame::github_login_events(app, tree, [enter], 404) && app.github_job.client_setup, "reopen browser setup");
    var input: gfx::Event[>..<] = [];
    for c in fixture_client { input.push(gfx::Event { kind:gfx::EVENT_TEXT, codepoint:c, .. }); }
    check(kgame::github_login_events(app, tree, input, 405), "enter public client ID");
    focus_control(app, tree, kgame::ACT_GH_BACK);
    focus_control(app, tree, kgame::ACT_GH_SAVE_CLIENT);
    check(kgame::github_login_events(app, tree, [enter], 405), "save ID");
    check(!app.github_job.client_setup && app.github_job.pid < 0 && kgame::str_eq(app.txt(app.github_client_id), fixture_client), "read public client without sending request");
    check(kgame::ed_github_token.text.len == 0 && kgame::ed_github_token.history.len == 0 && kgame::ed_github_token.bytes.len == 0, "ID cannot be undone into PAT field");
    let other = "0123456789abcdeffedc";
    check(kgame::github_public_client_id(other) && !kgame::github_store_client(other), "preserve configured client");
    check(setenv("KGAME_GITHUB_CLIENT_ID", other), "fixture environment override");
    kgame::github_read_client(app);
    check(kgame::str_eq(app.txt(app.github_client_id), other), "environment takes precedence");
    let _ = unsetenv("KGAME_GITHUB_CLIENT_ID");
    kgame::github_read_client(app);
    check(kgame::str_eq(app.txt(app.github_client_id), fixture_client) && (stat_mode(file, false) & 63) == 0, "client file retained");
    check(kgame::github_login_events(app, tree, [esc], 406) && !app.github_login_open, "close after saving");
    app.github_client_id = kgame::arena_empty();
    check(kgame::handle_action(app, kgame::ACT_GH_OPEN_LOGIN, 407) &&
        kgame::str_eq(app.txt(app.github_client_id), fixture_client) && app.github_job.pid < 0, "offline reopen from disk");
}

fn exercise_client_repair(app: kgame::AppState&) {
    let file = str(kgame::config_dir_path(), "/github_client_id");
    let wrong = "ghp_not_a_client_id";
    check(write_file_atomic(file, wrong), "invalid local client fixture");
    kgame::github_read_client(app);
    check(app.github_client_id.len == 0, "a token-shaped value is never a public client");
    app.github_client_id = app.put_txt("bad_id");
    check(!kgame::github_request(app, kgame::GitHubStage.Device, 410) && app.github_job.pid < 0,
        "a malformed in-memory client cannot start a request");
    kgame::github_read_client(app);
    check(kgame::handle_action(app, kgame::ACT_GH_SETUP_CLIENT, 411) && app.github_job.client_repair &&
        kgame::ed_github_token.text.len == 0, "repair without displaying the invalid value");
    kgame::editor_set(kgame::ED_GITHUB_TOKEN, fixture_client);
    check(write_file_atomic(file, "changed"), "concurrent edit");
    check(kgame::handle_action(app, kgame::ACT_GH_SAVE_CLIENT, 412) && app.github_job.client_setup &&
        app.github_account.error.len > 0, "reject changed invalid configuration");
    var raw: u8[>..] = [];
    check(read_file(file, raw) && raw == "changed", "concurrent edit preserved");
    check(kgame::handle_action(app, kgame::ACT_GH_BACK, 413) &&
        kgame::handle_action(app, kgame::ACT_GH_SETUP_CLIENT, 414) && app.github_job.client_repair, "reopen repair");
    let other = "0123456789abcdeffedc";
    check(write_file_atomic(file, other), "another window configured a valid client");
    kgame::editor_set(kgame::ED_GITHUB_TOKEN, fixture_client);
    check(kgame::handle_action(app, kgame::ACT_GH_SAVE_CLIENT, 415) && app.github_job.client_setup &&
        kgame::handle_action(app, kgame::ACT_GH_BACK, 416) && app.txt(app.github_client_id) == other,
        "do not overwrite a new valid configuration");
    check(setenv("KGAME_GITHUB_CLIENT_ID", wrong), "invalid environment client");
    kgame::github_read_client(app);
    check(app.github_client_id.len == 0 && kgame::handle_action(app, kgame::ACT_GH_SETUP_CLIENT, 417) &&
        !app.github_job.client_setup && kgame::str_contains_ci(app.txt(app.github_account.error), "KGAME_GITHUB_CLIENT_ID") &&
        !kgame::str_contains_ci(app.txt(app.github_account.error), wrong), "explain invalid override without disclosing it");
    let _ = unsetenv("KGAME_GITHUB_CLIENT_ID");
    check(write_file_atomic(file, ""), "empty local client fixture");
    kgame::github_read_client(app);
    check(kgame::handle_action(app, kgame::ACT_GH_SETUP_CLIENT, 418) && app.github_job.client_repair, "repair empty client");
    kgame::editor_set(kgame::ED_GITHUB_TOKEN, fixture_client);
    check(kgame::handle_action(app, kgame::ACT_GH_SAVE_CLIENT, 419) && !app.github_job.client_setup &&
        !app.github_job.client_repair && app.github_job.pid < 0 && app.txt(app.github_client_id) == fixture_client &&
        stat_mode(file, false) == 384, "repair local client atomically and stay offline");
}

// Interpose only the final SecItem calls. The production code still loads
// Security.framework, builds real NSDictionary queries and decodes NSData.
// No test may read or modify the user's macOS Keychain.
var saved_key: u64 = 0;
var saved_data: u64 = 0;
var reject_save = false;
var reject_remove = false;
var read_error: i32 = 0;
fn sec_attr(query: u64, name: const u8[:]) -> u64 {
    macos::call(query, "objectForKey:", kgame::github_sec_symbol(name))
}
fn sec_match(query: u64) -> bool {
    saved_key != 0 && macos::flag1(macos::system.msg, saved_key, macos::selector("isEqual:"), sec_attr(query, "kSecAttrAccount")) != 0
}
export raw "github_mock_add" fn mock_add(query: u64, result: u64) -> i32 {
    if reject_save || saved_key != 0 || sec_attr(query, "kSecClass") != kgame::github_sec_symbol("kSecClassGenericPassword") ||
       !kgame::str_eq(kgame::web_string(sec_attr(query, "kSecAttrService")), "Kgame GitHub") { return -1; }
    saved_key = macos::get(sec_attr(query, "kSecAttrAccount"), "retain");
    saved_data = macos::get(sec_attr(query, "kSecValueData"), "retain");
    if saved_data == 0 || saved_key == 0 { return -1; }
    0
}
export raw "github_mock_read" fn mock_read(query: u64, result: u64) -> i32 {
    if read_error != 0 { return read_error; }
    if !sec_match(query) || sec_attr(query, "kSecReturnData") == 0 || result == 0 { return -25300; }
    ffi::store_u64(result, macos::get(saved_data, "retain"));
    0
}
export raw "github_mock_delete" fn mock_delete(query: u64) -> i32 {
    if reject_remove { return -1; }
    if !sec_match(query) { return -25300; }
    macos::notify0(macos::system.msg, saved_key, macos::selector("release"));
    macos::notify0(macos::system.msg, saved_data, macos::selector("release"));
    saved_key = 0;
    saved_data = 0;
    0
}

fn exercise_missing_key() {
    let path = kgame::github_auth_path();
    let old = "{\"version\":2,\"login\":\"former\",\"keychain_id\":\"missing-item\"}";
    let newer = "{\"version\":2,\"login\":\"latest\",\"keychain_id\":\"another-item\"}";
    check(saved_key == 0 && saved_data == 0 && stat_kind(path, false) == 0, "no existing account");
    check(write_file_atomic(path, newer) && chmod(path, 384), "concurrent account metadata");
    kgame::github_drop_missing_reference(path, old);
    var raw: u8[>..] = [];
    check(read_file(path, raw) && raw == newer, "a newer session survives stale cleanup");
    var stale = kgame::AppState { .. };
    kgame::load_github_auth(stale);
    check(!stale.github_account.signed_in && stat_kind(path, false) == 0,
        "a confirmed missing Keychain item no longer blocks saving the next login");
}

fn complete_login(app: kgame::AppState&, now: i64) {
    let end = clock_ns() + 5000000000;
    while clock_ns() < end && app.github_job.pid >= 0 {
        let _ = kgame::poll_github_login(app, now);
        sleep_ms(3);
    }
    check(app.github_job.pid < 0, "GitHub operation completed without a timeout");
}

fn respond(client: i64, status: const u8[:], body: const u8[:]) {
    let _ = net::write_all(client, str("HTTP/1.1 ", status, "\r\nContent-Type: application/json\r\nContent-Length: ",
        body.len, "\r\nConnection: close\r\n\r\n", body));
}

// Pure-K loopback mock GitHub REST API server (`/user` & `/user/emails`)
fn run_mock_github_server(port_file: const u8[:]) -> i64 {
    let listener = net::listen_tcp("127.0.0.1", 0);
    if listener <= 0 { return 1; }
    defer net::close(listener);
    let port = net::local_port(listener);
    let _ = write_file_atomic(port_file, str(port));

    var served: i64 = 0;
    let deadline = clock_ns() + 90000000000;
    var polls = 0;
    var env_count = 0;
    while clock_ns() < deadline && served < 60 {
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
                if kgame::str_contains_ci(req, "\r\n\r\n") && (!kgame::str_starts_with(req, "POST ") ||
                    kgame::str_contains_ci(req, "scope=") || kgame::str_contains_ci(req, "grant_type=")) { break; }
            }
        }
        if req.len > 0 {
            let valid_auth = kgame::str_contains_ci(req, "Authorization: Bearer ghp_kgame_valid_999");
            let client_ok = kgame::str_contains_ci(req, str("client_id=",fixture_client)) && !kgame::str_contains_ci(req, "Authorization:");
            if client_ok && kgame::str_contains_ci(req, "POST /login/device/code ") &&
               kgame::str_contains_ci(req, "scope=read%3Auser+user%3Aemail") && !kgame::str_contains_ci(req, "repo") {
                respond(client, "200 OK", "{\"device_code\":\"server-secret\",\"user_code\":\"KWRK-ABCD\",\"verification_uri\":\"https://github.com/login/device\",\"expires_in\":900,\"interval\":5}");
            } else if client_ok && kgame::str_contains_ci(req, "POST /login/oauth/access_token ") &&
                kgame::str_contains_ci(req, "device_code=server-secret") &&
                kgame::str_contains_ci(req, "grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Adevice_code") {
                polls++;
                if polls == 1 { respond(client, "200 OK", "{\"error\":\"authorization_pending\"}"); }
                else if polls == 2 { respond(client, "200 OK", "{\"error\":\"slow_down\",\"interval\":12}"); }
                else if polls == 3 { respond(client, "200 OK", "{\"access_token\":\"ghp_kgame_valid_999\",\"expires_in\":3600}"); }
                else { respond(client, "200 OK", "{\"error\":\"access_denied\"}"); }
            } else if kgame::str_contains_ci(req, "Authorization: Bearer ghp_test_local") {
                if kgame::str_contains_ci(req, "GET /user/emails ") {
                    respond(client, "403 Forbidden", "{}");
                } else {
                    env_count++;
                    if env_count == 1 { respond(client, "200 OK", "{\"login\":\"leondev\",\"name\":null,\"email\":null}"); }
                    else if env_count == 2 { respond(client, "503 Unavailable", "{}"); }
                    else { respond(client, "401 Unauthorized", "{}"); }
                }
            } else if kgame::str_contains_ci(req, "Authorization: Bearer ghp_bad_response") {
                respond(client, "200 OK", "{\"message\":\"ghp_bad_response\"}");
            } else if !valid_auth {
                let body = "{\"message\":\"Bad credentials\"}";
                let resp = str("HTTP/1.1 401 Unauthorized\r\nContent-Type: application/json\r\nContent-Length: ", body.len, "\r\nConnection: close\r\n\r\n", body);
                let _ = net::write_all(client, resp);
            } else if kgame::str_contains_ci(req, "GET /user/emails ") {
                let body = "[{\"email\":\"alt@example.com\",\"primary\":false,\"verified\":true},{\"email\":\"leon@kgame.dev\",\"primary\":true,\"verified\":true}]";
                let resp = str("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: ", body.len, "\r\nConnection: close\r\n\r\n", body);
                let _ = net::write_all(client, resp);
            } else if kgame::str_contains_ci(req, "GET /user ") {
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
            let p = kgame::parse_i64_prefix(kgame::trim_slice(raw));
            if p > 0 { return p; }
        }
        sleep_ms(15);
    }
    0
}

fn mount(app: kgame::AppState&, tree: kgpui::Tree&, els: kgpui::Elements&, state: kgpui::State&, scene: kgpui::Scene&, book: kgame::FontBook&) {
    var tgt = kgame::build_motion_targets(app, app.motion.now_ms);
    tgt.reduced_motion = true;
    let _ = kgame::step_motion(app.motion, tgt, app.motion.now_ms);
    kgame::paint_clear();
    kgame::reset_frame_uids();
    let vp = kgpui::Rect { 0, 0, app.viewport_w, app.viewport_h };
    check(els.render_elements(tree, state, vp) { u =>
        kgame::build_root_ui(u, app);
        let _ = u.measure_fonts(book.ui_faces, 14, 2);
    }, "render_elements pass 1");
    let _ = kgame::sync_grok_pop_anchor(app, tree);
    kgame::paint_clear();
    kgame::reset_frame_uids();
    check(els.render_elements(tree, state, vp) { u =>
        kgame::build_root_ui(u, app);
        let _ = u.measure_fonts(book.ui_faces, 14, 2);
    }, "render_elements pass 2");
    let th = kgame::active_theme(app.dark_mode);
    check(els.paint_elements_with(tree, state, scene, 2.0) { canvas, idx, node =>
        kgame::paint_custom_node(app, book, th, canvas, node)
    }, "paint_elements_with");
}

fn check_popover_rows(tree: kgpui::Tree&, els: kgpui::Elements&) {
    let panel = kgame::element_rect(tree, kgame::GROK_POP_NODE);
    check(panel.w > 0 && panel.h > 0, "popover panel visible");
    for act in kgame::workspace_rows {
        let id = kgame::WORKSPACE_ROW + act;
        let r = kgame::element_rect(tree, id);
        check(r.w > 0 && r.h >= 28 && r.x >= panel.x && r.y >= panel.y &&
              r.x + r.w <= panel.x + panel.w && r.y + r.h <= panel.y + panel.h,
              str("clipped or missing popover row ", act));
        check(els.element_action(tree, tree.hit_target(kgpui::Point { r.x + r.w / 2, r.y + r.h / 2 })) == act,
              str("wrong action for popover row ", act));
    }
}

fn github_pick_index(app: kgame::AppState&, action: i64) -> i64 {
    for i in app.pick_rows.len { if app.pick_rows[i].action == action { return i; } }
    -1
}

fn project_refresh_layout(app:kgame::AppState&,tree:kgpui::Tree&,els:kgpui::Elements&,state:kgpui::State&) {
    app.viewport_w=840;
    app.viewport_h=640;
    app.motion.cur_create_modal=1;
    kgame::reset_frame_uids();
    kgame::paint_clear();
    check(els.render_elements(tree,state,kgpui::Rect {0,0,840,640}) { u =>
        let root=u.child(-1,kgpui::div(1).size_full());
        kgame::build_create_worktree_modal(u,root,app,kgame::dark_theme());
    },"mount repository picker while results arrive");
    kgame::project_reveal(app,tree);
    let _=tree.flush_scroll();
}

fn test_project_refresh_focus() {
    kgame::init_editors();
    defer kgame::init_editors();
    let up=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Up") as i32,down:true,..};
    let enter=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Return") as i32,down:true,..};
    let wheel=gfx::Event {kind:gfx::EVENT_MOUSE_WHEEL,y:1,..};
    let scroll=kgpui::scroll_handle(kgame::PROJECT_SCROLL);
    for scenario in 0..2 {
        let query=if scenario==0 { "" } else { "team/" };
        var app=kgame::AppState {..};
        var tree=kgpui::Tree {..};
        var els=kgpui::Elements {..};
        var state=kgpui::State {..};
        check(kgame::handle_action(app,kgame::PROJECT_NEW,1) && kgame::handle_action(app,kgame::PROJECT_WORKSPACE,2) &&
            kgame::handle_action(app,kgame::PROJECT_MULTI,3),"open multi-repository picker");
        app.project_options.push(kgame::ProjectOption {app.put_txt("Excluded"),app.put_txt("/fixture/other")});
        for i in 1..11 {
            app.project_options.push(kgame::ProjectOption {app.put_txt(str("Team/local-",i)),app.put_txt(str("/fixture/",i))});
        }
        kgame::editor_set(kgame::ED_SEARCH,query);
        project_refresh_layout(app,tree,els,state);
        check(kgame::project_events(app,tree,[up],4) && app.project_draft.cursor>=0 &&
            app.project_rows_visible[app.project_draft.cursor]==10,"highlight last local repository");
        // Simulate the successful API response between arrow and Enter.
        kgame::project_github.repos.push(app.put_txt("team/remote"));
        kgame::project_merge_github(app);
        project_refresh_layout(app,tree,els,state);
        check(app.project_options.len==12 && app.project_draft.cursor>=0 &&
            app.project_rows_visible[app.project_draft.cursor]==10 && scroll.offset(tree).y<0 &&
            kgame::project_events(app,tree,[enter],5) && app.project_chosen.len==1 && app.project_chosen[0]==10,
            "updated list changed the selected repository or lost keyboard reveal");
        let offset=scroll.offset(tree).y;
        let _=kgame::project_events(app,tree,[wheel],6);
        kgame::project_github.repos.push(app.put_txt("team/another"));
        kgame::project_merge_github(app);
        project_refresh_layout(app,tree,els,state);
        check(app.project_draft.cursor<0 && scroll.offset(tree).y==offset,
            "background results reset manual scrolling");
        kgame::editor_set(kgame::ED_SEARCH,"another");
        project_refresh_layout(app,tree,els,state);
        check(app.project_rows_visible.len==1 && scroll.offset(tree).y==0 &&
            kgame::project_events(app,tree,[enter],7) && app.project_chosen.len==2 && app.project_chosen[1]==12,
            "new query must reset scroll and let Enter select its first match");
        check(kgame::handle_action(app,kgame::PROJECT_CLOSE,8),"close project picker");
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
    if kgame::str_eq(arg1, "--mock-gh") && arg2.len > 0 {
        let rc = run_mock_github_server(arg2);
        exit(rc as i32);
    }

    kstudio_fixture::test_kstudio();
    check(project_store_fixture::test_project_store(),"project group creation, restoration and member switch");
    project_github_fixture::test_project_github();
    project_dialog_fixture::test_project_dialog();
    test_project_refresh_focus();
    var tmp_root: u8[>..] = [];
    if !temp_dir(tmp_root) || tmp_root.len == 0 { tmp_root.append("/tmp"); }
    let sandbox = str(tmp_root, "/kgame-gh-auth-test-", getpid(), "-", time_ns());
    check(make_dir(sandbox), "create sandbox");
    check(setenv("HOME", sandbox), "isolated home for browser sign-in setup");
    kgame::github_auth_path_override.clear();
    kgame::github_auth_path_override.append(str(sandbox, "/github_auth.json"));

    check(kgame::github_load_security(), "Security.framework loaded");
    kgame::github_security.add = c_fn_ptr(mock_add);
    kgame::github_security.read = c_fn_ptr(mock_read);
    kgame::github_security.remove = c_fn_ptr(mock_delete);
    let _ = unsetenv("KGAME_GITHUB_CLIENT_ID");
    let _ = unsetenv("GITHUB_TOKEN");
    let _ = unsetenv("GH_TOKEN");

    // Spawn pure-K mock GitHub REST API server
    let port_file = str(sandbox, "/gh_port.txt");
    var argv_srv: u8[>..] = [];
    var executable: u8[>..] = [];
    check(realpath(arg0, executable), "resolve test executable before switching to sandbox");
    kgame::argv_push(argv_srv, executable);
    kgame::argv_push(argv_srv, "--mock-gh");
    kgame::argv_push(argv_srv, port_file);
    kgame::argv_finish(argv_srv);
    let srv_pid = proc_spawn_ex(argv_srv, sandbox, "", true, "", false, false);
    check(srv_pid > 0, "spawn mock github server");
    let port = wait_port_file(port_file);
    check(port > 0, "mock github server listening");
    kgame::github_api_base_override.clear();
    kgame::github_api_base_override.append(str("http://127.0.0.1:", port));

    kgame::init_editors();
    var app = kgame::AppState { .. };
    var tree = kgpui::Tree { .. };
    var els = kgpui::Elements { .. };
    var state = kgpui::State { .. };
    var scene = kgpui::Scene { .. };
    var book = kgame::FontBook { .. };
    kgame::load_system_fonts(book);

    app.viewport_w = 1280;
    app.viewport_h = 800;
    app.dark_mode = true;
    app.zh_locale = true;
    app.sidebar_open = true;
    app.reduced_motion = true;
    kgame::init_motion(app.motion, true, 248.0, false, 540.0);

    app.projects.push(kgame::ProjectInfo { id: 1, name: app.put_txt("Kgame"), path: app.put_txt(sandbox), is_git: true, collapsed: false });
    app.worktrees.push(kgame::WorktreeInfo { id: 10, project_id: 1, name: app.put_txt("Kgame"), branch: app.put_txt("main"), path: app.put_txt(sandbox), is_primary: true, changed_files: 0, collapsed: false });
    app.active_project_id = 1;
    app.active_worktree_id = 10;
    app.sessions.push(kgame::SessionInfo { id: 20, worktree_id: 10, model: app.put_txt("claude-sonnet-4-5"), title: app.put_txt("GitHub Auth Test"), status: kgame::AgentStatus.Ready, .. });
    let _ = kgame::ensure_pane_tab(app, 0, kgame::PaneKind.Chat, "GitHub Auth Test", kgame::ProviderKind.Anthropic, 20, -1);
    app.messages.push(kgame::ChatMsg { id: 100, session_id: 20, kind: kgame::MsgKind.UserPrompt, body: app.put_txt("hello"), .. });

    // 1. Signed-out Account Popover has Sign in with GitHub and zero clipped rows
    check(!app.github_account.signed_in, "starts signed out");
    mount(app, tree, els, state, scene, book);
    check(kgame::handle_action(app, kgame::ACT_GROK_ACCOUNT, 100), "open signed-out account popover");
    let _ = kgame::grok_pop_tick(app, 250);
    mount(app, tree, els, state, scene, book);
    check_popover_rows(tree, els);

    // 2. Open GitHub Sign-In modal from Account Popover & verify masked AX value (no token leak!)
    check(kgame::handle_action(app, kgame::ACT_GH_OPEN_LOGIN, 300), "open github login modal");
    check(app.github_login_open && !kgame::grok_pop_open() && app.active_editor_id == kgame::ED_GITHUB_TOKEN, "modal open + focused");
    kgame::editor_set(kgame::ED_GITHUB_TOKEN, "ghp_bad_token_000");
    app.motion.now_ms = 400;
    mount(app, tree, els, state, scene, book);
    var sem = kgpui::Semantics { .. };
    check(els.describe_elements(tree, state, sem), "describe semantics");
    var found_gh_field = false;
    for n in sem.nodes {
        let nm = sem.bytes[n.name..n.value];
        if kgame::str_eq(nm, "GitHub Token") {
            found_gh_field = true;
            let val = sem.bytes[n.value..n.end];
            check(val.len == 0, "GitHub Token must NEVER leak plaintext into AX value");
        }
    }
    check(found_gh_field, "GitHub Token field exposed in semantics");
    exercise_client_setup(app, tree);
    exercise_client_repair(app);
    kgame::editor_set(kgame::ED_GITHUB_TOKEN, "ghp_bad_token_000");

    // 3. Invalid token returns HTTP 401 -> clean error banner, stays signed out, nothing saved
    check(kgame::handle_action(app, kgame::ACT_GH_SUBMIT_TOKEN, 450), "submit invalid token");
    check(app.github_job.pid >= 0 && !kgame::handle_action(app, kgame::ACT_GH_SUBMIT_TOKEN, 451), "pending login ignores a duplicate submit");
    complete_login(app, 460);
    check(!app.github_account.signed_in, "401 keeps signed_in false");
    check(kgame::str_contains_ci(app.txt(app.github_account.error), "401"), "401 error stored");
    check(stat_kind(kgame::github_auth_path(), false) != 1, "401 must not persist auth file");

    // 4. Valid token submitted via Return key inside ED_GITHUB_TOKEN -> real loopback /user + /user/emails
    kgame::editor_set(kgame::ED_GITHUB_TOKEN, "ghp_kgame_valid_999");
    var host = desktop::Host { .. };
    let ret = gfx::Event { kind: gfx::EVENT_KEY, scancode: gfx::scancode("Return") as i32, down: true, .. };
    check(kgame::handle_shortcuts_and_events(app, host, tree, [ret], false, 500), "Return submits GitHub token");
    complete_login(app, 510);
    check(app.github_account.signed_in, "signed in after valid token");
    check(!app.github_login_open, "modal closed after sign-in");
    check(kgame::ed_github_token.text.len == 0, "token editor cleared after sign-in");
    check(kgame::str_eq(app.txt(app.github_account.login), "leondev"), "login parsed");
    check(kgame::str_eq(app.txt(app.github_account.name), "Leon Dev"), "name parsed");
    check(kgame::str_eq(app.txt(app.github_account.email), "leon@kgame.dev"), "primary email parsed from /user/emails");
    check(app.github_account.public_repos == 27, "public_repos parsed");
    check(kgame::str_eq(app.txt(app.github_account.plan), "pro"), "plan parsed");
    check(kgame::str_eq(app.txt(app.forge_cfg.github_token), "ghp_kgame_valid_999"), "synced to forge_cfg.github_token");
    check(stat_kind(kgame::github_auth_path(), false) == 1, "persisted github_auth.json");

    var meta: u8[>..] = [];
    check(stat_mode(kgame::github_auth_path(), false) == 384 && read_file(kgame::github_auth_path(), meta), "owner-only profile file");
    check(!kgame::str_contains_ci(meta, "ghp_kgame_valid_999") && kgame::str_contains_ci(meta, "keychain_id"), "no credential in the profile file");
    check(!kgame::str_contains_ci(kgame::serialize_state_json(app), "ghp_kgame_valid_999"), "no credential in saved workspace state");

    var forge_out: u8[>..] = [];
    var forge_err: u8[>..] = [];
    check(kgame::forge_https_request(str(kgame::github_api_base_override, "/user"), "GET",
        str("Authorization: Bearer ", app.txt(app.forge_cfg.github_token)), "", "", forge_out, forge_err) &&
        kgame::str_contains_ci(forge_out, "leondev"), "Forge requests use the signed-in token");
    var slug: u8[>..] = [];
    check(!kgame::forge_parse_github_remote("https://notgithub.com/user/project", slug) &&
          !kgame::forge_parse_github_remote("https://github.com/user/project/extra", slug) &&
          kgame::forge_parse_github_remote("ssh://git@github.com/user/project.git/", slug) &&
          kgame::str_eq(slug, "user/project"), "GitHub repository validation");

    // 5. Cold reload into fresh AppState (zero network!) restores profile + forge token
    for code in [-25308, -25293] {
        read_error = code as i32;
        var unavailable = kgame::AppState { .. };
        kgame::load_github_auth(unavailable);
        var untouched: u8[>..] = [];
        check(!unavailable.github_account.signed_in && saved_key != 0 && saved_data != 0 &&
            read_file(kgame::github_auth_path(), untouched) && untouched == meta,
            "locked or denied Keychain access must preserve session metadata");
    }
    read_error = 0;
    var cold = kgame::AppState { .. };
    kgame::load_github_auth(cold);
    check(cold.github_account.signed_in, "cold reload signed_in");
    check(kgame::str_eq(cold.txt(cold.github_account.login), "leondev"), "cold reload login");
    check(kgame::str_eq(cold.txt(cold.github_account.email), "leon@kgame.dev"), "cold reload email");
    check(cold.github_account.public_repos == 27, "cold reload public_repos");
    check(kgame::str_eq(cold.txt(cold.forge_cfg.github_token), "ghp_kgame_valid_999"), "cold reload forge_cfg sync");

    // 6. Signed-in Account Popover + Settings General card mount & paint with zero clipped rows
    app.motion.now_ms = 600;
    check(kgame::handle_action(app, kgame::ACT_GROK_ACCOUNT, 600), "open signed-in account popover");
    let _ = kgame::grok_pop_tick(app, 750);
    mount(app, tree, els, state, scene, book);
    check_popover_rows(tree, els);
    kgame::grok_pop_hide(app, 760);

    app.top_view = kgame::TopView.Settings;
    app.settings_section = kgame::SettingsSection.General;
    mount(app, tree, els, state, scene, book);

    // 7. Sign out clears state, forge_cfg token, and removes github_auth.json
    check(kgame::handle_action(app, kgame::ACT_GH_SIGN_OUT, 800), "sign out");
    check(!app.github_account.signed_in, "signed out");
    check(app.forge_cfg.github_token.len == 0, "cleared forge_cfg token");
    check(stat_kind(kgame::github_auth_path(), false) != 1, "deleted github_auth.json");

    check(saved_data == 0 && saved_key == 0, "sign out deleted the Keychain item");
    check(!kgame::str_contains_ci(app.arena_bytes, "ghp_kgame_valid_999"), "discarded profile token after sign out");
    check(!kgame::save_github_auth(cold) && stat_kind(kgame::github_auth_path(), false) == 0,
          "an older process cannot recreate a signed-out account by refreshing");

    // 8. Verify Step 2 fixes:
    //    (a) Customize persistence (plugins/mcps/hooks/rules_always) & Model Settings -> Providers
    app.top_view = kgame::TopView.Customize;
    app.customize_tab = 3;
    check(kgame::handle_action(app, kgame::ACT_CUSTOMIZE_MCP_BASE + 1, 820), "toggle mcp");
    check(kgame::handle_action(app, kgame::ACT_CUSTOMIZE_HOOK_BASE + 2, 821), "toggle hook");
    check(kgame::handle_action(app, kgame::ACT_CUSTOMIZE_RULES_ALWAYS, 822), "toggle rules always");
    var restored = kgame::AppState { .. };
    check(kgame::apply_state_json(restored, kgame::serialize_state_json(app)), "state json roundtrip");
    check(restored.customize_mcps == app.customize_mcps && restored.customize_hooks == app.customize_hooks &&
          restored.customize_rules_always == app.customize_rules_always, "customize state persisted");
    check(kgame::handle_action(app, kgame::ACT_CUSTOMIZE_OPEN_PROVIDERS, 830) &&
          app.top_view == kgame::TopView.Settings && app.settings_section == kgame::SettingsSection.Providers,
          "Model Settings opens Settings.Providers");

    //    (b) Header Chat Title popover works even when sidebar is collapsed!
    app.top_view = kgame::TopView.Workspace;
    app.sidebar_open = false;
    app.motion.cur_sidebar_w = 0.0;
    mount(app, tree, els, state, scene, book);
    check(kgame::handle_action(app, kgame::ACT_CHAT_OPTIONS + 20, 850) && kgame::grok_pop.kind == kgame::GROK_POP_CHAT,
          "header chat title opens options when sidebar hidden");
    let _ = kgame::grok_pop_tick(app, 960);
    mount(app, tree, els, state, scene, book);
    check_popover_rows(tree, els);
    kgame::grok_pop_hide(app, 970);

    //    (c) The header menu exposes two split commands and Edit in IDE.
    check(kgame::handle_action(app, kgame::ACT_HEADER_CHAT_MENU, 980) && kgame::grok_pop.kind == kgame::GROK_POP_HEADER,
          "open header menu");
    let _ = kgame::grok_pop_tick(app, 1100);
    mount(app, tree, els, state, scene, book);
    check_popover_rows(tree, els);
    let panel=kgame::element_rect(tree,kgame::GROK_POP_NODE);
    let ide=kgame::element_rect(tree,kgame::WORKSPACE_ROW+kgame::ACT_EDIT_IN_IDE);
    check(panel.w==220 && panel.h==121 && ide.h==32 && ide.y-panel.y==83 &&
          kgame::workspace_rows.len==3 && kgame::workspace_rows[0]==kgame::ACT_SPLIT_DOWN &&
          kgame::workspace_rows[1]==kgame::ACT_SPLIT_RIGHT && kgame::workspace_rows[2]==kgame::ACT_EDIT_IN_IDE,
          "workspace menu dimensions, divider and action order");
    kgame::grok_pop_hide(app, 1110);
    check(!kgame::ui_action(app,kgame::ACT_EDIT_IN_IDE,1111),"discard delayed IDE press");

    //    (d) Command Palette Tab/Shift+Tab cycles tabs even with search query text
    check(kgame::handle_action(app, kgame::ACT_OPEN_PALETTE, 1120) && app.palette_open && app.palette_tab == 0, "open palette");
    kgame::editor_set(kgame::ED_SEARCH, "chat");
    let tab_ev = gfx::Event { kind: gfx::EVENT_KEY, scancode: gfx::scancode("Tab") as i32, down: true, .. };
    let stab_ev = gfx::Event { kind: gfx::EVENT_KEY, scancode: gfx::scancode("Tab") as i32, mods: gfx::MOD_SHIFT, down: true, .. };
    check(kgame::handle_shortcuts_and_events(app, host, tree, [tab_ev], false, 1130) && app.palette_tab == 1, "Tab cycles palette tab to Chats");
    check(kgame::handle_shortcuts_and_events(app, host, tree, [tab_ev], false, 1140) && app.palette_tab == 2, "Tab cycles palette tab to Files");
    check(kgame::handle_shortcuts_and_events(app, host, tree, [stab_ev], false, 1150) && app.palette_tab == 1, "Shift+Tab cycles back to Chats");

    check(kgame::handle_action(app, kgame::ACT_CLOSE_MODALS, 1160) && !app.palette_open, "close palette before signing in");

    // Browser login uses a real local HTTP client and mocked GitHub endpoints.
    // Advance the monotonic clock rather than sleep for the polling interval.
    app.github_client_id = kgame::arena_empty();
    check(kgame::handle_action(app, kgame::ACT_GH_OPEN_LOGIN, 1200), "open configured login");
    check(app.txt(app.github_client_id) == fixture_client && kgame::web_blocked(app), "saved browser login hides WebKit content");
    focus_control(app, tree, kgame::ACT_GH_CREATE_TOKEN, true);
    focus_control(app, tree, kgame::ACT_GH_IMPORT_LOCAL, true);
    focus_control(app, tree, kgame::ACT_GH_DEVICE, true);
    mount(app, tree, els, state, scene, book);
    var focused_device = false;
    for rec in els.records {
        if rec.element.action == kgame::ACT_GH_DEVICE {
            focused_device = rec.element.border == kgame::active_theme(app.dark_mode).focus_ring;
        }
    }
    check(focused_device, "browser button focus indicator");
    state.focus = app.github_job.focus_node;
    check(els.describe_elements(tree,state,sem) && sem.reported_focus()>0 &&
        els.element_action(tree,sem.reported_focus())==kgame::ACT_GH_DEVICE,
        "GitHub keyboard focus and accessibility focus diverged");
    check(kgame::handle_shortcuts_and_events(app, host, tree, [ret], false, 1201), "Enter starts device login from saved client");
    complete_login(app, 1210);
    check(app.github_job.stage == kgame::GitHubStage.Poll && kgame::str_eq(app.txt(app.github_job.user_code), "KWRK-ABCD"),
          "OAuth device code response");
    focus_control(app, tree, kgame::ACT_GH_OPEN_DEVICE, true);
    focus_control(app, tree, kgame::ACT_GH_CLOSE_LOGIN);
    focus_control(app, tree, kgame::ACT_GH_COPY_CODE);
    focus_control(app, tree, kgame::ACT_GH_CANCEL);
    focus_control(app, tree, kgame::ACT_GH_OPEN_DEVICE);
    mount(app, tree, els, state, scene, book);
    check(els.describe_elements(tree, state, sem) && !kgame::str_contains_ci(sem.bytes, "server-secret") &&
          kgame::str_contains_ci(sem.bytes, "Open GitHub Device Page"), "private device code is not exposed via accessibility");
    check(!kgame::poll_github_login(app, 6209) && app.github_job.pid < 0, "do not poll early");
    check(kgame::poll_github_login(app, 6210), "first OAuth poll");
    complete_login(app, 6220);
    check(app.github_job.poll_at == 11220 && !app.github_account.signed_in, "pending authorization re-arms timer");
    check(kgame::poll_github_login(app, 11220), "second OAuth poll");
    complete_login(app, 11230);
    check(app.github_job.poll_at == 23230 && !kgame::poll_github_login(app, 23229), "slow_down respects server interval");
    check(kgame::poll_github_login(app, 23230), "final OAuth poll");
    complete_login(app, 23240);
    check(app.github_account.signed_in && kgame::str_eq(app.txt(app.github_account.source), "device") &&
          kgame::str_eq(app.txt(app.github_account.login), "leondev"), "device token verified against /user");
    check(app.github_account.expires_at > time_ns() / 1000000000 && app.github_device_code.len == 0 &&
          app.github_pending_token.len == 0 && app.github_reply.len == 0, "temporary credentials cleared after OAuth");
    app.sidebar_open = true;
    app.motion.cur_sidebar_w = 248.0;
    check(kgame::handle_action(app, kgame::ACT_GROK_ACCOUNT, 23500), "open account menu before token expiry");
    let _ = kgame::grok_pop_tick(app, 23700);
    kgame::grok_pop.cursor = kgame::workspace_row_index(kgame::ACT_GH_SIGN_OUT);
    check(kgame::grok_pop.cursor >= 0, "missing sign-out row before expiry");
    app.github_account.expires_at = time_ns() / 1000000000 - 1;
    check(kgame::poll_github_login(app, 24000) && !app.github_account.signed_in && saved_key == 0,
          "expired access token removed");
    mount(app, tree, els, state, scene, book);
    check_popover_rows(tree, els);
    check(kgame::grok_pop.kind == kgame::GROK_POP_ACCOUNT && kgame::grok_pop.cursor < 0 &&
          kgame::workspace_row_index(kgame::ACT_GH_OPEN_LOGIN) >= 0 &&
          kgame::workspace_row_index(kgame::ACT_GH_SIGN_OUT) < 0 &&
          !kgame::ui_action(app, kgame::ACT_GH_SIGN_OUT, 24010), "expired menu kept a stale sign-out action");
    check(kgame::ui_action(app, kgame::ACT_GH_OPEN_LOGIN, 25000) && app.github_login_open,
          "sign-in must work without reopening the expired account menu");
    check(kgame::handle_action(app, kgame::ACT_GH_DEVICE, 25001), "request code before denial");
    complete_login(app, 25010);
    check(kgame::poll_github_login(app, 30010), "poll after denial");
    complete_login(app, 30020);
    check(!app.github_account.signed_in && app.github_login_open && app.github_account.error.len > 0 &&
          app.github_device_code.len == 0, "authorization declined, ready to retry");
    check(kgame::handle_action(app, kgame::ACT_GH_DEVICE, 31000), "retry authorization");
    complete_login(app, 31010);
    check(kgame::poll_github_login(app, 931010) && app.github_job.stage == kgame::GitHubStage.Idle &&
          app.github_device_code.len == 0, "expired device code stops all polling");

    kgame::editor_set(kgame::ED_GITHUB_TOKEN, "ghp_bad_response");
    check(kgame::handle_action(app, kgame::ACT_GH_SUBMIT_TOKEN, 931020), "submit malformed response fixture");
    complete_login(app, 931030);
    check(!app.github_account.signed_in && !kgame::str_contains_ci(app.txt(app.github_account.error), "ghp_bad_response"),
          "do not expose an untrusted server message");
    kgame::editor_set(kgame::ED_GITHUB_TOKEN, "ghp_kgame_valid_999");
    check(kgame::handle_action(app, kgame::ACT_GH_SUBMIT_TOKEN, 931040), "start cancelled login");
    let esc = gfx::Event { kind: gfx::EVENT_KEY, scancode: gfx::scancode("Escape") as i32, down: true, .. };
    check(kgame::handle_shortcuts_and_events(app, host, tree, [esc], false, 931041) && app.github_job.pid < 0 &&
          app.github_pending_token.len == 0 && !app.github_login_open && kgame::ed_github_token.text.len == 0 &&
          !kgame::poll_github_login(app, 931050), "Escape cancels a pending request and clears the field");

    exercise_missing_key();
    check(setenv("GITHUB_TOKEN", "ghp_test_local"), "set fixture environment token");
    check(kgame::handle_action(app, kgame::ACT_GH_IMPORT_LOCAL, 932000), "local token import");
    complete_login(app, 932010);
    let _ = unsetenv("GITHUB_TOKEN");
    check(app.github_account.signed_in && app.github_account.email.len == 0 &&
          kgame::str_eq(app.txt(app.github_account.name), "leondev"), "email scope optional, account name falls back to login");
    check(kgame::handle_action(app, kgame::ACT_GH_REFRESH, 933000), "refresh during service outage");
    complete_login(app, 933010);
    check(app.github_account.signed_in && saved_key != 0 && app.toast_is_warning, "transient failure retains existing session");
    check(kgame::handle_action(app, kgame::ACT_GH_REFRESH, 934000), "refresh revoked token");
    kgame::picker_open(app, kgame::Picker.All);
    kgame::editor_set(kgame::ED_SEARCH, "GitHub");
    kgame::picker_refresh(app);
    app.palette_selected = github_pick_index(app, kgame::ACT_GH_SIGN_OUT);
    check(app.palette_selected >= 0, "missing sign-out command during refresh");
    complete_login(app, 934010);
    check(!app.github_account.signed_in && saved_key == 0 && app.forge_cfg.github_token.len == 0,
          "profile 401 invalidates local session and forge token");
    check(app.palette_open && kgame::ed_search.text == "GitHub" && app.palette_selected < 0 &&
          github_pick_index(app, kgame::ACT_GH_SIGN_OUT) < 0 && github_pick_index(app, kgame::ACT_GH_OPEN_LOGIN) >= 0,
          "revoked account left a stale command or transferred its keyboard selection");
    kgame::picker_close(app);

    let path = kgame::github_auth_path();
    let legacy = "{\"version\":1,\"login\":\"legacy\",\"token\":\"ghp_legacy_fixture\"}";
    check(write_file_atomic(path, legacy) && chmod(path, 420), "fixture with excessive permissions");
    kgame::load_github_auth(app);
    check(!app.github_account.signed_in && saved_key == 0, "reject over-permissive session file");
    check(chmod(path, 384), "repair fixture mode");
    reject_save = true;
    var previous = kgame::AppState { .. };
    kgame::load_github_auth(previous);
    meta.clear();
    check(previous.github_account.signed_in && previous.github_account.legacy && previous.toast_is_warning &&
          saved_key == 0 && read_file(path, meta) && kgame::str_eq(meta, legacy) && stat_mode(path, false) == 384,
          "failed migration leaves the original owner-only v1 file unchanged");
    reject_save = false;
    kgame::load_github_auth(app);
    meta.clear();
    check(app.github_account.signed_in && !app.github_account.legacy && saved_key != 0 && read_file(path, meta) &&
          !kgame::str_contains_ci(meta, "ghp_legacy_fixture"), "migrate owner-only v1 to Keychain");
    check(!kgame::save_github_auth(previous) && kgame::handle_action(previous, kgame::ACT_GH_SIGN_OUT, 934020),
          "an outdated v1 session cannot overwrite the migrated account");
    check(!kgame::save_github_auth(cold) && kgame::handle_action(cold, kgame::ACT_GH_SIGN_OUT, 934030),
          "an old Keychain session cannot replace a newer account");
    var transient = kgame::AppState { .. };
    transient.github_account.signed_in = true;
    transient.github_account.login = transient.put_txt("legacy");
    transient.github_account.token = transient.put_txt("ghp_legacy_fixture");
    check(!kgame::save_github_auth(transient) && kgame::handle_action(transient, kgame::ACT_GH_SIGN_OUT, 934040),
          "a memory-only session with the same login and token does not own the persisted session");
    var current: u8[>..] = [];
    check(saved_key != 0 && saved_data != 0 && read_file(path, current) && kgame::str_eq(meta, current),
          "old and memory-only sign-outs leave newer metadata and credentials intact");
    reject_remove = true;
    check(kgame::handle_action(app, kgame::ACT_GH_SIGN_OUT, 935000) && app.toast_is_warning && stat_kind(path, false) == 0,
          "failed Keychain deletion must warn and remove the local login reference");
    reject_remove = false;
    macos::notify0(macos::system.msg, saved_key, macos::selector("release"));
    macos::notify0(macos::system.msg, saved_data, macos::selector("release"));
    saved_key = 0;
    saved_data = 0;
    reject_save = true;
    check(kgame::handle_action(app, kgame::ACT_GH_OPEN_LOGIN, 936000), "open session-only login");
    kgame::editor_set(kgame::ED_GITHUB_TOKEN, "ghp_kgame_valid_999");
    check(kgame::handle_action(app, kgame::ACT_GH_SUBMIT_TOKEN, 936010), "submit when Keychain unavailable");
    complete_login(app, 936020);
    check(app.github_account.signed_in && app.toast_is_warning && saved_data == 0 && stat_kind(path, false) == 0,
          "no fallback to plaintext if Keychain is unavailable");
    check(kgame::handle_action(app, kgame::ACT_GH_SIGN_OUT, 936030), "session-only sign out");

    let _ = proc_kill(srv_pid, 15);
    let _ = proc_wait(srv_pid);
    proc_close(srv_pid);
    kgame::out_line("PASS GitHub loopback OAuth, PAT and local login, mocked Keychain migration, sign-out, retry, cancellation, AX redaction, UI surfaces, customize, header menu, palette");
}
