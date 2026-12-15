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
    write_stdout("PASS local marketplaces, responsive search, source validation and exclusive skill install fixture\n");
}
