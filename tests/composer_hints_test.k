import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import kwrok from "..";

// No app window or input actions. Use synthetic pointer locations over
// measured KGPUI buttons and sample the same dwell clock as the desktop.
fn check(ok:bool,why:const u8[:]) {
    if !ok { abort(why); }
}
fn button(u:kgpui::Elements&,root:i64,id:i64,x:f32,y:f32,action:i64) {
    let _=u.child(root,kgpui::div(id).absolute().left(x).top(y).w(28).h(28).on_click(action));
}
fn render(app:kwrok::AppState&,els:kgpui::Elements&,tree:kgpui::Tree&,state:kgpui::State&) {
    kwrok::reset_frame_uids();
    let vp=kgpui::Rect {0,0,app.viewport_w,app.viewport_h};
    check(els.render_elements(tree,state,vp) { u =>
        let root=u.child(-1,kgpui::div(1).size_full());
        let pane=u.child(root,kgpui::div(kwrok::PANE_NODE).absolute().left(0).top(0).size_full());
        let _=u.child(pane,kgpui::div(kwrok::TAB_NODE+55).absolute().left(25).top(3).w(110).h(28).on_click(kwrok::ACT_SELECT_TAB_BASE+55));
        button(u,root,kwrok::COMPOSER_PLUS,12,262,kwrok::ACT_COMPOSER_MENU);
        button(u,root,kwrok::MODEL_BUTTON,121,262,kwrok::ACT_PANE_MODELS);
        button(u,root,kwrok::COMPOSER_MIC,211,262,kwrok::DICTATE);
        button(u,root,kwrok::COMPOSER_VOICE,300,262,kwrok::VOICE_OPEN);
        button(u,root,110,365,262,kwrok::ACT_SEND_CHAT);
        button(u,root,111,420,262,kwrok::ACT_STOP_SESSION_BASE+7);
        button(u,root,112,470,262,kwrok::ACT_MULTITASK);
        button(u,root,113,250,6,kwrok::ACT_PLAN_MODE);
        button(u,root,114,250,100,kwrok::terminal_action(0,kwrok::ACT_TERM_CLOSE));
        kwrok::build_tab_hint(u,root,app,kwrok::active_theme(app.dark_mode));
        let _=u.measure_fonts(kwrok::live_book.ui_faces,14,kwrok::live_font_scale);
    },"mount hint fixture");
}
fn move(app:kwrok::AppState&,els:kgpui::Elements&,tree:kgpui::Tree&,id:i64,now:i64,blocked:bool=false) -> bool {
    let box=kwrok::element_rect(tree,id);
    let x=if id>0 { box.x+box.w/2 } else { 75.0 };
    let y=if id>0 { box.y+box.h/2 } else { 205.0 };
    if id>0 { check(box.w>0 && tree.hit_target(kgpui::Point {x,y})==id,"obscured button"); }
    kwrok::step_tab_hint(app,tree,x,y,now,blocked,id,els.element_action(tree,id))
}
fn main() {
    kwrok::init_editors();
    kwrok::load_system_fonts(kwrok::live_book);
    kwrok::live_font_scale=2;
    check(kwrok::live_book.ui_faces.len>0,"missing desktop fonts");
    var app=kwrok::AppState {..};
    app.viewport_w=512;
    app.viewport_h=360;
    app.zh_locale=true;
    app.active_worktree_id=3;
    app.tabs.push(kwrok::TabItem {id:55,group:0,worktree_id:3,title:app.put_txt("One"),session_id:7,..});
    app.sessions.push(kwrok::SessionInfo {id:7,worktree_id:3,..});
    app.composer_session=7;
    var tree=kgpui::Tree {..};
    var els=kgpui::Elements {..};
    var state=kgpui::State {..};
    let plus=kwrok::COMPOSER_PLUS;
    render(app,els,tree,state);
    check(!move(app,els,tree,plus,0) && !move(app,els,tree,plus,299),"premature hint");
    check(move(app,els,tree,plus,300) && app.tab_hint.composer.action==kwrok::ACT_COMPOSER_MENU,"300 ms dwell");
    check(move(app,els,tree,plus,345) && app.tab_hint.composer.opacity>0 && app.tab_hint.composer.opacity<1,"fade in");
    check(move(app,els,tree,plus,400) && app.tab_hint.composer.opacity==1,"finish entrance");
    check(!move(app,els,tree,plus,410),"idle tooltip redrew");
    render(app,els,tree,state);
    let tip=kwrok::element_rect(tree,kwrok::TAB_HINT_NODE);
    check(tip.w==0,"tooltip became interactive");
    let found=tree.ids.get(kwrok::TAB_HINT_NODE);
    guard found else { abort("missing rendered hint"); }
    let b=tree.nodes[found].bounds;
    check(b.x==8 && b.y+b.h==254 && b.h==32 && b.w<=300,"left viewport margin or 8px gap");
    check(kwrok::str_eq(kwrok::composer_hint_keys(app,kwrok::ACT_COMPOSER_MENU),"/"),"composer shortcut");
    check(!move(app,els,tree,0,420) && !move(app,els,tree,0,519) && app.tab_hint.composer.opacity==1,"100 ms close delay");
    check(move(app,els,tree,0,561) && app.tab_hint.composer.opacity>0 && app.tab_hint.composer.opacity<1,"fade out");
    check(move(app,els,tree,0,620) && app.tab_hint.composer.action==0,"retire after fade");
    check(move(app,els,tree,kwrok::MODEL_BUTTON,719) && app.tab_hint.composer.action==kwrok::ACT_TOGGLE_MODEL_MENU,"200 ms warm window");
    let _=move(app,els,tree,kwrok::MODEL_BUTTON,820);
    check(move(app,els,tree,kwrok::COMPOSER_MIC,830) && app.tab_hint.composer.action==kwrok::DICTATE &&
        app.tab_hint.composer.opacity==1,"adjacent button stalled");
    check(kwrok::str_eq(kwrok::composer_hint_keys(app,kwrok::DICTATE),"⌘⇧Space"),"dictation shortcut");
    check(move(app,els,tree,kwrok::COMPOSER_VOICE,840) && app.tab_hint.composer.action==kwrok::VOICE_OPEN,"voice chat");
    check(move(app,els,tree,110,850),"send");
    render(app,els,tree,state);
    let send=tree.ids.get(kwrok::TAB_HINT_NODE);
    guard send else { abort("missing send hint"); }
    let box=tree.nodes[send].bounds;
    check(box.y+box.h==256 && box.x+box.w/2==379,"send anchor and 6px offset");
    check(kwrok::str_eq(kwrok::composer_hint_keys(app,kwrok::ACT_SEND_CHAT),"Enter"),"enter shortcut");
    app.submit_with_mod=true;
    check(kwrok::str_eq(kwrok::composer_hint_keys(app,kwrok::ACT_SEND_CHAT),"⌘↵"),"alternate submit");
    check(move(app,els,tree,111,860) && app.tab_hint.composer.action==kwrok::ACT_STOP_CHAT,"per-session stop");
    check(move(app,els,tree,112,870) && app.tab_hint.composer.action==kwrok::ACT_MULTITASK,"multitask");
    app.dark_mode=false;
    app.zh_locale=false;
    render(app,els,tree,state);
    let right=tree.ids.get(kwrok::TAB_HINT_NODE);
    guard right else { abort("missing multi hint"); }
    let rect=tree.nodes[right].bounds;
    check(rect.x+rect.w==504 && rect.w<=300,"right viewport margin");
    check(move(app,els,tree,113,880),"plan");
    render(app,els,tree,state);
    let flipped=tree.ids.get(kwrok::TAB_HINT_NODE);
    guard flipped else { abort("missing flipped hint"); }
    check(tree.nodes[flipped].bounds.y==42,"flip below button near titlebar");
    kwrok::composer_menu.open=true;
    check(move(app,els,tree,113,882) && app.tab_hint.composer.action==0,"menu dismissal");
    kwrok::composer_menu.open=false;
    app.reduced_motion=true;
    check(!move(app,els,tree,plus,900) && move(app,els,tree,plus,1200) && app.tab_hint.composer.opacity==1,"reduced motion dwell");
    let _=move(app,els,tree,0,1205);
    let _=move(app,els,tree,0,1305);
    check(!move(app,els,tree,plus,1505) && !move(app,els,tree,plus,1804),"expired warm window");
    check(move(app,els,tree,plus,1805) && move(app,els,tree,plus,1810,true) && app.tab_hint.composer.action==0,"pointer capture");
    let tab=kwrok::TAB_NODE+55;
    let _=move(app,els,tree,tab,1900);
    let _=move(app,els,tree,tab,2279);
    check(app.tab_hint.shown<0,"tab dwell changed");
    check(move(app,els,tree,tab,2280) && app.tab_hint.shown==55 && app.tab_hint.composer.action==0,"tab hint missing");
    let _=move(app,els,tree,tab,2300,true);
    let _=move(app,els,tree,114,2400);
    check(move(app,els,tree,114,2780) && app.tab_hint.shell_action==kwrok::ACT_TERM_CLOSE,"terminal hint missing");
    let _=move(app,els,tree,114,2790,true);
    let _=move(app,els,tree,plus,2800);
    let _=move(app,els,tree,plus,3100);
    let _=move(app,els,tree,0,3150);
    let _=move(app,els,tree,kwrok::COMPOSER_MIC,4100);
    check(app.tab_hint.composer.action==0,"stale warm tooltip after frame stall");
    for zh in [true,false] {
        app.zh_locale=zh;
        for action in [kwrok::ACT_COMPOSER_MENU,kwrok::ACT_TOGGLE_MODEL_MENU,kwrok::DICTATE,kwrok::VOICE_OPEN,kwrok::ACT_PLAN_MODE,
            kwrok::ACT_MULTITASK,kwrok::ACT_TASK_REVIEW,kwrok::ACT_TASK_EXIT,kwrok::VOICE_SETTINGS,kwrok::VOICE_TRANSCRIPT,
            kwrok::VOICE_END,kwrok::DICTATE_KEEP,kwrok::DICTATE_DISCARD,kwrok::DICTATE_SEND,kwrok::ACT_STOP_CHAT,kwrok::ACT_SEND_CHAT] {
            app.tab_hint.composer=kwrok::ComposerHint {action:action,anchor:kgpui::Rect {212,150,28,28},opacity:1,..};
            render(app,els,tree,state);
            let tip_index=tree.ids.get(kwrok::TAB_HINT_NODE);
            guard tip_index else { abort("missing desktop tooltip"); }
            let card=tree.nodes[tip_index].bounds;
            check(card.w>24 && card.h==32 && card.w<=300,"invalid tooltip dimensions");
            var runs=0;
            for i in tree.nodes.len {
                if tree.nodes[i].parent!=tip_index { continue; }
                let run=tree.nodes[i].bounds;
                check(run.x>=card.x+8 && run.x+run.w<=card.x+card.w-8 && run.y>=card.y &&
                    run.y+run.h<=card.y+card.h,"desktop tooltip text clipping");
                runs++;
            }
            check(runs==(if kwrok::composer_hint_keys(app,action).len>0 { 2 } else { 1 }),"shortcut missing");
        }
    }
    check(!kwrok::talk.call && kwrok::voice_synth==0 && app.streams.len==0 && !kwrok::composer_menu.open,"hover executed action");
    write_stdout("PASS composer tooltip delays, shortcuts, fade, geometry, suppression and tab/terminal regression\n");
}
