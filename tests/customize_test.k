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
    kwrok::paint_clear();
    kwrok::reset_frame_uids();
    let vp=kgpui::Rect {0,0,app.viewport_w,app.viewport_h};
    check(els.render_elements(tree,state,vp) { u =>
        let root=u.child(-1,kgpui::div(1).flex_col().size_full());
        kwrok::build_customize_page(u,root,app,kwrok::dark_theme(),kwrok::compute_effective_layout(app));
        let _=u.measure_elements() { text,size => kgpui::Size {text.len*7,18} };
    },"mount marketplace");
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
    fixture_rules(home);
}

fn main() {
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
    mount(app,els,tree,state);
    let first=kwrok::element_rect(tree,kwrok::MARKET_ITEM_NODE);
    let second=kwrok::element_rect(tree,kwrok::MARKET_ITEM_NODE+1);
    let search=kwrok::element_rect(tree,kwrok::MARKET_SEARCH_NODE);
    check(first.w>300 && first.y==second.y && first.x+first.w<second.x &&
          search.h==28 && kwrok::element_rect(tree,kwrok::MARKET_ITEM_NODE+4).w==0,
          "two columns and four initial cards");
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
    for entry in kwrok::market.items {
        if entry.group<kwrok::MARKET_GROUPS && kwrok::market_text(entry.title)=="Quo" {
            check(kwrok::market_related(entry)<0,"MCP-only entries must not offer a skill");
        }
    }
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
    write_stdout("PASS local marketplaces, responsive search, source validation and exclusive skill install fixture\n");
}
