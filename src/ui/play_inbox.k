namespace kgame;
import kgpui;
import kgpui.desktop;
import os;
import std;
import src.ui.game_start;

// KUI mission_timeline.k (4fabf56), adapted to the KGPUI element tree.
// Draw only the selected note on its own round clock.
let MARK_TOGGLE:i64=89006100;
let MARK_PREVIOUS:i64=89006101;
let MARK_NEXT:i64=89006102;
let MARK_REMOVE:i64=89006103;
let MARK_DRAFT:i64=89006104;
let MARK_AGENT:i64=89006105;
let MARK_REPLAY:i64=89006106;
let MARK_COPY:i64=89006107;
let MARK_END:i64=89006108;
let STUDIO_TUNE:i64=89006200;
let STUDIO_RECIPE:i64=89006300;
let STUDIO_RECIPE_END:i64=89006312;

fn mark_time(tick:i64) -> u8[>..] {
    let minutes=tick/1200;
    let seconds=tick/20%60;
    let part=tick%20*5;
    str(if minutes<10 { "0" } else { "" },minutes,":",if seconds<10 { "0" } else { "" },seconds,
        ".",if part<10 { "0" } else { "" },part)
}

fn mark_metrics(m:PlayMark,zh:bool) -> u8[>..] {
    if game_mode_genre(m.mode)>=0 { return str(tr(zh,"进度 ","Progress "),m.score," / ",m.target); }
    if m.mode==3 { return str(tr(zh,"我的生命 ","HP "),m.life," / 5  ·  ",tr(zh,"命中 ","Hits "),m.score); }
    if m.mode==4 { return str(tr(zh,"地标 ","Landmarks "),m.score," / 5"); }
    str(tr(zh,"目标 ","Goals "),m.score," / 5  ·  ",tr(zh,"生命 ","Lives "),m.life)
}

fn mark_bound(app:AppState&,m:PlayMark) -> bool {
    let wi=find_worktree_idx(app,m.tree);
    if wi<0 || find_project_idx(app,m.project)<0 { return false; }
    let w=app.worktrees[wi];
    w.project_id==m.project && app.txt(w.path)==app.txt(m.path) && app.txt(w.branch)==app.txt(m.branch) &&
        game_is_project(app.txt(w.path))
}

fn mark_agent(app:AppState&,m:PlayMark) -> CrewItem {
    if m.sid<1 || m.chat.len==0 { return CrewItem {..}; }
    let si=find_session_idx(app,m.sid);
    if si<0 || app.sessions[si].archived || app.sessions[si].worktree_id!=m.tree ||
        app.txt(app.sessions[si].kar_chat_id)!=app.txt(m.chat) { return CrewItem {..}; }
    var rows:CrewItem[>..<]=[];
    crew_collect_panel(app,rows,CrewScope {project:m.project,..});
    for item in rows {
        if item.sid==m.sid && item.tree==m.tree && item.state!=CrewState.Approval &&
           (!session_running(app,m.sid) || codex_steer_ready(app,m.sid)) { return item; }
    }
    CrewItem {..}
}

fn mark_location(m:PlayMark) -> u8[>..] {
    if game_mode_genre(m.mode)>=0 { return str(""); }
    str(" · (",m.x,", ",m.y,")")
}
fn mark_prompt(app:AppState&,m:PlayMark) -> u8[>..] {
    let zh=app.zh_locale;
    let text=str(tr(zh,"请复现并排查这处试玩问题，先验证原因，修复后用相同输入回归。","Reproduce this playtest issue, verify the cause, fix it and retest with the same inputs. "),
        game_mode_id(m.mode)," · ",mark_time(m.tick)," / ",m.seconds,"s · tick ",m.tick,mark_location(m)," · ",mark_metrics(m,zh),
        " · mask ",m.mask," (←1 →2 ↑4 ↓8 Space16) · ",app.txt(m.trace),tr(zh,"。请重点检查该时刻的反馈和边界情况。"," Check feedback and edge cases around this moment."));
    text
}

fn mark_action(app:AppState&,act:i64,now:i64=0) -> bool {
    if app.play_marks.len==0 || app.studio_edit.slot>=0 || !app.crew_studio { return false; }
    let i=play_mark_idx(app,app.play_selected);
    if i<0 { return false; }
    let m=app.play_marks[i];
    if studio_target(app,act).key!=m.id { return false; }
    if act==MARK_TOGGLE {
        app.play_inbox=!app.play_inbox;
        app.reset_changes_scroll=true;
        return true;
    }
    if !app.play_inbox { return false; }
    if act==MARK_REMOVE { return play_remove(app,m.id); }
    if act==MARK_PREVIOUS || act==MARK_NEXT {
        let idx=i+(if act==MARK_PREVIOUS { -1 } else { 1 });
        if idx<0 || idx>=app.play_marks.len { return false; }
        app.play_selected=app.play_marks[idx].id;
        return true;
    }
    if act==MARK_COPY && m.raw.len>0 { var data=str(app.txt(m.raw)); return desktop::exchange_clipboard(true,data); }
    if act==MARK_REPLAY && m.raw.len>0 && mark_bound(app,m) {
        return audit_start(app,AUDIT_NOTE,CrewScope {project:m.project,..},m.tree,m,now);
    }
    if studio_tune.slot>=0 && studio_tune.saved!=studio_tune.draft {
        show_toast(app,tr(app.zh_locale,"请先保存或关闭正在调整的参数","Save or close the open settings first."),true,now);
        return true;
    }
    if (act!=MARK_DRAFT && act!=MARK_AGENT) || !mark_bound(app,m) || ed_studio.composing { return false; }
    let item=if act==MARK_AGENT { mark_agent(app,m) } else { CrewItem {..} };
    if act==MARK_AGENT && item.sid<1 { return false; }
    let slot=play_default_scope(app,m.project);
    if slot<0 { return false; }
    let scope=CrewScope {project:m.project,name:app.projects[find_project_idx(app,m.project)].name,..};
    if !studio_open(app,slot,scope,m.tree,item,false) { return false; }
    studio_tune_close();
    app.studio_edit.mark=m.id;
    app.play_inbox=false;
    app.reset_changes_scroll=true;
    editor_set(ED_STUDIO,mark_prompt(app,m));
    true
}

fn play_inbox_button(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,wide:bool) {
    if app.play_marks.len==0 || app.studio_edit.slot>=0 { return; }
    let label=str(tr(app.zh_locale,"试玩标记","Playtest notes"),"  ",app.play_marks.len);
    if wide {
        let _=el_pill_btn(ui,parent,label,ICON_PIN,th,MARK_TOGGLE,false,app.play_inbox,28,label,MARK_TOGGLE);
    } else {
        let _=el_icon_btn(ui,parent,ICON_PIN,th,MARK_TOGGLE,app.play_inbox,27,15,label,MARK_TOGGLE);
    }
}

fn play_inbox(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    if app.play_marks.len==0 || app.studio_edit.slot>=0 { return; }
    let i=play_mark_idx(app,app.play_selected);
    if i<0 { return; }
    let m=app.play_marks[i];
    let toggle=StudioTarget {MARK_TOGGLE,m.project,m.sid,m.id};
    app.studio_targets.push(toggle);
    if !app.play_inbox { return; }
    for act in MARK_PREVIOUS..MARK_END { app.studio_targets.push(StudioTarget {act,m.project,m.sid,m.id}); }
    let zh=app.zh_locale;
    let pi=find_project_idx(app,m.project);
    let name=if pi>=0 { app.txt(app.projects[pi].name) } else { path_basename(app.txt(m.path)) };
    let title=if m.branch.len>0 { str(name,"    /    ",app.txt(m.branch)) } else { str(name) };
    let small=width<540;
    let inset:f32=if small { 12 } else { 16 };
    let color=lerp_rgba(c_rgb(0xf5a94c),th.ink_primary,if th.dark { 0.1 } else { 0.38 });
    let bg=lerp_rgba(th.bg_surface,color,0.045);
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).gap(9).rounded(15).p(inset).bg(bg)
        .flex_shrink_0().border_1().border_color(lerp_rgba(th.border,color,0.19)).overflow_hidden()) { u,card =>
        let _=u.container(card,kgpui::div(uid()).flex_row().w_full().min_w(0).gap(7).h(24).items_center()) { v,head =>
            let _=el_icon(v,head,ICON_PIN,15,color);
            let _=el_nowrap(v,head,mark_time(m.tick),15,th.ink_primary,580);
            let _=el_label_grow(v,head,title,13,th.ink_secondary);
            if i>0 { let _=el_icon_btn(v,head,ICON_ARROW_LEFT,th,MARK_PREVIOUS,false,24,14,tr(zh,"上一条标记","Previous marker"),MARK_PREVIOUS); }
            if app.play_marks.len>1 { let _=el_nowrap(v,head,str(i+1," / ",app.play_marks.len),12,th.ink_secondary); }
            if i+1<app.play_marks.len { let _=el_icon_btn(v,head,ICON_ARROW_RIGHT,th,MARK_NEXT,false,24,14,tr(zh,"下一条标记","Next marker"),MARK_NEXT); }
            let _=el_icon_btn(v,head,ICON_TRASH,th,MARK_REMOVE,false,24,14,tr(zh,"移除这条标记","Remove marker"),MARK_REMOVE);
        };
        let _=u.container(card,kgpui::div(uid()).flex_row().w_full().gap(7).h(15).items_center()) { v,row =>
            let _=el_nowrap(v,row,"0:00",11,th.ink_muted);
            let _=v.container(row,kgpui::div(uid()).flex_1().min_w(0).h(4).rounded_full().bg(th.bg_active)) { w,rail =>
                let frac=m.tick/(20.0*m.seconds);
                let _=w.child(rail,kgpui::div(uid()).w(kgpui::percent(frac)).h(4).rounded_full().bg(color));
                let _=w.child(rail,kgpui::div(uid()).absolute().left(kgpui::percent(frac)).top(-3).size(10).rounded_full().bg(color).border_1().border_color(bg));
            };
            let _=el_nowrap(v,row,str(m.seconds,"s"),11,th.ink_muted);
        };
        let _=el_text(u,card,str(game_template_name(m.mode,zh),"   ·   ",mark_metrics(m,zh),mark_location(m)),13,th.ink_secondary);
        if m.trace.len>0 { let _=el_text(u,card,app.txt(m.trace),12,th.ink_muted,400,false); }
        let r=app.play_reports[AUDIT_NOTE];
        if r.mark==m.id && audit_bound(app,r,m.tree,CrewScope {project:m.project,..}) {
            let text=if r.pending { str(tr(zh,"正在重放输入…","Replaying inputs…")) }
                else if r.passed==1 && r.total==1 {
                    str(mark_time(m.tick),tr(zh," · 同一段操作，结束时的游戏状态一致"," · All recorded end-state values match"))
                } else { str(app.txt(r.summary)) };
            let _=el_text(u,card,text,13,if r.pending || r.passed==1 { th.ink_secondary } else { th.needs_you },450,false);
        }
        if !mark_bound(app,m) {
            let _=el_text(u,card,tr(zh,"原分支已变更或不可用，已暂停分派。","The original branch changed or is unavailable."),13,th.needs_you);
        } else {
            let agent=mark_agent(app,m);
            let attached=agent.sid>0;
            let _=u.container(card,kgpui::div(uid()).flex_row().flex_wrap().w_full().min_w(0).gap(7).items_center()) { v,row =>
                if m.raw.len>0 {
                    let label=tr(zh,"同输入复测","Replay inputs");
                    let _=el_pill_btn(v,row,label,ICON_CHECKS,th,MARK_REPLAY,false,false,28,label,MARK_REPLAY);
                    let _=el_icon_btn(v,row,ICON_COPY,th,MARK_COPY,false,26,14,tr(zh,"复制回放数据","Copy replay data"),MARK_COPY);
                }
                if !small { let _=el_label_grow(v,row,if m.sent { tr(zh,"已发送 · 可再次复测","Sent · replay available") } else if attached { app.txt(agent.title) } else { tr(zh,"仅本机可见，检查后发送","Local until you review and send") },12,th.ink_muted); }
                let task=tr(zh,"新建修复任务","Draft repair");
                let _=el_pill_btn(v,row,task,if small { 0 } else { ICON_BUG },th,MARK_DRAFT,!attached,false,28,task,MARK_DRAFT);
                if attached {
                    let reply=tr(zh,"反馈给原智能体","Guide agent");
                    let _=el_pill_btn(v,row,reply,0,th,MARK_AGENT,true,false,28,reply,MARK_AGENT);
                }
            };
        }
    };
}
