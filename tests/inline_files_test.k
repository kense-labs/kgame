import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import os;
import kgame from "..";

fn check(value:bool,reason:const u8[:]) { if !value { abort(reason); } }
fn press(name:const u8[:]) {
    let e=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode(name) as i32,down:true,..};
    check(kgame::editor_edit_events(kgame::ED_COMPOSER,[e]),name);
}
fn link_key(app:kgame::AppState&,name:const u8[:]) -> bool {
    let event=gfx::Event {kind:gfx::EVENT_KEY,scancode:gfx::scancode(name) as i32,down:true,..};
    let routed=kgame::inline_route(app,event);
    let handled=kgame::inline_event(app,event,true,100);
    check(routed==handled,"desktop traversal and keyboard handler disagree");
    handled
}
fn select(a:i64,b:i64) { check(kgame::ed_composer.select_range(a,b),"select"); }
fn mark(app:kgame::AppState&,path:const u8[:]) {
    let at=kgame::ed_composer.selection.cursor;
    check(kgame::insert_file_reference(app,path,at,at,100),"insert reference");
}
fn layout(app:kgame::AppState&,tree:kgpui::Tree&,scene:kgpui::Scene&,book:kgame::FontBook&,w:f32,h:f32) {
    var elements=kgpui::Elements {..};
    var state=kgpui::State {..};
    kgame::paint_clear();
    kgame::reset_frame_uids();
    let th=kgame::dark_theme();
    check(elements.render_elements(tree,state,kgpui::Rect {0,0,w,h}) { u =>
        let root=u.child(-1,kgpui::div(1).size_full().flex_col());
        let _=kgame::el_editor_box(u,root,kgame::ED_COMPOSER,app,th,"",h,15,kgame::rgba(0,0,0,0),false);
        let _=u.measure_fonts(book.ui_faces,14,1);
    },"editor tree");
    scene.reset();
    let rect=kgame::element_rect(tree,9200+kgame::ED_COMPOSER);
    let box=kgame::editor_inset(kgame::ED_COMPOSER,rect,24);
    kgame::paint_editor_by_id(app,kgame::ED_COMPOSER,book.ui_faces,scene,box,box,
        15,24,th.ink_primary.ink,th.ink_muted.ink,th.codex_accent.ink,"",true,true);
}
fn main() {
    let root=str("/tmp/kgame-inline-",getpid(),"-",time_ns());
    let nested=str(root,"/folder");
    let path="folder/说明 one.k";
    let full=str(root,"/",path);
    check(make_dir(root) && make_dir(nested) && write_file(full,"fn hello() {}"),"fixture");
    defer {
        let _=delete_file(full);
        let _=delete_dir(nested);
        let _=delete_dir(root);
    }
    kgame::init_editors();
    var app=kgame::AppState {..};
    app.next_id=900;
    app.active_worktree_id=101;
    app.viewport_w=1100; app.viewport_h=800;
    app.worktrees.push(kgame::WorktreeInfo {id:101,path:app.put_txt(root),..});
    for sid in [11,12] { app.sessions.push(kgame::SessionInfo {id:sid,worktree_id:101,..}); }
    let first=kgame::ensure_pane_tab(app,0,kgame::PaneKind.Chat,"One",kgame::ProviderKind.Anthropic,11,-1);
    kgame::editor_set(kgame::ED_COMPOSER,"前🙂 ");
    mark(app,path);
    let original="前🙂 @\"folder/说明 one.k\" ";
    check(kgame::inline_runs.len==1 && kgame::ed_composer.text==original,"full quoted path");
    let end=kgame::ed_composer.selection.cursor;
    press("Left"); check(kgame::ed_composer.selection.cursor==3,"left entered path");
    press("Right"); check(kgame::ed_composer.selection.cursor==end,"right entered path");
    press("Backspace");
    check(kgame::ed_composer.text=="前🙂 " && kgame::inline_runs.len==0,"backspace did not remove whole mark");
    check(kgame::ed_composer.undo(),"undo deletion");
    kgame::inline_sync(app);
    check(kgame::inline_runs.len==1 && kgame::ed_composer.text==original,"undo did not restore mark");
    check(kgame::ed_composer.redo(),"redo deletion");
    kgame::inline_sync(app);
    check(kgame::inline_runs.len==0 && kgame::ed_composer.undo(),"redo left active mark");
    kgame::inline_sync(app);
    press("Left"); press("Delete");
    check(kgame::ed_composer.text=="前🙂 " && kgame::ed_composer.undo(),"Delete crossed token");
    kgame::inline_sync(app);
    select(0,0);
    let input=gfx::Event {kind:gfx::EVENT_TEXT,codepoint:65,..};
    check(kgame::editor_edit_events(kgame::ED_COMPOSER,[input,input]) && kgame::inline_runs[0].first==5,
        "offset did not follow insertion");
    check(kgame::ed_composer.undo(),"batch edit no longer undoes together");
    kgame::inline_sync(app);
    check(kgame::inline_runs[0].first==3 && kgame::ed_composer.text==original,"undo failed to restore offset");
    kgame::out_line("PASS UTF-8 quoted path, atomic arrows and deletion, batched typing, undo and redo");

    let _=kgame::ensure_pane_tab(app,0,kgame::PaneKind.Chat,"Two",kgame::ProviderKind.Anthropic,12,-1);
    kgame::editor_set(kgame::ED_COMPOSER,original);
    kgame::inline_sync(app);
    check(kgame::inline_runs.len==0,"plain @ text became a reference");
    app.active_tab_g0=first;
    kgame::bind_composer(app,11);
    check(kgame::inline_runs.len==1 && kgame::ed_composer.text==original,"draft lost its reference");
    select(end,end);
    var book=kgame::FontBook {..};
    kgame::load_system_fonts(book);
    var tree=kgpui::Tree {..};
    var scene=kgpui::Scene {..};
    layout(app,tree,scene,book,360,100);
    check(!link_key(app,"Return") && !link_key(app,"Space"),"normal submission or typing intercepted");
    check(link_key(app,"Tab") && kgame::inline_focused(app),"Tab did not focus link");
    layout(app,tree,scene,book,360,100);
    var outline=false;
    for cmd in scene.commands {
        match cmd.paint {
            Stroke stroke => { if stroke.width==1 && stroke.radius==4 { outline=true; } },
            _ => {},
        }
    }
    check(outline && link_key(app,"Escape") && !kgame::inline_focused(app) &&
        !link_key(app,"Return"),"visible focus, Escape and submission");
    for i in 0..2 {
        let del=if i==0 { "Backspace" } else { "Delete" };
        check(link_key(app,"Tab") && link_key(app,del) && kgame::ed_composer.text=="前🙂 ","focused delete");
        kgame::inline_sync(app);
        check(kgame::ed_composer.undo(),"undo keyboard delete");
        layout(app,tree,scene,book,360,100);
        check(kgame::inline_runs.len==1 && kgame::ed_composer.text==original,"restored keyboard link");
    }
    for i in 0..2 {
        let open=if i==0 { "Return" } else { "Space" };
        check(link_key(app,"Tab") && link_key(app,open) && app.editor_doc>=0 &&
            app.txt(app.editor_file_path)==path && app.messages.len==0,"focused keyboard activation");
        let text=gfx::Event {kind:gfx::EVENT_TEXT,codepoint:if open=="Space" { 32 } else { 13 },..};
        check(kgame::inline_event(app,text,true,101),"stray text after activation");
        app.active_tab_g0=first;
        app.active_editor_id=kgame::ED_COMPOSER;
        layout(app,tree,scene,book,360,100);
    }
    select(0,0);
    check(!link_key(app,"Tab"),"Tab away from a link");
    select(end,end);
    kgame::out_line("PASS adjacent Tab focus, focus ring, Enter/Space activation, undo, Escape and normal typing");
    check(kgame::ed_composer.insert_text("\nA long prefix to force wrapping "),"hard break");
    mark(app,path);
    check(kgame::inline_runs.len==2,"second reference");
    layout(app,tree,scene,book,164,220);
    check(kgame::tl_composer.lines.len>2 && kgame::inline_painted==kgame::ed_composer.revision,"soft and hard wrap");
    check(!kgame::str_contains_ci(scene.bytes,"folder") && kgame::str_contains_ci(scene.bytes,"说明 one.k"),
        "painted underlying path or missing basename");
    var icons=0;
    for cmd in scene.commands {
        match cmd.paint {
            Asset a => { if a.key==kgame::ICON_KEY_BASE+kgame::ICON_FILE { icons++; } },
            _ => {},
        }
    }
    check(icons==2,"icon count");
    for r in kgame::inline_runs {
        var intact=false;
        for ln in kgame::tl_composer.lines {
            if ln.start<=r.first && ln.end>=r.last {
                intact=kgame::tl_composer.line_x(ln,r.last)-kgame::tl_composer.line_x(ln,r.first)>=r.width-0.1;
            }
        }
        check(intact,"wrapped inside a reference");
    }
    let committed=kgame::tl_composer.revision;
    check(kgame::ed_composer.compose("拼"),"compose next to reference");
    layout(app,tree,scene,book,164,220);
    check(kgame::tl_composer.revision==committed && kgame::inline_painted==committed && kgame::ed_composer.composing &&
        kgame::inline_hit(app,tree,50,12)<0,"IME preview mutated committed layout or became clickable");
    kgame::ed_composer.cancel_composition();
    layout(app,tree,scene,book,164,220);
    check(kgame::inline_painted==kgame::ed_composer.revision && !kgame::str_contains_ci(scene.bytes,"folder"),
        "cancelled composition lost basename layout");
    kgame::out_line("PASS draft ownership, manual text, file icon and basename, hard and soft wraps");

    layout(app,tree,scene,book,164,50);
    let run=kgame::inline_runs[1];
    let pos=kgame::tl_composer.caret_rect(kgpui::Caret {run.first,false});
    let box=kgame::editor_inset(kgame::ED_COMPOSER,kgame::element_rect(tree,9200+kgame::ED_COMPOSER),24);
    let x=box.x+pos.x+run.width/2;
    let y=box.y+pos.y+12-kgame::composer_scroll.y;
    check(kgame::composer_scroll.y>0 && kgame::inline_hit(app,tree,x,y)==1,"scrolled hit point");
    check(kgame::inline_hover(app,tree,x,y,100) && kgame::inline_hover(app,tree,x,y,160) &&
        kgame::inline_mix>0 && kgame::inline_mix<1,"hover transition");
    check(!kgame::inline_pointer(app,tree,box.x+pos.x+run.width+2,y,90),"click outside reference");
    app.active_worktree_id=102;
    check(!kgame::inline_pointer(app,tree,x,y,100),"other worktree hit");
    app.active_worktree_id=101;
    check(kgame::inline_pointer(app,tree,x,y,100) && app.editor_doc>=0 && app.txt(app.editor_file_path)==path,"click open file");
    kgame::release_documents(app);
    app.active_tab_g0=first;
    check(delete_file(full) && kgame::inline_pointer(app,tree,x,y,100) && app.toast_is_warning,"deleted reference should be inert");
    check(kgame::ed_composer.insert_text("newer") && !kgame::inline_pointer(app,tree,x,y,100),"stale frame hit");
    kgame::out_line("PASS clipped hit testing, hover, open, worktree, removed path and stale frame guards");
}
