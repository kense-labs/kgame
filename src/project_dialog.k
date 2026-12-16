namespace kgame;
import std;
import os;
import kgpui;
import gfx;
import math;

// A project is a named Kar conversation with an ordered set of folders.
// Creation must never reach the worktree form, its git commands or setup hook.
let PROJECT_NEW:i64=160000000;
let PROJECT_WORKSPACE:i64=160000001;
let PROJECT_MULTI:i64=160000002;
let PROJECT_EMPTY:i64=160000003;
let PROJECT_ADD:i64=160000004;
let PROJECT_CLOSE:i64=160000005;
let PROJECT_SUBMIT:i64=160000006;
let PROJECT_RETRY:i64=160000007;
let PROJECT_CLEAR:i64=160000008;
let PROJECT_CHOICE:i64=160010000;
let PROJECT_MEMBER:i64=161000000;
let PROJECT_FOLD:i64=162000000;
let PROJECT_DIALOG_NODE:i64=163000000;
let PROJECT_MENU_NODE:i64=163000001;
let PROJECT_SCROLL:i64=163000002;
let PROJECT_ROW_NODE:i64=163010000;

struct ProjectOption { name:Span, path:Span }
struct ProjectDraft {
    active:bool=false,
    choosing:bool=false,
    multi:bool=false,
    pending:i64= -1,
    cursor:i64= -1,
    reveal:bool=false,
    revision:i64= -1,
    expanded:i64= -1,
}

fn project_dialog_open(app:AppState&) -> bool { app.create_modal_open && app.project_draft.active }

fn project_selected(app:AppState&,option:i64) -> i64 {
    for i in app.project_chosen.len { if app.project_chosen[i]==option { return i; } }
    -1
}

fn project_local(app:AppState&,dir:const u8[:]) -> i64 {
    if dir.len==0 || !is_dir(dir) || str_contains_ci(dir,"\n") { return -1; }
    for i in app.project_options.len {
        let opt=app.project_options[i];
        if opt.path.len>0 && same_directory(app.txt(opt.path),dir) { return i; }
    }
    var label:u8[>..]=[];
    // Derive only the owner/name from the local origin. Never render a URL
    // containing credentials, nor run git in every directory on each frame.
    let cfg=str(dir,"/.git/config");
    var raw:u8[>..]=[];
    if stat_kind(cfg,false)==1 && stat_size(cfg,false)<=65536 && read_file(cfg,raw) {
        var origin=false;
        var start=0;
        for j in 0..raw.len+1 {
            if j<raw.len && raw[j]!='\n' { continue; }
            let line=trim_slice(raw[start..j]);
            start=j+1;
            if line.len==0 { continue; }
            if line[0]=='[' { origin=str_eq(line,"[remote \"origin\"]"); continue; }
            if !origin || !str_starts_with(line,"url") { continue; }
            let rhs=trim_slice(line[3..]);
            if rhs.len>0 && rhs[0]=='=' && forge_parse_github_remote(rhs[1..],label) { break; }
        }
    }
    if label.len==0 { label.append(path_basename(dir)); }
    let path=app.put_txt(dir);
    for i in app.project_options.len {
        let opt=app.project_options[i];
        if opt.path.len==0 && app.txt(opt.name)==label { app.project_options[i].path=path; return i; }
    }
    app.project_options.push(ProjectOption {app.put_txt(label),path});
    app.project_options.len-1
}

fn project_filter(app:AppState&,refresh:bool=false) {
    let q=trim_slice(ed_search.text);
    // Repository options are append-only during this picker session. Keep
    // the same option used by PROJECT_CHOICE, not its filtered row number.
    let keep=refresh && app.project_draft.revision==ed_search.revision;
    let row=app.project_draft.cursor;
    let selected=if keep && row>=0 && row<app.project_rows_visible.len { app.project_rows_visible[row] } else { -1 };
    app.project_draft.cursor= -1;
    app.project_rows_visible.clear();
    for i in app.project_options.len {
        let opt=app.project_options[i];
        if q.len==0 || str_contains_ci(app.txt(opt.name),q) || str_contains_ci(app.txt(opt.path),q) {
            if i==selected { app.project_draft.cursor=app.project_rows_visible.len; }
            app.project_rows_visible.push(i);
        }
    }
    app.project_draft.revision=ed_search.revision;
    // A pointer-scrolled list has no keyboard selection to reveal. Refresh
    // its rows without sending the viewport back to the first result.
    if !keep || app.project_draft.cursor>=0 { app.project_draft.reveal=true; }
}

fn project_workspace(app:AppState&,open:bool,now:i64) {
    app.project_draft.choosing=open;
    app.active_editor_id=if open { ED_SEARCH } else { ED_CREATE_NAME };
    app.text_drag.id=ED_NONE;
    editor_set(ED_SEARCH,"");
    if !open {
        if project_github.busy { project_github_cancel(); }
        return;
    }
    if app.project_options.len==0 {
        for p in app.projects {
            let path=str(app.txt(p.path));
            let _=project_local(app,path);
        }
        for sp in app.project_members {
            let path=str(app.txt(sp));
            let _=project_local(app,path);
        }
    }
    project_filter(app);
    if app.github_account.signed_in && !project_github.ready && !project_github.busy {
        project_github_load(app,now);
    }
}

fn project_finish(app:AppState&,created:bool,now:i64) {
    project_github_cancel();
    app.project_draft.choosing=false;
    app.project_draft.pending= -1;
    app.create_modal_open=false;
    app.text_drag.id=ED_NONE;
    editor_set(ED_CREATE_NAME,"");
    editor_set(ED_SEARCH,"");
    if !created { restore_workspace_focus(app,now); }
}

fn project_commit(app:AppState&,now:i64) -> bool {
    let zh=app.zh_locale;
    var name=str(trim_slice(ed_create_name.text));
    if name.len==0 { name.append(tr(zh,"新建项目","New Project")); }
    if !chat_title_valid(name) {
        show_toast(app,tr(zh,"请使用较短的单行项目名称","Use a shorter, single-line project name"),true,now);
        return true;
    }
    if project_store_duplicate(app,app.project_sets,name,"") {
        show_toast(app,tr(zh,"此项目名称已存在","This project name is already in use"),true,now);
        return true;
    }
    var paths:Span[>..<]=[];
    for i in app.project_chosen {
        let opt=app.project_options[i];
        if opt.path.len==0 {
            let slug=str(app.txt(opt.name));
            if !project_github_clone(app,slug,now) {
                show_toast(app,tr(zh,"无法下载仓库，请检查 GitHub 登录和网络","Check your GitHub sign-in and connection"),true,now);
                return true;
            }
            app.project_draft.pending=i;
            app.active_editor_id=ED_NONE;
            return true;
        }
        paths.push(opt.path);
    }
    if create_project_set(app,name,paths,now) { project_finish(app,true,now); }
    true
}

fn poll_project_dialog(app:AppState&,now:i64) -> bool {
    if !project_dialog_open(app) { return false; }
    if !project_github_poll(app,now) { return false; }
    if !project_github.ready && !project_github.busy && !project_github.failed && !project_github.cloning {
        // Account changed during a request. Do not retain even the names of
        // private repositories from the previous account.
        app.project_options.clear();
        app.project_chosen.clear();
        app.project_rows_visible.clear();
        app.project_draft.pending= -1;
        if app.project_draft.choosing { project_workspace(app,true,now); }
        else { app.active_editor_id=ED_CREATE_NAME; }
        return true;
    }
    let pending=app.project_draft.pending;
    if pending>=0 {
        if project_github.cloning { return true; }
        app.project_draft.pending= -1;
        app.active_editor_id=ED_CREATE_NAME;
        if project_github.cloned.len==0 {
            show_toast(app,tr(app.zh_locale,"仓库下载失败，请检查访问权限和网络","Could not clone the repository. Check access and connection."),true,now);
            return true;
        }
        app.project_options[pending].path=project_github.cloned;
        return project_commit(app,now);
    }
    if project_github.ready { project_merge_github(app); }
    true
}

fn project_merge_github(app:AppState&) {
    let n=app.project_options.len;
    for slug in project_github.repos {
        var found=false;
        for opt in app.project_options {
            if opt.name.len==slug.len && str_contains_ci(app.txt(opt.name),app.txt(slug)) { found=true; break; }
        }
        if !found { app.project_options.push(ProjectOption {slug,arena_empty()}); }
    }
    if n!=app.project_options.len && app.project_draft.choosing { project_filter(app,true); }
}

fn project_choose(app:AppState&,option:i64,now:i64) -> bool {
    if option<0 || option>=app.project_options.len { return false; }
    let at=project_selected(app,option);
    if !app.project_draft.multi {
        app.project_chosen.clear();
        app.project_chosen.push(option);
        project_workspace(app,false,now);
    } else if at<0 {
        if app.project_chosen.len>=PROJECT_MEMBER_LIMIT {
            show_toast(app,tr(app.zh_locale,"最多选择 64 个仓库","Choose up to 64 repositories"),true,now);
        } else { app.project_chosen.push(option); }
    } else {
        for j in at..app.project_chosen.len-1 { app.project_chosen[j]=app.project_chosen[j+1]; }
        let _=app.project_chosen.pop();
    }
    true
}

fn project_dialog_action(app:AppState&,act:i64,now:i64) -> bool {
    if act==PROJECT_CLOSE || (act==ACT_CLOSE_MODALS && !app.project_draft.choosing) {
        project_finish(app,false,now);
        return true;
    }
    if app.project_draft.pending>=0 { return false; }
    if act==PROJECT_WORKSPACE || (act==ACT_CLOSE_MODALS && app.project_draft.choosing) {
        project_workspace(app,!app.project_draft.choosing,now);
        return true;
    }
    if !app.project_draft.choosing {
        if act==ACT_FOCUS_ED_BASE+ED_CREATE_NAME { app.active_editor_id=ED_CREATE_NAME; return true; }
        if act==PROJECT_SUBMIT && !ed_create_name.composing { return project_commit(app,now); }
        return false;
    }
    if act==ACT_FOCUS_ED_BASE+ED_SEARCH { app.active_editor_id=ED_SEARCH; return true; }
    if act==PROJECT_CLEAR { editor_set(ED_SEARCH,""); project_filter(app); return true; }
    if act==PROJECT_RETRY && app.github_account.signed_in && !project_github.busy {
        project_github_load(app,now);
        return true;
    }
    if act==PROJECT_EMPTY {
        app.project_chosen.clear();
        project_workspace(app,false,now);
        return true;
    }
    if act==PROJECT_MULTI {
        app.project_draft.multi=!app.project_draft.multi;
        while !app.project_draft.multi && app.project_chosen.len>1 { let _=app.project_chosen.pop(); }
        return true;
    }
    if act==PROJECT_ADD {
        var folder:u8[>..]=[];
        if !macos_open_folder_panel(folder) { return true; }
        let id=project_local(app,folder);
        if id<0 { show_toast(app,tr(app.zh_locale,"目录不可用","Folder unavailable"),true,now); return true; }
        editor_set(ED_SEARCH,"");
        project_filter(app);
        if !app.project_draft.multi || project_selected(app,id)<0 { return project_choose(app,id,now); }
        return true;
    }
    if act>=PROJECT_CHOICE && act<PROJECT_MEMBER {
        for i in app.project_rows_visible {
            if act==PROJECT_CHOICE+i { return project_choose(app,i,now); }
        }
    }
    false
}

fn project_sidebar_action(app:AppState&,act:i64,now:i64) -> bool {
    if app.create_modal_open || app.palette_open || app.top_view==TopView.Settings || app.file_view.open { return false; }
    if act==PROJECT_NEW {
        if protect_review_draft(app,now) { return true; }
        cancel_tab_drag(app);
        close_popovers(app);
        let expanded=app.project_draft.expanded;
        app.project_options.clear();
        app.project_chosen.clear();
        app.project_rows_visible.clear();
        app.project_draft=ProjectDraft {active:true,expanded:expanded,..};
        app.create_modal_open=true;
        app.create_advanced_open=false;
        app.tree_choice=TreeChoice.Closed;
        app.pty_focused=false;
        app.text_drag.id=ED_NONE;
        app.active_editor_id=ED_CREATE_NAME;
        editor_set(ED_CREATE_NAME,"");
        return true;
    }
    if act>=PROJECT_FOLD {
        let index=act-PROJECT_FOLD;
        if index>=app.project_sets.len { return false; }
        app.project_draft.expanded=if app.project_draft.expanded==index { -1 } else { index };
        return true;
    }
    if act<PROJECT_MEMBER { return false; }
    let index=(act-PROJECT_MEMBER)/64;
    let member=(act-PROJECT_MEMBER)%64;
    if index>=app.project_sets.len || member>=app.project_sets[index].count { return false; }
    return open_project_member(app,index,member,now);
}

fn project_reveal(app:AppState&,tree:kgpui::Tree&) {
    if !project_dialog_open(app) || !app.project_draft.choosing || !app.project_draft.reveal { return; }
    let scroll=kgpui::scroll_handle(PROJECT_SCROLL);
    app.project_draft.reveal=false;
    let i=app.project_draft.cursor;
    if i<0 || i>=app.project_rows_visible.len { let _=scroll.scroll_to_top(tree); return; }
    let row=element_rect(tree,PROJECT_ROW_NODE+app.project_rows_visible[i]);
    let box=scroll.bounds(tree);
    let dy=if row.y<box.y { row.y-box.y } else { max(0.0,row.y+row.h-box.y-box.h) };
    if dy!=0 { let _=scroll.set_offset(tree,kgpui::Point {0,scroll.offset(tree).y-dy}); }
}

fn project_events(app:AppState&,tree:kgpui::Tree&,events:const gfx::Event[:],now:i64) -> bool {
    for e in events {
        let choosing=app.project_draft.choosing;
        let composing=if choosing { ed_search.composing } else { ed_create_name.composing };
        let down=e.kind==gfx::EVENT_KEY && e.down && !composing;
        let sc=e.scancode;
        if down && sc==gfx::scancode("Escape") { return project_dialog_action(app,ACT_CLOSE_MODALS,now); }
        if app.project_draft.pending>=0 { continue; }
        if e.kind==gfx::EVENT_MOUSE_BUTTON && e.button==gfx::MOUSE_LEFT && e.down {
            let count=max(1,e.clicks);
            let extend=(e.mods & gfx::MOD_SHIFT)!=0;
            if choosing { let _=text_pointer(app,tree,ED_SEARCH,ed_search,tl_search,e.x,e.y,count,extend); }
            else { let _=text_pointer(app,tree,ED_CREATE_NAME,ed_create_name,tl_create_name,e.x,e.y,count,extend); }
        }
        if e.kind==gfx::EVENT_MOUSE_MOTION && app.text_drag.id!=ED_NONE { let _=drag_text(app,tree,e.x,e.y); }
        if (e.kind==gfx::EVENT_MOUSE_BUTTON && !e.down) || e.kind==gfx::EVENT_FOCUS_LOST { app.text_drag.id=ED_NONE; }
        if choosing && (e.kind==gfx::EVENT_MOUSE_MOTION || e.kind==gfx::EVENT_MOUSE_WHEEL) {
            app.project_draft.cursor= -1;
            if e.kind==gfx::EVENT_MOUSE_WHEEL { app.project_draft.reveal=false; }
        }
        if down && sc==gfx::scancode("Tab") { return project_dialog_action(app,PROJECT_WORKSPACE,now); }
        if choosing && down && (sc==gfx::scancode("Up") || sc==gfx::scancode("Down")) {
            let n=app.project_rows_visible.len;
            let prev=app.project_draft.cursor;
            if n>0 {
                app.project_draft.cursor=if sc==gfx::scancode("Up") { if prev<=0 { n-1 } else { prev-1 } } else { (prev+1)%n };
                app.project_draft.reveal=true;
            }
            continue;
        }
        if down && !e.repeat && (sc==gfx::scancode("Return") || sc==gfx::scancode("KP Enter")) {
            if !choosing { return project_dialog_action(app,PROJECT_SUBMIT,now); }
            let i=max(0,app.project_draft.cursor);
            if i<app.project_rows_visible.len { return project_choose(app,app.project_rows_visible[i],now); }
            continue;
        }
        if e.kind==gfx::EVENT_KEY || e.kind==gfx::EVENT_TEXT || e.kind==gfx::EVENT_FOCUS_LOST {
            let _=editor_edit_events(if choosing { ED_SEARCH } else { ED_CREATE_NAME },[e]);
            if choosing && app.project_draft.revision!=ed_search.revision { project_filter(app); }
        }
    }
    events.len>0
}
