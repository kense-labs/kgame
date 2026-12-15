namespace kwrok;
import kgpui;
import std;
import math;

let TREE_DIALOG_NODE:i64=9491;
let TREE_SUBMIT_NODE:i64=9492;
let TREE_CHOICE_NODE:i64=9493;

fn tree_selector(ui:kgpui::Elements&,parent:i64,th:Theme,title:const u8[:],value:const u8[:],
                 icon:i64,act:i64,ax:const u8[:],node_id:i64=0) {
    var el=kgpui::div(if node_id>0 { node_id } else { uid() }).flex_row().items_center().w_full().min_w(0).h(36).px(9).gap(9).rounded(8);
    if act>0 { el=el.hover(th.bg_hover).pressed(th.bg_active).on_click(act); }
    let _=ui.container(parent,el,ax) { u,row =>
        let _=el_icon(u,row,icon,15,th.ink_muted);
        let _=el_nowrap(u,row,title,FS_SMALL,th.ink_secondary);
        let _=u.child(row,kgpui::div(uid()).flex_1().min_w(0),"");
        let _=u.child(row,kgpui::div(uid()).min_w(0).max_w(318).text_color(th.ink_primary).font_weight(500).text_size(FS_SMALL).truncate(),value);
        if act>0 { let _=el_icon(u,row,ICON_CHEVRON_DOWN,12,th.ink_muted); }
    };
}

fn tree_picker_page(ui:kgpui::Elements&,card:i64,app:AppState&,th:Theme) {
    let zh=app.zh_locale;
    let mode=app.tree_choice;
    let title=match mode {
        Project => tr(zh,"选择项目","Choose project"),
        Agent => tr(zh,"选择智能体","Choose agent"),
        Base => tr(zh,"选择起点","Branch from"),
        Branch => tr(zh,"选择已有分支","Use existing branch"),
        Closed => "",
    };
    let ph=match mode {
        Project => tr(zh,"搜索项目名或路径","Search projects or paths"),
        Agent => tr(zh,"搜索服务商或模型","Search providers or models"),
        Base => tr(zh,"搜索分支或粘贴提交 SHA","Search branches or paste a commit SHA"),
        Branch => tr(zh,"搜索本地分支","Search local branches"),
        Closed => "",
    };
    let _=ui.container(card,kgpui::div(uid()).flex_row().items_center().gap(7).w_full().h(28)) { u,row =>
        let _=el_icon_btn(u,row,ICON_ARROW_LEFT,th,TREE_BACK,false,26,15,"Back to worktree");
        let _=el_label_grow(u,row,title,15,th.ink_primary,600);
        let _=el_pill_btn(u,row,"Esc",0,th,TREE_BACK,false,false,24,"Close choices");
    };
    let _=ui.container(card,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).h(38).px(9).rounded(9)
        .bg(th.bg_background).border_1().border_color(th.border_strong)) { u,row =>
        let _=el_icon(u,row,ICON_SEARCH,15,th.ink_muted);
        let _=u.child(row,kgpui::div(uid()).w(6).h(1),"");
        let _=u.container(row,kgpui::div(uid()).flex_1().min_w(0)) { v,field =>
            let _=el_editor_box(v,field,ED_SEARCH,app,th,ph,32,FS_BODY,rgba(0,0,0,0),false);
        };
        if ed_search.text.len>0 { let _=el_icon_btn(u,row,ICON_CLOSE,th,TREE_CLEAR,false,22,12,"Clear worktree search"); }
    };
    let cap=tree_choice_capacity(app);
    let start=tree_choice_start(app);
    let end=min(start+cap,app.pick_rows.len);
    // Keep the search field fixed during filtering without reserving eight
    // rows for a repository that only has a couple of branches.
    let possible=if mode==TreeChoice.Project { app.projects.len } else if mode==TreeChoice.Agent { app.tree_agent_count }
        else { app.create_ref_list.len+(if mode==TreeChoice.Base { 1 } else { 0 }) };
    let slots=clamp(max(possible,app.pick_rows.len),if mode==TreeChoice.Agent { 1 } else { 2 },cap);
    let _=ui.container(card,kgpui::div(TREE_CHOICE_NODE).flex_col().w_full().min_w(0).h(44*slots)) { u,rows =>
        if end==0 {
            let _=u.container(rows,kgpui::div(uid()).w_full().flex_1().items_center().justify_center()) { v,empty =>
                let message=if mode==TreeChoice.Agent && possible==0 { tr(zh,"暂无已配置的模型","No configured models") }
                    else { tr(zh,"没有匹配结果","No matches") };
                let _=el_nowrap(v,empty,message,FS_SMALL,th.ink_muted);
            };
        }
        for i in start..end {
            let r=app.pick_rows[i];
            let label=picker_text(app,r.label);
            let note=picker_text(app,r.detail);
            let current=if mode==TreeChoice.Agent { r.action==app.create_backend_id && model_configured(app,r.action) }
                else if mode==TreeChoice.Project { r.action==app.create_project_idx }
                else if mode==TreeChoice.Branch { str_eq(trim_slice(ed_create_name.text),label) }
                else if r.action<0 { if r.action== -1 { app.create_base.len==0 } else { str_eq(app.create_base,label) } }
                else {
                    let sp=app.create_ref_list[r.action];
                    str_eq(app.create_refs[sp.start..sp.start+sp.len],app.create_base)
                };
            let ax=if mode==TreeChoice.Agent { str("Agent: ",note) } else if mode==TreeChoice.Project { str("Repository: ",label) }
                else if mode==TreeChoice.Branch { str("Existing branch: ",label) } else { str("Start from: ",label) };
            let sel=i==app.palette_selected;
            let act=tree_item_action(app,i);
            let item=u.container(rows,kgpui::div(TREE_ITEM_NODE+act).flex_row().items_center().w_full().min_w(0).h(44).gap(10).px(10).rounded(8)
                .bg(if sel { th.bg_active } else { rgba(0,0,0,0) }).pressed(th.bg_active)
                .accessible(kgpui::Role.MenuItem).aria_selected(current).on_click(act),ax) { v,line =>
                let _=el_icon(v,line,r.icon,16,th.ink_secondary);
                choice_text(v,line,th,label,note,current);
            };
            if item>=0 && mode==TreeChoice.Agent { let _=u.aria_description(item,label); }
        }
    };
    let _=ui.container(card,kgpui::div(uid()).flex_row().w_full().items_center().gap(5).border_t_1().border_color(th.border_subtle).pt(8).h(38)) { u,row =>
        if mode==TreeChoice.Project {
            let _=el_pill_btn(u,row,tr(zh,"添加项目","Add project"),ICON_FOLDER_PLUS,th,ACT_OPEN_FOLDER,false,false,27,"Add Project Folder");
        } else if mode==TreeChoice.Agent {
            let _=el_pill_btn(u,row,tr(zh,"服务商设置","Provider settings"),ICON_SETTINGS,th,TREE_SETTINGS,false,false,27,"Agent Settings");
        } else {
            let _=el_nowrap(u,row,tr(zh,"仅使用本地引用","Local references only"),FS_SM,th.ink_muted);
        }
        let _=u.child(row,kgpui::div(uid()).flex_1().min_w(0),"");
        if app.pick_rows.len>cap {
            let _=el_icon_btn(u,row,ICON_ARROW_UP,th,if start>0 { TREE_PREV } else { 0 },false,24,13,"Previous worktree choices");
            let _=el_nowrap(u,row,str(1+start/cap," / ",(app.pick_rows.len+cap-1)/cap),FS_SM,th.ink_secondary);
            let _=el_icon_btn(u,row,ICON_ARROW_DOWN,th,if end<app.pick_rows.len { TREE_NEXT } else { 0 },false,24,13,"Next worktree choices");
        } else if end>0 { let _=el_nowrap(u,row,tr(zh,"↑ ↓ 选择    ↵ 确认","↑ ↓ Navigate    ↵ Select"),FS_SM,th.ink_muted); }
    };
}

fn tree_create_page(ui:kgpui::Elements&,card:i64,app:AppState&,th:Theme) {
    let zh=app.zh_locale;
    let source=app.create_from_tab;
    let cb=app.create_backend_id;
    let pi=app.create_project_idx;
    let project=if pi>=0 && pi<app.projects.len { app.txt(app.projects[pi].name) } else { tr(zh,"选择项目","Choose project") };
    let _=ui.container(card,kgpui::div(uid()).flex_row().items_center().w_full().gap(9).h(28)) { u,h =>
        let _=el_label_grow(u,h,tr(zh,"新建工作树","New worktree"),17,th.ink_primary,600);
        if app.github_account.signed_in {
            let _=el_icon(u,h,ICON_GITHUB,13,th.ready);
            let _=el_nowrap(u,h,str("@",app.txt(app.github_account.login)),FS_SM,th.ink_secondary,500);
        }
        let _=el_icon(u,h,ICON_LAPTOP,15,th.ink_muted);
        let _=el_nowrap(u,h,tr(zh,"这台 Mac","This Mac"),FS_SM,th.ink_muted);
        let _=el_icon_btn(u,h,ICON_CLOSE,th,ACT_CLOSE_MODALS,false,25,13,"Close Modal");
    };
    let seg=uid();
    let _=ui.container(card,kgpui::div(seg).flex_row().items_center().w_full().h(34).p(3).rounded(9)
        .bg(th.bg_background).border_1().border_color(th.border_subtle)) { u,tabs =>
        let icons=[ICON_SPARKLES,ICON_PR,ICON_BRANCH,ICON_EDIT];
        let labels=[tr(zh,"智能","Smart"),tr(zh,"本地 PR","Local PR"),tr(zh,"分支","Branch"),tr(zh,"名称","Name")];
        let ax=["Create From Smart","Create From Local PR","Create From Branch","Create From Name"];
        for i in 0..4 {
            let selected=create_from_slot_index(source)==i;
            let ink=if selected { th.ink_primary } else { th.ink_muted };
            let _=u.container(tabs,kgpui::div(uid()).flex_row().items_center().justify_center().gap(6).flex_1().h_full()
                .rounded(6).hover(th.bg_hover).pressed(th.bg_active).accessible(kgpui::Role.Tab).aria_selected(selected)
                .on_click(ACT_CREATE_FROM_BASE+i),ax[i]) { v,tab =>
                let _=el_icon(v,tab,icons[i],13,ink);
                let _=el_nowrap(v,tab,labels[i],FS_SMALL,ink,if selected { 500 } else { 400 });
            };
        }
    };
    paint_reg_segment_pill(seg,4,app.motion.cur_create_from_pos,6,th.bg_tab_active,th.border_subtle);
    let hint=match source {
        Smart => tr(zh,"输入任务描述或分支名","Describe the task or enter a branch"),
        GitHub => tr(zh,"输入本地 PR 编号，如 #42","Local PR number, e.g. #42"),
        Branch => tr(zh,"选择已有分支或输入新分支名","Choose a branch or enter a new one"),
        Name => tr(zh,"输入工作树目录名称","Enter a worktree folder name"),
    };
    var branch:u8[>..]=[];
    var path:u8[>..]=[];
    let problem=tree_preview(app,branch,path);
    let existing=source==CreateFromTab.Branch && tree_has_branch(app,branch);
    let _=ui.container(card,kgpui::div(uid()).flex_col().w_full().min_w(0).gap(6)) { u,col =>
        let _=u.container(col,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).h(40).px(6).rounded(9)
            .bg(th.bg_background).border_1().border_color(if app.active_editor_id==ED_CREATE_NAME { th.border_strong } else { th.border })) { v,row =>
            let _=v.container(row,kgpui::div(uid()).flex_1().min_w(0)) { w,slot =>
                let _=el_editor_box(w,slot,ED_CREATE_NAME,app,th,hint,32,FS_BODY,rgba(0,0,0,0),false);
            };
            if source==CreateFromTab.Branch { let _=el_icon_btn(v,row,ICON_CHEVRON_DOWN,th,TREE_BRANCH,false,28,14,"Browse local branches"); }
        };
        let _=u.container(col,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).h(18).px(3).gap(6)) { v,row =>
            if problem.len>0 {
                let _=el_label_grow(v,row,problem,FS_SM,th.amber);
            } else {
                let _=el_icon(v,row,ICON_BRANCH,12,th.ink_muted);
                let _=v.child(row,kgpui::div(uid()).max_w(210).min_w(0).text_size(FS_SM).text_color(th.ink_secondary).whitespace_nowrap().truncate(),branch);
                let _=el_nowrap(v,row,"·",FS_SM,th.ink_faint);
                let _=el_icon(v,row,ICON_FOLDER,12,th.ink_muted);
                let _=el_label_grow(v,row,path_basename(path),FS_SM,th.ink_muted);
            }
        };
    };
    let _=ui.container(card,kgpui::div(uid()).flex_col().w_full().min_w(0).p(3).rounded(12).bg(th.bg_surface).border_1().border_color(th.border_subtle)) { u,group =>
        tree_selector(u,group,th,tr(zh,"项目","Project"),project,ICON_FOLDER,ACT_CREATE_CYCLE_PROJ,"Select Project");
        let _=u.child(group,kgpui::div(uid()).w_full().h(1).bg(th.border_subtle));
        if source==CreateFromTab.GitHub {
            let id=tree_pr_id(trim_slice(ed_create_name.text));
            let value:u8[>..]=if id>0 { str("refs/pull/",id,"/head") } else { str("refs/pull/…/head") };
            tree_selector(u,group,th,tr(zh,"本地引用","Local ref"),value,ICON_PR,0,"Local PR reference");
        } else if existing {
            tree_selector(u,group,th,tr(zh,"检出现有分支","Check out branch"),branch,ICON_BRANCH,TREE_BRANCH,"Choose existing branch");
        } else {
            let ref=app.create_base[..];
            let base=if str_starts_with(ref,"refs/heads/") { ref[11..] } else if str_starts_with(ref,"refs/remotes/") { ref[13..] } else if ref.len>0 { ref } else { "HEAD" };
            tree_selector(u,group,th,tr(zh,"分支起点","Branch from"),base,ICON_BRANCH,TREE_BASE,"Branch from");
        }
        let _=u.child(group,kgpui::div(uid()).w_full().h(1).bg(th.border_subtle));
        let icon=if model_configured(app,cb) { provider_icon(backend_to_provider(cb)) } else { ICON_SPARKLES };
        tree_selector(u,group,th,tr(zh,"智能体","Agent"),tree_agent_label(app),icon,ACT_CREATE_CYCLE_AGENT,"Select Agent");
    };
    let t=app.motion.cur_tree_prompt;
    let _=ui.container(card,kgpui::div(uid()).flex_col().w_full().min_w(0).overflow_hidden().h(28+64*t)) { u,col =>
        let _=u.container(col,kgpui::div(uid()).flex_row().items_center().w_full().h(28).flex_shrink_0().gap(5).px(4).rounded(6)
            .hover(th.bg_hover).pressed(th.bg_active).on_click(ACT_CREATE_TOGGLE_ADV),"Toggle Advanced") { v,row =>
            let _=el_icon(v,row,if app.create_advanced_open { ICON_CHEVRON_DOWN } else { ICON_CHEVRON_RIGHT },13,th.ink_muted);
            let _=el_label_grow(v,row,tr(zh,"初始消息","Initial message"),FS_SMALL,th.ink_secondary,500);
            let prompt_hint=if app.create_advanced_open { tr(zh,"创建后自动发送","Send after creation") }
                else if trim_slice(ed_create_prompt.text).len>0 { tr(zh,"创建后保留为草稿","Keep as draft after creation") }
                else { tr(zh,"可选","Optional") };
            let _=el_nowrap(v,row,prompt_hint,FS_SM,th.ink_muted);
        };
        if app.create_advanced_open || t>0.02 {
            var field_wrap=kgpui::div(uid()).w_full().pt(5).flex_shrink_0().opacity(t);
            field_wrap.paint_only=!app.create_advanced_open;
            let _=u.container(col,field_wrap) { v,field =>
                let _=el_editor_box(v,field,ED_CREATE_PROMPT,app,th,tr(zh,"给智能体的任务说明","Describe the task for the agent"),58,FS_BODY,th.bg_background);
            };
        }
    };
    let _=ui.container(card,kgpui::div(uid()).flex_row().items_center().w_full().h(42).pt(8).gap(8)
        .border_t_1().border_color(th.border_subtle)) { u,row =>
        let _=el_switch(u,row,app.create_more,th,ACT_CREATE_TOGGLE_MORE,"Create more",app.motion.sw_create_more);
        let _=u.child(row,kgpui::div(uid()).text_size(FS_SMALL).text_color(th.ink_secondary).on_click(ACT_CREATE_TOGGLE_MORE),tr(zh,"继续创建","Create more"),"Toggle create more");
        let _=u.child(row,kgpui::div(uid()).flex_1().min_w(0),"");
        let send=app.create_advanced_open && trim_slice(ed_create_prompt.text).len>0;
        let label=if send { tr(zh,"创建并发送","Create and send") } else { tr(zh,"创建工作树","Create worktree") };
        let button=el_maybe_click(kgpui::div(TREE_SUBMIT_NODE).flex_row().items_center().justify_center().gap(8).h(32).px(13).rounded(9)
            .bg(th.accent_bg).hover(th.accent_hover).pressed(th.accent_pressed),if problem.len==0 { ACT_CREATE_SUBMIT } else { 0 });
        let _=u.container(row,button,"Submit Create Worktree") { v,b =>
            let _=el_nowrap(v,b,label,FS_SMALL,th.accent_fg,500);
            let _=el_nowrap(v,b,"⌘↵",FS_XS,th.accent_fg.with_alpha(0.65),500);
        };
    };
}

fn tree_remove_page(ui:kgpui::Elements&,card:i64,app:AppState&,th:Theme) {
    let wi=find_worktree_idx(app,app.remove_target);
    if wi<0 { return; }
    let zh=app.zh_locale;
    let wt=app.worktrees[wi];
    let _=el_text(ui,card,tr(zh,"移除工作树？","Remove worktree?"),17,th.ink_primary,600);
    let _=ui.container(card,kgpui::div(uid()).flex_col().w_full().min_w(0).p(12).gap(5).rounded(9).bg(th.bg_background)) { u,box =>
        let _=el_text(u,box,app.txt(wt.branch),FS_BODY,th.ink_primary,500);
        let _=el_text(u,box,app.txt(wt.path),FS_SM,th.ink_muted,400,false);
    };
    let _=el_text(ui,card,tr(zh,"将删除此工作目录并关闭其中的终端。Git 分支和对话记录会保留。","Deletes this folder and closes its terminals. The Git branch and chat history are kept."),FS_SMALL,th.ink_secondary,400,false);
    let _=ui.container(card,kgpui::div(uid()).flex_row().w_full().items_center().gap(9)) { u,row =>
        let _=u.child(row,kgpui::div(uid()).flex_1(),"");
        let _=el_pill_btn(u,row,tr(zh,"取消","Cancel"),0,th,TREE_CANCEL_REMOVE,false,false,30,"Cancel removal");
        let _=el_pill_btn(u,row,tr(zh,"移除工作树","Remove worktree"),ICON_TRASH,th,TREE_CONFIRM_REMOVE,false,false,30,"Confirm removal",0,true);
    };
}

fn build_create_worktree_modal(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let live_removing=app.remove_target>=0;
    let open=app.create_modal_open || live_removing;
    if live_removing { app.last_removing=true; }
    else if app.create_modal_open { app.last_removing=false; }
    let p=app.motion.cur_create_modal;
    if p<0.03 { return; }
    if app.project_draft.active && !live_removing && !app.last_removing { build_project_dialog(ui,parent,app,th); return; }
    let removing=if open { live_removing } else { app.last_removing };
    let chooser=tree_choice_open(app);
    if !open && chooser && shared_search_busy(app) { return; }
    if !open && removing && find_worktree_idx(app,app.remove_target)<0 { return; }
    let t=app.motion.cur_tree_picker;
    let fade=if chooser { t } else { 1-t };
    var scrim_el=kgpui::div(uid()).absolute().top(0).left(0).size_full().flex_col().items_center()
        .justify_center().pt((1-p)*14).bg(th.scrim).opacity(p);
    scrim_el.paint_only=!open;
    let _=ui.container(parent,scrim_el) { u,scrim =>
        var dismiss=kgpui::div(uid()).absolute().top(0).left(0).size_full().on_click(ACT_CLOSE_MODALS);
        dismiss.cursor=kgpui::CursorStyle.Arrow;
        let _=u.child(scrim,dismiss,"","Dismiss Worktree Dialog");
        let width=min(app.viewport_w-32.0,if removing { 420.0 } else { 494.0 });
        let el=el_safe_shadow(kgpui::div(TREE_DIALOG_NODE).flex_col().w(width).p(18).gap(12).rounded(16).overflow_hidden()
            .bg(th.dialog_surface).border_1().border_color(th.border_strong), width, min(500.0, app.viewport_h), 18.0, 32.0, -8.0, 0.28).opacity(0.74+0.26*fade)
            .centered_scale(if app.reduced_motion { 1.0 } else { 0.97 + 0.03 * p }).track_pointer().accessible(kgpui::Role.Dialog);
        let _=u.container(scrim,el,if removing { "Remove Worktree Dialog" } else { "Create Worktree Dialog" }) { v,card =>
            if removing { tree_remove_page(v,card,app,th); }
            else if chooser { tree_picker_page(v,card,app,th); }
            else { tree_create_page(v,card,app,th); }
        };
    };
}
