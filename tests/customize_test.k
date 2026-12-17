import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import os;
import kgame from "..";

fn check(ok:bool,msg:const u8[:]) {
    if !ok { abort(msg); }
}
fn mount(app:kgame::AppState&,els:kgpui::Elements&,tree:kgpui::Tree&,state:kgpui::State&) {
    kgame::market_sync_search(app);
    kgame::market_before_layout(app,tree);
    if app.reset_changes_scroll {
        let _=app.page_scroll.scroll_to_top(tree);
        app.reset_changes_scroll=false;
    }
    kgame::paint_clear();
    kgame::reset_frame_uids();
    let vp=kgpui::Rect {0,0,app.viewport_w,app.viewport_h};
    check(els.render_elements(tree,state,vp) { u =>
        let root=u.child(-1,kgpui::div(1).flex_col().size_full());
        kgame::build_customize_page(u,root,app,kgame::dark_theme(),kgame::compute_effective_layout(app));
        kgame::installed_scope_menu(u,root,app,kgame::dark_theme());
        let _=u.measure_elements() { text,size => kgpui::Size {text.len*7,18} };
    },"mount marketplace");
    kgame::market_after_layout(app,tree);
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
    let item=kgame::market.items[kgame::market.detail];
    let name=str(kgame::market_skill(item,index));
    check(kgame::market.pid<0 && kgame::market.skill<0 && kgame::market_raw_url(item,index).len>0,
          "pinned offline preview");
    kgame::market.skill=index;
    kgame::market.reply.append(str("---\nname: ",name,"\ndescription: Local fixture\n---\nPreview only.\n"));
    kgame::market.preview_ready=kgame::market_valid_skill(name,kgame::market.reply);
    name
}

fn fixture_game_market(app:kgame::AppState&) {
    check(kgame::handle_action(app,kgame::ACT_NAV_CUSTOMIZE,50) &&
          kgame::game_skill_status(app,0)==0 && !kgame::handle_action(app,kgame::GAME_MARKET_LOAD,51) &&
          kgame::handle_action(app,kgame::GAME_MARKET_INSTALL,52) && kgame::game_skill_status(app,0)==1 &&
          !kgame::handle_action(app,kgame::GAME_MARKET_INSTALL,53) &&
          kgame::ed_composer.text.len==0 && app.messages.len==0,"install a local game skill without sending a command");
    var els=kgpui::Elements {..};
    var tree=kgpui::Tree {..};
    var state=kgpui::State {..};
    mount(app,els,tree,state);
    check(market_hit(els,tree,kgame::GAME_MARKET_LOAD) && !market_hit(els,tree,kgame::GAME_MARKET_INSTALL),
          "installed game skill offers a chat action");
    kgame::editor_set(kgame::ED_COMPOSER,"draft");
    check(kgame::handle_action(app,kgame::GAME_MARKET_LOAD,54) && kgame::ed_composer.text=="draft" &&
          app.top_view==kgame::TopView.Customize,"protect the current draft");
    kgame::editor_set(kgame::ED_COMPOSER,"");
    check(kgame::handle_action(app,kgame::GAME_MARKET_LOAD,55) && app.top_view==kgame::TopView.Workspace &&
          kgame::ed_composer.text==str("/skill ",kgame::game_skill_ids[0]) && app.messages.len==0,
          "an explicit second action prepares the skill in chat");
    kgame::editor_set(kgame::ED_COMPOSER,"");
}

fn fixture_game_chooser(home:const u8[:]) {
    let folder=str(home,"/games");
    check(make_dir(folder) && kgame::config_dir_path()==str(home,"/.kwrok"),"isolated game creation");
    kgame::init_editors();
    var app=kgame::AppState {..};
    app.run_shells=false;
    app.viewport_w=1260;
    app.viewport_h=900;
    app.active_worktree_id=1;
    app.worktrees.push(kgame::WorktreeInfo {id:1,path:app.put_txt(folder),..});
    var els=kgpui::Elements {..};
    var tree=kgpui::Tree {..};
    var state=kgpui::State {..};
    let confirm=kgame::GAME_MARKET_CONFIRM;
    check(kgame::handle_action(app,kgame::ACT_NAV_CUSTOMIZE,60) &&
        !kgame::handle_action(app,confirm,61),"no game creation before choosing a card");
    for i in kgame::game_template_ids.len {
        let act=kgame::GAME_MARKET_CREATE+i;
        check(kgame::handle_action(app,act,62) && kgame::handle_action(app,act,63) &&
            stat_kind(str(folder,"/",kgame::game_template_ids[i]),false)==0,"double click only previews");
        mount(app,els,tree,state);
        check(market_hit(els,tree,confirm) && market_hit(els,tree,kgame::GAME_MARKET_DISMISS) &&
            kgame::str_contains_ci(els.bytes,str(kgame::game_base_seconds(i))) &&
            kgame::str_contains_ci(els.bytes,kgame::tr(app.zh_locale,"空格","Space")),"preview shows controls and timer");
    }
    check(kgame::handle_action(app,kgame::ACT_CLOSE_MODALS,64) && !kgame::handle_action(app,confirm,65) &&
        kgame::handle_action(app,kgame::GAME_GENRE_OPEN,66) &&
        kgame::handle_action(app,kgame::GAME_GENRE_CREATE+2,67),"escape dismisses the preview");
    mount(app,els,tree,state);
    let g=kgame::game_genres[2];
    check(market_hit(els,tree,confirm) && kgame::str_contains_ci(els.bytes,kgame::tr(app.zh_locale,g.design_zh,g.design_en)) &&
        kgame::handle_action(app,kgame::GAME_GENRE_SPATIAL,68) &&
        !kgame::handle_action(app,confirm,69),"changing dimensions drops the previewed goal");
    kgame::editor_set(kgame::ED_SEARCH,"竞速");
    mount(app,els,tree,state);
    let custom=kgame::GAME_GENRE_CUSTOM+100;
    check(kgame::handle_action(app,custom,70),"select a custom 3D idea");
    kgame::editor_set(kgame::ED_SEARCH,"卡牌 + 竞速");
    check(!kgame::handle_action(app,confirm,71),"unsynced search cannot confirm a stale brief");
    app.viewport_w=470;
    mount(app,els,tree,state);
    check(!market_hit(els,tree,confirm) && kgame::handle_action(app,custom,72),"editing requires another preview");
    mount(app,els,tree,state);
    let dest=str(folder,"/custom-3d-card-game");
    check(market_hit(els,tree,confirm) && stat_kind(dest,false)==0 && kgame::handle_action(app,confirm,73) &&
        kgame::game_is_project(dest) && stat_kind(str(dest,"/GAME_BRIEF.md"),false)==1 &&
        !kgame::handle_action(app,confirm,74) && app.messages.len==0 && app.streams.len==0 &&
        app.top_view==kgame::TopView.Crew && app.crew_studio && app.active_editor_id==kgame::ED_NONE &&
        kgame::ed_composer.text.len==0,"a brief opens in Studio without seeding or sending an invisible chat");
}

fn fixture_market_apply(app:kgame::AppState&,home:const u8[:]) {
    var hits:i64[>..<]=[];
    kgame::market_matches(0,"Datadog",hits);
    check(hits.len==1 && kgame::handle_action(app,kgame::ACT_NAV_CUSTOMIZE,31) &&
          kgame::handle_action(app,kgame::MARKET_DETAIL+hits[0],32) &&
          kgame::handle_action(app,kgame::MARKET_RELATED,33) && !kgame::handle_action(app,kgame::MARKET_APPLY,34),
          "linked skill cannot load before explicit installation");
    let first=fixture_preview(0);
    let path=str(home,"/.kwrok/skills/",first,"/SKILL.md");
    check(stat_kind(path,false)==0 && kgame::handle_action(app,kgame::MARKET_INSTALL,35) &&
          kgame::market.installed && !kgame::market.preview_ready && !kgame::handle_action(app,kgame::MARKET_INSTALL,36) &&
          kgame::ed_composer.text.len==0 && app.messages.len==0,"install does not enter or submit a command");
    check(write_file(path,str("---\nname: ",first,"\ndescription: Local fixture\n---\nChanged text.\n")) &&
          kgame::handle_action(app,kgame::MARKET_APPLY,37) && !kgame::market.installed &&
          kgame::ed_composer.text.len==0 && app.top_view==kgame::TopView.Customize,
          "changed file with same name and size must be reviewed again");
    let next=fixture_preview(1);
    check(kgame::handle_action(app,kgame::MARKET_INSTALL,38) && kgame::market.installed,"install reviewed document");
    var els=kgpui::Elements {..};
    var tree=kgpui::Tree {..};
    var state=kgpui::State {..};
    app.viewport_w=1260;
    app.viewport_h=900;
    mount(app,els,tree,state);
    check(market_hit(els,tree,kgame::MARKET_APPLY) && !market_hit(els,tree,kgame::MARKET_INSTALL),
          "installed document displays a real load action");
    kgame::editor_set(kgame::ED_COMPOSER,"draft");
    let _=kgame::ed_composer.select_range(3,1);
    check(kgame::handle_action(app,kgame::MARKET_APPLY,39) && kgame::market.installed &&
          kgame::ed_composer.text=="draft" && kgame::ed_composer.selection.anchor==3 &&
          kgame::ed_composer.selection.cursor==1 && app.top_view==kgame::TopView.Customize,
          "post-install load protects the current draft and selection");
    kgame::editor_set(kgame::ED_COMPOSER,"");
    let sid=app.composer_session;
    check(kgame::handle_action(app,kgame::MARKET_APPLY,40) && app.top_view==kgame::TopView.Workspace &&
          app.composer_session==sid && app.active_editor_id==kgame::ED_COMPOSER &&
          kgame::ed_composer.text==str("/skill ",next) && app.messages.len==0 && !kgame::market.installed &&
          !kgame::handle_action(app,kgame::MARKET_APPLY,41),"prefill once without sending");
    kgame::editor_set(kgame::ED_COMPOSER,"");
    app.top_view=kgame::TopView.Customize;
    kgame::market_open(app,true);
    mount(app,els,tree,state);
    let changed=kgame::market_installed_index(app,first,home);
    let clean=kgame::market_installed_index(app,next,home);
    check(changed>=0 && clean>=0 && !app.skills[changed].from_market && app.skills[clean].from_market &&
          kgame::handle_action(app,kgame::INSTALLED_EDIT,42),"only unmodified installations have a valid receipt");
    let brand=kgame::installed_package(app,app.skills[clean]);
    check(brand>=0 && kgame::market_title(kgame::market.items[brand])=="Datadog" &&
          kgame::installed_package(app,app.skills[changed])<0,"only matching package receipts inherit branding");
    mount(app,els,tree,state);
    let prepare=kgame::INSTALLED_REMOVE+clean;
    let confirm=kgame::INSTALLED_CONFIRM+clean;
    check(!kgame::handle_action(app,kgame::INSTALLED_REMOVE+changed,43) &&
          !kgame::handle_action(app,confirm,44) && market_hit(els,tree,prepare) &&
          kgame::handle_action(app,prepare,45),"uninstall needs an explicit request on a managed skill");
    mount(app,els,tree,state);
    check(market_hit(els,tree,confirm) && kgame::handle_action(app,kgame::INSTALLED_CANCEL+clean,46) &&
          !kgame::handle_action(app,confirm,47),"cancel disarms confirmation");
    let file=str(home,"/.kwrok/skills/",next,"/SKILL.md");
    let extra=str(home,"/.kwrok/skills/",next,"/notes.txt");
    check(write_file(extra,"manual") && !kgame::market_archive_document(home,next,file) &&
          stat_kind(file,false)==1 && delete_file(extra),"keep packages with extra user files");
    check(kgame::handle_action(app,prepare,48) && kgame::handle_action(app,confirm,49) &&
          stat_kind(file,false)==0 && stat_kind(path,false)==1 && !kgame::market_already_installed(app,next),
          "confirmed uninstall retires the selected package and refreshes discovery");
}

// Opt in explicitly. The default test run stays offline. fixture_switch has
// already bound HOME and the active worktree to isolated temporary folders.
fn live_market_package(app:kgame::AppState&,home:const u8[:]) {
    var live:u8[>..]=[];
    if !env("KGAME_TEST_LIVE_MARKET",live) || live!="1" { return; }
    check(!kgame::market_offline(),"unset KGAME_MARKET_OFFLINE for the live market test");
    var hits:i64[>..<]=[];
    kgame::market_matches(kgame::MARKET_GROUPS,"modern-web-guidance",hits);
    let start=clock_ns()/1000000;
    check(hits.len==1 && kgame::handle_action(app,kgame::ACT_NAV_CUSTOMIZE,start) &&
          kgame::handle_action(app,kgame::MARKET_DETAIL+hits[0],start) &&
          kgame::handle_action(app,kgame::MARKET_PACKAGE,start) && kgame::market.pid>=0,
          "start pinned package download");
    while kgame::market.pid>=0 {
        let now=clock_ns()/1000000;
        check(now-start<35000,"bounded download of two documents");
        let _=kgame::poll_customize_market(app,now);
        sleep_ms(4);
    }
    let item=kgame::market.items[hits[0]];
    let source=kgame::market_source(item);
    let now=clock_ns()/1000000;
    check(kgame::market.preview_ready && kgame::market.documents.len==2 &&
          !kgame::market_already_installed(app,"chrome-extensions") &&
          kgame::handle_action(app,kgame::MARKET_NEXT_DOC,now) &&
          kgame::handle_action(app,kgame::MARKET_INSTALL,now) && kgame::market.installed,
          "confirm both documents only after download");
    var cold=kgame::AppState {..};
    kgame::discover_skills(cold,"");
    for name in ["chrome-extensions","modern-web-guidance"] {
        var body:u8[>..]=[];
        check(kgame::market_installed_index(cold,name,home)>=0 && kgame::market_component(cold,name,source)>=0 &&
              kgame::read_skill_body(cold,name,body) && body.len>100,"live package usable after restart");
    }
    check(kgame::handle_action(app,kgame::MARKET_APPLY,now) && kgame::ed_composer.text=="/skill modern-web-guidance" &&
          app.messages.len==0,"load the selected verified document without sending");
    kgame::editor_set(kgame::ED_COMPOSER,"");
    write_stdout("PASS live pinned plugin download, install, rediscovery and chat load\n");
}

fn fixture_install() {
    let home=str("/tmp/kgame-market-",getpid(),"-",time_ns());
    let skill="fixture-only";
    let text="---\nname: fixture-only\ndescription: Offline test fixture\n---\n# Fixture\nLocal example.\n";
    let other="---\nname: fixture-only\ndescription: Duplicate\n---\n# Fixture\nReplacement.\n";
    let base=str(home,"/.kwrok/skills/");
    let path=str(base,skill,"/SKILL.md");
    check(stat_kind(home,false)==0 && make_dir(home),"isolated market fixture");
    check(!kgame::market_install_document(home,"../other",text) &&
          !kgame::market_install_document(home,"different",text) &&
          !kgame::market_install_document(home,skill,"<html>error</html>") &&
          !is_dir(str(home,"/.kwrok")),"reject traversal, identity mismatch and invalid downloads before writing");
    check(kgame::market_install_document(home,skill,text),"publish document in fixture home");
    var bytes:u8[>..]=[];
    check(!kgame::market_install_document(home,skill,other) && read_file(path,bytes) &&
          kgame::str_eq(bytes,text),"do not overwrite existing skill");
    var app=kgame::AppState {..};
    kgame::scan_skills_root(app,base,1);
    check(app.skills.len==1 && kgame::market_already_installed(app,skill),"installed document uses existing skill discovery");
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

fn fixture_commands(app:kgame::AppState&) {
    let diff=kgame::ACT_CUSTOMIZE_TRY_SKILL_BASE+3;
    let goal=kgame::ACT_CUSTOMIZE_TRY_EXTRA_BASE;
    let skills=kgame::ACT_CUSTOMIZE_TAB_BASE+2;
    let commands=kgame::ACT_CUSTOMIZE_TAB_BASE+5;
    let draft="已有草稿";
    kgame::editor_set(kgame::ED_COMPOSER,draft);
    let _=kgame::ed_composer.select_range(1,3);
    check(kgame::handle_action(app,kgame::ACT_NAV_CUSTOMIZE,10) && kgame::handle_action(app,skills,11),"open skills");
    for action in [diff,goal,kgame::MARKET_LOAD,kgame::ACT_KAR_LOAD_SKILL_BASE] {
        check(kgame::handle_action(app,action,12) && app.top_view==kgame::TopView.Customize &&
            kgame::ed_composer.text==draft && kgame::ed_composer.selection.anchor==1 &&
            kgame::ed_composer.selection.cursor==3 && app.messages.len==0,"use must not clobber a draft or its selection");
    }
    check(kgame::handle_action(app,commands,13) && kgame::handle_action(app,goal+8,14) &&
          app.top_view==kgame::TopView.Customize && !kgame::market.managing && kgame::ed_composer.text==draft,
          "/add-plugin navigates directly without touching chat");
    check(kgame::handle_action(app,commands,15) && kgame::handle_action(app,goal+9,16) &&
          app.top_view==kgame::TopView.Automations && kgame::ed_composer.text==draft &&
          !kgame::handle_action(app,goal,17),"/automate navigates and rejects stale command presses");
    kgame::editor_set(kgame::ED_COMPOSER,"");
    let sid=app.composer_session;
    let _=kgame::ensure_pane_tab(app,0,kgame::PaneKind.Editor,"file",kgame::ProviderKind.Shell,sid,-1);
    app.apps_fullscreen=true;
    check(kgame::handle_action(app,kgame::ACT_NAV_CUSTOMIZE,18) && kgame::handle_action(app,commands,19) &&
          kgame::handle_action(app,goal,20) && app.top_view==kgame::TopView.Workspace &&
          app.active_editor_id==kgame::ED_COMPOSER && !app.apps_fullscreen && app.composer_session==sid &&
          kgame::ed_composer.text=="/goal " && app.messages.len==0,"reveal chat and prefill a command from a file");
    kgame::editor_set(kgame::ED_COMPOSER,"");
    check(kgame::handle_action(app,kgame::ACT_NAV_CUSTOMIZE,21) && kgame::handle_action(app,skills,22) &&
          kgame::handle_action(app,kgame::MARKET_LOAD,23) && kgame::ed_composer.text=="/skill shared" &&
          app.messages.len==0,"load uses the current chat without sending");
    kgame::editor_set(kgame::ED_COMPOSER,"");
}

fn fixture_rules(home:const u8[:]) {
    let a=str(home,"/rules-a");
    let b=str(home,"/rules-b");
    let folder_a=str(a,"/.kwrok");
    let folder_b=str(b,"/.kwrok");
    let path=str(folder_a,"/rules.md");
    let first="保留草稿 A";
    let second="a different draft";
    let rules=kgame::ACT_CUSTOMIZE_TAB_BASE+4;
    let save=kgame::ACT_CUSTOMIZE_SAVE_RULES;
    let discard=kgame::ACT_CUSTOMIZE_DISCARD_RULES;
    let confirm=kgame::ACT_CUSTOMIZE_CONFIRM_DISCARD;
    check(make_dir(a) && make_dir(b),"isolated rules directories");
    var app=kgame::AppState {..};
    app.worktrees.push(kgame::WorktreeInfo {id:1,path:app.put_txt(a),..});
    app.worktrees.push(kgame::WorktreeInfo {id:2,path:app.put_txt(b),..});
    app.sessions.push(kgame::SessionInfo {id:11,worktree_id:1,..});
    app.sessions.push(kgame::SessionInfo {id:12,worktree_id:2,..});
    kgame::switch_active_worktree(app,1,1,false);
    check(kgame::handle_action(app,kgame::ACT_NAV_CUSTOMIZE,2) && kgame::handle_action(app,rules,3) &&
          kgame::ed_customize_rules.insert_text(first) && kgame::ed_customize_rules.select_range(4,1) &&
          kgame::rules_pending(app,0),"unsaved rules are protected before repaint");
    kgame::switch_active_worktree(app,999,4,false);
    check(kgame::ed_customize_rules.text==first && app.customize_rules_worktree==1,
          "failed switch keeps the active editor");
    kgame::switch_active_worktree(app,2,5,false);
    check(!kgame::handle_action(app,save,6) && kgame::rules_pending(app,0) && !kgame::rules_pending(app,1) &&
          kgame::handle_action(app,rules,7) && kgame::ed_customize_rules.text.len==0 &&
          !kgame::ed_customize_rules.undo() && kgame::ed_customize_rules.insert_text(second),
          "late save and undo cannot transfer rules into another directory");
    let state=kgame::serialize_state_json(app);
    check(!kgame::str_contains_ci(state,first) && !kgame::str_contains_ci(state,second) &&
          stat_kind(folder_a,false)==0 && stat_kind(folder_b,false)==0,"neither parked nor active rules are persisted");
    kgame::switch_active_worktree(app,1,8,false);
    check(kgame::handle_action(app,rules,9) && kgame::ed_customize_rules.text==first &&
          kgame::ed_customize_rules.selection.anchor==4 && kgame::ed_customize_rules.selection.cursor==1 &&
          !kgame::ed_customize_rules.undo() && app.customize_rules_dirty && app.rules_bytes.len==second.len &&
          app.worktrees[1].rules_draft.text.start==0,"restore selection and reclaim only the restored draft");
    var bytes:u8[>..]=[];
    check(kgame::handle_action(app,save,10) && !kgame::rules_pending(app,0) && read_file(path,bytes) &&
          kgame::str_eq(bytes,first) && stat_kind(folder_b,false)==0,"save targets only the owning tree");
    kgame::editor_set(kgame::ED_CUSTOMIZE_RULES,"");
    kgame::switch_active_worktree(app,2,11,false);
    check(kgame::handle_action(app,rules,12) && kgame::ed_customize_rules.text==second &&
          app.rules_bytes.len==0 && kgame::rules_pending(app,0) && app.worktrees[0].rules_draft.text.len==0,
          "explicit empty edit survives buffer compaction");
    check(symlink(folder_a,folder_b),"create redirected rules directory");
    check(kgame::handle_action(app,save,13) && app.toast_is_warning && kgame::rules_pending(app,1) &&
          kgame::ed_customize_rules.text==second,"reject redirected writes without losing edits");
    bytes.clear(); // read_file appends to its destination
    check(read_file(path,bytes) && kgame::str_eq(bytes,first),"redirected save modified the other tree");
    check(delete_file(folder_b),"remove test symlink");
    check(kgame::handle_action(app,discard,14) && kgame::handle_action(app,kgame::ACT_CUSTOMIZE_KEEP_RULES,15) &&
          kgame::ed_customize_rules.text==second && kgame::handle_action(app,discard,16) &&
          kgame::ed_customize_rules.insert_text("!") && !kgame::handle_action(app,confirm,17) &&
          kgame::rules_pending(app,1),"cancel and stale confirmation cannot discard a newer edit");
    check(kgame::handle_action(app,discard,18) && kgame::handle_action(app,confirm,19) &&
          !kgame::rules_pending(app,1) && kgame::ed_customize_rules.text.len==0 && stat_kind(folder_b,false)==0,
          "confirmed discard reloads the saved state without creating a file");
    kgame::switch_active_worktree(app,1,20,false);
    check(kgame::handle_action(app,rules,21) && app.customize_rules_dirty && kgame::ed_customize_rules.text.len==0 &&
          kgame::handle_action(app,save,22) && !kgame::rules_pending(app,0) && stat_kind(path,false)==1 &&
          stat_size(path,false)==0 && app.rules_bytes.len==0,"save an explicit deletion without restoring old bytes");
}

fn fixture_switch() {
    let home=str("/private/tmp/kgame-integration-fixture-",getpid(),"-",time_ns());
    let left=str(home,"/left");
    let right=str(home,"/right");
    check(stat_kind(home,false)==0 && make_dir(home) && chmod(home,448),"private worktree sandbox");
    var out:u8[>..]=[];
    var err:u8[>..]=[];
    defer { let _=kgame::run_cmd_sync(["/bin/rm","-rf","--",home],"/",out,err,3000); }
    var prior:u8[>..]=[];
    let had_home=env("HOME",prior);
    check(setenv("HOME",home),"isolated integration home");
    defer {
        if had_home { let _=setenv("HOME",prior); }
        else { let _=unsetenv("HOME"); }
    }
    fixture_tools(left,"left_only");
    fixture_tools(right,"right_only");
    var app=kgame::AppState {..};
    app.worktrees.push(kgame::WorktreeInfo {id:1,path:app.put_txt(left),..});
    app.worktrees.push(kgame::WorktreeInfo {id:2,path:app.put_txt(right),..});
    app.sessions.push(kgame::SessionInfo {id:11,worktree_id:1,..});
    app.sessions.push(kgame::SessionInfo {id:12,worktree_id:2,..});
    kgame::switch_active_worktree(app,1,1,false);
    check(app.skills.len==1 && app.txt(app.skills[0].desc)=="left_only" && app.mcp_servers.len==1 &&
          !app.mcp_servers[0].connected && app.mcp_servers[0].last_error.len==0,"first visit reads config without probing");
    app.mcp_servers[0].connected=true;
    app.mcp_servers[0].tool_count=1;
    app.mcp_tools.push(kgame::McpToolInfo {server_idx:0,server_name:app.mcp_servers[0].name,name:app.put_txt("left_tool"),..});
    app.agent_loops.push(kgame::LiveAgentLoop {session_id:11,active:true,waiting_approval:true,..});
    kgame::switch_active_worktree(app,2,2,false);
    check(app.skills.len==1 && app.txt(app.skills[0].desc)=="right_only" && app.mcp_servers.len==1 &&
          app.txt(app.mcp_servers[0].command)=="/missing/right_only" && app.mcp_tools.len==0,
          "switch replaces both catalogs, including same-name overrides");
    kgame::switch_active_worktree(app,999,3,false);
    check(app.active_worktree_id==2 && app.integration_tree==2,"failed navigation keeps the current registry");
    var payload:u8[>..]=[];
    kgame::build_chat_payload(app,1,11,"fixture",left,payload);
    check(kgame::str_contains_ci(payload,"left_only") && kgame::str_contains_ci(payload,"mcp__fixture__left_tool") &&
          !kgame::str_contains_ci(payload,"right_only") && app.integration_tree==2 && app.mcp_tools.len==0,
          "background turn uses the original skills and tool schema then restores the visible tree");
    check(kgame::agent_exec_tool(app,11,left,"load_skill","{\"name\":\"shared\"}",4,out) &&
          kgame::trim_slice(out)=="left_only" && app.txt(app.skills[0].desc)=="right_only","background skill lookup");
    check(!kgame::agent_exec_tool(app,11,right,"load_skill","{\"name\":\"shared\"}",5,out) &&
          !kgame::agent_exec_tool(app,11,right,"mcp__fixture__left_tool","{}",6,out) &&
          app.integration_tree==2 && app.txt(app.mcp_servers[0].command)=="/missing/right_only",
          "mismatched session and directory cannot use the foreground tree");
    app.agent_loops.clear();
    let size=app.arena_bytes.len;
    for _ in 3 {
        kgame::select_integrations(app,1,true);
        check(app.mcp_tools.len==1 && app.mcp_servers[0].connected && app.mcp_tools[0].server_idx==0,"restore probed server");
        kgame::select_integrations(app,2,true);
    }
    check(app.arena_bytes.len==size && app.parked_skills.len==1 && app.parked_servers.len==1,
          "revisiting the same worktrees reuses cached spans");
    check(write_file(str(left,"/.kwrok/mcp.json"),"{\"mcpServers\":{}}"),"change parked MCP configuration");
    kgame::switch_active_worktree(app,1,7,false);
    check(app.mcp_tools.len==0 && app.mcp_servers.len==0,"changed configuration invalidates old tools");
    kgame::forget_integrations(app,2);
    check(app.integration_tree==1 && app.parked_skills.len==0 && app.parked_servers.len==0 &&
          app.txt(app.skills[0].desc)=="left_only","dropping an inactive tree leaves the selected one intact");
    fixture_commands(app);
    fixture_market_apply(app,home);
    fixture_game_market(app);
    live_market_package(app,home);
    fixture_rules(home);
    installed_management(str(home,"/manage"));
    fixture_game_chooser(home);
}

fn installed_management(home:const u8[:]) {
    var prev:u8[>..]=[];
    check(env("HOME",prev) && make_dir(home) && setenv("HOME",home),"private installed list");
    defer { let _=setenv("HOME",prev); }
    kgame::init_editors();
    let left=str(home,"/left");
    let right=str(home,"/right");
    fixture_tools(left,"left-only");
    fixture_tools(right,"right-only");
    let path=str(home,"/.kwrok/mcp.json");
    let config="{\"mcpServers\":{\"docs\":{\"command\":\"/never/start\",\"args\":[\"private-argument\"]},\"off\":{\"command\":\"/never/run\",\"disabled\":true}}}";
    let doc="---\nname: outline\ndescription: Global text\n---\noutline";
    check(kgame::market_install_document(home,"outline",doc) && write_file(path,config),"global fixtures");
    var app=kgame::AppState {..};
    app.worktrees.push(kgame::WorktreeInfo {id:1,path:app.put_txt(left),..});
    app.worktrees.push(kgame::WorktreeInfo {id:2,path:app.put_txt(right),..});
    app.sessions.push(kgame::SessionInfo {id:11,worktree_id:1,..});
    for wt in [2,1] {
        kgame::select_integrations(app,wt,true);
        check(app.skills.len==2 && app.mcp_servers.len==3 && app.mcp_servers[0].scope==1 &&
              !app.mcp_servers[1].configured && app.mcp_servers[2].scope==0,"identify sources and config restrictions");
        for index in [0,2] {
            app.mcp_servers[index].connected=true;
            app.mcp_servers[index].tool_count=1;
            app.mcp_tools.push(kgame::McpToolInfo {server_idx:index,server_name:app.mcp_servers[index].name,name:app.put_txt("info"),..});
        }
    }
    app.active_worktree_id=1;
    app.viewport_w=1180;
    app.viewport_h=820;
    app.reduced_motion=true;
    app.top_view=kgame::TopView.Customize;
    app.motion.cur_view_fade=1;
    kgame::market_open(app,true);
    var els=kgpui::Elements {..};
    var state=kgpui::State {..};
    var tree=kgpui::Tree {..};
    let base=kgame::INSTALLED_TOGGLE;
    let server=base+kgame::SKILL_MAX_COUNT;
    mount(app,els,tree,state);
    check(market_hit(els,tree,kgame::INSTALLED_SCOPE) && market_hit(els,tree,kgame::INSTALLED_EDIT) &&
          !kgame::handle_action(app,base,1),"switch actions are inert before Edit");
    check(kgame::handle_action(app,kgame::INSTALLED_SCOPE,2),"open scope filter");
    mount(app,els,tree,state);
    check(market_hit(els,tree,kgame::INSTALLED_CHOOSE+2),"project filter pointer");
    let down=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Down") as i32,down:true,..};
    let enter=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode("Return") as i32,down:true,..};
    check(kgame::installed_events(app,tree,[down,enter],3) && kgame::market.panel.scope==1 &&
          !kgame::market.panel.menu && !kgame::installed_visible(app,0) && kgame::installed_visible(app,1),"choose global only by keyboard");
    let _=kgame::installed_tick(app,4);
    check(kgame::handle_action(app,kgame::INSTALLED_EDIT,5),"edit");
    mount(app,els,tree,state);
    check(kgame::element_rect(tree,base+1).w==32 && kgame::element_rect(tree,base).w==0 &&
          !kgame::handle_action(app,base,6) && !kgame::handle_action(app,server+1,7),"no hidden or config-disabled switches");
    app.agent_loops.push(kgame::LiveAgentLoop {session_id:11,active:true,waiting_approval:true,..});
    check(kgame::handle_action(app,server,8) && app.mcp_servers[0].enabled && app.mcp_tools.len==2,"keep running tool bindings");
    app.agent_loops.clear();
    check(kgame::handle_action(app,server,9) && !app.mcp_servers[0].enabled && !app.mcp_servers[0].connected &&
          app.mcp_tools.len==1 && app.mcp_tools[0].server_idx==2 && app.parked_tools.len==1 &&
          app.parked_tools[0].item.server_idx==2,"disable only the global server in both trees");
    check(kgame::handle_action(app,base+1,10) && !app.skills[1].enabled && !app.parked_skills[1].item.enabled &&
          kgame::handle_action(app,kgame::INSTALLED_SCOPE,11) && kgame::handle_action(app,kgame::INSTALLED_CHOOSE+2,12),"disable global skill and select project");
    mount(app,els,tree,state);
    check(kgame::handle_action(app,base,13) && !app.skills[0].enabled && app.parked_skills[0].item.enabled &&
          kgame::handle_action(app,server+2,14) && app.mcp_tools.len==0 && app.parked_tools.len==1,
          "project toggles leave identical names in the other worktree alone");
    var saved:u8[>..]=[];
    check(read_file(path,saved) && saved==config && !kgame::str_contains_ci(kgame::serialize_state_json(app),"private-argument"),
          "do not rewrite the server file or copy its arguments");
    var restored=kgame::AppState {..};
    check(kgame::load_default_state(restored) && restored.disabled_integrations.len==4,"disabled list survives restart");
    kgame::discover_skills(restored,left);
    kgame::load_mcp_configs(restored,left);
    check(!restored.skills[0].enabled && !restored.skills[1].enabled && !restored.mcp_servers[0].enabled &&
          !restored.mcp_servers[2].enabled && !kgame::read_skill_body(restored,"shared",saved),"disabled after cold discovery");
    kgame::discover_skills(restored,right);
    kgame::load_mcp_configs(restored,right);
    check(restored.skills[0].enabled && !restored.skills[1].enabled && !restored.mcp_servers[0].enabled &&
          restored.mcp_servers[2].enabled,"scope after cold worktree change");
    check(kgame::handle_action(app,server+2,15) && app.mcp_servers[2].enabled && !app.mcp_servers[2].connected &&
          app.mcp_servers[2].last_error.len==0 && app.mcp_tools.len==0,"enable without launching a process");
    check(kgame::handle_action(app,kgame::INSTALLED_EDIT,16) && !kgame::handle_action(app,server+2,17) &&
          kgame::handle_action(app,kgame::INSTALLED_OPEN,18) && app.customize_tab==2,"finish editing and open specific skill");
    mount(app,els,tree,state);
    let _=tree.flush_scroll();
    check(kgame::element_rect(tree,kgame::INSTALLED_DETAIL).h>0 && kgame::element_rect(tree,kgame::INSTALLED_DETAIL+1).h==0,
          "reveal project skill below built-in commands");
    write_stdout("PASS installed scopes, switches, inactive MCP, worktree isolation, cache eviction and cold preferences\n");
}

fn imported_catalog() {
    let home=str("/private/tmp/kgame-market-import-",getpid(),"-",time_ns());
    check(make_dir(home) && chmod(home,448),"market import sandbox");
    var out:u8[>..]=[];
    var err:u8[>..]=[];
    defer { let _=kgame::run_cmd_sync(["/bin/rm","-rf","--",home],"/",out,err,3000); }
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
    var app=kgame::AppState {..};
    app.viewport_w=980;
    app.viewport_h=720;
    kgame::market_builtins();
    kgame::market_read_sources();
    var tree=kgpui::Tree {..};
    var els=kgpui::Elements {..};
    var state=kgpui::State {..};
    check(kgame::handle_action(app,kgame::ACT_NAV_CUSTOMIZE,10),"open marketplace");
    mount(app,els,tree,state);
    check(market_hit(els,tree,kgame::MARKET_ADD) && kgame::handle_action(app,kgame::MARKET_ADD,11),"add marketplace action");
    mount(app,els,tree,state);
    check(market_hit(els,tree,kgame::MARKET_PICK_FOLDER) && !kgame::market_import_folder(dir) &&
          stat_kind(cache,false)==0 && kgame::market.pid<0,"index required, no implicit installs");
    check(write_file(index,data) && kgame::market_add_selection(app,dir,12) &&
          kgame::market.filter==3 && !kgame::market.adding && kgame::market.libraries.len==1 &&
          kgame::market.pid<0 && !kgame::market_import_folder(dir),"import one catalog exactly once");
    let count=kgame::market.items.len;
    kgame::market_builtins();
    kgame::market_read_sources();
    check(kgame::market.libraries.len==1 && kgame::market.items.len==count &&
          kgame::market_group_name(kgame::MARKET_GROUPS+1,true)=="team-tools","catalog persistence");
    mount(app,els,tree,state);
    let idx=count-2;
    let url=str("https://raw.githubusercontent.com/fixture/other/",sha,"/package/skills/first/SKILL.md");
    check(market_hit(els,tree,kgame::MARKET_DETAIL+idx) && !market_hit(els,tree,kgame::MARKET_DETAIL) &&
          kgame::market_raw_url(kgame::market.items[idx+1],0)==url &&
          kgame::market_related(kgame::market.items[2])>=0,"source filter, pinned remote and official associations");
    kgame::editor_set(kgame::ED_SEARCH,"Team docs");
    check(kgame::handle_action(app,kgame::MARKET_FILTER,12),"include imported packages in all markets");
    mount(app,els,tree,state);
    check(market_hit(els,tree,kgame::MARKET_DETAIL+idx) && kgame::handle_action(app,kgame::MARKET_FILTER+2,12),
          "all markets includes matching imported packages");
    mount(app,els,tree,state);
    check(!market_hit(els,tree,kgame::MARKET_DETAIL+idx) && kgame::ed_search.text=="Team docs" &&
          kgame::handle_action(app,kgame::MARKET_FILTER+3,12) && kgame::handle_action(app,kgame::MARKET_CLEAR,12),
          "built-in filter excludes imported packages without clearing search");
    check(kgame::handle_action(app,kgame::MARKET_DETAIL+idx,13) &&
          !kgame::handle_action(app,kgame::MARKET_INSTALL,14) &&
          kgame::handle_action(app,kgame::MARKET_PREVIEW,15) && kgame::market.preview_ready &&
          kgame::market.reply==text && kgame::market.pid<0,"preview a local document");
    check(kgame::handle_action(app,kgame::MARKET_INSTALL,16) && kgame::market.installed &&
          stat_kind(str(home,"/.kwrok/skills/sample/SKILL.md"),false)==1,"explicit document install");
    let two=str(base,"/skills/two");
    let three=str(base,"/skills/three");
    let second=str(home,"/.kwrok/skills/two");
    let third=str(home,"/.kwrok/skills/three");
    let original="---\nname: two\ndescription: second\n---\nReviewed.\n";
    check(kgame::handle_action(app,kgame::MARKET_CANCEL,16) && make_dir(two) && make_dir(three) &&
          write_file(str(two,"/SKILL.md"),original),"prepare a partial package");
    mount(app,els,tree,state);
    check(market_hit(els,tree,kgame::MARKET_PACKAGE) && kgame::handle_action(app,kgame::MARKET_PACKAGE,16) &&
          kgame::market.failed && kgame::market.documents.len==1 && !kgame::handle_action(app,kgame::MARKET_INSTALL,16) &&
          stat_kind(second,false)==0 && kgame::handle_action(app,kgame::MARKET_CANCEL,16),"missing document blocks the package");
    check(write_file(str(three,"/SKILL.md"),"---\nname: three\ndescription: third\n---\nDone.\n") &&
          kgame::handle_action(app,kgame::MARKET_PACKAGE,16) && kgame::market.preview_ready &&
          kgame::market.documents.len==2 && kgame::market.reply==original,"skip only matching receipts");
    mount(app,els,tree,state);
    check(market_hit(els,tree,kgame::MARKET_NEXT_DOC) && market_hit(els,tree,kgame::MARKET_INSTALL) &&
          kgame::handle_action(app,kgame::MARKET_NEXT_DOC,16) && kgame::market.skill==2 &&
          kgame::handle_action(app,kgame::MARKET_PREVIOUS_DOC,16) && kgame::market.reply==original,
          "navigate the exact documents before confirmation");
    check(make_dir(third) && kgame::handle_action(app,kgame::MARKET_INSTALL,16) && !kgame::market.installed &&
          stat_kind(second,false)==0 && delete_dir(third),"destination conflict preserves every existing file");
    check(write_file(str(two,"/SKILL.md"),"replaced") && kgame::handle_action(app,kgame::MARKET_INSTALL,16) &&
          kgame::market.installed && stat_kind(str(third,"/SKILL.md"),false)==1,"install both reviewed skills");
    var cold=kgame::AppState {..};
    kgame::discover_skills(cold,"");
    var saved_doc:u8[>..]=[];
    let total,installed,conflicts=kgame::market_skill_counts(cold,kgame::market.items[idx]);
    check(total==3 && installed==3 && conflicts==0 && kgame::market_component(cold,"two","another-source")== -2 &&
          read_file(str(second,"/SKILL.md"),saved_doc) && saved_doc==original,"source and document identity survive restart");
    check(kgame::handle_action(app,kgame::MARKET_CANCEL,17) && delete_file(doc) &&
          write_file(str(home,"/elsewhere"),text) &&
          kgame::run_cmd_sync(["/bin/ln","-s",str(home,"/elsewhere"),doc],"/",out,err)==0 &&
          kgame::handle_action(app,kgame::MARKET_PREVIEW,18) && kgame::market.failed && kgame::market.reply.len==0 &&
          kgame::handle_action(app,kgame::MARKET_BACK,19),"reject symlink outside chosen folder");
    check(kgame::handle_action(app,kgame::MARKET_ADD,20) &&
          !kgame::handle_action(app,kgame::MARKET_CONFIRM_REMOVE,21) &&
          kgame::handle_action(app,kgame::MARKET_REMOVE,22) &&
          kgame::handle_action(app,kgame::ACT_CLOSE_MODALS,23) && kgame::market.forget<0 &&
          kgame::market.libraries.len==1,"cancel marketplace removal");
    check(kgame::handle_action(app,kgame::MARKET_REMOVE,24) &&
          kgame::handle_action(app,kgame::MARKET_CONFIRM_REMOVE,25) && kgame::market.libraries.len==0 &&
          stat_kind(doc,false)!=0 && stat_kind(str(home,"/.kwrok/skills/sample/SKILL.md"),false)==1,
          "remove only selected listing, leave original and installed files");
    var label:u8[>..]=[];
    var rows:u8[>..]=[];
    check(!kgame::market_source_rows(catalog,"{\"version\":1,\"plugins\":{\"fixture\":{},\"other\":{\"sha\":\"different\"}}}",label,rows) &&
          !kgame::market_validate_rows("fixture|||../outside|entry|label") &&
          !kgame::market_validate_rows("fixture|user/project|main||entry|label") &&
          !kgame::market_validate_rows("fixture|||plugins/folder|../entry|label") &&
          kgame::market_github_repo("https://github.com.evil/fixture/other.git").len==0,"reject mismatched revisions or untrusted paths");
    var large=str("---\nname: large\ndescription: large document\n---\n");
    while large.len+3<=kgame::SKILL_MAX_BYTES { large.append("文"); }
    while large.len<kgame::SKILL_MAX_BYTES { large.push('x'); }
    check(kgame::market_install_document(home,"large",large),"accept a complete document at the file limit");
    large.push('x');
    check(!kgame::market_valid_skill("large",large),"refuse oversized skill documents");
    kgame::discover_skills(app,dir);
    var body:u8[>..]=[];
    check(kgame::read_skill_body(app,"large",body) && body.len==32766 && kgpui::valid_utf8(body),
          "keep prompt cap and end at a full UTF-8 character");
    var retained:u8[>..]=[];
    check(write_file(cache,"unreadable") && !kgame::market_import_folder(dir) &&
          read_file(cache,retained) && retained=="unreadable","external changes preserved");
    write_stdout("PASS add marketplace, cold load, explicit local preview and install, source validation and removal\n");
}

fn bound_market_details(app:kgame::AppState&,els:kgpui::Elements&,tree:kgpui::Tree&,state:kgpui::State&) {
    var rows:i64[>..<]=[];
    for i in kgame::market.items.len {
        let item=kgame::market.items[i];
        if item.endpoint.len==0 { continue; }
        var found=false;
        for index in kgame::market.gallery { if index==i { found=true; break; } }
        check(found,kgame::market_title(item));
    }
    kgame::market_section_matches(0,"ddsetup",rows);
    check(rows.len==1 && kgame::market_source_label(kgame::market.items[rows[0]])=="GitHub · dde3591e9a6b",
          "an additional skill is searchable without displaying the host brand");
    kgame::market_section_matches(8,"Expo",rows);
    var expo:i64= -1;
    for i in rows { if kgame::market_title(kgame::market.items[i])=="Expo" { expo=i; } }
    check(expo>=0 && kgame::handle_action(app,kgame::MARKET_DETAIL+expo,1),"open the bound Expo server");
    mount(app,els,tree,state);
    check(market_hit(els,tree,kgame::MARKET_CONNECT) && market_hit(els,tree,kgame::MARKET_RELATED) &&
          kgame::handle_action(app,kgame::MARKET_RELATED,2) &&
          kgame::market.items[kgame::market.detail].group==kgame::MARKET_GROUPS,
          "the same card leads to both the direct MCP and the original curated package");
    mount(app,els,tree,state);
    check(market_hit(els,tree,kgame::MARKET_PACKAGE) && kgame::handle_action(app,kgame::MARKET_BACK,3) &&
          kgame::market.detail==expo && kgame::handle_action(app,kgame::MARKET_BACK,4),"return from the curated package");
    kgame::market_section_matches(8,"eas-app-stores",rows);
    check(rows.len==1 && rows[0]==kgame::market.items[expo].related,"curated-only skills stay searchable");
    kgame::market_section_matches(1,"NVIDIA TAO",rows);
    check(rows.len==1 && kgame::handle_action(app,kgame::MARKET_DETAIL+rows[0],5),"open an oversized package");
    mount(app,els,tree,state);
    check(!market_hit(els,tree,kgame::MARKET_PACKAGE) && market_hit(els,tree,kgame::MARKET_PREVIEW) &&
          kgame::handle_action(app,kgame::MARKET_BACK,6),"oversized packages offer individual previews only");
}

fn main() {
    fixture_game_files();
    var pixels:u8[>..<]=[];
    var packed:i64=0;
    for i in kgame::market_logos.len {
        let logo=kgame::market_logos[i];
        check(kgame::market_brand_icon(logo.title)==kgame::ICON_COUNT+i &&
              kgame::market_logo_pixels(i,pixels) && pixels.len==64*64*4,logo.title);
        if logo.png {
            check(kgame::market_pngs[packed..packed+logo.data.len]==logo.data,logo.title);
            packed+=logo.data.len;
        }
    }
    check(packed==kgame::market_pngs.len &&
          kgame::market_brand_icon("RingCentral Phone")==kgame::market_brand_icon("RingCentral Chat") &&
          kgame::market_brand_icon("ClickHouse Loom")!=kgame::market_brand_icon("ClickHouse"),
          "packed images cover the exact file and shared marks reuse one texture");
    check(kgame::market_brand_icon("Aikido")>0 && kgame::market_brand_icon("Apiiro Guardian")>0 &&
          kgame::market_brand_icon("Bright Security")>0 && kgame::market_brand_icon("Unknown") == 0,
          "security logos and fallback");
    kgame::init_editors();
    var app=kgame::AppState {..};
    app.viewport_w=1260;
    app.viewport_h=900;
    app.active_worktree_id=1;
    app.worktrees.push(kgame::WorktreeInfo {id:1,path:app.put_txt("/nonexistent-kgame-test-market"),..});
    kgame::editor_set(kgame::ED_SEARCH,"prior palette state");
    check(kgame::handle_action(app,kgame::ACT_NAV_CUSTOMIZE,10) && !kgame::market.managing &&
          kgame::ed_search.text.len==0 && kgame::market.pid<0,"opening catalog is local and clears stale searches");
    var hits:i64[>..<]=[];
    for group in 0..kgame::MARKET_GROUPS+1 {
        kgame::market_matches(group,"Cursor",hits);
        check(hits.len==0,"public host identifiers stay out of Kgame search results");
        kgame::market_matches(group,"",hits);
        for i in hits {
            let item=kgame::market.items[i];
            check(item.icon>0 && item.icon<kgame::ICON_COUNT+kgame::market_logos.len,kgame::market_title(item));
        }
    }
    kgame::market_matches(0,"",hits);
    check(hits.len==9 && kgame::market_source(kgame::market.items[hits[0]])=="https://cursor.com/marketplace/atlassian/atlassian",
          "public Cursor listing and featured group");
    kgame::market_matches(1,"",hits);
    check(hits.len>=39 && kgame::market_text(kgame::market.items[hits[0]].title)=="1Password Developer Tools","developer tools");
    kgame::market_matches(0,"fIgMa",hits);
    check(hits.len==1 && kgame::market_source(kgame::market.items[hits[0]])=="https://cursor.com/marketplace/figma",
          "case-insensitive search and real official URL");
    let figma=hits[0];
    var tree=kgpui::Tree {..};
    var state=kgpui::State {..};
    var els=kgpui::Elements {..};
    let initial_locale=app.zh_locale;
    for zh in [true,false] {
        app.zh_locale=zh;
        mount(app,els,tree,state);
        let label=if zh { "kgame 市场" } else { "kgame Marketplace" };
        let tab=tree.ids.get(kgame::CUSTOMIZE_TAB_NODE+2);
        guard tab else { abort("missing Kgame marketplace tab"); }
        let index:i64=tab;
        let chip=els.records[index];
        let caption=els.records[index+1];
        check(!kgame::str_contains_ci(els.bytes,"Cursor"),"Kgame gallery has no host branding");
        check(kgame::market.filter==kgame::GAME_MARKET_ONLY && market_hit(els,tree,kgame::GAME_MARKET_FILTER) &&
            kgame::element_rect(tree,kgame::MARKET_ITEM_NODE).w==0,"game development is the initial filter");
        for i in kgame::game_template_ids.len {
            check(market_hit(els,tree,kgame::GAME_MARKET_CREATE+i) &&
                kgame::str_contains_ci(els.bytes,kgame::game_template_name(i,zh)),"localized game creation cards");
        }
        for i in kgame::game_skill_ids.len {
            check(market_hit(els,tree,kgame::GAME_MARKET_INSTALL+i) &&
                kgame::str_contains_ci(els.bytes,kgame::game_skill_name(i,zh)),"game skill installation actions");
        }
        check(kgame::market_group_name(kgame::MARKET_GROUPS,zh)==label &&
            els.bytes[chip.name..chip.end]=="kgame Marketplace" &&
            caption.parent==index && els.bytes[caption.text..caption.name]==label &&
            market_hit(els,tree,kgame::MARKET_FILTER+2),"marketplace label, accessibility name and filter action");
    }
    app.zh_locale=initial_locale;
    check(market_hit(els,tree,kgame::GAME_GENRE_OPEN) && kgame::handle_action(app,kgame::GAME_GENRE_OPEN,10),
          "open genre library");
    mount(app,els,tree,state);
    check(market_hit(els,tree,kgame::GAME_GENRE_CREATE) && market_hit(els,tree,kgame::GAME_GENRE_SPATIAL) &&
          kgame::handle_action(app,kgame::GAME_GENRE_SPATIAL,10),"2D creation and 3D switch");
    kgame::editor_set(kgame::ED_SEARCH,"模拟经营");
    mount(app,els,tree,state);
    check(market_hit(els,tree,kgame::GAME_GENRE_CREATE+102) &&
          kgame::str_contains_ci(els.bytes,kgame::game_template_name(kgame::game_genre_mode(2,true,""),app.zh_locale)) &&
          !kgame::handle_action(app,kgame::GAME_GENRE_CREATE+2,10),"3D source shown and stale 2D action ignored");
    kgame::editor_set(kgame::ED_SEARCH,"卡牌 + 竞速");
    mount(app,els,tree,state);
    check(market_hit(els,tree,kgame::GAME_GENRE_CUSTOM+100) && !market_hit(els,tree,kgame::GAME_GENRE_CREATE+102) &&
          kgame::handle_action(app,kgame::GAME_MARKET_FILTER,10) &&
          !kgame::handle_action(app,kgame::GAME_GENRE_CUSTOM+100,10),"custom creation only in the active genre library");
    kgame::editor_set(kgame::ED_SEARCH,"  星轨  ");
    mount(app,els,tree,state);
    check(market_hit(els,tree,kgame::GAME_MARKET_CREATE+1) && !market_hit(els,tree,kgame::GAME_MARKET_CREATE) &&
          !market_hit(els,tree,kgame::GAME_MARKET_INSTALL),"search Chinese templates across both locales");
    kgame::editor_set(kgame::ED_SEARCH,"KRUN-QA");
    mount(app,els,tree,state);
    check(market_hit(els,tree,kgame::GAME_MARKET_INSTALL+7) && !market_hit(els,tree,kgame::GAME_MARKET_INSTALL) &&
          kgame::handle_action(app,kgame::MARKET_FILTER,10),"game skill ID search and switch to game tools");
    mount(app,els,tree,state);
    check(market_hit(els,tree,kgame::GAME_MARKET_INSTALL+7) && kgame::handle_action(app,kgame::MARKET_CLEAR,10),
          "game tools include game skills and preserve the query");
    mount(app,els,tree,state);
    kgame::market_matches(kgame::MARKET_GROUPS,"",hits);
    check(hits.len>=34 && market_hit(els,tree,kgame::MCP_OPEN) &&
          kgame::market.game_tools.len>=20 && kgame::element_rect(tree,kgame::MARKET_ITEM_NODE+kgame::market.game_tools[0]).w>0 &&
          kgame::element_rect(tree,kgame::MARKET_ITEM_NODE).w==0 && !kgame::str_contains_ci(els.bytes,"Google Drive") &&
          !kgame::str_contains_ci(els.bytes,"Atlassian"),"game tools show installable game packages and MCP without office recommendations");
    check(kgame::market.gallery.len>=450,"combined market has verified public bindings");
    for idx in kgame::market.gallery {
        let item=kgame::market.items[idx];
        if item.group>=kgame::MARKET_GROUPS { continue; }
        check(item.icon>0 && (item.endpoint.len>0 || item.skills.len>0),"no dead card");
        if item.endpoint.len>0 {
            check(kgame::str_starts_with(kgame::market_text(item.endpoint),"https://") &&
                kgame::kar_valid_id(kgame::market_text(item.server)),"public MCP definition");
        }
        for j in 100 {
            if kgame::market_skill(item,j).len==0 { break; }
            check(kgame::market_document(item,j),"pinned document");
        }
    }
    check(kgame::market_raw_url(kgame::market.items[0],0)=="https://raw.githubusercontent.com/atlassian/atlassian-mcp-server/9de1ab435251042efbb6839a1ca748eacecf4727/skills/capture-tasks-from-meeting-notes/SKILL.md",
        "actual skill source, not display title");
    check(kgame::handle_action(app,kgame::MARKET_DETAIL,1),"existing direct package links still support developer setup");
    mount(app,els,tree,state);
    check(kgame::str_contains_ci(els.bytes,"atlassian/atlassian-mcp-server · 9de1ab435251") &&
        market_hit(els,tree,kgame::MARKET_CONNECT) && market_hit(els,tree,kgame::MARKET_PREVIEW+4) &&
        !market_hit(els,tree,kgame::MARKET_PREVIEW+5) && kgame::handle_action(app,kgame::MARKET_SHOW_SKILLS,2),"preview five");
    mount(app,els,tree,state);
    check(market_hit(els,tree,kgame::MARKET_PREVIEW+5) && kgame::handle_action(app,kgame::MARKET_CONNECT,3) &&
        kgame::mcp_review.name=="atlassian" && kgame::mcp_review.target=="https://mcp.atlassian.com/v2/mcp" &&
        app.mcp_servers.len==0 && kgame::handle_action(app,kgame::MCP_CANCEL,4),"review the actual server without silent installation");
    kgame::market_open(app,false);
    check(kgame::handle_action(app,kgame::MARKET_FILTER,4),"show all sources for bound packages");
    bound_market_details(app,els,tree,state);
    kgame::market_open(app,false);
    mount(app,els,tree,state);
    var section:i64[>..<]=[];
    check(kgame::handle_action(app,kgame::MARKET_FILTER+2,5),"curated packages");
    for i in hits {
        let item=kgame::market.items[i];
        check(kgame::market_document(item,0) || kgame::mcp_install_available(kgame::market_text(item.title)),
              "every Kgame card has a supported component");
        let category=kgame::market_game_group(kgame::market_title(item));
        if category<0 {
            for group in kgame::MARKET_GROUPS {
                kgame::market_section_matches(group,"",section);
                for j in section { check(j!=i,"unrelated packages stay out of the game market"); }
            }
            continue;
        }
        kgame::market_section_matches(category,"",section);
        var found=0;
        for j in section { if j==i { found++; } }
        check(found==1 && kgame::market_summary(item,true)!=kgame::market_summary(item,false),
              "each supported package has a localized description and one card in its category");
    }
    check(kgame::handle_action(app,kgame::MARKET_FILTER,6),"all compatible sources");
    mount(app,els,tree,state);
    // The game preview sits above both catalogs. Scroll the first section
    // into the toolbar's original position before testing pointer targets.
    let top=kgame::element_rect(tree,kgame::MARKET_SEARCH_NODE);
    let feature=kgame::element_rect(tree,kgame::MARKET_SECTION_NODE);
    check(market_hit(els,tree,kgame::GAME_MARKET_CREATE) && market_hit(els,tree,kgame::GAME_MARKET_INSTALL) &&
          feature.y>top.y && app.page_scroll.set_offset(tree,kgpui::Point {0,top.y-feature.y}),
          "all sources show playable templates and skills above the package sections");
    mount(app,els,tree,state);
    var developer:i64[>..<]=[];
    kgame::market_section_matches(1,"",developer);
    kgame::market_section_matches(0,"",section);
    check(section.len>4 && developer.len>4 && market_hit(els,tree,kgame::MARKET_MORE) &&
          market_hit(els,tree,kgame::MARKET_MORE+1),"both expand buttons are clickable after scrolling to the catalog");
    let featured=["Unity","Figma","Sentry","Datadog"];
    for j in featured.len {
        let item=kgame::market.items[section[j]];
        check(kgame::market_title(item)==featured[j] && item.icon>0 && market_hit(els,tree,kgame::MARKET_DETAIL+section[j]),
              "featured cards use real package icons, display names and installation actions");
    }
    let first_id=kgame::MARKET_ITEM_NODE+section[0];
    let fifth_id=kgame::MARKET_ITEM_NODE+section[4];
    let developer_fifth=kgame::MARKET_ITEM_NODE+developer[4];
    check(kgame::element_rect(tree,developer_fifth).w==0 && kgame::handle_action(app,kgame::MARKET_MORE+1,7),
          "expand the developer section");
    mount(app,els,tree,state);
    check(market_hit(els,tree,kgame::MARKET_DETAIL+developer[4]) && kgame::element_rect(tree,fifth_id).w==0 &&
          market_hit(els,tree,kgame::MARKET_MORE),"expanding developer tools keeps featured packages collapsed");
    let first_rect=kgame::element_rect(tree,first_id);
    check(kgame::element_rect(tree,kgame::MARKET_ITEM_NODE+section[1]).y==first_rect.y &&
          kgame::element_rect(tree,kgame::MARKET_ITEM_NODE+section[2]).y-first_rect.y==61 &&
          kgame::element_rect(tree,fifth_id).w==0 && kgame::handle_action(app,kgame::MARKET_MORE,10),
          "initial installable section shows two rows of two");
    mount(app,els,tree,state);
    check(kgame::element_rect(tree,fifth_id).w>0 && kgame::element_rect(tree,developer_fifth).w>0 &&
          market_hit(els,tree,kgame::MARKET_MORE) && kgame::handle_action(app,kgame::MARKET_MORE,10),
          "expanded installable section reveals the next package");
    mount(app,els,tree,state);
    check(kgame::element_rect(tree,fifth_id).w==0 && market_hit(els,tree,kgame::MARKET_DETAIL+developer[4]) &&
          app.page_scroll.scroll_to_top(tree),"collapsing featured leaves developer tools expanded");
    mount(app,els,tree,state);
    check(market_hit(els,tree,kgame::MARKET_FILTER+2) && kgame::handle_action(app,kgame::MARKET_FILTER+2,10),
          "return to the built-in filter");
    kgame::market_section_matches(1,"Chrome DevTools",section);
    check(section.len==1 && kgame::market_text(kgame::market.items[section[0]].title)=="chrome-devtools",
          "search a display title with spaces while preserving the installation slug");
    kgame::editor_set(kgame::ED_SEARCH,"  内存占用  ");
    mount(app,els,tree,state);
    check(market_hit(els,tree,kgame::MARKET_DETAIL+section[0]) && kgame::element_rect(tree,first_id).w==0 &&
          kgame::handle_action(app,kgame::MARKET_CLEAR,10),"Chinese description search filters the selected market");
    kgame::editor_set(kgame::ED_SEARCH,"figma-design-to-code");
    mount(app,els,tree,state);
    kgame::market_section_matches(0,"figma-design-to-code",section);
    check(section.len==1 && market_hit(els,tree,kgame::MARKET_DETAIL+section[0]) &&
          kgame::handle_action(app,kgame::MARKET_DETAIL+section[0],10),"search by component opens its original package");
    mount(app,els,tree,state);
    check(market_hit(els,tree,kgame::MARKET_PACKAGE) && market_hit(els,tree,kgame::MCP_PRESET+3) &&
          kgame::market.pid<0 && kgame::handle_action(app,kgame::MARKET_BACK,10) &&
          kgame::ed_search.text=="figma-design-to-code" && kgame::handle_action(app,kgame::MARKET_CLEAR,10),
          "Figma provides package review and independent MCP installation before returning to search");
    check(kgame::handle_action(app,kgame::MARKET_ADD,11) && kgame::handle_action(app,kgame::MARKET_FILTER+1,12),
          "external directory is opt-in");
    mount(app,els,tree,state);
    kgame::market_section_matches(0,"",section);
    kgame::market_section_matches(1,"",developer);
    check(section.len>4 && developer.len>0 && !kgame::str_contains_ci(els.bytes,"Atlassian") &&
          !kgame::str_contains_ci(els.bytes,"Google Drive"),"external directory only recommends relevant game tools");
    let first=kgame::element_rect(tree,kgame::MARKET_ITEM_NODE+section[0]);
    let second=kgame::element_rect(tree,kgame::MARKET_ITEM_NODE+section[1]);
    let search=kgame::element_rect(tree,kgame::MARKET_SEARCH_NODE);
    check(first.w>300 && first.y==second.y && first.x+first.w<second.x &&
          search.h==28 && kgame::element_rect(tree,kgame::MARKET_ITEM_NODE+section[4]).w==0,
          "two columns and four initial cards");
    check(first.h==53 && kgame::element_rect(tree,kgame::MARKET_ITEM_NODE+section[2]).y-first.y==61 &&
          kgame::element_rect(tree,kgame::MARKET_ITEM_NODE+developer[0]).y-first.y==254,"market row and section rhythm");
    let _=app.page_scroll.set_offset(tree,kgpui::Point {0,-255});
    check(app.page_scroll.offset(tree).y== -255 && kgame::handle_action(app,kgame::MARKET_DETAIL+developer[0],16),"scrolled listing");
    mount(app,els,tree,state);
    check(app.page_scroll.offset(tree).y==0 && kgame::handle_action(app,kgame::MARKET_BACK,17),"detail starts at top");
    mount(app,els,tree,state);
    check(app.page_scroll.offset(tree).y== -255,"return to the selected marketplace section");
    kgame::editor_set(kgame::ED_SEARCH,"a");
    mount(app,els,tree,state);
    check(app.page_scroll.offset(tree).y==0,"search reveals first results");
    kgame::editor_set(kgame::ED_SEARCH,"");
    mount(app,els,tree,state);
    check(kgame::handle_action(app,kgame::MARKET_MORE,20),"expand featured plugins");
    mount(app,els,tree,state);
    check(kgame::element_rect(tree,kgame::MARKET_ITEM_NODE+section[4]).w>0,"expanded card visible");
    app.viewport_w=470;
    mount(app,els,tree,state);
    let narrow=kgame::element_rect(tree,kgame::MARKET_ITEM_NODE+section[0]);
    let next=kgame::element_rect(tree,kgame::MARKET_ITEM_NODE+section[1]);
    check(narrow.w>0 && narrow.x==next.x && next.y>narrow.y,"single column at compact width");
    kgame::editor_set(kgame::ED_SEARCH,"fIgMa");
    mount(app,els,tree,state);
    check(kgame::element_rect(tree,kgame::MARKET_ITEM_NODE+section[0]).w==0 &&
          kgame::element_rect(tree,kgame::MARKET_ITEM_NODE+figma).w>0,"search filters mounted cards");
    check(kgame::handle_action(app,kgame::MARKET_DETAIL+figma,30) &&
          !kgame::handle_action(app,kgame::MARKET_INSTALL,31) &&
          !kgame::handle_action(app,kgame::MARKET_PREVIEW,32) && kgame::market.pid<0 &&
          kgame::handle_action(app,kgame::MARKET_BACK,33) && kgame::ed_search.text=="fIgMa","listing-only plugins cannot install");
    app.viewport_w=1260;
    check(kgame::handle_action(app,kgame::MARKET_DETAIL+figma,34),"open Cursor listing");
    mount(app,els,tree,state);
    check(market_hit(els,tree,kgame::MARKET_RELATED) && market_hit(els,tree,kgame::MARKET_SOURCE) &&
          kgame::handle_action(app,kgame::MARKET_RELATED,35) && kgame::market.from_listing==figma &&
          kgame::market.pid<0 && kgame::market.skill<0 && !kgame::handle_action(app,kgame::MARKET_INSTALL,36) &&
          !kgame::handle_action(app,kgame::MARKET_RELATED,37),"linked detail keeps original source and never starts a download");
    let related=kgame::market.items[kgame::market.detail];
    check(related.group==kgame::MARKET_GROUPS && kgame::market_text(related.title)=="figma" &&
          kgame::str_starts_with(kgame::market_source(related),"https://github.com/figma/mcp-server-guide/tree/") &&
          kgame::handle_action(app,kgame::ACT_CLOSE_MODALS,38) && kgame::market.detail==figma &&
          kgame::handle_action(app,kgame::MARKET_BACK,39) && kgame::market.detail<0 && kgame::ed_search.text=="fIgMa",
          "Esc returns to Cursor, then back restores search");
    check(kgame::market_related(kgame::market.items[0])<0,"no invented match for Atlassian");
    var links=0;
    for entry in kgame::market.items {
        if entry.related>=0 {
            let source=kgame::market.items[entry.related];
            check(source.group==kgame::MARKET_GROUPS && kgame::market_related(entry)==entry.related &&
                  kgame::market_raw_url(source,0).len>0,"cards link only to distinct, pinned previews");
            links++;
        }
        if entry.group<kgame::MARKET_GROUPS && kgame::market_text(entry.title)=="Quo" {
            check(kgame::market_related(entry)<0,"MCP-only entries must not offer a skill");
        }
    }
    check(links>=26 && kgame::market_related_name("Browser Use","browser-use")=="browser-use" &&
          kgame::market_related_name("Browser Use","something-else")=="","spaced listing aliases bind to exact public slugs");
    var nested=0;
    for entry in kgame::market.items {
        if entry.group!=kgame::MARKET_GROUPS { continue; }
        let title=kgame::market_text(entry.title);
        if title!="tavily" && title!="firecrawl" { continue; }
        for i in 0..100 {
            let skill=kgame::market_skill(entry,i);
            if skill.len==0 { break; }
            if title=="firecrawl" && skill!="firecrawl" { continue; }
            let folder=if skill=="firecrawl" { str("firecrawl-cli") }
                else if skill=="tavily-search" { str("core/",skill) }
                else if skill=="tavily-sdk" { str("developers/",skill) } else { str("tasks/",skill) };
            check(kgame::str_contains_ci(kgame::market_raw_url(entry,i),str("/skills/",folder,"/SKILL.md")),
                  "pinned skill keeps installation name and resolves repository-specific folder");
            nested++;
        }
    }
    check(nested==7,"all alternate paths covered");
    kgame::market_matches(kgame::MARKET_GROUPS,"superpowers",hits);
    check(hits.len>0,"official xAI index");
    let idx=hits[0];
    let item=kgame::market.items[idx];
    check(kgame::market_sha(kgame::market_text(item.sha)) &&
          kgame::str_starts_with(kgame::market_raw_url(item,0),"https://raw.githubusercontent.com/obra/superpowers/") &&
          kgame::market_raw_url(item,999).len==0 && !kgame::market_path("https://other.invalid") &&
          !kgame::market_path("owner/../repo") && !kgame::market_sha("main"),"only pinned paths from the public catalog");
    check(kgame::handle_action(app,kgame::MARKET_CLEAR,40) &&
          kgame::handle_action(app,kgame::MARKET_FILTER+2,41) &&
          kgame::handle_action(app,kgame::MARKET_DETAIL+idx,42) &&
          !kgame::handle_action(app,kgame::MARKET_INSTALL,43),"explicit preview required");
    if kgame::market_offline() {
        check(kgame::handle_action(app,kgame::MARKET_PREVIEW,44) &&
              kgame::market.pid<0 && kgame::market.failed && !kgame::market.preview_ready &&
              kgame::handle_action(app,kgame::MARKET_CANCEL,45) && kgame::market.skill<0,"offline preview stays local and cancels cleanly");
    }
    check(kgame::handle_action(app,kgame::MARKET_BACK,46) && kgame::handle_action(app,kgame::MARKET_MANAGE,50),"management");
    mount(app,els,tree,state);
    check(kgame::market.managing && kgame::element_rect(tree,kgame::CUSTOMIZE_TAB_NODE+1).w>0 &&
          kgame::handle_action(app,kgame::ACT_CUSTOMIZE_TAB_BASE+4,60) &&
          app.active_editor_id==kgame::ED_CUSTOMIZE_RULES && kgame::handle_action(app,kgame::MARKET_BROWSE,61) &&
          !kgame::market.managing && app.active_editor_id==kgame::ED_NONE,"management and rules return to market");
    fixture_install();
    fixture_switch();
    imported_catalog();
    write_stdout("PASS local marketplaces, responsive search, source validation and exclusive skill install fixture\n");
}

fn fixture_game_files() {
    let root=str("/private/tmp/kgame-templates-",getpid(),"-",time_ns());
    check(make_dir(root),"game project fixture");
    var dest:u8[>..]=[];
    check(kgame::game_template_ids.len==5 && kgame::game_modes.len==5 &&
          !kgame::game_scaffold(root,-1,dest) && !kgame::game_scaffold(root,kgame::game_mode_count(),dest) &&
          !kgame::game_scaffold(root,4,dest,"wrong genre",3),"invalid template");
    for i in kgame::game_template_ids.len {
        let name=kgame::game_template_ids[i];
        let existing=str(root,"/",name);
        check(write_file(existing,"untouched") && kgame::game_scaffold(root,i,dest) &&
            dest==str(existing,"-2") && kgame::game_is_project(dest),"unique KX scaffold");
        var data:u8[>..]=[];
        check(read_file(existing,data) && data=="untouched","a game must never overwrite an existing project");
        for file in kgame::game_files {
            data.clear();
            check(read_file(str(dest,"/",file),data) && data.len>0,"complete game project");
            if file=="game.json" { check(data==kgame::game_modes[i],"selected game configuration"); }
            let _=delete_file(str(dest,"/",file));
        }
        for j in kgame::game_dirs.len { let _=delete_dir(str(dest,"/",kgame::game_dirs[kgame::game_dirs.len-1-j])); }
        let _=delete_file(existing);
        let _=delete_dir(dest);
    }
    check(kgame::game_genres.len==60 && kgame::game_mode_count()==125 && kgame::genre_load(),"all genre controls and prototypes are bundled");
    let catalog_bytes=kgame::genre_catalog.bytes.len;
    for i in kgame::game_genres.len {
        for dim in 2 {
            let mode=kgame::game_genre_mode(i,dim==1,"");
            let id=kgame::game_mode_id(mode);
            check(mode==5+2*i+dim && kgame::game_mode_genre(mode)==i && kgame::game_mode_three(mode)==(dim==1) &&
                kgame::play_mode(id)==mode && kgame::str_starts_with(id,if dim==1 { "3d-" } else { "2d-" }),
                "every genre and dimension has its own stable runtime ID");
            for zh in [true,false] {
                let cfg=kgame::game_mode_config(mode,zh);
                let spec=kgame::game_mode_spec(mode);
                kgame::studio_tune_close();
                check(kgame::studio_tune_parse(cfg) && kgame::studio_tune.mode==id && kgame::studio_tune.saved==spec.seconds &&
                    kgame::studio_tune.title==kgame::game_template_name(mode,zh) &&
                    kgame::studio_tune.goal==kgame::game_template_description(mode,zh) && spec.target>0 &&
                    kgame::str_contains_ci(cfg,str("\"target\": ",spec.target)),"controls and goals match the actual game");
            }
        }
        let g=kgame::game_genres[i];
        check(kgame::game_genre_match(i,g.en) && kgame::game_genre_match(i,g.zh) &&
              kgame::str_contains_ci(kgame::game_genre_brief(i,false,"",false),g.design_en) &&
              kgame::str_contains_ci(kgame::game_genre_brief(i,true,"",true),g.design_zh),"each genre has a local design goal in both dimensions");
    }
    kgame::studio_tune_close();
    check(kgame::genre_catalog.bytes.len==catalog_bytes && kgame::play_mode("3d-not-a-game")== -1 &&
        kgame::game_genre_mode(-1,true,"ARPG")==26 && kgame::game_genre_mode(-1,false,"卡牌构筑")==45 &&
        kgame::game_genre_mode(-1,true,"VR")==120 && kgame::game_genre_mode(-1,false,"card-game")==11 &&
        kgame::game_genre_mode(-1,false,"卡牌")==11 && kgame::game_mode_id(11)=="2d-card-game" &&
        kgame::game_mode_id(12)=="3d-card-game" && kgame::game_mode_id(kgame::game_genre_mode(-1,false,"解谜冒险"))=="2d-puzzle-adventure",
        "catalog is loaded once and specific concepts retain the selected rules");
    let brief=kgame::game_genre_brief(-1,true,"卡牌 + 竞速",true);
    check(kgame::str_contains_ci(brief,kgame::game_genres[3].design_zh) &&
          kgame::str_contains_ci(brief,kgame::game_genres[40].design_zh) &&
          kgame::game_scaffold(root,12,dest,brief),"combine matching mechanics in a playable starting project");
    var bytes:u8[>..]=[];
    check(read_file(str(dest,"/GAME_BRIEF.md"),bytes) && bytes==brief &&
          delete_file(str(dest,"/GAME_BRIEF.md")),"saved design and verification brief");
    for file in kgame::game_files {
        bytes.clear();
        check(read_file(str(dest,"/",file),bytes) && bytes.len>0,"complete custom game project");
        if file=="AGENTS.md" { check(kgame::str_contains_ci(bytes,"GAME_BRIEF.md"),"agent reads the design brief"); }
        if file=="game.json" { check(bytes==kgame::game_mode_config(12,true),"a custom card concept starts as playable cards"); }
        let _=delete_file(str(dest,"/",file));
    }
    for j in kgame::game_dirs.len { let _=delete_dir(str(dest,"/",kgame::game_dirs[kgame::game_dirs.len-1-j])); }
    check(delete_dir(dest) && delete_dir(root),"no abandoned template staging files");
    for i in kgame::game_skill_ids.len {
        check(kgame::market_valid_skill(kgame::game_skill_ids[i],kgame::game_skill_docs[i]),"bundled skill metadata");
    }
    check(kgame::game_player_path("").len==0 && kgame::game_player_path("relative/Contents").len==0 &&
          kgame::game_player_path(root).len==0,"play must use the installed native helper");
    write_stdout("PASS KX templates, collision handling and all bundled skill documents\n");
}
