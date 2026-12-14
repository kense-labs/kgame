namespace kwrok;
import kgpui;
import kgpui.desktop;
import os;
import math;
import std;

let TAB_MENU_NODE: i64 = 9481;
let ACT_PIN_TAB: i64 = 630;
let ACT_COPY_TAB: i64 = 631;
let ACT_COPY_RELATIVE: i64 = 632;
let ACT_COPY_ABSOLUTE: i64 = 633;
let ACT_MOVE_RIGHT: i64 = 634;
let ACT_MOVE_DOWN: i64 = 635;
let ACT_CONTEXT_CLOSE: i64 = 636;

// Keep an opaque reference independent of tab order, runtime IDs and names.
// Only tabs whose ID was requested need a persistent reference.
fn ensure_tab_reference(app: AppState&, idx: i64) {
    if app.tabs[idx].reference.len==0 {
        let ref=str("t",time_ns(),"-",app.tabs[idx].id);
        app.tabs[idx].reference=app.put_txt(ref);
    }
}

fn tab_copy_text(app: AppState&, idx: i64, act: i64) -> u8[>..] {
    if idx<0 || idx>=app.tabs.len { return str(""); }
    if act==ACT_COPY_TAB {
        ensure_tab_reference(app,idx);
        return str("kworkTabId: ",app.txt(app.tabs[idx].reference));
    }
    let tab=app.tabs[idx];
    if tab.kind!=PaneKind.Editor || tab.file_idx<0 || tab.file_idx>=app.documents.len { return str(""); }
    let doc=app.documents[tab.file_idx];
    if act==ACT_COPY_ABSOLUTE { return str(app.txt(doc.dir),"/",app.txt(doc.path)); }
    str(app.txt(doc.path))
}

fn pin_tab(app: AppState&, idx: i64) {
    var tab=app.tabs[idx];
    tab.pinned=!tab.pinned;
    var at=idx;
    if tab.pinned {
        for i in 0..idx {
            let t=app.tabs[i];
            if t.group==tab.group && t.worktree_id==tab.worktree_id && !t.pinned { at=i; break; }
        }
        var i=idx;
        while i>at { app.tabs[i]=app.tabs[i-1]; i--; }
    } else {
        for i in idx+1..app.tabs.len {
            let t=app.tabs[i];
            if t.group==tab.group && t.worktree_id==tab.worktree_id && t.pinned { at=i; }
        }
        for i in idx..at { app.tabs[i]=app.tabs[i+1]; }
    }
    app.tabs[at]=tab;
}

fn open_tab_context(app: AppState&, tree: kgpui::Tree&, x: f32, y: f32) -> bool {
    if app.top_view!=TopView.Workspace || app.palette_open || app.create_modal_open || app.floating_terminal_open ||
       app.drag_target!=DragTarget.None || app.tab_drag.phase!=kgpui::DragPhase.Idle { return false; }
    let was_open=app.context_tab>0;
    close_popovers(app);
    for tab in app.tabs {
        if tab.worktree_id!=app.active_worktree_id { continue; }
        let r=element_rect(tree,TAB_NODE+tab.id);
        if r.w>0 && kgpui::inside(r,x,y) {
            app.context_tab=tab.id;
            app.context_point=kgpui::Point { x,y };
            app.tab_hint=TabHint { .. };
            return true;
        }
    }
    was_open
}

fn tab_context_action(app: AppState&, act: i64, now: i64) -> bool {
    let idx=find_tab_idx(app,app.context_tab);
    close_popovers(app);
    if idx<0 || app.tabs[idx].worktree_id!=app.active_worktree_id { return true; }
    let tab=app.tabs[idx];
    if act==ACT_PIN_TAB { pin_tab(app,idx); return true; }
    if act>=ACT_COPY_TAB && act<=ACT_COPY_ABSOLUTE {
        var text=tab_copy_text(app,idx,act);
        let ok=text.len>0 && desktop::exchange_clipboard(true,text);
        show_toast(app,if !ok { tr(app.zh_locale,"复制失败","Copy failed") }
            else if act==ACT_COPY_TAB { tr(app.zh_locale,"已复制标签 ID，可在 ⌘J 中粘贴","Tab ID copied. Paste it in ⌘J.") }
            else { tr(app.zh_locale,"路径已复制","Path copied") },!ok,now);
        return true;
    }
    if tab.pinned { return true; }
    if act==ACT_MOVE_RIGHT || act==ACT_MOVE_DOWN {
        let group=split_leaf(app,tab.group,act==ACT_MOVE_DOWN,now);
        if group>=0 { let _=relocate_tab(app,tab.id,group,-1,now); }
    }
    true
}

fn tab_menu_row(ui: kgpui::Elements&, parent: i64, th: Theme, label: const u8[:], icon: i64, act: i64, shortcut: const u8[:]="") {
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().gap(9).w_full().h(29).px(9).rounded(7)
        .hover(th.bg_hover).pressed(th.bg_active).accessible(kgpui::Role.MenuItem).on_click(act),label) { u, row =>
        let _=el_icon(u,row,icon,13,th.ink_secondary);
        let _=el_label_grow(u,row,label,FS_SMALL,th.ink_primary,500);
        if shortcut.len>0 { let _=el_nowrap(u,row,shortcut,FS_XS,th.ink_muted); }
    };
}

fn build_tab_context(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme) {
    let idx=find_tab_idx(app,app.context_tab);
    if idx<0 || app.tabs[idx].worktree_id!=app.active_worktree_id { return; }
    let tab=app.tabs[idx];
    let zh=app.zh_locale;
    let file=tab.kind==PaneKind.Editor;
    let height=78.0+(if file || tab.kind==PaneKind.Terminal { 62.0 } else { 0.0 })+(if tab.pinned { 0.0 } else { 100.0 });
    let left=clamp(app.context_point.x,8.0,app.viewport_w-228.0);
    let top=clamp(app.context_point.y+4,8.0,app.viewport_h-height-10);
    let p=app.motion.cur_create_tab_pop;
    let menu=kgpui::div(TAB_MENU_NODE).absolute().left(left).top(top-4*(1-p)).w(220).flex_col().p(6).gap(2).rounded(12)
        .bg(th.popover).border_1().border_color(th.border_strong).opacity(p).track_pointer().shadow_md().accessible(kgpui::Role.Menu);
    let _=ui.container(parent,menu,"Tab actions") { u, panel =>
        tab_menu_row(u,panel,th,if tab.pinned { tr(zh,"取消固定","Unpin tab") } else { tr(zh,"固定标签","Pin tab") },ICON_PIN,ACT_PIN_TAB);
        tab_menu_row(u,panel,th,tr(zh,"复制标签 ID","Copy tab ID"),ICON_COPY,ACT_COPY_TAB);
        if file {
            tab_menu_row(u,panel,th,tr(zh,"复制相对路径","Copy relative path"),ICON_FILE,ACT_COPY_RELATIVE);
            tab_menu_row(u,panel,th,tr(zh,"复制完整路径","Copy full path"),ICON_FOLDER,ACT_COPY_ABSOLUTE);
        }
        if tab.kind==PaneKind.Terminal {
            tab_menu_row(u,panel,th,tr(zh,"终端向右分屏","Split terminal right"),ICON_SPLIT_H,ACT_TERM_RIGHT,"⌘D");
            tab_menu_row(u,panel,th,tr(zh,"终端向下分屏","Split terminal down"),ICON_SPLIT_V,ACT_TERM_DOWN,"⇧⌘D");
        }
        if !tab.pinned {
            let _=u.child(panel,kgpui::div(uid()).w_full().h(1).my(2).bg(th.border_subtle));
            tab_menu_row(u,panel,th,tr(zh,"移到右侧新面板","Move to new pane on right"),ICON_SPLIT_H,ACT_MOVE_RIGHT);
            tab_menu_row(u,panel,th,tr(zh,"移到下方新面板","Move to new pane below"),ICON_SPLIT_V,ACT_MOVE_DOWN);
            tab_menu_row(u,panel,th,tr(zh,"关闭标签","Close tab"),ICON_CLOSE,ACT_CONTEXT_CLOSE);
        }
    };
}
