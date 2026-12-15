namespace project_dialog_fixture;
import kwrok;
import kgpui;
import std;
import math;

fn require(ok:bool,msg:const u8[:]) { if !ok { abort(msg); } }

fn layout(app:kwrok::AppState&,width:f32,height:f32) {
    var els=kgpui::Elements {..};
    var tree=kgpui::Tree {..};
    var state=kgpui::State {..};
    app.viewport_w=width;
    app.viewport_h=height;
    app.motion.cur_create_modal=1;
    kwrok::reset_frame_uids();
    kwrok::paint_clear();
    require(els.render_elements(tree,state,kgpui::Rect {0,0,width,height}) { u =>
        let root=u.child(-1,kgpui::div(1).size_full());
        kwrok::build_create_worktree_modal(u,root,app,kwrok::dark_theme());
    },"project dialog mount");
    let box=kwrok::element_rect(tree,kwrok::PROJECT_DIALOG_NODE);
    let menu=kwrok::element_rect(tree,kwrok::PROJECT_MENU_NODE);
    let submit=kwrok::element_rect(tree,kwrok::PROJECT_SUBMIT);
    require(box.w==min(480.0,width-24) && box.h==307 && abs(box.x*2+box.w-width)<=1 &&
        abs(box.y*2+box.h-height)<=1,"centred 480x307 project dialog");
    require(submit.w==77 && submit.h==28,"project submit bounds");
    require(menu.w==min(330.0,width-16) && menu.h==368 && menu.x>=7 && menu.y>=7 &&
        menu.x+menu.w<=width-7 && menu.y+menu.h<=height-7,"workspace flyout fits");
    for action in [kwrok::PROJECT_MULTI,kwrok::PROJECT_EMPTY,kwrok::PROJECT_ADD] {
        let b=kwrok::element_rect(tree,action);
        require(b.h==32 && b.y>=menu.y && b.y+b.h<=menu.y+menu.h,"workspace row size");
        let target=tree.hit_target(kgpui::Point {b.x+b.w/2,b.y+b.h/2});
        require(els.element_action(tree,target)==action,"picker row hit target");
    }
    let under=tree.hit_target(kgpui::Point {submit.x+6,submit.y+6});
    require(els.element_action(tree,under)!=kwrok::PROJECT_SUBMIT,"no click through picker to create");
}

fn test_project_dialog() {
    kwrok::init_editors();
    defer kwrok::init_editors();
    var app=kwrok::AppState {..};
    app.zh_locale=true;
    require(kwrok::handle_action(app,kwrok::PROJECT_NEW,1) && kwrok::project_dialog_open(app),"new project entry");
    kwrok::editor_set(kwrok::ED_CREATE_NAME,"工作组");
    require(kwrok::handle_action(app,kwrok::PROJECT_WORKSPACE,2) && app.project_draft.choosing,"workspace selector");
    for i in 0..9 { app.project_options.push(kwrok::ProjectOption {app.put_txt(str("Demo/folder-",i)),app.put_txt(str("/fixture/",i))}); }
    kwrok::project_filter(app);
    layout(app,1810,1258);
    layout(app,840,640);
    layout(app,320,480);
    require(!kwrok::handle_action(app,kwrok::ACT_CREATE_SUBMIT,3) &&
        !kwrok::handle_action(app,kwrok::PROJECT_SUBMIT,3),"reject covered project and worktree actions");
    require(kwrok::handle_action(app,kwrok::PROJECT_MULTI,4) && kwrok::handle_action(app,kwrok::PROJECT_CHOICE+4,5) &&
        kwrok::handle_action(app,kwrok::PROJECT_CHOICE+2,6) && app.project_chosen.len==2 && app.project_chosen[0]==4,"ordered multiselect");
    kwrok::editor_set(kwrok::ED_SEARCH,"DEMO/folder-2");
    kwrok::project_filter(app);
    require(app.project_rows_visible.len==1 && !kwrok::handle_action(app,kwrok::PROJECT_CHOICE+4,7) &&
        kwrok::handle_action(app,kwrok::PROJECT_CHOICE+2,8) && app.project_chosen.len==1,"ignore stale filtered actions");
    require(kwrok::handle_action(app,kwrok::ACT_CLOSE_MODALS,9) && !app.project_draft.choosing &&
        app.create_modal_open && kwrok::ed_create_name.text=="工作组","Escape restores project name");
    require(kwrok::handle_action(app,kwrok::PROJECT_WORKSPACE,10) && kwrok::handle_action(app,kwrok::PROJECT_EMPTY,11) &&
        app.project_chosen.len==0 && !app.project_draft.choosing,"empty workspace");
    require(kwrok::handle_action(app,kwrok::PROJECT_CLOSE,12) && !app.create_modal_open &&
        app.project_sets.len==0 && app.worktrees.len==0 && !kwrok::handle_action(app,kwrok::PROJECT_SUBMIT,13),"cancel without side effects");
    require(kwrok::handle_action(app,kwrok::ACT_OPEN_CREATE_MODAL,14) && !kwrok::project_dialog_open(app) &&
        app.create_modal_open,"worktree entry remains distinct");
    let _=kwrok::handle_action(app,kwrok::ACT_CLOSE_MODALS,15);
    kwrok::out_line("PASS project dialog, repository search, multi-select, keyboard dismissal and modal geometry");
}
