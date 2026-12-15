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
    kwrok::init_motion(m, true, 260.0, true, 540.0);
    var t = kwrok::MotionTargets {
        sidebar_open: false, sidebar_target: 260.0, sidebar_dragging: false,
        right_open: true, right_target: 540.0, right_dragging: false,
        split_target: 0.54, split_dragging: false, right_split_target: 0.50,
        create_modal_open: true, palette_open: false,
        perm_open: true, model_open: true,
        floating_open: false, toast_open: false, reduced_motion: false,
        composer_focused: true, composer_has_text: true,
        create_from_index: 2.0, customize_tab_index: 4.0,
        dark_mode: false, zh_locale: true, create_more: true,
        customize_mcps_mask: 0x05, customize_hooks_mask: 0x01,
        view_key: 17,
    };
    let _ = kwrok::step_motion(m, t, 16);
    t.tree_prompt=true;
    t.tree_picker=true;
    let _=kwrok::step_motion(m,t,20);
    let active0 = kwrok::step_motion(m, t, 80);
    assert_true(active0 && m.cur_sidebar_w < 255.0 && m.cur_create_modal > 0.05 && m.cur_perm_pop > 0.05 && m.cur_model_pop > 0.05, "spring did not start animating");
    assert_true(m.cur_tree_prompt>0 && m.cur_tree_prompt<1 && m.cur_tree_picker>0 && m.cur_tree_picker<1,"worktree picker and message did not animate");
    assert_true(m.cur_customize_tab_pos > 0.2 && m.cur_customize_tab_pos < 4.0,"customize tab indicator did not animate");
    assert_true(m.cur_create_from_pos > 0.05 && m.cur_composer_ready > 0.05 && m.preferences[0].thumb < 0.95, "Grok Build micro-interaction springs did not start animating");
    // Settle by 1200ms -> must report active == false (0% idle CPU!)
    let active_done = kwrok::step_motion(m, t, 1200);
    assert_true(!active_done && m.cur_sidebar_w < 0.5 && m.cur_create_modal > 0.99 && m.cur_perm_pop > 0.99 && m.cur_model_pop > 0.99, "spring did not settle to idle");
    assert_true(abs(m.cur_customize_tab_pos - 4.0) < 0.02 && abs(m.cur_create_from_pos - 2.0) < 0.02 && m.cur_composer_ready > 0.98 && m.preferences[0].thumb < 0.02 && m.cur_view_fade > 0.98, "Grok Build micro-interaction springs did not settle cleanly");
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
    t.sidebar_open = true;
    t.customize_tab_index = 0.0;
    t.reduced_motion = true;
    let active_red = kwrok::step_motion(m, t, 1216);
    assert_true(m.cur_tree_prompt==1 && m.cur_tree_picker==0,"worktree reduced motion");
    assert_true(m.cur_customize_tab_pos == 0.0,"reduced motion must snap customize tab indicator");
    assert_true(!active_red && abs(m.cur_sidebar_w - 260.0) < 0.5, "reduced_motion must snap immediately");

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
    assert_true(kwrok::button_sample(hover,false,65,false) && hover.strength<middle && hover.strength>0,"pointer exit did not fade");
    assert_true(!kwrok::button_sample(hover,false,145,false) && hover.strength==0,"hover did not settle in 100 ms");
    assert_true(kwrok::button_sample(hover,true,160,false) && kwrok::button_sample(hover,true,210,false) &&
        abs(hover.strength-kwrok::cubic_progress(0.5,0.165,0.84,0.44,1))<0.001 &&
        !kwrok::button_sample(hover,true,260,false) && hover.strength==1,"hover curve and endpoint");
    assert_true(!kwrok::button_sample(hover,true,760,true) && hover.strength==1,"reduced motion hover");

    // 2. Responsive layout invariants including widths below 680px.
    var app = kwrok::AppState { .. };
    app.native_titlebar_active = true;
    app.split_layout = kwrok::SplitLayout.SplitHorizontal;
    app.apps_panel_open = true;
    app.apps_panel_width = 480.0;
    kwrok::init_motion(app.motion, true, 260.0, true, 480.0);

    let widths = [365.0, 535.0, 679.0, 759.0, 760.0, 790.0, 792.0, 820.0, 960.0, 1100.0, 1440.0, 1920.0];
    for w in widths {
        app.viewport_w = w as f32;
        let eff = kwrok::compute_effective_layout(app);
        assert_true(eff.center_w<=w,"pane wider than window");
        assert_true(eff.center_w >= 320.0, "center width dropped below 320px");
        assert_true(eff.traffic_in_sidebar != eff.traffic_in_center, "traffic light inset must live in exactly one header");
        let seams:f32=(if eff.left_w>0 { 1.0 } else { 0.0 })+(if eff.right_w>0 { 1.0 } else { 0.0 });
        assert_true(abs(eff.left_w+eff.center_w+eff.right_w+seams-w)<0.5,"panels overflowed the available width");
        if w < 760.0 { assert_true(eff.right_w == 0.0, "Apps shown without its header control"); }
        else { assert_true(eff.right_w >= 220.0, "Apps collapsed despite room for a 320pt chat"); }
        if w==760.0 || w==790.0 { assert_true(eff.right_w==220.0,"Apps squeezed below the compact minimum"); }
        if eff.split == kwrok::SplitLayout.SplitHorizontal { assert_true(eff.center_w >= 720.0, "SplitHorizontal allowed on narrow center"); }
    }

    app.split_layout = kwrok::SplitLayout.SplitVertical;
    app.viewport_w = 700;
    app.viewport_h = 690;
    assert_true(kwrok::compute_effective_layout(app).split == kwrok::SplitLayout.SplitVertical,"narrow stacked layout");
    app.viewport_h = 470;
    assert_true(kwrok::compute_effective_layout(app).split == kwrok::SplitLayout.Single,"short viewport");
    test_panes();
    // 3. Headless Metal GPU multi-resolution rendering verification (840x560, 1920x1080)
    assert_true(kwrok::run_headless_smoke() == 0, "headless Metal smoke failed");
    assert_true(kwrok::run_headless_screenshot("build_dark", "/tmp/kwrok_gpu_840.png", 840, 560) == 0, "840x560 render failed");
    assert_true(kwrok::run_headless_screenshot("apps_terminal", "/tmp/kwrok_gpu_1920.png", 1920, 1080) == 0, "1920x1080 render failed");
    let _ = delete_file("/tmp/kwrok_gpu_840.png");
    let _ = delete_file("/tmp/kwrok_gpu_1920.png");

    kwrok::out_line("PASS motion_ui_gpu_test: KGPUI springs + responsive breakpoints + multi-res Metal GPU readback!");
}

fn pointer(app: kwrok::AppState&, host: desktop::Host&, tree: kgpui::Tree&, x: f32, y: f32, step: i64) {
    let e = gfx::Event { kind: if step == 1 { gfx::EVENT_MOUSE_MOTION } else { gfx::EVENT_MOUSE_BUTTON },
        down: step == 0,button: gfx::MOUSE_LEFT,clicks: 1,x: x,y: y, .. };
    let _ = kwrok::handle_shortcuts_and_events(app,host,tree,[e],false,8000);
}

fn check_review_layout(host:desktop::Host&,book:kwrok::FontBook&) {
    var app=kwrok::AppState { .. };
    app.viewport_w=1240;
    app.viewport_h=720;
    app.sidebar_open=false;
    app.apps_panel_open=true;
    app.apps_panel_width=1240;
    app.apps_fullscreen=true;
    app.apps_changes_list_open=false;
    app.apps_tab=kwrok::AppsTab.Changes;
    app.apps_open_mask=2;
    app.active_worktree_id=70;
    app.reduced_motion=true;
    app.worktrees.push(kwrok::WorktreeInfo {id:70,name:app.put_txt("Test"), ..});
    kwrok::init_editors();
    kwrok::init_motion(app.motion,false,260,true,1240);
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
    kwrok::init_motion(state.motion,true,260,false,540);
    var tree=kgpui::Tree { .. };
    var elements=kgpui::Elements { .. };
    let fonts=kwrok::ui_fonts(book);
    assert_true(kwrok::handle_action(state,kwrok::ACT_OPEN_PALETTE,100),"open command palette");
    assert_true(state.palette_open && state.palette_tab==0,"palette initial tab");
    assert_true(kwrok::handle_action(state,kwrok::ACT_PALETTE_TAB_BASE+1,105) && state.palette_tab==1,"palette chats tab");
    assert_true(kwrok::handle_action(state,kwrok::ACT_PALETTE_TAB_BASE+2,108) && state.palette_tab==2,"palette files tab");
    let _=kwrok::handle_action(state,kwrok::ACT_PALETTE_TAB_BASE,110);
    let _=kwrok::step_motion(state.motion,kwrok::build_motion_targets(state,120),120);
    assert_true(host.render_view(tree,elements,fonts) { u => kwrok::build_root_ui(u,state); },"palette layout");
    let card=kwrok::element_rect(tree,9320);
    assert_true(card.w>=400 && card.y>=0 && card.y+card.h<=720,"palette clipped");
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
    assert_true(!state.palette_open,"escape from palette");
    let apps_key=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("B") as i32,mods:gfx::MOD_GUI | gfx::MOD_ALT,down:true, ..};
    let _=kwrok::handle_shortcuts_and_events(state,host,tree,[apps_key],false,150);
    assert_true(state.apps_panel_open,"Cmd+Option+B did not open Right Apps Panel");
    kwrok::out_line("PASS mixed weights, 3-tab palette bounds, horizontal scroll, escape and Cmd+Option+B Apps toggle");
}

fn check_worktree_agents(host:desktop::Host&,book:kwrok::FontBook&,state:kwrok::AppState&,tree:kgpui::Tree&,elements:kgpui::Elements&) {
    let bounds=kgpui::Rect {0,0,state.viewport_w,state.viewport_h};
    let fonts=kwrok::ui_fonts(book);
    let down=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Down") as i32,down:true, ..};
    let enter=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Return") as i32,down:true, ..};
    assert_true(kwrok::tree_agent_label(state)=="选择智能体","unconfigured default shown as an agent");
    let _=kwrok::handle_action(state,kwrok::ACT_CREATE_CYCLE_AGENT,1650);
    let openai=state.tree_agent_base+1;
    let codex=state.tree_agent_base+7;
    assert_true(state.pick_rows.len==2 && state.pick_rows[0].action==1 && state.pick_rows[1].action==7 &&
        kwrok::picker_text(state,state.pick_rows[0].label)=="GPT-4.1" &&
        kwrok::picker_text(state,state.pick_rows[1].label)=="GPT-5.2 Codex","agent filter or display names");
    let _=kwrok::step_motion(state.motion,kwrok::build_motion_targets(state,1651),1651);
    assert_true(elements.render_elements(tree,host.state,bounds) { u =>
        kwrok::build_root_ui(u,state);
        let _=u.measure_fonts(fonts.faces,fonts.default_size,fonts.scale);
    },"agent picker layout");
    var highlights=0;
    for rec in elements.records {
        let el=rec.element;
        if el.action!=openai && el.action!=codex { continue; }
        assert_true(el.aria.selected==0 && !el.has_hover,"unconfigured agent checked or two highlight sources");
        if el.background.first.alpha>0 { highlights++; }
    }
    let second=kwrok::element_rect(tree,kwrok::TREE_ITEM_NODE+codex);
    assert_true(highlights==1 && second.h>40 && kwrok::element_rect(tree,kwrok::TREE_CHOICE_NODE).h<=89,"oversized agent picker");
    let move=gfx::Event {kind:gfx::EVENT_MOUSE_MOTION,x:second.x+8,y:second.y+12, ..};
    let _=kwrok::tree_dialog_events(state,tree,[move],1652);
    assert_true(state.palette_selected==1,"pointer did not move the agent highlight");
    let _=kwrok::tree_dialog_events(state,tree,[down,move],1653);
    assert_true(state.palette_selected==0,"stationary pointer overrode keyboard navigation");
    for i in 0..3 {
        let q=if i==0 { "gpt-5.2-codex" } else if i==1 { "GPT-5.2 Codex" } else { "Codex CLI" };
        kwrok::editor_set(kwrok::ED_SEARCH,q);
        kwrok::tree_refresh_rows(state);
        assert_true(state.pick_rows.len==1 && state.pick_rows[0].action==7 &&
            !kwrok::ui_action(state,state.tree_agent_base+1,1654) && !kwrok::ui_action(state,codex,1654),
            "agent ID, label, provider search or stale click");
    }
    state.provider_cfg.models[7]=kwrok::arena_empty();
    assert_true(!kwrok::ui_action(state,state.tree_agent_base+7,1655) && kwrok::tree_choice_open(state),"stale unconfigured agent click");
    state.runtimes[1].available=false;
    let _=kwrok::handle_action(state,kwrok::TREE_CLEAR,1656);
    assert_true(state.pick_rows.len==0 && !kwrok::tree_choose(state,0),"detected CLI without a model offered");
    assert_true(elements.render_elements(tree,host.state,bounds) { u =>
        kwrok::build_root_ui(u,state);
        let _=u.measure_fonts(fonts.faces,fonts.default_size,fonts.scale);
    },"empty agent picker layout");
    var settings=false;
    for rec in elements.records { if rec.element.action==kwrok::TREE_SETTINGS { settings=true; } }
    assert_true(settings && kwrok::element_rect(tree,kwrok::TREE_CHOICE_NODE).h<=45,"empty picker lost settings or kept blank rows");
    let _=kwrok::handle_action(state,kwrok::TREE_BACK,1657);
    state.projects[0].is_git=true;
    var branch:u8[>..]=[];
    var path:u8[>..]=[];
    assert_true(kwrok::tree_preview(state,branch,path).len==0,"local creation required a model");
    kwrok::editor_set(kwrok::ED_CREATE_PROMPT,"Keep my initial message");
    branch.clear(); path.clear();
    assert_true(kwrok::str_contains_ci(kwrok::tree_preview(state,branch,path),"智能体"),"unconfigured initial send allowed");
    let _=kwrok::handle_action(state,kwrok::ACT_CREATE_CYCLE_AGENT,1658);
    assert_true(kwrok::ui_action(state,kwrok::TREE_SETTINGS,1659) && state.top_view==kwrok::TopView.Settings &&
        state.settings_section==kwrok::SettingsSection.Providers,"missing provider settings");
    state.runtimes[1].available=true;
    assert_true(kwrok::handle_action(state,kwrok::ACT_CLOSE_MODALS,1660) && kwrok::tree_choice_open(state) &&
        state.pick_rows.len==1 && kwrok::ed_create_name.text=="Feature" && kwrok::ed_create_prompt.text=="Keep my initial message",
        "provider settings lost the worktree draft");
    let _=kwrok::handle_shortcuts_and_events(state,host,tree,[enter],false,1661);
    assert_true(!kwrok::tree_choice_open(state) && state.create_backend_id==1 && state.active_editor_id==kwrok::ED_CREATE_PROMPT &&
        kwrok::tree_agent_label(state)=="GPT-4.1  ·  OpenAI" && !kwrok::ui_action(state,openai,1662),"agent selection, focus or stale click");
    branch.clear(); path.clear();
    assert_true(kwrok::tree_preview(state,branch,path).len==0,"configured agent did not enable sending");
    state.projects[0].is_git=false;
    state.sessions.push(kwrok::SessionInfo {id:91,worktree_id:71, ..});
    kwrok::tree_keep_draft(state,71);
    assert_true(state.txt(state.sessions[1].draft)=="Keep my initial message" &&
        kwrok::ed_composer.text=="draft untouched","unsent prompt draft leaked to another chat");
}

fn check_chat_layout(host:desktop::Host&,book:kwrok::FontBook&) {
    var state=kwrok::AppState { .. };
    state.viewport_w=1240;
    state.viewport_h=720;
    state.sidebar_open=true;
    state.apps_panel_open=false;
    state.zh_locale=true;
    state.active_worktree_id=70;
    state.worktrees.push(kwrok::WorktreeInfo {id:70,name:state.put_txt("Project"), ..});
    state.sessions.push(kwrok::SessionInfo {id:90,worktree_id:70, ..});
    kwrok::init_editors();
    kwrok::init_motion(state.motion,true,260,false,540);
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
        if t==100 { assert_true(abs(box.w-608)<1 && abs(box.h-108)<2 && editor.w>500,"welcome geometry"); }
        if t==1200 { assert_true(abs(box.w-min(764.0,pane.w-32))<2 && abs(box.h-44)<2 && abs(editor.h-26)<2,"follow-up geometry"); }
        if t==100 {
            start=editor.y;
            // Full 720pt height (zero Orca status bar!) and 57pt welcome composer field matching grok-local.png.
            assert_true(abs(pane.h-720)<1 && abs(editor.h-57)<1,"workbench height and welcome field");
            assert_true(abs((editor.x+editor.w/2)-(pane.x+pane.w/2))<1,"chat composer horizontally centered");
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
    state.runtimes[7].cli_status=kwrok::CliStatus.SignedIn;
    state.provider_cfg.models[7]=state.put_txt(kwrok::backend_default_model(7));
    assert_true(kwrok::handle_action(state,kwrok::ACT_TOGGLE_MODEL_MENU,1500),"open models");
    assert_true(state.model_menu.owner==90 && state.model_menu.count==2 && state.model_menu.rows[0]==1 && state.model_menu.rows[1]==7,"model ordering");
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
    for w in [210.0,224.0,240.0,260.0,320.0] {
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
    check_worktree_agents(host,book,state,tree,elements);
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
    app.apps_panel_open=true;
    app.apps_panel_width=1240;
    app.apps_fullscreen=true;
    app.apps_changes_list_open=false;
    app.apps_tab=kwrok::AppsTab.Changes;
    app.apps_open_mask=2;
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
    kwrok::init_motion(app.motion,false,260,true,1240);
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
    assert_true(app.apps_tab==kwrok::AppsTab.Files && kwrok::is_photo(app,app.editor_doc) && app.active_editor_id==kwrok::ED_NONE,"read-only photo in Apps Panel Files");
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
    assert_true(host.open("Grok Build GPU tests",1240,720,true),"open host");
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
    app.active_worktree_id = 7;
    app.worktrees.push(kwrok::WorktreeInfo { id: 7, path: app.put_txt("/private/tmp"), .. });
    app.sessions.push(kwrok::SessionInfo { id: 9, worktree_id: 7, .. });
    for id in 0..8 { app.runtimes.push(kwrok::DetectedRuntime { backend_id: id, name: app.put_txt(kwrok::backend_name(id)), .. }); }
    kwrok::init_editors();
    kwrok::init_motion(app.motion,false,260,true,1240);
    let _ = kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"Chat",kwrok::ProviderKind.OpenAI,9,-1);
    app.run_shells = true;
    kwrok::apps_open_tab(app, kwrok::AppsTab.Terminal, 4000);
    app.apps_fullscreen = true;
    app.apps_panel_width = 1240;
    let ti = kwrok::apps_find_tab_of_kind(app, kwrok::PaneKind.Terminal);
    assert_true(ti >= 0, "apps panel terminal tab missing");
    let tid = app.tabs[ti].id;
    let term_idx = kwrok::terminal_index(app, tid);
    assert_true(term_idx >= 0, "live terminal missing");
    var tree = kgpui::Tree { .. };
    var elements = kgpui::Elements { .. };
    var scene = kgpui::Scene { .. };
    let fonts = kwrok::ui_fonts(book);
    let _ = host.render_view(tree,elements,fonts) { draft => kwrok::build_root_ui(draft,app); };
    // Test terminal scrollback follow + manual scroll lock inside Right Apps Panel
    for j in 0..120 { kwrok::pty_feed_bytes(app.terminals[term_idx],str("line-",j,"\n")); }
    let _ = kwrok::step_motion(app.motion,kwrok::build_motion_targets(app,5000),5000);
    assert_true(host.begin_frame(tree,[]) && kwrok::render_kwrok_frame(host,tree,elements,scene,images,book,app,0.1),"apps terminal render");
    assert_true(host.begin_frame(tree,[]) && kwrok::render_kwrok_frame(host,tree,elements,scene,images,book,app,0.15),"apps terminal scroll flush");
    let scroll = kgpui::scroll_handle(kwrok::terminal_scroll_id(tid));
    assert_true(scroll.max_offset(tree).y>800 && scroll.is_scrolled_to_end(tree),"terminal scroll to end");
    let _ = scroll.set_offset(tree,kgpui::Point {0,-110});
    app.terminals[term_idx].follow = false;
    kwrok::pty_feed_bytes(app.terminals[term_idx],"one more\n");
    assert_true(host.begin_frame(tree,[]) && kwrok::render_kwrok_frame(host,tree,elements,scene,images,book,app,0.2),"apps terminal scroll lock");
    assert_true(abs(scroll.offset(tree).y+110)<1.5,"new output stole scroll position");

    // Hover feedback motion on Apps Panel tab pill
    app.reduced_motion = false;
    let button = kwrok::APPS_TAB_NODE + 3;
    let over = kgpui::State { hover: button, .. };
    app.motion.now_ms = 5600;
    assert_true(kwrok::update_button_feedback(app,tree,elements,over),"hover did not animate");
    app.motion.now_ms = 5650;
    assert_true(kwrok::update_button_feedback(app,tree,elements,over,false) && app.hover_tracks[0].strength > 0.3,"hover paint missing");
    app.motion.now_ms = 5700;
    let _ = kwrok::update_button_feedback(app,tree,elements,kgpui::State { .. },false);
    app.motion.now_ms = 6200;
    assert_true(!kwrok::update_button_feedback(app,tree,elements,kgpui::State { .. },false) && app.hover_tracks.len==0,"outgoing hover did not clear");

    // Nested splits inside Apps Panel Terminal (`Cmd+D` / `Cmd+Shift+D`)
    app.reduced_motion = true;
    let _ = kwrok::handle_action(app, kwrok::ACT_TERM_RIGHT, 8020);
    let _ = kwrok::handle_action(app, kwrok::ACT_TERM_DOWN, 8025);
    let layout = kwrok::terminal_layout(app, tid);
    assert_true(layout.tree.count == 2 && layout.tree.cuts[2].target == 1 && layout.tree.cuts[2].down, "terminal split tree shape");
    let first_id = kwrok::terminal_scroll_id(tid);
    let top_id = kwrok::terminal_scroll_id(layout.keys[1]);
    let lower_id = kwrok::terminal_scroll_id(layout.keys[2]);
    for pass in 0..6 {
        let _ = kwrok::step_motion(app.motion,kwrok::build_motion_targets(app,8100+pass*50),8100+pass*50);
        assert_true(host.begin_frame(tree,[]) && kwrok::render_kwrok_frame(host,tree,elements,scene,images,book,app,3.0+pass*0.1),"inner split render");
        let full = kwrok::element_rect(tree,first_id);
        let upper = kwrok::element_rect(tree,top_id);
        let lower = kwrok::element_rect(tree,lower_id);
        if pass == 0 {
            assert_true(full.w>550 && full.h>500 && upper.x>full.x+full.w && upper.h>185 && lower.y>upper.y+upper.h,"nested terminal bounds");
            let edge = kwrok::element_rect(tree,kwrok::TERM_CUT_NODE+1);
            pointer(app,host,tree,edge.x+4,edge.y+150,0);
            assert_true(app.drag_target==kwrok::DragTarget.TerminalCut,"terminal drag not armed");
            pointer(app,host,tree,edge.x+94,edge.y+150,1);
            pointer(app,host,tree,edge.x+94,edge.y+150,2);
        } else if pass == 1 {
            assert_true(full.w>upper.w+150 && kwrok::terminal_layout(app,tid).tree.cuts[2].ratio==0.5,"resize leaked to second seam");
            let edge = kwrok::element_rect(tree,kwrok::TERM_CUT_NODE+1);
            let twice = gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,down:true,button:gfx::MOUSE_LEFT,clicks:2,x:edge.x+4,y:edge.y+101, ..};
            let _ = kwrok::handle_shortcuts_and_events(app,host,tree,[twice],false,8210);
            let _ = kwrok::handle_action(app,kwrok::terminal_action(0,kwrok::ACT_TERM_ZOOM,1),8211);
        } else if pass == 2 {
            assert_true(upper.w>1150 && full.w==0 && lower.w==0 && kwrok::active_terminal_key(app)==layout.keys[1],"zoom wrong terminal");
            let _ = kwrok::handle_action(app,kwrok::ACT_TERM_NEXT,8220);
        } else if pass == 3 {
            assert_true(lower.w>1150 && upper.w==0 && kwrok::terminal_layout(app,tid).tree.cuts[1].ratio==0.5,"zoom cycle or reset");
            let _ = kwrok::handle_action(app,kwrok::ACT_TERM_ZOOM,8230);
            app.viewport_h = 390;
        } else if pass == 4 {
            assert_true(lower.w>500 && full.w>500 && upper.w==0 && kwrok::active_terminal_key(app)==layout.keys[2],"fold hid active terminal");
            app.viewport_h = 720;
        }
    }

    var menu=macos::MenuHost { .. };
    defer menu.close();
    var actions: i64[>..<]=[];
    for zh in [false,true] {
        assert_true(kwrok::macos_install_app_menus(menu,zh),"install native menus");
        for command in [kwrok::ACT_EDIT_IN_IDE,kwrok::ACT_OPEN_CREATE_MODAL,kwrok::ACT_SPLIT_FOCUSED_DOWN,kwrok::ACT_SPLIT_FOCUSED_RIGHT,
                        kwrok::ACT_APPS_TOGGLE,kwrok::ACT_NEW_KAR_SESSION,kwrok::ACT_NEW_TERMINAL,kwrok::ACT_WEB_NEW_TAB,kwrok::ACT_APPS_SELECT_BASE+4,
                        kwrok::ACT_CLOSE_CURRENT_TAB,kwrok::ACT_SAVE_CODE_FILE,kwrok::ACT_WEB_REOPEN,
                        kwrok::ACT_WEB_LOCATION,kwrok::ACT_WEB_RELOAD,kwrok::ACT_WEB_BACK,kwrok::ACT_WEB_FORWARD,
                        kwrok::ACT_TERM_RIGHT,kwrok::ACT_TERM_DOWN,kwrok::ACT_TOGGLE_FLOATING_TERM,
                        kwrok::ACT_MENU_UNDO,kwrok::ACT_MENU_REDO,kwrok::ACT_MENU_CUT,kwrok::ACT_MENU_COPY,
                        kwrok::ACT_MENU_PASTE,kwrok::ACT_MENU_SELECT_ALL] {
            actions.clear();
            for i in menu.items.len {
                if menu.items[i].action==command { assert_true(menu.perform(i),"AppKit command failed"); }
            }
            assert_true(menu.drain(actions)==1 && actions[0]==command,str("wrong native menu action ",command));
            if command==kwrok::ACT_WEB_NEW_TAB {
                // Cmd+T follows the keyboard route. Without an active browser it opens Terminal.
                let tabs=app.web_tabs.len;
                assert_true(kwrok::current_web(app)<0,"expected a non-browser context");
                app.apps_panel_open=false;
                assert_true(kwrok::handle_action(app,actions[0],9000) && app.apps_panel_open &&
                    app.apps_tab==kwrok::AppsTab.Terminal && app.web_tabs.len==tabs,"native Cmd+T did not open Terminal");
            }
        }
    }
    kwrok::out_line("PASS native English and Chinese AppKit Grok Build menu actions");
    kwrok::out_line("PASS Metal Apps Panel terminal grid, scroll lock, hover feedback, splits, divider resize, zoom and folding");
}
