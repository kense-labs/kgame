namespace kwrok;
import kgpui;
import gfx;
import std;
import math;

let ACT_COMPOSER_MENU:i64=1800;
let ACT_COMPOSER_ITEM:i64=1801;
let ACT_COMPOSER_CLEAR:i64=1811;
let ACT_COMPOSER_DISMISS:i64=1812;
let ACT_COMPOSER_UP:i64=1813;
let ACT_COMPOSER_DOWN:i64=1814;
let COMPOSER_MENU:i64=9750;
let COMPOSER_ITEM:i64=9760;

struct ComposerMenu {
    open:bool=false, highlight:bool=false, owner:i64= -1, anchor:kgpui::Rect,
    previous:i64=ED_NONE, pty:bool=false, above:bool=false,
    motion:MenuMotion=MenuMotion {..},
    cursor:i64=0, revision:i64= -1, count:i64=0, rows:i64[10]=[0;10],
}
var composer_menu=ComposerMenu {..};

// Slots are stable across searches. A delayed AX press must never be
// reinterpreted as a different action at the same filtered row index.
fn composer_item_name(slot:i64,zh:bool) -> const u8[:] {
    if slot==0 { return tr(zh,"计划","Plan"); }
    if slot==7 { return tr(zh,"调试","Debug"); }
    if slot==8 { return tr(zh,"询问","Ask"); }
    if slot==9 { return "MCP"; }
    if slot==1 { return tr(zh,"多任务","Multitask"); }
    if slot==2 { return tr(zh,"提及文件","Mention file"); }
    if slot==6 { return tr(zh,"附加","Attach"); }
    if slot==3 { return tr(zh,"权限模式","Permission mode"); }
    if slot==4 { return tr(zh,"切换工作树","Switch worktree"); }
    tr(zh,"聊天设置","Chat settings")
}
fn composer_mode_color(th:Theme,slot:i64) -> kgpui::Rgba {
    if slot==0 { return th.amber; }
    if slot==1 { return if th.dark { c_rgb(0xad90ff) } else { c_rgb(0x6c48ca) }; }
    if slot==7 { return if th.dark { c_rgb(0xff606d) } else { c_rgb(0xb2293a) }; }
    if slot==8 { return if th.dark { c_rgb(0x52c692) } else { c_rgb(0x19714e) }; }
    th.ink_muted
}
fn composer_item_hint(slot:i64,zh:bool) -> const u8[:] {
    if slot==0 { return tr(zh,"生成实现计划","Create an implementation plan"); }
    if slot==1 { return tr(zh,"并行编排多个子智能体","Coordinate multiple agents in parallel"); }
    if slot==7 { return tr(zh,"找出问题的根本原因","Find the root cause of an issue"); }
    if slot==8 { return tr(zh,"回答问题，不进行编辑","Answer questions without editing"); }
    ""
}
fn composer_item_ax(slot:i64) -> const u8[:] {
    if slot==0 { return "Plan Mode"; }
    if slot==7 { return "Debug Mode"; }
    if slot==8 { return "Ask Mode"; }
    if slot==3 { return "Permission Mode"; }
    if slot==4 { return "Switch Worktree"; }
    if slot==5 { return "Chat Settings"; }
    composer_item_name(slot,false)
}
fn composer_menu_filter() {
    if composer_menu.revision==ed_search.revision { return; }
    composer_menu.revision=ed_search.revision;
    composer_menu.count=0;
    composer_menu.cursor=0;
    composer_menu.highlight=false;
    let q=trim_slice(ed_search.text);
    let aliases=["plan mode 计划 仅规划","multi task parallel 并行任务","mention file context 引用文件 上下文 @",
        "permissions access 执行权限","workspace branch 工作区 分支","preferences voice dictation 偏好 语音 听写","image images file documents 附件 图片 添加文件 文档",
        "debug mode troubleshoot bug 排查 根因 修复","ask mode read only 只读 提问 问答","tools servers 工具 服务器 配置"];
    // Show modes and context on the first page. Additional workspace and
    // settings shortcuts remain searchable by name in either language.
    for slot in [0,7,1,8,6,9,2,3,4,5] {
        if q.len==0 && slot>=2 && slot<=5 { continue; }
        if q.len>0 && !str_contains_ci(composer_item_name(slot,true),q) &&
           !str_contains_ci(composer_item_hint(slot,true),q) && !str_contains_ci(composer_item_hint(slot,false),q) &&
           !str_contains_ci(composer_item_name(slot,false),q) && !str_contains_ci(aliases[slot],q) { continue; }
        composer_menu.rows[composer_menu.count]=slot;
        composer_menu.count++;
    }
}
fn composer_menu_valid(app:AppState&) -> bool {
    let sid=composer_menu.owner;
    sid>=0 && sid==app.composer_session && sid==model_owner(app) && find_session_idx(app,sid)>=0 &&
        !app.model_menu_open && !app.permission_menu_open && !task_review_open(app,sid)
}
fn composer_menu_hide(app:AppState&,now:i64) {
    if !composer_menu.open { return; }
    composer_menu.open=false;
    let _=menu_step(composer_menu.motion,false,now,app.reduced_motion);
    if app.text_drag.id==ED_SEARCH { app.text_drag.id=ED_NONE; }
    if app.active_editor_id==ED_SEARCH && !app.palette_open && !tree_choice_open(app) {
        if app.composer_session==composer_menu.owner && app.top_view==TopView.Workspace {
            app.active_editor_id=composer_menu.previous;
            app.pty_focused=composer_menu.pty;
        } else { app.active_editor_id=ED_NONE; }
    }
}
fn composer_menu_close(app:AppState&) {
    composer_menu_hide(app,app.motion.now_ms);
}
fn composer_menu_tick(app:AppState&,now:i64) -> bool {
    if !composer_menu.open && composer_menu.motion.value==0 && !composer_menu.motion.opened { return false; }
    var changed=false;
    if composer_menu.open {
        if !composer_menu_valid(app) { composer_menu_hide(app,now); changed=true; }
        else if composer_menu.revision!=ed_search.revision { composer_menu_filter(); changed=true; }
    }
    let old=composer_menu.motion.value;
    let moving=menu_step(composer_menu.motion,composer_menu.open,now,app.reduced_motion);
    changed || moving || old!=composer_menu.motion.value
}
fn composer_menu_move(delta:i64) {
    let n=composer_menu.count;
    if n>0 { composer_menu.highlight=true; composer_menu.cursor=(composer_menu.cursor+n+delta)%n; }
}
// Menu-local operations return 0. A positive result is handled by the normal
// action dispatcher after the menu releases the shared search editor.
fn composer_menu_dispatch(app:AppState&,act:i64,now:i64) -> i64 {
    if act==ACT_COMPOSER_MENU {
        if composer_menu.open { composer_menu_hide(app,now); return 0; }
        let sid=model_owner(app);
        if sid<0 || sid!=app.composer_session || find_session_idx(app,sid)<0 ||
           task_review_open(app,sid) || ed_composer.composing { return -1; }
        close_popovers(app);
        composer_menu.open=true;
        composer_menu.owner=sid;
        composer_menu.previous=app.active_editor_id;
        composer_menu.pty=app.pty_focused;
        composer_menu.above=false;
        for msg in app.messages {
            if msg.session_id==sid { composer_menu.above=true; break; }
        }
        app.active_editor_id=ED_SEARCH;
        app.pty_focused=false;
        app.text_drag.id=ED_NONE;
        editor_set(ED_SEARCH,"");
        composer_menu.revision= -1;
        composer_menu_filter();
        let _=menu_step(composer_menu.motion,true,now,app.reduced_motion);
        return 0;
    }
    if !composer_menu.open { return -1; }
    if !composer_menu_valid(app) { composer_menu_hide(app,now); return 0; }
    if act==ACT_COMPOSER_DISMISS || act==ACT_CLOSE_MODALS || act==ACT_CLOSE_POPOVERS {
        composer_menu_hide(app,now);
        return 0;
    }
    if act==ACT_FOCUS_ED_BASE+ED_SEARCH { app.active_editor_id=ED_SEARCH; return 0; }
    if act==ACT_COMPOSER_CLEAR {
        editor_set(ED_SEARCH,"");
        composer_menu_filter();
        return 0;
    }
    composer_menu_filter();
    if act==ACT_COMPOSER_UP || act==ACT_COMPOSER_DOWN {
        composer_menu_move(if act==ACT_COMPOSER_UP { -1 } else { 1 });
        return 0;
    }
    let slot=act-ACT_COMPOSER_ITEM;
    if slot<0 || slot>=composer_menu.rows.len || ed_search.composing { return -1; }
    for i in 0..composer_menu.count {
        if composer_menu.rows[i]!=slot { continue; }
        let si=find_session_idx(app,composer_menu.owner);
        let multi=if si>=0 && app.sessions[si].multitask { ACT_TASK_EXIT } else { ACT_MULTITASK };
        let actions=[ACT_PLAN_MODE,multi,ACT_MENTION,ACT_TOGGLE_PERM_MENU,ACT_JUMP,ACT_CHAT_SETTINGS,ACT_FILE_ADD,ACT_DEBUG_MODE,ACT_ASK_MODE,ACT_NAV_CUSTOMIZE];
        // Restore the prior editor before another picker snapshots its focus.
        composer_menu_hide(app,now);
        if slot==9 { app.customize_tab=1; }
        return actions[slot];
    }
    -1
}
fn composer_menu_action(app:AppState&,act:i64,now:i64) -> bool {
    let next=composer_menu_dispatch(app,act,now);
    if next<=0 { return next==0; }
    handle_action(app,next,now)
}
fn composer_menu_events(app:AppState&,tree:kgpui::Tree&,events:const gfx::Event[:],now:i64) -> bool {
    if !composer_menu.open { return false; }
    if !composer_menu_valid(app) { composer_menu_hide(app,now); return true; }
    composer_menu_filter();
    for e in events {
        if e.kind==gfx::EVENT_FOCUS_LOST { composer_menu_hide(app,now); return true; }
        if e.kind==gfx::EVENT_MOUSE_BUTTON && e.button==gfx::MOUSE_LEFT {
            if e.down {
                let _=text_pointer(app,tree,ED_SEARCH,ed_search,tl_search,e.x,e.y,max(1,e.clicks),(e.mods & gfx::MOD_SHIFT)!=0);
            } else if app.text_drag.id==ED_SEARCH { app.text_drag.id=ED_NONE; }
        }
        if e.kind==gfx::EVENT_MOUSE_MOTION {
            if app.text_drag.id==ED_SEARCH { let _=drag_text(app,tree,e.x,e.y); }
            else {
                for i in 0..composer_menu.count {
                    if hit_element_bounds(tree,COMPOSER_ITEM+composer_menu.rows[i],e.x,e.y) { composer_menu.highlight=true; composer_menu.cursor=i; break; }
                }
            }
        }
        if e.kind==gfx::EVENT_MOUSE_WHEEL && e.y!=0 { composer_menu_move(if e.y>0 { -1 } else { 1 }); continue; }
        let key=e.kind==gfx::EVENT_KEY && e.down;
        let sc=e.scancode;
        if key && !ed_search.composing {
            if sc==gfx::scancode("Escape") { composer_menu_hide(app,now); return true; }
            if sc==gfx::scancode("Up") || sc==gfx::scancode("Down") {
                composer_menu_move(if sc==gfx::scancode("Up") { -1 } else { 1 });
                continue;
            }
            if sc==gfx::scancode("Return") || sc==gfx::scancode("KP Enter") {
                if composer_menu.count>0 {
                    return composer_menu_action(app,ACT_COMPOSER_ITEM+composer_menu.rows[composer_menu.cursor],now);
                }
                continue;
            }
        }
        if key || e.kind==gfx::EVENT_TEXT {
            let _=editor_edit_events(ED_SEARCH,[e]);
            composer_menu_filter();
        }
    }
    events.len>0
}

// The full unfiltered panel determines the edge, so typing a query cannot
// make a collision-flipped menu jump from one side of the composer to the other.
struct ComposerPlacement {
    box:kgpui::Rect, first:i64, end:i64, split:i64= -1,
}
fn composer_menu_placement(app:AppState&) -> ComposerPlacement {
    let m=composer_menu;
    let a=m.anchor;
    let above=max(0.0,a.y-16.0);
    let below=max(0.0,app.viewport_h-a.y-a.h-16.0);
    let up=if m.above { above>=263 || above>=below } else { below<263 && above>below };
    let room=min(320.0,if up { above } else { below });
    let width=min(a.w,app.viewport_w-16.0);
    let x=clamp(a.x,8.0,max(8.0,app.viewport_w-width-8));
    let cap=clamp(((room-71.0)/32.0) as! i64,1,composer_menu.rows.len);
    let start=clamp(m.cursor-cap+1,0,max(0,m.count-cap));
    let end=min(m.count,start+cap);
    var split= -1;
    for i in start+1..end {
        if composer_item_hint(m.rows[i-1],false).len>0 && composer_item_hint(m.rows[i],false).len==0 { split=i; }
    }
    let height:f32=58+max(1,end-start)*32+(if split>=0 { 13 } else { 0 });
    let y=clamp(if up { a.y-8-height } else { a.y+a.h+8 },8.0,max(8.0,app.viewport_h-height-8));
    ComposerPlacement {kgpui::Rect {x,y,width,height},start,end,split}
}
fn composer_menu_row(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,i:i64,si:i64,w:f32) {
    let s=app.sessions[si];
    let slot=composer_menu.rows[i];
    let current=if slot==0 { active_plan(s) } else if slot==7 { s.draft_mode==DraftMode.Debug }
        else if slot==8 { s.draft_mode==DraftMode.Ask } else { slot==1 && s.multitask };
    let hint=composer_item_hint(slot,app.zh_locale);
    let icons=[ICON_PLAN,ICON_TASKS,ICON_FILES,ICON_SHIELD,ICON_BRANCH,ICON_SETTINGS,ICON_PAPERCLIP,ICON_BUG,ICON_HELP,ICON_PLUG];
    let icon_ink=composer_mode_color(th,slot);
    let selected=i==composer_menu.cursor && (i!=0 || ed_search.text.len>0 || composer_menu.highlight);
    var item=kgpui::div(COMPOSER_ITEM+slot).flex_row().items_center().w_full().min_w(0).h(32)
        .gap(9).px(8).rounded(8).bg(if selected { th.bg_hover } else { rgba(0,0,0,0) })
        .hover(th.bg_hover).pressed(th.bg_active).accessible(kgpui::Role.MenuItem)
        .aria_selected(selected).aria_size_of_set(composer_menu.count).aria_position_in_set(i+1).on_click(ACT_COMPOSER_ITEM+slot);
    if hint.len>0 { item=item.aria_toggled(current); }
    let _=ui.container(parent,item,composer_item_ax(slot)) { u,row =>
        let _=el_icon(u,row,icons[slot],16,icon_ink);
        let label=composer_item_name(slot,app.zh_locale);
        if hint.len>0 && w>=270 {
            let _=el_nowrap(u,row,label,14,th.ink_primary,500);
            let _=el_label_grow(u,row,hint,14,th.ink_muted,418);
        } else {
            let _=el_label_grow(u,row,label,14,th.ink_primary,if current { 500 } else { 418 });
        }
        if current { let _=el_icon(u,row,ICON_CHECK,14,if slot==0 { th.amber } else if slot==1 { icon_ink } else { th.ink_primary }); }
        if slot==2 { let _=el_kbd(u,row,"@",th); }
        if slot==3 && w>=300 { let _=el_nowrap(u,row,permission_label(s.permission,app.zh_locale),FS_SMALL,th.ink_muted); }
        if slot==4 && w>=240 { let _=el_kbd(u,row,"⌘J",th); }
        if slot==3 || slot==4 || slot==9 { let _=el_icon(u,row,ICON_CHEVRON_RIGHT,13,th.ink_muted); }
    };
}
fn build_composer_menu(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    if !composer_menu.open && composer_menu.motion.value<=0.001 { return; }
    if !composer_menu_valid(app) || composer_menu.anchor.w<=0 { return; }
    if composer_menu.open { composer_menu_filter(); }
    let si=find_session_idx(app,composer_menu.owner);
    let place=composer_menu_placement(app);
    let b=place.box;
    let m=composer_menu;
    let p=m.motion.value;
    if m.open {
        var backdrop=kgpui::div(9751).absolute().left(0).top(0).size_full().on_click(ACT_COMPOSER_DISMISS,false);
        backdrop.cursor=kgpui::CursorStyle.Arrow;
        let _=ui.child(parent,backdrop,"","Dismiss composer actions");
    }
    var panel=kgpui::div(COMPOSER_MENU).absolute().left(b.x).top(b.y).w(b.w).h(b.h)
        .flex_col().min_w(0).px(6).pb(6).rounded(14).bg(th.popover).border_1().border_color(th.border_strong)
        .shadow_lg().opacity(p).centered_scale(if app.reduced_motion { 1.0 } else { 0.98+0.02*p })
        .track_pointer().accessible(kgpui::Role.Menu);
    panel.paint_only=!m.open;
    let _=ui.container(parent,panel,"Composer menu") { u,box =>
        let _=u.container(box,kgpui::div(9752).flex_row().items_center().w_full().h(44).px(4).gap(7)
            .border_b_1().border_color(th.border_subtle)) { v,bar =>
            let _=v.container(bar,kgpui::div(uid()).flex_col().flex_1().min_w(0).overflow_hidden()) { w,field =>
                let prompt=if b.w>=330 { tr(app.zh_locale,"搜索模式、上下文、设置...","Search modes, context and settings...") } else { tr(app.zh_locale,"搜索操作","Search actions") };
                let _=el_editor_box(w,field,ED_SEARCH,app,th,prompt,32,FS_BODY,rgba(0,0,0,0),false);
            };
            if ed_search.text.len>0 {
                let _=el_icon_btn(v,bar,ICON_CLOSE,th,ACT_COMPOSER_CLEAR,false,22,12,"Clear composer search",9753);
            }
            if place.end-place.first<m.count {
                let _=el_icon_btn(v,bar,ICON_ARROW_UP,th,ACT_COMPOSER_UP,false,22,12,"Previous composer action",9754);
                let _=el_icon_btn(v,bar,ICON_ARROW_DOWN,th,ACT_COMPOSER_DOWN,false,22,12,"Next composer action",9755);
            }
        };
        let _=u.child(box,kgpui::div(uid()).h(6));
        for i in place.first..place.end {
            if i==place.split {
                let _=u.container(box,kgpui::div(uid()).w_full().h(13).px(8).justify_center().flex_col()) { v,sep =>
                    let _=v.child(sep,kgpui::div(uid()).h(1).w_full().bg(th.border_subtle));
                };
            }
            composer_menu_row(u,box,app,th,i,si,b.w);
        }
        if m.count==0 {
            let _=u.container(box,kgpui::div(uid()).h(32).w_full().px(8).flex_row().items_center()) { v,row =>
                let _=el_label_grow(v,row,tr(app.zh_locale,"未找到匹配操作","No matching actions"),FS_BODY,th.ink_muted);
            };
        }
    };
}
