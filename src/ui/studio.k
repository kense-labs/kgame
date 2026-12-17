namespace kgame;
import kgpui;
import std;

// One panel owns one project or one conversation and its delegate tree.
// Keep actions bound to the rendered identity even when a worker changes
// lanes between drawing its card and receiving the mouse-up.
let STUDIO_BASE:i64=89000000;
let STUDIO_SPLIT:i64=89000001;
let STUDIO_SCOPE:i64=89000020;
let STUDIO_ASSIGN:i64=89000030;
let STUDIO_MORE:i64=89000040;
let STUDIO_PREV:i64=89000050;
let STUDIO_NEXT:i64=89000051;
let STUDIO_CHOOSE:i64=89000060;
let STUDIO_PAGE:i64=7;
let STUDIO_CLOSE:i64=89000070;
let STUDIO_SCROLL:i64=89000100;
let STUDIO_PICK:i64=89010000;
let STUDIO_STRIDE:i64=10000;
let STUDIO_CARD:i64=89050000;
let STUDIO_END:i64=89060000;
struct StudioTarget { act:i64, project:i64, sid:i64, key:i64= -1 }
fn studio_pick(panel:i64,index:i64) -> i64 { STUDIO_PICK+panel*STUDIO_STRIDE+index }
fn studio_jump(panel:i64) -> i64 { STUDIO_BASE+10+panel }

fn studio_target(app:AppState&,act:i64) -> StudioTarget {
    if act>=STUDIO_BASE && act<STUDIO_END {
        for target in app.studio_targets { if target.act==act { return target; } }
    }
    StudioTarget {0,-1,-1,-1}
}
fn studio_still_bound(app:AppState&,target:StudioTarget) -> bool {
    let current=studio_target(app,target.act);
    app.top_view==TopView.Crew && current.act>0 && current.project==target.project &&
        current.sid==target.sid && current.key==target.key
}
fn studio_play(app:AppState&,tree:i64,now:i64,sid:i64= -1,reload:bool=false) -> bool {
    if !app.run_shells || !studio_playable(app,tree) { return false; }
    if !game_launch_native(app,tree,sid,game_player_path(provider_cli_bundle()),reload) {
        show_toast(app,tr(app.zh_locale,"无法打开试玩窗口","Could not open the player"),true,now);
    }
    true
}

fn studio_action(app:AppState&,act:i64,now:i64) -> bool {
    if app.top_view!=TopView.Crew || app.palette_open || app.create_modal_open { return false; }
    if act>=MARK_TOGGLE && act<MARK_END { return mark_action(app,act,now); }
    if !app.crew_studio && act>=STUDIO_CARD && act<STUDIO_END {
        let target=studio_target(app,act);
        if target.act!=act || target.project!=crew_active_project(app) { return false; }
        var rows:CrewItem[>..<]=[];
        crew_collect(app,rows);
        for item in rows {
            if item.sid!=target.sid || crew_item_key(item)!=target.key { continue; }
            if !crew_select(app,0,CrewScope {project:target.project,..}) { return false; }
            app.crew_studio=true;
            app.studio_project[0]=target.project;
            app.studio_selected[0]=target.key;
            app.studio_detail[0]= -1;
            app.studio_menu= -1;
            app.reset_changes_scroll=true;
            studio_reveal(app,0);
            return true;
        }
        return false;
    }
    if app.studio_edit.slot>=0 {
        if !app.crew_studio { return false; }
        if act>=STUDIO_SUBMIT && act<STUDIO_PICK { return studio_edit_action(app,act,now); }
        if act<STUDIO_PLAY || act>=STUDIO_PLAY+4 {
            studio_reveal(app,app.studio_edit.slot);
            return true;
        }
    }
    if act>=STUDIO_TUNE_CLOSE && act<STUDIO_TUNE_CLOSE+100 {
        var shown:CrewScope[>..<]=[];
        crew_panels(app,shown);
        let slot=studio_tune.slot;
        if slot<0 || slot>=shown.len || app.studio_edit.slot>=0 || app.studio_menu==slot ||
           studio_tree(app,shown[slot])!=studio_tune.tree || shown[slot].project!=studio_tune.project ||
           shown[slot].sid!=studio_tune.sid || studio_target(app,act).key!=studio_tune.tree { return false; }
        let handled=studio_tune_action(app,act,now);
        if handled { app.scene_refresh=0; }
        return handled;
    }
    if act==STUDIO_BASE || (act>=STUDIO_SPLIT && act<STUDIO_SPLIT+3) {
        if act!=STUDIO_BASE { app.crew_split=1<<(act-STUDIO_SPLIT); }
        app.scene_refresh=0;
        app.studio_menu= -1;
        app.crew_studio=true;
        app.reset_changes_scroll=true;
        return true;
    }
    if !app.crew_studio { return false; }
    var panels:CrewScope[>..<]=[];
    crew_panels(app,panels);
    for slot in panels.len {
        let scope=panels[slot];
        if act==AUDIT_PLAY+slot || act==AUDIT_REPAIR+slot || act==AUDIT_MCP+slot || act==AUDIT_HIDE+slot {
            return audit_action(app,slot,scope,act,now);
        }
        if act>=STUDIO_RECIPE+3*slot && act<STUDIO_RECIPE+3*(slot+1) {
            return studio_recipe_open(app,slot,scope,act);
        }
        if act==STUDIO_TUNE+slot {
            let target=studio_target(app,act);
            if target.act!=act || scope.project!=target.project || scope.sid!=target.sid ||
               target.key!=studio_tree(app,scope) { return false; }
            if studio_tune_visible(slot,target.key) { studio_tune_close(); return true; }
            if studio_tune.slot>=0 && studio_tune.saved!=studio_tune.draft {
                studio_reveal(app,studio_tune.slot);
                show_toast(app,tr(app.zh_locale,"请先保存或关闭正在调整的参数","Save or close the open settings first."),true,now);
                return true;
            }
            studio_tune_close();
            if !studio_tune_open(app,slot,target.key) {
                show_toast(app,tr(app.zh_locale,"请检查 game.json 的模式、标题、目标和时长（10–600 秒）","Check the mode, title, goal and duration (10–600s) in game.json."),true,now);
            }
            return true;
        }
        if act==STUDIO_CLOSE+slot {
            app.studio_selected[slot]= -1;
            return true;
        }
        if act==STUDIO_SCOPE+slot {
            app.studio_menu=if app.studio_menu==slot { -1 } else { slot };
            app.studio_page=0;
            return true;
        }
        if act==STUDIO_MORE+slot {
            let current=if app.crew_split==1 { max(12,app.studio_limits[slot]) } else { app.studio_limits[slot] };
            app.studio_limits[slot]=min(STUDIO_STRIDE,current+6);
            return true;
        }
        if act==STUDIO_ASSIGN+slot || act==STUDIO_PLAY+slot {
            let target=studio_target(app,act);
            if target.act!=act || scope.project!=target.project || scope.sid!=target.sid ||
               target.key!=studio_tree(app,scope) { return false; }
            if act==STUDIO_PLAY+slot { return studio_play(app,target.key,now,scope.sid); }
            return studio_open(app,slot,scope,target.key,CrewItem {..},false);
        }
        if act==STUDIO_APPROVE+slot || act==STUDIO_DENY+slot {
            let target=studio_target(app,act);
            if target.act!=act || target.project!=scope.project || target.key<1 { return false; }
            var rows:CrewItem[>..<]=[];
            crew_collect_panel(app,rows,scope);
            for item in rows {
                if item.sid!=target.sid || crew_item_key(item)!=app.studio_selected[slot] ||
                   app.studio_detail[slot]!=crew_item_key(item) { continue; }
                let mi=studio_approval(app,item);
                if mi<0 || app.messages[mi].id!=target.key { return false; }
                let handled=agent_loop_handle_approval(app,target.key,act==STUDIO_APPROVE+slot,false,now);
                if handled { app.studio_detail[slot]= -1; }
                return handled;
            }
            return false;
        }
        if act==STUDIO_DEBUG+slot || act==STUDIO_RETRY+slot || act==STUDIO_STOP+slot ||
           act==STUDIO_TRY_BUILD+slot || act==STUDIO_OUTPUT+slot {
            let target=studio_target(app,act);
            if target.act!=act || target.project!=scope.project || target.key!=app.studio_selected[slot] { return false; }
            var rows:CrewItem[>..<]=[];
            crew_collect_panel(app,rows,scope);
            for item in rows {
                if crew_item_key(item)!=target.key || item.sid!=target.sid { continue; }
                if act==STUDIO_OUTPUT+slot {
                    app.studio_detail[slot]=if app.studio_detail[slot]==target.key { -1 } else { target.key };
                    return true;
                }
                if act==STUDIO_TRY_BUILD+slot { return studio_play(app,item.tree,now,item.sid); }
                if item.sid<1 { return false; }
                if act==STUDIO_STOP+slot { return studio_stop(app,item.sid,now); }
                if item.state==CrewState.Approval || (session_running(app,item.sid) && !codex_steer_ready(app,item.sid)) { return false; }
                let retry=act==STUDIO_RETRY+slot;
                if retry && item.state!=CrewState.Failed && item.state!=CrewState.Stopped { return false; }
                return studio_open(app,slot,scope,item.tree,item,retry);
            }
            return false;
        }
        if act==studio_jump(slot) || (act>=studio_pick(slot,0) && act<studio_pick(slot+1,0)) {
            var key= -1;
            for target in app.studio_targets {
                if target.act==act && target.project==scope.project { key=target.key; break; }
            }
            if key<0 { return false; }
            var rows:CrewItem[>..<]=[];
            crew_collect_panel(app,rows,scope);
            for item in rows {
                if crew_item_key(item)!=key { continue; }
                if act==studio_jump(slot) {
                    return item.sid>0 && select_chat_session(app,item.sid,now);
                }
                let same=app.studio_selected[slot]==key && app.studio_project[slot]==scope.project;
                app.studio_selected[slot]=if same { -1 } else { key };
                app.studio_project[slot]=scope.project;
                app.studio_detail[slot]= -1;
                if !same {
                    app.studio_reset=slot;
                    if panels.len==1 { app.reset_changes_scroll=true; }
                }
                app.studio_menu= -1;
                return true;
            }
            return false;
        }
    }
    let slot=app.studio_menu;
    if slot<0 || slot>=panels.len { return false; }
    if act==STUDIO_PREV || act==STUDIO_NEXT {
        app.studio_page=max(0,app.studio_page+(if act==STUDIO_PREV { -1 } else { 1 }));
        return true;
    }
    if act>=STUDIO_CHOOSE && act<STUDIO_CHOOSE+STUDIO_PAGE {
        for target in app.studio_targets {
            if target.act!=act { continue; }
            let scope=CrewScope {project:target.project,sid:target.sid,..};
            if !crew_select(app,slot,scope) { return false; }
            app.scene_refresh=0;
            app.studio_selected[slot]= -1;
            app.studio_limits[slot]=6;
            app.studio_detail[slot]= -1;
            app.studio_reset=slot;
            app.studio_menu= -1;
            return true;
        }
    }
    false
}

fn studio_toolbar(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32,total:i64,done:i64) {
    let zh=app.zh_locale;
    let stacked=width<400;
    let axis=kgpui::div(uid()).w_full().gap(8).flex_shrink_0();
    let _=ui.container(parent,if stacked { axis.flex_col().items_start() } else { axis.flex_row().items_center() }) { v,row =>
        let _=v.container(row,kgpui::div(uid()).flex_row().items_center().p(3).gap(2).h(32).rounded(10).bg(th.bg_surface).flex_shrink_0()) { w,options =>
            let labels=[tr(zh,"工作室","Studio"),tr(zh,"按状态","Status"),tr(zh,"按小队","Team")];
            let actions=[STUDIO_BASE,CREW_LANES,CREW_TEAMS];
            let icons=[ICON_AGENT_TASK,ICON_KANBAN,ICON_FORK];
            for i in 3 {
                let selected=if app.crew_studio { i==0 } else { app.crew_grouped==(i==2) && i!=0 };
                let act=actions[i];
                let _=w.container(options,kgpui::div(act).flex_row().items_center().justify_center().h(26).gap(5).px(9).rounded(7)
                    .bg(if selected { th.bg_active } else { rgba(0,0,0,0) }).hover(th.bg_active_hover).aria_selected(selected)
                    .focus_visible(th.focus_ring).on_click(act),labels[i]) { x,tab =>
                    let color=if selected { th.ink_primary } else { th.ink_muted };
                    if width>=500 { let _=el_icon(x,tab,icons[i],14,color); }
                    let _=el_nowrap(x,tab,labels[i],13,color,500);
                };
            }
        };
        if !stacked { let _=v.child(row,kgpui::div(uid()).flex_1()); }
        if app.crew_studio {
            let _=v.container(row,kgpui::div(uid()).flex_row().items_center().p(3).gap(2).h(32).rounded(10).bg(th.bg_surface).flex_shrink_0()) { w,options =>
                for i in 3 {
                    let count=1<<i;
                    let act=STUDIO_SPLIT+i;
                    let active=app.crew_split==count;
                    let label=str(count,tr(zh," 分屏"," panels"));
                    let _=w.container(options,kgpui::div(act).w(35).h(26).rounded(7).items_center().justify_center().flex_col().gap(2)
                        .bg(if active { th.bg_active } else { rgba(0,0,0,0) }).hover(th.bg_active_hover)
                        .focus_visible(th.focus_ring).aria_selected(active).on_click(act),label) { x,tile =>
                        for _ in (if i==2 { 2 } else { 1 }) {
                            let _=x.container(tile,kgpui::div(uid()).flex_row().gap(2)) { y,line =>
                                for _ in (if i>0 { 2 } else { 1 }) {
                                    let _=y.child(line,kgpui::div(uid()).w(if i>0 { 7 } else { 16 }).h(if i==2 { 5 } else { 12 })
                                        .rounded(1.5).border_1().border_color(if active { th.ink_primary } else { th.ink_muted }));
                                }
                            };
                        }
                    };
                }
            };
        } else if total>0 && !stacked {
            let _=el_nowrap(v,row,str(done," / ",total,tr(zh," 已完成"," complete")),12,th.ink_secondary);
        }
    };
}

fn studio_choices(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,scope:CrewScope) {
    let zh=app.zh_locale;
    var choices:CrewScope[>..<]=[];
    crew_scopes(app,choices);
    let pages=max(1,(choices.len+STUDIO_PAGE-1)/STUDIO_PAGE);
    let page=min(app.studio_page,pages-1);
    let start=page*STUDIO_PAGE;
    let _=ui.container(parent,kgpui::div(uid()).flex_col().gap(2).w_full().min_w(0).flex_shrink_0()
        .rounded(12).p(5).border_1().border_color(th.border).bg(th.bg_surface).overflow_hidden()) { u,menu =>
        let _=u.container(menu,kgpui::div(uid()).flex_row().h(30).items_center().px(6).w_full().gap(4)) { v,row =>
            let _=el_label_grow(v,row,tr(zh,"项目与会话","Projects & chats"),12,th.ink_muted,520);
            if pages>1 {
                if page>0 { let _=el_icon_btn(v,row,ICON_ARROW_LEFT,th,STUDIO_PREV,false,24,13,"Previous",STUDIO_PREV); }
                let _=el_nowrap(v,row,str(page+1," / ",pages),12,th.ink_muted);
                if page+1<pages { let _=el_icon_btn(v,row,ICON_ARROW_RIGHT,th,STUDIO_NEXT,false,24,13,"Next",STUDIO_NEXT); }
            }
        };
        for i in min(STUDIO_PAGE,choices.len-start) {
            let c=choices[start+i];
            let act=STUDIO_CHOOSE+i;
            app.studio_targets.push(StudioTarget {act:act,project:c.project,sid:c.sid,..});
            let active=c.sid==scope.sid && c.project==scope.project;
            let name=if c.name.len>0 { app.txt(c.name) } else { tr(zh,"新会话","New chat") };
            let full=if c.sid>0 { str(app.txt(c.project_name),"   /   ",name) } else { str(name) };
            let _=u.container(menu,kgpui::div(act).flex_row().h(32).w_full().min_w(0).gap(8).items_center().px(8)
                .rounded(8).hover(th.bg_active_hover).focus_visible(th.focus_ring).aria_selected(active).on_click(act),full) { v,row =>
                let _=el_icon(v,row,if c.sid>0 { ICON_CHAT } else { ICON_FOLDER },15,th.ink_muted);
                let _=el_label_grow(v,row,full,13,th.ink_primary);
                if active { let _=el_icon(v,row,ICON_CHECK,14,th.ink_secondary); }
            };
        }
    };
}

fn studio_summary(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,items:const CrewItem[:],width:f32) {
    let zh=app.zh_locale;
    var counts:i64[3]=[0;3];
    var agents=0;
    for item in items {
        if item.empty { continue; }
        counts[item.lane]++;
        if item.agent { agents++; }
    }
    let total=counts[0]+counts[1]+counts[2];
    if total==0 { return; }
    if counts[1]>0 { app.studio_tick=app.motion.now_ms; }
    let colors=[th.needs_you,th.working,th.ready];
    let labels=[tr(zh,"待处理","Attention"),tr(zh,"进行中","Running"),tr(zh,"已完成","Done")];
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().gap(6).flex_shrink_0()) { u,group =>
        let _=u.container(group,kgpui::div(uid()).w_full().h(21).items_center().flex_row().gap(if width<350 { 8 } else { 16 })) { v,row =>
            for i in [1,0,2] {
                let tone=if counts[i]>0 { colors[i] } else { th.ink_muted };
                let _=v.container(row,kgpui::div(uid()).flex_row().items_center().gap(5)) { w,metric =>
                    if width>285 { let _=w.child(metric,kgpui::div(uid()).w(6).h(6).rounded_full().bg(tone)); }
                    let _=el_nowrap(w,metric,labels[i],12,th.ink_secondary);
                    let _=el_nowrap(w,metric,str(counts[i]),13,tone,560);
                };
            }
            if width>=410 && agents>0 {
                let _=v.child(row,kgpui::div(uid()).flex_1());
                let _=el_nowrap(v,row,str(agents,tr(zh," 位智能体"," agents")),12,th.ink_muted);
            }
        };
        let _=u.container(group,kgpui::div(uid()).w_full().h(3).flex_row().rounded_full().overflow_hidden().gap(2)) { v,track =>
            for i in [1,0,2] {
                if counts[i]==0 { continue; }
                let _=v.child(track,kgpui::div(uid()).h(3).w(max(2.0,(width-4)*counts[i]/total)).rounded_full().bg(colors[i]));
            }
        };
    };
}

fn studio_panel(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,scope:CrewScope,slot:i64,width:f32,height:f32) {
    let zh=app.zh_locale;
    let inset:f32=if width>=520 { 16 } else { 10 };
    let inner=width-inset*2-2;
    let menu=app.studio_menu==slot;
    let name=if scope.project<0 { tr(zh,"选择工作室","Select studio") }
        else if scope.name.len==0 { tr(zh,"新会话","New chat") } else { app.txt(scope.name) };
    let heading=if scope.sid>0 { str(app.txt(scope.project_name),"  /  ",name) } else { str(name) };
    let picker=STUDIO_SCOPE+slot;
    let assign=STUDIO_ASSIGN+slot;
    let editing=app.studio_edit.slot==slot;
    let tree=studio_tree(app,scope);
    let playable=studio_playable(app,tree);
    let tuning=studio_tune_visible(slot,tree);
    if tree>0 {
        if playable { app.studio_targets.push(StudioTarget {STUDIO_TUNE+slot,scope.project,scope.sid,tree}); }
        app.studio_targets.push(StudioTarget {assign,scope.project,scope.sid,tree});
        app.studio_targets.push(StudioTarget {STUDIO_PLAY+slot,scope.project,scope.sid,tree});
    }
    var items:CrewItem[>..<]=[];
    if scope.project>0 { crew_collect_panel(app,items,scope); }
    let limit=if app.crew_split==1 { max(12,app.studio_limits[slot]) } else { app.studio_limits[slot] };
    var selected= -1;
    for i in items.len {
        let key=crew_item_key(items[i]);
        if key<0 { continue; }
        if i<limit {
            app.studio_targets.push(StudioTarget {studio_pick(slot,i),scope.project,items[i].sid,key});
        }
        if app.studio_project[slot]==scope.project && app.studio_selected[slot]==key {
            selected=i;
            for act in [studio_jump(slot),STUDIO_DEBUG+slot,STUDIO_RETRY+slot,STUDIO_STOP+slot,STUDIO_TRY_BUILD+slot,STUDIO_OUTPUT+slot] {
                app.studio_targets.push(StudioTarget {act,scope.project,items[i].sid,key});
            }
        }
    }
    let card=kgpui::div(uid()).flex_col().w(width).min_w(0).flex_shrink_0().gap(14).p(inset)
        .rounded(16).border_1().border_color(th.border_subtle).bg(lerp_rgba(th.bg_canvas,th.bg_surface,0.38))
        .overflow_hidden().accessible(kgpui::Role.Group);
    let _=ui.container(parent,if height>0 { card.h(height) } else { card },heading) { u,panel =>
        let _=u.container(panel,kgpui::div(uid()).flex_row().items_center().gap(8).w_full().h(32).min_w(0).flex_shrink_0()) { v,row =>
            let _=v.container(row,kgpui::div(picker).flex_row().items_center().h(32).min_w(0).flex_1().gap(7).px(5)
                .rounded(8).hover(th.bg_hover).aria_selected(menu).focus_visible(th.focus_ring).on_click(picker),heading) { w,trigger =>
                let _=el_icon(w,trigger,if scope.sid>0 { ICON_CHAT } else { ICON_FOLDER },16,th.ink_secondary);
                let _=el_label_grow(w,trigger,heading,15,th.ink_primary,560);
                let _=el_icon(w,trigger,if menu { ICON_CHEVRON_UP } else { ICON_CHEVRON_DOWN },13,th.ink_muted);
            };
            if tree>0 {
                if playable && app.studio_edit.slot<0 {
                    let test=AUDIT_PLAY+slot;
                    app.studio_targets.push(StudioTarget {test,scope.project,scope.sid,tree});
                    let test_label=tr(zh,"自动试玩","Playtest");
                    if inner>=635 { let _=el_pill_btn(v,row,test_label,ICON_CHECKS,th,test,false,false,28,test_label,test); }
                    else { let _=el_icon_btn(v,row,ICON_CHECKS,th,test,false,27,15,test_label,test); }
                    let tune=STUDIO_TUNE+slot;
                    let name=tr(zh,"调整参数","Tune");
                    if inner>=580 { let _=el_pill_btn(v,row,name,ICON_SLIDERS,th,tune,false,tuning,28,name,tune); }
                    else { let _=el_icon_btn(v,row,ICON_SLIDERS,th,tune,tuning,27,15,name,tune); }
                }
                studio_game_button(v,row,app,th,STUDIO_PLAY+slot,tree,inner>=440);
                if app.studio_edit.slot<0 {
                    let label=tr(zh,"分派任务","Delegate");
                    if inner<396 { let _=el_icon_btn(v,row,ICON_PLUS,th,assign,false,27,15,label,assign); }
                    else { let _=el_pill_btn(v,row,label,ICON_PLUS,th,assign,app.crew_split==1 && !playable,false,28,label,assign); }
                }
            }
        };
        let content=kgpui::div(STUDIO_SCROLL+slot+(if menu { 4 } else { 0 })).flex_col().gap(14).w_full().min_w(0);
        let pane=u.child(panel,if height>0 { content.flex_1().min_h(0).track_scroll().overflow_hidden() } else { content.flex_shrink_0() });
        if editing { studio_inline_editor(u,pane,app,th,inner); }
        else if menu { studio_choices(u,pane,app,th,scope); }
        else if tuning {
            studio_tune_build(u,pane,app,th,inner);
            studio_audit_card(u,pane,app,th,slot,scope,tree,inner);
        }
        else {
            if playable { studio_audit_card(u,pane,app,th,slot,scope,tree,inner); }
            let show_game=playable && app.studio_scenes[slot].tree==tree && app.studio_scenes[slot].mode>=0;
            if show_game && (items.len==0 || (selected<0 && app.crew_split<=2)) {
                studio_scene_card(u,pane,app,th,slot,scope,inner,items.len==0);
            }
            if items.len==0 && !show_game {
                let _=u.container(pane,kgpui::div(uid()).flex_col().items_center().justify_center().gap(9).h(145).w_full().px(10)) { v,empty =>
                    let _=el_icon(v,empty,if scope.project<0 { ICON_SPLIT_V } else { ICON_FORK },23,th.ink_muted);
                    let hint=if scope.project<0 { tr(zh,"项目或会话可以在这里并排显示","Choose a project or chat to monitor here") }
                        else { tr(zh,"分派第一组任务","Delegate your first tasks") };
                    let _=el_nowrap(v,empty,hint,14,th.ink_primary,520);
                    if scope.project>0 {
                        let _=el_text(v,empty,tr(zh,"每行一个任务，确认后并行执行。","Enter one task per line and review before running."),13,th.ink_muted);
                    }
                };
            } else if items.len>0 {
                studio_summary(u,pane,app,th,items,inner);
                let side=inner>=900 && selected>=0;
                let flow_w=if side { inner-352 } else { inner };
                let layout=kgpui::div(uid()).w_full().flex_shrink_0().gap(14).min_w(0);
                let area=u.child(pane,if side { layout.flex_row().items_start() } else { layout.flex_col() });
                if selected>=0 && !side { studio_inspector(u,area,app,th,items[selected],inner,slot); }
                let graph=u.child(area,kgpui::div(uid()).w(flow_w).min_w(0).flex_col().gap(12).flex_shrink_0());
                let hidden=studio_flow(u,graph,app,th,items,flow_w,slot,selected,limit);
                if hidden>0 && limit<STUDIO_STRIDE {
                    let next=STUDIO_MORE+slot;
                    let _=el_pill_btn(u,graph,str(tr(zh,"显示更多","Show more")," · ",hidden),0,th,next,false,false,28,"Show more",next);
                }
                if side {
                    let detail=u.child(area,kgpui::div(uid()).w(338).min_w(0).flex_col().flex_shrink_0());
                    if detail>=0 { studio_inspector(u,detail,app,th,items[selected],338,slot); }
                }
            }
        }
    };
}

fn studio_grid(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    app.studio_targets.clear();
    play_inbox(ui,parent,app,th,width);
    var panels:CrewScope[>..<]=[];
    crew_panels(app,panels);
    let columns=if panels.len>1 && width>=744 { 2 } else { 1 };
    let size=(width-14*(columns-1))/columns;
    let height:f32=if panels.len==1 { 0.0 } else if columns==1 { max(345.0,min(530.0,app.viewport_h-HEADER_H-120.0)) } else if panels.len==4 {
        max(284.0,(app.viewport_h-HEADER_H-148.0)/2)
    } else { max(360.0,app.viewport_h-HEADER_H-126.0) };
    var slot=0;
    while slot<panels.len {
        let row=ui.child(parent,kgpui::div(uid()).w_full().flex_row().items_start().gap(14).min_w(0).flex_shrink_0());
        if row<0 { return; }
        for _ in columns {
            studio_panel(ui,row,app,th,panels[slot],slot,size,height);
            slot++;
        }
    }
}
