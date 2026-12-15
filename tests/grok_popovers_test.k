import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import os;
import kwrok from "..";

fn check(ok: bool, msg: const u8[:]) {
    if !ok { abort(msg); }
}

fn check_loader(app:kwrok::AppState&,tree:kgpui::Tree&,book:kwrok::FontBook&) {
    var loader=0;
    for slot in kwrok::paint_slots {
        if slot.kind==kwrok::PAINT_SPINNER { loader=slot.node_id; break; }
    }
    let idx=tree.ids.get(loader);
    guard idx else { abort("missing working indicator"); }
    let node=tree.nodes[idx];
    let row=kwrok::element_rect(tree,kwrok::SIDEBAR_SESSION_NODE+20);
    check(kgpui::inside(row,node.bounds.x,node.bounds.y),"spinner not attached to working chat");
    var dots=kgpui::Scene {..};
    for j in 0..4 {
        app.reduced_motion=j>=2;
        app.motion.now_ms=j*180;
        dots.reset();
        check(kwrok::paint_custom_node(app,book,kwrok::dark_theme(),dots,node) && dots.commands.len==9,"spinner should contain nine dots");
        var mask=0;
        for i in dots.commands.len {
            let dot=dots.commands[i];
            match dot.paint { Ellipse=>{}, _=>abort("loader contains a non-circular mark"), }
            if dot.opacity>0.5 { mask|=1<<(8-i); }
        }
        check(mask==(if j==1 { 456 } else { 480 }),"spinner cadence or reduced motion");
    }
    app.reduced_motion=false;
    app.motion.now_ms=0;
}

fn mount(app: kwrok::AppState&, tree: kgpui::Tree&, els: kgpui::Elements&, state: kgpui::State&, scene: kgpui::Scene&, book: kwrok::FontBook&) {
    kwrok::paint_clear();
    kwrok::reset_frame_uids();
    let vp = kgpui::Rect { 0, 0, app.viewport_w, app.viewport_h };
    check(els.render_elements(tree, state, vp) { u =>
        kwrok::build_root_ui(u, app);
        let _ = u.measure_fonts(book.ui_faces,14,2);
    }, "render_elements failed");
    let _ = kwrok::sync_grok_pop_anchor(app, tree);
    // Re-render with synced anchor and paint custom GPU nodes (including 3x3 DotGridLoader!)
    kwrok::paint_clear();
    kwrok::reset_frame_uids();
    check(els.render_elements(tree, state, vp) { u =>
        kwrok::build_root_ui(u, app);
        let _ = u.measure_fonts(book.ui_faces,14,2);
    }, "render_elements pass 2 failed");
    let th = kwrok::active_theme(app.dark_mode);
    check(els.paint_elements_with(tree, state, scene, 2.0) { canvas, idx, node =>
        kwrok::paint_custom_node(app, book, th, canvas, node)
    },"paint elements");
}

fn click(app:kwrok::AppState&,tree:kgpui::Tree&,els:kgpui::Elements&,state:kgpui::State&,id:i64,now:i64) {
    let r=kwrok::element_rect(tree,id);
    let pt=kgpui::Point {r.x+r.w/2,r.y+r.h/2};
    check(r.w>0 && r.h>0 && tree.hit_target(pt)==id,str("unreachable target ",id," at ",r.x,",",r.y));
    let _=kgpui::dispatch(state,tree.targets,kgpui::Input {x:pt.x,y:pt.y,down:true,..});
    let hit=kgpui::dispatch(state,tree.targets,kgpui::Input {x:pt.x,y:pt.y,up:true,..});
    let action=els.element_action(tree,hit);
    check(hit==id && action>0 && kwrok::ui_action(app,action,now),str("press failed ",id," action ",action));
}
fn check_rows(tree:kgpui::Tree&,els:kgpui::Elements&) {
    let panel=kwrok::element_rect(tree,kwrok::GROK_POP_NODE);
    for act in kwrok::workspace_rows {
        let id=kwrok::WORKSPACE_ROW+act;
        let r=kwrok::element_rect(tree,id);
        check(r.w>0 && r.h>=28 && r.x>=panel.x && r.y>=panel.y && r.x+r.w<=panel.x+panel.w &&
            r.y+r.h<=panel.y+panel.h,str("clipped or missing popover row ",act," y ",r.y," h ",r.h," end ",panel.y+panel.h));
        check(els.element_action(tree,tree.hit_target(kgpui::Point {r.x+r.w/2,r.y+r.h/2}))==act,str("wrong handler ",act));
    }
}

fn main() {
    kwrok::init_editors();
    var app = kwrok::AppState { .. };
    var tree = kgpui::Tree { .. };
    var els = kgpui::Elements { .. };
    var state = kgpui::State { .. };
    var scene = kgpui::Scene { .. };
    var book = kwrok::FontBook { .. };
    kwrok::load_system_fonts(book);

    app.viewport_w = 1440;
    app.viewport_h = 900;
    app.dark_mode = true;
    app.zh_locale = true;
    app.apps_panel_open = false;
    app.sidebar_open = true;
    kwrok::init_motion(app.motion, true, 233.0, false, 296.0);

    app.projects.push(kwrok::ProjectInfo { id: 1, name: app.put_txt("Kwork"), path: app.put_txt("/tmp/kwork-test"), is_git: true, collapsed: false });
    app.worktrees.push(kwrok::WorktreeInfo { id: 10, project_id: 1, name: app.put_txt("Kwork"), branch: app.put_txt("main"), path: app.put_txt("/tmp/kwork-test"), is_primary: true, changed_files: 2, collapsed: false });
    app.worktrees.push(kwrok::WorktreeInfo { id: 11, project_id: 1, name: app.put_txt("feat-grok"), branch: app.put_txt("feat/grok-ui"), path: app.put_txt("/tmp/kwork-test-wt"), is_primary: false, changed_files: 0, collapsed: false });
    app.active_project_id = 1;
    app.active_worktree_id = 10;

    app.sessions.push(kwrok::SessionInfo { id: 20, worktree_id: 10, model: app.put_txt("gpt-5.2-codex"), title: app.put_txt("Chat #1"), status: kwrok::AgentStatus.Working, unread: true, .. });
    app.sessions.push(kwrok::SessionInfo { id: 21, worktree_id: 11, model: app.put_txt("gpt-5.2-codex"), title: app.put_txt("Chat #2"), status: kwrok::AgentStatus.Ready, unread: false, .. });
    let _ = kwrok::ensure_pane_tab(app, 0, kwrok::PaneKind.Chat, "Chat #1", kwrok::ProviderKind.OpenAI, 20, -1);
    app.active_editor_id=kwrok::ED_COMPOSER;
    kwrok::editor_set(kwrok::ED_COMPOSER,"untouched");
    mount(app,tree,els,state,scene,book);
    check_loader(app,tree,book);

    // 1. Account Menu opens with 100ms --ease-sharp motion & quick toggles work live
    click(app,tree,els,state,kwrok::SIDEBAR_TOOLS+3,100);
    check(kwrok::grok_pop.kind == kwrok::GROK_POP_ACCOUNT, "account kind active");
    check(kwrok::grok_pop_tick(app, 150) && kwrok::grok_pop.motion.value > 0.0 && kwrok::grok_pop.motion.value < 1.0, "100ms ease-sharp fade");
    let _ = kwrok::grok_pop_tick(app, 220);
    check(kwrok::grok_pop.motion.value == 1.0, "account menu settled");
    mount(app, tree, els, state, scene, book);
    let acc_r = kwrok::element_rect(tree, kwrok::GROK_POP_NODE);
    check(acc_r.w == 234.0 && acc_r.x >= 8.0 && acc_r.y >= 8.0 && acc_r.y + acc_r.h <= app.viewport_h, "account menu bounds");
    check_rows(tree,els);
    check(acc_r.y+acc_r.h+6==kwrok::grok_pop.anchor.y,"account menu detached");
    var host=desktop::Host {..};
    let enter=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Return") as i32,down:true,..};
    let letter=gfx::Event {kind:gfx::EVENT_TEXT,codepoint:65,..};
    let _=kwrok::dispatch_input(app,host,tree,[letter,enter],[],"",false,325);
    check(kwrok::ed_composer.text=="untouched" && app.messages.len==0 && kwrok::grok_pop_open(),
        "menu keys passed through to the draft");

    // Quick theme toggle works live without crashing or losing popover
    click(app,tree,els,state,kwrok::WORKSPACE_ROW+kwrok::ACT_GROK_TOGGLE_THEME,330);
    check(!app.dark_mode, "switched to light mode");
    check(kwrok::handle_action(app, kwrok::ACT_GROK_TOGGLE_THEME, 340) && app.dark_mode, "switched back to dark");

    // 2. Customize Sidebar menu: filters + show projects + mark all read
    check(kwrok::handle_action(app, kwrok::ACT_GROK_SIDEBAR, 400), "open customize sidebar");
    check(kwrok::grok_pop.kind == kwrok::GROK_POP_SIDEBAR, "sidebar menu active");
    let _ = kwrok::grok_pop_tick(app, 620);
    mount(app, tree, els, state, scene, book);
    let sb_r = kwrok::element_rect(tree, kwrok::GROK_POP_NODE);
    check(sb_r.w == 240.0 && sb_r.x >= 8.0 && sb_r.y >= 8.0, "sidebar menu bounds");
    check_rows(tree,els);
    check(sb_r.y+sb_r.h+6==kwrok::grok_pop.anchor.y,"sidebar popup detached");

    check(kwrok::handle_action(app, kwrok::ACT_GROK_TOGGLE_PROJECTS, 630) && !app.sidebar_show_projects, "toggle projects off");
    var restored=kwrok::AppState {..};
    check(kwrok::apply_state_json(restored,kwrok::serialize_state_json(app)) && !restored.sidebar_show_projects,"project visibility lost");
    check(kwrok::handle_action(app, kwrok::ACT_GROK_TOGGLE_PROJECTS, 640) && app.sidebar_show_projects, "toggle projects on");
    check(kwrok::handle_action(app, kwrok::ACT_GROK_FILTER_WT, 650) && app.sidebar_chat_filter == 1 && !kwrok::grok_pop_open(), "filter current worktree");
    check(kwrok::apply_state_json(restored,kwrok::serialize_state_json(app)) && restored.sidebar_chat_filter==1,"filter lost");
    app.sessions[0].unread=true;
    check(kwrok::handle_action(app, kwrok::ACT_GROK_SIDEBAR, 660), "reopen sidebar menu");
    check(kwrok::handle_action(app, kwrok::ACT_GROK_MARK_ALL_READ, 670) && !app.sessions[0].unread, "mark all read cleared unread");
    check(kwrok::handle_action(app, kwrok::ACT_GROK_FILTER_ALL, 680) && app.sidebar_chat_filter == 0, "clear filter");
    app.sessions[0].unread=true;
    app.sessions[1].archived=true;
    check(kwrok::handle_action(app, kwrok::ACT_GROK_SIDEBAR, 685), "reopen for unread filter");
    let _=kwrok::grok_pop_tick(app, 689);
    check(kwrok::handle_action(app, kwrok::ACT_GROK_FILTER_UNREAD, 690) && app.sidebar_chat_filter == 2, "filter unread");
    mount(app, tree, els, state, scene, book);
    check(kwrok::element_rect(tree, kwrok::SIDEBAR_SESSION_NODE+20).h > 0 &&
        kwrok::element_rect(tree, kwrok::SIDEBAR_SESSION_NODE+21).h == 0, "unread filter hid idle archived chat");
    check(kwrok::handle_action(app, kwrok::ACT_GROK_SIDEBAR, 692), "reopen for archived filter");
    let _=kwrok::grok_pop_tick(app, 694);
    check(kwrok::handle_action(app, kwrok::ACT_GROK_ARCHIVED, 695) && app.sidebar_chat_filter == 3, "filter archived");
    mount(app, tree, els, state, scene, book);
    check(kwrok::element_rect(tree, kwrok::SIDEBAR_SESSION_NODE+20).h == 0 &&
        kwrok::element_rect(tree, kwrok::SIDEBAR_SESSION_NODE+21).h > 0, "archived filter hid live chats");
    check(kwrok::handle_action(app, kwrok::ACT_GROK_FILTER_ALL, 698) && app.sidebar_chat_filter == 0, "restore all chats");
    app.sessions[1].archived=false;
    mount(app, tree, els, state, scene, book);

    // 3. Inline Project/Worktree Picker anchored to [Project v]
    check(kwrok::handle_action(app, kwrok::ACT_GROK_PROJECT, 700) && kwrok::grok_pop.kind == kwrok::GROK_POP_PROJECT, "open project picker");
    let _ = kwrok::grok_pop_tick(app, 920);
    mount(app, tree, els, state, scene, book);
    let pr_r = kwrok::element_rect(tree, kwrok::GROK_POP_NODE);
    check(pr_r.w == 286.0 && pr_r.x >= 8.0 && pr_r.y >= 8.0, "project picker bounds");
    check_rows(tree,els);
    kwrok::editor_set(kwrok::ED_SEARCH,"feat-grok");
    check(!kwrok::ui_action(app,kwrok::ACT_GROK_WT_SELECT_BASE+10,932),"accepted stale search action");
    let _=kwrok::grok_pop_tick(app,949);
    check(kwrok::workspace_rows.len==4 && kwrok::workspace_rows[0]==kwrok::ACT_GROK_WT_SELECT_BASE+11,"worktree search");
    check(!kwrok::ui_action(app,kwrok::ACT_GROK_WT_SELECT_BASE+10,951),"accepted hidden worktree");
    kwrok::editor_set(kwrok::ED_SEARCH,"no-worktree-matches-this");
    let _=kwrok::grok_pop_tick(app,953);
    mount(app,tree,els,state,scene,book);
    check(els.element_action(tree,9782)==kwrok::ACT_GROK_CLEAR &&
        kwrok::ui_action(app,kwrok::ACT_GROK_CLEAR,954),"missing clear workspace search button");
    let _=kwrok::grok_pop_tick(app,956);
    mount(app,tree,els,state,scene,book);
    check(kwrok::grok_pop.kind==kwrok::GROK_POP_PROJECT && kwrok::ed_search.text.len==0 &&
        app.active_editor_id==kwrok::ED_SEARCH && kwrok::workspace_rows.len>=2 &&
        kwrok::workspace_row_index(kwrok::ACT_GROK_WT_SELECT_BASE+10)>=0 &&
        kwrok::workspace_row_index(kwrok::ACT_GROK_WT_SELECT_BASE+11)>=0 &&
        kwrok::ed_composer.text=="untouched","clearing search lost picker, choices, focus or draft");
    kwrok::close_popovers(app);
    check(app.active_editor_id==kwrok::ED_COMPOSER && kwrok::ed_composer.text=="untouched","lost editor after search");

    // 4. Inline Environment / This Mac Picker + local permission change + Escape dismiss
    check(kwrok::handle_action(app, kwrok::ACT_GROK_ENV, 1000) && kwrok::grok_pop.kind == kwrok::GROK_POP_ENV, "open env picker");
    let _ = kwrok::grok_pop_tick(app, 1220);
    mount(app, tree, els, state, scene, book);
    let env_r = kwrok::element_rect(tree, kwrok::GROK_POP_NODE);
    check(env_r.w == 276.0 && env_r.x >= 8.0 && env_r.y >= 8.0, "env picker bounds");
    check_rows(tree,els);
    click(app,tree,els,state,kwrok::WORKSPACE_ROW+kwrok::ACT_GROK_ENV_PERM_BASE+2,1230);
    check(app.sessions[0].permission == kwrok::PermissionMode.PlanOnly && !app.sessions[0].planning && !kwrok::grok_pop_open(), "env menu changed the draft mode");
    check(!kwrok::ui_action(app,kwrok::ACT_GROK_ENV_PERM_BASE,1235) && app.sessions[0].permission==kwrok::PermissionMode.PlanOnly,"late click elevated access");

    // Escape key dismisses active popover cleanly
    check(kwrok::handle_action(app, kwrok::ACT_GROK_ACCOUNT, 1300) && kwrok::grok_pop_open(), "reopen for escape");
    let esc = gfx::Event { kind: gfx::EVENT_KEY, scancode: gfx::scancode("Escape") as i32, down: true, .. };
    check(kwrok::workspace_menu_events(app,tree,[esc],1310) && !kwrok::grok_pop_open(), "escape dismissed grok popover");

    // Chat options: pin, archive, rename persist through sidebar.json
    var home:u8[>..]=[];
    check(env("HOME",home) && home.len>1,"test home");
    let store=str(home,"/kar-chats");
    check(make_dir(store),"chat listing store");
    let chat_id="chat-options-20";
    let chat_dir=str(store,"/",chat_id);
    check(make_dir(chat_dir) && write_file(str(chat_dir,"/sidebar.json"),
        "{\"revision\":1,\"title\":\"\",\"pinned\":false,\"archived\":false,\"unread\":false,\"turn\":0}\n"),
        "seed listing");
    app.kar_store_dir=app.put_txt(store);
    app.sessions[0].kar_chat_id=app.put_txt(chat_id);
    app.sessions[0].listing_revision=1;
    app.sessions[0].unread=false;
    check(kwrok::handle_action(app, kwrok::ACT_CHAT_OPTIONS+20, 1400) && kwrok::grok_pop.kind==kwrok::GROK_POP_CHAT, "open chat options");
    let _=kwrok::grok_pop_tick(app, 1500);
    mount(app, tree, els, state, scene, book);
    check_rows(tree,els);
    click(app,tree,els,state,kwrok::WORKSPACE_ROW+kwrok::ACT_GROK_PIN,1510);
    check(app.sessions[0].pinned && !app.sessions[0].archived && !kwrok::grok_pop_open(),"pin failed");
    var listing:u8[>..]=[];
    check(read_file(str(chat_dir,"/sidebar.json"),listing) && kwrok::str_contains_ci(listing,"\"pinned\":true"),"pin not saved");
    check(kwrok::handle_action(app, kwrok::ACT_CHAT_OPTIONS+20, 1520), "reopen for archive");
    let _=kwrok::grok_pop_tick(app, 1620);
    check(kwrok::handle_action(app, kwrok::ACT_GROK_ARCHIVE, 1630) && app.sessions[0].archived && !app.sessions[0].pinned,"archive clears pin");
    listing.clear();
    check(read_file(str(chat_dir,"/sidebar.json"),listing) && kwrok::str_contains_ci(listing,"\"archived\":true"),"archive not saved");
    check(kwrok::handle_action(app, kwrok::ACT_CHAT_OPTIONS+20, 1640) &&
        kwrok::handle_action(app, kwrok::ACT_GROK_RENAME, 1650) && kwrok::grok_pop.kind==kwrok::GROK_POP_RENAME,"rename panel");
    kwrok::editor_set(kwrok::ED_SEARCH,"Pinned rename");
    check(kwrok::handle_action(app, kwrok::ACT_GROK_RENAME_SAVE, 1660) &&
        kwrok::str_eq(app.txt(app.sessions[0].title),"Pinned rename") && app.sessions[0].custom_title,"rename failed");
    listing.clear();
    check(read_file(str(chat_dir,"/sidebar.json"),listing) && kwrok::str_contains_ci(listing,"Pinned rename"),"rename not saved");
    app.sessions[0].archived=false;
    app.sessions[0].pinned=false;
    let _=kwrok::save_chat_listing(app,0);

    // Plan chip: main opens permission menu; × exits draft plan (ORCA / Grok Build)
    app.sessions[0].planning=true;
    app.sessions[0].permission=kwrok::PermissionMode.AskBeforeEdits;
    mount(app, tree, els, state, scene, book);
    click(app,tree,els,state,9621,1700);
    check(app.permission_menu_open && app.permission_from_plan && app.permission_owner==20,"plan chip must open permission menu");
    kwrok::close_popovers(app);
    mount(app, tree, els, state, scene, book);
    click(app,tree,els,state,9622,1710);
    check(!app.sessions[0].planning && !app.permission_menu_open,"plan dismiss must exit draft plan");
    mount(app, tree, els, state, scene, book);
    check(kwrok::element_rect(tree,9621).h==0,"plan chip lingered after exit");

    let _=kwrok::grok_pop_tick(app,1600);
    app.sessions.push(kwrok::SessionInfo {id:22,worktree_id:10,title:app.put_txt("Other"),..});
    app.split_layout=kwrok::SplitLayout.SplitHorizontal;
    let _=kwrok::ensure_pane_tab(app,1,kwrok::PaneKind.Chat,"Other",kwrok::ProviderKind.OpenAI,22,-1);
    kwrok::editor_set(kwrok::ED_COMPOSER,"right");
    mount(app,tree,els,state,scene,book);
    click(app,tree,els,state,kwrok::COMPOSER_ENV_BTN,1610);
    check(app.focused_group==0 && kwrok::grok_pop.owner==20 && kwrok::ed_composer.text=="untouched","wrong split owner");
    let _=kwrok::grok_pop_tick(app,1860);
    mount(app,tree,els,state,scene,book);
    check(kwrok::grok_pop.anchor==kwrok::element_rect(tree,kwrok::COMPOSER_ENV_BTN),"wrong split anchor");
    click(app,tree,els,state,kwrok::WORKSPACE_ROW+kwrok::ACT_GROK_ENV_PERM_BASE+1,1870);
    check(app.sessions[0].permission==kwrok::PermissionMode.AskBeforeEdits &&
        app.sessions[2].permission==kwrok::PermissionMode.FullAccess,"policy leaked to sibling pane");
    for i in 0..18 {
        app.worktrees.push(kwrok::WorktreeInfo {id:300+i,project_id:1,name:app.put_txt(str("tree-",i)),..});
    }
    let _=kwrok::grok_pop_tick(app,2100);
    mount(app,tree,els,state,scene,book);
    click(app,tree,els,state,kwrok::COMPOSER_PROJECT_BTN+1,2110);
    let _=kwrok::grok_pop_tick(app,2350);
    mount(app,tree,els,state,scene,book);
    check(app.focused_group==1 && kwrok::grok_pop.owner==22 && kwrok::ed_composer.text=="right","project picker used sibling chat");
    let down=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Down") as i32,down:true,..};
    for i in 0..19 { let _=kwrok::dispatch_input(app,host,tree,[down],[],"",false,2360+i); }
    mount(app,tree,els,state,scene,book);
    let id=kwrok::WORKSPACE_ROW+kwrok::ACT_GROK_WT_SELECT_BASE+317;
    check(kwrok::element_rect(tree,id).h==52 && kwrok::grok_pop.first>0,"last worktree inaccessible");
    let _=kwrok::dispatch_input(app,host,tree,[esc],[],"",false,2400);
    let _=kwrok::grok_pop_tick(app,2430);
    mount(app,tree,els,state,scene,book);
    check(els.element_action(tree,id)==0 && kwrok::ed_composer.text=="right","fading workspace row remained interactive");

    write_stdout("PASS workspace popup geometry, 100ms motion, unread/archived filters, pin/archive/rename, plan chip permissions, 20 worktrees and split ownership\n");
}
