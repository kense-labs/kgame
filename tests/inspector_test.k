import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import math;
import kwrok from "..";

// Pure Grok Build Right Apps Panel (`src/ui/apps_panel.k`) unit & layout test:
// Tests Empty Launcher 2x2 grid, Changes, Files, Terminal, Browser, Fullscreen,
// tab open/close lifecycle, and hit-testing across narrow & wide widths in ZH/EN.

fn check(ok: bool, why: const u8[:]) {
    if !ok { abort(why); }
}

fn mount(app: kwrok::AppState&, els: kgpui::Elements&, tree: kgpui::Tree&, state: kgpui::State&, scene: kgpui::Scene&) {
    let frame = kgpui::Rect { 0, 0, app.viewport_w, app.viewport_h };
    let th = kwrok::active_theme(app.dark_mode);
    let eff = kwrok::EffectiveLayout { right_w: frame.w, .. };
    kwrok::reset_frame_uids();
    kwrok::paint_clear();
    check(els.render_elements(tree, state, frame) { u =>
        let root = u.child(-1, kgpui::div(1).size_full());
        kwrok::build_apps_panel(u, root, app, th, eff);
        let _ = u.measure_fonts(kwrok::live_book.ui_faces, 14, 2);
    }, "mount apps panel");
    check(els.paint_elements_with(tree, state, scene, 2) { canvas, i, node =>
        kwrok::paint_custom_node(app, kwrok::live_book, th, canvas, node)
    }, "paint apps panel");
}

fn exercise(width: f32, zh: bool) {
    var app = kwrok::AppState { .. };
    app.viewport_h = 720;
    app.viewport_w = width;
    app.zh_locale = zh;
    app.dark_mode = zh;
    app.apps_panel_open = true;
    app.apps_panel_width = width;
    app.apps_tab = kwrok::AppsTab.Empty;
    kwrok::init_motion(app.motion, false, 0, true, width);

    var tree = kgpui::Tree { .. };
    var els = kgpui::Elements { .. };
    var scene = kgpui::Scene { .. };
    var state = kgpui::State { .. };

    // 1. Empty 2x2 App Launcher Grid
    mount(app, els, tree, state, scene);
    let panel_rect = kwrok::element_rect(tree, kwrok::APPS_PANEL_NODE);
    check(abs(panel_rect.w - width) < 1.0 && abs(panel_rect.h - 720.0) < 1.0, "apps panel outer bounds");

    // 2. Open Changes, Files, Terminal, Browser tabs in strip
    for slot in 1..5 {
        check(kwrok::apps_panel_dispatch(app, kwrok::ACT_APPS_SELECT_BASE + slot, 100 + slot), "select app tab");
        mount(app, els, tree, state, scene);
        let tab_box = kwrok::element_rect(tree, kwrok::APPS_TAB_NODE + slot);
        check(tab_box.w >= 48 && tab_box.h == 28, "app tab pill bounds");
        let close_box = kwrok::element_rect(tree, kwrok::APPS_CLOSE_NODE + slot);
        check(close_box.w == 16 && close_box.h == 16, "app tab close button bounds");
        check(els.element_action(tree, kwrok::APPS_TAB_NODE + slot) == kwrok::ACT_APPS_SELECT_BASE + slot, "tab action binding");
        check(els.element_action(tree, kwrok::APPS_CLOSE_NODE + slot) == kwrok::ACT_APPS_CLOSE_BASE + slot, "close action binding");
    }

    // 3. Fullscreen toggle & close all tabs back to Launcher
    check(kwrok::apps_panel_dispatch(app, kwrok::ACT_APPS_FULLSCREEN, 200) && app.apps_fullscreen, "fullscreen toggle on");
    mount(app, els, tree, state, scene);
    check(kwrok::apps_panel_dispatch(app, kwrok::ACT_APPS_FULLSCREEN, 210) && !app.apps_fullscreen, "fullscreen toggle off");
    for slot in 1..5 {
        check(kwrok::apps_panel_dispatch(app, kwrok::ACT_APPS_CLOSE_BASE + slot, 220 + slot), "close app tab");
    }
    check(app.apps_open_mask == 0 && app.apps_tab == kwrok::AppsTab.Empty, "closing all app tabs returns to Empty launcher");
    mount(app, els, tree, state, scene);
}

fn main() {
    kwrok::init_editors();
    kwrok::load_system_fonts(kwrok::live_book);
    kwrok::live_font_scale = 2;
    kwrok::live_dpr = 2;
    check(kwrok::live_book.ui_faces.len > 0, "missing UI fonts");
    for width in [440.0, 560.0, 820.0] {
        exercise(width as f32, true);
        exercise(width as f32, false);
    }
    write_stdout("PASS Grok Build Right Apps Panel 440 / 560 / 820, zh + en, launcher, tabs, fullscreen\n");
}
