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
import kgame from "..";

// Pure Grok Right Apps Panel (`src/ui/apps_panel.k`) unit & layout test:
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

fn press(app: kgame::AppState&, els: kgpui::Elements&, tree: kgpui::Tree&, state: kgpui::State&, action: i64) {
    let b=action_rect(els,tree,action);
    let x=b.x+b.w/2;
    let y=b.y+b.h/2;
    let _=kgpui::dispatch(state,tree.targets,kgpui::Input {x:x,y:y,down:true,..});
    let id=kgpui::dispatch(state,tree.targets,kgpui::Input {x:x,y:y,up:true,..});
    check(els.element_action(tree,id)==action && kgame::ui_action(app,action,500),str("wrong Apps action ",action));
}

fn mount(app: kgame::AppState&, els: kgpui::Elements&, tree: kgpui::Tree&, state: kgpui::State&, scene: kgpui::Scene&) {
    let frame = kgpui::Rect { 0, 0, app.viewport_w, app.viewport_h };
    let th = kgame::active_theme(app.dark_mode);
    let eff = kgame::EffectiveLayout { right_w: frame.w, .. };
    kgame::reset_frame_uids();
    kgame::paint_clear();
    check(els.render_elements(tree, state, frame) { u =>
        let root = u.child(-1, kgpui::div(1).size_full());
        kgame::build_apps_panel(u, root, app, th, eff);
        if kgame::grok_pop_open() { kgame::build_grok_popovers(u,root,app,th); }
        let _ = u.measure_fonts(kgame::live_book.ui_faces, 14, 2);
    }, "mount apps panel");
    check(els.paint_elements_with(tree, state, scene, 2) { canvas, i, node =>
        kgame::paint_custom_node(app, kgame::live_book, th, canvas, node)
    }, "paint apps panel");
}

fn check_tab_content(els:kgpui::Elements&,tree:kgpui::Tree&,slot:i64) {
    let node=kgame::APPS_TAB_NODE+slot;
    let tab=kgame::element_rect(tree,node);
    let close=kgame::element_rect(tree,kgame::APPS_CLOSE_NODE+slot);
    check(tree.hit_target(kgpui::Point {tab.x+tab.w/2,tab.y+16})==node,"tab center triggered close");
    if tab.w<80 { return; }
    var icon=false;
    var label=false;
    for i in els.records.len {
        let r=els.records[i];
        if r.parent<0 || els.records[r.parent].element.id!=node || r.element.id==kgame::APPS_CLOSE_NODE+slot { continue; }
        let box=tree.nodes[i].bounds;
        if r.text==r.name {
            icon=box==kgpui::Rect {tab.x+8,tab.y+8,16,16};
        } else {
            label=r.element.alignment==kgpui::TextAlign.Left && r.element.font_size==14 &&
                box.x==tab.x+30 && box.x+box.w<=close.x-6;
        }
    }
    check(icon && label && close==kgpui::Rect {tab.x+tab.w-24,tab.y+8,16,16},
        str("app tab icon, left-aligned label or close geometry ",slot," at width ",tab.w));
}

fn exercise(width: f32, zh: bool) {
    var app = kgame::AppState { .. };
    app.viewport_h = 720;
    app.viewport_w = width;
    app.zh_locale = zh;
    app.dark_mode = zh;
    app.apps_panel_open = true;
    app.apps_panel_width = width;
    app.apps_tab = kgame::AppsTab.Empty;
    kgame::init_motion(app.motion, false, 0, true, width);

    var tree = kgpui::Tree { .. };
    var els = kgpui::Elements { .. };
    var scene = kgpui::Scene { .. };
    var state = kgpui::State { .. };

    // 1. Empty 2x2 App Launcher Grid
    mount(app, els, tree, state, scene);
    let panel_rect = kgame::element_rect(tree, kgame::APPS_PANEL_NODE);
    check(abs(panel_rect.w - width) < 1.0 && abs(panel_rect.h - 720.0) < 1.0, "apps panel outer bounds");
    for slot in 1..5 {
        let tile=action_rect(els,tree,kgame::ACT_APPS_SELECT_BASE+slot);
        check(tile.x>=0 && tile.x+tile.w<=width && tile.w>=120 && tile.h>=80,
            str("launcher tile clipped at ",width," with bounds ",tile.x," ",tile.w," ",tile.h));
    }

    // 2. Open Changes, Files, Terminal, Browser tabs in strip
    for slot in 1..5 {
        check(kgame::apps_panel_dispatch(app, kgame::ACT_APPS_SELECT_BASE + slot, 100 + slot), "select app tab");
        mount(app, els, tree, state, scene);
        let tab_box = kgame::element_rect(tree, kgame::APPS_TAB_NODE + slot);
        check(tab_box.w >= (if width>=440 { 48 } else { 40 }) && tab_box.w<=200 && tab_box.h == 32, "app tab pill bounds");
        let close_box = kgame::element_rect(tree, kgame::APPS_CLOSE_NODE + slot);
        check(close_box.w == 16 && close_box.h == 16, "app tab close button bounds");
        check(els.element_action(tree, kgame::APPS_TAB_NODE + slot) == kgame::ACT_APPS_SELECT_BASE + slot, "tab action binding");
        check(els.element_action(tree, kgame::APPS_CLOSE_NODE + slot) == kgame::ACT_APPS_CLOSE_BASE + slot, "close action binding");
        let _=action_rect(els,tree,kgame::ACT_APPS_LAUNCHER);
        let _=action_rect(els,tree,kgame::ACT_APPS_TOGGLE);
        for s in 1..slot+1 {
            check_tab_content(els,tree,s);
            let b=action_rect(els,tree,kgame::ACT_APPS_CLOSE_BASE+s);
            check(b.x>=0 && b.x+b.w<=width && b.w==16,str("clipped close button ",s," at ",width));
            let tab=kgame::element_rect(tree,kgame::APPS_TAB_NODE+s);
            check(els.element_action(tree,tree.hit_target(kgpui::Point {tab.x+10,tab.y+14}))==kgame::ACT_APPS_SELECT_BASE+s,
                str("tab covered by another control at ",width));
        }
    }

    // 3. Fullscreen toggle, close the last tab, then reopen the launcher.
    check(kgame::apps_panel_dispatch(app, kgame::ACT_APPS_FULLSCREEN, 200) && app.apps_fullscreen, "fullscreen toggle on");
    mount(app, els, tree, state, scene);
    check(kgame::apps_panel_dispatch(app, kgame::ACT_APPS_FULLSCREEN, 210) && !app.apps_fullscreen, "fullscreen toggle off");
    for slot in 1..5 {
        check(kgame::apps_panel_dispatch(app, kgame::ACT_APPS_CLOSE_BASE + slot, 220 + slot), "close app tab");
    }
    check(app.apps_open_mask == 0 && app.apps_tab == kgame::AppsTab.Empty && !app.apps_panel_open &&
        !app.apps_fullscreen, "closing the final app tab must dismiss the split");
    check(kgame::apps_panel_dispatch(app,kgame::ACT_APPS_TOGGLE,230) && app.apps_panel_open &&
        app.apps_tab==kgame::AppsTab.Empty,"reopening after last close must show the launcher");
    mount(app, els, tree, state, scene);
}

fn apps_header_alignment() {
    var app=kgame::AppState {..};
    app.viewport_w=558;
    app.viewport_h=720;
    app.zh_locale=true;
    app.dark_mode=true;
    kgame::init_motion(app.motion,false,0,true,558);
    var tree=kgpui::Tree {..};
    var els=kgpui::Elements {..};
    var scene=kgpui::Scene {..};
    var state=kgpui::State {..};
    let previous=kgame::live_host.state;
    defer { kgame::live_host.state=previous; }
    kgame::live_host.state=state;
    kgame::apps_open_tab(app,kgame::AppsTab.Canvas,100);
    kgame::apps_open_tab(app,kgame::AppsTab.Files,110);
    kgame::apps_open_tab(app,kgame::AppsTab.Canvas,120);
    mount(app,els,tree,state,scene);
    let canvas=kgame::APPS_TAB_NODE+6;
    let files=kgame::APPS_TAB_NODE+2;
    let close=kgame::APPS_CLOSE_NODE+6;
    let first=kgame::element_rect(tree,canvas);
    let second=kgame::element_rect(tree,files);
    let target=kgame::element_rect(tree,close);
    check_tab_content(els,tree,6);
    check_tab_content(els,tree,2);
    check(kgame::element_rect(tree,kgame::APPS_HEADER_RULE)==kgpui::Rect {0,44,558,1},
        "the Apps separator should start below the 44pt header");
    check(first==kgpui::Rect {8,6,200,32} && second==kgpui::Rect {210,6,200,32},
        str("558pt app tabs: ",first.x," ",first.y," ",first.w," ",first.h," ",second.x," ",second.y));
    let plus=action_rect(els,tree,kgame::ACT_APPS_LAUNCHER);
    check(plus==kgpui::Rect {412,8,28,28} &&
        action_rect(els,tree,kgame::ACT_APPS_FULLSCREEN)==kgpui::Rect {486,8,28,28} &&
        action_rect(els,tree,kgame::ACT_APPS_TOGGLE)==kgpui::Rect {518,8,28,28},"app toolbar control positions");
    let cold=tree.ids.get(close);
    guard cold else { abort("missing close target"); }
    check(els.records[cold].element.alpha==0,"idle close icon");
    for hover in [canvas,close] {
        kgame::live_host.state.hover=hover;
        mount(app,els,tree,state,scene);
        let hot=tree.ids.get(close);
        guard hot else { abort("missing hovered close target"); }
        check(els.records[hot].element.alpha==1 && kgame::element_rect(tree,close)==target &&
            kgame::element_rect(tree,files)==second,"hover changed tab geometry");
    }
    kgame::live_host.state.hover=0;
    kgame::live_host.state.focus=canvas;
    kgame::live_host.state.keyboard=true;
    mount(app,els,tree,state,scene);
    let focused=tree.ids.get(close);
    guard focused else { abort("missing focused close target"); }
    check(els.records[focused].element.alpha==1 && kgame::element_rect(tree,close)==target,"keyboard close affordance");
    kgame::live_host.state=state;
    press(app,els,tree,state,kgame::ACT_APPS_SELECT_BASE+2);
    mount(app,els,tree,state,scene);
    check(kgame::element_rect(tree,canvas)==first && kgame::element_rect(tree,files)==second &&
        action_rect(els,tree,kgame::ACT_APPS_LAUNCHER)==plus,"switching to Files moved tabs or launcher");
    kgame::live_host.state.hover=close;
    mount(app,els,tree,state,scene);
    press(app,els,tree,state,kgame::ACT_APPS_CLOSE_BASE+6);
    check(app.apps_tab==kgame::AppsTab.Files && app.apps_open_mask==(1<<2),"closing a background app also selected it");
}

fn markdown_files() {
    var app=kgame::AppState {..};
    defer kgame::release_documents(app);
    var home:u8[>..]=[];
    check(env("HOME",home) && home.len>0,"isolated Markdown HOME");
    let root=str(home,"/markdown-",time_ns());
    let nested=str(root,"/多语言");
    check(make_dir(root) && make_dir(nested),"Markdown fixtures");
    defer {
        let _=delete_file(str(nested,"/Guide.md"));
        let _=delete_file(str(root,"/Notes.MD"));
        let _=delete_file(str(root,"/Other.k"));
        let _=delete_dir(nested);
        let _=delete_dir(root);
    }
    let source="# 测试文稿\n\n识别词为 ORBIT-215。";
    let guide="多语言/Guide.md";
    check(write_file(str(root,"/",guide),source) && write_file(str(root,"/Notes.MD"),"## Notes") &&
        write_file(str(root,"/Other.k"),"let name=1;"),"Markdown sample files");
    app.active_worktree_id=71;
    app.worktrees.push(kgame::WorktreeInfo {id:71,path:app.put_txt(root),..});
    app.viewport_h=620;
    app.viewport_w=650;
    app.zh_locale=true;
    app.reduced_motion=true;
    app.auto_save=false;
    kgame::init_motion(app.motion,false,0,true,650);
    var tree=kgpui::Tree {..};
    var els=kgpui::Elements {..};
    var scene=kgpui::Scene {..};
    var state=kgpui::State {..};
    check(kgame::open_document(app,guide,3,1,100,true) && kgame::markdown_previewing(app) &&
        app.active_editor_id==kgame::ED_NONE && kgame::apps_tab_title(app,2)=="Guide.md","tool link did not open Markdown preview");
    let original=app.editor_doc;
    let caret=kgame::ed_code.selection;
    mount(app,els,tree,state,scene);
    check_tab_content(els,tree,2);
    let lane=kgame::chat_layouts[kgame::REVIEW_CHAT_LANE];
    let bar=kgame::element_rect(tree,kgame::MD_TOOLBAR);
    check(bar.x==0 && bar.y==44 && bar.w==650 && bar.h==46 && kgame::element_rect(tree,kgame::MD_FILENAME).w>40 &&
        kgame::element_rect(tree,kgame::MD_BODY+original).w==650 && kgame::element_rect(tree,9200+kgame::ED_CODE).w==0,
        "Markdown header, filename or preview width");
    check(lane.count==2 && lane.lines[0].source=="测试文稿" && lane.lines[0].style.size==22 &&
        lane.lines[1].source=="识别词为 ORBIT-215。","Markdown preview showed raw source");
    press(app,els,tree,state,kgame::MD_SOURCE);
    mount(app,els,tree,state,scene);
    check(app.active_editor_id==kgame::ED_CODE && kgame::ed_code.selection==caret && caret.cursor>0 &&
        kgame::element_rect(tree,9200+kgame::ED_CODE).w>0 && kgame::ed_code.insert_text("草稿"),"source lost tool location");
    kgame::code_changed(app);
    press(app,els,tree,state,kgame::MD_PREVIEW);
    mount(app,els,tree,state,scene);
    check(app.editor_file_dirty && kgame::chat_layouts[kgame::REVIEW_CHAT_LANE].lines[1].source=="草稿识别词为 ORBIT-215。",
        "preview did not use the edited buffer");
    press(app,els,tree,state,kgame::MD_MORE);
    check(kgame::workspace_menu_valid(app) && kgame::sync_grok_pop_anchor(app,tree),"document menu has no anchor");
    mount(app,els,tree,state,scene);
    let _=action_rect(els,tree,kgame::MD_COPY_PATH);
    let _=action_rect(els,tree,kgame::MD_COPY_TEXT);
    let _=action_rect(els,tree,kgame::ACT_SAVE_CODE_FILE);
    check(kgame::ui_action(app,kgame::ACT_GROK_DISMISS,501),"dismiss document menu");
    check(kgame::open_document(app,"Notes.MD",0,1,502) && kgame::markdown_previewing(app),"file tree default preview");
    mount(app,els,tree,state,scene);
    press(app,els,tree,state,kgame::MD_BACK);
    check(app.editor_doc==original && app.editor_file_dirty && kgame::str_contains_ci(kgame::ed_code.text,"草稿"),"back lost dirty draft");
    mount(app,els,tree,state,scene);
    press(app,els,tree,state,kgame::MD_FORWARD);
    check(kgame::apps_tab_title(app,2)=="Notes.MD","forward selected wrong file");
    check(kgame::open_document(app,guide,3,1,503) && app.active_editor_id==kgame::ED_CODE &&
        !kgame::markdown_previewing(app),"explicit line location opened preview");
    check(kgame::ui_action(app,kgame::MD_PREVIEW,504),"reopen preview");
    app.viewport_w=220;
    app.zh_locale=false;
    mount(app,els,tree,state,scene);
    for action in [kgame::MD_PREVIEW,kgame::MD_SOURCE,kgame::MD_MORE,kgame::ACT_FIND,kgame::ACT_APPS_TOGGLE_FILES_TREE] {
        let b=action_rect(els,tree,action);
        check(b.x>=0 && b.x+b.w<=220,"Markdown control clipped at 220pt");
    }
    press(app,els,tree,state,kgame::ACT_APPS_TOGGLE_FILES_TREE);
    mount(app,els,tree,state,scene);
    check(kgame::element_rect(tree,kgame::MD_TOOLBAR).w==0,"narrow tree overlaid preview controls");
    press(app,els,tree,state,kgame::ACT_APPS_TOGGLE_FILES_TREE);
    mount(app,els,tree,state,scene);
    press(app,els,tree,state,kgame::ACT_FIND);
    check(kgame::find_is_active(app) && !kgame::markdown_previewing(app) && app.active_editor_id==kgame::ED_FIND,
        "find was hidden by preview");
    check(kgame::open_document(app,"Other.k",0,1,505,true) && app.active_editor_id==kgame::ED_CODE &&
        !kgame::markdown_current(app) && !kgame::ui_action(app,kgame::MD_PREVIEW,506),"non-Markdown file inherited preview");
    check(kgame::open_document(app,guide,0,1,507) && kgame::markdown_previewing(app),"restore Markdown");
    var long_text=str("# First\n");
    for i in 0..2047 { long_text.push('\n'); }
    long_text.append("# 第二页");
    kgame::editor_set(kgame::ED_CODE,long_text);
    kgame::code_changed(app);
    mount(app,els,tree,state,scene);
    press(app,els,tree,state,kgame::MD_PAGE_NEXT);
    mount(app,els,tree,state,scene);
    check(app.markdown.page==1 && kgame::chat_layouts[kgame::REVIEW_CHAT_LANE].lines[0].source=="第二页",
        "large Markdown preview dropped the final heading");
    press(app,els,tree,state,kgame::MD_PAGE_PREV);
    check(app.markdown.offset==0 && kgame::str_eq(kgame::ed_code.text,long_text),"paging modified the active buffer");
    app.active_worktree_id=72;
    check(!kgame::markdown_current(app) && !kgame::ui_action(app,kgame::MD_BACK,508),"stale file history crossed worktrees");
}

fn compact_files() {
    var app=kgame::AppState {..};
    defer kgame::release_documents(app);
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
    app.worktrees.push(kgame::WorktreeInfo {id:21,path:app.put_txt(root),..});
    app.viewport_w=320;
    app.viewport_h=540;
    kgame::init_motion(app.motion,false,0,true,320);
    var tree=kgpui::Tree {..};
    var els=kgpui::Elements {..};
    var scene=kgpui::Scene {..};
    var state=kgpui::State {..};
    kgame::apps_open_tab(app,kgame::AppsTab.Files,100);
    for i in 0..3 {
        mount(app,els,tree,state,scene);
        let row=action_rect(els,tree,kgame::ACT_FILE_OPEN_BASE+i*kgame::CHANGE_PAGE_SIZE);
        check(row.h==26,"file rows shrank instead of scrolling");
        press(app,els,tree,state,kgame::ACT_INSPECT_NEXT);
    }
    mount(app,els,tree,state,scene);
    press(app,els,tree,state,kgame::ACT_FILE_OPEN_BASE+149);
    check(app.active_editor_id==kgame::ED_CODE && kgame::str_eq(kgame::ed_code.text,"file 149"),"file after the first 120 entries");
    mount(app,els,tree,state,scene);
    check(kgame::element_rect(tree,9200+kgame::ED_CODE).w>100,"compact editor hidden");
    press(app,els,tree,state,kgame::ACT_APPS_TOGGLE_FILES_TREE);
    mount(app,els,tree,state,scene);
    check(app.active_editor_id!=kgame::ED_CODE && kgame::element_rect(tree,9200+kgame::ED_CODE).w==0,"typing into hidden editor");
    press(app,els,tree,state,kgame::ACT_APPS_TOGGLE_FILES_TREE);
    check(app.active_editor_id==kgame::ED_CODE,"did not return to editor");
    press(app,els,tree,state,kgame::ACT_APPS_TOGGLE_FILES_TREE);
    check(kgame::handle_action(app,kgame::ACT_FIND,190),"find from file tree");
    mount(app,els,tree,state,scene);
    check(app.active_editor_id==kgame::ED_FIND && kgame::element_rect(tree,9200+kgame::ED_FIND).w>0,"find field hidden behind tree");
    press(app,els,tree,state,kgame::ACT_APPS_CLOSE_BASE+2);
    check(app.apps_tab==kgame::AppsTab.Empty && app.apps_open_mask==0,"close hit also selected tab");
}

fn compact_terminal() {
    var app=kgame::AppState {..};
    app.viewport_w=1080;
    app.viewport_h=540;
    app.apps_tab=kgame::AppsTab.Terminal;
    app.apps_panel_open=true;
    app.apps_open_mask=(1<<2)|(1<<3);
    // Initialise the actual divider width, not a partial frame of a
    // 540 pt opening animation with the sidebar still pending.
    app.sidebar_open=false;
    app.apps_panel_width=232;
    kgame::init_motion(app.motion,app.sidebar_open,app.sidebar_width,true,app.apps_panel_width);
    var layout=kgame::TerminalLayout {..};
    check(kgame::append_cut(layout.tree,0,false,0.5),"terminal layout");
    var plan=kgame::PanePlan {..};
    let eff=kgame::compute_effective_layout(app);
    check(eff.right_w==232 && eff.left_w==0,"compact terminal fixture dimensions");
    kgame::plan_shells(app,0,layout,plan);
    check(plan.count==0 && plan.frames[0].w==232 && plan.frames[0].h==472-kgame::TERMINAL_HEADER_HEIGHT,"terminal clipped behind stacked header");
    app.apps_open_mask=(1<<3);
    kgame::plan_shells(app,0,layout,plan);
    check(plan.frames[0].h==app.viewport_h-kgame::HEADER_H-kgame::TERMINAL_HEADER_HEIGHT,"terminal did not reclaim single-row header space");
    app.apps_terminal_list_open=true;
    kgame::plan_shells(app,0,layout,plan);
    check(plan.frames[0].w>=110 && plan.frames[0].w<=122,"narrow terminal drawer obscures shell");
}

fn main() {
    kgame::init_editors();
    kgame::load_system_fonts(kgame::live_book);
    kgame::live_font_scale = 2;
    kgame::live_dpr = 2;
    check(kgame::live_book.ui_faces.len > 0, "missing UI fonts");
    apps_launcher_fixture::test_apps_launcher();
    apps_header_alignment();
    markdown_files();
    context_usage_fixture::test_context_usage();
    for width in [220.0, 245.0, 300.0, 320.0, 339.0, 340.0, 440.0, 520.0, 560.0, 820.0] {
        exercise(width as f32, true);
        exercise(width as f32, false);
    }
    compact_files();
    compact_terminal();
    write_stdout("PASS Apps Panel 220–820pt, zh + en, pointer hit tests, compact file tree, paging, tabs, fullscreen\n");
}
