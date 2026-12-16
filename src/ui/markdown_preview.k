namespace kwrok;
import kgpui;
import kgpui.desktop;
import math;
import std;

let MD_PREVIEW:i64=5210;
let MD_SOURCE:i64=5211;
let MD_MORE:i64=5212;
let MD_BACK:i64=5213;
let MD_FORWARD:i64=5214;
let MD_COPY_PATH:i64=5215;
let MD_COPY_TEXT:i64=5216;
let MD_PAGE_PREV:i64=5217;
let MD_PAGE_NEXT:i64=5218;
let GROK_POP_MARKDOWN:i64=11;
let MD_TOOLBAR:i64=74620000;
let MD_MORE_NODE:i64=74620001;
let MD_FILENAME:i64=74620002;
let MD_PAGE_NODE:i64=74620003;
let MD_BODY:i64=74621000;

// The editor owns all bytes and selections. The preview keeps only document
// indices, so following links never duplicates drafts or reloads a dirty file.
struct MarkdownPanel {
    owner:i64= -1, doc:i64= -1, preview:bool=false, tree:bool=false,
    docs:i64[32]=[0;32], index:i64= -1, count:i64=0,
    page:i64=0, offset:i64=0, revision:i64= -1,
}

fn markdown_path(path:const u8[:]) -> bool {
    for ext in [".md",".markdown",".mdx"] {
        if path.len>=ext.len && str_contains_ci(path[path.len-ext.len..],ext) { return true; }
    }
    false
}

fn markdown_current(app:AppState&) -> bool {
    app.markdown.owner==app.active_worktree_id && app.editor_doc>=0 &&
        app.editor_doc<app.documents.len && app.editor_doc==app.markdown.doc &&
        app.documents[app.editor_doc].path==app.editor_file_path
}

fn markdown_previewing(app:AppState&) -> bool {
    markdown_current(app) && app.markdown.preview && !find_is_active(app) && app.review_doc<0
}

fn markdown_opened(app:AppState&,path:const u8[:],preview:bool,tool:bool) {
    if app.markdown.owner!=app.active_worktree_id { app.markdown=MarkdownPanel {owner:app.active_worktree_id,..}; }
    if !markdown_path(path) { app.markdown.doc= -1; app.markdown.preview=false; return; }
    let di=app.editor_doc;
    let i=app.markdown.index;
    if i<0 || app.markdown.docs[i]!=di {
        if i+1==app.markdown.docs.len {
            for j in 1..app.markdown.docs.len { app.markdown.docs[j-1]=app.markdown.docs[j]; }
        } else { app.markdown.index++; }
        app.markdown.docs[app.markdown.index]=di;
        app.markdown.count=app.markdown.index+1;
    }
    app.markdown.doc=di;
    app.markdown.page=0;
    app.markdown.offset=0;
    app.markdown.revision=ed_code.revision;
    app.markdown.preview=preview && !ed_code.composing;
    if tool { app.markdown.tree=false; }
    if app.markdown.preview { close_find(app); app.text_drag.id=ED_NONE; }
}

fn markdown_active(app:AppState&) -> bool {
    app.top_view==TopView.Workspace && app.apps_panel_open && app.apps_tab==AppsTab.Files &&
        markdown_current(app) && !app.floating_terminal_open
}

// Keep a bounded set of shaped lines, even for a compressed export or a
// multi-megabyte source file. Prefer paragraph boundaries near the end.
fn markdown_page_end(text:const u8[:],start:i64) -> i64 {
    let limit=utf8_limit(text,start+131072);
    var rows=0;
    var line=start;
    var blank=start;
    for i in start..limit {
        if text[i]!='\n' { continue; }
        if i==line || (i==line+1 && text[line]=='\r') { blank=i+1; }
        line=i+1;
        rows++;
        if rows>=2048 { break; }
    }
    if rows<2048 && limit==text.len { return limit; }
    let end=if line>start { line } else { limit };
    if end<text.len && blank-start>(end-start)*3/4 { blank } else { end }
}

fn markdown_page(app:AppState&,next:bool) -> bool {
    if !markdown_previewing(app) || app.markdown.revision!=ed_code.revision { return false; }
    let text=ed_code.text[..];
    let start=app.markdown.offset;
    if next {
        let end=markdown_page_end(text,start);
        if end>=text.len { return false; }
        app.markdown.offset=end;
        app.markdown.page++;
    } else {
        if start<=0 { return false; }
        var prev=0;
        while true {
            let end=markdown_page_end(text,prev);
            if end>=start { break; }
            prev=end;
        }
        app.markdown.offset=prev;
        app.markdown.page--;
    }
    true
}

fn markdown_action(app:AppState&,act:i64,now:i64) -> bool {
    if !markdown_active(app) || app.review_doc>=0 || ed_code.composing || ed_find.composing || ed_replace.composing { return false; }
    if act==MD_PAGE_PREV || act==MD_PAGE_NEXT { return markdown_page(app,act==MD_PAGE_NEXT); }
    if act==MD_MORE {
        grok_pop_open_kind(app,GROK_POP_MARKDOWN,now,app.editor_doc);
        return true;
    }
    if act==MD_BACK || act==MD_FORWARD {
        let prev=app.markdown.index;
        let i=prev+(if act==MD_BACK { -1 } else { 1 });
        if i<0 || i>=app.markdown.count { return false; }
        let di=app.markdown.docs[i];
        if di<0 || di>=app.documents.len { return false; }
        let path=str(app.txt(app.documents[di].path));
        let dir=active_worktree_dir(app);
        if !same_directory(dir,app.txt(app.documents[di].dir)) || !document_path_ok(dir,path) {
            show_toast(app,tr(app.zh_locale,"此文件已不可用","This file is no longer available"),true,now);
            return true;
        }
        app.markdown.index=i;
        let handled=open_document(app,path,0,1,now);
        if app.editor_doc!=di { app.markdown.index=prev; }
        return handled;
    }
    if act!=MD_PREVIEW && act!=MD_SOURCE { return false; }
    app.apps_compact_list=false;
    app.text_drag.id=ED_NONE;
    app.markdown.preview=act==MD_PREVIEW;
    if app.markdown.preview { close_find(app); }
    app.active_editor_id=if app.markdown.preview { ED_NONE } else { ED_CODE };
    app.editor_reveal=!app.markdown.preview;
    true
}

fn markdown_menu_choices(app:AppState&) {
    if app.markdown.index>0 { workspace_rows.push(MD_BACK); }
    if app.markdown.index+1<app.markdown.count { workspace_rows.push(MD_FORWARD); }
    workspace_rows.push(MD_COPY_PATH);
    if ed_code.text.len>0 && ed_code.text.len<=desktop::CLIPBOARD_LIMIT { workspace_rows.push(MD_COPY_TEXT); }
    if app.editor_file_dirty && app.editor_doc>=0 {
        let d=app.documents[app.editor_doc];
        if d.state!=DiskState.Unavailable && (d.state!=DiskState.Conflict || d.kept) { workspace_rows.push(ACT_SAVE_CODE_FILE); }
    }
}

fn markdown_menu_rows(ui:kgpui::Elements&,parent:i64,th:Theme,zh:bool) {
    for act in workspace_rows {
        let label=if act==MD_COPY_PATH { tr(zh,"复制相对路径","Copy Relative Path") }
            else if act==MD_COPY_TEXT { tr(zh,"复制 Markdown","Copy Markdown") }
            else if act==MD_BACK { tr(zh,"后退","Back") }
            else if act==MD_FORWARD { tr(zh,"前进","Forward") }
            else { tr(zh,"保存文件","Save File") };
        let icon=if act==MD_BACK { ICON_ARROW_LEFT } else if act==MD_FORWARD { ICON_ARROW_RIGHT }
            else if act==ACT_SAVE_CODE_FILE { ICON_CHECK } else { ICON_COPY };
        grok_pop_row(ui,parent,th,icon,label,"",false,act,label);
    }
}

fn markdown_menu_dispatch(app:AppState&,act:i64,now:i64) -> i64 {
    grok_pop_hide(app,now);
    if act==MD_BACK || act==MD_FORWARD || act==ACT_SAVE_CODE_FILE { return act; }
    if act!=MD_COPY_PATH && act!=MD_COPY_TEXT { return -1; }
    var bytes=if act==MD_COPY_PATH { str(app.txt(app.editor_file_path)) } else { str(ed_code.text) };
    let ok=bytes.len>0 && bytes.len<=desktop::CLIPBOARD_LIMIT && kgpui::clipboard_text_valid(bytes) && desktop::exchange_clipboard(true,bytes);
    show_toast(app,if ok { tr(app.zh_locale,"已复制","Copied") } else { tr(app.zh_locale,"复制失败","Copy failed") },!ok,now);
    0
}

// Keep the final filename visible, dropping whole ancestors from the left.
fn markdown_breadcrumb(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,w:f32) {
    let path=app.txt(app.editor_file_path);
    let name=path_basename(path);
    var available=w-project_text_width(name,14)-5;
    var start=path.len-name.len;
    while start>0 && available>16 {
        var prev=start-1;
        while prev>0 && path[prev-1]!='/' { prev--; }
        let need=project_text_width(path[prev..start-1],14)+16;
        if need>available { break; }
        start=prev;
        available-=need;
    }
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().flex_1().min_w(0).overflow_hidden(),path) { u,row =>
        var at=start;
        for i in start..path.len {
            if path[i]!='/' { continue; }
            let _=el_nowrap(u,row,path[at..i],14,th.ink_secondary,418);
            let _=el_icon(u,row,ICON_CHEVRON_RIGHT,16,th.ink_faint);
            at=i+1;
        }
        let _=u.child(row,kgpui::div(MD_FILENAME).min_w(0).text_size(14).font_weight(418).text_color(th.ink_primary).truncate(),name);
    };
}

fn markdown_toolbar(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,w:f32,tree_visible:bool) {
    let zh=app.zh_locale;
    let preview=markdown_previewing(app);
    let slim=w<330;
    let history=w>=420;
    let bar=kgpui::div(MD_TOOLBAR).flex_row().items_center().w_full().h(46).pl(if slim { 6 } else { 8 })
        .pr(if slim { 6 } else { 12 }).gap(if slim { 2 } else { 4 }).pt(1)
        .flex_shrink_0().overflow_hidden().border_b_1().border_color(th.border_subtle).bg(th.editor_surface);
    let _=ui.container(parent,bar,"Markdown file toolbar") { u,row =>
        if history {
            let _=el_icon_btn(u,row,ICON_ARROW_LEFT,th,if app.markdown.index>0 { MD_BACK } else { 0 },false,28,15.5,"Previous document");
            let _=el_icon_btn(u,row,ICON_ARROW_RIGHT,th,if app.markdown.index+1<app.markdown.count { MD_FORWARD } else { 0 },false,28,15.5,"Next document");
            let _=u.child(row,kgpui::div(uid()).w(4).flex_shrink_0());
        }
        let modes_w:f32=if slim { 56 } else if zh { 106 } else { 132 };
        markdown_breadcrumb(u,row,app,th,w-modes_w-(if history { 72 } else { 0 })-(if slim { 110 } else { 125 }));
        if app.editor_file_dirty {
            let _=u.child(row,kgpui::div(uid()).w(6).h(6).flex_shrink_0().rounded_full().bg(th.needs_you),"","Modified");
        }
        let _=u.container(row,kgpui::div(uid()).w(modes_w).flex_shrink_0().flex_row().items_center()) { v,modes =>
            for act in [MD_PREVIEW,MD_SOURCE] {
                let active=(act==MD_PREVIEW)==preview;
                let label=if act==MD_PREVIEW { tr(zh,"预览","Preview") } else { tr(zh,"源代码","Source") };
                let width:f32=if slim { 28 } else if !zh { 66 } else if act==MD_PREVIEW { 46 } else { 60 };
                let ink=if active { th.ink_primary } else { th.ink_muted };
                let fill=if th.dark { c_rgb(0x2a2a2a) } else { th.bg_tab_active };
                let btn=kgpui::div(uid()).flex_row().items_center().justify_center().w(width).h(24).rounded_full().flex_shrink_0()
                    .bg(if active { fill } else { rgba(0,0,0,0) }).hover(th.bg_hover).pressed(th.bg_active)
                    .accessible(kgpui::Role.Tab).aria_selected(active).on_click(act).focus_visible(th.focus_ring);
                let _=v.container(modes,btn,label) { a,b =>
                    if slim { let _=el_icon(a,b,if act==MD_PREVIEW { ICON_BOOK } else { ICON_CODE },15,ink); }
                    else { let _=el_nowrap(a,b,label,14,ink,418); }
                };
            }
        };
        let _=el_icon_btn(u,row,ICON_MORE_H,th,MD_MORE,grok_pop.kind==GROK_POP_MARKDOWN,28,15.5,"Document actions",MD_MORE_NODE);
        let _=el_icon_btn(u,row,ICON_SEARCH,th,ACT_FIND,find_is_active(app),28,15.5,"Find in File");
        let _=el_icon_btn(u,row,ICON_SIDEBAR_LEFT,th,ACT_APPS_TOGGLE_FILES_TREE,tree_visible,28,15.5,"Toggle Files Tree");
    };
}

fn markdown_body(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,w:f32) {
    if app.markdown.revision!=ed_code.revision {
        app.markdown.page=0;
        app.markdown.offset=0;
        app.markdown.revision=ed_code.revision;
    }
    let start=app.markdown.offset;
    let text=ed_code.text[..];
    let end=markdown_page_end(text,start);
    let id=if start==0 { MD_BODY+app.editor_doc } else { MD_PAGE_NODE+app.markdown.page%2 };
    let scroll=kgpui::div(id).track_scroll().flex_col().items_center()
        .flex_1().w_full().min_w(0).min_h(0).overflow_hidden();
    let _=ui.container(parent,scroll,"Markdown preview") { u,view =>
        let content=min(764.0,max(40.0,w-32));
        let _=u.container(view,kgpui::div(uid()).flex_col().w(content).min_w(0).flex_shrink_0().pt(32).pb(24)) { v,col =>
            chat_begin(REVIEW_CHAT_LANE);
            review_note_body(v,col,app,th,app.focused_group,text[start..end],content+18);
            chat_end(REVIEW_CHAT_LANE);
        };
    };
    if start>0 || end<text.len {
        let _=ui.container(parent,kgpui::div(uid()).flex_row().w_full().h(36).items_center().justify_center()
            .gap(8).border_t_1().border_color(th.border_subtle).flex_shrink_0()) { u,row =>
            let _=el_icon_btn(u,row,ICON_ARROW_LEFT,th,if start>0 { MD_PAGE_PREV } else { 0 },false,28,14,"Previous page");
            let _=el_nowrap(u,row,str(app.markdown.page+1),13,th.ink_secondary,418);
            let _=el_icon_btn(u,row,ICON_ARROW_RIGHT,th,if end<text.len { MD_PAGE_NEXT } else { 0 },false,28,14,"Next page");
        };
    }
}
