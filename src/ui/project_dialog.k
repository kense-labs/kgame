namespace kwrok;
import kgpui;
import std;
import math;

fn sidebar_project_sets(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let si=find_session_idx(app,chat_session_for_group(app,app.focused_group));
    for i in app.project_sets.len {
        let p=app.project_sets[i];
        let name=app.txt(p.name);
        let expanded=app.project_draft.expanded==i;
        let selected=si>=0 && app.top_view==TopView.Workspace && app.txt(app.sessions[si].kar_chat_id)==app.txt(p.chat);
        let action=PROJECT_MEMBER+i*64;
        let _=ui.container(parent,kgpui::div(uid()).flex_row().w_full().min_w(0).items_center().flex_shrink_0()) { u,row =>
            let _=u.container(row,sidebar_row(action,th,selected).flex_1().on_click(action),str("Open project: ",name)) { v,b =>
                sidebar_icon(v,b,ICON_PROJECT_BOX,th.ink_muted,16);
                let _=el_label_grow(v,b,name,14,if selected { th.ink_primary } else { th.ink_secondary },418);
            };
            if p.count>1 {
                let _=el_icon_btn(u,row,if expanded { ICON_CHEVRON_DOWN } else { ICON_CHEVRON_RIGHT },th,PROJECT_FOLD+i,false,24,13,str("Project folders: ",name),PROJECT_FOLD+i);
            }
        };
        if !expanded { continue; }
        for j in p.count {
            let path=app.txt(app.project_members[p.first+j]);
            let active=path==active_worktree_dir(app);
            let _=ui.container(parent,sidebar_row(PROJECT_MEMBER+640000+i*64+j,th,active).pl(24)
                .on_click(action+j),str("Project folder: ",path_basename(path))) { u,row =>
                sidebar_icon(u,row,ICON_FOLDER,th.ink_muted,14);
                let _=el_label_grow(u,row,path_basename(path),14,th.ink_secondary,418);
                let _=u.aria_description(row,path);
            };
        }
    }
}

fn project_workspace_label(app:AppState&) -> u8[>..] {
    let n=app.project_chosen.len;
    let zh=app.zh_locale;
    if n==0 { return str(tr(zh,"空","Empty")); }
    if n>1 { return str(n,tr(zh," 个仓库"," repositories")); }
    str(app.txt(app.project_options[app.project_chosen[0]].name))
}

fn project_option_row(ui:kgpui::Elements&,parent:i64,th:Theme,icon:i64,label:const u8[:],ax:const u8[:],
                      act:i64,id:i64,selected:bool=false,focused:bool=false,keyboard:bool=false) {
    var el=kgpui::div(id).flex_row().w_full().h(32).min_w(0).items_center().gap(9).px(8).flex_shrink_0()
        .rounded(8).pressed(th.bg_active_hover).on_click(act);
    if focused { el=el.bg(th.bg_active); }
    else if !keyboard { el=el.hover(th.bg_hover); }
    let _=ui.container(parent,el,ax) { u,row =>
        let _=el_icon(u,row,icon,16,th.ink_muted);
        let _=el_label_grow(u,row,label,14,th.ink_primary,418);
        if selected { let _=el_icon(u,row,ICON_CHECK,14,th.ink_secondary); }
    };
}

fn project_workspace_menu(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,anchor:kgpui::Rect) {
    let zh=app.zh_locale;
    if app.project_draft.revision!=ed_search.revision { project_filter(app); }
    let count=app.project_rows_visible.len;
    let retry=project_github.failed && app.github_account.signed_in;
    let note=retry || project_github.busy || project_github.truncated;
    let natural=208.0+min(5,max(1,count)+(if note { 1 } else { 0 }))*32;
    let w=min(330.0,app.viewport_w-16);
    let h=min(natural,app.viewport_h-16);
    let x=clamp(anchor.x,8.0,app.viewport_w-w-8);
    let y=clamp(anchor.y+anchor.h+2,8.0,app.viewport_h-h-8);
    let menu=kgpui::div(PROJECT_MENU_NODE).absolute().left(x).top(y).flex_col().w(w).h(h)
        .rounded(14).bg(th.popover).border_1().border_color(if th.dark { c_rgb(0x393939) } else { th.border })
        .track_pointer().overflow_hidden().accessible(kgpui::Role.Menu);
    let _=ui.container(parent,menu,"Project workspace picker") { u,box =>
        picker_shadow(u,box,th);
        let _=u.container(box,kgpui::div(uid()).flex_row().items_center().w_full().h(45).px(13).gap(7)
            .border_b_1().border_color(th.border_subtle).flex_shrink_0()) { v,row =>
            let _=el_icon(v,row,ICON_SEARCH,16,th.ink_muted);
            let _=v.container(row,kgpui::div(uid()).flex_1().min_w(0).overflow_hidden()) { a,slot =>
                let hint=if app.github_account.signed_in { tr(zh,"搜索本地和远程仓库…","Search local and remote repositories…") }
                    else { tr(zh,"搜索仓库…","Search repositories…") };
                let _=el_editor_box(a,slot,ED_SEARCH,app,th,hint,32,14,rgba(0,0,0,0),false);
            };
            if ed_search.text.len>0 { let _=el_icon_btn(v,row,ICON_CLOSE,th,PROJECT_CLEAR,false,22,12,"Clear repository search"); }
        };
        let _=u.container(box,kgpui::div(uid()).flex_col().w_full().h(45).px(5).py(6).flex_shrink_0()) { v,line =>
            let on=app.project_draft.multi;
            let _=v.container(line,kgpui::div(PROJECT_MULTI).w_full().h(32).flex_row().items_center().gap(9).px(8)
                .rounded(8).hover(th.bg_hover).pressed(th.bg_active).accessible(kgpui::Role.Switch,if on { 1 } else { 0 })
                .on_click(PROJECT_MULTI),"Select multiple repositories") { a,row =>
                let _=el_icon(a,row,ICON_PROJECT_FOLDERS,16,th.ink_muted);
                let _=el_label_grow(a,row,tr(zh,"多选","Select multiple"),14,th.ink_primary,418);
                let _=a.container(row,kgpui::div(uid()).w(26).h(16).rounded_full().bg(if on { th.cta_blue } else { th.bg_active })) { b,track =>
                    let _=b.child(track,kgpui::div(uid()).absolute().top(2).left(if on { 12 } else { 2 }).w(12).h(12).rounded_full().bg(c_rgb(0xffffff)));
                };
            };
            let _=v.child(line,kgpui::div(uid()).absolute().left(8).right(8).bottom(0).h(1).bg(th.border_subtle));
        };
        let _=u.container(box,kgpui::div(uid()).flex_row().h(34).pt(6).px(13).items_center().w_full().flex_shrink_0()) { v,row =>
            let _=el_label_grow(v,row,tr(zh,"仓库","Repositories"),13,th.ink_muted,418);
        };
        let _=u.container(box,kgpui::div(PROJECT_SCROLL).w_full().flex_col().min_h(0).flex_1().px(5).pb(6)
            .track_scroll(kgpui::scroll_handle(PROJECT_SCROLL)).overflow_hidden()) { v,list =>
            for j in app.project_rows_visible.len {
                let i=app.project_rows_visible[j];
                let opt=app.project_options[i];
                let name=app.txt(opt.name);
                project_option_row(v,list,th,ICON_FOLDER,name,str("Workspace repository: ",name),PROJECT_CHOICE+i,PROJECT_ROW_NODE+i,
                    project_selected(app,i)>=0,j==app.project_draft.cursor,app.project_draft.cursor>=0);
            }
            if retry {
                project_option_row(v,list,th,ICON_REFRESH,tr(zh,"重新加载 GitHub 仓库","Retry loading GitHub repositories"),"Retry GitHub repositories",PROJECT_RETRY,PROJECT_RETRY);
            } else if count==0 || note {
                let hint=if project_github.busy { tr(zh,"正在加载 GitHub 仓库…","Loading GitHub repositories…") }
                    else if project_github.truncated { tr(zh,"仅列出最近的仓库","Only recent repositories are listed") }
                    else { tr(zh,"没有匹配的仓库","No matching repositories") };
                let _=v.container(list,kgpui::div(uid()).flex_row().items_center().w_full().h(32).px(8).flex_shrink_0()) { a,row =>
                    let _=el_label_grow(a,row,hint,13,th.ink_muted,400);
                };
            }
        };
        let _=u.container(box,kgpui::div(uid()).w_full().h(76).flex_col().px(5).pt(6).flex_shrink_0()
            .border_t_1().border_color(th.border_subtle)) { v,foot =>
            project_option_row(v,foot,th,ICON_PLUS,tr(zh,"空工作区","Empty workspace"),"Empty workspace",PROJECT_EMPTY,PROJECT_EMPTY);
            project_option_row(v,foot,th,ICON_PLUS,tr(zh,"添加仓库","Add repository"),"Add repository",PROJECT_ADD,PROJECT_ADD);
        };
    };
}

// The name grows about the centre of the dialog until the editor needs
// horizontal scrolling. Use the same font run as the editor, including IME.
fn project_text_width(text:const u8[:],size:f32) -> f32 {
    var lay=kgpui::LabelLayout {..};
    if live_book.ui_faces.len>0 && lay.layout_weighted(live_book.ui_faces,text,size,0,-1,kgpui::Direction.Ltr) { return lay.width; }
    size*4
}

fn project_name_field(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let hint=tr(app.zh_locale,"新建项目","New Project");
    let text=if ed_create_name.text.len==0 { hint } else { ed_create_name.text[..] };
    let w=if ed_create_name.composing { width-48 } else { min(width-48,project_text_width(text,20)+21) };
    let id=9200+ED_CREATE_NAME;
    var el=kgpui::div(id).absolute().top(137.5).left((width-w)/2+0.5).w(w).h(28).overflow_hidden()
        .accessible(kgpui::Role.TextField).track_focus().on_click(ACT_FOCUS_ED_BASE+ED_CREATE_NAME);
    el.cursor=kgpui::CursorStyle.IBeam;
    let idx=ui.child(parent,el,"","Project name");
    let _=ui.aria_value(idx,ed_create_name.text);
    let _=ui.aria_description(idx,hint);
    paint_reg_editor(id,ED_CREATE_NAME,20,28,th.ink_primary,search_hint_ink(th),hint,app.active_editor_id==ED_CREATE_NAME);
}

fn build_project_dialog(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let zh=app.zh_locale;
    let p=app.motion.cur_create_modal;
    let w=min(480.0,app.viewport_w-24);
    let x=(app.viewport_w-w)/2;
    let y=(app.viewport_h-307)/2+(if app.reduced_motion { 0.0 } else { (1-p)*6 });
    let choosing=app.project_draft.choosing;
    let pending=app.project_draft.pending>=0;
    let workspace=project_workspace_label(app);
    let button_w=min(w-125,project_text_width(workspace,14)+26);
    let anchor=kgpui::Rect {x+w-16-button_w,y+190,button_w,30};
    var overlay=kgpui::div(uid()).absolute().left(0).top(0).size_full().opacity(p).bg(c_rgba(0,0.40));
    overlay.paint_only=!app.create_modal_open;
    let _=ui.container(parent,overlay) { u,scrim =>
        var dismiss=kgpui::div(uid()).absolute().top(0).left(0).size_full().on_click(ACT_CLOSE_MODALS);
        dismiss.cursor=kgpui::CursorStyle.Arrow;
        let _=u.child(scrim,dismiss,"","Dismiss project dialog");
        let card=kgpui::div(PROJECT_DIALOG_NODE).absolute().left(x).top(y).w(w).h(307).flex_col().rounded(12)
            .bg(th.dialog_surface).border_1().border_color(if th.dark { c_rgb(0x393939) } else { th.border })
            .centered_scale(if app.reduced_motion { 1.0 } else { 0.98+0.02*p })
            .track_pointer().overflow_hidden().accessible(kgpui::Role.Dialog);
        let _=u.container(scrim,card,"Create Project Dialog") { v,dialog =>
            picker_shadow(v,dialog,th);
            let _=v.container(dialog,kgpui::div(uid()).absolute().left(16).top(13).right(8).h(28).flex_row().items_center()) { a,row =>
                let _=el_label_grow(a,row,tr(zh,"创建项目","Create project"),15,th.ink_primary,540);
                let _=el_icon_btn(a,row,ICON_CLOSE,th,PROJECT_CLOSE,false,28,18,"Close project dialog");
            };
            let _=v.child(dialog,kgpui::div(uid()).absolute().left(16).top(42).right(16).text_left().whitespace_normal()
                .text_size(14).line_height(20).text_color(th.ink_secondary).font_weight(418),
                tr(zh,"创建一个专注的聊天，让智能体在其中协调工作","Create a focused chat for agents to coordinate their work"));
            let _=v.container(dialog,kgpui::div(uid()).absolute().left(w/2-16).top(86).w(32).h(32).items_center().justify_center()) { a,slot =>
                let _=el_icon(a,slot,ICON_PROJECT_BOX,32,if th.dark { c_rgb(0x8d8d8d) } else { th.ink_muted });
            };
            project_name_field(v,dialog,app,th,w);
            let _=v.container(dialog,kgpui::div(uid()).absolute().left(16).right(15).top(191).h(30).flex_row().items_center()) { a,row =>
                let _=el_label_grow(a,row,tr(zh,"工作区","Workspace"),14,th.ink_primary,418);
                let _=a.container(row,kgpui::div(PROJECT_WORKSPACE).w(button_w).h(30).flex_row().items_center().pl(6).pr(5).gap(3)
                    .rounded(8).hover(th.bg_hover).pressed(th.bg_active).on_click(PROJECT_WORKSPACE),"Project workspace") { b,btn =>
                    let _=b.aria_value(btn,workspace);
                    let _=el_label_grow(b,btn,workspace,14,th.ink_primary,460);
                    let _=el_icon(b,btn,ICON_CHEVRON_DOWN,12,th.ink_secondary);
                };
            };
            let _=v.container(dialog,kgpui::div(uid()).absolute().left(0).right(0).top(246).h(61).flex_row().items_center().pr(16.5)
                .border_t_1().border_color(th.border_subtle)) { a,foot =>
                let _=a.child(foot,kgpui::div(uid()).flex_1());
                let btn=kgpui::div(PROJECT_SUBMIT).flex_row().items_center().justify_center().w(if zh { 77 } else { 116 })
                    .h(28).rounded(8).bg(th.accent_bg).hover(th.accent_hover).pressed(th.accent_pressed);
                let _=a.container(foot,el_maybe_click(btn,if pending { 0 } else { PROJECT_SUBMIT }),"Create project") { b,submit =>
                    let _=el_nowrap(b,submit,if pending { tr(zh,"下载中…","Cloning…") } else { tr(zh,"创建项目","Create project") },14,th.accent_fg,500);
                };
            };
        };
        if choosing {
            var shield=kgpui::div(uid()).absolute().top(0).left(0).size_full().on_click(ACT_CLOSE_MODALS);
            shield.cursor=kgpui::CursorStyle.Arrow;
            let _=u.child(scrim,shield,"","Dismiss workspace picker");
            project_workspace_menu(u,scrim,app,th,anchor);
        }
    };
}
