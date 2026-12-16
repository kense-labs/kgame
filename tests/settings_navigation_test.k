import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import kgpui.windows;
import gfx;
import ui from "../vendor/ui";
import kgame from "..";
import os;
import std;
import math;

// No window, native pointer, provider probing or real model request. Exercise
// the rendered KGPUI hit targets, keyboard handler and production dispatcher.
var host=desktop::Host {..};
var tree=kgpui::Tree {..};
var els=kgpui::Elements {..};
var ax=kgpui::Semantics {..};
var now:i64=100;
var clicks:i64=0;

fn check(ok:bool,why:const u8[:]) {
    if !ok { abort(why); }
}
fn mount(app:kgame::AppState&) {
    now+=300;
    kgame::settle_viewport(app,now);
    if app.reset_changes_scroll {
        let _=app.settings_scroll.scroll_to_top(tree);
        app.reset_changes_scroll=false;
    }
    let box=kgpui::Rect {0,0,app.viewport_w,app.viewport_h};
    check(els.render_elements(tree,host.state,box) { u =>
        kgame::build_root_ui(u,app);
        let _=u.measure_fonts(kgame::live_book.ui_faces,14,2);
    },"KGPUI layout");
    kgame::reveal_settings_row(app,tree);
    check(els.describe_elements(tree,host.state,ax),"KGPUI accessibility");
}
fn node(name:const u8[:]) -> kgpui::SemanticNode {
    var found=kgpui::SemanticNode {..};
    for n in ax.nodes {
        if ax.bytes[n.name..n.value]!=name { continue; }
        if els.element_action(tree,n.id)>0 { return n; }
        found=n;
    }
    found
}
fn target(app:kgame::AppState&,name:const u8[:]) -> kgpui::SemanticNode {
    let n=node(name);
    let r=n.bounds;
    check(n.id>0 && n.enabled && r.w>=15 && r.h>=15 && r.x>=0 && r.x+r.w<=app.viewport_w+0.1 &&
        r.y>=0 && r.y+r.h<=app.viewport_h+0.1,str("missing/clipped ",name," width ",app.viewport_w," at ",r.x,",",r.y," ",r.w,"×",r.h));
    check(tree.hit_target(kgpui::Point {r.x+r.w/2,r.y+r.h/2})==n.id,str("obscured ",name));
    n
}
fn click(app:kgame::AppState&,name:const u8[:],fraction:f32=0.5) {
    let n=target(app,name);
    let r=n.bounds;
    let x=r.x+r.w*fraction;
    let y=r.y+r.h/2;
    let _=kgpui::dispatch(host.state,tree.targets,kgpui::Input {x:x,y:y,down:true,..});
    check(host.state.capture==n.id,str("press ",name));
    let id=kgpui::dispatch(host.state,tree.targets,kgpui::Input {x:x,y:y,up:true,..});
    let act=els.element_action(tree,id);
    check(id==n.id && act>0 && kgame::ui_action(app,act,now),str("unhandled click ",name," action ",act));
    clicks++;
    mount(app);
}
fn key(app:kgame::AppState&,name:const u8[:],command:bool=false) {
    let event=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode(name) as i32,
        mods:if command { gfx::MOD_GUI } else { 0 },down:true,..};
    check(kgame::handle_shortcuts_and_events(app,host,tree,[event],false,now),str("key ",name));
    mount(app);
}
fn search(app:kgame::AppState&,q:const u8[:],expected:i64) {
    check(app.palette_open && app.active_editor_id==kgame::ED_SEARCH,"search not focused");
    kgame::editor_set(kgame::ED_SEARCH,q);
    kgame::picker_refresh(app);
    mount(app);
    if expected<0 {
        check(app.pick_rows.len==0 && app.palette_selected<0,str("unexpected results: ",q));
        return;
    }
    check(app.pick_rows.len>0 && app.palette_selected==0,str("no match: ",q));
    let actual=app.pick_rows[0].action;
    check(actual==expected,str("wrong best result for ",q," expected ",expected," got ",actual));
    if app.picker==kgame::Picker.Settings {
        for r in app.pick_rows {
            // Documentation opens the bundled README. It is the only
            // explicit link in Settings search, never a mutable preference.
            if r.action==kgame::SET_GUIDE {
                check(expected==kgame::SET_GUIDE && r.icon==kgame::ICON_BOOK &&
                    kgame::picker_text(app,r.label)==kgame::tr(app.zh_locale,"文档","Documentation") &&
                    kgame::picker_text(app,r.detail)==kgame::settings_group(app.zh_locale,2),
                    "unexpected documentation result");
            } else {
                check(kgame::settings_valid_target(app,r.action),"settings result would mutate state or open a hidden control");
            }
        }
    }
}
fn choose_first(app:kgame::AppState&) {
    let row=app.pick_rows[0];
    let name=str(kgame::picker_text(app,row.label),"  ",kgame::picker_text(app,row.detail));
    click(app,name);
    check(!app.palette_open,"picker stayed open");
}

fn check_row_edges(name:const u8[:],top:f32,bottom:f32) {
    let id=node(name).id;
    let found=tree.ids.get(id);
    guard found else { abort(str("missing row ",name)); }
    let row=els.records[found].element;
    let c=row.corners;
    check(row.has_hover && row.has_pressed && c.top_left==top && c.top_right==top &&
        c.bottom_left==bottom && c.bottom_right==bottom,str("highlight outside card ",name));
}

fn toast_geometry() {
    var app=kgame::AppState {viewport_w:320,viewport_h:540,..};
    let dark=app.dark_mode;
    let zh=app.zh_locale;
    for i in 0..2 {
        check(kgame::handle_action(app,kgame::ACT_TOGGLE_THEME,now) && app.dark_mode==(if i==0 { !dark } else { dark }) &&
            app.toast_text.len==0,"theme change should be silent");
        check(kgame::handle_action(app,kgame::ACT_TOGGLE_LANG,now) && app.zh_locale==(if i==0 { !zh } else { zh }) &&
            app.toast_text.len==0,"language change should be silent");
    }
    app.motion.cur_toast=1;
    let box=kgpui::Rect {0,0,app.viewport_w,app.viewport_h};
    for text in ["复制失败","A very long notification that should stay clear of the window edges and truncate"] {
        kgame::show_toast(app,text,text=="复制失败",now);
        kgame::paint_clear();
        kgame::reset_frame_uids();
        check(els.render_elements(tree,host.state,box) { u =>
            let root=u.child(-1,kgpui::div(1).flex_col().size_full());
            kgame::build_toast(u,root,app,kgame::dark_theme(),kgame::compute_effective_layout(app));
            let _=u.measure_fonts(kgame::live_book.ui_faces,14,2);
        },"toast fixture");
        check(els.records.len==3 && els.records[1].element.semantic_role==kgpui::Role.Status,
            "notification must contain only a text label, without a separate status dot");
        let notice=tree.nodes[1].bounds;
        let label=tree.nodes[2].bounds;
        check(notice.h==32 && notice.x>=16 && notice.x+notice.w<=box.w-18 &&
            label.x-notice.x>=10 && label.x+label.w<=notice.x+notice.w-10,
            "compact status spacing and narrow window clipping");
    }
}

fn browser_settings(app:kgame::AppState&) {
    check_row_edges("Check for Kgame updates automatically",0,16);
    check_row_edges("Reduced Motion",16,0);
    check_row_edges("Use in-app browser for web links",0,0);
    check_row_edges("Restore worktree layout on startup",0,16);
    let before=app.browser_links;
    check(before.local && !before.web && before.pull_request && app.restore_workspace,"link & restore defaults");
    let local=["http://localhost:3000","https://LOCALHOST/","http://127.0.0.1:7890","http://127.35.2.9/","https://[::1]:333/","http://[0:0:0:0:0:0:0:0001]/","https://localhost.:8080","http://127.0.0.1."];
    let pulls=["https://github.com/org/name/pull/42/files?x#L1","https://WWW.GITHUB.COM/a/b/pull/9?ref=changelog"];
    let web=["https://localhost.example/","https://127.evil/","https://github.com.evil/org/name/pull/12",
        "https://github.com/org/name/pull/4x","https://github.com/org/name/pull/3/../../issues/1","https://example.org/","https://github.com/org/name/issues/31"];
    let names=["Use in-app browser for localhost","Use in-app browser for web links",
        "Use in-app browser for PR links","Restore worktree layout on startup"];
    for name in names { click(app,name,0.96); }
    var loaded=kgame::AppState {..};
    check(kgame::apply_state_json(loaded,kgame::serialize_state_json(app)),"load browser settings");
    let after=loaded.browser_links;
    check(!after.local && after.web && !after.pull_request && !loaded.restore_workspace,"saved browser settings");
    let bare="http://[::1]:3000/demo]";
    check(kgame::chat_url_end(bare,0,bare.len)==bare.len-1,"IPv6 link truncated");
    for url in ["http://[::1","https://[::1]test","http://abc:123:45","https://[::1]:65536"] {
        check(kgame::chat_link_kind(url)==0 && !kgame::link_in_app(after,url),url);
    }
    for url in local { check(kgame::link_in_app(before,url) && !kgame::link_in_app(after,url),url); }
    for url in pulls { check(kgame::link_in_app(before,url) && !kgame::link_in_app(after,url),url); }
    for url in web { check(!kgame::link_in_app(before,url) && kgame::link_in_app(after,url),url); }
    for url in ["https://someone@localhost/","file:///etc","ftp://github.com/x/y/pull/127"] {
        check(!kgame::link_in_app(before,url) && !kgame::link_in_app(after,url),url);
    }
    for name in names { click(app,name); }
    click(app,"Search Settings");
    search(app,"localhost",kgame::SET_GENERAL+4);
    key(app,"Return");
    check(app.browser_links.local && app.restore_workspace && !app.palette_open &&
        kgame::settings_current_page(app).id==kgame::SET_GENERAL,"link search mutated settings");
    kgame::out_line("PASS browser link routes, search and restore settings round-trip");
}
fn layout_sweep(app:kgame::AppState&) {
    app.native_titlebar_active=true;
    app.viewport_h=940;
    check(kgame::handle_action(app,kgame::SET_APPEARANCE,now),"settings page");
    for zh in [true,false] {
        app.zh_locale=zh;
        app.dark_mode=zh;
        for width in [320,400,635,636,720,768,900,1000,1280,1600] {
            app.viewport_w=width;
            mount(app);
            let back=target(app,"Back to App");
            let search=target(app,"Search Settings");
            let col=kgame::element_rect(tree,kgame::SETTINGS_COLUMN);
            let panel=kgame::element_rect(tree,kgame::SETTINGS_FRAME);
            let sw=target(app,"Dark Theme");
            check(sw.role==kgpui::Role.Switch && sw.checked==(if zh { 1 } else { 0 }) && sw.bounds.w>=244,"switch state/width");
            let expected=if width<684 { width } else { min(1200,width-48) };
            check(col.w<=680.1 && col.w>=256 && search.bounds.h==32 && panel.w==expected,"settings scale");
            check(panel.x*2+panel.w==width && panel.y*2+panel.h==940,"centered settings panel");
            check(node("Chat Composer").id==0 && node("Choose workspace").id==0,"workspace controls active behind settings");
            if width<636 {
                check(back.bounds.x>=76 && node("Settings: Agents").id==0,"compact title bar");
                click(app,"Settings categories");
                check(target(app,"Settings: Appearance").aria.selected==1,"compact selected section");
                for page in kgame::settings_pages {
                    if kgame::settings_parent(page.id)==page.id { let _=target(app,page.ax); }
                }
                let _=target(app,"Settings: Documentation");
                click(app,"Settings: Appearance");
            } else {
                let nav=target(app,"Settings: Appearance");
                check(nav.aria.selected==1 && nav.bounds.h==32 && nav.bounds.w>=200,"sidebar selection and density");
                for page in kgame::settings_pages {
                    if kgame::settings_parent(page.id)==page.id { let _=target(app,page.ax); }
                }
                let _=target(app,"Settings: Documentation");
            }
            if width==1280 {
                check(panel.w==1200 && panel.h==800 && search.bounds.w==216,"settings dimensions");
                let ids=[kgame::SET_GENERAL,kgame::SET_APPEARANCE,kgame::SET_CHAT,kgame::SET_CONVERSATIONS,
                    kgame::SET_MODELS,kgame::SET_REMOTE,kgame::SET_SOURCE,kgame::SET_INTELLIGENCE,
                    kgame::SET_USAGE,kgame::SET_BETA,kgame::SET_GUIDE];
                let offsets=[50,83,127,160,193,226,259,292,336,369,402];
                for i in ids.len {
                    let r=kgame::element_rect(tree,ids[i]);
                    check(r.x==search.bounds.x-4 && r.y==search.bounds.y+offsets[i] && r.w==224 && r.h==32,
                        str("settings rail row ",i," ",r.x,",",r.y," at ",search.bounds.x,",",search.bounds.y));
                }
                check(back.bounds.w==28 && back.bounds.h==28 && back.bounds.x>panel.x+1150,"close button position");
            }
        }
    }
    // Verify real pointer dispatch and exclusive selection for every page
    // in the reference rail. The last entry is an external document link.
    for index in kgame::settings_pages.len {
        let selected=kgame::settings_pages[index].id;
        if kgame::settings_parent(selected)!=selected { continue; }
        let name=str(kgame::settings_pages[index].ax);
        click(app,name);
        check(kgame::settings_current_page(app).id==selected,str("wrong page for ",name));
        for peer in kgame::settings_pages {
            if kgame::settings_parent(peer.id)!=peer.id { continue; }
            check((target(app,peer.ax).aria.selected==1)==(peer.id==selected),str("selection ",peer.ax));
        }
        check(target(app,"Settings: Documentation").aria.selected!=1,"link cannot be a selected page");
    }
    app.viewport_h=380;
    mount(app);
    mount(app);
    let _=target(app,"Settings: Beta");
    app.viewport_w=380;
    mount(app);
    click(app,"Settings categories");
    mount(app);
    let _=target(app,"Settings: Beta");
    let rail=kgpui::scroll_handle(kgame::SETTINGS_SCROLL);
    let _=rail.set_offset(tree,kgpui::Point {0,0});
    mount(app);
    check(rail.offset(tree).y==0,"selection forced category scroll back");
    click(app,"Settings: General");
    app.viewport_w=1280;
    app.viewport_h=940;
    mount(app);
    kgame::out_line("PASS 10 selected settings categories, separate documentation link, resize and compact scroll");
    let account=kgame::element_rect(tree,kgame::SET_GENERAL+1);
    check(account.w==678 && account.h==52,"account card geometry");
    let origin=target(app,"Search Settings").bounds;
    check(account.x-origin.x==369 && account.y-origin.y==81,"wide general column anchor");
    for i in 0..3 {
        let pref=kgame::element_rect(tree,kgame::SET_GENERAL+4+i);
        check(pref.w==678 && pref.h==45 && pref.y-origin.y==500+46*i,"general link rows");
    }
    browser_settings(app);
    let update=target(app,"Check for Updates").bounds;
    check(update.h==28 && update.w>=48 && update.y<account.y+160,"update button in version row");
    let auto=target(app,"Check for Kgame updates automatically").bounds;
    check(auto.y>update.y && auto.y<update.y+106 && node("Dark Theme").id==0,
        "automatic checks belong with version, appearance controls belong in Appearance");
    check(kgame::release_number("0.10.0")>kgame::release_number("0.9.21") &&
        kgame::release_number("01.2.3")<0 && kgame::release_number("0.3.2-beta")<0 &&
        kgame::release_number("0.0.1/..")<0 && kgame::release_number("1.0")<0,"stable update version order");
    check_update_states(app);
    check(app.check_updates && app.auto_cli_updates,"updates initially enabled");
    click(app,"Search Settings");
    search(app,"自动检查更新",kgame::SET_GENERAL+8);
    key(app,"Return");
    mount(app);
    click(app,"Check for Kgame updates automatically");
    // The app switch is now next to the version. Reveal the independent
    // CLI preference lower down before dispatching a real pointer click.
    click(app,"Search Settings");
    search(app,"自动更新 Kgame 管理的 CLI",kgame::SET_GENERAL+9);
    key(app,"Return");
    mount(app);
    click(app,"Automatically update managed CLIs");
    check(!app.check_updates && !app.auto_cli_updates,"independent update preferences");
    var prefs=kgame::AppState {..};
    check(kgame::apply_state_json(prefs,kgame::serialize_state_json(app)) && !prefs.check_updates && !prefs.auto_cli_updates,
        "update preferences survive restart");
    click(app,"View keyboard shortcuts");
    check(kgame::settings_current_page(app).id==kgame::SET_KEYS,"keyboard link");
    click(app,"Settings: Model Usage");
    check(node("Worktree token usage").id>0,"model usage summary");
    let _=target(app,"Usage model settings");
    click(app,"Settings: Beta");
    let _=target(app,"Beta CLI settings");
    click(app,"Beta remote settings");
    check(kgame::settings_current_page(app).id==kgame::SET_REMOTE,"remote link");
    check(kgame::settings_document_path("/Apps/Kgame.app/Contents/MacOS/Kgame",true)=="/Apps/Kgame.app/Contents/Resources/README.zh.md" &&
          kgame::settings_document_path("/tmp/work/kgame",false).len==0,"documentation destination");
    click(app,"Settings: Remote Control");
    let _=target(app,"Toggle Mobile Companion");
    click(app,"Settings: Chat");
    click(app,"Chat voice settings");
    check(app.settings_section==kgame::SettingsSection.Voice,"chat to voice link");
    key(app,"Escape");
    check(app.top_view==kgame::TopView.Workspace,"Escape did not close settings");
    check(kgame::handle_action(app,kgame::ACT_NAV_AUTOMATIONS,now),"open automations");
    key(app,"Comma",true);
    check(app.top_view==kgame::TopView.Settings,"open settings from automations");
    key(app,"Escape");
    check(app.top_view==kgame::TopView.Automations,"Escape discarded prior page");
    check(kgame::handle_action(app,kgame::ACT_NAV_WORKSPACE,now) &&
          kgame::handle_action(app,kgame::SET_APPEARANCE,now),"restore workspace");
    kgame::out_line("PASS centered settings, 20 bilingual layouts, navigation, keyboard dismissal and return to origin");
}

fn settings_search(app:kgame::AppState&) {
    app.viewport_w=320;
    app.viewport_h=440;
    mount(app);
    click(app,"Back to App");
    key(app,"K",true);
    check(app.picker==kgame::Picker.All,"workbench ⌘K");
    search(app,"settings agents",kgame::SET_CHAT);
    key(app,"Return");
    check(app.top_view==kgame::TopView.Settings && app.settings_section==kgame::SettingsSection.Chat &&
        !app.palette_open && !app.pty_focused && app.active_editor_id==kgame::ED_NONE,"global agents link");
    click(app,"Search Settings");
    check(app.picker==kgame::Picker.Settings,"scoped search");
    app.viewport_h=760;
    mount(app);
    key(app,"Up");
    let last=app.pick_rows.len-1;
    check(app.palette_selected==last,"Up did not wrap to the last settings result");
    app.viewport_h=440;
    mount(app);
    let results=kgame::element_rect(tree,9329);
    let bottom=kgame::element_rect(tree,9330+kgame::picker_capacity(app)-1);
    check(app.palette_selected==last && app.pick_scroll==(last+1-kgame::picker_capacity(app))*36.0 &&
        bottom.h==34 && abs(bottom.y+bottom.h-results.y-results.h)<=0.5,
        "resize hid the settings result targeted by Return");
    key(app,"Down");
    check(app.palette_selected==0 && app.pick_scroll==0,"Down failed to reveal first result after resize");
    let row=kgame::element_rect(tree,9332);
    check(row.h==34 && row.w>120,"missing settings row");
    let hover=gfx::Event {kind:gfx::EVENT_MOUSE_MOTION,x:row.x+20,y:row.y+16,..};
    check(kgame::handle_shortcuts_and_events(app,host,tree,[hover],false,now) &&
        app.palette_selected==2,"pointer highlight did not follow row");
    let fine=gfx::Event {kind:gfx::EVENT_MOUSE_WHEEL,y: -0.125,..};
    check(kgame::handle_shortcuts_and_events(app,host,tree,[fine],false,now),"small trackpad delta");
    mount(app);
    let moved=kgame::element_rect(tree,9332);
    check(abs(row.y-moved.y-4.5)<=0.5 && app.palette_selected==2,"wheel stepped or wrapped selection");
    let coast=gfx::Event {kind:gfx::EVENT_MOUSE_WHEEL,y: -50,..};
    let _=kgame::handle_shortcuts_and_events(app,host,tree,[coast,coast],false,now);
    mount(app);
    check(kgame::picker_start(app)+kgame::picker_capacity(app)==app.pick_rows.len,"momentum missed settings bottom");
    kgame::out_line("PASS settings trackpad fractional movement and bottom clamp");
    search(app,"文档",kgame::SET_GUIDE);
    search(app,"documentation",kgame::SET_GUIDE);
    search(app,"no-such-setting-000",-1);
    check(!kgame::ui_action(app,kgame::ACT_PICK_ROW,now),"empty results executed");
    search(app,"GitHub PR",kgame::SET_GENERAL+6);
    search(app,"GitHub",kgame::SET_GENERAL+1);
    search(app,"使用 GitHub 登录",kgame::SET_GENERAL+1);
    choose_first(app);
    check(!app.github_login_open && node("Sign in with GitHub").id>0,"account search should reveal the sign-in card");
    app.github_account.signed_in=true;
    app.github_account.login=app.put_txt("fixture");
    key(app,"K",true);
    search(app,"GitHub sign out",kgame::SET_GENERAL+1);
    search(app,"退出登录",kgame::SET_GENERAL+1);
    key(app,"Return");
    check(app.github_account.signed_in && node("Open GitHub Profile").id>0,"account search signed out the user");
    app.github_account=kgame::GitHubAccount {..};
    click(app,"Search Settings");
    search(app,"voice  speech-rate",kgame::SET_VOICE+2);
    let speed=app.chat.speed;
    choose_first(app);
    check(app.chat.speed==speed && node("Speech rate 1.5×").id>0,"search changed speed instead of revealing");
    click(app,"Speech rate 1.5×");
    check(app.chat.speed==3 && node("Speech rate 1.5×").checked==1,"radio selection");
    key(app,"K",true);
    search(app,"回车",kgame::SET_CHAT+1);
    key(app,"Return");
    check(!app.submit_with_mod,"search triggered a toggle");
    click(app,"Use Command Enter to submit",0.12);
    check(app.submit_with_mod,"switch label not clickable");
    key(app,"K",true);
    search(app,"keyboard shortcuts toggle model menu",kgame::SET_KEYS+kgame::settings_keys.len);
    choose_first(app);
    check(app.settings_scroll.offset(tree).y< -200 && node("Toggle Model Menu").id>0,"last shortcut not revealed");
    let _=app.settings_scroll.set_offset(tree,kgpui::Point {0,0});
    mount(app);
    check(app.settings_scroll.offset(tree).y==0,"search continually forced scroll");
    key(app,"K",true);
    search(app,"file after a pause",kgame::SET_EDITOR+1);
    search(app,"after a pause",kgame::SET_EDITOR+1);
    key(app,"Return");
    check(app.auto_save && app.settings_scroll.offset(tree).y==0,"settings page reset");
    click(app,"Autosave",0.94);
    check(!app.auto_save,"autosave toggle");
    click(app,"Search Settings");
    search(app,"DIFF   word_wrap",kgame::SET_SOURCE+1);
    choose_first(app);
    check(!app.review.wrap,"read-only search");
    click(app,"Diff word wrap");
    check(app.review.wrap,"diff action");
    key(app,"K",true);
    search(app,"appearance",kgame::SET_APPEARANCE);
    kgame::editor_set(kgame::ED_SEARCH,"聊天");
    check(!kgame::ui_action(app,kgame::ACT_PICK_ROW,now) && app.palette_open,"stale result opened");
    search(app,"中文界面",kgame::SET_APPEARANCE+2);
    choose_first(app);
    click(app,"Chinese UI");
    check(app.zh_locale,"language switch");
    key(app,"K",true);
    search(app,"full width chat",kgame::SET_APPEARANCE+4);
    search(app,"全宽聊天",kgame::SET_APPEARANCE+4);
    choose_first(app);
    let width_switch=target(app,"Full Width Chat");
    check(!app.full_width_chat && width_switch.role==kgpui::Role.Switch && width_switch.checked==0,
        "full width chat should stay off until clicked");
    click(app,"Full Width Chat",0.94);
    check(app.full_width_chat && target(app,"Full Width Chat").checked==1,"enable full width chat");
    key(app,"K",true);
    search(app,"reduce-motion",kgame::SET_APPEARANCE+3);
    search(app,"快捷键",kgame::SET_KEYS);
    search(app,"⌘K",kgame::SET_KEYS+2);
    key(app,"Escape");
    check(!app.palette_open && app.active_editor_id==kgame::ED_NONE,"restore after Escape");
    var saved=kgame::AppState {..};
    check(kgame::load_default_state(saved) && saved.zh_locale && saved.chat.speed==3 && saved.submit_with_mod &&
        !saved.auto_save && saved.review.wrap && saved.full_width_chat,"preferences did not survive reload");
    click(app,"Full Width Chat",0.12);
    check(!app.full_width_chat && kgame::load_default_state(saved) && !saved.full_width_chat,
        "disabling full width chat did not survive reload");
    kgame::out_line("PASS global/scoped ⌘K, Enter and pointer results, aliases, one-shot reveal, stale/empty guards and persisted switches");
}

fn provider_hover() {
    let th=kgame::dark_theme();
    let surface:f32=kgame::settings_surface(th).ink.r;
    let active:f32=th.bg_active.ink.r;
    let hover:f32=th.bg_hover.ink.r;
    let end=surface+(hover-surface)*th.bg_hover.alpha;
    for t in [0.0,0.25,0.5,0.75,1.0] {
        let fill=kgame::button_hover_fill(th.bg_active,th.bg_hover,t as f32);
        let red:f32=fill.ink.r;
        let shown=surface+(red-surface)*fill.alpha;
        check(abs(shown-(active+(end-active)*t))<=0.6,"provider hover color flashed during transition");
    }
}

fn models_and_projects(app:kgame::AppState&,repo:const u8[:]) {
    provider_hover();
    app.viewport_w=1280;
    app.viewport_h=940;
    app.zh_locale=false;
    for b in 0..kgame::BACKEND_COUNT {
        app.runtimes.push(kgame::DetectedRuntime {backend_id:b,name:app.put_txt(kgame::backend_name(b)),..});
    }
    mount(app);
    click(app,"Settings: AI Providers");
    let providers=node("AI Providers").bounds;
    let guide=target(app,"Install Codex CLI");
    let cli=target(app,"Select Provider: Codex CLI").bounds;
    check(target(app,"Install Claude CLI").id>0 && guide.bounds.x>=cli.x+cli.w &&
        guide.bounds.x+guide.bounds.w<providers.x+providers.w,"CLI actions clipped or inside provider selection");
    var rows=0;
    for rec in els.records {
        let item=rec.element;
        if item.id<kgame::SET_MODELS+10 || item.id>=kgame::SET_MODELS+10+kgame::BACKEND_COUNT { continue; }
        let bounds=kgame::element_rect(tree,item.id);
        check(item.has_hover && item.corners.top_left>=12 && item.corners.bottom_right>=12 &&
            bounds.x>=providers.x+4 && bounds.x+bounds.w<=providers.x+providers.w-4 &&
            bounds.y>=providers.y+4 && bounds.y+bounds.h<=providers.y+providers.h-4,"provider highlight overflow");
        rows++;
    }
    check(rows==kgame::BACKEND_COUNT && !kgame::ui_action(app,kgame::CLI_LOGIN+7,now),"missing provider rows or missing binary accepted");
    click(app,"Search Settings");
    search(app,"api key",kgame::SET_MODELS+1);
    choose_first(app);
    click(app,"API Key");
    kgame::editor_set(kgame::ED_API_KEY,"never-index-this-fixture");
    mount(app);
    check(!node("Rescan Providers").enabled && !node("Select Provider: OpenAI").enabled,"unsaved form may be discarded");
    key(app,"K",true);
    search(app,"never-index-this-fixture",-1);
    search(app,"openai",kgame::SET_MODELS+11);
    choose_first(app);
    check(app.provider_cfg.active_backend==0 && kgame::ed_api_key.text=="never-index-this-fixture","search selected a provider or erased edits");
    click(app,"Select Provider: Anthropic");
    check(kgame::ed_api_key.text=="never-index-this-fixture","active provider click erased draft");
    click(app,"Settings: General");
    click(app,"Settings: Editor & Terminal");
    check(app.active_editor_id==kgame::ED_NONE && target(app,"Open Terminal").id>0,"hidden editor retained focus");
    click(app,"Settings: AI Providers");
    check(kgame::ed_api_key.text=="never-index-this-fixture","provider form lost on tab switch");
    key(app,"K",true);
    search(app,"model id",kgame::SET_MODELS+2);
    key(app,"Return");
    click(app,"Discard changes");
    check(kgame::ed_api_key.text.len==0 && !node("Test Live Stream").enabled,"test enabled without configuration");
    // HOME is the temporary fixture root. Merely viewing a signed-in
    // runtime must not opt in, switch defaults or create providers.json.
    let config=kgame::kgame_providers_path();
    app.runtimes[6].cli_status=kgame::CliStatus.SignedIn;
    app.runtimes[6].bin_path=app.put_txt("/fixture/claude");
    app.runtimes[6].available=true;
    click(app,"Settings: AI Providers");
    click(app,"Select Provider: Claude CLI");
    check(kgame::settings_backend(app)==6 && app.provider_cfg.active_backend==0 && !app.provider_cfg.chosen &&
        kgame::provider_cli_needs_model(app,6) && !kgame::model_configured(app,6) && !file_exists(config) &&
        !node("Test Live Stream").enabled && !kgame::ui_action(app,kgame::ACT_TEST_PROVIDER,now),
        "viewing a provider changed the default, enabled a CLI, or allowed a stale test");
    click(app,"Settings: General");
    click(app,"Settings: AI Providers");
    check(kgame::settings_backend(app)==6 && kgame::ed_model.text==kgame::backend_default_model(6),
        "provider draft changed on section navigation");
    kgame::editor_set(kgame::ED_MODEL,"draft-model");
    mount(app);
    check(!kgame::ui_action(app,kgame::ACT_SET_BACKEND_BASE+1,now) && kgame::ed_model.text=="draft-model",
        "a delayed row click discarded an edited provider");
    click(app,"Discard changes");
    check(kgame::settings_backend(app)==0 && !kgame::model_configured(app,6) && !file_exists(config),
        "discard applied a provider selection");
    click(app,"Settings: AI Providers");
    click(app,"Select Provider: Claude CLI");
    kgame::editor_set(kgame::ED_MODEL,"fixture-model");
    mount(app);
    click(app,"Save Config");
    var saved:u8[>..]=[];
    check(app.provider_cfg.active_backend==6 && app.provider_cfg.chosen && kgame::model_configured(app,6) &&
        kgame::configured_model(app,6)=="fixture-model" && read_file(config,saved) &&
        kgame::str_contains_ci(saved,"\"active_backend\": 6") && kgame::str_contains_ci(saved,"fixture-model") &&
        !kgame::str_contains_ci(saved,"never-index-this-fixture"),"explicit save lost the draft or mixed provider fields");
    let original=app.active_worktree_id;
    click(app,"Settings: Code Intelligence");
    click(app,"Refresh file index");
    check(app.index_owner==original && app.index_dirs.len>0,"rebuild local worktree index");
    while kgame::index_step(app) {}
    mount(app);
    check(app.index_next==app.index_dirs.len && app.index_owner==original,"index did not complete");
    click(app,"Settings Project: Other");
    check(app.active_worktree_id==original && node(str("Open worktree: ",repo)).id==0,"project row opened global board");
    key(app,"K",true);
    search(app,"Fixture",kgame::SET_PROJECT+app.projects[0].id);
    choose_first(app);
    click(app,str("Open worktree: ",repo));
    check(app.top_view==kgame::TopView.Workspace && app.active_worktree_id==original,"project worktree click");
    check(app.streams.len==0 && app.terminals.len==0,"settings launched a process");
    kgame::out_line("PASS provider form isolation, hidden editor focus, named project routing and inactive controls");
}

fn model_settings_interactions() {
    var app=kgame::AppState {..};
    app.viewport_w=1280;
    app.viewport_h=940;
    app.reduced_motion=true;
    app.zh_locale=true;
    for b in 0..2 {
        kgame::set_provider_key_for_backend(app,b,"fixture-only");
        app.runtimes.push(kgame::DetectedRuntime {backend_id:b,name:app.put_txt(kgame::backend_name(b)),available:true,..});
    }
    app.provider_cfg.active_backend=0;
    app.provider_cfg.active_model=app.put_txt("Alpha");
    app.provider_cfg.models[1]=app.put_txt("Beta");
    check(kgame::settings_action(app,kgame::SET_MODELS,now),"open model settings");
    mount(app);
    let defaults=node("Default models").bounds;
    let a=target(app,"Default model").bounds;
    let b=target(app,"Default Explore model").bounds;
    check(defaults.w==680 && a.h==28 && b.h==28 && b.y-a.y>=67 && b.y-a.y<=69,"model defaults geometry");
    click(app,"Default model");
    click(app,"Choose model: Anthropic Alpha");
    check(kgame::settings_default_slot(app)==0,"select default model");
    click(app,"Default Explore model");
    key(app,"Up");
    key(app,"Return");
    check(kgame::settings_explore_slot(app)==1,"select Explore model");
    click(app,"Default model");
    key(app,"Escape");
    check(app.top_view==kgame::TopView.Settings && kgame::settings_location.models.popup==0,"Escape closed the page");
    let first=target(app,"Toggle model: Anthropic Alpha").bounds;
    let second=target(app,"Toggle model: OpenAI Beta").bounds;
    check(second.y-first.y==44 && first.h==43,"model row geometry");
    click(app,"Toggle model: OpenAI Beta");
    check(!kgame::settings_model_enabled(app,1) && kgame::settings_explore_slot(app)== -1 &&
        kgame::settings_default_slot(app)==0,"switch affected an unrelated default");
    click(app,"Toggle model: OpenAI Beta");
    click(app,"Add or search models");
    kgame::editor_set(kgame::ED_SETTINGS_MODEL,"Gamma");
    check(!kgame::ui_action(app,kgame::MODEL_SETTINGS_TOGGLE+1,now),"stale search action");
    mount(app);
    check(node("Toggle model: OpenAI Beta").id==0,"search did not filter models");
    click(app,"Add model to OpenAI");
    check(target(app,"Toggle model: OpenAI Gamma").id>0,"added model did not appear");
    click(app,"Clear model search");
    click(app,"Use API key: OpenAI");
    check(!kgame::settings_api_enabled(app,1) && node("Toggle model: OpenAI Gamma").id==0 &&
        kgame::provider_key_for_backend(app,1)=="fixture-only","switch should disable API without deleting key");
    click(app,"Use API key: OpenAI");
    for i in 0..10 {
        check(kgame::settings_add_model(app,i%2,str("Extra",i)),"create long catalog");
    }
    mount(app);
    check(node("Toggle model: OpenAI Extra9").id==0,"catalog not collapsed initially");
    tree.reveal(kgame::MODEL_SETTINGS_MORE);
    mount(app);
    click(app,"Show more models");
    check(node("Toggle model: OpenAI Extra9").id>0,"expanded catalog missing final entry");
    tree.reveal(kgame::MODEL_SETTINGS_API+4);
    mount(app);
    click(app,"Use API key: Gemini");
    check(kgame::settings_backend(app)==4 && app.active_editor_id==kgame::ED_API_KEY &&
        kgame::settings_visible_field(4,kgame::SET_MODELS+3) && !kgame::settings_api_enabled(app,4),
        "missing-key toggle must reveal the Gemini configuration");
    kgame::out_line("PASS model defaults, Explore, search, add, collapse, switches and API configuration");
}

fn navigation_spacing(book:kgame::FontBook&) {
    let zh="源代码管理";
    let dir=kgpui::Direction.Ltr;
    for scale in [1,2] {
        let size=14.0*scale;
        let gap=kgame::NAV_LETTER_SPACING*scale;
        var normal=kgpui::LabelLayout {..};
        var nav=kgpui::LabelLayout {..};
        check(normal.layout_weighted(book.ui_faces,zh,size,418) &&
              nav.layout_weighted(book.ui_faces,zh,size,418,-1,dir,gap) &&
              nav.glyphs.len==5 && nav.stops.len==6,"shape navigation label");
        check(abs(nav.width-normal.width-4*gap)<0.01 && abs(nav.label_caret(zh.len)-nav.width)<0.01,
            "tracking changed outer bearing or lost final caret");
        for i in 5 {
            check(abs(nav.glyphs[i].x-normal.glyphs[i].x-i*gap)<0.01,"navigation glyph spacing");
        }
        let limit=nav.width+0.02;
        check(nav.layout_weighted(book.ui_faces,zh,size,418,limit,dir,gap) && !nav.truncated &&
            normal.layout_weighted(book.ui_faces,zh,size,418,limit,dir) && normal.truncated,
            "ellipsis must measure the spaced label");
        check(nav.layout_weighted(book.ui_faces,zh,size,418,limit*0.72,dir,gap) &&
              nav.truncated && nav.visible>0 && nav.visible%3==0 && nav.width<=limit*0.72,
            "narrow rail must elide complete characters");
        let combined="é中";
        check(normal.layout_weighted(book.ui_faces,combined,size,500) &&
              nav.layout_weighted(book.ui_faces,combined,size,500,-1,dir,gap) &&
              nav.stops.len==3 && abs(nav.width-normal.width-gap)<0.01,
            "spacing split a combining sequence");
    }
    var scene=kgpui::Scene {..};
    let box=kgpui::Rect {0,0,224,32};
    scene.label(box,box,kgpui::gray(185),zh,14,true,true,false,418,false,kgame::NAV_LETTER_SPACING);
    scene.label(box,box,kgpui::gray(185),"Plain",14);
    kgpui::scale_paint_group(scene,0,box,2);
    var bytes:u8[>..]=[];
    var restored=kgpui::Scene {..};
    check(windows::encode_scene(scene,bytes) && windows::decode_scene(bytes,restored) &&
          restored.commands.len==2,"round-trip spaced and unspaced labels");
    for i in 2 {
        match restored.commands[i].paint {
            Text t => check(t.size==28 && t.spacing==(if i==0 { 2*kgame::NAV_LETTER_SPACING } else { 0.0 }),"2x letter spacing"),
            _ => abort("lost navigation label"),
        }
    }
    kgame::out_line("PASS navigation tracking at 1x/2x, caret stops, ellipsis, combining marks and scene transport");
}

// Repaint the mounted settings page without input, layout or process output.
fn update_dots(app:kgame::AppState&,button:kgpui::Rect,ms:i64) -> i64, f32 {
    app.motion.now_ms=ms;
    var scene=kgpui::Scene {..};
    check(kgame::paint_kgame_scene(app,kgame::live_book,tree,els,host.state,scene,2),"idle settings repaint");
    var count=0;
    var mask=0;
    var first:f32=0;
    for cmd in scene.commands {
        match cmd.paint {
            Ellipse => {
                if !kgpui::inside(button,cmd.rect.x,cmd.rect.y) { continue; }
                if count==0 { first=cmd.opacity; }
                if cmd.opacity>0.5 { mask|=1<<count; }
                count++;
            },
            _ => {},
        }
    }
    check(count==9,"update button must paint nine dots");
    return mask,first;
}

fn check_update_spinner(app:kgame::AppState&,label:const u8[:]) {
    let reduced=app.reduced_motion;
    let focused=app.window_focused;
    let pid=kgame::updates.pid;
    kgame::updates.pid=1; // Only mount the busy button. No process is started or polled.
    mount(app);
    kgame::updates.pid=pid;
    let button=node(label);
    check(button.id==kgame::SET_UPDATE && button.busy && !button.enabled,str("missing busy button ",label));
    for active in [true,false] {
        app.window_focused=active;
        app.reduced_motion=false;
        let start,_=update_dots(app,button.bounds,0);
        let next,_=update_dots(app,button.bounds,180);
        check(start!=next,str("frozen update indicator ",label));
        app.reduced_motion=true;
        let still,bright=update_dots(app,button.bounds,1400);
        let dimmed,dim=update_dots(app,button.bounds,2100);
        check(still==dimmed && bright>dim+0.25,str("missing stationary update pulse ",label));
    }
    app.reduced_motion=reduced;
    app.window_focused=focused;
    app.motion.now_ms=now;
}

fn check_update_states(app:kgame::AppState&) {
    let saved_locale=app.zh_locale;
    app.zh_locale=true;
    let saved_profile=kgame::serialize_state_json(app);
    kgame::updates.backend=kgame::UPDATE_CHECK;
    kgame::updates.manual=true;
    kgame::updates.stage=kgame::UpdateStage.Checking;
    check_update_spinner(app,"Checking…");
    kgame::updates.reply.clear();
    kgame::updates.reply.append(kgame::KGAME_VERSION);
    kgame::update_finish(app,true,now);
    mount(app);
    let current=target(app,"Check for Updates");
    check(kgame::updates.stage==kgame::UpdateStage.Current && kgame::updates.available.len==0 &&
        current.bounds.h==28 && current.bounds.w==49.5 &&
        kgame::composer_hint_action(kgame::SET_UPDATE)==kgame::SET_UPDATE &&
        kgame::composer_hint_label(app,kgame::SET_UPDATE)=="没有可用的更新","current version and hint");
    kgame::updates.reply.clear();
    kgame::updates.reply.append("8.1.2\n");
    kgame::update_finish(app,true,now);
    mount(app);
    let download=target(app,"Download Update");
    check(download.bounds==current.bounds && kgame::updates.stage==kgame::UpdateStage.Available &&
        kgame::updates.available=="8.1.2" && kgame::composer_hint_action(kgame::SET_UPDATE)==0,"available release replaces disabled hint");
    // The isolated suite is offline. A click must not leave the app or lose
    // the selected version, even if no executable updater is packaged.
    click(app,"Download Update");
    check(kgame::updates.error==kgame::UpdateError.Failed && kgame::updates.available=="8.1.2","missing installer must be retryable");
    kgame::updates.backend=kgame::UPDATE_PREPARE;
    kgame::updates.stage=kgame::UpdateStage.Downloading;
    kgame::updates.error=kgame::UpdateError.None;
    check_update_spinner(app,"Downloading…");
    kgame::updates.reply.clear();
    kgame::updates.reply.append("veri");
    check(!kgame::update_output(app),"partial line not a complete signal");
    kgame::updates.reply.append("fying\nready\n");
    check(kgame::update_output(app) && kgame::updates.stage==kgame::UpdateStage.Verifying &&
        kgame::updates.reply=="ready\n","consume coalesced verification progress exactly once");
    kgame::update_finish(app,true,now);
    mount(app);
    check(kgame::updates.stage==kgame::UpdateStage.Ready && target(app,"Restart to Update").bounds.h==28,"verified update waits for restart");
    let dirty=app.editor_file_dirty;
    app.editor_file_dirty=true;
    click(app,"Restart to Update");
    check(!kgame::updates.restart && kgame::updates.error==kgame::UpdateError.Draft &&
        kgame::updates.stage==kgame::UpdateStage.Ready,"unsaved document prevents restart");
    app.editor_file_dirty=dirty;
    kgame::updates.backend=kgame::UPDATE_INSTALL;
    kgame::updates.reply.clear();
    kgame::updates.reply.append("invalid\n");
    kgame::update_finish(app,false,now);
    check(kgame::updates.error==kgame::UpdateError.Invalid && !kgame::updates.restart &&
        kgame::updates.stage==kgame::UpdateStage.Available,"stale signature prevents restart");
    kgame::updates.backend=kgame::UPDATE_PREPARE;
    kgame::updates.reply.clear();
    kgame::updates.reply.append("timeout\n");
    kgame::update_finish(app,false,now);
    check(kgame::updates.error==kgame::UpdateError.Timeout && kgame::updates.available=="8.1.2" &&
          kgame::updates.stage==kgame::UpdateStage.Available,"timeout allows retrying the same download");
    kgame::updates.reply.clear();
    kgame::updates.reply.append("missing\n");
    kgame::update_finish(app,false,now);
    check(kgame::updates.error==kgame::UpdateError.Missing && kgame::updates.available.len==0 &&
          kgame::updates.stage==kgame::UpdateStage.Idle && kgame::update_label(true)=="重试",
          "removed release returns to checking on retry");
    kgame::updates.backend=kgame::UPDATE_CHECK;
    kgame::update_finish(app,false,now);
    check(kgame::updates.error==kgame::UpdateError.Missing,"unpublished assets are distinct from network errors");
    kgame::updates.reply.clear();
    kgame::updates.reply.append("not-a-version");
    kgame::update_finish(app,true,now);
    check(kgame::updates.error==kgame::UpdateError.Invalid,"malformed metadata isn't a connectivity problem");
    kgame::updates.reply.clear();
    kgame::updates.available.clear();
    kgame::updates.manual=false;
    kgame::updates.backend=kgame::UPDATE_CHECK;
    kgame::updates.stage=kgame::UpdateStage.Idle;
    kgame::updates.error=kgame::UpdateError.None;
    mount(app);
    check(kgame::serialize_state_json(app)==saved_profile,"updater modified preferences");
    app.zh_locale=saved_locale;
    mount(app);
    kgame::out_line("PASS update check, hover hint, retry, split progress, signature failure and restart guards");
}

fn main() {
    let base="target/settings-navigation";
    check(make_dir("target") && make_dir(base),"test target");
    let home=str(base,"/home-",getpid(),"-",time_ns());
    var root:u8[>..]=[];
    check(!is_dir(home) && make_dir(home) && realpath(home,root) && setenv("HOME",root) &&
        setenv("GIT_CONFIG_NOSYSTEM","1") && setenv("GIT_CONFIG_GLOBAL","/dev/null") &&
        setenv("GIT_TEMPLATE_DIR",""),"isolate HOME");
    var out:u8[>..]=[];
    var err:u8[>..]=[];
    defer { let _=kgame::run_cmd_sync(["/bin/rm","-rf",root],".",out,err); }
    let repo=str(root,"/Fixture");
    let other=str(root,"/Other");
    let file=str(repo,"/notes.txt");
    check(make_dir(repo) && make_dir(other) &&
        kgame::run_cmd_sync(["/usr/bin/git","init","-q","-b","main","--template="],repo,out,err)==0 &&
        kgame::run_cmd_sync(["/usr/bin/git","config","user.name","Settings Fixture"],repo,out,err)==0 &&
        kgame::run_cmd_sync(["/usr/bin/git","config","user.email","settings-fixture@example.invalid"],repo,out,err)==0 &&
        write_file(file,"first\n") && kgame::run_cmd_sync(["/usr/bin/git","add","--","notes.txt"],repo,out,err)==0 &&
        write_file(file,"first\nsecond\n") && write_file(str(repo,"/new.txt"),"untracked\n"),
        str("local Git fixture: ",err));
    kgame::init_editors();
    kgame::live_font_scale=2;
    kgame::live_dpr=2;
    kgame::load_system_fonts(kgame::live_book);
    navigation_spacing(kgame::live_book);
    toast_geometry();
    var app=kgame::AppState {..};
    defer kgame::cancel_git_monitor(app);
    app.kar_store_dir=app.put_txt(str(root,"/kar"));
    app.reduced_motion=true;
    app.sidebar_open=false;
    app.apps_panel_open=false;
    check(kgame::add_or_activate_project(app,repo,now,false,false)>0 && app.sessions.len>0 && app.worktrees.len==1,"load real project");
    app.projects.push(kgame::ProjectInfo {id:7771,name:app.put_txt("Other"),path:app.put_txt(other),..});
    app.worktrees.push(kgame::WorktreeInfo {id:7772,project_id:7771,name:app.put_txt("Other"),path:app.put_txt(other),..});
    layout_sweep(app);
    settings_search(app);
    models_and_projects(app,repo);
    model_settings_interactions();
    kgame::out_line(str("PASS ",clicks," real KGPUI pointer press/release actions, no live network or desktop control"));
}
