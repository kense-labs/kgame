import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import os;
import kgame from "..";

fn check(ok:bool,message:const u8[:]) {
    if !ok { abort(message); }
}
fn key(name:const u8[:]) -> gfx::Event {
    gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode(name) as i32,down:true,..}
}
fn type_char(cp:u32) -> gfx::Event { gfx::Event {kind:gfx::EVENT_TEXT,codepoint:cp,..} }
fn layout(app:kgame::AppState&,tree:kgpui::Tree&,els:kgpui::Elements&) {
    var state=kgpui::State {..};
    kgame::paint_clear();
    kgame::reset_frame_uids();
    let vp=kgpui::Rect {0,0,app.viewport_w,app.viewport_h};
    check(els.render_elements(tree,state,vp) { u =>
        let root=u.child(-1,kgpui::div(1).size_full());
        kgame::build_mentions(u,root,app,kgame::dark_theme());
        let _=u.measure_elements() { text,size => kgpui::Size {text.len*7,18} };
    },"layout");
    var scene=kgpui::Scene {..};
    check(els.paint_elements(tree,state,scene,2),"paint");
}
fn begin(app:kgame::AppState&,text:const u8[:],now:i64) {
    kgame::editor_set(kgame::ED_COMPOSER,text);
    check(kgame::mention_show(app,now),"show");
    while kgame::index_step(app) {}
    let _=kgame::mention_tick(app,now+201);
    check(kgame::mention_menu.open && app.active_editor_id==kgame::ED_COMPOSER && !app.palette_open,"retain editor");
}
fn main() {
    kgame::init_editors();
    var app=kgame::AppState {..};
    app.viewport_w=1240;
    app.viewport_h=820;
    app.active_worktree_id=1;
    app.active_editor_id=kgame::ED_COMPOSER;
    let root=str("target/files/mention/fixture-",getpid());
    check(make_dir(root) && make_dir(str(root,"/src")),"folder");
    for i in 30 { check(write_file(str(root,"/src/item",i,".k"),"x"),"test file"); }
    check(write_file(str(root,"/src/中文 file.k"),"a"),"unicode");
    check(write_file(str(root,"/src/Widgets.K"),"b"),"case");
    app.worktrees.push(kgame::WorktreeInfo {id:1,path:app.put_txt(root),..});
    app.sessions.push(kgame::SessionInfo {id:7,worktree_id:1,..});
    let _=kgame::ensure_pane_tab(app,0,kgame::PaneKind.Chat,"Test",kgame::ProviderKind.OpenAI,7,-1);
    kgame::mention_menu.anchor=kgpui::Rect {302,273,608,108};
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
    let editor=kgame::ED_COMPOSER;
    kgame::editor_set(kgame::ED_SEARCH,"palette");
    let invalid=["email@example", "no trigger", "x `@`", "```k\n@", "@1234567890123456789012345678901234567890123456789"];
    for i in invalid.len {
        kgame::editor_set(editor,invalid[i]);
        check(!kgame::mention_show(app,0),"invalid context");
    }
    begin(app,"查看 👩‍💻 @",10);
    check(kgame::mention_menu.count==10 && kgame::mention_menu.motion.value==1,"10 results");
    layout(app,tree,els);
    let b=kgame::element_rect(tree,kgame::MENTION_MENU);
    check(b.x==302 && b.y==389 && b.h==320 && b.w==608,"bounds");
    let id=kgame::MENTION_ROW+kgame::mention_menu.files[0];
    let first=kgame::element_rect(tree,id);
    check(first.x==306 && first.y==393 && first.h==32 && first.w==600,"row");
    check(els.element_action(tree,id)==kgame::ACT_MENTION_ITEM,"ax action");
    let _=kgame::mention_events(app,tree,[up],250);
    check(kgame::mention_menu.cursor==9 && kgame::mention_menu.scroll==8,"wrapped to last");
    let _=kgame::mention_events(app,tree,[down],260);
    check(kgame::mention_menu.cursor==0 && kgame::mention_menu.scroll==0,"wrapped to first");
    let _=kgame::mention_events(app,tree,[type_char(105),type_char(116)],270);
    check(kgame::mention_menu.count==25 && kgame::str_eq(kgame::mention_query(),"it"),"typing in editor");
    let _=kgame::mention_events(app,tree,[page],280);
    check(kgame::mention_menu.cursor==9,"PageDown");
    let _=kgame::mention_events(app,tree,[end],290);
    check(kgame::mention_menu.cursor==24,"End");
    let _=kgame::mention_events(app,tree,[home],300);
    check(kgame::mention_menu.cursor==0,"Home");
    let _=kgame::mention_events(app,tree,[esc],310);
    check(!kgame::mention_menu.open && kgame::str_eq(kgame::ed_composer.text,"查看 👩‍💻 @it"),"Esc keeps text");
    begin(app,"查看 👩‍💻 @中文",500);
    check(kgame::mention_menu.count==1,"unicode query");
    let _=kgame::mention_events(app,tree,[enter],760);
    check(!kgame::mention_menu.open && kgame::str_eq(kgame::ed_composer.text,"查看 👩‍💻 @\"src/中文 file.k\" "),"enter replaces one grapheme range");
    check(kgame::ed_composer.undo() && kgame::str_eq(kgame::ed_composer.text,"查看 👩‍💻 @中文"),"single undo");
    begin(app,"@wid",800);
    check(kgame::mention_menu.count==1,"case insensitive");
    let _=kgame::mention_events(app,tree,[tab],1100);
    check(kgame::str_eq(kgame::ed_composer.text,"@src/Widgets.K "),"Tab selects");
    begin(app,"@item",1150);
    kgame::editor_set(editor,"@widgets");
    check(!kgame::mention_action(app,kgame::ACT_MENTION_ITEM,1400),"stale AX action");
    check(kgame::mention_menu.count==1,"AX value filters rows");
    check(kgame::mention_action(app,kgame::ACT_MENTION_ITEM,1410) && !kgame::mention_menu.open,"AX selection");
    check(!kgame::mention_action(app,kgame::ACT_MENTION_ITEM,1411),"stale AX after close");
    begin(app,"@nofile",1450);
    let _=kgame::mention_events(app,tree,[enter],1700);
    check(kgame::mention_menu.count==0 && kgame::mention_menu.open,"no result cannot send");
    kgame::editor_set(editor,"@中文");
    let _=kgame::mention_tick(app,1710);
    check(kgame::ed_composer.compose("文"),"IME preedit");
    let _=kgame::mention_events(app,tree,[enter],1720);
    check(kgame::mention_menu.open && kgame::ed_composer.composing,"IME return");
    kgame::ed_composer.cancel_composition();
    app.viewport_h=360;
    app.viewport_w=330;
    kgame::mention_menu.anchor=kgpui::Rect {12,225,306,108};
    layout(app,tree,els);
    let narrow=kgame::element_rect(tree,kgame::MENTION_MENU);
    check(narrow.w==306 && narrow.y+narrow.h==217 && narrow.h==40,"flip narrow");
    let _=kgame::mention_events(app,tree,[gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,down:true,button:gfx::MOUSE_LEFT,x:34,y:193,..}],1725);
    check(!kgame::mention_menu.open && kgame::str_eq(kgame::ed_composer.text,"@\"src/中文 file.k\" "),"pointer selection");
    begin(app,"@src/item",1800);
    check(kgame::mention_menu.count>0,"path query");
    app.active_worktree_id=2;
    let _=kgame::mention_tick(app,2030);
    check(!kgame::mention_menu.open && kgame::str_eq(kgame::ed_search.text,"palette") && app.messages.len==0,"worktree isolation");
    write_stdout("mentions_test passed\n");
}
