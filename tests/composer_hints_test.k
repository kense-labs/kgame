import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import kwrok from "..";

// Pure Grok Build composer & chrome hover tooltip unit test (zero Orca tab hints).
fn check(ok: bool, why: const u8[:]) {
    if !ok { abort(why); }
}

fn button(u: kgpui::Elements&, root: i64, id: i64, x: f32, y: f32, action: i64) {
    let _ = u.child(root, kgpui::div(id).absolute().left(x).top(y).w(28).h(28).on_click(action));
}

fn render(app: kwrok::AppState&, els: kgpui::Elements&, tree: kgpui::Tree&, state: kgpui::State&) {
    kwrok::reset_frame_uids();
    let vp = kgpui::Rect { 0, 0, app.viewport_w, app.viewport_h };
    check(els.render_elements(tree, state, vp) { u =>
        let root = u.child(-1, kgpui::div(1).size_full());
        button(u, root, kwrok::COMPOSER_PLUS, 12, 262, kwrok::ACT_COMPOSER_MENU);
        button(u, root, kwrok::MODEL_BUTTON, 121, 262, kwrok::ACT_PANE_MODELS);
        button(u, root, kwrok::COMPOSER_MIC, 211, 262, kwrok::DICTATE);
        button(u, root, kwrok::COMPOSER_VOICE, 300, 262, kwrok::VOICE_OPEN);
        button(u, root, 110, 365, 262, kwrok::ACT_SEND_CHAT);
        button(u, root, 111, 420, 262, kwrok::ACT_STOP_SESSION_BASE + 7);
        button(u, root, 112, 470, 262, kwrok::ACT_MULTITASK);
        button(u, root, 113, 250, 6, kwrok::ACT_PLAN_MODE);
        button(u, root, 114, 460, 6, kwrok::ACT_APPS_TOGGLE);
        kwrok::build_composer_hint(u, root, app, kwrok::active_theme(app.dark_mode));
        let _ = u.measure_fonts(kwrok::live_book.ui_faces, 14, kwrok::live_font_scale);
    }, "mount hint fixture");
}

fn hover_at(app: kwrok::AppState&, els: kgpui::Elements&, tree: kgpui::Tree&, state: kgpui::State&, id: i64, now: i64, captured: bool = false) -> bool {
    state.hover = id;
    state.capture = if captured { id } else { 0 };
    kwrok::step_tab_hint(app, tree, els, state, now)
}

fn main() {
    kwrok::init_editors();
    kwrok::load_system_fonts(kwrok::live_book);
    kwrok::live_font_scale = 2;
    check(kwrok::live_book.ui_faces.len > 0, "missing desktop fonts");
    var app = kwrok::AppState { .. };
    app.viewport_w = 512;
    app.viewport_h = 360;
    app.zh_locale = true;
    app.active_worktree_id = 3;
    app.sessions.push(kwrok::SessionInfo { id: 7, worktree_id: 3, .. });
    app.composer_session = 7;

    var tree = kgpui::Tree { .. };
    var els = kgpui::Elements { .. };
    var state = kgpui::State { .. };
    let plus = kwrok::COMPOSER_PLUS;
    render(app, els, tree, state);

    let _ = hover_at(app, els, tree, state, plus, 0);
    check(kwrok::composer_hint.action == 0, "premature hint before 300ms dwell");
    let _ = hover_at(app, els, tree, state, plus, 299);
    check(kwrok::composer_hint.action == 0, "still waiting at 299ms");
    let _ = hover_at(app, els, tree, state, plus, 300);
    check(kwrok::composer_hint.action == kwrok::ACT_COMPOSER_MENU, "300ms dwell triggers composer hint");
    let _ = hover_at(app, els, tree, state, plus, 350);
    check(kwrok::composer_hint.opacity > 0.0 && kwrok::composer_hint.opacity < 1.0, "fade in progress");
    let _ = hover_at(app, els, tree, state, plus, 400);
    check(kwrok::composer_hint.opacity == 1.0, "fade in complete");
    render(app, els, tree, state);
    check(kwrok::element_rect(tree, kwrok::TAB_HINT_NODE).w == 0, "tooltip is paint-only / non-interactive");
    let found = tree.ids.get(kwrok::TAB_HINT_NODE);
    guard found else { abort("missing rendered hint"); }
    check(tree.nodes[found].bounds.h == 28, "Grok Build 28px tooltip pill");

    // Shortcuts verification including Grok Build Show/Hide Apps (`⌘⌥B`) and Sidebar (`⌘B`)
    check(kwrok::str_eq(kwrok::composer_hint_keys(app, kwrok::ACT_COMPOSER_MENU), "/"), "composer menu shortcut");
    check(kwrok::str_eq(kwrok::composer_hint_keys(app, kwrok::ACT_APPS_TOGGLE), "⌘⌥B"), "Show/Hide Apps shortcut");
    check(kwrok::str_eq(kwrok::composer_hint_keys(app, kwrok::ACT_TOGGLE_SIDEBAR), "⌘B"), "Sidebar shortcut");
    check(kwrok::str_eq(kwrok::composer_hint_keys(app, kwrok::ACT_SEND_CHAT), "Enter"), "default send shortcut");
    app.submit_with_mod = true;
    check(kwrok::str_eq(kwrok::composer_hint_keys(app, kwrok::ACT_SEND_CHAT), "⌘↵"), "mod send shortcut");

    // Fast 100ms dwell on top-bar chrome icons (e.g. Show Apps)
    let _ = hover_at(app, els, tree, state, 0, 500);
    let _ = hover_at(app, els, tree, state, 0, 720);
    check(kwrok::composer_hint.action == 0, "retired after leave fade");
    let _ = hover_at(app, els, tree, state, 114, 1500);
    let _ = hover_at(app, els, tree, state, 114, 1600);
    check(kwrok::composer_hint.action == kwrok::ACT_APPS_TOGGLE, "100ms chrome dwell triggers Show Apps hint");

    app.model_menu_open=true;
    let _=hover_at(app,els,tree,state,114,1601);
    check(kwrok::composer_hint.action==0 && kwrok::composer_hint.opacity==0,"menu must dismiss the underlying hint immediately");
    let folder=kwrok::ACT_OPEN_FOLDER;
    check(kwrok::hint_for_control(kwrok::SIDEBAR_TOOLS+15,folder,28)==folder &&
        kwrok::hint_for_control(1234,folder,112)==0,"only the folder icon needs a label");
    write_stdout("PASS Grok Build composer & chrome tooltips, shortcuts, dwell, fade and non-interactive layer\n");
}
