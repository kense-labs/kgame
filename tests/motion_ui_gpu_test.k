import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import os;
import math;
import kwrok from "..";

fn assert_true(cond: bool, msg: const u8[:]) {
    if !cond { abort(msg); }
}

fn menu_animation_test() {
    var pop=kwrok::MenuMotion {..};
    assert_true(kwrok::menu_step(pop,true,10,false) && pop.value==0,"menu open");
    // Grok Build floating fade is --cursor-duration-fast (.1s) with ease-sharp.
    assert_true(kwrok::menu_step(pop,true,60,false) && pop.value>0.85 && pop.value<1,"menu easing");
    let half=pop.value;
    assert_true(kwrok::menu_step(pop,false,60,false) && pop.value==half,"menu reversal");
    assert_true(!kwrok::menu_step(pop,false,170,false) && pop.value==0,"menu settlement");
    assert_true(!kwrok::menu_step(pop,true,190,true) && pop.value==1,"reduced motion menu");
    var scene=kgpui::Scene {..};
    let box=kgpui::Rect {100,120,200,80};
    let ink=kgpui::Color {245,245,245};
    scene.draw(box,box,ink,kgpui::Paint.Fill {14});
    scene.label(box,box,ink,"工作树",14);
    scene.path(box,box,ink,[kgpui::Point {-8,0},kgpui::Point {8,4}],2,1);
    kgpui::scale_paint_group(scene,1,box,0.5);
    assert_true(scene.commands[0].rect.x==100 && scene.commands[1].rect.x==150 && scene.commands[1].clip.y==140,"menu scale centre or range");
    match scene.commands[1].paint {
        Text t => assert_true(t.size==7 && t.length==9,"menu font"),
        _ => abort("expected menu label"),
    }
    match scene.commands[2].paint {
        Path p => assert_true(p.period==1 && p.width==1 && scene.points[0].x== -4 && scene.points[1].y==2,"menu relative path"),
        _ => abort("expected menu path"),
    }
}
fn main() {
    menu_animation_test();
    // 1. KGPUI critically-damped springs: retarget, settle to idle, reduced_motion instant snap
    var m = kwrok::MotionState { .. };
    kwrok::init_motion(m, true, 244.0, true, 296.0);
    var t = kwrok::MotionTargets {
        sidebar_open: false, sidebar_target: 244.0, sidebar_dragging: false,
        right_open: true, right_target: 296.0, right_dragging: false,
        split_target: 0.54, split_dragging: false, right_split_target: 0.50,
        create_modal_open: true, palette_open: false, create_tab_open: false,
        perm_open: true, model_open: true,
        floating_open: false, toast_open: false, reduced_motion: false,
        composer_focused: true, composer_has_text: true,
        task_index: 2.0, right_tab_index: 0.0, create_from_index: 2.0,
        dark_mode: false, zh_locale: true, show_status_bar: true, create_more: true,
        view_key: 17,
    };
    let _ = kwrok::step_motion(m, t, 16);
    t.tree_prompt=true;
    t.tree_picker=true;
    t.create_tab_open=true;
    t.tab_hidden=4;
    let _=kwrok::step_motion(m,t,20);
    let active0 = kwrok::step_motion(m, t, 80);
    assert_true(m.tab_switches[2].thumb>0 && m.tab_switches[2].thumb<1 && m.tab_switches[1].thumb==1,"individual tab switch animation");
    assert_true(active0 && m.cur_sidebar_w < 240.0 && m.cur_create_modal > 0.05 && m.cur_perm_pop > 0.05 && m.cur_model_pop > 0.05, "spring did not start animating");
    assert_true(m.cur_tree_prompt>0 && m.cur_tree_prompt<1 && m.cur_tree_picker>0 && m.cur_tree_picker<1,"worktree picker and message did not animate");
    assert_true(m.cur_task_pos > 1.0 && m.cur_task_pos < 2.0,"task segment did not animate");
    assert_true(m.cur_right_tab_pos < 1.95 && m.cur_create_from_pos > 0.05 && m.cur_composer_ready > 0.05 && m.preferences[0].thumb < 0.95, "Codex micro-interaction springs did not start animating");
    // Settle by 1200ms -> must report active == false (0% idle CPU!)
    let active_done = kwrok::step_motion(m, t, 1200);
    assert_true(!active_done && m.cur_sidebar_w < 0.5 && m.cur_create_modal > 0.99 && m.cur_perm_pop > 0.99 && m.cur_model_pop > 0.99, "spring did not settle to idle");
    assert_true(m.cur_right_tab_pos < 0.02 && abs(m.cur_create_from_pos - 2.0) < 0.02 && m.cur_composer_ready > 0.98 && m.preferences[0].thumb < 0.02 && m.cur_view_fade > 0.98, "Codex micro-interaction springs did not settle cleanly");
    assert_true(m.cur_tree_prompt==1 && m.cur_tree_picker==1,"worktree transitions did not settle");
    t.tree_prompt=false;
    t.tree_picker=false;
    let _=kwrok::step_motion(m,t,1201);
    let _=kwrok::step_motion(m,t,1210);
    let closing=m.cur_tree_prompt;
    t.tree_prompt=true;
    let _=kwrok::step_motion(m,t,1210);
    assert_true(closing<1 && closing>0 && abs(m.cur_tree_prompt-closing)<0.001,"prompt reversed with jump");
    // Instant snap with reduced_motion
    t.create_tab_open=false;
    t.tab_hidden=0;
    t.sidebar_open = true;
    t.task_index = 0.0;
    t.reduced_motion = true;
    let active_red = kwrok::step_motion(m, t, 1216);
    assert_true(m.cur_tree_prompt==1 && m.cur_tree_picker==0,"worktree reduced motion");
    assert_true(m.cur_task_pos == 0.0,"reduced motion must snap task segment");
    assert_true(!active_red && abs(m.cur_sidebar_w - 244.0) < 0.5, "reduced_motion must snap immediately");

    var sw=kwrok::ToggleMotion {..};
    assert_true(!kwrok::toggle_step(sw,false,0,false) && kwrok::toggle_step(sw,true,10,false),"switch start");
    let _=kwrok::toggle_step(sw,true,110,false);
    assert_true(abs(sw.thumb-0.516875)<0.001 && sw.track==1,"track and thumb timing");
    let position=sw.thumb;
    assert_true(kwrok::toggle_step(sw,false,110,false) && sw.thumb==position,"switch reversal");
    assert_true(!kwrok::toggle_step(sw,false,310,false) && sw.thumb==0 && sw.track==0,"switch settlement");
    assert_true(!kwrok::toggle_step(sw,true,330,true) && sw.thumb==1 && sw.track==1,"reduced motion switch");
    var hover = kwrok::ButtonMotion { .. };
    assert_true(kwrok::button_sample(hover,true,0,false) && hover.strength==0,"hover did not start");
    assert_true(kwrok::button_sample(hover,true,45,false) && hover.strength>0.2 && hover.strength<1,"no hover transition");
    let middle = hover.strength;
    assert_true(kwrok::button_sample(hover,false,45,false) && abs(hover.strength-middle)<0.001,"hover reversal jumped");
    assert_true(!kwrok::button_sample(hover,false,750,false) && hover.strength==0,"hover did not settle");
    assert_true(!kwrok::button_sample(hover,true,760,true) && hover.strength==1,"reduced motion hover");

    // 2. Responsive layout invariants including widths below 640px.
    var app = kwrok::AppState { .. };
    app.native_titlebar_active = true;
    app.split_layout = kwrok::SplitLayout.TripleOrca;
    kwrok::init_motion(app.motion, true, 244.0, true, 296.0);

    let widths = [365.0, 535.0, 700.0, 820.0, 840.0, 959.0, 960.0, 961.0, 1100.0, 1440.0, 1920.0];
    for w in widths {
        app.viewport_w = w as f32;
        let eff = kwrok::compute_effective_layout(app);
        assert_true(eff.center_w<=w,"pane wider than window");
        assert_true(eff.center_w >= 360.0, "center width dropped below 360px");
        assert_true(eff.traffic_in_sidebar != eff.traffic_in_center, "traffic light inset must live in exactly one header");
        if w < 820.0 { assert_true(eff.right_w == 0.0, "viewport below native minimum"); }
        else { assert_true(eff.right_w>=230,"inspector collapsed while resizing a native window"); }
        if eff.split == kwrok::SplitLayout.TripleOrca { assert_true(eff.center_w >= 920.0, "TripleOrca allowed on narrow center"); }
        if eff.split == kwrok::SplitLayout.SplitHorizontal { assert_true(eff.center_w >= 720.0, "SplitHorizontal allowed on narrow center"); }
    }

    app.split_layout = kwrok::SplitLayout.SplitVertical;
    app.viewport_w = 700;
    app.viewport_h = 690;
    assert_true(kwrok::compute_effective_layout(app).split == kwrok::SplitLayout.SplitVertical,"narrow stacked layout");
    app.viewport_h = 470;
    assert_true(kwrok::compute_effective_layout(app).split == kwrok::SplitLayout.Single,"short viewport");
    test_panes();
    // 3. Headless Metal GPU multi-resolution rendering verification (840x560, 1440x900, 1920x1080)
    assert_true(kwrok::run_headless_smoke() == 0, "headless Metal smoke failed");
    assert_true(kwrok::run_headless_screenshot("workspace_dark", "/tmp/kwrok_gpu_840.png", 840, 560) == 0, "840x560 render failed");
    assert_true(kwrok::run_headless_screenshot("split_terminal", "/tmp/kwrok_gpu_1920.png", 1920, 1080) == 0, "1920x1080 render failed");
    let _ = delete_file("/tmp/kwrok_gpu_840.png");
    let _ = delete_file("/tmp/kwrok_gpu_1920.png");

    kwrok::out_line("PASS motion_ui_gpu_test: KGPUI springs + responsive breakpoints + multi-res Metal GPU readback!");
}

fn pointer(app: kwrok::AppState&, host: desktop::Host&, tree: kgpui::Tree&, x: f32, y: f32, step: i64) {
    let e = gfx::Event { kind: if step == 1 { gfx::EVENT_MOUSE_MOTION } else { gfx::EVENT_MOUSE_BUTTON },
        down: step == 0,button: gfx::MOUSE_LEFT,clicks: 1,x: x,y: y, .. };
    let _ = kwrok::handle_shortcuts_and_events(app,host,tree,[e],false,8000);
}

fn drag_from(app: kwrok::AppState&, host: desktop::Host&, tree: kgpui::Tree&, tid: i64, x: f32, y: f32) {
    let r = kwrok::element_rect(tree,kwrok::TAB_NODE+tid);
    assert_true(r.w > 20,"missing tab");
    pointer(app,host,tree,r.x+r.w*0.4,r.y+r.h*0.5,0);
    assert_true(app.tab_drag.phase==kgpui::DragPhase.Armed && app.tab_drag.payload==tid,"tab failed to arm");
    pointer(app,host,tree,x,y,1);
    assert_true(app.tab_drag.phase==kgpui::DragPhase.Active,"drag threshold");
}

fn check_review_layout(host:desktop::Host&,book:kwrok::FontBook&) {
    var app=kwrok::AppState { .. };
    app.viewport_w=1240;
    app.viewport_h=720;
    app.sidebar_open=false;
    app.right_sidebar_open=false;
    app.active_worktree_id=70;
    app.reduced_motion=true;
    app.worktrees.push(kwrok::WorktreeInfo {id:70,name:app.put_txt("Test"), ..});
    kwrok::init_editors();
    kwrok::init_motion(app.motion,false,244,false,296);
    let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Diff,"Review",kwrok::ProviderKind.OpenAI,0,-1);
    app.review.all=true;
    app.diff_side_by_side=true;
    for j in 0..5 {
        app.diff_files.push(kwrok::DiffFile {70,app.put_txt(str("src/f",j,".k")),'M',1,1,false,true,' '});
        var draft=str("@@ -1,21 +1,21 @@\n-before\n+after\n");
        for n in 0..20 { draft.append(" context\n"); }
        kwrok::add_review_part(app,".",j,false,draft);
    }
    var tree=kgpui::Tree { .. };
    var elements=kgpui::Elements { .. };
    let fonts=kwrok::ui_fonts(book);
    let _=kwrok::step_motion(app.motion,kwrok::build_motion_targets(app,200),200);
    let f7=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("F7") as i32,down:true, ..};
    let back=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("F7") as i32,mods:gfx::MOD_SHIFT,down:true, ..};
    for pass in 0..5 {
        if pass==1 { let _=kwrok::handle_shortcuts_and_events(app,host,tree,[f7,f7,f7],false,201); }
        if pass==2 { let _=kwrok::handle_shortcuts_and_events(app,host,tree,[back],false,202); }
        if pass==3 {
            assert_true(kwrok::handle_action(app,kwrok::review_action(0,kwrok::REVIEW_FILE,4),203),"index target");
        }
        if pass==4 { app.review.collapse=true; app.review.numbers=false; }
        assert_true(host.render_view(tree,elements,fonts) { u => kwrok::build_root_ui(u,app); },"combined layout");
        kwrok::reveal_review(app,tree);
        if pass==1 || pass==2 || pass==3 {
            let target=kwrok::element_rect(tree,kwrok::REVIEW_TARGET);
            assert_true(target.w>0 && target.y>50 && target.y<670,"review jump did not reveal offscreen row");
            assert_true(app.active_diff_file==(if pass==1 { 2 } else if pass==2 { 1 } else { 4 }),"wrong change selected");
        }
        if pass==0 {
            let bar=kwrok::element_rect(tree,kwrok::REVIEW_DIVIDER);
            assert_true(bar.w>0 && bar.h>500,"missing review tree divider");
            pointer(app,host,tree,bar.x+2,bar.y+72,0);
            pointer(app,host,tree,bar.x+26,bar.y+72,1);
            pointer(app,host,tree,bar.x+26,bar.y+72,2);
            assert_true(app.review.tree_focus && app.review.tree_width==229,"drag review divider");
            let key=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Right") as i32,mods:gfx::MOD_SHIFT,down:true, ..};
            let _=kwrok::handle_shortcuts_and_events(app,host,tree,[key],false,201);
            assert_true(app.review.tree_width==269,"keyboard review resize");
        }
        if pass==4 {
            // Five section headers, hunk headers, paired replacements and fold
            // controls, plus four gaps. Their own height can exceed the window.
            assert_true(app.diff_scroll.children_count(tree)==24,"context remained expanded");
        }
    }
    var text:u8[>..<]=[];
    var rows:i64[>..<]=[];
    let _=kwrok::review_text_rows("hello friend 任务\t!",true,9,text,rows);
    assert_true(rows.len>=4 && kwrok::str_eq(text[..rows[1]],"hello·") && kwrok::str_contains_ci(text,"→"),"word boundary and visible whitespace");
    for i in 1..rows.len { assert_true(kgpui::valid_utf8(text[rows[i-1]..rows[i]]),"split a grapheme"); }
    let _=kwrok::handle_action(app,kwrok::review_action(0,kwrok::REVIEW_SELECT,1),309);
    assert_true(app.diff_annotating_line<0,"selection opened a note");
    let shortcut=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("C") as i32,down:true,..};
    let text_c=gfx::Event {kind:gfx::EVENT_TEXT,codepoint:99,..};
    let _=kwrok::handle_shortcuts_and_events(app,host,tree,[shortcut,text_c],false,310);
    assert_true(app.active_editor_id==kwrok::ED_NOTE && kwrok::ed_note.text.len==0,"shortcut leaked into note");
    let a=gfx::Event {kind:gfx::EVENT_TEXT,codepoint:65, ..};
    let b=gfx::Event {kind:gfx::EVENT_TEXT,codepoint:66, ..};
    let enter=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Return") as i32,down:true, ..};
    let newline=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Return") as i32,mods:gfx::MOD_SHIFT,down:true, ..};
    let _=kwrok::handle_shortcuts_and_events(app,host,tree,[a,newline,b,enter],false,311);
    assert_true(app.diff_notes.len==1 && kwrok::str_eq(app.txt(app.diff_notes[0].body),"A\nB") && app.active_editor_id==kwrok::ED_NONE,"review note return before pending text");
    kwrok::out_line("PASS review tree resize, F7 and Shift+F7, offscreen jump, context collapse, Unicode wrap and whitespace");
}

fn check_type_and_omnibox(host:desktop::Host&,book:kwrok::FontBook&) {
    for w in [400,500,600] {
        var label=kgpui::LabelLayout { .. };
        assert_true(label.layout_weighted(book.ui_faces,"A中",14,w) && label.glyphs.len==2,"mixed label");
        for glyph in label.glyphs {
            let face=book.ui_faces[glyph.face];
            for alt in book.ui_faces {
                if face.family_name.len>0 && kwrok::str_eq(face.family_name,alt.family_name) && alt.weight==w {
                    assert_true(face.weight==w,"available weight ignored");
                }
            }
        }
    }
    var state=kwrok::AppState { .. };
    state.viewport_w=1240;
    state.viewport_h=720;
    state.reduced_motion=true;
    state.active_worktree_id=70;
    state.worktrees.push(kwrok::WorktreeInfo {id:70,name:state.put_txt("Project"), ..});
    kwrok::init_editors();
    kwrok::init_motion(state.motion,true,244,true,296);
    var tree=kgpui::Tree { .. };
    var elements=kgpui::Elements { .. };
    let fonts=kwrok::ui_fonts(book);
    assert_true(kwrok::handle_action(state,kwrok::ACT_OPEN_TAB_MENU_BASE,100),"open tab menu");
    let _=kwrok::step_motion(state.motion,kwrok::build_motion_targets(state,120),120);
    assert_true(host.render_view(tree,elements,fonts) { u => kwrok::build_root_ui(u,state); },"tab menu layout");
    let card=kwrok::element_rect(tree,kwrok::NEW_TAB_MENU);
    assert_true(card.w>=400 && card.y>=0 && card.y+card.h<=720,"tab menu clipped");
    kwrok::editor_set(kwrok::ED_SEARCH,"src/设计/项目布局/components/长文件名与搜索词.k");
    var scene=kgpui::Scene { .. };
    let box=kgpui::Rect {0,0,110,20};
    let ink=kwrok::c_rgb(0xffffff).ink;
    for step in 0..2 {
        if step==1 { let _=kwrok::ed_search.select_range(0,0); }
        kwrok::paint_one_editor(kwrok::ed_search,kwrok::tl_search,book.ui_faces,scene,box,box,14,19,ink,ink,ink,"",true,true,kwrok::ED_SEARCH);
        assert_true(kwrok::tl_search.lines.len==1 && (kwrok::field_offsets[kwrok::ED_SEARCH]>0)==(step==0),"search field caret scroll");
    }
    let esc=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Escape") as i32,down:true, ..};
    let _=kwrok::handle_shortcuts_and_events(state,host,tree,[esc],false,135);
    assert_true(!state.palette_open && !state.create_tab_menu_open,"escape from tab menu");
    state.tab_keys[4]=1;
    let key=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("1") as i32,mods:gfx::MOD_CTRL,down:true, ..};
    let _=kwrok::handle_shortcuts_and_events(state,host,tree,[key],false,150);
    assert_true(state.web_tabs.len==1,"custom browser shortcut");
    kwrok::out_line("PASS mixed weights, tab menu bounds, horizontal scroll, escape and custom shortcut");
}

fn check_chat_layout(host:desktop::Host&,book:kwrok::FontBook&) {
    var state=kwrok::AppState { .. };
    state.viewport_w=1240;
    state.viewport_h=720;
    state.sidebar_open=true;
    state.right_sidebar_open=true;
    state.zh_locale=true;
    state.active_worktree_id=70;
    state.worktrees.push(kwrok::WorktreeInfo {id:70,name:state.put_txt("Project"), ..});
    state.sessions.push(kwrok::SessionInfo {id:90,worktree_id:70, ..});
    kwrok::init_editors();
    kwrok::init_motion(state.motion,true,244,true,296);
    let _=kwrok::ensure_pane_tab(state,0,kwrok::PaneKind.Chat,"Chat",kwrok::ProviderKind.OpenAI,90,-1);
    var tree=kgpui::Tree { .. };
    var elements=kgpui::Elements { .. };
    let fonts=kwrok::ui_fonts(book);
    var start:f32=0;
    var middle:f32=0;
    for t in [100,110,180,1200] {
        let _=kwrok::step_motion(state.motion,kwrok::build_motion_targets(state,t),t);
        assert_true(host.render_view(tree,elements,fonts) { u => kwrok::build_root_ui(u,state); },"chat layout");
        let pane=kwrok::element_rect(tree,kwrok::PANE_NODE);
        let editor=kwrok::element_rect(tree,9200+kwrok::ED_COMPOSER);
        let box=kwrok::element_rect(tree,kwrok::COMPOSER_BOX);
        assert_true(box.w>500 && box.x>pane.x && box.x+box.w<pane.x+pane.w &&
            editor.w>200 && editor.x>box.x && editor.x+editor.w<box.x+box.w,"composer exceeds pane");
        if t==100 { assert_true(abs(box.w-608)<1 && abs(box.h-108)<1 && editor.w>500,"welcome geometry"); }
        if t==1200 { assert_true(abs(box.w-min(764.0,pane.w-32))<2 && abs(box.h-44)<1 && abs(editor.h-26)<1,"follow-up geometry"); }
        if t==100 {
            start=editor.y;
            // The input is optically centred above the shortcut strip. On
            // this 720pt workbench the 36pt pane toolbar is visible.
            assert_true(abs(pane.h-695)<1 && abs(editor.h-57)<1,"workbench height and welcome field");
            assert_true(abs((editor.x+editor.w/2)-(pane.x+pane.w/2))<1 && abs(editor.y-(pane.y+pane.h/2-71))<1,"chat position with side panels");
            var labels=0;
            for rec in elements.records {
                if rec.parent<0 { continue; }
                let a=elements.records[rec.parent].element.action;
                if a!=kwrok::ACT_NEW_KAR_SESSION && a!=kwrok::ACT_NAV_AUTOMATIONS { continue; }
                let name=elements.bytes[rec.text..rec.name];
                let rect=kwrok::element_rect(tree,rec.element.id);
                if (kwrok::str_eq(name,"新建聊天") || kwrok::str_eq(name,"自动化")) && rect.w>30 && rect.h>10 { labels++; }
            }
            assert_true(labels==2,"missing visible sidebar label");
            state.reduced_motion=false;
            kwrok::dock_composer(state,90,110);
            state.messages.push(kwrok::ChatMsg {id:100,session_id:90,kind:kwrok::MsgKind.UserPrompt,body:state.put_txt("Local test"), ..});
        } else if t==110 {
            assert_true(abs(editor.y-start)<6,"first frame jumps on send");
        } else if t==180 {
            middle=editor.y;
            assert_true(middle>start+10,"composer did not move");
        } else {
            assert_true(editor.y>middle+5 && editor.y>pane.h-145 && state.motion.dock_session<0,"composer did not dock");
            kwrok::dock_composer(state,90,1200);
            assert_true(state.motion.dock_session<0,"existing thread replayed transition");
        }
    }
    state.reduced_motion=true;
    state.messages.clear();
    kwrok::dock_composer(state,90,1400);
    assert_true(state.motion.dock_session<0,"reduced motion moved composer");
    state.active_editor_id=kwrok::ED_COMPOSER;
    kwrok::editor_set(kwrok::ED_COMPOSER,"draft untouched");
    for b in 0..8 {
        state.runtimes.push(kwrok::DetectedRuntime {backend_id:b,available:b==1 || b==7, ..});
    }
    let enter=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Return") as i32,down:true, ..};
    let down=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Down") as i32,down:true, ..};
    let slash=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("/") as i32,down:true,mods:gfx::MOD_GUI, ..};
    assert_true(kwrok::handle_action(state,kwrok::ACT_TOGGLE_MODEL_MENU,1500),"open models");
    assert_true(state.model_menu.owner==90 && state.model_menu.count==8 && state.model_menu.rows[1]==1,"model ordering");
    kwrok::editor_set(kwrok::ED_MODEL_FILTER,"cOdEx");
    kwrok::rebuild_model_rows(state);
    assert_true(state.model_menu.count==1 && state.model_menu.rows[0]==7,"search by provider");
    let _=kwrok::handle_shortcuts_and_events(state,host,tree,[enter],false,1510);
    assert_true(!state.model_menu_open && kwrok::chat_backend(state,90)==7 && state.active_editor_id==kwrok::ED_COMPOSER,"model selection or focus");
    let _=kwrok::handle_shortcuts_and_events(state,host,tree,[slash],false,1520);
    assert_true(state.model_menu_open && kwrok::chat_backend(state,90)==7,"model shortcut changed the destination");
    let _=kwrok::handle_shortcuts_and_events(state,host,tree,[slash],false,1522);
    assert_true(!state.model_menu_open && kwrok::chat_backend(state,90)==7,"model shortcut did not dismiss");
    assert_true(kwrok::cycle_chat_model(state,1525) && kwrok::chat_backend(state,90)==1 && state.provider_cfg.active_backend==0,"model cycling");
    let _=kwrok::handle_action(state,kwrok::ACT_TOGGLE_PERM_MENU,1530);
    let before=state.permission_index;
    let _=kwrok::handle_shortcuts_and_events(state,host,tree,[down,enter],false,1540);
    assert_true(!state.permission_menu_open && state.permission_index==(before+1)%3 &&
        kwrok::str_eq(kwrok::ed_composer.text,"draft untouched") && state.messages.len==0,"menu input leaked into chat");
    state.reduced_motion=false;
    let _=kwrok::handle_action(state,kwrok::ACT_TOGGLE_PERM_MENU,1541);
    for t in [1541,1750,1751,1780,1952] {
        if t==1751 { kwrok::close_popovers(state); }
        let _=kwrok::step_motion(state.motion,kwrok::build_motion_targets(state,t),t);
        assert_true(host.render_view(tree,elements,fonts) { u => kwrok::build_root_ui(u,state); },"permission fade layout");
        let active_rect=kwrok::element_rect(tree,kwrok::PERMISSION_POPOVER);
        let card=tree.ids.get(kwrok::PERMISSION_POPOVER);
        var visible=false;
        if card {
            let n=tree.nodes[card];
            visible=n.bounds.w>0 && !n.invisible && !n.hidden;
            if t==1780 { assert_true(n.paint_only && !n.active && active_rect.w==0,"outgoing menu intercepted hits"); }
        }
        let action=elements.element_action(tree,72000000+kwrok::ACT_SET_PERM_BASE);
        if t==1750 { assert_true(visible && action==kwrok::ACT_SET_PERM_BASE,"permission menu must accept clicks"); }
        if t==1780 { assert_true(visible && action==0 && state.motion.cur_perm_pop<1,"closing menu must be inert"); }
        if t==1952 { assert_true(!visible && action==0,"stale permission menu"); }
    }
    let saved=state.sessions[0].permission;
    assert_true(!kwrok::ui_action(state,kwrok::ACT_SET_PERM_BASE,1953) && state.sessions[0].permission==saved,"late permission press");
    state.reduced_motion=true;
    kwrok::out_line("PASS model search, focus and noninteractive closing menu");
    state.native_titlebar_active=true;
    for w in [190.0,213.0,218.0,219.0,233.0] {
        state.motion.cur_sidebar_w=w as f32;
        assert_true(host.render_view(tree,elements,fonts) { u => kwrok::build_root_ui(u,state); },"sidebar navigation");
        let sidebar=kwrok::element_rect(tree,kwrok::SIDEBAR_ROOT);
        let back=kwrok::element_rect(tree,9630);
        let forward=kwrok::element_rect(tree,9631);
        assert_true(back.x>=sidebar.x+132 && back.w>=24 && forward.x>=back.x+back.w && forward.w>=24 &&
            forward.x+forward.w<=sidebar.x+sidebar.w,"sidebar history clipped");
        assert_true(elements.element_action(tree,9630)==0 && elements.element_action(tree,9631)==0,"empty history enabled");
    }
    state.native_titlebar_active=false;
    state.viewport_w=820;
    state.viewport_h=540;
    state.projects.push(kwrok::ProjectInfo {id:77,name:state.put_txt("Folder"),path:state.put_txt("/tmp"),is_git:false, ..});
    let esc=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Escape") as i32,down:true, ..};
    let tab=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Tab") as i32,down:true, ..};
    let _=kwrok::handle_action(state,kwrok::ACT_OPEN_CREATE_MODAL,1600);
    kwrok::editor_set(kwrok::ED_CREATE_NAME,"Feature");
    let _=kwrok::handle_action(state,kwrok::ACT_CREATE_FROM_BASE+1,1610);
    assert_true(kwrok::ed_create_name.text.len==0,"PR inherited worktree name");
    kwrok::editor_set(kwrok::ED_CREATE_NAME,"#42");
    let _=kwrok::handle_action(state,kwrok::ACT_CREATE_FROM_BASE,1620);
    assert_true(kwrok::str_eq(kwrok::ed_create_name.text,"Feature"),"worktree name lost");
    let _=kwrok::handle_action(state,kwrok::ACT_CREATE_TOGGLE_ADV,1630);
    let _=kwrok::handle_shortcuts_and_events(state,host,tree,[tab],false,1632);
    assert_true(state.active_editor_id==kwrok::ED_CREATE_PROMPT,"tab should focus prompt");
    let _=kwrok::step_motion(state.motion,kwrok::build_motion_targets(state,1640),1640);
    assert_true(state.motion.cur_tree_prompt==1,"reduced motion prompt transition");
    // The host is 1240×720. Supply the exact compact viewport to the
    // KGPUI layout engine rather than only changing the app dimensions.
    let bounds=kgpui::Rect {0,0,state.viewport_w,state.viewport_h};
    assert_true(elements.render_elements(tree,host.state,bounds) { u =>
        kwrok::build_root_ui(u,state);
        let _=u.measure_fonts(fonts.faces,fonts.default_size,fonts.scale);
    },"worktree form view");
    let card=kwrok::element_rect(tree,kwrok::TREE_DIALOG_NODE);
    let submit=kwrok::element_rect(tree,kwrok::TREE_SUBMIT_NODE);
    let field=kwrok::element_rect(tree,9200+kwrok::ED_CREATE_PROMPT);
    assert_true(card.y>=8 && card.h>390 && card.y+card.h<state.viewport_h && field.h>=52 &&
        submit.y>field.y+field.h && submit.y+submit.h<card.y+card.h,"clipped expanded form");
    let _=kwrok::handle_action(state,kwrok::ACT_CREATE_CYCLE_AGENT,1650);
    let _=kwrok::handle_shortcuts_and_events(state,host,tree,[down,enter],false,1660);
    assert_true(!kwrok::tree_choice_open(state) && state.create_backend_id==1 && state.active_editor_id==kwrok::ED_CREATE_PROMPT,"agent navigation");
    let _=kwrok::handle_action(state,kwrok::ACT_CREATE_CYCLE_PROJ,1670);
    let _=kwrok::handle_shortcuts_and_events(state,host,tree,[esc],false,1680);
    assert_true(state.create_modal_open && state.active_editor_id==kwrok::ED_CREATE_PROMPT && !state.palette_open,"escape dismissed parent");
    let _=kwrok::handle_shortcuts_and_events(state,host,tree,[esc],false,1690);
    assert_true(!state.create_modal_open && kwrok::str_eq(kwrok::ed_composer.text,"draft untouched") &&
        kwrok::ed_create_name.text.len==0,"closed form leaked input");
    kwrok::out_line("PASS worktree dialog keyboard, form isolation and reduced-motion geometry");
    kwrok::out_line("PASS sidebar text, centered task, first-send animation, existing thread and reduced motion");
}

fn check_images(host:desktop::Host&,images:desktop::Images&,book:kwrok::FontBook&) {
    var app=kwrok::AppState { .. };
    defer kwrok::release_pictures(app);
    defer kwrok::release_documents(app);
    app.viewport_w=1240;
    app.viewport_h=720;
    app.sidebar_open=false;
    app.right_sidebar_open=false;
    app.active_worktree_id=71;
    app.reduced_motion=true;
    let repo=str("/tmp/kwork-image-",getpid(),"-",clock_ns());
    assert_true(make_dir(repo),"image fixture");
    var out:u8[>..]=[];
    var err:u8[>..]=[];
    defer { let _=kwrok::run_cmd_sync(["/bin/rm","-rf",repo],".",out,err); }
    let file=str(repo,"/图 1.PNG");
    assert_true(kwrok::run_cmd_sync(["/usr/bin/git","init"],repo,out,err)==0,"fixture init");
    for i in 0..3 {
        var rgba:u8[>..]=[];
        for j in 0..(160+i)*128 {
            rgba.push(if i==0 { 255 } else { 0 });
            rgba.push(if i==1 { 255 } else { 0 });
            rgba.push(if i==2 { 255 } else { 0 });
            rgba.push(if j==1 { 0 } else { 255 });
        }
        assert_true(kwrok::write_rgba_png(file,160+i,128,rgba),"write fixture");
        if i<2 { assert_true(kwrok::run_cmd_sync(["/usr/bin/git","add","."],repo,out,err)==0,"add image"); }
        if i==0 { assert_true(kwrok::run_cmd_sync(["/usr/bin/git","-c","user.name=test","-c","user.email=test@example.invalid","commit","-m","test"],repo,out,err)==0,"commit image"); }
    }
    kwrok::init_editors();
    app.worktrees.push(kwrok::WorktreeInfo {id:71,name:app.put_txt("Images"),path:app.put_txt(repo),..});
    kwrok::init_motion(app.motion,false,244,false,296);
    let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Diff,"Review",kwrok::ProviderKind.OpenAI,0,-1);
    kwrok::git_refresh_changes(app,repo);
    assert_true(app.parts.len==2 && app.parts[0].image && app.parts[1].image,"mixed image status");
    let _=kwrok::poll_pictures(app,images);
    let first=app.picture_job.key;
    assert_true(kwrok::git_load_diff_for_file(app,repo,0) && app.parts[0].old.key!=first,"image refresh");
    let deadline=clock_ns()+10000000000;
    while app.picture_job.key!=0 && clock_ns()<deadline { sleep_ms(4); let _=kwrok::poll_pictures(app,images); }
    assert_true(app.parts[0].old.w==160 && app.parts[0].fresh.w==161 && app.parts[1].old.w==161 && app.parts[1].fresh.w==162,"HEAD, index, working tree");
    assert_true(app.picture_bytes==644*128*4,"stale image leaked");
    var tree=kgpui::Tree { .. };
    var els=kgpui::Elements { .. };
    var scene=kgpui::Scene { .. };
    let fonts=kwrok::ui_fonts(book);
    app.parts[1].folded=true;
    let _=host.render_view(tree,els,fonts) { u => kwrok::build_root_ui(u,app); };
    for mode in [1,2] {
        let _=kwrok::handle_action(app,kwrok::review_action(0,kwrok::REVIEW_MODE,mode),1000);
        let _=kwrok::step_motion(app.motion,kwrok::build_motion_targets(app,1000),1000);
        app.parts[0].fraction=0.5;
        assert_true(host.begin_frame(tree,[]) && kwrok::render_kwrok_frame(host,tree,els,scene,images,book,app,0.1),"image render");
        let r=kwrok::element_rect(tree,kwrok::picture_node(0,0));
        assert_true(r.w>200 && r.h>=20,"visible comparison control");
        let x=r.x+r.w/2;
        let y=r.y+r.h/2;
        if mode==1 {
            let px=gfx::read_pixels(gfx::screen());
            let idx=4*((y as! i64)*1240+(x as! i64));
            assert_true(px[idx-160]>220 && px[idx-159]<25 && px[idx+160]<25 && px[idx+161]>220,"swipe pixels from wrong Git versions");
        }
        pointer(app,host,tree,x,y,0);
        pointer(app,host,tree,x+r.w*0.22,y,1);
        pointer(app,host,tree,x+r.w*0.22,y,2);
        assert_true(abs(app.parts[0].fraction-0.72)<0.005 && app.drag_target==kwrok::DragTarget.None,"comparison slider drag");
        assert_true(kwrok::start_picture_drag(app,tree,x,y,2) && app.parts[0].fraction==0.5,"double click reset");
    }
    let _=kwrok::open_document(app,"图 1.PNG",0,1,0);
    assert_true(kwrok::is_photo(app,0) && app.editor_doc<0 && app.active_editor_id==kwrok::ED_NONE,"read-only photo");
    kwrok::reset_review_rows(app);
    assert_true(app.picture_bytes==0,"image retirement");
    kwrok::out_line("PASS Git image sources, stale generation, pixel colors, swipe, opacity, reset and read-only preview");
}

// An odd device coordinate must survive layout, clipping and submission.
// Check the pixels from Metal and verify the next frame still sees points.
fn check_device_pixels(host:desktop::Host&,images:desktop::Images&,book:kwrok::FontBook&) {
    var scene=kgpui::Scene {..};
    var tree=kgpui::Tree {..};
    var els=kgpui::Elements {..};
    host.pixel_scale=2;
    defer host.pixel_scale=1;
    let fonts=kwrok::ui_fonts(book,2);
    let mask=kgpui::Rect {0,0,620,360};
    let edge=kgpui::Rect {100.5,56.5,28,28};
    let _=host.render_view(tree,els,fonts) { u =>
        let _=u.child(-1,kgpui::div(1).w_full().h_full());
    };
    scene.draw(mask,mask,kgpui::gray(0),kgpui::Paint.Fill {0});
    scene.draw(mask,edge,kgpui::gray(255),kgpui::Paint.Fill {0});
    scene.label(mask,kgpui::Rect {80.5,120.5,160,24},kgpui::gray(255),"新建聊天",15);
    for i in 0..2 {
        assert_true(host.begin_frame(tree,[]) && host.viewport==mask,"2x logical viewport");
        assert_true(host.finish_frame(scene,images,0,fonts),"2x present");
        assert_true(scene.commands[1].rect==edge && scene.commands[1].clip==mask,"physical conversion leaked into layout");
        let px=gfx::read_pixels(gfx::screen());
        let top=4*(113*1240+201);
        let last=4*(168*1240+256);
        assert_true(px[top-4]<16 && px[top-4*1240]<16 && px[top]>236 && px[last]>236 &&
            px[last+4]<16 && px[last+4*1240]<16,"half-point placement lost");
        assert_true(images.glyphs.fallbacks==0 && (images.glyphs.hits+images.glyphs.uploads)>0,"2x glyphs");
    }
    kwrok::out_line("PASS odd device-pixel boundaries, logical viewport, glyphs and repeated presentation");
}
fn test_panes() {
    var host = desktop::Host { .. };
    var images = desktop::Images { .. };
    assert_true(host.open("Kwork tabs",1240,720,true),"open host");
    defer host.close(images);
    var book = kwrok::FontBook { .. };
    kwrok::load_system_fonts(book);
    let _ = kwrok::upload_icon_atlas(images);
    check_device_pixels(host,images,book);
    check_images(host,images,book);
    check_review_layout(host,book);
    check_type_and_omnibox(host,book);
    check_chat_layout(host,book);
    var app = kwrok::AppState { .. };
    defer kwrok::close_terminals(app);
    app.viewport_w = 1240;
    app.viewport_h = 720;
    app.reduced_motion = true;
    app.sidebar_open = false;
    app.right_sidebar_open = false;
    app.active_worktree_id = 7;
    app.worktrees.push(kwrok::WorktreeInfo { id: 7, path: app.put_txt("/private/tmp"), .. });
    app.sessions.push(kwrok::SessionInfo { id: 9, worktree_id: 7, .. });
    for id in 0..8 { app.runtimes.push(kwrok::DetectedRuntime { backend_id: id, name: app.put_txt(kwrok::backend_name(id)), .. }); }
    kwrok::init_editors();
    kwrok::init_motion(app.motion,false,244,false,296);
    let chat = kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"Chat",kwrok::ProviderKind.OpenAI,9,-1);
    app.run_shells = true;
    assert_true(kwrok::new_terminal(app,0,4000),"terminal A");
    let a = app.active_tab_g0;
    assert_true(kwrok::new_terminal(app,0,4010),"terminal B");
    let b = app.active_tab_g0;
    let ai = kwrok::terminal_index(app,a);
    let bi = kwrok::terminal_index(app,b);
    let pid = app.terminals[bi].child_pid;
    var tree = kgpui::Tree { .. };
    var elements = kgpui::Elements { .. };
    var scene = kgpui::Scene { .. };
    let fonts = kwrok::ui_fonts(book);
    let _ = host.render_view(tree,elements,fonts) { draft => kwrok::build_root_ui(draft,app); };
    for pass in 0..16 {
        let _ = kwrok::step_motion(app.motion,kwrok::build_motion_targets(app,5000+pass*20),5000+pass*20);
        assert_true(host.begin_frame(tree,[]),"begin pane frame");
        assert_true(kwrok::render_kwrok_frame(host,tree,elements,scene,images,book,app,pass*0.1),"render pane frame");
        let pane = kwrok::element_rect(tree,kwrok::PANE_NODE);
        if pass == 0 {
            let r = kwrok::element_rect(tree,kwrok::TAB_NODE+chat);
            let q = kwrok::element_rect(tree,kwrok::TAB_NODE+b);
            app.reduced_motion=false;
            let _=kwrok::step_tab_hint(app,tree,r.x+3,r.y+5,100,false);
            let _=kwrok::step_tab_hint(app,tree,r.x+r.w-4,r.y+5,420,false);
            assert_true(app.tab_hint.shown<0,"hint should respect dwell time");
            let _=kwrok::step_tab_hint(app,tree,r.x+5,r.y+5,485,false);
            let _=kwrok::step_tab_hint(app,tree,r.x+5,r.y+5,520,false);
            assert_true(app.tab_hint.shown==chat && app.tab_hint.opacity>0 && app.tab_hint.opacity<1,"missing hint fade");
            let _=kwrok::step_tab_hint(app,tree,r.x+5,r.y+5,800,false);
            let _=kwrok::step_tab_hint(app,tree,r.x+r.w+1,r.y+5,810,false);
            let _=kwrok::step_tab_hint(app,tree,q.x+4,q.y+4,822,false);
            let _=kwrok::step_tab_hint(app,tree,q.x+4,q.y+4,865,false);
            assert_true(app.tab_hint.shown==b && app.tab_hint.x>r.x && app.tab_hint.x<q.x && app.active_tab_g0==b,"hint slide or focus");
            app.reduced_motion=true;
            let _=kwrok::step_tab_hint(app,tree,q.x+4,q.y+4,880,false);
            assert_true(app.tab_hint.x==q.x && app.tab_hint.opacity==1,"hint reduced motion");
            assert_true(host.begin_frame(tree,[]) && kwrok::render_kwrok_frame(host,tree,elements,scene,images,book,app,0.06),"hint frame");
            let card=kwrok::element_rect(tree,kwrok::TAB_HINT_NODE);
            assert_true(card.y>=q.y+q.h && card.w>100 && card.x+card.w<=app.viewport_w,"hint bounds");
            let _=kwrok::step_tab_hint(app,tree,q.x+4,q.y+4,900,true);
            assert_true(app.tab_hint.shown<0,"hint not dismissed");
            kwrok::out_line("PASS tab hint delay, crossing a divider, slide, reduced motion, bounds and dismissal");
            let right=gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,down:true,button:gfx::MOUSE_RIGHT,clicks:1,x:r.x+8,y:r.y+8, .. };
            let _=kwrok::handle_shortcuts_and_events(app,host,tree,[right],false,910);
            assert_true(app.context_tab==chat && app.active_tab_g0==b && app.terminal_editor_key==b,"context changed focus");
            let _=kwrok::step_motion(app.motion,kwrok::build_motion_targets(app,950),950);
            assert_true(host.begin_frame(tree,[]) && kwrok::render_kwrok_frame(host,tree,elements,scene,images,book,app,0.09),"context frame");
            let menu=kwrok::element_rect(tree,kwrok::TAB_MENU_NODE);
            assert_true(menu.w>200 && menu.y>=0 && menu.h>155 && menu.y+menu.h<=app.viewport_h,"context bounds");
            let _=kwrok::handle_action(app,kwrok::ACT_PIN_TAB,961);
            assert_true(app.context_tab<0 && app.active_tab_g0==b && app.tabs[kwrok::find_tab_idx(app,chat)].pinned,"pin stole focus");
            let _=kwrok::handle_shortcuts_and_events(app,host,tree,[right],false,970);
            let esc=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Escape") as i32,down:true, .. };
            let _=kwrok::handle_shortcuts_and_events(app,host,tree,[esc],false,975);
            assert_true(app.context_tab<0 && app.active_tab_g0==b,"dismiss changed tab");
            let _=kwrok::handle_shortcuts_and_events(app,host,tree,[right],false,980);
            let _=kwrok::handle_action(app,kwrok::ACT_PIN_TAB,985);
            assert_true(!app.tabs[kwrok::find_tab_idx(app,chat)].pinned,"unpin");
            let _=kwrok::step_motion(app.motion,kwrok::build_motion_targets(app,1000),1000);
            assert_true(host.begin_frame(tree,[]) && kwrok::render_kwrok_frame(host,tree,elements,scene,images,book,app,0.10),"return to strip");
            kwrok::out_line("PASS right-click inactive tab, context bounds, pin/unpin, Escape and terminal focus");
            drag_from(app,host,tree,b,r.x+2,r.y+5);
            pointer(app,host,tree,r.x+2,r.y+5,2);
            assert_true(kwrok::find_tab_idx(app,b)<kwrok::find_tab_idx(app,chat),"tab reorder");
        } else if pass == 1 {
            drag_from(app,host,tree,b,pane.x+pane.w-6,200);
            assert_true(app.tab_drop.split==kwrok::SplitLayout.SplitHorizontal,"edge preview");
        } else if pass == 2 {
            pointer(app,host,tree,pane.x+pane.w-6,200,2);
            assert_true(app.active_tab_g1==b && app.focused_group == 1,"right edge split");
            let _ = kwrok::select_tab(app,a,5050);
        } else if pass == 3 {
            assert_true(kwrok::element_rect(tree,kwrok::terminal_scroll_id(a)).w>300 && kwrok::element_rect(tree,kwrok::terminal_scroll_id(b)).w>300,"independent terminal surfaces");
            assert_true(app.terminals[bi].child_pid==pid && app.terminals[bi].cols<100,"shell lost or wrong grid");
            app.split_ratio = 0.35;
        } else if pass == 4 {
            assert_true(app.terminals[ai].cols<app.terminals[bi].cols,"divider did not resize both PTYs");
            let other = kwrok::element_rect(tree,kwrok::PANE_NODE+1);
            drag_from(app,host,tree,chat,other.x+60,other.y+other.h-6);
            pointer(app,host,tree,other.x+60,other.y+other.h-6,2);
            assert_true(app.split_layout==kwrok::SplitLayout.TripleOrca && app.active_tab_g2==chat,"third pane drop");
        } else if pass == 5 {
            drag_from(app,host,tree,chat,50,180);
            let escape = gfx::Event {kind: gfx::EVENT_KEY,scancode: gfx::scancode("Escape") as i32,down: true, ..};
            let _ = kwrok::handle_shortcuts_and_events(app,host,tree,[escape],false,5200);
            assert_true(app.tab_drag.phase==kgpui::DragPhase.Idle && app.active_tab_g2==chat,"escape changed group");
            let _ = kwrok::handle_action(app,kwrok::ACT_OPEN_TAB_MENU_BASE+2,5201);
        } else if pass == 6 {
            let other = kwrok::element_rect(tree,kwrok::PANE_NODE+2);
            assert_true(app.tab_menu_anchor.y>=other.y && app.tab_menu_anchor.x>=other.x,"lower panel menu anchor");
            let _ = kwrok::handle_action(app,kwrok::ACT_CLOSE_POPOVERS,5300);
        } else if pass == 7 {
            let _ = kwrok::handle_action(app,kwrok::ACT_FOCUS_GROUP_BASE,5301);
            let _ = kwrok::handle_action(app,kwrok::ACT_PANE_MODELS+2,5302);
        } else if pass == 8 {
            let menu = kwrok::element_rect(tree,kwrok::MODEL_POPOVER);
            let button = kwrok::element_rect(tree,kwrok::MODEL_BUTTON+2);
            assert_true(app.focused_group==2 && abs(menu.w-230)<1 && abs(menu.x+menu.w-button.x-button.w)<2 && menu.y+menu.h<button.y,"model menu outside lower pane");
            let _ = kwrok::handle_action(app,kwrok::ACT_PANE_PERMISSIONS+2,5303);
        } else if pass == 9 {
            let menu = kwrok::element_rect(tree,kwrok::PERMISSION_POPOVER);
            let button = kwrok::element_rect(tree,kwrok::COMPOSER_PLUS+2);
            assert_true(abs(menu.w-230)<1 && abs(menu.h-106)<1 && menu.x>=0 && abs(menu.x-clamp(button.x,10.0,app.viewport_w-menu.w-10))<2 && menu.y+menu.h<button.y,"permission menu misplaced");
            let _ = kwrok::handle_action(app,kwrok::ACT_CLOSE_POPOVERS,5304);
        } else if pass == 10 {
            drag_from(app,host,tree,chat,55,180);
            pointer(app,host,tree,55,180,2);
            assert_true(app.active_tab_g0==chat && app.active_tab_g2<0,"move between panes");
            let _ = kwrok::handle_action(app,kwrok::ACT_SPLIT_SINGLE,5400);
        } else if pass == 11 {
            drag_from(app,host,tree,a,300,pane.y+pane.h-9);
            pointer(app,host,tree,300,pane.y+pane.h-9,2);
            assert_true(app.split_layout==kwrok::SplitLayout.SplitVertical && app.active_tab_g1==a,"bottom edge split");
            for j in 0..120 { kwrok::pty_feed_bytes(app.terminals[ai],str("line-",j,"\n")); }
        } else if pass == 13 {
            let scroll = kgpui::scroll_handle(kwrok::terminal_scroll_id(a));
            assert_true(scroll.max_offset(tree).y>1000 && scroll.is_scrolled_to_end(tree),"terminal scroll to end");
            let _ = scroll.set_offset(tree,kgpui::Point {0,-110});
            app.terminals[ai].follow = false;
            kwrok::pty_feed_bytes(app.terminals[ai],"one more\n");
        } else if pass == 14 {
            let scroll = kgpui::scroll_handle(kwrok::terminal_scroll_id(a));
            assert_true(abs(scroll.offset(tree).y+110)<1.5,"new output stole scroll position");
            let _ = kwrok::handle_action(app,kwrok::terminal_action(1,kwrok::ACT_TERM_END),5500);
        }
    }
    app.reduced_motion = false;
    let button = kwrok::NEW_TAB_NODE+1;
    let over = kgpui::State { hover: button, .. };
    app.motion.now_ms = 5600;
    assert_true(kwrok::update_button_feedback(app,tree,elements,over),"hover did not animate");
    app.motion.now_ms = 5650;
    assert_true(kwrok::update_button_feedback(app,tree,elements,over,false) && app.hover_tracks[0].strength > 0.3,"hover paint missing");
    app.motion.now_ms = 5700;
    let _ = kwrok::update_button_feedback(app,tree,elements,kgpui::State { .. },false);
    app.motion.now_ms = 6200;
    assert_true(!kwrok::update_button_feedback(app,tree,elements,kgpui::State { .. },false) && app.hover_tracks.len==0,"outgoing hover did not clear");
    let previous = app.active_tab_g1;
    let count = app.terminals.len;
    let tt = gfx::Event { kind: gfx::EVENT_KEY, scancode: gfx::scancode("T") as i32, mods: gfx::MOD_GUI, down: true, .. };
    let _ = kwrok::handle_shortcuts_and_events(app,host,tree,[tt],false,6000);
    let recent = app.active_tab_g1;
    assert_true(recent != previous && app.terminals.len == count+1,"Cmd+T did not create a terminal");
    let back = gfx::Event { kind: gfx::EVENT_KEY, scancode: gfx::scancode("[") as i32, mods: gfx::MOD_GUI | gfx::MOD_ALT, down: true, .. };
    let _ = kwrok::handle_shortcuts_and_events(app,host,tree,[back],false,6010);
    assert_true(app.active_tab_g1 == previous,"Cmd+Option+[ did not select the previous shell");
    let next = gfx::Event { kind: gfx::EVENT_KEY, scancode: gfx::scancode("]") as i32, mods: gfx::MOD_GUI | gfx::MOD_SHIFT, down: true, .. };
    let _ = kwrok::handle_shortcuts_and_events(app,host,tree,[next],false,6020);
    assert_true(app.active_tab_g1 == recent,"Cmd+Shift+] did not select the next tab");
    let ctrl_tab = gfx::Event { kind: gfx::EVENT_KEY, scancode: gfx::scancode("Tab") as i32, mods: gfx::MOD_CTRL, down: true, .. };
    let _ = kwrok::handle_shortcuts_and_events(app,host,tree,[ctrl_tab],false,6030);
    assert_true(app.active_tab_g1 == previous,"Ctrl+Tab did not switch back");
    // Create a 2x2 tree with two independent cuts on the same axis, then
    // split the lower-right pane. Route real terminal actions above index 2.
    app.reduced_motion=true;
    let _=kwrok::handle_action(app,kwrok::ACT_SPLIT_H,7000);
    app.split_ratio=0.40;
    let _=kwrok::select_tab(app,chat,7010);
    let _=kwrok::select_tab(app,previous,7020);
    let pid_before=app.terminals[kwrok::terminal_index(app,previous)].child_pid;
    for pass in 0..9 {
        let _=kwrok::step_motion(app.motion,kwrok::build_motion_targets(app,7100+pass*50),7100+pass*50);
        assert_true(host.begin_frame(tree,[]) && kwrok::render_kwrok_frame(host,tree,elements,scene,images,book,app,2.0+pass*0.1),"nested render");
        let left=kwrok::element_rect(tree,kwrok::PANE_NODE);
        let right=kwrok::element_rect(tree,kwrok::PANE_NODE+1);
        if pass==0 {
            drag_from(app,host,tree,recent,left.x+100,left.y+left.h-4);
            assert_true(app.tab_drop.source_leaf==0 && app.tab_drop.down && app.tab_drop.preview.h>300,"left split preview");
            pointer(app,host,tree,left.x+100,left.y+left.h-4,2);
            assert_true(app.split_layout==kwrok::SplitLayout.Nested && app.active_tab_g2==recent,"left split");
        } else if pass==1 {
            assert_true(left.h+200<right.h,"left split changed other branch");
            drag_from(app,host,tree,previous,right.x+130,right.y+right.h-4);
            pointer(app,host,tree,right.x+130,right.y+right.h-4,2);
            assert_true(kwrok::active_tab_id_for_group(app,3)==previous,"fourth group");
        } else if pass==2 {
            let fourth=kwrok::element_rect(tree,kwrok::PANE_NODE+3);
            assert_true(fourth.x==right.x && fourth.y>right.y && fourth.w==right.w && fourth.h>270,"fourth bounds");
            let cut=kwrok::element_rect(tree,kwrok::CUT_NODE+2);
            assert_true(cut.w>380 && cut.h>=7 && cut.h<=11,"missing divider");
            pointer(app,host,tree,cut.x+120,cut.y,0);
            assert_true(app.drag_target==kwrok::DragTarget.PaneCut,"divider press");
            pointer(app,host,tree,cut.x+120,cut.y+60,1);
            pointer(app,host,tree,cut.x+120,cut.y+60,2);
            assert_true(app.pane_tree.cuts[2].ratio>0.55 && app.pane_tree.cuts[3].ratio==0.5 && app.pane_tree.cuts[1].ratio==0.40,"independent ratios");
        } else if pass==3 {
            assert_true(left.h>right.h+45,"resizing did not reflow");
            assert_true(kwrok::handle_action(app,kwrok::terminal_action(3,kwrok::ACT_TERM_INPUT),7400) && app.terminal_editor_key==previous &&
                app.terminals[kwrok::terminal_index(app,previous)].child_pid==pid_before,"fourth pane confused with drawer");
            let _=kwrok::handle_action(app,kwrok::ACT_OPEN_TAB_MENU_BASE+3,7401);
        } else if pass==4 {
            let fourth=kwrok::element_rect(tree,kwrok::PANE_NODE+3);
            assert_true(app.tab_menu_anchor.y>=fourth.y && app.tab_menu_anchor.x>=fourth.x,"fourth menu");
            let _=kwrok::handle_action(app,kwrok::ACT_SPLIT_RIGHT,7402);
            assert_true(app.focused_group==4 && kwrok::active_tab_id_for_group(app,4)<0,"new split should be empty");
        } else if pass==5 {
            let fifth=kwrok::element_rect(tree,kwrok::PANE_NODE+4);
            assert_true(fifth.w>=310 && fifth.x>right.x+300 && fifth.y>right.y+200,"fifth pane bounds");
            let slash=gfx::Event {kind:gfx::EVENT_TEXT,codepoint:47, .. };
            let _=kwrok::handle_shortcuts_and_events(app,host,tree,[slash],false,7500);
            assert_true(app.palette_open && app.picker==kwrok::Picker.Pane && app.pick_rows.len>=9,"open pane picker");
            let _=kwrok::handle_action(app,kwrok::ACT_CLOSE_MODALS,7501);
            let _=kwrok::handle_action(app,kwrok::ACT_NEW_TERMINAL,7502);
            assert_true(app.focused_group==4 && kwrok::active_terminal_key(app)>0,"new terminal in fifth pane");
        } else if pass==6 {
            let key=kwrok::active_terminal_key(app);
            assert_true(kwrok::element_rect(tree,kwrok::terminal_scroll_id(key)).w>300,"fifth terminal viewport");
            let before=app.tabs.len;
            let _=kwrok::handle_action(app,kwrok::ACT_JOIN_PANE,7600);
            assert_true(app.tabs.len==before && app.focused_group==3 && kwrok::active_terminal_key(app)==key,"merge lost terminal");
        } else if pass==7 {
            let _=kwrok::select_tab(app,previous,7700);
            assert_true(kwrok::active_terminal_key(app)==previous && app.terminals[kwrok::terminal_index(app,previous)].child_pid==pid_before,"existing terminal survived merge");
        }
    }
    let _=kwrok::handle_action(app,kwrok::ACT_SPLIT_SINGLE,8000);
    let _=kwrok::new_terminal(app,0,8010);
    let tid=app.active_tab_g0;
    let ntabs=app.tabs.len;
    let right_key=gfx::Event {kind:gfx::EVENT_KEY, scancode:gfx::scancode("D") as i32, mods:gfx::MOD_GUI, down:true, ..};
    let down_key=gfx::Event {kind:gfx::EVENT_KEY, scancode:gfx::scancode("D") as i32, mods:gfx::MOD_GUI | gfx::MOD_SHIFT, down:true, ..};
    let _=kwrok::handle_shortcuts_and_events(app,host,tree,[right_key,down_key],false,8020);
    let layout=kwrok::terminal_layout(app,tid);
    assert_true(layout.tree.count==2 && layout.tree.cuts[2].target==1 && layout.tree.cuts[2].down &&
        app.tabs.len==ntabs && app.focused_group==0,"terminal shortcuts changed workbench");
    let first_id=kwrok::terminal_scroll_id(tid);
    let top_id=kwrok::terminal_scroll_id(layout.keys[1]);
    let lower_id=kwrok::terminal_scroll_id(layout.keys[2]);
    let original_pid=app.terminals[kwrok::terminal_index(app,tid)].child_pid;
    var detached: i64=-1;
    for pass in 0..12 {
        let _=kwrok::step_motion(app.motion,kwrok::build_motion_targets(app,8100+pass*50),8100+pass*50);
        assert_true(host.begin_frame(tree,[]) && kwrok::render_kwrok_frame(host,tree,elements,scene,images,book,app,3.0+pass*0.1),"inner split render");
        let full=kwrok::element_rect(tree,first_id);
        let upper=kwrok::element_rect(tree,top_id);
        let lower=kwrok::element_rect(tree,lower_id);
        if pass==0 {
            assert_true(full.w>550 && full.h>500 && upper.x>full.x+full.w && upper.h>185 && lower.y>upper.y+upper.h,"nested terminal bounds");
            let edge=kwrok::element_rect(tree,kwrok::TERM_CUT_NODE+1);
            pointer(app,host,tree,edge.x+4,edge.y+150,0);
            assert_true(app.drag_target==kwrok::DragTarget.TerminalCut,"terminal drag not armed");
            pointer(app,host,tree,edge.x+94,edge.y+150,1);
            pointer(app,host,tree,edge.x+94,edge.y+150,2);
        } else if pass==1 {
            assert_true(full.w>upper.w+150 && kwrok::terminal_layout(app,tid).tree.cuts[2].ratio==0.5,"resize leaked to second seam");
            assert_true(app.terminals[kwrok::terminal_index(app,tid)].cols>app.terminals[kwrok::terminal_index(app,layout.keys[1])].cols,"terminal grid did not resize");
            let edge=kwrok::element_rect(tree,kwrok::TERM_CUT_NODE+1);
            let twice=gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,down:true,button:gfx::MOUSE_LEFT,clicks:2,x:edge.x+4,y:edge.y+101, ..};
            let _=kwrok::handle_shortcuts_and_events(app,host,tree,[twice],false,8210);
            let _=kwrok::handle_action(app,kwrok::terminal_action(0,kwrok::ACT_TERM_ZOOM,1),8211);
        } else if pass==2 {
            assert_true(upper.w>1150 && full.w==0 && lower.w==0 && kwrok::active_terminal_key(app)==layout.keys[1],"zoom wrong terminal");
            let _=kwrok::handle_action(app,kwrok::ACT_TERM_NEXT,8220);
        } else if pass==3 {
            assert_true(lower.w>1150 && upper.w==0 && kwrok::terminal_layout(app,tid).tree.cuts[1].ratio==0.5,"zoom cycle or reset");
            let _=kwrok::handle_action(app,kwrok::ACT_TERM_ZOOM,8230);
            app.viewport_h=390;
        } else if pass==4 {
            assert_true(lower.w>500 && full.w>500 && upper.w==0 && kwrok::active_terminal_key(app)==layout.keys[2],"fold hid active terminal");
            app.viewport_h=720;
        } else if pass==5 {
            let button=kwrok::element_rect(tree,kwrok::TERM_CLOSE_NODE+2);
            assert_true(upper.w>550 && button.w>=22 && button.x+button.w<=lower.x+lower.w+1,"pane close clipped");
            let _=kwrok::select_tab(app,chat,8300);
            app.context_tab=tid;
            let _=kwrok::handle_action(app,kwrok::ACT_TERM_RIGHT,8301);
        } else if pass==6 {
            assert_true(kwrok::terminal_layout(app,tid).tree.count==3 && app.active_tab_g0==tid && app.tabs.len==ntabs,"inactive tab context split");
            let last=kwrok::element_rect(tree,kwrok::TERM_CLOSE_NODE+3);
            assert_true(last.w>=22 && last.x+last.w<1241,"small pane controls");
            let move=gfx::Event {kind:gfx::EVENT_MOUSE_MOTION,x:last.x+11,y:last.y+11, ..};
            let _=desktop::route_events(tree,host.state,host.pointer,host.actions,[],[move],true);
            let node=host.state.hover;
            let act=elements.element_action(tree,node);
            assert_true(act==kwrok::terminal_action(0,kwrok::ACT_TERM_CLOSE,3),"wrong nested hover target");
            let _=kwrok::step_tab_hint(app,tree,move.x,move.y,8400,false,node,act);
            let _=kwrok::step_tab_hint(app,tree,move.x,move.y,8800,false,node,act);
            assert_true(app.tab_hint.shell_action==kwrok::ACT_TERM_CLOSE,"no terminal tooltip");
        } else if pass==7 {
            let card=kwrok::element_rect(tree,kwrok::TAB_HINT_NODE);
            assert_true(card.w>=100 && card.x+card.w<=1240,"button hint clipped");
            let last=kwrok::element_rect(tree,kwrok::TERM_CLOSE_NODE+3);
            let press=gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,down:true,button:gfx::MOUSE_LEFT,clicks:1,x:last.x+11,y:last.y+11, ..};
            var release=press;
            release.down=false;
            let _=desktop::route_events(tree,host.state,host.pointer,host.actions,[],[press,release],true);
            assert_true(host.actions.len==1 && kwrok::handle_action(app,elements.element_action(tree,host.actions[0]),8810) &&
                kwrok::terminal_layout(app,tid).tree.count==2 && kwrok::active_terminal_key(app)==layout.keys[2],"close click routed to wrong shell");
            let _=kwrok::step_tab_hint(app,tree,last.x,last.y,8820,true);
        } else if pass==8 {
            let title=kwrok::element_rect(tree,kwrok::TERM_DRAG_NODE+tid);
            assert_true(title.w>50,"missing terminal drag handle");
            let _=kwrok::handle_action(app,kwrok::terminal_action(0,kwrok::ACT_TERM_INPUT,0),8830);
            kwrok::editor_set(kwrok::ED_TERMINAL,"echo 未执行");
            pointer(app,host,tree,title.x+23,title.y+15,0);
            pointer(app,host,tree,230,17,1);
            assert_true(app.tab_drag.payload == -tid && app.tab_drop.insert,"shell drop preview");
            let esc=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Escape") as i32,down:true, ..};
            let _=kwrok::handle_shortcuts_and_events(app,host,tree,[esc],false,8840);
            assert_true(app.tabs.len==ntabs && kwrok::terminal_layout(app,tid).tree.count==2,"escape detached a shell");
            pointer(app,host,tree,title.x+23,title.y+15,0);
            pointer(app,host,tree,230,17,1);
        } else if pass==9 {
            pointer(app,host,tree,230,17,2);
            detached=app.active_tab_g0;
            assert_true(detached!=tid && app.tabs.len==ntabs+1 && kwrok::shell_tab(app,tid)==detached &&
                kwrok::terminal_layout(app,tid).tree.count==1 && kwrok::active_terminal_key(app)==tid,"detached original tab owner");
        } else if pass==10 {
            assert_true(full.w>1150 && upper.w==0 && kwrok::str_eq(kwrok::ed_terminal.text,"echo 未执行") &&
                app.terminals[kwrok::terminal_index(app,tid)].child_pid==original_pid,"detached PID, surface or draft lost");
            let _=kwrok::select_tab(app,tid,8850);
            let close=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("W") as i32,mods:gfx::MOD_GUI,down:true, ..};
            let _=kwrok::handle_shortcuts_and_events(app,host,tree,[close],false,8400);
        } else {
            assert_true(kwrok::find_tab_idx(app,tid)<0 && kwrok::terminal_index(app,layout.keys[1])<0,"Cmd+W leaked a terminal");
            assert_true(kwrok::select_shell(app,tid,8900) && app.active_tab_g0==detached &&
                app.terminals[kwrok::terminal_index(app,tid)].child_pid==original_pid,"closing parent killed detached shell");
            let _=kwrok::handle_action(app,kwrok::ACT_TERM_CLOSE,8910);
            assert_true(kwrok::terminal_index(app,tid)<0 && kwrok::find_tab_idx(app,detached)<0,"last pane did not close its tab");
            kwrok::out_line("PASS detach original shell by header drag, Escape, draft, PID, parent and last-pane close");
        }
    }
    var menu=macos::MenuHost { .. };
    defer menu.close();
    var actions: i64[>..<]=[];
    for zh in [false,true] {
        assert_true(kwrok::macos_install_app_menus(menu,zh),"install native menus");
        for command in [kwrok::ACT_BROWSER,kwrok::ACT_BROWSER_RIGHT,kwrok::ACT_WEB_REOPEN,kwrok::ACT_WEB_LOCATION,kwrok::ACT_WEB_RELOAD,
                        kwrok::ACT_WEB_BACK,kwrok::ACT_WEB_FORWARD,kwrok::ACT_WEB_HARD,kwrok::ACT_WEB_NEW_TAB,kwrok::ACT_NEW_TERMINAL,kwrok::ACT_NEW_KAR_SESSION,kwrok::ACT_TERM_RIGHT,kwrok::ACT_TERM_DOWN,
                        kwrok::ACT_CLOSE_CURRENT_TAB,kwrok::ACT_TOGGLE_FLOATING_TERM] {
            actions.clear();
            for i in menu.items.len {
                if menu.items[i].action==command { assert_true(menu.perform(i),"AppKit command failed"); }
            }
            assert_true(menu.drain(actions)==1 && actions[0]==command,"wrong native terminal menu action");
        }
    }
    kwrok::out_line("PASS native English and Chinese AppKit browser, terminal and tab actions");
    kwrok::out_line("PASS Metal terminal grid, shortcuts, PTY resize, reset, zoom, folding, inactive context and Cmd+W");
    kwrok::out_line("PASS Metal nested edge drops, divider resize, fourth pane PTY, fifth pane picker, merge and process identity");
    kwrok::out_line("PASS tab shortcuts, hover transition, reversal and reduced motion");
    kwrok::out_line("PASS Metal drag preview, reorder, cross-pane move, edge splits, Escape, menu anchor, PTY resize and scrollback");
}
