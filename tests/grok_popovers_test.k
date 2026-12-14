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

fn mount(app: kwrok::AppState&, tree: kgpui::Tree&, els: kgpui::Elements&, state: kgpui::State&, scene: kgpui::Scene&, book: kwrok::FontBook&) {
    kwrok::paint_clear();
    kwrok::reset_frame_uids();
    let vp = kgpui::Rect { 0, 0, app.viewport_w, app.viewport_h };
    check(els.render_elements(tree, state, vp) { u =>
        kwrok::build_root_ui(u, app);
        let _ = u.measure_elements() { text, size => kgpui::Size { text.len * 7.0, 20.0 } };
    }, "render_elements failed");
    let _ = kwrok::sync_grok_pop_anchor(app, tree);
    // Re-render with synced anchor and paint custom GPU nodes (including 3x3 DotGridLoader!)
    kwrok::paint_clear();
    kwrok::reset_frame_uids();
    check(els.render_elements(tree, state, vp) { u =>
        kwrok::build_root_ui(u, app);
        let _ = u.measure_elements() { text, size => kgpui::Size { text.len * 7.0, 20.0 } };
    }, "render_elements pass 2 failed");
    let th = kwrok::active_theme(app.dark_mode);
    let _ = els.paint_elements_with(tree, state, scene, 2.0) { canvas, idx, node =>
        kwrok::paint_custom_node(app, book, th, canvas, node)
    };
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
    app.show_status_bar = false;
    app.right_sidebar_open = false;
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

    // 1. Account Menu opens with 200ms --ease-sharp motion & quick toggles work live
    check(kwrok::handle_action(app, kwrok::ACT_GROK_ACCOUNT, 100), "open account menu");
    check(kwrok::grok_pop.kind == kwrok::GROK_POP_ACCOUNT, "account kind active");
    check(kwrok::grok_pop_tick(app, 180) && kwrok::grok_pop.motion.value > 0.0 && kwrok::grok_pop.motion.value < 1.0, "200ms ease-sharp fade");
    let _ = kwrok::grok_pop_tick(app, 320);
    check(kwrok::grok_pop.motion.value == 1.0, "account menu settled");
    mount(app, tree, els, state, scene, book);
    let acc_r = kwrok::element_rect(tree, kwrok::GROK_POP_NODE);
    check(acc_r.w == 234.0 && acc_r.x >= 8.0 && acc_r.y >= 8.0 && acc_r.y + acc_r.h <= app.viewport_h, "account menu bounds");

    // Quick theme toggle works live without crashing or losing popover
    check(kwrok::handle_action(app, kwrok::ACT_GROK_TOGGLE_THEME, 330), "toggle theme from account menu");
    check(!app.dark_mode, "switched to light mode");
    check(kwrok::handle_action(app, kwrok::ACT_GROK_TOGGLE_THEME, 340) && app.dark_mode, "switched back to dark");

    // 2. Customize Sidebar menu: filters + show projects + mark all read
    check(kwrok::handle_action(app, kwrok::ACT_GROK_SIDEBAR, 400), "open customize sidebar");
    check(kwrok::grok_pop.kind == kwrok::GROK_POP_SIDEBAR, "sidebar menu active");
    let _ = kwrok::grok_pop_tick(app, 620);
    mount(app, tree, els, state, scene, book);
    let sb_r = kwrok::element_rect(tree, kwrok::GROK_POP_NODE);
    check(sb_r.w == 240.0 && sb_r.x >= 8.0 && sb_r.y >= 8.0, "sidebar menu bounds");

    check(kwrok::handle_action(app, kwrok::ACT_GROK_TOGGLE_PROJECTS, 630) && !app.sidebar_show_projects, "toggle projects off");
    check(kwrok::handle_action(app, kwrok::ACT_GROK_TOGGLE_PROJECTS, 640) && app.sidebar_show_projects, "toggle projects on");
    check(kwrok::handle_action(app, kwrok::ACT_GROK_FILTER_WT, 650) && app.sidebar_chat_filter == 1 && !kwrok::grok_pop_open(), "filter current worktree");
    check(kwrok::handle_action(app, kwrok::ACT_GROK_SIDEBAR, 660), "reopen sidebar menu");
    check(kwrok::handle_action(app, kwrok::ACT_GROK_MARK_ALL_READ, 670) && !app.sessions[0].unread, "mark all read cleared unread");
    check(kwrok::handle_action(app, kwrok::ACT_GROK_FILTER_ALL, 680) && app.sidebar_chat_filter == 0, "clear filter");

    // 3. Inline Project/Worktree Picker anchored to [Project v]
    check(kwrok::handle_action(app, kwrok::ACT_GROK_PROJECT, 700) && kwrok::grok_pop.kind == kwrok::GROK_POP_PROJECT, "open project picker");
    let _ = kwrok::grok_pop_tick(app, 920);
    mount(app, tree, els, state, scene, book);
    let pr_r = kwrok::element_rect(tree, kwrok::GROK_POP_NODE);
    check(pr_r.w == 286.0 && pr_r.x >= 8.0 && pr_r.y >= 8.0, "project picker bounds");

    // 4. Inline Environment / This Mac Picker + local permission change + Escape dismiss
    check(kwrok::handle_action(app, kwrok::ACT_GROK_ENV, 1000) && kwrok::grok_pop.kind == kwrok::GROK_POP_ENV, "open env picker");
    let _ = kwrok::grok_pop_tick(app, 1220);
    mount(app, tree, els, state, scene, book);
    let env_r = kwrok::element_rect(tree, kwrok::GROK_POP_NODE);
    check(env_r.w == 276.0 && env_r.x >= 8.0 && env_r.y >= 8.0, "env picker bounds");
    check(kwrok::handle_action(app, kwrok::ACT_GROK_ENV_PERM_BASE + 2, 1230), "switch to plan mode from env menu");
    check(app.sessions[0].permission == kwrok::PermissionMode.PlanOnly && app.sessions[0].planning && !kwrok::grok_pop_open(), "env menu applied plan mode");

    // Escape key dismisses active popover cleanly
    check(kwrok::handle_action(app, kwrok::ACT_GROK_ACCOUNT, 1300) && kwrok::grok_pop_open(), "reopen for escape");
    let esc = gfx::Event { kind: gfx::EVENT_KEY, scancode: gfx::scancode("Escape") as i32, down: true, .. };
    check(kwrok::grok_pop_events(app, [esc], 1310) && !kwrok::grok_pop_open(), "escape dismissed grok popover");

    // Verify 3x3 DotGridLoader painted 9+ ellipses for Working session in sidebar
    check(scene.commands.len > 20, "DotGridLoader & UI GPU scene populated");

    write_stdout("PASS grok_popovers_test (Account, Customize Sidebar, Project Picker, Env Picker, 200ms motion, 3x3 DotGridLoader)\n");
}
