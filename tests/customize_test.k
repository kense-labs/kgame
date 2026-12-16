import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import os;
import kwrok from "..";

fn check(ok:bool,msg:const u8[:]) {
    if !ok { abort(msg); }
}
fn mount(app:kwrok::AppState&,els:kgpui::Elements&,tree:kgpui::Tree&,state:kgpui::State&) {
    kwrok::market_sync_search(app);
    kwrok::market_before_layout(app,tree);
    if app.reset_changes_scroll {
        let _=app.page_scroll.scroll_to_top(tree);
        app.reset_changes_scroll=false;
    }
    kwrok::paint_clear();
    kwrok::reset_frame_uids();
    let vp=kgpui::Rect {0,0,app.viewport_w,app.viewport_h};
    check(els.render_elements(tree,state,vp) { u =>
        let root=u.child(-1,kgpui::div(1).flex_col().size_full());
        kwrok::build_customize_page(u,root,app,kwrok::dark_theme(),kwrok::compute_effective_layout(app));
        kwrok::installed_scope_menu(u,root,app,kwrok::dark_theme());
        let _=u.measure_elements() { text,size => kgpui::Size {text.len*7,18} };
    },"mount marketplace");
    kwrok::market_after_layout(app,tree);
}

fn market_hit(els:kgpui::Elements&,tree:kgpui::Tree&,action:i64) -> bool {
    for target in tree.targets {
        if !target.enabled || els.element_action(tree,target.id)!=action { continue; }
        let b=target.bounds;
        let hit=tree.hit_target(kgpui::Point {b.x+b.w/2,b.y+b.h/2});
        return b.w>0 && b.h>=24 && els.element_action(tree,hit)==action;
    }
    false
}

fn fixture_preview(index:i64) -> u8[>..] {
    // Substitute only the network response. The real install action below
    // still validates the pinned path, document and exclusive destination.
    let item=kwrok::market.items[kwrok::market.detail];
    let name=str(kwrok::market_skill(item,index));
    check(kwrok::market.pid<0 && kwrok::market.skill<0 && kwrok::market_raw_url(item,index).len>0,
          "pinned offline preview");
    kwrok::market.skill=index;
    kwrok::market.reply.append(str("---\nname: ",name,"\ndescription: Local fixture\n---\nPreview only.\n"));
    kwrok::market.preview_ready=kwrok::market_valid_skill(name,kwrok::market.reply);
    name
}

fn fixture_market_apply(app:kwrok::AppState&,home:const u8[:]) {
    var hits:i64[>..<]=[];
    kwrok::market_matches(0,"Datadog",hits);
    check(hits.len==1 && kwrok::handle_action(app,kwrok::ACT_NAV_CUSTOMIZE,31) &&
          kwrok::handle_action(app,kwrok::MARKET_DETAIL+hits[0],32) &&
          kwrok::handle_action(app,kwrok::MARKET_RELATED,33) && !kwrok::handle_action(app,kwrok::MARKET_APPLY,34),
          "linked skill cannot load before explicit installation");
    let first=fixture_preview(0);
    let path=str(home,"/.kwrok/skills/",first,"/SKILL.md");
    check(stat_kind(path,false)==0 && kwrok::handle_action(app,kwrok::MARKET_INSTALL,35) &&
          kwrok::market.installed && !kwrok::market.preview_ready && !kwrok::handle_action(app,kwrok::MARKET_INSTALL,36) &&
          kwrok::ed_composer.text.len==0 && app.messages.len==0,"install does not enter or submit a command");
    check(write_file(path,str("---\nname: ",first,"\ndescription: Local fixture\n---\nChanged text.\n")) &&
          kwrok::handle_action(app,kwrok::MARKET_APPLY,37) && !kwrok::market.installed &&
          kwrok::ed_composer.text.len==0 && app.top_view==kwrok::TopView.Customize,
          "changed file with same name and size must be reviewed again");
    let next=fixture_preview(1);
    check(kwrok::handle_action(app,kwrok::MARKET_INSTALL,38) && kwrok::market.installed,"install reviewed document");
    var els=kgpui::Elements {..};
    var tree=kgpui::Tree {..};
    var state=kgpui::State {..};
    app.viewport_w=1260;
    app.viewport_h=900;
    mount(app,els,tree,state);
    check(market_hit(els,tree,kwrok::MARKET_APPLY) && !market_hit(els,tree,kwrok::MARKET_INSTALL),
          "installed document displays a real load action");
    kwrok::editor_set(kwrok::ED_COMPOSER,"draft");
    let _=kwrok::ed_composer.select_range(3,1);
    check(kwrok::handle_action(app,kwrok::MARKET_APPLY,39) && kwrok::market.installed &&
          kwrok::ed_composer.text=="draft" && kwrok::ed_composer.selection.anchor==3 &&
          kwrok::ed_composer.selection.cursor==1 && app.top_view==kwrok::TopView.Customize,
          "post-install load protects the current draft and selection");
    kwrok::editor_set(kwrok::ED_COMPOSER,"");
    let sid=app.composer_session;
    check(kwrok::handle_action(app,kwrok::MARKET_APPLY,40) && app.top_view==kwrok::TopView.Workspace &&
          app.composer_session==sid && app.active_editor_id==kwrok::ED_COMPOSER &&
          kwrok::ed_composer.text==str("/skill ",next) && app.messages.len==0 && !kwrok::market.installed &&
          !kwrok::handle_action(app,kwrok::MARKET_APPLY,41),"prefill once without sending");
    kwrok::editor_set(kwrok::ED_COMPOSER,"");
    app.top_view=kwrok::TopView.Customize;
    kwrok::market_open(app,true);
    mount(app,els,tree,state);
    let changed=kwrok::market_installed_index(app,first,home);
    let clean=kwrok::market_installed_index(app,next,home);
    check(changed>=0 && clean>=0 && !app.skills[changed].from_market && app.skills[clean].from_market &&
          kwrok::handle_action(app,kwrok::INSTALLED_EDIT,42),"only unmodified installations have a valid receipt");
    let brand=kwrok::installed_package(app,app.skills[clean]);
    check(brand>=0 && kwrok::market_title(kwrok::market.items[brand])=="Datadog" &&
          kwrok::installed_package(app,app.skills[changed])<0,"only matching package receipts inherit branding");
    mount(app,els,tree,state);
    let prepare=kwrok::INSTALLED_REMOVE+clean;
    let confirm=kwrok::INSTALLED_CONFIRM+clean;
    check(!kwrok::handle_action(app,kwrok::INSTALLED_REMOVE+changed,43) &&
          !kwrok::handle_action(app,confirm,44) && market_hit(els,tree,prepare) &&
          kwrok::handle_action(app,prepare,45),"uninstall needs an explicit request on a managed skill");
    mount(app,els,tree,state);
    check(market_hit(els,tree,confirm) && kwrok::handle_action(app,kwrok::INSTALLED_CANCEL+clean,46) &&
          !kwrok::handle_action(app,confirm,47),"cancel disarms confirmation");
    let file=str(home,"/.kwrok/skills/",next,"/SKILL.md");
    let extra=str(home,"/.kwrok/skills/",next,"/notes.txt");
    check(write_file(extra,"manual") && !kwrok::market_archive_document(home,next,file) &&
          stat_kind(file,false)==1 && delete_file(extra),"keep packages with extra user files");
    check(kwrok::handle_action(app,prepare,48) && kwrok::handle_action(app,confirm,49) &&
          stat_kind(file,false)==0 && stat_kind(path,false)==1 && !kwrok::market_already_installed(app,next),
          "confirmed uninstall retires the selected package and refreshes discovery");
}

// Opt in explicitly. The default test run stays offline. fixture_switch has
// already bound HOME and the active worktree to isolated temporary folders.
fn live_market_package(app:kwrok::AppState&,home:const u8[:]) {
    var live:u8[>..]=[];
    if !env("KWORK_TEST_LIVE_MARKET",live) || live!="1" { return; }
    check(!kwrok::market_offline(),"unset KWORK_MARKET_OFFLINE for the live market test");
    var hits:i64[>..<]=[];
    kwrok::market_matches(kwrok::MARKET_GROUPS,"modern-web-guidance",hits);
    let start=clock_ns()/1000000;
    check(hits.len==1 && kwrok::handle_action(app,kwrok::ACT_NAV_CUSTOMIZE,start) &&
          kwrok::handle_action(app,kwrok::MARKET_DETAIL+hits[0],start) &&
          kwrok::handle_action(app,kwrok::MARKET_PACKAGE,start) && kwrok::market.pid>=0,
          "start pinned package download");
    while kwrok::market.pid>=0 {
        let now=clock_ns()/1000000;
        check(now-start<35000,"bounded download of two documents");
        let _=kwrok::poll_customize_market(app,now);
        sleep_ms(4);
    }
    let item=kwrok::market.items[hits[0]];
    let source=kwrok::market_source(item);
    let now=clock_ns()/1000000;
    check(kwrok::market.preview_ready && kwrok::market.documents.len==2 &&
          !kwrok::market_already_installed(app,"chrome-extensions") &&
          kwrok::handle_action(app,kwrok::MARKET_NEXT_DOC,now) &&
          kwrok::handle_action(app,kwrok::MARKET_INSTALL,now) && kwrok::market.installed,
          "confirm both documents only after download");
    var cold=kwrok::AppState {..};
    kwrok::discover_skills(cold,"");
    for name in ["chrome-extensions","modern-web-guidance"] {
        var body:u8[>..]=[];
        check(kwrok::market_installed_index(cold,name,home)>=0 && kwrok::market_component(cold,name,source)>=0 &&
              kwrok::read_skill_body(cold,name,body) && body.len>100,"live package usable after restart");
    }
    check(kwrok::handle_action(app,kwrok::MARKET_APPLY,now) && kwrok::ed_composer.text=="/skill modern-web-guidance" &&
          app.messages.len==0,"load the selected verified document without sending");
    kwrok::editor_set(kwrok::ED_COMPOSER,"");
    write_stdout("PASS live pinned plugin download, install, rediscovery and chat load\n");
}

fn fixture_install() {
    let home=str("/tmp/kwork-market-",getpid(),"-",time_ns());
    let skill="fixture-only";
    let text="---\nname: fixture-only\ndescription: Offline test fixture\n---\n# Fixture\nLocal example.\n";
    let other="---\nname: fixture-only\ndescription: Duplicate\n---\n# Fixture\nReplacement.\n";
    let base=str(home,"/.kwrok/skills/");
    let path=str(base,skill,"/SKILL.md");
    check(stat_kind(home,false)==0 && make_dir(home),"isolated market fixture");
    check(!kwrok::market_install_document(home,"../other",text) &&
          !kwrok::market_install_document(home,"different",text) &&
          !kwrok::market_install_document(home,skill,"<html>error</html>") &&
          !is_dir(str(home,"/.kwrok")),"reject traversal, identity mismatch and invalid downloads before writing");
    check(kwrok::market_install_document(home,skill,text),"publish document in fixture home");
    var bytes:u8[>..]=[];
    check(!kwrok::market_install_document(home,skill,other) && read_file(path,bytes) &&
          kwrok::str_eq(bytes,text),"do not overwrite existing skill");
    var app=kwrok::AppState {..};
    kwrok::scan_skills_root(app,base,1);
    check(app.skills.len==1 && kwrok::market_already_installed(app,skill),"installed document uses existing skill discovery");
    check(delete_file(path) && delete_dir(str(base,skill)) && delete_dir(base) &&
          delete_dir(str(home,"/.kwrok")) && delete_dir(home),"clean isolated fixture");
}

fn fixture_tools(dir:const u8[:],label:const u8[:]) {
    let folder=str(dir,"/.kwrok");
    let skills=str(folder,"/skills");
    let pkg=str(skills,"/shared");
    check(make_dir(dir) && make_dir(folder) && make_dir(skills) && make_dir(pkg),"worktree tools fixture");
    check(write_file(str(pkg,"/SKILL.md"),str("---\nname: shared\ndescription: ",label,"\n---\n",label)),
          "tree-specific skill with a common name");
    check(write_file(str(folder,"/mcp.json"),str("{\"mcpServers\":{\"fixture\":{\"command\":\"/missing/",label,"\"}}}")),
          "tree-specific server with a common name");
}

fn fixture_commands(app:kwrok::AppState&) {
    let diff=kwrok::ACT_CUSTOMIZE_TRY_SKILL_BASE+3;
    let goal=kwrok::ACT_CUSTOMIZE_TRY_EXTRA_BASE;
    let skills=kwrok::ACT_CUSTOMIZE_TAB_BASE+2;
    let commands=kwrok::ACT_CUSTOMIZE_TAB_BASE+5;
    let draft="已有草稿";
    kwrok::editor_set(kwrok::ED_COMPOSER,draft);
    let _=kwrok::ed_composer.select_range(1,3);
    check(kwrok::handle_action(app,kwrok::ACT_NAV_CUSTOMIZE,10) && kwrok::handle_action(app,skills,11),"open skills");
    for action in [diff,goal,kwrok::MARKET_LOAD,kwrok::ACT_KAR_LOAD_SKILL_BASE] {
        check(kwrok::handle_action(app,action,12) && app.top_view==kwrok::TopView.Customize &&
            kwrok::ed_composer.text==draft && kwrok::ed_composer.selection.anchor==1 &&
            kwrok::ed_composer.selection.cursor==3 && app.messages.len==0,"use must not clobber a draft or its selection");
    }
    check(kwrok::handle_action(app,commands,13) && kwrok::handle_action(app,goal+8,14) &&
          app.top_view==kwrok::TopView.Customize && !kwrok::market.managing && kwrok::ed_composer.text==draft,
          "/add-plugin navigates directly without touching chat");
    check(kwrok::handle_action(app,commands,15) && kwrok::handle_action(app,goal+9,16) &&
          app.top_view==kwrok::TopView.Automations && kwrok::ed_composer.text==draft &&
          !kwrok::handle_action(app,goal,17),"/automate navigates and rejects stale command presses");
    kwrok::editor_set(kwrok::ED_COMPOSER,"");
    let sid=app.composer_session;
    let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Editor,"file",kwrok::ProviderKind.Shell,sid,-1);
    app.apps_fullscreen=true;
    check(kwrok::handle_action(app,kwrok::ACT_NAV_CUSTOMIZE,18) && kwrok::handle_action(app,commands,19) &&
          kwrok::handle_action(app,goal,20) && app.top_view==kwrok::TopView.Workspace &&
          app.active_editor_id==kwrok::ED_COMPOSER && !app.apps_fullscreen && app.composer_session==sid &&
          kwrok::ed_composer.text=="/goal " && app.messages.len==0,"reveal chat and prefill a command from a file");
    kwrok::editor_set(kwrok::ED_COMPOSER,"");
    check(kwrok::handle_action(app,kwrok::ACT_NAV_CUSTOMIZE,21) && kwrok::handle_action(app,skills,22) &&
          kwrok::handle_action(app,kwrok::MARKET_LOAD,23) && kwrok::ed_composer.text=="/skill shared" &&
          app.messages.len==0,"load uses the current chat without sending");
    kwrok::editor_set(kwrok::ED_COMPOSER,"");
}

fn fixture_rules(home:const u8[:]) {
    let a=str(home,"/rules-a");
    let b=str(home,"/rules-b");
    let folder_a=str(a,"/.kwrok");
    let folder_b=str(b,"/.kwrok");
    let path=str(folder_a,"/rules.md");
    let first="保留草稿 A";
    let second="a different draft";
    let rules=kwrok::ACT_CUSTOMIZE_TAB_BASE+4;
    let save=kwrok::ACT_CUSTOMIZE_SAVE_RULES;
    let discard=kwrok::ACT_CUSTOMIZE_DISCARD_RULES;
    let confirm=kwrok::ACT_CUSTOMIZE_CONFIRM_DISCARD;
    check(make_dir(a) && make_dir(b),"isolated rules directories");
    var app=kwrok::AppState {..};
    app.worktrees.push(kwrok::WorktreeInfo {id:1,path:app.put_txt(a),..});
    app.worktrees.push(kwrok::WorktreeInfo {id:2,path:app.put_txt(b),..});
    app.sessions.push(kwrok::SessionInfo {id:11,worktree_id:1,..});
    app.sessions.push(kwrok::SessionInfo {id:12,worktree_id:2,..});
    kwrok::switch_active_worktree(app,1,1,false);
    check(kwrok::handle_action(app,kwrok::ACT_NAV_CUSTOMIZE,2) && kwrok::handle_action(app,rules,3) &&
          kwrok::ed_customize_rules.insert_text(first) && kwrok::ed_customize_rules.select_range(4,1) &&
          kwrok::rules_pending(app,0),"unsaved rules are protected before repaint");
    kwrok::switch_active_worktree(app,999,4,false);
    check(kwrok::ed_customize_rules.text==first && app.customize_rules_worktree==1,
          "failed switch keeps the active editor");
    kwrok::switch_active_worktree(app,2,5,false);
    check(!kwrok::handle_action(app,save,6) && kwrok::rules_pending(app,0) && !kwrok::rules_pending(app,1) &&
          kwrok::handle_action(app,rules,7) && kwrok::ed_customize_rules.text.len==0 &&
          !kwrok::ed_customize_rules.undo() && kwrok::ed_customize_rules.insert_text(second),
          "late save and undo cannot transfer rules into another directory");
    let state=kwrok::serialize_state_json(app);
    check(!kwrok::str_contains_ci(state,first) && !kwrok::str_contains_ci(state,second) &&
          stat_kind(folder_a,false)==0 && stat_kind(folder_b,false)==0,"neither parked nor active rules are persisted");
    kwrok::switch_active_worktree(app,1,8,false);
    check(kwrok::handle_action(app,rules,9) && kwrok::ed_customize_rules.text==first &&
          kwrok::ed_customize_rules.selection.anchor==4 && kwrok::ed_customize_rules.selection.cursor==1 &&
          !kwrok::ed_customize_rules.undo() && app.customize_rules_dirty && app.rules_bytes.len==second.len &&
          app.worktrees[1].rules_draft.text.start==0,"restore selection and reclaim only the restored draft");
    var bytes:u8[>..]=[];
    check(kwrok::handle_action(app,save,10) && !kwrok::rules_pending(app,0) && read_file(path,bytes) &&
          kwrok::str_eq(bytes,first) && stat_kind(folder_b,false)==0,"save targets only the owning tree");
    kwrok::editor_set(kwrok::ED_CUSTOMIZE_RULES,"");
    kwrok::switch_active_worktree(app,2,11,false);
    check(kwrok::handle_action(app,rules,12) && kwrok::ed_customize_rules.text==second &&
          app.rules_bytes.len==0 && kwrok::rules_pending(app,0) && app.worktrees[0].rules_draft.text.len==0,
          "explicit empty edit survives buffer compaction");
    check(symlink(folder_a,folder_b),"create redirected rules directory");
    check(kwrok::handle_action(app,save,13) && app.toast_is_warning && kwrok::rules_pending(app,1) &&
          kwrok::ed_customize_rules.text==second,"reject redirected writes without losing edits");
    bytes.clear(); // read_file appends to its destination
    check(read_file(path,bytes) && kwrok::str_eq(bytes,first),"redirected save modified the other tree");
    check(delete_file(folder_b),"remove test symlink");
    check(kwrok::handle_action(app,discard,14) && kwrok::handle_action(app,kwrok::ACT_CUSTOMIZE_KEEP_RULES,15) &&
          kwrok::ed_customize_rules.text==second && kwrok::handle_action(app,discard,16) &&
          kwrok::ed_customize_rules.insert_text("!") && !kwrok::handle_action(app,confirm,17) &&
          kwrok::rules_pending(app,1),"cancel and stale confirmation cannot discard a newer edit");
    check(kwrok::handle_action(app,discard,18) && kwrok::handle_action(app,confirm,19) &&
          !kwrok::rules_pending(app,1) && kwrok::ed_customize_rules.text.len==0 && stat_kind(folder_b,false)==0,
          "confirmed discard reloads the saved state without creating a file");
    kwrok::switch_active_worktree(app,1,20,false);
    check(kwrok::handle_action(app,rules,21) && app.customize_rules_dirty && kwrok::ed_customize_rules.text.len==0 &&
          kwrok::handle_action(app,save,22) && !kwrok::rules_pending(app,0) && stat_kind(path,false)==1 &&
          stat_size(path,false)==0 && app.rules_bytes.len==0,"save an explicit deletion without restoring old bytes");
}

fn fixture_switch() {
    let home=str("/private/tmp/kwork-integration-fixture-",getpid(),"-",time_ns());
    let left=str(home,"/left");
    let right=str(home,"/right");
    check(stat_kind(home,false)==0 && make_dir(home) && chmod(home,448),"private worktree sandbox");
    var out:u8[>..]=[];
    var err:u8[>..]=[];
    defer { let _=kwrok::run_cmd_sync(["/bin/rm","-rf","--",home],"/",out,err,3000); }
    var prior:u8[>..]=[];
    let had_home=env("HOME",prior);
    check(setenv("HOME",home),"isolated integration home");
    defer {
        if had_home { let _=setenv("HOME",prior); }
        else { let _=unsetenv("HOME"); }
    }
    fixture_tools(left,"left_only");
    fixture_tools(right,"right_only");
    var app=kwrok::AppState {..};
    app.worktrees.push(kwrok::WorktreeInfo {id:1,path:app.put_txt(left),..});
    app.worktrees.push(kwrok::WorktreeInfo {id:2,path:app.put_txt(right),..});
    app.sessions.push(kwrok::SessionInfo {id:11,worktree_id:1,..});
    app.sessions.push(kwrok::SessionInfo {id:12,worktree_id:2,..});
    kwrok::switch_active_worktree(app,1,1,false);
    check(app.skills.len==1 && app.txt(app.skills[0].desc)=="left_only" && app.mcp_servers.len==1 &&
          !app.mcp_servers[0].connected && app.mcp_servers[0].last_error.len==0,"first visit reads config without probing");
    app.mcp_servers[0].connected=true;
    app.mcp_servers[0].tool_count=1;
    app.mcp_tools.push(kwrok::McpToolInfo {server_idx:0,server_name:app.mcp_servers[0].name,name:app.put_txt("left_tool"),..});
    app.agent_loops.push(kwrok::LiveAgentLoop {session_id:11,active:true,waiting_approval:true,..});
    kwrok::switch_active_worktree(app,2,2,false);
    check(app.skills.len==1 && app.txt(app.skills[0].desc)=="right_only" && app.mcp_servers.len==1 &&
          app.txt(app.mcp_servers[0].command)=="/missing/right_only" && app.mcp_tools.len==0,
          "switch replaces both catalogs, including same-name overrides");
    kwrok::switch_active_worktree(app,999,3,false);
    check(app.active_worktree_id==2 && app.integration_tree==2,"failed navigation keeps the current registry");
    var payload:u8[>..]=[];
    kwrok::build_chat_payload(app,1,11,"fixture",left,payload);
    check(kwrok::str_contains_ci(payload,"left_only") && kwrok::str_contains_ci(payload,"mcp__fixture__left_tool") &&
          !kwrok::str_contains_ci(payload,"right_only") && app.integration_tree==2 && app.mcp_tools.len==0,
          "background turn uses the original skills and tool schema then restores the visible tree");
    check(kwrok::agent_exec_tool(app,11,left,"load_skill","{\"name\":\"shared\"}",4,out) &&
          kwrok::trim_slice(out)=="left_only" && app.txt(app.skills[0].desc)=="right_only","background skill lookup");
    check(!kwrok::agent_exec_tool(app,11,right,"load_skill","{\"name\":\"shared\"}",5,out) &&
          !kwrok::agent_exec_tool(app,11,right,"mcp__fixture__left_tool","{}",6,out) &&
          app.integration_tree==2 && app.txt(app.mcp_servers[0].command)=="/missing/right_only",
          "mismatched session and directory cannot use the foreground tree");
    app.agent_loops.clear();
    let size=app.arena_bytes.len;
    for _ in 3 {
        kwrok::select_integrations(app,1,true);
        check(app.mcp_tools.len==1 && app.mcp_servers[0].connected && app.mcp_tools[0].server_idx==0,"restore probed server");
        kwrok::select_integrations(app,2,true);
    }
    check(app.arena_bytes.len==size && app.parked_skills.len==1 && app.parked_servers.len==1,
          "revisiting the same worktrees reuses cached spans");
    check(write_file(str(left,"/.kwrok/mcp.json"),"{\"mcpServers\":{}}"),"change parked MCP configuration");
    kwrok::switch_active_worktree(app,1,7,false);
    check(app.mcp_tools.len==0 && app.mcp_servers.len==0,"changed configuration invalidates old tools");
    kwrok::forget_integrations(app,2);
    check(app.integration_tree==1 && app.parked_skills.len==0 && app.parked_servers.len==0 &&
          app.txt(app.skills[0].desc)=="left_only","dropping an inactive tree leaves the selected one intact");
    fixture_commands(app);
    fixture_market_apply(app,home);
    live_market_package(app,home);
    fixture_rules(home);
    installed_management(str(home,"/manage"));
}

fn installed_management(home:const u8[:]) {
    var prev:u8[>..]=[];
    check(env("HOME",prev) && make_dir(home) && setenv("HOME",home),"private installed list");
    defer { let _=setenv("HOME",prev); }
    kwrok::init_editors();
    let left=str(home,"/left");
    let right=str(home,"/right");
    fixture_tools(left,"left-only");
    fixture_tools(right,"right-only");
    let path=str(home,"/.kwrok/mcp.json");
    let config="{\"mcpServers\":{\"docs\":{\"command\":\"/never/start\",\"args\":[\"private-argument\"]},\"off\":{\"command\":\"/never/run\",\"disabled\":true}}}";
    let doc="---\nname: outline\ndescription: Global text\n---\noutline";
    check(kwrok::market_install_document(home,"outline",doc) && write_file(path,config),"global fixtures");
    var app=kwrok::AppState {..};
    app.worktrees.push(kwrok::WorktreeInfo {id:1,path:app.put_txt(left),..});
    app.worktrees.push(kwrok::WorktreeInfo {id:2,path:app.put_txt(right),..});
    app.sessions.push(kwrok::SessionInfo {id:11,worktree_id:1,..});
    for wt in [2,1] {
        kwrok::select_integrations(app,wt,true);
        check(app.skills.len==2 && app.mcp_servers.len==3 && app.mcp_servers[0].scope==1 &&
              !app.mcp_servers[1].configured && app.mcp_servers[2].scope==0,"identify sources and config restrictions");
        for index in [0,2] {
            app.mcp_servers[index].connected=true;
            app.mcp_servers[index].tool_count=1;
            app.mcp_tools.push(kwrok::McpToolInfo {server_idx:index,server_name:app.mcp_servers[index].name,name:app.put_txt("info"),..});
        }
    }
    app.active_worktree_id=1;
    app.viewport_w=1180;
    app.viewport_h=820;
    app.reduced_motion=true;
    app.top_view=kwrok::TopView.Customize;
    app.motion.cur_view_fade=1;
    kwrok::market_open(app,true);
    var els=kgpui::Elements {..};
    var state=kgpui::State {..};
    var tree=kgpui::Tree {..};
    let base=kwrok::INSTALLED_TOGGLE;
    let server=base+kwrok::SKILL_MAX_COUNT;
    mount(app,els,tree,state);
    check(market_hit(els,tree,kwrok::INSTALLED_SCOPE) && market_hit(els,tree,kwrok::INSTALLED_EDIT) &&
          !kwrok::handle_action(app,base,1),"switch actions are inert before Edit");
    check(kwrok::handle_action(app,kwrok::INSTALLED_SCOPE,2),"open scope filter");
    mount(app,els,tree,state);
    check(market_hit(els,tree,kwrok::INSTALLED_CHOOSE+2),"project filter pointer");
    let down=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Down") as i32,down:true,..};
    let enter=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Return") as i32,down:true,..};
    check(kwrok::installed_events(app,tree,[down,enter],3) && kwrok::market.panel.scope==1 &&
          !kwrok::market.panel.menu && !kwrok::installed_visible(app,0) && kwrok::installed_visible(app,1),"choose global only by keyboard");
    let _=kwrok::installed_tick(app,4);
    check(kwrok::handle_action(app,kwrok::INSTALLED_EDIT,5),"edit");
    mount(app,els,tree,state);
    check(kwrok::element_rect(tree,base+1).w==32 && kwrok::element_rect(tree,base).w==0 &&
          !kwrok::handle_action(app,base,6) && !kwrok::handle_action(app,server+1,7),"no hidden or config-disabled switches");
    app.agent_loops.push(kwrok::LiveAgentLoop {session_id:11,active:true,waiting_approval:true,..});
    check(kwrok::handle_action(app,server,8) && app.mcp_servers[0].enabled && app.mcp_tools.len==2,"keep running tool bindings");
    app.agent_loops.clear();
    check(kwrok::handle_action(app,server,9) && !app.mcp_servers[0].enabled && !app.mcp_servers[0].connected &&
          app.mcp_tools.len==1 && app.mcp_tools[0].server_idx==2 && app.parked_tools.len==1 &&
          app.parked_tools[0].item.server_idx==2,"disable only the global server in both trees");
    check(kwrok::handle_action(app,base+1,10) && !app.skills[1].enabled && !app.parked_skills[1].item.enabled &&
          kwrok::handle_action(app,kwrok::INSTALLED_SCOPE,11) && kwrok::handle_action(app,kwrok::INSTALLED_CHOOSE+2,12),"disable global skill and select project");
    mount(app,els,tree,state);
    check(kwrok::handle_action(app,base,13) && !app.skills[0].enabled && app.parked_skills[0].item.enabled &&
          kwrok::handle_action(app,server+2,14) && app.mcp_tools.len==0 && app.parked_tools.len==1,
          "project toggles leave identical names in the other worktree alone");
    var saved:u8[>..]=[];
    check(read_file(path,saved) && saved==config && !kwrok::str_contains_ci(kwrok::serialize_state_json(app),"private-argument"),
          "do not rewrite the server file or copy its arguments");
    var restored=kwrok::AppState {..};
    check(kwrok::load_default_state(restored) && restored.disabled_integrations.len==4,"disabled list survives restart");
    kwrok::discover_skills(restored,left);
    kwrok::load_mcp_configs(restored,left);
    check(!restored.skills[0].enabled && !restored.skills[1].enabled && !restored.mcp_servers[0].enabled &&
          !restored.mcp_servers[2].enabled && !kwrok::read_skill_body(restored,"shared",saved),"disabled after cold discovery");
    kwrok::discover_skills(restored,right);
    kwrok::load_mcp_configs(restored,right);
    check(restored.skills[0].enabled && !restored.skills[1].enabled && !restored.mcp_servers[0].enabled &&
          restored.mcp_servers[2].enabled,"scope after cold worktree change");
    check(kwrok::handle_action(app,server+2,15) && app.mcp_servers[2].enabled && !app.mcp_servers[2].connected &&
          app.mcp_servers[2].last_error.len==0 && app.mcp_tools.len==0,"enable without launching a process");
    check(kwrok::handle_action(app,kwrok::INSTALLED_EDIT,16) && !kwrok::handle_action(app,server+2,17) &&
          kwrok::handle_action(app,kwrok::INSTALLED_OPEN,18) && app.customize_tab==2,"finish editing and open specific skill");
    mount(app,els,tree,state);
    let _=tree.flush_scroll();
    check(kwrok::element_rect(tree,kwrok::INSTALLED_DETAIL).h>0 && kwrok::element_rect(tree,kwrok::INSTALLED_DETAIL+1).h==0,
          "reveal project skill below built-in commands");
    write_stdout("PASS installed scopes, switches, inactive MCP, worktree isolation, cache eviction and cold preferences\n");
}

fn imported_catalog() {
    let home=str("/private/tmp/kwork-market-import-",getpid(),"-",time_ns());
    check(make_dir(home) && chmod(home,448),"market import sandbox");
    var out:u8[>..]=[];
    var err:u8[>..]=[];
    defer { let _=kwrok::run_cmd_sync(["/bin/rm","-rf","--",home],"/",out,err,3000); }
    var prior:u8[>..]=[];
    let saved=env("HOME",prior);
    check(setenv("HOME",home),"isolated marketplace home");
    defer {
        if saved { let _=setenv("HOME",prior); }
        else { let _=unsetenv("HOME"); }
    }
    let dir=str(home,"/catalog");
    let meta=str(dir,"/.grok-plugin");
    let index=str(meta,"/plugin-index.json");
    let file=str(meta,"/marketplace.json");
    let base=str(dir,"/plugins/fixture");
    let skill=str(base,"/skills/sample");
    let doc=str(skill,"/SKILL.md");
    let cache=str(home,"/.kwrok/marketplaces.json");
    let text="---\nname: sample\ndescription: imported test\n---\n# Document\n";
    let sha="1234567890abcdef1234567890abcdef12345678";
    let catalog=str("{\"name\":\"team-tools\",\"plugins\":[{\"name\":\"fixture\",\"description\":\"Team docs\",\"source\":{\"type\":\"local\",\"path\":\"./plugins/fixture\"}},",
        "{\"name\":\"other\",\"source\":{\"source\":\"url\",\"url\":\"https://github.com/fixture/other.git\",\"sha\":\"",sha,"\",\"path\":\"package\"}}]}");
    let data=str("{\"version\":1,\"plugins\":{\"fixture\":{\"components\":{\"skills\":[{\"name\":\"sample\"},{\"name\":\"two\"},{\"name\":\"three\"}]}},",
        "\"other\":{\"sha\":\"",sha,"\",\"components\":{\"skills\":[{\"name\":\"first\"}]}}}}");
    check(make_dir(dir) && make_dir(meta) && make_dir(str(dir,"/plugins")) && make_dir(base) &&
        make_dir(str(base,"/skills")) && make_dir(skill) && write_file(doc,text) && write_file(file,catalog),"catalog fixture");
    var app=kwrok::AppState {..};
    app.viewport_w=980;
    app.viewport_h=720;
    kwrok::market_builtins();
    kwrok::market_read_sources();
    var tree=kgpui::Tree {..};
    var els=kgpui::Elements {..};
    var state=kgpui::State {..};
    check(kwrok::handle_action(app,kwrok::ACT_NAV_CUSTOMIZE,10),"open marketplace");
    mount(app,els,tree,state);
    check(market_hit(els,tree,kwrok::MARKET_ADD) && kwrok::handle_action(app,kwrok::MARKET_ADD,11),"add marketplace action");
    mount(app,els,tree,state);
    check(market_hit(els,tree,kwrok::MARKET_PICK_FOLDER) && !kwrok::market_import_folder(dir) &&
          stat_kind(cache,false)==0 && kwrok::market.pid<0,"index required, no implicit installs");
    check(write_file(index,data) && kwrok::market_add_selection(app,dir,12) &&
          kwrok::market.filter==3 && !kwrok::market.adding && kwrok::market.libraries.len==1 &&
          kwrok::market.pid<0 && !kwrok::market_import_folder(dir),"import one catalog exactly once");
    let count=kwrok::market.items.len;
    kwrok::market_builtins();
    kwrok::market_read_sources();
    check(kwrok::market.libraries.len==1 && kwrok::market.items.len==count &&
          kwrok::market_group_name(kwrok::MARKET_GROUPS+1,true)=="team-tools","catalog persistence");
    mount(app,els,tree,state);
    let idx=count-2;
    let url=str("https://raw.githubusercontent.com/fixture/other/",sha,"/package/skills/first/SKILL.md");
    check(market_hit(els,tree,kwrok::MARKET_DETAIL+idx) && !market_hit(els,tree,kwrok::MARKET_DETAIL) &&
          kwrok::market_raw_url(kwrok::market.items[idx+1],0)==url &&
          kwrok::market_related(kwrok::market.items[2])>=0,"source filter, pinned remote and official associations");
    kwrok::editor_set(kwrok::ED_SEARCH,"Team docs");
    check(kwrok::handle_action(app,kwrok::MARKET_FILTER,12),"include imported packages in all markets");
    mount(app,els,tree,state);
    check(market_hit(els,tree,kwrok::MARKET_DETAIL+idx) && kwrok::handle_action(app,kwrok::MARKET_FILTER+2,12),
          "all markets includes matching imported packages");
    mount(app,els,tree,state);
    check(!market_hit(els,tree,kwrok::MARKET_DETAIL+idx) && kwrok::ed_search.text=="Team docs" &&
          kwrok::handle_action(app,kwrok::MARKET_FILTER+3,12) && kwrok::handle_action(app,kwrok::MARKET_CLEAR,12),
          "built-in filter excludes imported packages without clearing search");
    check(kwrok::handle_action(app,kwrok::MARKET_DETAIL+idx,13) &&
          !kwrok::handle_action(app,kwrok::MARKET_INSTALL,14) &&
          kwrok::handle_action(app,kwrok::MARKET_PREVIEW,15) && kwrok::market.preview_ready &&
          kwrok::market.reply==text && kwrok::market.pid<0,"preview a local document");
    check(kwrok::handle_action(app,kwrok::MARKET_INSTALL,16) && kwrok::market.installed &&
          stat_kind(str(home,"/.kwrok/skills/sample/SKILL.md"),false)==1,"explicit document install");
    let two=str(base,"/skills/two");
    let three=str(base,"/skills/three");
    let second=str(home,"/.kwrok/skills/two");
    let third=str(home,"/.kwrok/skills/three");
    let original="---\nname: two\ndescription: second\n---\nReviewed.\n";
    check(kwrok::handle_action(app,kwrok::MARKET_CANCEL,16) && make_dir(two) && make_dir(three) &&
          write_file(str(two,"/SKILL.md"),original),"prepare a partial package");
    mount(app,els,tree,state);
    check(market_hit(els,tree,kwrok::MARKET_PACKAGE) && kwrok::handle_action(app,kwrok::MARKET_PACKAGE,16) &&
          kwrok::market.failed && kwrok::market.documents.len==1 && !kwrok::handle_action(app,kwrok::MARKET_INSTALL,16) &&
          stat_kind(second,false)==0 && kwrok::handle_action(app,kwrok::MARKET_CANCEL,16),"missing document blocks the package");
    check(write_file(str(three,"/SKILL.md"),"---\nname: three\ndescription: third\n---\nDone.\n") &&
          kwrok::handle_action(app,kwrok::MARKET_PACKAGE,16) && kwrok::market.preview_ready &&
          kwrok::market.documents.len==2 && kwrok::market.reply==original,"skip only matching receipts");
    mount(app,els,tree,state);
    check(market_hit(els,tree,kwrok::MARKET_NEXT_DOC) && market_hit(els,tree,kwrok::MARKET_INSTALL) &&
          kwrok::handle_action(app,kwrok::MARKET_NEXT_DOC,16) && kwrok::market.skill==2 &&
          kwrok::handle_action(app,kwrok::MARKET_PREVIOUS_DOC,16) && kwrok::market.reply==original,
          "navigate the exact documents before confirmation");
    check(make_dir(third) && kwrok::handle_action(app,kwrok::MARKET_INSTALL,16) && !kwrok::market.installed &&
          stat_kind(second,false)==0 && delete_dir(third),"destination conflict preserves every existing file");
    check(write_file(str(two,"/SKILL.md"),"replaced") && kwrok::handle_action(app,kwrok::MARKET_INSTALL,16) &&
          kwrok::market.installed && stat_kind(str(third,"/SKILL.md"),false)==1,"install both reviewed skills");
    var cold=kwrok::AppState {..};
    kwrok::discover_skills(cold,"");
    var saved_doc:u8[>..]=[];
    let total,installed,conflicts=kwrok::market_skill_counts(cold,kwrok::market.items[idx]);
    check(total==3 && installed==3 && conflicts==0 && kwrok::market_component(cold,"two","another-source")== -2 &&
          read_file(str(second,"/SKILL.md"),saved_doc) && saved_doc==original,"source and document identity survive restart");
    check(kwrok::handle_action(app,kwrok::MARKET_CANCEL,17) && delete_file(doc) &&
          write_file(str(home,"/elsewhere"),text) &&
          kwrok::run_cmd_sync(["/bin/ln","-s",str(home,"/elsewhere"),doc],"/",out,err)==0 &&
          kwrok::handle_action(app,kwrok::MARKET_PREVIEW,18) && kwrok::market.failed && kwrok::market.reply.len==0 &&
          kwrok::handle_action(app,kwrok::MARKET_BACK,19),"reject symlink outside chosen folder");
    check(kwrok::handle_action(app,kwrok::MARKET_ADD,20) &&
          !kwrok::handle_action(app,kwrok::MARKET_CONFIRM_REMOVE,21) &&
          kwrok::handle_action(app,kwrok::MARKET_REMOVE,22) &&
          kwrok::handle_action(app,kwrok::ACT_CLOSE_MODALS,23) && kwrok::market.forget<0 &&
          kwrok::market.libraries.len==1,"cancel marketplace removal");
    check(kwrok::handle_action(app,kwrok::MARKET_REMOVE,24) &&
          kwrok::handle_action(app,kwrok::MARKET_CONFIRM_REMOVE,25) && kwrok::market.libraries.len==0 &&
          stat_kind(doc,false)!=0 && stat_kind(str(home,"/.kwrok/skills/sample/SKILL.md"),false)==1,
          "remove only selected listing, leave original and installed files");
    var label:u8[>..]=[];
    var rows:u8[>..]=[];
    check(!kwrok::market_source_rows(catalog,"{\"version\":1,\"plugins\":{\"fixture\":{},\"other\":{\"sha\":\"different\"}}}",label,rows) &&
          !kwrok::market_validate_rows("fixture|||../outside|entry|label") &&
          !kwrok::market_validate_rows("fixture|user/project|main||entry|label") &&
          !kwrok::market_validate_rows("fixture|||plugins/folder|../entry|label") &&
          kwrok::market_github_repo("https://github.com.evil/fixture/other.git").len==0,"reject mismatched revisions or untrusted paths");
    var large=str("---\nname: large\ndescription: large document\n---\n");
    while large.len+3<=kwrok::SKILL_MAX_BYTES { large.append("文"); }
    while large.len<kwrok::SKILL_MAX_BYTES { large.push('x'); }
    check(kwrok::market_install_document(home,"large",large),"accept a complete document at the file limit");
    large.push('x');
    check(!kwrok::market_valid_skill("large",large),"refuse oversized skill documents");
    kwrok::discover_skills(app,dir);
    var body:u8[>..]=[];
    check(kwrok::read_skill_body(app,"large",body) && body.len==32766 && kgpui::valid_utf8(body),
          "keep prompt cap and end at a full UTF-8 character");
    var retained:u8[>..]=[];
    check(write_file(cache,"unreadable") && !kwrok::market_import_folder(dir) &&
          read_file(cache,retained) && retained=="unreadable","external changes preserved");
    write_stdout("PASS add marketplace, cold load, explicit local preview and install, source validation and removal\n");
}

fn main() {
    var pixels:u8[>..<]=[];
    for i in kwrok::market_logos.len {
        let logo=kwrok::market_logos[i];
        check(kwrok::market_brand_icon(logo.title)==kwrok::ICON_COUNT+i &&
              kwrok::market_logo_pixels(i,pixels) && pixels.len==64*64*4,logo.title);
    }
    check(kwrok::market_brand_icon("Aikido")>0 && kwrok::market_brand_icon("Apiiro Guardian")>0 &&
          kwrok::market_brand_icon("Bright Security")>0 && kwrok::market_brand_icon("Unknown") == 0,
          "security logos and fallback");
    kwrok::init_editors();
    var app=kwrok::AppState {..};
    app.viewport_w=1260;
    app.viewport_h=900;
    app.active_worktree_id=1;
    app.worktrees.push(kwrok::WorktreeInfo {id:1,path:app.put_txt("/nonexistent-kwork-test-market"),..});
    kwrok::editor_set(kwrok::ED_SEARCH,"prior palette state");
    check(kwrok::handle_action(app,kwrok::ACT_NAV_CUSTOMIZE,10) && !kwrok::market.managing &&
          kwrok::ed_search.text.len==0 && kwrok::market.pid<0,"opening catalog is local and clears stale searches");
    var hits:i64[>..<]=[];
    for group in 0..kwrok::MARKET_GROUPS+1 {
        kwrok::market_matches(group,"Cursor",hits);
        check(hits.len==0,"public host identifiers stay out of Kwork search results");
    }
    kwrok::market_matches(0,"",hits);
    check(hits.len==9 && kwrok::market_source(kwrok::market.items[hits[0]])=="https://cursor.com/marketplace/atlassian/atlassian",
          "public Cursor listing and featured group");
    kwrok::market_matches(1,"",hits);
    check(hits.len>=39 && kwrok::market_text(kwrok::market.items[hits[0]].title)=="1Password Developer Tools","developer tools");
    kwrok::market_matches(0,"fIgMa",hits);
    check(hits.len==1 && kwrok::market_source(kwrok::market.items[hits[0]])=="https://cursor.com/marketplace/figma",
          "case-insensitive search and real official URL");
    let figma=hits[0];
    var tree=kgpui::Tree {..};
    var state=kgpui::State {..};
    var els=kgpui::Elements {..};
    let initial_locale=app.zh_locale;
    for zh in [true,false] {
        app.zh_locale=zh;
        mount(app,els,tree,state);
        let label=if zh { "Kwork 市场" } else { "Kwork Marketplace" };
        let tab=tree.ids.get(kwrok::CUSTOMIZE_TAB_NODE+2);
        guard tab else { abort("missing Kwork marketplace tab"); }
        let index:i64=tab;
        let chip=els.records[index];
        let caption=els.records[index+1];
        check(!kwrok::str_contains_ci(els.bytes,"Cursor"),"Kwork gallery has no host branding");
        check(kwrok::market_group_name(kwrok::MARKET_GROUPS,zh)==label &&
            els.bytes[chip.name..chip.end]=="Kwork Marketplace" &&
            caption.parent==index && els.bytes[caption.text..caption.name]==label &&
            market_hit(els,tree,kwrok::MARKET_FILTER+2),"marketplace label, accessibility name and filter action");
    }
    app.zh_locale=initial_locale;
    mount(app,els,tree,state);
    kwrok::market_matches(kwrok::MARKET_GROUPS,"",hits);
    check(hits.len>=34 && market_hit(els,tree,kwrok::MCP_OPEN) &&
          kwrok::element_rect(tree,kwrok::MARKET_ITEM_NODE).w==0,"default market offers installable packages and MCP");
    var section:i64[>..<]=[];
    for i in hits {
        let item=kwrok::market.items[i];
        check(kwrok::market_document(item,0) || kwrok::mcp_install_available(kwrok::market_text(item.title)),
              "every Kwork card has a supported component");
        kwrok::market_section_matches(kwrok::market_category(item),"",section);
        var found=0;
        for j in section { if j==i { found++; } }
        check(found==1 && kwrok::market_summary(item,true)!=kwrok::market_summary(item,false),
              "each supported package has a localized description and one card in its category");
    }
    kwrok::market_section_matches(0,"",section);
    check(section.len==9 && market_hit(els,tree,kwrok::MARKET_MORE) &&
          market_hit(els,tree,kwrok::MARKET_MORE+1),"featured and developer sections expand independently");
    let featured=["Datadog","Figma","Sentry","Supabase"];
    for j in featured.len {
        let item=kwrok::market.items[section[j]];
        check(kwrok::market_title(item)==featured[j] && item.icon>0 && market_hit(els,tree,kwrok::MARKET_DETAIL+section[j]),
              "featured cards use real package icons, display names and installation actions");
    }
    let first_id=kwrok::MARKET_ITEM_NODE+section[0];
    let fifth_id=kwrok::MARKET_ITEM_NODE+section[4];
    let first_rect=kwrok::element_rect(tree,first_id);
    check(kwrok::element_rect(tree,kwrok::MARKET_ITEM_NODE+section[1]).y==first_rect.y &&
          kwrok::element_rect(tree,kwrok::MARKET_ITEM_NODE+section[2]).y-first_rect.y==61 &&
          kwrok::element_rect(tree,fifth_id).w==0 && kwrok::handle_action(app,kwrok::MARKET_MORE,10),
          "initial installable section shows two rows of two");
    mount(app,els,tree,state);
    check(kwrok::element_rect(tree,fifth_id).w>0 && kwrok::handle_action(app,kwrok::MARKET_MORE,10),
          "expanded installable section reveals the next package");
    mount(app,els,tree,state);
    check(kwrok::element_rect(tree,fifth_id).w==0 && kwrok::handle_action(app,kwrok::MARKET_FILTER+2,10),
          "collapse restores the first four packages");
    kwrok::market_section_matches(1,"Chrome DevTools",section);
    check(section.len==1 && kwrok::market_text(kwrok::market.items[section[0]].title)=="chrome-devtools",
          "search a display title with spaces while preserving the installation slug");
    kwrok::editor_set(kwrok::ED_SEARCH,"  内存占用  ");
    mount(app,els,tree,state);
    check(market_hit(els,tree,kwrok::MARKET_DETAIL+section[0]) && kwrok::element_rect(tree,first_id).w==0 &&
          kwrok::handle_action(app,kwrok::MARKET_CLEAR,10),"Chinese description search filters the selected market");
    kwrok::editor_set(kwrok::ED_SEARCH,"figma-design-to-code");
    mount(app,els,tree,state);
    kwrok::market_section_matches(0,"figma-design-to-code",section);
    check(section.len==1 && market_hit(els,tree,kwrok::MARKET_DETAIL+section[0]) &&
          kwrok::handle_action(app,kwrok::MARKET_DETAIL+section[0],10),"search by component opens its original package");
    mount(app,els,tree,state);
    check(market_hit(els,tree,kwrok::MARKET_PACKAGE) && market_hit(els,tree,kwrok::MCP_PRESET+3) &&
          kwrok::market.pid<0 && kwrok::handle_action(app,kwrok::MARKET_BACK,10) &&
          kwrok::ed_search.text=="figma-design-to-code" && kwrok::handle_action(app,kwrok::MARKET_CLEAR,10),
          "Figma provides package review and independent MCP installation before returning to search");
    check(kwrok::handle_action(app,kwrok::MARKET_ADD,11) && kwrok::handle_action(app,kwrok::MARKET_FILTER+1,12),
          "external directory is opt-in");
    mount(app,els,tree,state);
    let first=kwrok::element_rect(tree,kwrok::MARKET_ITEM_NODE);
    let second=kwrok::element_rect(tree,kwrok::MARKET_ITEM_NODE+1);
    let search=kwrok::element_rect(tree,kwrok::MARKET_SEARCH_NODE);
    check(first.w>300 && first.y==second.y && first.x+first.w<second.x &&
          search.h==28 && kwrok::element_rect(tree,kwrok::MARKET_ITEM_NODE+4).w==0,
          "two columns and four initial cards");
    check(first.h==53 && kwrok::element_rect(tree,kwrok::MARKET_ITEM_NODE+2).y-first.y==61 &&
          kwrok::element_rect(tree,kwrok::MARKET_ITEM_NODE+9).y-first.y==254,"market row and section rhythm");
    let _=app.page_scroll.set_offset(tree,kgpui::Point {0,-255});
    check(app.page_scroll.offset(tree).y== -255 && kwrok::handle_action(app,kwrok::MARKET_DETAIL+9,16),"scrolled listing");
    mount(app,els,tree,state);
    check(app.page_scroll.offset(tree).y==0 && kwrok::handle_action(app,kwrok::MARKET_BACK,17),"detail starts at top");
    mount(app,els,tree,state);
    check(app.page_scroll.offset(tree).y== -255,"return to the selected marketplace section");
    kwrok::editor_set(kwrok::ED_SEARCH,"a");
    mount(app,els,tree,state);
    check(app.page_scroll.offset(tree).y==0,"search reveals first results");
    kwrok::editor_set(kwrok::ED_SEARCH,"");
    mount(app,els,tree,state);
    check(kwrok::handle_action(app,kwrok::MARKET_MORE,20),"expand featured plugins");
    mount(app,els,tree,state);
    check(kwrok::element_rect(tree,kwrok::MARKET_ITEM_NODE+4).w>0,"expanded card visible");
    app.viewport_w=470;
    mount(app,els,tree,state);
    let narrow=kwrok::element_rect(tree,kwrok::MARKET_ITEM_NODE);
    let next=kwrok::element_rect(tree,kwrok::MARKET_ITEM_NODE+1);
    check(narrow.w>0 && narrow.x==next.x && next.y>narrow.y,"single column at compact width");
    kwrok::editor_set(kwrok::ED_SEARCH,"fIgMa");
    mount(app,els,tree,state);
    check(kwrok::element_rect(tree,kwrok::MARKET_ITEM_NODE).w==0 &&
          kwrok::element_rect(tree,kwrok::MARKET_ITEM_NODE+figma).w>0,"search filters mounted cards");
    check(kwrok::handle_action(app,kwrok::MARKET_DETAIL+figma,30) &&
          !kwrok::handle_action(app,kwrok::MARKET_INSTALL,31) &&
          !kwrok::handle_action(app,kwrok::MARKET_PREVIEW,32) && kwrok::market.pid<0 &&
          kwrok::handle_action(app,kwrok::MARKET_BACK,33) && kwrok::ed_search.text=="fIgMa","listing-only plugins cannot install");
    app.viewport_w=1260;
    check(kwrok::handle_action(app,kwrok::MARKET_DETAIL+figma,34),"open Cursor listing");
    mount(app,els,tree,state);
    check(market_hit(els,tree,kwrok::MARKET_RELATED) && market_hit(els,tree,kwrok::MARKET_SOURCE) &&
          kwrok::handle_action(app,kwrok::MARKET_RELATED,35) && kwrok::market.from_listing==figma &&
          kwrok::market.pid<0 && kwrok::market.skill<0 && !kwrok::handle_action(app,kwrok::MARKET_INSTALL,36) &&
          !kwrok::handle_action(app,kwrok::MARKET_RELATED,37),"linked detail keeps original source and never starts a download");
    let related=kwrok::market.items[kwrok::market.detail];
    check(related.group==kwrok::MARKET_GROUPS && kwrok::market_text(related.title)=="figma" &&
          kwrok::str_starts_with(kwrok::market_source(related),"https://github.com/figma/mcp-server-guide/tree/") &&
          kwrok::handle_action(app,kwrok::ACT_CLOSE_MODALS,38) && kwrok::market.detail==figma &&
          kwrok::handle_action(app,kwrok::MARKET_BACK,39) && kwrok::market.detail<0 && kwrok::ed_search.text=="fIgMa",
          "Esc returns to Cursor, then back restores search");
    check(kwrok::market_related(kwrok::market.items[0])<0,"no invented match for Atlassian");
    var links=0;
    for entry in kwrok::market.items {
        if entry.related>=0 {
            let source=kwrok::market.items[entry.related];
            check(source.group==kwrok::MARKET_GROUPS && kwrok::market_related(entry)==entry.related &&
                  kwrok::market_raw_url(source,0).len>0,"cards link only to distinct, pinned previews");
            links++;
        }
        if entry.group<kwrok::MARKET_GROUPS && kwrok::market_text(entry.title)=="Quo" {
            check(kwrok::market_related(entry)<0,"MCP-only entries must not offer a skill");
        }
    }
    check(links>=26 && kwrok::market_related_name("Browser Use","browser-use")=="browser-use" &&
          kwrok::market_related_name("Browser Use","something-else")=="","spaced listing aliases bind to exact public slugs");
    var nested=0;
    for entry in kwrok::market.items {
        if entry.group!=kwrok::MARKET_GROUPS { continue; }
        let title=kwrok::market_text(entry.title);
        if title!="tavily" && title!="firecrawl" { continue; }
        for i in 0..100 {
            let skill=kwrok::market_skill(entry,i);
            if skill.len==0 { break; }
            if title=="firecrawl" && skill!="firecrawl" { continue; }
            let folder=if skill=="firecrawl" { str("firecrawl-cli") }
                else if skill=="tavily-search" { str("core/",skill) }
                else if skill=="tavily-sdk" { str("developers/",skill) } else { str("tasks/",skill) };
            check(kwrok::str_contains_ci(kwrok::market_raw_url(entry,i),str("/skills/",folder,"/SKILL.md")),
                  "pinned skill keeps installation name and resolves repository-specific folder");
            nested++;
        }
    }
    check(nested==7,"all alternate paths covered");
    kwrok::market_matches(kwrok::MARKET_GROUPS,"superpowers",hits);
    check(hits.len>0,"official xAI index");
    let idx=hits[0];
    let item=kwrok::market.items[idx];
    check(kwrok::market_sha(kwrok::market_text(item.sha)) &&
          kwrok::str_starts_with(kwrok::market_raw_url(item,0),"https://raw.githubusercontent.com/obra/superpowers/") &&
          kwrok::market_raw_url(item,999).len==0 && !kwrok::market_path("https://other.invalid") &&
          !kwrok::market_path("owner/../repo") && !kwrok::market_sha("main"),"only pinned paths from the public catalog");
    check(kwrok::handle_action(app,kwrok::MARKET_CLEAR,40) &&
          kwrok::handle_action(app,kwrok::MARKET_FILTER+2,41) &&
          kwrok::handle_action(app,kwrok::MARKET_DETAIL+idx,42) &&
          !kwrok::handle_action(app,kwrok::MARKET_INSTALL,43),"explicit preview required");
    if kwrok::market_offline() {
        check(kwrok::handle_action(app,kwrok::MARKET_PREVIEW,44) &&
              kwrok::market.pid<0 && kwrok::market.failed && !kwrok::market.preview_ready &&
              kwrok::handle_action(app,kwrok::MARKET_CANCEL,45) && kwrok::market.skill<0,"offline preview stays local and cancels cleanly");
    }
    check(kwrok::handle_action(app,kwrok::MARKET_BACK,46) && kwrok::handle_action(app,kwrok::MARKET_MANAGE,50),"management");
    mount(app,els,tree,state);
    check(kwrok::market.managing && kwrok::element_rect(tree,kwrok::CUSTOMIZE_TAB_NODE+1).w>0 &&
          kwrok::handle_action(app,kwrok::ACT_CUSTOMIZE_TAB_BASE+4,60) &&
          app.active_editor_id==kwrok::ED_CUSTOMIZE_RULES && kwrok::handle_action(app,kwrok::MARKET_BROWSE,61) &&
          !kwrok::market.managing && app.active_editor_id==kwrok::ED_NONE,"management and rules return to market");
    fixture_install();
    fixture_switch();
    imported_catalog();
    write_stdout("PASS local marketplaces, responsive search, source validation and exclusive skill install fixture\n");
}
