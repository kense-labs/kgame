namespace project_dialog_fixture;
import kgame;
import kgpui;
import std;
import math;

fn require(ok:bool,msg:const u8[:]) { if !ok { abort(msg); } }

fn layout(app:kgame::AppState&,width:f32,height:f32) {
    var els=kgpui::Elements {..};
    var tree=kgpui::Tree {..};
    var state=kgpui::State {..};
    app.viewport_w=width;
    app.viewport_h=height;
    app.motion.cur_create_modal=1;
    kgame::reset_frame_uids();
    kgame::paint_clear();
    require(els.render_elements(tree,state,kgpui::Rect {0,0,width,height}) { u =>
        let root=u.child(-1,kgpui::div(1).size_full());
        kgame::build_create_worktree_modal(u,root,app,kgame::dark_theme());
    },"project dialog mount");
    let box=kgame::element_rect(tree,kgame::PROJECT_DIALOG_NODE);
    let menu=kgame::element_rect(tree,kgame::PROJECT_MENU_NODE);
    let submit=kgame::element_rect(tree,kgame::PROJECT_SUBMIT);
    require(box.w==min(480.0,width-24) && box.h==307 && abs(box.x*2+box.w-width)<=1 &&
        abs(box.y*2+box.h-height)<=1,"centred 480x307 project dialog");
    require(submit.w==77 && submit.h==28,"project submit bounds");
    require(menu.w==min(330.0,width-16) && menu.h==368 && menu.x>=7 && menu.y>=7 &&
        menu.x+menu.w<=width-7 && menu.y+menu.h<=height-7,"workspace flyout fits");
    for action in [kgame::PROJECT_MULTI,kgame::PROJECT_EMPTY,kgame::PROJECT_ADD] {
        let b=kgame::element_rect(tree,action);
        require(b.h==32 && b.y>=menu.y && b.y+b.h<=menu.y+menu.h,"workspace row size");
        let target=tree.hit_target(kgpui::Point {b.x+b.w/2,b.y+b.h/2});
        require(els.element_action(tree,target)==action,"picker row hit target");
    }
    let under=tree.hit_target(kgpui::Point {submit.x+6,submit.y+6});
    require(els.element_action(tree,under)!=kgame::PROJECT_SUBMIT,"no click through picker to create");
}

fn test_project_dialog() {
    kgame::init_editors();
    defer kgame::init_editors();
    var app=kgame::AppState {..};
    app.zh_locale=true;
    require(kgame::handle_action(app,kgame::PROJECT_NEW,1) && kgame::project_dialog_open(app),"new project entry");
    kgame::editor_set(kgame::ED_CREATE_NAME,"工作组");
    require(kgame::handle_action(app,kgame::PROJECT_WORKSPACE,2) && app.project_draft.choosing,"workspace selector");
    for i in 0..9 { app.project_options.push(kgame::ProjectOption {app.put_txt(str("Demo/folder-",i)),app.put_txt(str("/fixture/",i))}); }
    kgame::project_filter(app);
    layout(app,1810,1258);
    layout(app,840,640);
    layout(app,320,480);
    require(!kgame::handle_action(app,kgame::ACT_CREATE_SUBMIT,3) &&
        !kgame::handle_action(app,kgame::PROJECT_SUBMIT,3),"reject covered project and worktree actions");
    require(kgame::handle_action(app,kgame::PROJECT_MULTI,4) && kgame::handle_action(app,kgame::PROJECT_CHOICE+4,5) &&
        kgame::handle_action(app,kgame::PROJECT_CHOICE+2,6) && app.project_chosen.len==2 && app.project_chosen[0]==4,"ordered multiselect");
    kgame::editor_set(kgame::ED_SEARCH,"DEMO/folder-2");
    kgame::project_filter(app);
    require(app.project_rows_visible.len==1 && !kgame::handle_action(app,kgame::PROJECT_CHOICE+4,7) &&
        kgame::handle_action(app,kgame::PROJECT_CHOICE+2,8) && app.project_chosen.len==1,"ignore stale filtered actions");
    require(kgame::handle_action(app,kgame::ACT_CLOSE_MODALS,9) && !app.project_draft.choosing &&
        app.create_modal_open && kgame::ed_create_name.text=="工作组","Escape restores project name");
    require(kgame::handle_action(app,kgame::PROJECT_WORKSPACE,10) && kgame::handle_action(app,kgame::PROJECT_EMPTY,11) &&
        app.project_chosen.len==0 && !app.project_draft.choosing,"empty workspace");
    require(kgame::handle_action(app,kgame::PROJECT_CLOSE,12) && !app.create_modal_open &&
        app.project_sets.len==0 && app.worktrees.len==0 && !kgame::handle_action(app,kgame::PROJECT_SUBMIT,13),"cancel without side effects");
    require(kgame::handle_action(app,kgame::ACT_OPEN_CREATE_MODAL,14) && !kgame::project_dialog_open(app) &&
        app.create_modal_open,"worktree entry remains distinct");
    let _=kgame::handle_action(app,kgame::ACT_CLOSE_MODALS,15);
    kgame::out_line("PASS project dialog, repository search, multi-select, keyboard dismissal and modal geometry");
}
