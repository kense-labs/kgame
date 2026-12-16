namespace kgame;
import std;
import os;
import math;
import gfx;
import kgpui;

// The chooser and the command palette cannot be open at the same time. Share
// the search field and ranked rows, never the name or initial prompt.
enum TreeChoice { Closed, Project, Agent, Base, Branch }
let TREE_BASE:i64=900;
let TREE_BRANCH:i64=901;
let TREE_BACK:i64=902;
let TREE_CLEAR:i64=903;
let TREE_PREV:i64=904;
let TREE_NEXT:i64=905;
let TREE_SETTINGS:i64=906;
let TREE_ROW:i64=910;
let TREE_CANCEL_REMOVE:i64=925;
let TREE_CONFIRM_REMOVE:i64=926;
let TREE_ITEM_NODE:i64=72000000;

fn tree_choice_open(app:AppState&) -> bool {
    app.create_modal_open && app.tree_choice!=TreeChoice.Closed
}

fn tree_field_visible(app:AppState&,id:i64) -> bool {
    if app.file_view.open || term_menu.key!=0 { return false; }
    if jump_active(app) { return id==ED_SEARCH; }
    if grok_pop_open() { return workspace_field(grok_pop.kind) && id==ED_SEARCH; }
    if mention_menu.open { return id==ED_COMPOSER; }
    if composer_menu.open { return id==ED_SEARCH; }
    if talk.settings { return false; }
    if web_more_open(app) { return false; }
    if id==ED_STUDIO {
        return app.top_view==TopView.Crew && app.crew_studio && app.studio_edit.slot>=0 && !app.studio_edit.review && !app.studio_edit.models && app.studio_menu<0 &&
            !app.palette_open && !app.create_modal_open && !app.github_login_open && app.remove_target<0 &&
            !app.permission_menu_open && !app.model_menu_open;
    }
    if web_responsive_field(id) {
        let i=current_web(app);
        return i>=0 && !app.palette_open && !app.create_modal_open && app.web_tabs[i].responsive.active &&
            !app.web_tabs[i].design.active && app.web_tabs[i].responsive.menu==0;
    }
    if id==ED_TERM_FIND {
        return !app.palette_open && !app.create_modal_open && app.top_view==TopView.Workspace &&
            term_find_key!=0 && term_find_key==active_terminal_key(app) && terminal_find_open(term_find_key);
    }
    if id==ED_COMPOSER && (talk_input_locked() || task_review_open(app,app.composer_session)) { return false; }
    if id==ED_SETTINGS_MODEL {
        return app.top_view==TopView.Settings && app.settings_section==SettingsSection.Providers &&
            !settings_location.menu && settings_location.models.popup==0 && !app.create_modal_open && !app.palette_open;
    }
    if id==ED_FLOW_FILTER {
        return app.top_view==TopView.Automations && !app.flow.editing && app.flows.len>0 && !app.create_modal_open && !app.palette_open;
    }
    if id>=ED_FLOW_NAME && id<=ED_FLOW_TIME {
        return app.top_view==TopView.Automations && app.flow.editing && app.flow.deleting<0 && app.flow.menu==0 && !app.create_modal_open &&
            !app.palette_open && (!app.flow.history || id==ED_FLOW_NAME) &&
            (id!=ED_FLOW_TIME || app.flow.schedule_open) && (id!=ED_FLOW_PROMPT || app.flow.draft.kind==FLOW_AGENT);
    }
    if id==ED_CUSTOMIZE_RULES {
        return app.top_view==TopView.Customize && app.customize_tab==4 && !app.create_modal_open && !app.palette_open;
    }
    if !app.create_modal_open { return id!=ED_CREATE_NAME && id!=ED_CREATE_PROMPT; }
    if project_dialog_open(app) { return app.project_draft.pending<0 && id==(if app.project_draft.choosing { ED_SEARCH } else { ED_CREATE_NAME }); }
    if tree_choice_open(app) { return id==ED_SEARCH; }
    id==ED_CREATE_NAME || (id==ED_CREATE_PROMPT && app.create_advanced_open)
}

fn tree_repo_ok(app:AppState&) -> bool {
    let i=app.create_project_idx;
    i>=0 && i<app.projects.len && app.projects[i].is_git
}

fn tree_load_refs(app:AppState&) {
    app.create_refs.clear();
    app.create_ref_list.clear();
    if !tree_repo_ok(app) { return; }
    let root=app.txt(app.projects[app.create_project_idx].path);
    var err:u8[>..]=[];
    if run_cmd_sync(["/usr/bin/git","for-each-ref","--sort=-committerdate","--format=%(refname)","refs/heads","refs/remotes"],
        root,app.create_refs,err,2000)!=0 { app.create_refs.clear(); return; }
    var start=0;
    for i in 0..app.create_refs.len+1 {
        if i<app.create_refs.len && app.create_refs[i]!='\n' { continue; }
        let line=app.create_refs[start..i];
        if line.len>0 && kgpui::valid_utf8(line) { app.create_ref_list.push(Span {start,i-start}); }
        start=i+1;
    }
}

fn tree_has_branch(app:AppState&,name:const u8[:]) -> bool {
    for sp in app.create_ref_list {
        let ref=app.create_refs[sp.start..sp.start+sp.len];
        if str_starts_with(ref,"refs/heads/") && str_eq(ref[11..],name) { return true; }
    }
    false
}

fn tree_commit_id(q:const u8[:]) -> bool {
    if q.len<7 || q.len>64 { return false; }
    for c in q {
        if !(c>='0' && c<='9') && !(c>='a' && c<='f') && !(c>='A' && c<='F') { return false; }
    }
    true
}

fn tree_pr_id(name:const u8[:]) -> i64 {
    let number=if name.len>0 && name[0]=='#' { name[1..] } else { name };
    let id=if number.len<=10 { parse_i64_prefix(number) } else { 0 };
    if id<=0 || !str_eq(number,str(id)) { return 0; }
    id
}

// Preview and creation share the exact branch and folder naming rules.
fn tree_names(source:CreateFromTab,name:const u8[:],prompt:const u8[:],serial:i64,
              slug:u8[>..]&,branch:u8[>..]&) {
    if source==CreateFromTab.GitHub {
        let id=tree_pr_id(name);
        if id>0 { format(slug,"pr-",id); format(branch,"review/pr-",id); }
    } else if source==CreateFromTab.Branch {
        branch.append(name);
        slug.append(name);
    } else {
        if name.len>0 { sanitize_branch_slug(name,slug); }
        else if prompt.len>0 { sanitize_branch_slug(prompt,slug); }
        else { format(slug,"task-",serial); }
        if source==CreateFromTab.Name {
            for i in slug.len { if slug[i]=='/' { slug[i]='-'; } }
        }
        if !str_contains_ci(slug,"/") { branch.append("feat/"); }
        branch.append(slug);
    }
}

fn tree_destination(root:const u8[:],slug:const u8[:]) -> u8[>..] {
    var path=str(path_dirname(root),"/.kwrok-worktrees/",path_basename(root),"-");
    for c in slug { path.push(if c=='/' { '-' } else { c }); }
    path
}

fn tree_name_problem(zh:bool,source:CreateFromTab,branch:const u8[:]) -> const u8[:] {
    if source==CreateFromTab.GitHub && branch.len==0 { return tr(zh,"请输入本地 PR 编号，如 #42","Enter a local PR number, e.g. #42"); }
    if branch.len==0 { return tr(zh,"请选择或输入分支名","Choose or type a branch name"); }
    let err=tr(zh,"分支名无效，请检查空格和特殊字符","Invalid branch name. Check spaces and punctuation.");
    if branch.len>160 || branch[0]=='-' || branch[0]=='@' || branch[0]=='/' || branch[0]=='.' ||
       branch[branch.len-1]=='/' || branch[branch.len-1]=='.' || str_eq(branch,"HEAD") ||
       str_contains_ci(branch,"..") || str_contains_ci(branch,"//") || str_contains_ci(branch,"/.") || str_contains_ci(branch,"@{") { return err; }
    for c in branch {
        if c<=32 || c==127 || c=='~' || c=='^' || c==':' || c=='?' || c=='*' || c=='[' || c=='\\' { return err; }
    }
    ""
}

fn tree_preview(app:AppState&,branch:u8[>..]&,path:u8[>..]&) -> const u8[:] {
    let zh=app.zh_locale;
    if !tree_repo_ok(app) { return tr(zh,"请选择 Git 仓库","Choose a Git repository"); }
    let name=trim_slice(ed_create_name.text);
    let prompt=if app.create_advanced_open { trim_slice(ed_create_prompt.text) } else { "" };
    var slug:u8[>..]=[];
    tree_names(app.create_from_tab,name,prompt,app.next_id,slug,branch);
    let issue=tree_name_problem(zh,app.create_from_tab,branch);
    if issue.len>0 { return issue; }
    let proj=app.projects[app.create_project_idx];
    path.append(tree_destination(app.txt(proj.path),slug));
    for w in app.worktrees {
        if w.project_id!=proj.id { continue; }
        if str_eq(app.txt(w.branch),branch) { return tr(zh,"分支已在其他工作树中使用","Branch is already checked out"); }
        if str_eq(app.txt(w.path),path) { return tr(zh,"工作树目录已存在，请换个名称","Folder already in use. Choose another name."); }
    }
    if app.create_from_tab!=CreateFromTab.Branch && tree_has_branch(app,branch) {
        return tr(zh,"分支已存在，可在「分支」中直接选择","Branch already exists. Choose it under Branch.");
    }
    if prompt.len>0 && !model_configured(app,app.create_backend_id) {
        return tr(zh,"发送初始消息前，请选择已配置的智能体","Choose a configured agent to send the initial message.");
    }
    ""
}

// The same provider can acquire a different model while the picker is open.
// Invalidate the rows on either a readiness change or an ID change.
fn tree_agent_revision(app:AppState&) -> u64 {
    var revision:u64=0;
    for b in 0..BACKEND_COUNT {
        if model_configured(app,b) { revision=hash_mix(revision ^ hash(b) ^ hash(configured_model(app,b))); }
    }
    revision
}

fn tree_agent_label(app:AppState&) -> u8[>..] {
    let b=app.create_backend_id;
    if !model_configured(app,b) { return str(tr(app.zh_locale,"选择智能体","Choose agent")); }
    str(model_label(app,b,configured_model(app,b)),"  ·  ",backend_name(b))
}

// Collapsing the optional prompt opts out of sending. Keep it in the new
// worktree's chat, including when the form stays open for another creation.
fn tree_keep_draft(app:AppState&,wt:i64) {
    if trim_slice(ed_create_prompt.text).len==0 { return; }
    for i in app.sessions.len {
        if app.sessions[i].worktree_id!=wt { continue; }
        app.sessions[i].draft=app.put_txt(ed_create_prompt.text);
        app.sessions[i].cursor=ed_create_prompt.selection;
        if app.sessions[i].id==app.composer_session { editor_set(ED_COMPOSER,app.txt(app.sessions[i].draft)); }
        return;
    }
}

fn tree_choice_capacity(app:AppState&) -> i64 {
    clamp(((app.viewport_h-215.0)/44.0) as! i64,2,8)
}
fn tree_choice_start(app:AppState&) -> i64 {
    let cap=tree_choice_capacity(app);
    (app.palette_selected/cap)*cap
}
fn tree_item_action(app:AppState&,index:i64) -> i64 {
    if app.tree_choice==TreeChoice.Agent { return app.tree_agent_base+app.pick_rows[index].action; }
    TREE_ROW+index-tree_choice_start(app)
}
fn tree_refresh_rows(app:AppState&) {
    if !tree_choice_open(app) { return; }
    let revision:u64=if app.tree_choice==TreeChoice.Agent { tree_agent_revision(app) } else { 0 };
    if app.pick_revision==ed_search.revision && app.tree_agent_revision==revision { return; }
    app.tree_agent_revision=revision;
    app.tree_agent_count=0;
    app.pick_rows.clear();
    app.pick_bytes.clear();
    app.palette_selected=0;
    app.pick_revision=ed_search.revision;
    let zh=app.zh_locale;
    let q=trim_slice(ed_search.text);
    if app.tree_choice==TreeChoice.Project {
        for i in app.projects.len {
            let p=app.projects[i];
            offer_pick(app,q,app.txt(p.name),app.txt(p.path),ICON_FOLDER,i,if i==app.create_project_idx { 8 } else { 0 });
        }
    } else if app.tree_choice==TreeChoice.Agent {
        app.tree_agent_base+=BACKEND_COUNT;
        if app.tree_agent_base+BACKEND_COUNT>ACT_CREATE_BACKEND_END { app.tree_agent_base=ACT_CREATE_BACKEND_BASE; }
        for b in 0..BACKEND_COUNT {
            if !model_configured(app,b) { continue; }
            app.tree_agent_count++;
            let id=configured_model(app,b);
            let label=model_label(app,b,id);
            let score=pick_score(q,label,str(backend_name(b)," ",id));
            if score<0 { continue; }
            offer_pick(app,"",label,backend_name(b),provider_icon(backend_to_provider(b)),b,
                score+(if app.create_backend_id==b { 8 } else { 0 }));
        }
    } else {
        let base=app.tree_choice==TreeChoice.Base;
        if base {
            offer_pick(app,q,"HEAD",tr(zh,"项目当前提交","Current project commit"),ICON_BRANCH,-1,8);
            if tree_commit_id(q) { offer_pick(app,q,q,tr(zh,"使用此提交","Use this commit"),ICON_DIFF,-2,10); }
        }
        for i in app.create_ref_list.len {
            let sp=app.create_ref_list[i];
            let ref=app.create_refs[sp.start..sp.start+sp.len];
            let local=str_starts_with(ref,"refs/heads/");
            if !local && !base { continue; }
            let name=if local { ref[11..] } else { ref[13..] };
            let hint=if local { tr(zh,"本地分支","Local branch") } else { tr(zh,"远程跟踪分支 · 本地缓存","Remote tracking · cached") };
            offer_pick(app,q,name,hint,ICON_BRANCH,i,if local { 3 } else { 0 });
        }
    }
    rank_picks(app);
}

fn tree_close_choice(app:AppState&) {
    app.tree_choice=TreeChoice.Closed;
    app.active_editor_id=if app.create_advanced_open && app.create_return_field==ED_CREATE_PROMPT { ED_CREATE_PROMPT } else { ED_CREATE_NAME };
    app.text_drag.id=ED_NONE;
    app.pick_rows.clear();
    app.pick_bytes.clear();
    editor_set(ED_SEARCH,"");
}

fn tree_open_choice(app:AppState&,mode:TreeChoice) {
    app.create_return_field=app.active_editor_id;
    app.tree_choice=mode;
    app.active_editor_id=ED_SEARCH;
    app.text_drag.id=ED_NONE;
    app.tree_pointer=kgpui::Point {-1,-1};
    app.pick_revision= -1;
    if mode==TreeChoice.Branch || mode==TreeChoice.Base { tree_load_refs(app); }
    editor_set(ED_SEARCH,"");
    tree_refresh_rows(app);
}

fn tree_choose(app:AppState&,index:i64) -> bool {
    if !tree_choice_open(app) || ed_search.composing || app.pick_revision!=ed_search.revision ||
       index<0 || index>=app.pick_rows.len { return false; }
    let row=app.pick_rows[index];
    let action=row.action;
    if app.tree_choice==TreeChoice.Project {
        if action<0 || action>=app.projects.len { return false; }
        if action!=app.create_project_idx { app.create_base.clear(); }
        app.create_project_idx=action;
        tree_load_refs(app);
    } else if app.tree_choice==TreeChoice.Agent {
        if !model_configured(app,action) || app.tree_agent_revision!=tree_agent_revision(app) { return false; }
        app.create_backend_id=action;
    } else if app.tree_choice==TreeChoice.Branch {
        editor_set(ED_CREATE_NAME,picker_text(app,row.label));
        app.create_return_field=ED_CREATE_NAME;
    } else {
        app.create_base.clear();
        if action== -2 { app.create_base.append(picker_text(app,row.label)); }
        if action>=0 {
            let sp=app.create_ref_list[action];
            app.create_base.append(app.create_refs[sp.start..sp.start+sp.len]);
        }
    }
    tree_close_choice(app);
    true
}

fn tree_choice_action(app:AppState&,act:i64) -> bool {
    if act==TREE_BACK || act==ACT_CLOSE_MODALS { tree_close_choice(app); return true; }
    if act==TREE_CLEAR { editor_set(ED_SEARCH,""); tree_refresh_rows(app); return true; }
    if act==ACT_FOCUS_ED_BASE+ED_SEARCH { return true; }
    if act==TREE_PREV || act==TREE_NEXT {
        let cap=tree_choice_capacity(app);
        app.palette_selected=clamp(app.palette_selected+(if act==TREE_NEXT { cap } else { -cap }),0,max(0,app.pick_rows.len-1));
        return true;
    }
    // A delayed click belongs to a specific provider and list revision.
    let start=tree_choice_start(app);
    for i in start..min(start+tree_choice_capacity(app),app.pick_rows.len) {
        if act==tree_item_action(app,i) { return tree_choose(app,i); }
    }
    false
}

fn tree_dialog_events(app:AppState&,tree:kgpui::Tree&,events:const gfx::Event[:],now:i64) -> bool {
    for e in events {
        let choosing=tree_choice_open(app);
        let id=app.active_editor_id;
        if e.kind==gfx::EVENT_MOUSE_BUTTON && e.button==gfx::MOUSE_LEFT && e.down {
            let count=max(1,e.clicks);
            let extend=(e.mods & gfx::MOD_SHIFT)!=0;
            if choosing {
                let _=text_pointer(app,tree,ED_SEARCH,ed_search,tl_search,e.x,e.y,count,extend);
            } else if text_pointer(app,tree,ED_CREATE_NAME,ed_create_name,tl_create_name,e.x,e.y,count,extend) {
                app.active_editor_id=ED_CREATE_NAME;
            } else if app.create_advanced_open && text_pointer(app,tree,ED_CREATE_PROMPT,ed_create_prompt,tl_create_prompt,e.x,e.y,count,extend) {
                app.active_editor_id=ED_CREATE_PROMPT;
            }
        }
        if e.kind==gfx::EVENT_MOUSE_MOTION {
            if app.text_drag.id!=ED_NONE { let _=drag_text(app,tree,e.x,e.y); }
            else if choosing && (e.x!=app.tree_pointer.x || e.y!=app.tree_pointer.y) {
                app.tree_pointer=kgpui::Point {e.x,e.y};
                let start=tree_choice_start(app);
                for i in start..min(start+tree_choice_capacity(app),app.pick_rows.len) {
                    if hit_element_bounds(tree,TREE_ITEM_NODE+tree_item_action(app,i),e.x,e.y) { app.palette_selected=i; break; }
                }
            }
        }
        if e.kind==gfx::EVENT_MOUSE_BUTTON && !e.down { app.text_drag.id=ED_NONE; }
        if e.kind==gfx::EVENT_FOCUS_LOST { app.text_drag.id=ED_NONE; }
        let composing=if choosing { ed_search.composing } else { ed_create_name.composing || ed_create_prompt.composing };
        let down=e.kind==gfx::EVENT_KEY && e.down && !composing;
        let sc=e.scancode;
        if down && sc==gfx::scancode("Escape") { return handle_action(app,ACT_CLOSE_MODALS,now); }
        if down && sc==gfx::scancode("Tab") && !choosing {
            if app.create_advanced_open { app.active_editor_id=if id==ED_CREATE_NAME { ED_CREATE_PROMPT } else { ED_CREATE_NAME }; }
            continue;
        }
        if choosing && !composing {
            let wheel=e.kind==gfx::EVENT_MOUSE_WHEEL && e.y!=0;
            if wheel || (down && (sc==gfx::scancode("Up") || sc==gfx::scancode("Down"))) {
                picker_move(app,if wheel { if e.y>0 { -1 } else { 1 } } else if sc==gfx::scancode("Up") { -1 } else { 1 });
                continue;
            }
        }
        if down && (sc==gfx::scancode("Return") || sc==gfx::scancode("KP Enter")) {
            if choosing { return tree_choose(app,app.palette_selected); }
            if (e.mods & gfx::MOD_GUI)!=0 || id==ED_CREATE_NAME { return handle_action(app,ACT_CREATE_SUBMIT,now); }
        }
        if tree_field_visible(app,id) && (e.kind==gfx::EVENT_KEY || e.kind==gfx::EVENT_TEXT || e.kind==gfx::EVENT_FOCUS_LOST) {
            let _=editor_edit_events(id,[e]);
            if choosing { tree_refresh_rows(app); }
        }
    }
    events.len>0
}
