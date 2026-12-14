import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import os;
import kwrok from "..";

fn check(ok:bool,message:const u8[:]) {
    if !ok { abort(message); }
}
fn key(name:const u8[:]) -> gfx::Event {
    gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode(name) as i32,down:true,..}
}
fn type_char(cp:u32) -> gfx::Event { gfx::Event {kind:gfx::EVENT_TEXT,codepoint:cp,..} }
fn layout(app:kwrok::AppState&,tree:kgpui::Tree&,els:kgpui::Elements&) {
    var state=kgpui::State {..};
    kwrok::paint_clear();
    kwrok::reset_frame_uids();
    let vp=kgpui::Rect {0,0,app.viewport_w,app.viewport_h};
    check(els.render_elements(tree,state,vp) { u =>
        let root=u.child(-1,kgpui::div(1).size_full());
        kwrok::build_mentions(u,root,app,kwrok::dark_theme());
        let _=u.measure_elements() { text,size => kgpui::Size {text.len*7,18} };
    },"layout");
    var scene=kgpui::Scene {..};
    check(els.paint_elements(tree,state,scene,2),"paint");
}
fn begin(app:kwrok::AppState&,text:const u8[:],now:i64) {
    kwrok::editor_set(kwrok::ED_COMPOSER,text);
    check(kwrok::mention_show(app,now),"show");
    while kwrok::index_step(app) {}
    let _=kwrok::mention_tick(app,now+201);
    check(kwrok::mention_menu.open && app.active_editor_id==kwrok::ED_COMPOSER && !app.palette_open,"retain editor");
}
fn main() {
    kwrok::init_editors();
    var app=kwrok::AppState {..};
    app.viewport_w=1240;
    app.viewport_h=820;
    app.active_worktree_id=1;
    app.active_editor_id=kwrok::ED_COMPOSER;
    let root=str("target/files/mention/fixture-",getpid());
    check(make_dir(root) && make_dir(str(root,"/src")),"folder");
    for i in 30 { check(write_file(str(root,"/src/item",i,".k"),"x"),"test file"); }
    check(write_file(str(root,"/src/中文 file.k"),"a"),"unicode");
    check(write_file(str(root,"/src/Widgets.K"),"b"),"case");
    app.worktrees.push(kwrok::WorktreeInfo {id:1,path:app.put_txt(root),..});
    app.sessions.push(kwrok::SessionInfo {id:7,worktree_id:1,..});
    let _=kwrok::ensure_pane_tab(app,0,kwrok::PaneKind.Chat,"Test",kwrok::ProviderKind.OpenAI,7,-1);
    kwrok::mention_menu.anchor=kgpui::Rect {302,273,608,108};
    var els=kgpui::Elements {..};
    var tree=kgpui::Tree {..};
    let enter=key("Return");
    let tab=key("Tab");
    let up=key("Up");
    let down=key("Down");
    let esc=key("Escape");
    let home=key("Home");
    let end=key("End");
    let page=key("PageDown");
    let editor=kwrok::ED_COMPOSER;
    kwrok::editor_set(kwrok::ED_SEARCH,"palette");
    let invalid=["email@example", "no trigger", "x `@`", "```k\n@", "@1234567890123456789012345678901234567890123456789"];
    for i in invalid.len {
        kwrok::editor_set(editor,invalid[i]);
        check(!kwrok::mention_show(app,0),"invalid context");
    }
    begin(app,"查看 👩‍💻 @",10);
    check(kwrok::mention_menu.count==10 && kwrok::mention_menu.motion.value==1,"10 results");
    layout(app,tree,els);
    let b=kwrok::element_rect(tree,kwrok::MENTION_MENU);
    check(b.x==302 && b.y==389 && b.h==320 && b.w==608,"bounds");
    let id=kwrok::MENTION_ROW+kwrok::mention_menu.files[0];
    let first=kwrok::element_rect(tree,id);
    check(first.x==306 && first.y==393 && first.h==32 && first.w==600,"row");
    check(els.element_action(tree,id)==kwrok::ACT_MENTION_ITEM,"ax action");
    let _=kwrok::mention_events(app,tree,[up],250);
    check(kwrok::mention_menu.cursor==9 && kwrok::mention_menu.scroll==8,"wrapped to last");
    let _=kwrok::mention_events(app,tree,[down],260);
    check(kwrok::mention_menu.cursor==0 && kwrok::mention_menu.scroll==0,"wrapped to first");
    let _=kwrok::mention_events(app,tree,[type_char(105),type_char(116)],270);
    check(kwrok::mention_menu.count==25 && kwrok::str_eq(kwrok::mention_query(),"it"),"typing in editor");
    let _=kwrok::mention_events(app,tree,[page],280);
    check(kwrok::mention_menu.cursor==9,"PageDown");
    let _=kwrok::mention_events(app,tree,[end],290);
    check(kwrok::mention_menu.cursor==24,"End");
    let _=kwrok::mention_events(app,tree,[home],300);
    check(kwrok::mention_menu.cursor==0,"Home");
    let _=kwrok::mention_events(app,tree,[esc],310);
    check(!kwrok::mention_menu.open && kwrok::str_eq(kwrok::ed_composer.text,"查看 👩‍💻 @it"),"Esc keeps text");
    begin(app,"查看 👩‍💻 @中文",500);
    check(kwrok::mention_menu.count==1,"unicode query");
    let _=kwrok::mention_events(app,tree,[enter],760);
    check(!kwrok::mention_menu.open && kwrok::str_eq(kwrok::ed_composer.text,"查看 👩‍💻 @\"src/中文 file.k\" "),"enter replaces one grapheme range");
    check(kwrok::ed_composer.undo() && kwrok::str_eq(kwrok::ed_composer.text,"查看 👩‍💻 @中文"),"single undo");
    begin(app,"@wid",800);
    check(kwrok::mention_menu.count==1,"case insensitive");
    let _=kwrok::mention_events(app,tree,[tab],1100);
    check(kwrok::str_eq(kwrok::ed_composer.text,"@src/Widgets.K "),"Tab selects");
    begin(app,"@item",1150);
    kwrok::editor_set(editor,"@widgets");
    check(!kwrok::mention_action(app,kwrok::ACT_MENTION_ITEM,1400),"stale AX action");
    check(kwrok::mention_menu.count==1,"AX value filters rows");
    check(kwrok::mention_action(app,kwrok::ACT_MENTION_ITEM,1410) && !kwrok::mention_menu.open,"AX selection");
    check(!kwrok::mention_action(app,kwrok::ACT_MENTION_ITEM,1411),"stale AX after close");
    begin(app,"@nofile",1450);
    let _=kwrok::mention_events(app,tree,[enter],1700);
    check(kwrok::mention_menu.count==0 && kwrok::mention_menu.open,"no result cannot send");
    kwrok::editor_set(editor,"@中文");
    let _=kwrok::mention_tick(app,1710);
    check(kwrok::ed_composer.compose("文"),"IME preedit");
    let _=kwrok::mention_events(app,tree,[enter],1720);
    check(kwrok::mention_menu.open && kwrok::ed_composer.composing,"IME return");
    kwrok::ed_composer.cancel_composition();
    app.viewport_h=360;
    app.viewport_w=330;
    kwrok::mention_menu.anchor=kgpui::Rect {12,225,306,108};
    layout(app,tree,els);
    let narrow=kwrok::element_rect(tree,kwrok::MENTION_MENU);
    check(narrow.w==306 && narrow.y+narrow.h==217 && narrow.h==40,"flip narrow");
    let _=kwrok::mention_events(app,tree,[gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,down:true,button:gfx::MOUSE_LEFT,x:34,y:193,..}],1725);
    check(!kwrok::mention_menu.open && kwrok::str_eq(kwrok::ed_composer.text,"@\"src/中文 file.k\" "),"pointer selection");
    begin(app,"@src/item",1800);
    check(kwrok::mention_menu.count>0,"path query");
    app.active_worktree_id=2;
    let _=kwrok::mention_tick(app,2030);
    check(!kwrok::mention_menu.open && kwrok::str_eq(kwrok::ed_search.text,"palette") && app.messages.len==0,"worktree isolation");
    write_stdout("mentions_test passed\n");
}
