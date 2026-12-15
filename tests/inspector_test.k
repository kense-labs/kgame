import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import apps_launcher_fixture;
import context_usage_fixture;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import math;
import os;
import kwrok from "..";

// Pure Grok Build Right Apps Panel (`src/ui/apps_panel.k`) unit & layout test:
// Tests Empty Launcher 2x2 grid, Changes, Files, Terminal, Browser, Fullscreen,
// tab open/close lifecycle, and hit-testing across narrow & wide widths in ZH/EN.

fn check(ok: bool, why: const u8[:]) {
    if !ok { abort(why); }
}

fn action_rect(els: kgpui::Elements&, tree: kgpui::Tree&, action: i64) -> kgpui::Rect {
    for target in tree.targets {
        if !target.enabled || els.element_action(tree,target.id)!=action { continue; }
        let b=target.bounds;
        if b.w>0 && b.h>0 && els.element_action(tree,tree.hit_target(kgpui::Point {b.x+b.w/2,b.y+b.h/2}))==action { return b; }
    }
    abort(str("missing or covered Apps action ",action));
}

fn press(app: kwrok::AppState&, els: kgpui::Elements&, tree: kgpui::Tree&, state: kgpui::State&, action: i64) {
    let b=action_rect(els,tree,action);
    let x=b.x+b.w/2;
    let y=b.y+b.h/2;
    let _=kgpui::dispatch(state,tree.targets,kgpui::Input {x:x,y:y,down:true,..});
    let id=kgpui::dispatch(state,tree.targets,kgpui::Input {x:x,y:y,up:true,..});
    check(els.element_action(tree,id)==action && kwrok::ui_action(app,action,500),str("wrong Apps action ",action));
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
    for slot in 1..5 {
        let tile=action_rect(els,tree,kwrok::ACT_APPS_SELECT_BASE+slot);
        check(tile.x>=0 && tile.x+tile.w<=width && tile.w>=120 && tile.h>=80,
            str("launcher tile clipped at ",width," with bounds ",tile.x," ",tile.w," ",tile.h));
    }

    // 2. Open Changes, Files, Terminal, Browser tabs in strip
    for slot in 1..5 {
        check(kwrok::apps_panel_dispatch(app, kwrok::ACT_APPS_SELECT_BASE + slot, 100 + slot), "select app tab");
        mount(app, els, tree, state, scene);
        let tab_box = kwrok::element_rect(tree, kwrok::APPS_TAB_NODE + slot);
        check(tab_box.w >= (if width>=440 { 48 } else { 40 }) && tab_box.h == 28, "app tab pill bounds");
        let close_box = kwrok::element_rect(tree, kwrok::APPS_CLOSE_NODE + slot);
        check(close_box.w == 16 && close_box.h == 16, "app tab close button bounds");
        check(els.element_action(tree, kwrok::APPS_TAB_NODE + slot) == kwrok::ACT_APPS_SELECT_BASE + slot, "tab action binding");
        check(els.element_action(tree, kwrok::APPS_CLOSE_NODE + slot) == kwrok::ACT_APPS_CLOSE_BASE + slot, "close action binding");
        let _=action_rect(els,tree,kwrok::ACT_APPS_LAUNCHER);
        let _=action_rect(els,tree,kwrok::ACT_APPS_TOGGLE);
        for s in 1..slot+1 {
            let b=action_rect(els,tree,kwrok::ACT_APPS_CLOSE_BASE+s);
            check(b.x>=0 && b.x+b.w<=width && b.w==16,str("clipped close button ",s," at ",width));
            let tab=kwrok::element_rect(tree,kwrok::APPS_TAB_NODE+s);
            check(els.element_action(tree,tree.hit_target(kgpui::Point {tab.x+10,tab.y+14}))==kwrok::ACT_APPS_SELECT_BASE+s,
                str("tab covered by another control at ",width));
        }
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

fn compact_files() {
    var app=kwrok::AppState {..};
    defer kwrok::release_documents(app);
    var home:u8[>..]=[];
    check(env("HOME",home) && home.len>0,"isolated HOME");
    let root=str(home,"/files-",time_ns());
    check(make_dir(root),"folder");
    defer {
        for i in 0..150 { let _=delete_file(str(root,"/sample-",i,".txt")); }
        let _=delete_dir(root);
    }
    for i in 0..150 { check(write_file(str(root,"/sample-",i,".txt"),str("file ",i)),"fixture"); }
    app.active_worktree_id=21;
    app.worktrees.push(kwrok::WorktreeInfo {id:21,path:app.put_txt(root),..});
    app.viewport_w=320;
    app.viewport_h=540;
    kwrok::init_motion(app.motion,false,0,true,320);
    var tree=kgpui::Tree {..};
    var els=kgpui::Elements {..};
    var scene=kgpui::Scene {..};
    var state=kgpui::State {..};
    kwrok::apps_open_tab(app,kwrok::AppsTab.Files,100);
    for i in 0..3 {
        mount(app,els,tree,state,scene);
        let row=action_rect(els,tree,kwrok::ACT_FILE_OPEN_BASE+i*kwrok::CHANGE_PAGE_SIZE);
        check(row.h==26,"file rows shrank instead of scrolling");
        press(app,els,tree,state,kwrok::ACT_INSPECT_NEXT);
    }
    mount(app,els,tree,state,scene);
    press(app,els,tree,state,kwrok::ACT_FILE_OPEN_BASE+149);
    check(app.active_editor_id==kwrok::ED_CODE && kwrok::str_eq(kwrok::ed_code.text,"file 149"),"file after the first 120 entries");
    mount(app,els,tree,state,scene);
    check(kwrok::element_rect(tree,9200+kwrok::ED_CODE).w>100,"compact editor hidden");
    press(app,els,tree,state,kwrok::ACT_APPS_TOGGLE_FILES_TREE);
    mount(app,els,tree,state,scene);
    check(app.active_editor_id!=kwrok::ED_CODE && kwrok::element_rect(tree,9200+kwrok::ED_CODE).w==0,"typing into hidden editor");
    press(app,els,tree,state,kwrok::ACT_APPS_TOGGLE_FILES_TREE);
    check(app.active_editor_id==kwrok::ED_CODE,"did not return to editor");
    press(app,els,tree,state,kwrok::ACT_APPS_TOGGLE_FILES_TREE);
    check(kwrok::handle_action(app,kwrok::ACT_FIND,190),"find from file tree");
    mount(app,els,tree,state,scene);
    check(app.active_editor_id==kwrok::ED_FIND && kwrok::element_rect(tree,9200+kwrok::ED_FIND).w>0,"find field hidden behind tree");
    press(app,els,tree,state,kwrok::ACT_APPS_CLOSE_BASE+2);
    check(app.apps_tab==kwrok::AppsTab.Empty && app.apps_open_mask==0,"close hit also selected tab");
}

fn compact_terminal() {
    var app=kwrok::AppState {..};
    app.viewport_w=1080;
    app.viewport_h=540;
    app.apps_tab=kwrok::AppsTab.Terminal;
    app.apps_panel_open=true;
    app.apps_open_mask=(1<<2)|(1<<3);
    // Initialise the actual divider width, not a partial frame of a
    // 540 pt opening animation with the sidebar still pending.
    app.sidebar_open=false;
    app.apps_panel_width=232;
    kwrok::init_motion(app.motion,app.sidebar_open,app.sidebar_width,true,app.apps_panel_width);
    var layout=kwrok::TerminalLayout {..};
    check(kwrok::append_cut(layout.tree,0,false,0.5),"terminal layout");
    var plan=kwrok::PanePlan {..};
    let eff=kwrok::compute_effective_layout(app);
    check(eff.right_w==232 && eff.left_w==0,"compact terminal fixture dimensions");
    kwrok::plan_shells(app,0,layout,plan);
    check(plan.count==0 && plan.frames[0].w==232 && plan.frames[0].h==472,"terminal clipped behind stacked header");
    app.apps_open_mask=(1<<3);
    kwrok::plan_shells(app,0,layout,plan);
    check(plan.frames[0].h==app.viewport_h-kwrok::HEADER_H,"terminal did not reclaim single-row header space");
}

fn main() {
    kwrok::init_editors();
    kwrok::load_system_fonts(kwrok::live_book);
    kwrok::live_font_scale = 2;
    kwrok::live_dpr = 2;
    check(kwrok::live_book.ui_faces.len > 0, "missing UI fonts");
    apps_launcher_fixture::test_apps_launcher();
    context_usage_fixture::test_context_usage();
    for width in [220.0, 245.0, 300.0, 320.0, 339.0, 340.0, 440.0, 520.0, 560.0, 820.0] {
        exercise(width as f32, true);
        exercise(width as f32, false);
    }
    compact_files();
    compact_terminal();
    write_stdout("PASS Apps Panel 220–820pt, zh + en, pointer hit tests, compact file tree, paging, tabs, fullscreen\n");
}
