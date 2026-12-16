import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import os;
import math;
import kgame from "..";

fn check(ok: bool, msg: const u8[:]) {
    if !ok { abort(msg); }
}

fn check_shortcuts(els:kgpui::Elements&,tree:kgpui::Tree&) {
    let bounds=kgame::element_rect(tree,kgame::CHAT_SHORTCUT_GROUP);
    check(bounds.w==244 && bounds.h==192,"working location group dimensions");
    let names=["文件","更改","终端","浏览器","画布","侧边对话"];
    let actions=[kgame::ACT_APPS_SELECT_BASE+2,kgame::ACT_APPS_SELECT_BASE+1,kgame::ACT_APPS_SELECT_BASE+3,
        kgame::ACT_APPS_SELECT_BASE+4,kgame::ACT_APPS_SELECT_BASE+6,kgame::ACT_SPLIT_RIGHT];
    for i in 0..6 {
        let id=kgame::CHAT_SHORTCUTS+1+i;
        let row=kgame::element_rect(tree,id);
        let hit=tree.hit_target(kgpui::Point {row.x+30,row.y+14});
        check(row.x==bounds.x && row.w==244 && row.h==28 && row.y==bounds.y+24+i*28 &&
            hit==id && els.element_action(tree,hit)==actions[i],str("shortcut geometry or action ",i));
        var found=false;
        var counted=false;
        for j in els.records.len {
            let rec=els.records[j];
            if rec.parent<0 || els.records[rec.parent].element.id!=id { continue; }
            let text=els.bytes[rec.text..rec.name];
            if text==names[i] { found=tree.nodes[j].bounds.x==bounds.x+29 && rec.element.alignment==kgpui::TextAlign.Left; }
            if els.bytes[rec.name..rec.end]=="+35" {
                let box=tree.nodes[j].bounds;
                check(box.x==bounds.x+63 && box.w==25.5 && rec.element.semantic_role==kgpui::Role.Label,
                    "working location total bounds and accessible name");
                var digits:u8[>..]=[];
                for k in j+1..els.records.len {
                    let cell=els.records[k];
                    if cell.parent!=j { break; }
                    let size=tree.nodes[k].bounds;
                    check(size.x==box.x+digits.len*8.5 && size.w==8.5,"tabular working location counts");
                    digits.append(els.bytes[cell.text..cell.name]);
                }
                counted=digits=="+35";
            }
        }
        check(found && (i!=1 || counted),str("shortcut label or count inset ",i));
    }
    check(kgame::str_contains_ci(els.bytes,"工作位置：Kgame"),"primary working location showed branch instead of project");
}

fn render_pass(host: desktop::Host&, tree: kgpui::Tree&, els: kgpui::Elements&, scene: kgpui::Scene&,
               images: desktop::Images&, book: kgame::FontBook&, app: kgame::AppState&, now_ms: i64) {
    if !host.active {
        check(host.begin_frame(tree, []), "begin_frame in render_pass");
    }
    app.motion.now_ms = now_ms;
    let _ = kgame::step_motion(app.motion, kgame::build_motion_targets(app, now_ms), now_ms);
    let _ = kgame::sync_grok_pop_anchor(app, tree);
    check(kgame::render_kgame_frame(host, tree, els, scene, images, book, app, now_ms / 1000.0), "render_kgame_frame failed");
}

fn main() {
    var home: u8[>..] = [];
    check(env("HOME", home) && home.len > 0, "missing isolated HOME");
    let fixture = str(home, "/grok-e2e-repo-", time_ns());
    let _ = make_dir(fixture);
    check(write_file(str(fixture, "/index.html"), "<!doctype html><html><body><h1>Grok</h1></body></html>\n"), "write html fixture");
    check(write_file(str(fixture, "/main.k"), "fn main() {}\n"), "write k fixture");

    var host = desktop::Host { .. };
    var images = desktop::Images { .. };
    check(host.open("Grok Alignment E2E", 1440, 900, true), "headless Metal host open failed");
    var host_open = true;
    defer if host_open { host.close(images); };

    var book = kgame::FontBook { .. };
    kgame::load_system_fonts(book);
    // 1. Multi-weight variable SFNS typography & 96x96 4x Retina vector icon atlas
    check(book.ui_faces.len >= 5, "expected multi-weight SFNS UI faces");
    check(book.mono_faces.len >= 2, "expected regular + medium/bold mono faces");
    check(kgame::market_brand_icon("Adaption")==kgame::ICON_ADAPTION &&
        kgame::market_brand_icon("AgentMail")==kgame::ICON_AGENT_MAIL &&
        kgame::icon_svg_path(kgame::ICON_ADAPTION)!=kgame::icon_svg_path(kgame::ICON_AGENT_MAIL),
        "marketplace marks must have separate glyphs");
    check(kgame::ICON_COUNT == 169 && kgame::ICON_FLOW_BOLT==167 && kgame::ICON_FLOW_MEMORY==168 &&
        kgame::icon_svg_path(kgame::ICON_FLOW_BOLT)!=kgame::icon_svg_path(kgame::ICON_FLOW_MEMORY) &&
        kgame::ICON_MARKDOWN==156 &&
        kgame::ICON_PANE_EXPAND==157 && kgame::ICON_PANE_COLLAPSE==158 && kgame::ICON_PANE_RIGHT==159 &&
        kgame::ICON_CANVAS_LIST_SHOW==160 && kgame::ICON_CANVAS_LIST_HIDE==161 && kgame::ICON_REPLY_COPY==162 &&
        kgame::icon_svg_path(kgame::ICON_CANVAS_LIST_SHOW)!=kgame::icon_svg_path(kgame::ICON_CANVAS_LIST_HIDE) &&
        kgame::icon_svg_path(kgame::ICON_REPLY_COPY)!=kgame::icon_svg_path(kgame::ICON_COPY) && kgame::ICON_RAIL_TERMINAL!=kgame::ICON_WEB_CONSOLE && kgame::ICON_PROJECT_BOX==137 && kgame::ICON_PROJECT_FOLDERS==138 &&
        kgame::ICON_CANVAS==139 && kgame::ICON_RAIL_EXPAND==143 && kgame::ICON_SETTINGS_AGENT==148 &&
        kgame::ICON_WEB_ADJUST==149 && kgame::icon_stroke(kgame::ICON_WEB_ADJUST)>0 &&
        kgame::icon_svg_path(kgame::ICON_WEB_ADJUST)!=kgame::icon_svg_path(kgame::ICON_SLIDERS),
        "annotation adjust icon missing or prior atlas slots shifted");
    let statuses=[kgame::ICON_STATUS_ATTENTION,kgame::ICON_STATUS_ERROR,kgame::ICON_STATUS_RUNNING,kgame::ICON_STATUS_DRAFT];
    for i in statuses.len {
        check(statuses[i]==163+i && kgame::icon_stroke(statuses[i])>0,"sidebar status icon lost its atlas slot or stroke");
        for j in 0..i {
            check(kgame::icon_svg_path(statuses[i])!=kgame::icon_svg_path(statuses[j]),"duplicate sidebar status icon");
        }
    }
    // A one-sample vertical line must cover each neighbouring texel by
    // one third, independently of traversal order. Tint isn't premultiplied.
    var stroke=kgpui::StrokeMask {..};
    check(stroke.reset(7,7),"icon coverage fixture");
    for y in 7 { stroke.bits[y*7+3]=65535; }
    stroke.tint(kgpui::gray(255));
    var scratch:u8[>..]=[];
    kgame::filter_rail_icon(stroke,scratch);
    for x in 1..6 {
        let i=(3*7+x)*4;
        let expected=if x>=2 && x<=4 { 85 } else { 0 };
        check(stroke.rgba[i]==255 && stroke.rgba[i+3]==expected,"icon alpha coverage");
    }
    check(kgame::upload_icon_atlas(images), "icon atlas upload failed");
    for ic in 1..kgame::ICON_COUNT {
        let found = images.assets.get(kgame::ICON_KEY_BASE + ic);
        check(if found { true } else { false }, str("icon missing from atlas: ", ic));
    }

    kgame::init_editors();
    var app = kgame::AppState { .. };
    defer kgame::release_web(app);
    defer kgame::release_pictures(app);
    defer kgame::close_terminals(app);
    defer kgame::release_documents(app);

    app.viewport_w = 1440;
    app.viewport_h = 900;
    app.native_titlebar_active = true;
    app.sidebar_open = true;
    app.sidebar_width = kgame::SIDEBAR_DEFAULT_W;
    app.apps_panel_open = false;
    app.zh_locale = true;
    app.dark_mode = true;
    app.kar_store_dir = app.put_txt(str(home, "/kar-store"));
    let _ = make_dir(str(home, "/kar-store"));

    app.active_project_id = 10;
    app.active_worktree_id = 20;
    app.projects.push(kgame::ProjectInfo { id: 10, name: app.put_txt("Kgame"), path: app.put_txt(fixture), is_git: false, collapsed: false });
    app.worktrees.push(kgame::WorktreeInfo { id: 20, project_id: 10, name: app.put_txt("Kgame"), branch: app.put_txt("main"), path: app.put_txt(fixture), is_primary: true, .. });
    app.sessions.push(kgame::SessionInfo { id: 30, worktree_id: 20, model: app.put_txt("claude-sonnet-4-5"), title: app.put_txt("新对话"), .. });
    let _ = kgame::ensure_pane_tab(app, 0, kgame::PaneKind.Chat, "新对话", kgame::ProviderKind.Anthropic, 30, -1);
    app.active_editor_id = kgame::ED_COMPOSER;
    kgame::init_motion(app.motion, true, app.sidebar_width, false, app.apps_panel_width);

    var tree = kgpui::Tree { .. };
    var els = kgpui::Elements { .. };
    var scene = kgpui::Scene { .. };
    var sem = kgpui::Semantics { .. };

    let fonts0 = kgame::ui_fonts(book);
    let _ = host.render_view(tree, els, fonts0) { draft => kgame::build_root_ui(draft, app); };
    render_pass(host, tree, els, scene, images, book, app, 100);

    // 1b. Zero Orca chrome assertions on Home: no bottom status bar, no Tasks/Crosshair in sidebar footer, no gear icon next to Multitask!
    check(els.describe_elements(tree, host.state, sem), "Home semantics");
    for n in sem.nodes {
        let nm = sem.bytes[n.name..n.value];
        check(!kgame::str_eq(nm, "Set up a provider"), "Orca gear icon must not exist next to Multitask");
        check(!kgame::str_eq(nm, "View Changes") && !kgame::str_eq(nm, "Mobile Companion Status"), "Orca status bar must not exist");
        check(!kgame::str_eq(nm, "Reveal Current Workspace") && !kgame::str_eq(nm, "Tasks"), "Orca sidebar footer icons must not exist");
        check(!kgame::str_eq(nm, "New Kar Chat"), "Orca empty pane must not exist");
    }
    let sb_rect = kgame::element_rect(tree, kgame::SIDEBAR_ROOT);
    check(abs(sb_rect.w - 248.0) < 1.0, "Grok sidebar default width must be 248pt");
    let hero=kgame::element_rect(tree,kgame::COMPOSER_BOX);
    check(abs(hero.w-608)<1 && abs(hero.h-108)<1 &&
        abs(hero.x+hero.w*0.5-(app.viewport_w+sb_rect.w)*0.5)<1.5,"entry composer geometry");
    app.full_width_chat=true;
    render_pass(host,tree,els,scene,images,book,app,100);
    check(kgame::element_rect(tree,kgame::COMPOSER_BOX)==hero && kgame::chat_column_limit(app)==1184,
        "wide reading preference changed the new chat card");
    app.full_width_chat=false;
    let hdr_menu = kgame::element_rect(tree, kgame::HEADER_MENU_NODE);
    check(hdr_menu.w >= 26 && hdr_menu.y < 44.0, "Grok header `...` menu present");

    // Pressing in a text surface must leave the glyphs at the hit-test coordinates.
    let field_id=9200+kgame::ED_COMPOSER;
    let field=kgame::element_rect(tree,field_id);
    check(field.w>400 && field.h>20,"composer hit area");
    let field_down=gfx::Event { kind:gfx::EVENT_MOUSE_BUTTON,down:true,button:gfx::MOUSE_LEFT,clicks:1,x:field.x+70,y:field.y+15,.. };
    check(gfx::frame() && host.route_frame(tree,[],[field_down]) && host.state.capture==field_id,"composer pointer capture");
    render_pass(host,tree,els,scene,images,book,app,101);
    render_pass(host,tree,els,scene,images,book,app,115);
    check(app.motion.press_id==0 && kgame::element_rect(tree,field_id)==field,"composer press moved text");
    var field_up=field_down;
    field_up.down=false;
    check(gfx::frame() && host.route_frame(tree,[],[field_up]),"composer release");
    render_pass(host,tree,els,scene,images,book,app,117);
    let surface=kgpui::div(1).accessible(kgpui::Role.Region).on_click(kgame::ACT_FOCUS_PTY);
    check(!kgame::press_feedback_target(surface) && !kgame::press_feedback_target(kgpui::div(2).on_click(kgame::ACT_FOCUS_PTY)),
        "terminal output and focus-only containers must remain stationary");

    // 2. Grok 50ms --ease-sharp tactile press-scale (`visual_scale < 1.0` on press, `1.0` on release)
    let new_chat_id = kgame::SIDEBAR_TOOLS + 5;
    let nc_rect = kgame::element_rect(tree, new_chat_id);
    check(nc_rect.w > 40 && nc_rect.h >= 30, "sidebar New chat row geometry");
    let down_ev = gfx::Event { kind: gfx::EVENT_MOUSE_BUTTON, down: true, button: gfx::MOUSE_LEFT, clicks: 1, x: nc_rect.x + 20, y: nc_rect.y + 15, .. };
    check(gfx::frame() && host.route_frame(tree, [], [down_ev]), "press route_frame");
    check(host.state.capture == new_chat_id, "button capture on pointer down");
    render_pass(host, tree, els, scene, images, book, app, 120);
    render_pass(host, tree, els, scene, images, book, app, 130);
    check(app.motion.press_val>0 && app.motion.press_val<1, "press skipped interpolation");
    render_pass(host, tree, els, scene, images, book, app, 175);
    var found_scaled = false;
    for rec in els.records {
        if rec.element.id == new_chat_id {
            check(abs(rec.element.visual_scale-0.98)<0.001, "expected 0.98 press after 50 ms");
            found_scaled = true;
            break;
        }
    }
    check(found_scaled, "located pressed New chat element record");

    app.reduced_motion=true;
    let _=kgame::update_button_feedback(app,tree,els,host.state,false);
    for rec in els.records {
        if rec.element.id==new_chat_id {
            check(rec.element.visual_scale==1 && app.motion.press_id==0,"reduced motion retained a pressed transform");
        }
    }
    app.reduced_motion=false;
    // The reduced-motion check cleared the transform. The pointer is still
    // captured, so build it back up before testing an ordinary release.
    render_pass(host, tree, els, scene, images, book, app, 176);
    render_pass(host, tree, els, scene, images, book, app, 205);
    let held=app.motion.press_val;
    check(held>0 && app.motion.press_down,"capture did not reengage after motion was restored");
    let up_ev = gfx::Event { kind: gfx::EVENT_MOUSE_BUTTON, down: false, button: gfx::MOUSE_LEFT, clicks: 1, x: nc_rect.x + 20, y: nc_rect.y + 15, .. };
    check(gfx::frame() && host.route_frame(tree, [], [up_ev]), "release route_frame");
    for id in host.actions {
        let act = els.element_action(tree, id);
        if act > 0 { let _ = kgame::ui_action(app, act, 210); }
    }
    render_pass(host, tree, els, scene, images, book, app, 210);
    render_pass(host, tree, els, scene, images, book, app, 219);
    check(!app.motion.press_down && app.motion.press_val>0 && app.motion.press_val<held,
        "release did not interpolate from the pressed state");
    // 3. Blank untouched chat does NOT spam duplicate empty Chat #2!
    check(app.sessions.len == 1, "clicking New chat on blank untouched chat must not create duplicate session");
    kgame::editor_set(kgame::ED_COMPOSER, "draft message");
    check(kgame::handle_action(app, kgame::ACT_NEW_KAR_SESSION, 220) && app.sessions.len == 2, "New chat with draft text creates a fresh session");

    render_pass(host, tree, els, scene, images, book, app, 285);
    check(app.motion.press_id==0 && app.motion.press_val==0,"release did not settle");
    for rec in els.records {
        if rec.element.id == new_chat_id {
            check(abs(rec.element.visual_scale - 1.0) < 0.002, "released button returns to visual_scale 1.0");
            break;
        }
    }

    // 3b. Right Apps Panel (`Empty -> Changes -> Files -> Terminal -> Browser -> Fullscreen -> Close`)
    check(kgame::ui_action(app, kgame::ACT_APPS_TOGGLE, 290) && app.apps_panel_open && app.apps_tab == kgame::AppsTab.Empty, "open Apps panel");
    render_pass(host, tree, els, scene, images, book, app, 295);
    check(kgame::ui_action(app, kgame::ACT_APPS_SELECT_BASE + 1, 300) && app.apps_tab == kgame::AppsTab.Changes, "Apps Changes tab");
    render_pass(host, tree, els, scene, images, book, app, 305);
    check(kgame::ui_action(app, kgame::ACT_APPS_SELECT_BASE + 2, 310) && app.apps_tab == kgame::AppsTab.Files, "Apps Files tab");
    render_pass(host, tree, els, scene, images, book, app, 312);
    check(kgame::ui_action(app, kgame::ACT_APPS_FULLSCREEN, 314) && app.apps_fullscreen, "Apps Fullscreen on");
    render_pass(host, tree, els, scene, images, book, app, 315);
    check(kgame::ui_action(app, kgame::ACT_APPS_FULLSCREEN, 316) && !app.apps_fullscreen, "Apps Fullscreen off");
    check(kgame::ui_action(app, kgame::ACT_APPS_TOGGLE, 318) && !app.apps_panel_open, "close Apps panel");

    // 3c. Command Palette 3-Tab Toolbar (`All`, `Chats`, `Files`)
    check(kgame::ui_action(app, kgame::ACT_OPEN_PALETTE, 319) && app.palette_open && app.palette_tab == 0, "open Palette All tab");
    check(kgame::ui_action(app, kgame::ACT_PALETTE_TAB_BASE + 1, 320) && app.palette_tab == 1 && app.pick_rows.len > 0, "Palette Chats tab");
    check(kgame::ui_action(app, kgame::ACT_PALETTE_TAB_BASE + 2, 321) && app.palette_tab == 2, "Palette Files tab");
    check(kgame::ui_action(app, kgame::ACT_CLOSE_MODALS, 322) && !app.palette_open, "close Palette");

    // 4. 1-Click Seamless Popover Handoff (`route_popover_handoff`)
    render_pass(host, tree, els, scene, images, book, app, 325);
    check(kgame::ui_action(app, kgame::ACT_GROK_SIDEBAR, 330) && kgame::grok_pop_open(), "open Customize Sidebar popover");
    render_pass(host, tree, els, scene, images, book, app, 450);
    let cust_btn_rect = kgame::element_rect(tree, kgame::SIDEBAR_TOOLS + 7);
    check(cust_btn_rect.w > 40 && cust_btn_rect.h >= 30, "sidebar Customize row visible while popover open");
    let handoff_click = [
        gfx::Event { kind: gfx::EVENT_MOUSE_BUTTON, down: true, button: gfx::MOUSE_LEFT, clicks: 1, x: cust_btn_rect.x + 24, y: cust_btn_rect.y + 15, .. },
        gfx::Event { kind: gfx::EVENT_MOUSE_BUTTON, down: false, button: gfx::MOUSE_LEFT, clicks: 1, x: cust_btn_rect.x + 24, y: cust_btn_rect.y + 15, .. },
    ];
    check(gfx::frame(), "gfx::frame before handoff");
    check(kgame::route_popover_handoff(app, host, tree, els, book, 1, handoff_click, 460), "route_popover_handoff intercepted outside button click");
    check(!kgame::grok_pop_open(), "popover closed immediately on handoff");
    check(host.route_frame(tree, [], handoff_click), "route_frame after handoff");
    for id in host.actions {
        let act = els.element_action(tree, id);
        if act > 0 { let _ = kgame::ui_action(app, act, 460); }
    }
    check(app.top_view == kgame::TopView.Customize, "single click handed off directly into TopView.Customize");

    // 5. Grok 7-Tab Customize Hub (`Plugins`, `MCPs`, `Skills`, `Subagents`, `Rules`, `Commands`, `Hooks`)
    render_pass(host, tree, els, scene, images, book, app, 500);
    let before_mask = app.customize_plugins;
    check(kgame::ui_action(app, kgame::ACT_CUSTOMIZE_PLUGIN_BASE + 0, 510) && app.customize_plugins != before_mask, "toggle plugin 0");
    check(kgame::ui_action(app, kgame::ACT_CUSTOMIZE_PLUGIN_BASE + 0, 520) && app.customize_plugins == before_mask, "restore plugin 0");
    check(kgame::ui_action(app, kgame::ACT_CUSTOMIZE_TAB_BASE + 1, 522) && app.customize_tab == 1, "MCPs tab");
    let mcp_before = app.customize_mcps;
    check(kgame::ui_action(app, kgame::ACT_CUSTOMIZE_MCP_BASE + 0, 524) && app.customize_mcps != mcp_before, "toggle MCP server 0");
    check(kgame::ui_action(app, kgame::ACT_CUSTOMIZE_TAB_BASE + 6, 526) && app.customize_tab == 6, "Hooks tab");
    let hook_before = app.customize_hooks;
    check(kgame::ui_action(app, kgame::ACT_CUSTOMIZE_HOOK_BASE + 0, 528) && app.customize_hooks != hook_before, "toggle Hook 0");

    check(!is_dir(str(fixture, "/.kwrok")), "viewing Customize must not pollute worktree with .kwrok dir before Save");
    check(kgame::ui_action(app, kgame::ACT_CUSTOMIZE_TAB_BASE + 4, 530) && app.customize_tab == 4 && app.active_editor_id == kgame::ED_CUSTOMIZE_RULES, "switch to Rules tab (index 4)");
    render_pass(host, tree, els, scene, images, book, app, 540);
    check(!is_dir(str(fixture, "/.kwrok")), "Rules tab read must not create .kwrok dir");
    check(kgame::ui_action(app, kgame::ACT_CUSTOMIZE_RULES_TEMPLATE, 550) && app.customize_rules_dirty && kgame::ed_customize_rules.text.len > 20, "insert workspace rules template");
    check(kgame::tree_field_visible(app,kgame::ED_CUSTOMIZE_RULES) &&
        kgame::ui_action(app,kgame::ACT_SAVE_CODE_FILE,560) && !app.customize_rules_dirty,"native Save in workspace rules");
    var saved_rules: u8[>..] = [];
    check(read_file(str(fixture, "/.kwrok/rules.md"), saved_rules) && kgame::str_eq(saved_rules, kgame::ed_customize_rules.text), "persisted .kwrok/rules.md matches editor");
    kgame::editor_set(kgame::ED_CUSTOMIZE_RULES, "");
    app.customize_rules_worktree = -1;
    kgame::customize_sync_rules(app);
    check(kgame::str_eq(kgame::ed_customize_rules.text, saved_rules), "customize_sync_rules reloads saved .kwrok/rules.md");

    check(kgame::ui_action(app, kgame::ACT_CUSTOMIZE_TAB_BASE + 3, 570) && app.customize_tab == 3, "switch to Subagents tab");
    render_pass(host, tree, els, scene, images, book, app, 580);
    check(kgame::ui_action(app, kgame::ACT_CUSTOMIZE_TAB_BASE + 2, 590) && app.customize_tab == 2, "switch to Skills tab");
    render_pass(host, tree, els, scene, images, book, app, 600);
    check(kgame::ui_action(app, kgame::ACT_CUSTOMIZE_TRY_SKILL_BASE + 3, 610), "Try /diff skill in chat");
    check(app.top_view == kgame::TopView.Workspace && kgame::str_eq(kgame::ed_composer.text, "/diff"), "returned to Workspace with /diff in composer");

    // 6. `/` Slash Skills Menu (`src/slash_menu.k`): open, live filter, Tab autocomplete & Enter execute
    kgame::editor_set(kgame::ED_COMPOSER, "/");
    app.active_editor_id=kgame::ED_COMPOSER;
    render_pass(host,tree,els,scene,images,book,app,610);
    check(kgame::slash_show(app,611),"open command catalog");
    let _=kgame::slash_tick(app,640);
    render_pass(host,tree,els,scene,images,book,app,640);
    let slash_first=kgame::element_rect(tree,kgame::SLASH_ROW+11);
    let slash_second=kgame::element_rect(tree,kgame::SLASH_ROW+19);
    let slash_menu=kgame::element_rect(tree,kgame::SLASH_MENU);
    // The scrollable list reserves an additional 8 pt beside the highlight.
    check(kgame::slash_menu.rows[0]==11 && slash_first.h==32 && slash_second.y==slash_first.y+32 &&
        slash_first.w==slash_menu.w-16 && slash_first.x==slash_menu.x+4 && slash_first.y==slash_menu.y+4 &&
        kgame::slash_hit(tree,slash_first.x+16,slash_first.y+16)==0 &&
        kgame::slash_hit(tree,slash_menu.x+slash_menu.w-6,slash_first.y+16)==-1,"command row size, order or hit target");
    kgame::slash_close(app,645);
    kgame::editor_set(kgame::ED_COMPOSER, "/re");
    app.active_editor_id = kgame::ED_COMPOSER;
    render_pass(host, tree, els, scene, images, book, app, 650);
    check(kgame::slash_show(app, 660) && kgame::slash_menu.open, "open / slash skills menu");
    check(kgame::slash_menu.count >= 3 && kgame::slash_menu.rows[0] == 2 && kgame::slash_menu.rows[1] == 7 && kgame::slash_menu.rows[2] == 8, "/re ranks prefix matches /review and /read ahead of substring /grep");
    render_pass(host, tree, els, scene, images, book, app, 780);
    let down_key = [gfx::Event { kind: gfx::EVENT_KEY, scancode: gfx::scancode("Down") as i32, down: true, .. }];
    check(kgame::slash_events(app, tree, down_key, 790) && kgame::slash_menu.cursor == 1, "Down selects /read in slash menu");
    let tab_key = [gfx::Event { kind: gfx::EVENT_KEY, scancode: gfx::scancode("Tab") as i32, down: true, .. }];
    check(kgame::slash_events(app, tree, tab_key, 800) && !kgame::slash_menu.open && kgame::str_eq(kgame::ed_composer.text, "/read "), "Tab autocompletes /read with trailing space");

    kgame::editor_set(kgame::ED_COMPOSER, "/plan");
    check(kgame::slash_show(app, 810) && kgame::slash_menu.open && kgame::slash_menu.count == 1, "/plan filter");
    let enter_key = [gfx::Event { kind: gfx::EVENT_KEY, scancode: gfx::scancode("Return") as i32, down: true, .. }];
    let si = kgame::find_session_idx(app, app.composer_session);
    check(si >= 0 && !app.sessions[si].planning, "plan mode initially off");
    check(kgame::slash_events(app, tree, enter_key, 820) && !kgame::slash_menu.open && app.sessions[si].planning && kgame::ed_composer.text.len == 0, "Enter on /plan toggles plan mode and clears slash token");

    // 7. Centered settings and masked API key cursor placement.
    check(kgame::ui_action(app, kgame::ACT_NAV_SETTINGS, 850) && app.top_view == kgame::TopView.Settings, "open settings");
    app.settings_section = kgame::SettingsSection.Providers;
    kgame::editor_set(kgame::ED_API_KEY, "sk-grok-secret-key-12345");
    render_pass(host, tree, els, scene, images, book, app, 860);
    let sf_rect = kgame::element_rect(tree, kgame::SETTINGS_FRAME);
    check(sf_rect.x==120 && sf_rect.y==50 && sf_rect.w==1200 && sf_rect.h==800, "centered settings bounds");
    let key_rect = kgame::element_rect(tree, 9200 + kgame::ED_API_KEY);
    check(key_rect.w > 80 && key_rect.h >= 24, "ED_API_KEY box rendered in Settings");
    check(kgame::point_in_editor(app, tree, key_rect.x + 42.0, key_rect.y + key_rect.h * 0.5, 1, false), "click inside masked ED_API_KEY");
    check(app.active_editor_id == kgame::ED_API_KEY && kgame::ed_api_key.selection.cursor > 0 && kgame::ed_api_key.selection.cursor < 24, "masked ED_API_KEY click placed caret mid-token");

    // 8. Automations Hourly Schedule Time Parser (`flow_parse_schedule_time`)
    check(kgame::flow_parse_time("23:59") == 2359 && kgame::flow_parse_time(":15") == -1, "strict flow_parse_time preserved");
    check(kgame::flow_parse_schedule_time(":15", true) == 15 && kgame::flow_parse_schedule_time("45", true) == 45 &&
          kgame::flow_parse_schedule_time("0", true) == 0 && kgame::flow_parse_schedule_time("60", true) == -1 &&
          kgame::flow_parse_schedule_time(":15", false) == -1, "hourly minute schedule parsing");

    // 9. Tool Approval `Always Run` (`ACT_APPROVE_ALWAYS_BASE`) + Chat Fork (`ACT_FORK_CHAT`)
    check(kgame::ui_action(app, kgame::ACT_NAV_WORKSPACE, 900) && app.top_view == kgame::TopView.Workspace, "return to Workspace");
    app.sessions[si].planning = false;
    app.sessions[si].permission = kgame::PermissionMode.AskBeforeEdits;
    let appr_id = kgame::alloc_id(app);
    app.messages.push(kgame::ChatMsg {
        id: appr_id, session_id: app.sessions[si].id, kind: kgame::MsgKind.ToolApproval,
        title: app.put_txt("需要执行确认"), body: app.put_txt("pwd"), approval_cmd: app.put_txt("pwd"), approval_state: 0, ..
    });
    check(kgame::ui_action(app, kgame::ACT_APPROVE_ALWAYS_BASE + appr_id, 910), "Always Run action succeeded");
    check(app.sessions[si].permission == kgame::PermissionMode.FullAccess, "Always Run upgraded session permission to FullAccess");
    let before_fork = app.sessions.len;
    check(kgame::ui_action(app, kgame::ACT_FORK_CHAT, 920) && app.sessions.len == before_fork + 1, "Fork chat creates cloned session");

    // 10. Browser Responsive Viewport Presets inside Right Apps Panel (`WEB_VP_390`)
    check(kgame::web_new(app, 0, "index.html", 950) && app.web_tabs.len == 1, "open local index.html in browser");
    kgame::apps_open_tab(app, kgame::AppsTab.Browser, 955);
    app.apps_fullscreen = true;
    let web_tid = app.web_tabs[0].tab;
    check(kgame::ui_action(app, kgame::web_button(0, kgame::WEB_VP_390), 960) && app.web_tabs[0].viewport_preset == 390, "select 390px mobile viewport");
    render_pass(host, tree, els, scene, images, book, app, 970);
    render_pass(host, tree, els, scene, images, book, app, 1260);
    let web_rect = kgame::element_rect(tree, kgame::WEB_NODE + web_tid);
    check(abs(web_rect.w - 390.0) < 1.5, "browser WEB_NODE constrained to 390pt responsive width");
    check(kgame::ui_action(app, kgame::web_button(0, kgame::WEB_VP_AUTO), 1270) && app.web_tabs[0].viewport_preset == 0, "reset to Auto viewport");
    render_pass(host, tree, els, scene, images, book, app, 1290);
    let full_web_rect = kgame::element_rect(tree, kgame::WEB_NODE + web_tid);
    check(full_web_rect.w > 900.0, "Auto viewport restores full browser width");
    app.apps_fullscreen = false;
    app.apps_panel_open = false;

    // Exercise the wide feed and a real second input owner. Apps and terminal
    // tabs must never be chosen as the next chat after a close command.
    app.reduced_motion=true;
    let origin=kgame::active_session_id(app);
    app.messages.push(kgame::ChatMsg {id:kgame::alloc_id(app),session_id:origin,kind:kgame::MsgKind.AssistantText,
        body:app.put_txt("active chat"),..});
    kgame::editor_set(kgame::ED_COMPOSER,"draft on the left");
    app.diff_files.clear();
    app.diff_files.push(kgame::DiffFile {worktree_id:99,path:app.put_txt("other.k"),additions:333,..});
    for name in ["main.k","index.html","source/main.k","中文路径/消息.k","test.k"] {
        app.diff_files.push(kgame::DiffFile {worktree_id:20,path:app.put_txt(name),status_code:'?',additions:7,deletions:1,
            working:true,..});
    }
    let changes=kgame::chat_changes(app);
    check(changes.count==5 && changes.added==35 && changes.removed==5 && changes.rows[0]==1,
        "change preview included another worktree or lost the real diff index");
    app.worktrees[0].name=app.put_txt("main");
    render_pass(host,tree,els,scene,images,book,app,1292);
    check_shortcuts(els,tree);
    check(kgame::element_rect(tree,kgame::CHAT_REVIEW_CARD).w==0 &&
        els.element_action(tree,kgame::CHAT_REVIEW_HEADER)==0,
        "plain conversation inherited changed files from the working tree");
    app.messages.push(kgame::ChatMsg {id:kgame::alloc_id(app),session_id:origin,kar_turn:2,
        kind:kgame::MsgKind.UserPrompt,body:app.put_txt("update files"),..});
    for idx in 1..app.diff_files.len {
        app.messages.push(kgame::ChatMsg {id:kgame::alloc_id(app),session_id:origin,kar_turn:2,
            kind:kgame::MsgKind.ToolRow,title:app.put_txt("edit_file"),meta:app.put_txt("ok"),
            delta_add:7,delta_del:1,tool_path:app.diff_files[idx].path,..});
    }
    app.messages.push(kgame::ChatMsg {id:kgame::alloc_id(app),session_id:origin,kar_turn:2,
        kind:kgame::MsgKind.AssistantText,body:app.put_txt("updated files"),..});
    render_pass(host,tree,els,scene,images,book,app,1292);
    let card=kgame::element_rect(tree,kgame::CHAT_REVIEW_CARD);
    let file_action=els.element_action(tree,kgame::CHAT_REVIEW_ROW);
    let review_action=els.element_action(tree,kgame::CHAT_REVIEW_HEADER);
    check(abs(card.h-152)<1 && abs(card.w-738)<1 && abs(kgame::element_rect(tree,kgame::CHAT_REVIEW_ROW+3).h-28)<1 &&
        kgame::element_rect(tree,kgame::CHAT_REVIEW_ROW+4).w==0,"change card bounds or preview limit");
    check(file_action>0 && review_action>0 && kgame::ui_action(app,review_action,1292) &&
        app.active_diff_file==1 && !app.review.all,"mixed worktree review targeted an unrelated file");
    app.apps_panel_open=false;
    let first=app.diff_files[1];
    app.diff_files[1]=app.diff_files[2];
    app.diff_files[2]=first;
    check(kgame::ui_action(app,file_action,1292) && app.apps_panel_open && app.active_diff_file==2 &&
        !app.review.all && app.apps_tab==kgame::AppsTab.Changes,"refreshed preview opened a different file");
    app.apps_panel_open=false;
    app.diff_files[2].path=app.put_txt("replacement.k");
    check(!kgame::ui_action(app,file_action,1292) && !app.apps_panel_open,"removed preview retargeted its replacement");
    app.diff_files.clear();
    app.diff_files.push(first);
    check(kgame::ui_action(app,kgame::REVIEW_ALL,1292) && app.review.all && app.apps_panel_open &&
        kgame::str_eq(kgame::ed_composer.text,"draft on the left"),"review all lost the draft");
    kgame::stop_review(app);
    kgame::reset_review_rows(app);
    app.review.all=false;
    app.active_diff_file= -1;
    app.apps_panel_open=false;
    app.diff_files.clear();
    render_pass(host,tree,els,scene,images,book,app,1292);
    check(kgame::element_rect(tree,kgame::CHAT_REVIEW_CARD).w==0 && kgame::chat_command(file_action).op==kgame::ChatOp.None,
        "clean workspace retained old preview actions");
    let rail=kgame::element_rect(tree,kgame::CHAT_SHORTCUTS);
    let bar=kgame::element_rect(tree,kgame::COMPOSER_BOX);
    check(abs(rail.w-260)<1 && abs(bar.w-764)<1 && bar.x+bar.w<=rail.x,"shortcut rail encroached on chat");
    app.full_width_chat=true;
    render_pass(host,tree,els,scene,images,book,app,1292);
    let wide_bar=kgame::element_rect(tree,kgame::COMPOSER_BOX);
    check(wide_bar.w>bar.w && wide_bar.w<=1184 && wide_bar.x+wide_bar.w<=rail.x &&
        kgame::element_rect(tree,kgame::CHAT_SHORTCUTS)==rail &&
        kgame::ed_composer.text=="draft on the left","wide follow-up must keep rail and draft");
    app.full_width_chat=false;
    render_pass(host,tree,els,scene,images,book,app,1292);
    let chat_bounds=kgame::element_rect(tree,kgame::PANE_NODE);
    var edge_count=0;
    for cmd in scene.commands {
        match cmd.paint {
            Gradient g => {
                if !g.vertical && cmd.rect.w==188 && cmd.rect.h==chat_bounds.h &&
                    cmd.rect.x+cmd.rect.w==chat_bounds.x+chat_bounds.w { edge_count+=1; }
            },
            _ => {},
        }
    }
    check(edge_count==1,"chat and title should share one right-edge gradient");
    let cold=tree.ids.get(kgame::CHAT_SHORTCUT_TOGGLE);
    guard cold else { abort("working location toggle missing"); }
    check(els.records[cold].element.alpha==0,"idle toggle must stay out of view");
    kgame::live_host.state.hover=kgame::CHAT_SHORTCUTS+5;
    render_pass(host,tree,els,scene,images,book,app,1292);
    let hot=tree.ids.get(kgame::CHAT_SHORTCUT_TOGGLE);
    guard hot else { abort("hover lost the rail toggle"); }
    let toggle=els.element_action(tree,kgame::CHAT_SHORTCUT_TOGGLE);
    check(els.records[hot].element.alpha==1 && toggle==kgame::ACT_CHAT_SHORTCUTS_TOGGLE &&
        kgame::ui_action(app,toggle,1292),"hovered shortcut could not collapse");
    kgame::live_host.state.hover=0;
    render_pass(host,tree,els,scene,images,book,app,1292);
    check(kgame::element_rect(tree,kgame::CHAT_SHORTCUTS+1).w==0 &&
        kgame::element_rect(tree,kgame::CHAT_SHORTCUTS+6).w==0 &&
        kgame::element_rect(tree,kgame::CHAT_SHORTCUT_TOGGLE).w==24 &&
        kgame::element_rect(tree,kgame::COMPOSER_BOX).w==764 && kgame::ed_composer.text=="draft on the left" &&
        kgame::ui_action(app,els.element_action(tree,kgame::CHAT_SHORTCUT_TOGGLE),1292),"restore shortcuts or preserve draft");
    render_pass(host,tree,els,scene,images,book,app,1292);
    check(kgame::element_rect(tree,kgame::CHAT_SHORTCUTS)==rail && kgame::element_rect(tree,kgame::COMPOSER_BOX)==bar,
        "restoring working location changed chat geometry");
    let side=els.element_action(tree,kgame::CHAT_SHORTCUTS+6);
    check(side==kgame::ACT_SPLIT_RIGHT && kgame::ui_action(app,side,1293) && app.focused_group==1 &&
        kgame::model_owner(app)!=origin && kgame::model_owner(app)==app.composer_session && kgame::ed_composer.text.len==0,
        "side chat must have an independent editor");
    let right=app.composer_session;
    kgame::editor_set(kgame::ED_COMPOSER,"right draft");
    render_pass(host,tree,els,scene,images,book,app,1294);
    check(kgame::element_rect(tree,kgame::CHAT_SHORTCUTS).w==0,"duplicate shortcuts inside split");
    let menu=els.element_action(tree,kgame::HEADER_MENU_NODE);
    check(menu==kgame::ACT_HEADER_PANE && kgame::ui_action(app,menu,1295) && kgame::grok_pop.group==0 &&
        kgame::grok_pop.owner==origin && kgame::str_eq(kgame::ed_composer.text,"draft on the left"),"inactive chat header targeted current tab");
    kgame::grok_pop_hide(app,1296);
    check(kgame::ui_action(app,kgame::ACT_FOCUS_GROUP_BASE+1,1297) && kgame::model_owner(app)==right &&
        kgame::str_eq(kgame::ed_composer.text,"right draft"),"refocusing side chat lost its draft");
    let prior=kgame::active_tab_id_for_group(app,1);
    let _=kgame::ensure_pane_tab(app,1,kgame::PaneKind.Terminal,"Background",kgame::ProviderKind.Anthropic,-1,-1);
    check(kgame::select_tab(app,prior,1299) && kgame::new_chat(app,1300) &&
        kgame::handle_action(app,kgame::ACT_CLOSE_CURRENT_TAB,1301) && kgame::model_owner(app)==right &&
        kgame::str_eq(kgame::ed_composer.text,"right draft"),"closing chat lost input to a background app");
    render_pass(host,tree,els,scene,images,book,app,1302);
    let close_side=els.element_action(tree,kgame::HEADER_CLOSE_SIDE_NODE+1);
    let right_idx=kgame::find_session_idx(app,right);
    check(close_side==kgame::ACT_CLOSE_SIDE_CHAT+1 && right_idx>=0 &&
        kgame::ui_action(app,close_side,1303) && app.split_layout==kgame::SplitLayout.Single &&
        app.focused_group==0 && kgame::model_owner(app)==origin && kgame::ed_composer.text=="draft on the left" &&
        app.sessions[right_idx].id==right && !app.sessions[right_idx].archived &&
        app.txt(app.sessions[right_idx].draft)=="right draft","side close lost a chat, draft or focus");
    check(!kgame::ui_action(app,close_side,1304) && kgame::ui_action(app,side,1305) &&
        kgame::ui_action(app,kgame::ACT_CLOSE_CURRENT_TAB,1306) && app.split_layout==kgame::SplitLayout.Single &&
        kgame::model_owner(app)==origin && kgame::ed_composer.text=="draft on the left",
        "stale side close or Cmd+W failed to restore the original chat");
    app.reduced_motion=false;
    // 11. Retina @2x 1806x1188 large-modal drop-shadow budget verification
    host.close(images);
    host_open = false;
    var host2x = desktop::Host { .. };
    var images2x = desktop::Images { .. };
    check(host2x.open("Grok @2x Large Modal E2E", 3612, 2376, true), "headless @2x Metal host open failed");
    defer host2x.close(images2x);
    host2x.pixel_scale = 2.0;
    check(kgame::upload_icon_atlas(images2x), "@2x icon atlas upload");
    app.viewport_w = 1806.0;
    app.viewport_h = 1188.0;
    check(kgame::ui_action(app, kgame::ACT_NAV_SETTINGS, 1320) && app.top_view == kgame::TopView.Settings, "@2x open centered settings");
    render_pass(host2x, tree, els, scene, images2x, book, app, 1480);
    check(kgame::ui_action(app, kgame::ACT_NAV_CUSTOMIZE, 1500) && app.top_view == kgame::TopView.Customize, "@2x open 7-Tab Customize hub");
    render_pass(host2x, tree, els, scene, images2x, book, app, 1620);
    check(kgame::ui_action(app, kgame::ACT_NAV_WORKSPACE, 1640), "@2x back to Workspace");
    app.floating_terminal_open = true;
    app.palette_open = true;
    app.picker = kgame::Picker.Jump;
    render_pass(host2x, tree, els, scene, images2x, book, app, 1800);
    app.picker = kgame::Picker.All;
    render_pass(host2x, tree, els, scene, images2x, book, app, 1920);
    app.palette_open = false;
    app.floating_terminal_open = false;

    kgame::out_line(str("PASS grok_alignment_e2e_test: ",kgame::ICON_COUNT-1," vector icons, zero Orca chrome, 248pt sidebar, Right Apps Panel, 3-tab Palette, 7-tab Customize, centered settings, Fork chat, / slash skills, Always Run, @2x Retina modal elevation"));
}
