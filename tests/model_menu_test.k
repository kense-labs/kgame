import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import math;
import os;
import kwrok from "..";
import grok_models_fixture;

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
    let controls=kwrok::model_controls(app);
    let height=if controls.count==0 { 109 } else { 57+32*controls.count };
    check(abs(r.w-230)<0.01 && abs(r.h-height)<0.01 && abs(r.x+r.w-a.x-a.w)<0.01 && abs(gap-4)<0.01,"popup moved off anchor");
    check(r.y>=7.99 && r.y+r.h<=app.viewport_h-7.99,"menu clipped");
    let entry=rect(72000000+kwrok::MODEL_OPEN);
    check(abs(entry.h-32)<0.01 && abs(entry.y-r.y-r.h+38)<0.01,"model summary geometry");
    if app.model_menu.control!=0 {
        let child=rect(kwrok::MODEL_CHOICES);
        check(child.w==200 && child.x>=8 && child.x+child.w<=app.viewport_w-8 && child.y>=8 &&
            child.y+child.h<=app.viewport_h-8 && !app.model_menu.choices,"tuning popup bounds");
    } else if app.model_menu.choices {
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
    check(kwrok::element_rect(tree,72000000+kwrok::MODEL_OPEN+1).w==0 && !kwrok::model_in_view(app,-1),"retired row is not mounted");
    let current=rect(72000000+kwrok::MODEL_ROW);
    let ready=rect(72000000+kwrok::MODEL_ROW+1);
    check(body.y==list.y+46 && body.h==340,"fixed search");
    check(current.y==body.y+41 && current.h==32 && ready.y==current.y+32,"provider row pitch");
    check(kwrok::model_count(app)==8 && app.model_menu.rows[0]==0 && app.model_menu.rows[7]==7,"configured models only");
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
    let hit=tree.hit_target(kgpui::Point {current.x+10,current.y+16});
    check(elements.element_action(tree,hit)==kwrok::MODEL_ROW,"first model not selectable");
    check(!kwrok::model_action(app,kwrok::MODEL_OPEN+1,1000) && !kwrok::model_action(app,kwrok::MODEL_CLEAR,1000),"hidden controls accepted");
    query("Auto");
    check(kwrok::model_count(app)==0 && !kwrok::model_in_view(app,-1) &&
          !kwrok::model_action(app,kwrok::MODEL_OPEN+1,1001),"search restored the retired model action");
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
    mount();
    check(app.model_menu.editing<0 && app.model_menu.control==0 && rect(row_id)==row &&
        kwrok::element_rect(tree,kwrok::MODEL_GUTTER+1).w==0 && tree.hit_target(point)==row_id,"hover exposed ID editing");
    let wheel=gfx::Event {kind:gfx::EVENT_MOUSE_WHEEL,y: -1,..};
    for i in 0..8 { let _=kwrok::menu_events(app,tree,[wheel],1010); mount(); }
    let offset=app.model_menu.scroll;
    check(offset>0 && offset==kwrok::model_list(app).limit && rect(search)==field,"scroll moved search");
    let more=rect(72000000+kwrok::MODEL_MORE);
    let list=rect(kwrok::MODEL_CHOICES);
    let hit=tree.hit_target(kgpui::Point {more.x+10,more.y+16});
    check(more.y+32==list.y+list.h-6 && elements.element_action(tree,hit)==kwrok::MODEL_MORE,"More models footer");
    check(!kwrok::model_in_view(app,-1),"retired row visible");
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
    check(app.model_menu.cursor==0 && app.model_menu.scroll==0 && kwrok::model_count(app)==8 && rect(search)==field,"clear did not reset results");
    kwrok::close_popovers(app);
}
fn tab_then_click() {
    kwrok::begin_model_menu(app);
    mount();
    key("Right");
    key("Tab");
    let pencil=rect(kwrok::MODEL_GUTTER);
    let other=rect(72000000+kwrok::MODEL_ROW+1);
    kwrok::menu_pointer(app,tree,other.x+16,other.y+16);
    mount();
    check(rect(kwrok::MODEL_GUTTER)==pencil,"pointer crossed a row and moved the Tab editor");
    let point=kgpui::Point {pencil.x+12,pencil.y+12};
    let move=gfx::Event {kind:gfx::EVENT_MOUSE_MOTION,x:point.x,y:point.y,..};
    let press=gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,down:true,button:gfx::MOUSE_LEFT,x:point.x,y:point.y,..};
    let release=gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,down:false,button:gfx::MOUSE_LEFT,x:point.x,y:point.y,..};
    for event in [move,press,release] {
        check(kwrok::menu_events(app,tree,[event],1010),"editor mouse event");
        mount();
        check(tree.hit_target(point)==kwrok::MODEL_GUTTER && rect(kwrok::MODEL_GUTTER)==pencil,"editor turned into a provider selection");
    }
    action(elements.element_action(tree,tree.hit_target(point)));
    check(app.model_menu.editing==0 && kwrok::ed_model_filter.text==kwrok::backend_default_model(0),"click edited another model");
    key("Escape");
    check(kwrok::element_rect(tree,kwrok::MODEL_GUTTER).w==0 && !kwrok::model_action(app,kwrok::MODEL_EDIT,1011),"stale edit after Back");
    kwrok::close_popovers(app);
}
fn keyboard() {
    app.active_editor_id=kwrok::ED_COMPOSER;
    app.model_anchor=kgpui::Rect {646,481,140,28};
    check(kwrok::model_choice_label(app,90)=="Claude Sonnet 4.5","provider default label");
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
        kwrok::chat_backend(app,90)==7 && kwrok::model_choice_label(app,90)=="GPT-5.2 Codex" && kwrok::menu_model(app,90,7)=="gpt-5.2-codex","wrong selection or focus");
    check(kwrok::choose_model(app,90,0,"my-private-model",1040) &&
        kwrok::model_choice_label(app,90)=="my-private-model","custom ID hidden");
    kwrok::begin_model_menu(app);
    mount();
    key("Escape");
    check(!app.model_menu_open && app.active_editor_id==kwrok::ED_COMPOSER,"summary close");
}
fn configured_only() {
    let names=["Claude Sonnet 4.5","GPT-4.1","Claude Sonnet 4","DeepSeek Chat","Gemini 2.5 Flash","Qwen2.5 Coder 7B","Claude Sonnet 4.5","GPT-5.2 Codex"];
    for i in 0..8 {
        check(kwrok::model_display_name(kwrok::backend_default_model(i))==names[i],"incorrect model display name");
    }
    check(kwrok::model_display_name("vendor/My-Deployment_v1")=="vendor/My-Deployment_v1","changed private deployment alias");
    // Installed CLIs and an online local server without saved choices are not model configurations.
    kwrok::begin_model_menu(app);
    mount();
    action(kwrok::MODEL_OPEN);
    check(kwrok::model_choice_label(app,90)==kwrok::tr(app.zh_locale,"选择模型","Select model") &&
        kwrok::model_count(app)==0 && !kwrok::model_in_view(app,-1) && kwrok::model_in_view(app,0) &&
        kwrok::element_rect(tree,72000000+kwrok::MODEL_ROW).w==0,"unconfigured menu exposed a default");
    check(!kwrok::model_action(app,kwrok::MODEL_OPEN+1,1000) && !kwrok::model_action(app,kwrok::MODEL_ROW+7,1000),"hidden model accepted");
    app.provider_cfg.models[7]=app.put_txt("gpt-5.2-codex");
    for status in [kwrok::CliStatus.None,kwrok::CliStatus.Pending,kwrok::CliStatus.Checking,
        kwrok::CliStatus.SigningIn,kwrok::CliStatus.SignedOut,kwrok::CliStatus.Failed] {
        app.runtimes[7].cli_status=status;
        kwrok::rebuild_model_rows(app);
        check(kwrok::model_count(app)==0 && !kwrok::backend_is_ready(app,7) &&
            !kwrok::choose_model(app,90,7,"gpt-Private",1000),"unverified CLI exposed or accepted a saved model");
    }
    app.runtimes[7].cli_status=kwrok::CliStatus.SignedIn;
    kwrok::rebuild_model_rows(app);
    mount();
    check(kwrok::model_count(app)==1 && app.model_menu.rows[0]==7 && !kwrok::model_in_view(app,-1),"configured CLI missing or unrelated models exposed");
    app.model_anchor.y=481;
    mount();
    let single=rect(kwrok::MODEL_CHOICES);
    let summary=rect(kwrok::MODEL_POPOVER);
    check(single.h==170 && single.y+single.h>=summary.y+71,"short list detached from trigger");
    query("gpt-5.2 codex");
    check(kwrok::model_count(app)==1 && app.model_menu.rows[0]==7,"display name search");
    query("gpt-5.2-codex");
    check(kwrok::model_count(app)==1,"raw model ID search");
    app.provider_cfg.models[7]=kwrok::arena_empty();
    check(!kwrok::model_action(app,kwrok::MODEL_ROW+7,1001) && !kwrok::model_action(app,kwrok::MODEL_EDIT+7,1002),"removed CLI remained selectable");
    kwrok::rebuild_model_rows(app);
    check(kwrok::model_count(app)==0,"removed model stayed in search");
    kwrok::close_popovers(app);
}
fn setup_and_selection() {
    app.runtimes[0].available=false;
    app.runtimes[3].available=false;
    kwrok::begin_model_menu(app);
    mount();
    action(kwrok::MODEL_OPEN);
    check(!kwrok::model_in_view(app,-1) && !kwrok::model_visible(app,0) && kwrok::model_count(app)==6,"removed current provider was pinned");
    query("DeepSeek");
    check(kwrok::model_count(app)==0 && !kwrok::model_action(app,kwrok::MODEL_ROW+3,1100) &&
        !kwrok::model_action(app,kwrok::MODEL_EDIT+3,1100) && app.model_menu_open,"unconfigured provider exposed by search");
    check(kwrok::menu_model(app,90,0)=="my-private-model","filter changed the conversation model");
    app.runtimes[3].available=true;
    kwrok::rebuild_model_rows(app);
    mount();
    check(kwrok::model_count(app)==1 && app.model_menu.rows[0]==3,"new provider missing for unchanged search");
    action(kwrok::MODEL_EDIT+3);
    app.runtimes[3].available=false;
    check(!kwrok::model_action(app,kwrok::MODEL_APPLY,1101),"applied stale provider");
    kwrok::rebuild_model_rows(app);
    check(app.model_menu.editing<0 && kwrok::model_count(app)==0 && kwrok::ed_model_filter.text=="DeepSeek","stale editor lost search");
    app.runtimes[3].available=true;
    kwrok::rebuild_model_rows(app);
    mount();
    action(kwrok::MODEL_EDIT+3);
    kwrok::editor_set(kwrok::ED_MODEL_FILTER,"custom-id");
    check(kwrok::model_action(app,kwrok::MODEL_APPLY,1102) && kwrok::chat_backend(app,90)==3 &&
        kwrok::model_choice_label(app,90)=="custom-id","could not save a configured model ID");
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
    check(kwrok::model_action(app,kwrok::MODEL_ROW,1104) && kwrok::chat_backend(app,90)==0 &&
        kwrok::model_choice_label(app,90)=="Claude Sonnet 4.5" && app.sessions[0].model_mode==2 &&
        app.txt(app.sessions[0].model)==kwrok::backend_default_model(0),"wrong configured ID");
    kwrok::begin_model_menu(app);
    mount();
    action(kwrok::MODEL_OPEN);
    key("Return");
    check(!app.model_menu_open && app.sessions[0].model_mode==2 &&
        kwrok::model_choice_label(app,90)=="Claude Sonnet 4.5" && kwrok::menu_model(app,90,0)=="claude-sonnet-4-5","manual default selection lost its ID");
}
fn saved_model_with_chat_override() {
    let saved=app.provider_cfg.models[6];
    let automatic=app.provider_cfg.active_model;
    app.provider_cfg.models[6]=app.put_txt("claude-StudioName");
    check(kwrok::choose_model(app,90,6,"claude-WorkOnly",1120),"choose per-chat CLI model");
    app.sessions[0].kar_thread_id=app.put_txt("same-thread");
    kwrok::begin_model_menu(app);
    mount();
    action(kwrok::MODEL_OPEN);
    query("workonly");
    check(kwrok::model_count(app)==1 && app.model_menu.rows[0]==6,"chat override disappeared from search");
    query("studioname");
    let slot=kwrok::MODEL_SAVED_FIRST+6;
    let choose=kwrok::MODEL_ROW+slot;
    check(kwrok::model_count(app)==1 && app.model_menu.rows[0]==slot &&
        kwrok::model_slot_id(app,90,slot)=="claude-StudioName","chat override hid the configured model");
    let row=rect(72000000+choose);
    check(elements.element_action(tree,tree.hit_target(kgpui::Point {row.x+10,row.y+16}))==choose,
        "configured model has no independent click target");
    app.runtimes[6].cli_status=kwrok::CliStatus.SignedOut;
    check(!kwrok::model_action(app,choose,1121),"signed-out configured choice accepted");
    app.runtimes[6].cli_status=kwrok::CliStatus.SignedIn;
    app.provider_cfg.models[6]=kwrok::arena_empty();
    check(!kwrok::model_action(app,choose,1122),"removed configured choice accepted");
    app.provider_cfg.models[6]=app.put_txt("claude-NewDefault");
    check(!kwrok::model_action(app,choose,1123),"old result selected a replacement ID");
    kwrok::rebuild_model_rows(app);
    check(kwrok::model_count(app)==0 && kwrok::menu_model(app,90,6)=="claude-WorkOnly",
        "unchanged query kept a stale result or changed the current model");
    query("newdefault");
    key("Return");
    check(!app.model_menu_open && kwrok::chat_backend(app,90)==6 && app.sessions[0].model_mode==2 &&
        app.txt(app.sessions[0].kar_thread_id)=="same-thread" && kwrok::model_choice_label(app,90)=="claude-NewDefault",
        "return to configured ID changed the provider, casing or thread");
    kwrok::begin_model_menu(app);
    mount();
    action(kwrok::MODEL_OPEN);
    app.provider_cfg.active_model=app.put_txt("claude-Changed");
    check(!kwrok::model_action(app,kwrok::MODEL_ROW,1124),"Row accepted a changed default before redraw");
    app.provider_cfg.active_model=automatic;
    check(kwrok::model_action(app,kwrok::MODEL_ROW,1125) && kwrok::chat_backend(app,90)==0 &&
        app.sessions[0].kar_thread_id.len==0,"Row retained a thread from a different provider");
    app.provider_cfg.models[6]=saved;
}
fn store_turn(store:const u8[:],cid:const u8[:],turn:i64,b:i64,id:const u8[:],thread:const u8[:]) {
    let name=kwrok::backend_name(b);
    check(kwrok::kar_reserve_turn(store,cid,"hello",name,"fixture",store,id,"")==turn &&
        kwrok::kar_complete_turn(store,cid,turn,name,"fixture",store,id,thread,"hello","answer",""),"store offline turn");
}
fn reopen(store:const u8[:],b:i64,id:const u8[:],thread:const u8[:],mode:i64,label:const u8[:],configured:const u8[:] = "") {
    var restored=kwrok::AppState {..};
    restored.runtimes.push(kwrok::DetectedRuntime {backend_id:b,available:true,..});
    restored.kar_store_dir=restored.put_txt(store);
    restored.provider_cfg.active_model=restored.put_txt(configured);
    let sid=kwrok::load_kar_chats_for_worktree(restored,70,store);
    check(restored.sessions.len==1 && kwrok::chat_backend(restored,sid)==b &&
        restored.txt(restored.sessions[0].model)==id && restored.txt(restored.sessions[0].kar_thread_id)==thread,
        "model preference overwrote the recorded provider, ID or thread");
    check(restored.sessions[0].model_mode==mode && kwrok::model_choice_label(restored,sid)==kwrok::model_display_name(label),"incorrect selection after reopening");
    check(restored.sessions[0].permission==kwrok::PermissionMode.AskBeforeEdits,"model preference affected permissions");
}
fn persisted_selection() {
    let store=kwrok::turn_private_dir();
    check(store.len>0,"private model fixture");
    defer { let _=delete_dir(store); }
    let id=kwrok::backend_default_model(0);
    var cid:u8[>..]=[];
    check(kwrok::kar_create_chat(store,kwrok::backend_name(0),"fixture",store,id,cid),"create model fixture");
    let dir=str(store,"/",cid);
    let choice=str(dir,"/model.json");
    defer {
        for t in 0..7 { let _=delete_file(str(dir,"/",t)); }
        let _=delete_file(choice);
        let _=delete_file(str(dir,"/preferences.json"));
        let _=delete_dir(dir);
        let _=delete_file(str(store,"/latest"));
    }
    var source=kwrok::AppState {..};
    source.kar_store_dir=source.put_txt(store);
    let _=kwrok::load_kar_chats_for_worktree(source,70,store);
    source.sessions[0].permission=kwrok::PermissionMode.AskBeforeEdits;
    check(kwrok::save_chat_preferences(source,0),"save independent permissions");
    source.sessions[0].permission=kwrok::PermissionMode.FullAccess;
    source.sessions[0].model_mode=2;
    check(kwrok::save_model_choice(source,0),"save explicit default");
    reopen(store,0,id,"",2,id);
    store_turn(store,cid,1,0,id,"one");
    reopen(store,0,id,"one",2,id);
    check(!kwrok::save_model_choice(source,0),"stale writer superseded a newer turn");
    store_turn(store,cid,2,0,id,"two");
    reopen(store,0,id,"two",2,id);
    store_turn(store,cid,3,0,"alternate","three");
    reopen(store,0,"alternate","three",0,"alternate");
    store_turn(store,cid,4,0,id,"four");
    reopen(store,0,id,"four",0,id);
    source.sessions[0].kar_turns=4;
    source.sessions[0].model=source.put_txt("custom-default");
    source.sessions[0].model_mode=1;
    check(kwrok::save_model_choice(source,0),"save configured Auto");
    store_turn(store,cid,5,0,"custom-default","five");
    reopen(store,0,"custom-default","five",0,"custom-default","custom-default");
    reopen(store,0,"custom-default","five",0,"custom-default","new-default");
    store_turn(store,cid,6,1,"custom-default","six");
    reopen(store,1,"custom-default","six",0,"custom-default");
    check(write_file(choice,"{\"turn\":7,\"backend\":0,\"model\":\"future\",\"mode\":2,\"resume\":false}"),"future choice");
    reopen(store,1,"custom-default","six",0,"custom-default");
    check(write_file(choice,"{\"turn\":6,\"backend\":0,\"model\":\"legacy\",\"resume\":false,\"permission\":\"full\"}"),"legacy choice");
    reopen(store,0,"legacy","",0,"legacy");
}
fn blank_chat_defaults() {
    var a=kwrok::AppState {..};
    a.active_worktree_id=23;
    a.sessions.push(kwrok::SessionInfo {id:91,worktree_id:23,provider:kwrok::ProviderKind.CodexCli,
        model:a.put_txt(kwrok::backend_default_model(7)),model_mode:1,..});
    let _=kwrok::ensure_pane_tab(a,0,kwrok::PaneKind.Chat,"Chat",kwrok::ProviderKind.CodexCli,91,-1);
    a.provider_cfg.active_backend=1;
    a.provider_cfg.active_model=a.put_txt("new-default");
    a.provider_cfg.chosen=true;
    a.runtimes.push(kwrok::DetectedRuntime {backend_id:1,available:true,..});
    a.runtimes.push(kwrok::DetectedRuntime {backend_id:7,available:true,cli_status:kwrok::CliStatus.SignedIn,..});
    a.provider_cfg.models[7]=a.sessions[0].model;
    let before=a.sessions[0];
    a.sessions[0].kar_turns=1;
    a.sessions[0].kar_thread_id=a.put_txt("old-thread");
    check(!kwrok::adopt_blank_chat_default(a,1) && kwrok::chat_backend(a,91)==7 &&
        a.txt(a.sessions[0].kar_thread_id)=="old-thread" && a.sessions[0].model_mode==1,
        "saving the default rebound a conversation with history");
    a.sessions[0]=before;
    a.sessions[0].model_mode=2;
    check(!kwrok::adopt_blank_chat_default(a,1),"explicit empty chat changed provider");
    a.sessions[0]=before;
    kwrok::editor_set(kwrok::ED_COMPOSER,"unsent");
    check(!kwrok::adopt_blank_chat_default(a,1) && kwrok::ed_composer.text=="unsent","live draft retargeted");
    kwrok::editor_set(kwrok::ED_COMPOSER,"");
    a.sessions[0].draft=a.put_txt("saved draft");
    check(!kwrok::adopt_blank_chat_default(a,1),"stored draft retargeted");
    a.sessions[0]=before;
    a.attachments.push(kwrok::Attachment {sid:91,..});
    check(!kwrok::adopt_blank_chat_default(a,1),"attachment retargeted");
    let _=a.attachments.pop();
    a.messages.push(kwrok::ChatMsg {id:99,session_id:91,kind:kwrok::MsgKind.UserPrompt,..});
    check(!kwrok::adopt_blank_chat_default(a,1),"chat without a reserved turn retargeted");
    let _=a.messages.pop();
    check(!kwrok::adopt_blank_chat_default(a,1),"an already configured model changed during discovery");
    a.runtimes[1].available=false;
    a.runtimes[1].cli_status=kwrok::CliStatus.SignedOut;
    check(kwrok::adopt_blank_chat_default(a,1) && kwrok::chat_backend(a,91)==1 &&
        kwrok::menu_model(a,91,1)=="new-default" && kwrok::model_choice_label(a,91)=="new-default",
        "unconfigured blank chat did not take the saved default");
    a.runtimes[1].available=true;
    a.runtimes[1].cli_status=kwrok::CliStatus.SignedIn;
    check(kwrok::choose_model(a,91,7,"chosen",100) && !kwrok::adopt_blank_chat_default(a,1) &&
        kwrok::chat_backend(a,91)==7 && a.txt(a.sessions[0].model)=="chosen",
        "explicit chat selection did not survive a settings save");
    a.runtimes[0].available=false;
    a.enabled_clis=2;
    check(kwrok::new_chat_backend(a)==1,"unavailable chosen default silently fell back");
    a.provider_cfg.chosen=false;
    kwrok::begin_model_menu(a);
    check(kwrok::new_chat_backend(a)==7,
        "first configured CLI missing for new chats");
    a.enabled_clis=3;
    a.runtimes.push(kwrok::DetectedRuntime {backend_id:6,cli_status:kwrok::CliStatus.Checking,..});
    a.provider_cfg.models[6]=a.put_txt("claude-test");
    kwrok::rebuild_model_rows(a);
    check(kwrok::new_chat_backend(a)==1,
        "first CLI probe won while the other login was unresolved");
    a.runtimes[2].cli_status=kwrok::CliStatus.SignedOut;
    kwrok::rebuild_model_rows(a);
    check(kwrok::new_chat_backend(a)==7,
        "a signed-out CLI masked the only enabled and configured choice");
    a.runtimes[2].available=true;
    a.runtimes[2].cli_status=kwrok::CliStatus.SignedIn;
    kwrok::rebuild_model_rows(a);
    check(kwrok::new_chat_backend(a)==1,
        "ambiguous CLI default silently selected");
    kwrok::close_popovers(a);
    a.enabled_clis=2;
    let store=kwrok::turn_private_dir();
    check(store.len>0,"private blank chat fixture");
    a.kar_store_dir=a.put_txt(store);
    a.worktrees.push(kwrok::WorktreeInfo {id:23,path:a.put_txt(store),..});
    check(kwrok::new_chat(a,101) && a.sessions.len==2 && kwrok::chat_backend(a,a.sessions[1].id)==7 &&
        kwrok::model_choice_label(a,a.sessions[1].id)=="GPT-5.2 Codex" && a.provider_cfg.active_backend==1,
        "first enabled CLI unavailable to new chats");
    let dir=str(store,"/",a.txt(a.sessions[1].kar_chat_id));
    let _=delete_file(str(dir,"/preferences.json"));
    let _=delete_file(str(dir,"/0"));
    let _=delete_file(str(store,"/latest"));
    let _=delete_dir(dir);
    let _=delete_dir(store);
}
fn controls() {
    let catalog=str("{\"models\":[{\"slug\":\"gpt-6.3-astra\",\"display_name\":\"GPT-6.3-Astra\",\"visibility\":\"list\",",
        "\"additional_speed_tiers\":[\"fast\"],\"context_window\":500000,\"max_context_window\":872000,",
        "\"supported_reasoning_levels\":[{\"effort\":\"low\"},{\"effort\":\"medium\"},{\"effort\":\"high\"},{\"effort\":\"xhigh\"}]}]}");
    check(kwrok::cli_catalog_response(app,7,catalog),"read model options");
    let id="gpt-6.3-astra";
    check(kwrok::choose_model(app,90,7,id,2000) && kwrok::model_choice_label(app,90)=="GPT-6.3 Astra","catalogue model name");
    app.model_anchor=kgpui::Rect {160,550,120,28};
    kwrok::begin_model_menu(app);
    mount();
    let root=rect(kwrok::MODEL_POPOVER);
    let fast=rect(72000000+kwrok::MODEL_FAST);
    let context=rect(72000000+kwrok::MODEL_CONTEXT);
    let effort=rect(72000000+kwrok::MODEL_EFFORT);
    check(root.h==153 && fast.y==root.y+6 && fast.w==218 && fast.h==32 &&
          context.y==fast.y+32 && effort.y==context.y+32,"model settings pitch");
    kwrok::menu_pointer(app,tree,effort.x+10,effort.y+16);
    mount();
    let sub=rect(kwrok::MODEL_CHOICES);
    check(sub.h==140 && sub.y==effort.y-6 && sub.x==root.x+226,"effort alignment");
    let high=rect(72000000+kwrok::MODEL_LEVEL+4);
    let hit=tree.hit_target(kgpui::Point {high.x+20,high.y+16});
    check(elements.element_action(tree,hit)==kwrok::MODEL_LEVEL+4,"effort row hit");
    action(kwrok::MODEL_LEVEL+4);
    check(app.model_menu_open && app.model_menu.control==kwrok::MODEL_EFFORT &&
        kwrok::model_badge(app,90,7,id)=="High","click failed to update badge in place");
    check(!kwrok::model_action(app,kwrok::MODEL_LEVEL+7,2000),"unsupported effort accepted");
    kwrok::menu_pointer(app,tree,context.x+10,context.y+16);
    mount();
    check(rect(kwrok::MODEL_CHOICES).h==76 && kwrok::element_rect(tree,72000000+kwrok::MODEL_LEVEL+4).w==0,
        "overlapping submenus");
    key("Down");
    key("Return");
    check(kwrok::model_tuning(app,90,7,id).context==872000,"keyboard context choice");
    key("Escape");
    check(app.model_menu_open && app.model_menu.control==0,"Escape skipped root");
    action(kwrok::MODEL_FAST);
    let badge=kwrok::model_badge(app,90,7,id);
    check(badge=="872K High Fast" && kwrok::model_tuning(app,91,7,id).fast==1 &&
          kwrok::model_tuning(app,90,7,"other").fast== -1 && kwrok::model_tuning(app,90,6,id).effort==0,
          "per-model tuning leaked across providers or IDs");
    var restored=kwrok::AppState {..};
    check(kwrok::load_default_state(restored) && kwrok::cli_catalog_response(restored,7,catalog) &&
        kwrok::model_badge(restored,91,7,id)==badge,"saved model preferences");
    key("Escape");
    kwrok::begin_model_menu(app);
    key("Down");
    key("Down");
    key("Down");
    key("Right");
    key("Up");
    key("Return");
    check(kwrok::model_tuning(app,90,7,id).effort==3,"keyboard effort selection");
    query("astra");
    check(app.model_menu.control==0 && app.model_menu.choices && kwrok::model_count(app)==1,"typing while tuning");
    check(kwrok::cli_catalog_response(app,7,"{\"models\":[{\"slug\":\"gpt-6.3-astra\",\"visibility\":\"list\"}]}"),
        "capability refresh");
    check(!kwrok::model_action(app,kwrok::MODEL_FAST,2010) && kwrok::model_badge(app,90,7,id).len==0,"stale options survived");
    kwrok::close_popovers(app);
}
fn slash_model_selection() {
    var a=kwrok::AppState {..};
    a.active_worktree_id=23;
    a.composer_session=91;
    a.active_editor_id=kwrok::ED_COMPOSER;
    a.worktrees.push(kwrok::WorktreeInfo {id:23,..});
    a.sessions.push(kwrok::SessionInfo {id:91,worktree_id:23,..});
    let _=kwrok::ensure_pane_tab(a,0,kwrok::PaneKind.Chat,"Chat",kwrok::ProviderKind.Anthropic,91,-1);
    a.provider_cfg.models[7]=a.put_txt("gpt-5.2-codex");
    a.runtimes.push(kwrok::DetectedRuntime {backend_id:7,available:true,cli_status:kwrok::CliStatus.SignedOut,..});
    kwrok::editor_set(kwrok::ED_COMPOSER,"/gpT");
    check(kwrok::slash_show(a,1) && kwrok::slash_menu.count==0,"signed out model in command menu");
    kwrok::slash_close(a,2);
    a.runtimes[0].cli_status=kwrok::CliStatus.SignedIn;
    check(kwrok::slash_show(a,3) && kwrok::slash_menu.count==1 &&
        kwrok::slash_menu.rows[0]>=kwrok::SLASH_MODEL_FIRST,"configured model missing from slash filter");
    let old=kwrok::slash_menu.package_action+kwrok::SKILL_MAX_COUNT;
    a.provider_cfg.models[7]=a.put_txt("gpt-replacement");
    check(!kwrok::handle_action(a,old,4) && kwrok::ed_composer.text=="/gpT","stale model changed draft");
    check(kwrok::settings_toggle_model(a,7) && kwrok::slash_show(a,5) &&
        kwrok::slash_menu.count==0,"hidden model in slash results");
    kwrok::slash_close(a,6);
    kwrok::editor_set(kwrok::ED_COMPOSER,"/g");
    check(kwrok::settings_toggle_model(a,7) && kwrok::slash_show(a,7) &&
        kwrok::slash_menu.rows[0]==11 && kwrok::slash_match_at("Grok","g")==0 &&
        kwrok::slash_match_at("搜索 Chat","chat")==7,"goal precedence or UTF-8 match offset");
    check(!kwrok::handle_action(a,old,8) &&
        kwrok::handle_action(a,kwrok::slash_menu.package_action+kwrok::SKILL_MAX_COUNT,9) &&
        a.txt(a.sessions[0].model)=="gpt-replacement" && kwrok::ed_composer.text.len==0 &&
        !kwrok::slash_menu.open && a.messages.len==0 && a.streams.len==0,"model shortcut must select without sending");
}
fn main() {
    kwrok::load_system_fonts(book);
    kwrok::init_editors();
    slash_model_selection();
    blank_chat_defaults();
    grok_models_fixture::test_grok_models();
    app.viewport_w=820;
    app.active_worktree_id=70;
    app.reduced_motion=true;
    app.worktrees.push(kwrok::WorktreeInfo {id:70,..});
    app.sessions.push(kwrok::SessionInfo {id:90,worktree_id:70,..});
    let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"Chat",kwrok::ProviderKind.Anthropic,90,-1);
    for b in 0..8 { app.runtimes.push(kwrok::DetectedRuntime {backend_id:b,available:b>=5,..}); }
    app.model_anchor=kgpui::Rect {420,241,140,28};
    app.viewport_h=540;
    configured_only();
    for b in 0..8 {
        app.runtimes[b].available=true;
        if b>=6 { app.runtimes[b].cli_status=kwrok::CliStatus.SignedIn; }
        if b>=5 { app.provider_cfg.models[b]=app.put_txt(kwrok::backend_default_model(b)); }
    }
    reference_layout();
    run_at(241);
    run_at(297);
    tab_then_click();
    keyboard();
    setup_and_selection();
    saved_model_with_chat_override();
    persisted_selection();
    app.viewport_h=820;
    app.model_anchor=kgpui::Rect {420,380,140,28};
    kwrok::begin_model_menu(app);
    for y in 380..412 {
        app.model_anchor.y=y;
        mount();
        check(app.model_menu.side>0,"flipped when crossing the old height threshold");
    }
    controls();
    check(app.streams.len==0 && app.messages.len==0,"a menu launched a model");
    kwrok::out_line("PASS two-level concrete model menu, provider setup, fixed search, scroll, editing, keyboard, resize and persistence");
}
