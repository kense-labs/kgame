namespace kgame;
import kgpui;
import std;

// KUI agent workbench pattern. Put the next action beside the affected
// branch, with one inline instruction editor and expandable run details.
fn studio_game_button(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,act:i64,tree:i64,wide:bool) {
    if !studio_playable(app,tree) { return; }
    let label=tr(app.zh_locale,"试玩","Play");
    if wide { let _=el_pill_btn(ui,parent,label,ICON_PLAY,th,act,true,false,28,label,act); }
    else { let _=el_icon_btn(ui,parent,ICON_PLAY,th,act,false,27,15,label,act); }
}
fn studio_inline_editor(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let ed=app.studio_edit;
    let p=ed.draft;
    let zh=app.zh_locale;
    let batch=ed.key<0;
    let label=if ed.mark>0 && !ed.review { tr(zh,"试玩反馈","Playtest feedback") }
        else if ed.review { tr(zh,"确认分派","Review assignments") }
        else if batch { tr(zh,"分派任务","Delegate") } else { tr(zh,"调试与反馈","Debug and guide") };
    let _=ui.container(parent,kgpui::div(uid()).flex_col().gap(9).w_full().min_w(0).px(12).py(10)
        .rounded(12).bg(th.bg_surface).border_1().border_color(th.border).flex_shrink_0().overflow_hidden(),label) { u,box =>
        let _=u.container(box,kgpui::div(uid()).flex_row().w_full().min_w(0).h(24).items_center().gap(7)) { v,row =>
            let _=el_icon(v,row,if batch { ICON_FORK } else { ICON_BUG },15,th.ink_secondary);
            let _=el_nowrap(v,row,label,14,th.ink_primary,560);
            let _=el_label_grow(v,row,app.txt(ed.title),13,th.ink_secondary);
            let _=el_icon_btn(v,row,ICON_CLOSE,th,STUDIO_DISMISS,false,24,13,tr(zh,"取消编辑","Cancel edit"),STUDIO_DISMISS);
        };
        let wi=find_worktree_idx(app,p.worktree);
        if wi>=0 {
            let branch=app.txt(app.worktrees[wi].branch);
            let path=app.txt(ed.path);
            let context=if branch.len>0 { str(branch,"  ·  ",path) } else { str(path) };
            let _=el_text(u,box,context,12,th.ink_muted);
        }
        if ed.models {
            let back=STUDIO_BACK;
            let _=el_pill_btn(u,box,tr(zh,"返回编辑","Back"),ICON_ARROW_LEFT,th,back,false,false,26,"Back",back);
            var count=0;
            for i in MODEL_SLOT_COUNT {
                if !settings_model_enabled(app,i) { continue; }
                let b=model_slot_backend(i);
                if !backend_is_ready(app,b) { continue; }
                let id=settings_model_id(app,i);
                let name=model_label(app,b,id);
                let act=STUDIO_MODEL+i;
                app.studio_targets.push(StudioTarget {act,b,i,app.model_prefs.revision});
                let chosen=b==p.backend && id==app.txt(p.model);
                let _=u.container(box,kgpui::div(act).flex_row().h(32).w_full().min_w(0).gap(7).px(6).items_center()
                    .rounded(7).hover(th.bg_hover).aria_selected(chosen).on_click(act),name) { v,row =>
                    let provider=backend_to_provider(b);
                    let _=el_icon(v,row,provider_icon(provider),15,provider_color(provider,th));
                    let _=el_label_grow(v,row,name,13,th.ink_primary);
                    let _=el_nowrap(v,row,provider_name(provider),12,th.ink_muted);
                    if chosen { let _=el_icon(v,row,ICON_CHECK,14,th.ink_secondary); }
                };
                count++;
            }
            if count==0 { let _=el_text(u,box,tr(zh,"请先在设置中启用模型","Enable a model in Settings first."),13,th.ink_secondary); }
        } else {
            let model=if p.model.len>0 { model_label(app,p.backend,app.txt(p.model)) } else { str(tr(zh,"未配置模型","No model")) };
            let change=p.owner<=0 && !ed.review;
            let btn=kgpui::div(if change { STUDIO_MODELS } else { uid() }).flex_row().w_full().min_w(0).h(28).px(5).gap(6).items_center().rounded(7);
            let _=u.container(box,if change { btn.hover(th.bg_hover).on_click(STUDIO_MODELS) } else { btn },model) { v,row =>
                let provider=backend_to_provider(p.backend);
                let _=el_icon(v,row,provider_icon(provider),14,provider_color(provider,th));
                let _=el_label_grow(v,row,model,13,th.ink_primary,510);
                let _=el_nowrap(v,row,permission_label(p.permission,zh),12,th.ink_muted);
                if change { let _=el_icon(v,row,ICON_CHEVRON_DOWN,14,th.ink_muted); }
            };
            if ed.review {
                for i in p.count {
                    let _=el_text(u,box,str(i+1,".  ",task_line(p,i)),13,th.ink_primary,450,false);
                }
                let shared=tr(zh,"共享当前目录","Shared directory");
                let scope=if p.isolated { tr(zh,"每个任务独立工作树","Separate worktrees") } else { shared };
                let pi=find_project_idx(app,ed.project);
                if !ed.local_only && ed.mark<=0 && pi>=0 && app.projects[pi].is_git {
                    let _=el_pill_btn(u,box,scope,ICON_BRANCH,th,STUDIO_ISOLATE,false,p.isolated,26,scope,STUDIO_ISOLATE);
                } else { let _=el_text(u,box,scope,12,th.ink_muted); }
                if !p.isolated && p.count>1 {
                    let _=el_text(u,box,tr(zh,"任务共用文件，请避免同时修改同一文件。","Avoid concurrent edits to the same file."),12,th.needs_you,400,false);
                }
            } else {
                let hint=if ed.mark>0 { tr(zh,"补充刚才发生了什么…","Describe what happened…") } else if batch { tr(zh,"每行一个任务，最多 8 个。例：检查角色落地时的镜头抖动","One task per line, up to eight. Try checking the landing camera.") }
                    else { tr(zh,"描述实际表现、复现步骤或期望的手感…","Describe what happened or how it should feel…") };
                let _=el_editor_box(u,box,ED_STUDIO,app,th,hint,if batch { 122 } else { 93 },14,th.bg_composer,true);
            }
            let blocker=if ed.review { task_blocker(app,p) } else { app.txt(ed.issue) };
            if blocker.len>0 { let _=el_text(u,box,blocker,12,th.needs_you,400,false); }
            let _=u.container(box,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).gap(6).h(28)) { v,row =>
                if ed.review {
                    let _=el_pill_btn(v,row,tr(zh,"编辑","Edit"),ICON_EDIT,th,STUDIO_BACK,false,false,28,"Edit",STUDIO_BACK);
                } else if ed.mark>0 {
                    let mi=play_mark_idx(app,ed.mark);
                    if mi>=0 && app.play_marks[mi].raw.len>0 {
                        if str_contains_ci(ed_studio.text,app.txt(app.play_marks[mi].raw)) {
                            let _=el_nowrap(v,row,tr(zh,"已附回放","Replay included"),12,th.ink_secondary);
                        } else {
                            let attach=tr(zh,"附上回放","Add replay");
                            let _=el_pill_btn(v,row,attach,0,th,STUDIO_ATTACH_REPLAY,false,false,27,attach,STUDIO_ATTACH_REPLAY);
                        }
                    }
                } else if !batch && ed_studio.text.len==0 {
                    let fix=tr(zh,"复现并修复","Reproduce and fix");
                    let _=el_pill_btn(v,row,fix,0,th,STUDIO_FIX,false,false,28,fix,STUDIO_FIX);
                }
                let _=v.child(row,kgpui::div(uid()).flex_1().min_w(0));
                if width>400 && !ed.review { let _=el_nowrap(v,row,"⌘ ↵",12,th.ink_muted); }
                if !ed.review || blocker.len==0 {
                    let submit=if ed.review { str(tr(zh,"开始","Start")," · ",p.count) } else if batch { str(tr(zh,"检查分派","Review")) }
                        else { str(tr(zh,"发送","Send")) };
                    let _=el_pill_btn(v,row,submit,if batch { ICON_CHECK } else { ICON_ARROW_UP },th,STUDIO_SUBMIT,true,false,28,submit,STUDIO_SUBMIT);
                }
            };
        }
    };
}

fn studio_controls(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,item:CrewItem,panel:i64,width:f32) {
    let zh=app.zh_locale;
    let live=item.sid>0 && session_running(app,item.sid);
    let busy=live && !codex_steer_ready(app,item.sid);
    let inspect=app.studio_detail[panel]==crew_item_key(item);
    let _=ui.container(parent,kgpui::div(uid()).flex_row().h(30).min_w(0).gap(6).w_full().items_center().flex_shrink_0()) { u,row =>
        if item.sid>0 && item.state!=CrewState.Approval && !busy {
            let label=if live { tr(zh,"指挥","Steer") } else { tr(zh,"调试","Debug") };
            let _=el_pill_btn(u,row,label,ICON_BUG,th,STUDIO_DEBUG+panel,true,false,27,label,STUDIO_DEBUG+panel);
            if (item.state==CrewState.Failed || item.state==CrewState.Stopped) && studio_retry_prompt(app,item.sid).len>0 {
                let name=tr(zh,"重试","Retry");
                let _=el_pill_btn(u,row,name,if width<355 { 0 } else { ICON_REFRESH },th,STUDIO_RETRY+panel,false,false,27,name,STUDIO_RETRY+panel);
            }
        }
        if live {
            let _=el_icon_btn(u,row,ICON_STOP,th,STUDIO_STOP+panel,false,26,14,tr(zh,"停止任务","Stop task"),STUDIO_STOP+panel);
        }
        studio_game_button(u,row,app,th,STUDIO_TRY_BUILD+panel,item.tree,width>=440);
        let _=u.child(row,kgpui::div(uid()).flex_1().min_w(0));
        let more=if !inspect && studio_approval(app,item)>=0 { tr(zh,"审批","Review") } else { tr(zh,"详情","Details") };
        let _=el_pill_btn(u,row,more,if inspect { ICON_CHEVRON_UP } else { ICON_CHEVRON_DOWN },th,STUDIO_OUTPUT+panel,false,inspect,26,more,STUDIO_OUTPUT+panel);
    };
    if item.sid>0 {
        if inspect && item.state==CrewState.Approval {
            studio_permission(ui,parent,app,th,item,panel);
        }
        let result=app.txt(studio_record(app,item.sid,MsgKind.AssistantText));
        if inspect && result.len>0 {
            let max_bytes=utf8_limit(result,1800);
            let _=el_text(ui,parent,str(result[..max_bytes],if max_bytes<result.len { "…" } else { "" }),13,th.ink_secondary,400,false);
        } else if busy {
            let _=el_text(ui,parent,tr(zh,"正在执行，结束后可继续调试","Running. You can send feedback when finished."),12,th.ink_muted,400,false);
        }
    }
}

// Only a still pending tool call with its full payload can be approved
// in the board. Never treat a saved event or a shell transcript as a call.
fn studio_approval(app:AppState&,item:CrewItem) -> i64 {
    if item.state!=CrewState.Approval || item.sid<1 { return -1; }
    let li=agent_loop_idx(app,item.sid);
    let wi=find_worktree_idx(app,item.tree);
    if li<0 || wi<0 || app.worktrees[wi].project_id!=item.project { return -1; }
    let pending=app.agent_loops[li];
    if !pending.waiting_approval || pending.approval_msg_id<1 || item.chat_id.len==0 ||
        app.txt(pending.chat_id)!=app.txt(item.chat_id) || app.txt(pending.cwd_path)!=app.txt(app.worktrees[wi].path) { return -1; }
    for mi in app.messages.len {
        let m=app.messages[mi];
        if m.kind!=MsgKind.ToolApproval || m.id!=pending.approval_msg_id || m.session_id!=item.sid ||
           m.approval_state!=0 || m.body.len<=0 || m.body.len>4096 { continue; }
        for call in app.agent_loop_calls {
            if !call.done && call.session_id==item.sid && call.approval_msg_id==m.id &&
               app.txt(call.name)==app.txt(m.meta) && app.txt(call.args)==app.txt(m.body) { return mi; }
        }
    }
    -1
}
fn studio_permission(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,item:CrewItem,slot:i64) {
    let mi=studio_approval(app,item);
    if mi<0 { return; }
    let m=app.messages[mi];
    let wi=find_worktree_idx(app,item.tree);
    let _=el_text(ui,parent,app.txt(m.title),13,th.ink_primary,560,false);
    let _=el_text(ui,parent,app.txt(app.worktrees[wi].path),12,th.ink_muted,400,false);
    let _=el_text(ui,parent,app.txt(m.body),13,th.ink_secondary,400,false);
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().gap(7).h(30).w_full()) { u,row =>
        for base in [STUDIO_DENY,STUDIO_APPROVE] {
            let act=base+slot;
            let approve=base==STUDIO_APPROVE;
            app.studio_targets.push(StudioTarget {act,item.project,item.sid,m.id});
            let name=if approve { tr(app.zh_locale,"允许一次","Allow once") } else { tr(app.zh_locale,"拒绝","Decline") };
            let _=el_pill_btn(u,row,name,0,th,act,approve,false,27,name,act);
        }
    };
}
