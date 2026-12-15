import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import math;
import kwrok from "..";

var app=kwrok::AppState {..};
var tree=kgpui::Tree {..};
var elements=kgpui::Elements {..};
var state=kgpui::State {..};
var book=kwrok::FontBook {..};

fn check(ok:bool,why:const u8[:]) {
    if !ok { abort(why); }
}
fn rect(id:i64) -> kgpui::Rect {
    let r=kwrok::element_rect(tree,id);
    if r.w<=0 || r.h<=0 { abort(str("missing target ",id)); }
    r
}
fn mount() {
    let vp=kgpui::Rect {0,0,app.viewport_w,app.viewport_h};
    kwrok::settle_viewport(app,1000);
    kwrok::paint_clear();
    kwrok::reset_frame_uids();
    check(elements.render_elements(tree,state,vp) { u =>
        let root=u.child(-1,kgpui::div(1).size_full());
        kwrok::model_popup(u,root,app,kwrok::dark_theme());
        let _=u.measure_fonts(book.ui_faces,14,2);
    },"model layout");
    let r=rect(kwrok::MODEL_POPOVER);
    let a=app.model_anchor;
    let gap=if app.model_menu.side>0 { r.y-a.y-a.h } else { a.y-r.y-r.h };
    check(abs(r.w-230)<0.01 && abs(r.h-109)<0.01 && abs(r.x+r.w-a.x-a.w)<0.01 && abs(gap-4)<0.01,"popup moved off anchor");
    check(r.y>=7.99 && r.y+r.h<=app.viewport_h-7.99,"menu clipped");
    let entry=rect(72000000+kwrok::MODEL_OPEN);
    check(abs(entry.h-32)<0.01 && abs(entry.y-r.y-71)<0.01,"model summary geometry");
    if app.model_menu.choices {
        let list=rect(kwrok::MODEL_CHOICES);
        check(list.w==245 && list.x>=8 && list.x+list.w<=app.viewport_w-8 &&
            list.y>=8 && list.y+list.h<=app.viewport_h-8,"child menu clipped");
        check(abs(list.x-r.x-r.w+4)<0.01 || abs(list.x+list.w-r.x-4)<0.01,"child detached");
    } else {
        check(kwrok::element_rect(tree,kwrok::MODEL_CHOICES).w==0 &&
            kwrok::element_rect(tree,9200+kwrok::ED_MODEL_FILTER).w==0,"hidden child exposed controls");
    }
}
fn query(q:const u8[:]) {
    kwrok::editor_set(kwrok::ED_MODEL_FILTER,q);
    kwrok::rebuild_model_rows(app);
    mount();
}
fn action(a:i64) {
    check(kwrok::model_action(app,a,1000),"model action rejected");
    mount();
}
fn key(name:const u8[:],shift:bool=false) {
    let e=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode(name) as i32,down:true,mods:if shift { gfx::MOD_SHIFT } else { 0 },..};
    check(kwrok::menu_events(app,tree,[e],1020),"menu did not consume key");
    if app.model_menu_open { mount(); }
}
fn reference_layout() {
    app.viewport_h=540;
    app.zh_locale=true;
    app.model_anchor=kgpui::Rect {202.5,36,65.5,28};
    kwrok::begin_model_menu(app);
    mount();
    let summary=rect(kwrok::MODEL_POPOVER);
    let entry=rect(72000000+kwrok::MODEL_OPEN);
    check(summary.x==38 && summary.y==68 && entry.x==44 && entry.y==139 && entry.w==218,"summary inset");
    action(kwrok::MODEL_OPEN);
    let list=rect(kwrok::MODEL_CHOICES);
    check(list.x==264 && list.y==87 && list.h==392,"two-panel attachment or row pitch");
    let body=rect(kwrok::MODEL_MENU_BODY);
    let auto_row=rect(72000000+kwrok::MODEL_AUTO);
    let current=rect(72000000+kwrok::MODEL_ROW);
    let ready=rect(72000000+kwrok::MODEL_ROW+1);
    check(body.y==list.y+46 && body.h==340 && auto_row.y==body.y+6 && auto_row.h==32,"fixed search and Auto");
    check(current.y==body.y+79 && current.h==32 && ready.y==current.y+32,"provider row pitch");
    check(kwrok::model_count(app)==8 && app.model_menu.primary==3 && app.model_menu.rows[2]==7,"current and ready models first");
    // The OpenRouter model ID plus provider name overflowed the panel at 2×.
    var provider=false;
    for i in elements.records.len {
        let r=elements.records[i];
        if !kwrok::str_eq(elements.bytes[r.text..r.name],"OpenRouter") { continue; }
        let bounds=tree.nodes[i].bounds;
        check(bounds.x+bounds.w<=list.x+list.w-14 && bounds.w>=78,"clipped provider name");
        provider=true;
    }
    check(provider,"missing provider label");
    check(app.model_menu.hover<0 && !app.model_menu.keyboard && kwrok::element_rect(tree,kwrok::MODEL_GUTTER).w==0,"default list chrome");
    let hit=tree.hit_target(kgpui::Point {auto_row.x+10,auto_row.y+16});
    check(elements.element_action(tree,hit)==kwrok::MODEL_AUTO,"Auto not selectable");
    check(!kwrok::model_action(app,kwrok::MODEL_MORE,1000) && !kwrok::model_action(app,kwrok::MODEL_CLEAR,1000),"hidden controls accepted");
    kwrok::close_popovers(app);
    app.zh_locale=false;
}
fn run_at(y:f32) {
    app.viewport_h=540;
    app.model_anchor=kgpui::Rect {420,y,140,28};
    kwrok::begin_model_menu(app);
    mount();
    check(!kwrok::model_action(app,kwrok::MODEL_ROW,1000) && !kwrok::model_action(app,kwrok::MODEL_CONFIG,1000),"hidden submenu accepted command");
    let trigger=rect(72000000+kwrok::MODEL_OPEN);
    kwrok::menu_pointer(app,tree,trigger.x+12,trigger.y+16);
    check(app.model_menu.choices,"hover did not open model choices");
    mount();
    action(kwrok::MODEL_OPEN);
    let search=9200+kwrok::ED_MODEL_FILTER;
    let field=rect(search);
    let row_id=72000000+kwrok::MODEL_ROW+1;
    let row=rect(row_id);
    let point=kgpui::Point {row.x+row.w-1,row.y+16};
    check(tree.hit_target(point)==row_id,"initial row hit");
    kwrok::menu_pointer(app,tree,point.x,point.y);
    mount();
    check(app.model_menu.cursor==1 && rect(row_id)==row && tree.hit_target(point)==row_id,"pencil stole selection");
    let _=kwrok::model_menu_tick(app,app.motion.now_ms+300);
    check(app.model_menu.tooltip && kwrok::element_rect(tree,kwrok::MODEL_GUTTER+1).w==0,"hover did not show model details");
    let wheel=gfx::Event {kind:gfx::EVENT_MOUSE_WHEEL,y: -1,..};
    for i in 0..8 { let _=kwrok::menu_events(app,tree,[wheel],1010); mount(); }
    let offset=app.model_menu.scroll;
    check(offset>0 && offset==kwrok::model_list(app).limit && rect(search)==field,"scroll moved search");
    let more=rect(72000000+kwrok::MODEL_MORE);
    let list=rect(kwrok::MODEL_CHOICES);
    let hit=tree.hit_target(kgpui::Point {more.x+10,more.y+16});
    check(more.y+32==list.y+list.h-6 && elements.element_action(tree,hit)==kwrok::MODEL_MORE,"More models footer");
    check(!kwrok::model_action(app,kwrok::MODEL_AUTO,1010) && !app.model_menu.tooltip,"offscreen Auto or stale tooltip");
    let visible=rect(72000000+kwrok::MODEL_ROW+7);
    kwrok::menu_pointer(app,tree,visible.x+12,visible.y+16);
    let cursor=app.model_menu.cursor;
    let edit=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Return") as i32,mods:gfx::MOD_GUI,down:true,..};
    check(kwrok::menu_events(app,tree,[edit],1020) && app.model_menu.editing==7,"edit hovered model");
    mount();
    check(!kwrok::model_action(app,kwrok::MODEL_CLEAR,1020),"stale clear");
    action(kwrok::MODEL_BACK);
    check(app.model_menu.scroll==offset && app.model_menu.cursor==cursor && rect(search)==field,"back lost scroll");
    query("coDEx");
    check(kwrok::model_count(app)==1 && rect(search)==field,"filter moved search");
    let result=rect(72000000+kwrok::MODEL_ROW+7);
    let pencil=rect(kwrok::MODEL_GUTTER+7);
    check(pencil.x>=result.x+result.w && elements.element_action(tree,tree.hit_target(kgpui::Point {pencil.x+12,pencil.y+12}))==kwrok::MODEL_EDIT+7,"search edit slot");
    check(!kwrok::model_action(app,kwrok::MODEL_ROW+1,1030) && !kwrok::model_action(app,kwrok::MODEL_EDIT+1,1031),"hidden action");
    action(kwrok::MODEL_EDIT+7);
    kwrok::editor_set(kwrok::ED_MODEL_FILTER,"temporary-id");
    action(kwrok::MODEL_BACK);
    check(kwrok::str_eq(kwrok::ed_model_filter.text,"coDEx") && rect(search)==field,"back lost query");
    query("none-xyz");
    check(kwrok::model_count(app)==0 && rect(search)==field,"empty results moved search");
    action(kwrok::MODEL_CLEAR);
    check(app.model_menu.show_auto && app.model_menu.scroll==0 && kwrok::model_count(app)==8 && rect(search)==field,"clear did not reset results");
    kwrok::close_popovers(app);
}
fn keyboard() {
    app.active_editor_id=kwrok::ED_COMPOSER;
    app.model_anchor=kgpui::Rect {646,481,140,28};
    check(kwrok::model_choice_label(app,90)=="Auto","provider default label");
    kwrok::begin_model_menu(app);
    mount();
    key("Right");
    check(rect(kwrok::MODEL_CHOICES).x<rect(kwrok::MODEL_POPOVER).x,"right-edge menu failed to flip");
    key("Tab");
    check(app.model_menu.tab_action==kwrok::MODEL_EDIT,"Tab missed the active model editor");
    key("Return");
    check(app.model_menu.editing==0,"keyboard edit");
    key("Escape");
    check(app.model_menu.choices && app.model_menu.editing<0,"Escape skipped the result list");
    key("Tab",true);
    check(app.model_menu.tab_action==kwrok::MODEL_MORE && kwrok::model_in_view(app,app.model_menu.count),"reverse tab skipped providers");
    key("Tab");
    key("Escape");
    check(app.model_menu_open && !app.model_menu.choices,"Escape skipped summary");
    let input=gfx::Event {kind:gfx::EVENT_TEXT,codepoint:120,..};
    check(kwrok::menu_events(app,tree,[input],1030) && app.model_menu.choices && kwrok::ed_model_filter.text=="x","type to search");
    query("Codex");
    key("Escape");
    key("Return");
    check(kwrok::ed_model_filter.text=="Codex" && kwrok::model_count(app)==1,"lost query on submenu return");
    key("Return");
    check(!app.model_menu_open && app.active_editor_id==kwrok::ED_COMPOSER &&
        kwrok::chat_backend(app,90)==7 && kwrok::model_choice_label(app,90)==kwrok::backend_default_model(7),"wrong selection or focus");
    check(kwrok::choose_model(app,90,0,"my-private-model",1040) &&
        kwrok::model_choice_label(app,90)=="my-private-model","Auto hid custom ID");
    kwrok::begin_model_menu(app);
    mount();
    key("Escape");
    check(!app.model_menu_open && app.active_editor_id==kwrok::ED_COMPOSER,"summary close");
}
fn setup_and_selection() {
    kwrok::begin_model_menu(app);
    mount();
    action(kwrok::MODEL_OPEN);
    query("DeepSeek");
    check(kwrok::model_action(app,kwrok::MODEL_ROW+3,1100) && !app.model_menu_open &&
        app.top_view==kwrok::TopView.Settings && app.settings_section==kwrok::SettingsSection.Providers &&
        kwrok::settings_location.target==kwrok::SET_MODELS+13,"offline model did not lead to provider setup");
    check(kwrok::model_choice_label(app,90)=="my-private-model","setup changed the conversation model");
    check(kwrok::settings_action(app,kwrok::SET_CLOSE,1101),"back from provider setup");
    kwrok::begin_model_menu(app);
    mount();
    action(kwrok::MODEL_OPEN);
    query("DeepSeek");
    action(kwrok::MODEL_EDIT+3);
    kwrok::editor_set(kwrok::ED_MODEL_FILTER,"custom-id");
    check(kwrok::model_action(app,kwrok::MODEL_APPLY,1102) && kwrok::chat_backend(app,90)==3 &&
        kwrok::model_choice_label(app,90)=="custom-id","could not save an offline model ID");
    kwrok::begin_model_menu(app);
    mount();
    action(kwrok::MODEL_OPEN);
    key("Up");
    check(kwrok::model_in_view(app,app.model_menu.count),"keyboard did not reveal More models");
    key("Return");
    check(!app.model_menu_open && app.top_view==kwrok::TopView.Settings &&
        app.settings_section==kwrok::SettingsSection.Providers &&
        kwrok::settings_location.target==kwrok::SET_MODELS,"More models did not open settings");
    check(kwrok::settings_action(app,kwrok::SET_CLOSE,1103),"back from settings");
    app.runtimes[0].available=true;
    kwrok::begin_model_menu(app);
    mount();
    action(kwrok::MODEL_OPEN);
    check(kwrok::model_action(app,kwrok::MODEL_AUTO,1104) && kwrok::chat_backend(app,90)==0 &&
        kwrok::model_choice_label(app,90)=="Auto" && app.sessions[0].model_mode==1 &&
        app.txt(app.sessions[0].model)==kwrok::backend_default_model(0),"Auto did not resolve the configured model");
    kwrok::begin_model_menu(app);
    mount();
    action(kwrok::MODEL_OPEN);
    key("Down");
    key("Return");
    check(!app.model_menu_open && app.sessions[0].model_mode==2 &&
        kwrok::model_choice_label(app,90)==kwrok::backend_default_model(0),"manual default selection lost its ID");
}
fn main() {
    kwrok::load_system_fonts(book);
    kwrok::init_editors();
    app.viewport_w=820;
    app.active_worktree_id=70;
    app.reduced_motion=true;
    app.worktrees.push(kwrok::WorktreeInfo {id:70,..});
    app.sessions.push(kwrok::SessionInfo {id:90,worktree_id:70,..});
    let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"Chat",kwrok::ProviderKind.Anthropic,90,-1);
    for b in 0..8 { app.runtimes.push(kwrok::DetectedRuntime {backend_id:b,available:b==1 || b==7,..}); }
    reference_layout();
    run_at(241);
    run_at(297);
    keyboard();
    setup_and_selection();
    app.viewport_h=820;
    app.model_anchor=kgpui::Rect {420,380,140,28};
    kwrok::begin_model_menu(app);
    for y in 380..412 {
        app.model_anchor.y=y;
        mount();
        check(app.model_menu.side>0,"flipped when crossing the old height threshold");
    }
    check(app.streams.len==0 && app.messages.len==0,"a menu launched a model");
    kwrok::out_line("PASS two-level model menu, Auto, provider setup, fixed search, scroll, editing, keyboard and resize");
}
