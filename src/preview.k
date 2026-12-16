namespace kgame;
import kgpui;
import kgpui.macos;
import ffi;
import os;
import slice_pool;
import std;
import math;

// These formats can contain arbitrary binary data. Even an all-ASCII PDF
// must bypass the editable UTF-8 buffer and its automatic saves.
fn native_preview_format(path:const u8[:]) -> bool {
    let name=path_basename(path);
    for suffix in [".pdf",".doc",".docx",".xls",".xlsx",".ppt",".pptx",".rtf",".odt",".ods",".odp",".pages",".numbers"] {
        if name.len>suffix.len && str_contains_ci(name[name.len-suffix.len..],suffix) { return true; }
    }
    false
}

// Dispatch only explicit document opens. Session restore and file watching
// use the text loader separately and cannot present a Quick Look window.
fn preview_local_document<F>(app:AppState&,rel:const u8[:],now:i64) -> bool {
    let wi=find_worktree_idx(app,app.active_worktree_id);
    let dir=if wi>=0 { str(app.txt(app.worktrees[wi].path)) } else { str("") };
    var base:u8[>..]=[];
    var full:u8[>..]=[];
    if app.active_worktree_id>0 && dir.len>0 && dir[0]=='/' && native_preview_format(rel) &&
       document_path_ok(dir,rel) && realpath(dir,base) && realpath(str(dir,"/",rel),full) &&
       (base=="/" || str_starts_with(full,str(base,"/"))) && kgpui::valid_utf8(full) &&
       native_preview_format(full) && F(full[..],app.active_worktree_id) { return true; }
    show_toast(app,tr(app.zh_locale,"无法预览文档，请检查文件和访问权限","Cannot preview this document. Check the file and its permissions."),true,now);
    true
}

// QLPreviewView accepts a local NSURL and renders it asynchronously inside
// kgame. No conversion, temporary copy or external application is involved.
extern ptr fn preview_panel_init(fp:u64,obj:u64,sel:u64,rect:macos::AXRect,style:u64,backing:u64,delay:i8) -> u64;
extern ptr fn preview_view_init(fp:u64,obj:u64,sel:u64,rect:macos::AXRect,style:u64) -> u64;
var preview_framework:u64=0;
var preview_window:u64=0;
var preview_owner:i64= -1;

fn document_preview_focused() -> bool {
    if preview_window==0 { return false; }
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    let app=macos::get(macos::cls("NSApplication"),"sharedApplication");
    macos::get(app,"keyWindow")==preview_window
}

fn close_document_preview() {
    if preview_window==0 { return; }
    let win=preview_window;
    preview_window=0;
    preview_owner= -1;
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    macos::notify0(macos::system.msg,win,macos::selector("close"));
    macos::notify0(macos::system.msg,win,macos::selector("release"));
}

fn show_document_preview(full:const u8[:],owner:i64) -> bool {
    let host=sdl::cocoa_window();
    if host==0 || !macos::load_appkit() { return false; }
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    if preview_framework==0 {
        preview_framework=ffi::dlopen("/System/Library/Frameworks/QuickLookUI.framework/QuickLookUI");
    }
    if preview_framework==0 || macos::cls("QLPreviewView")==0 { return false; }
    let url=macos::call(macos::cls("NSURL"),"fileURLWithPath:",macos::string(full));
    let screen=macos::get(host,"screen");
    if url==0 || screen==0 { return false; }
    let msg=macos::system.msg;
    let bounds=macos::ax_rect(msg,screen,macos::selector("visibleFrame"));
    let frame=macos::AXRect {0,0,min(920.0,bounds.w*0.84),min(780.0,bounds.h*0.84)};
    // Titled, closable, resizable NSPanel with buffered backing.
    let win=preview_panel_init(msg,macos::get(macos::cls("NSPanel"),"alloc"),
        macos::selector("initWithContentRect:styleMask:backing:defer:"),frame,11,2,0);
    if win==0 { return false; }
    macos::set_value(win,"setReleasedWhenClosed:",0);
    let view=preview_view_init(msg,macos::get(macos::cls("QLPreviewView"),"alloc"),
        macos::selector("initWithFrame:style:"),frame,0);
    if view==0 { macos::notify0(msg,win,macos::selector("release")); return false; }
    defer macos::notify0(msg,view,macos::selector("release"));
    close_document_preview();
    preview_window=win;
    preview_owner=owner;
    macos::set_value(win,"setTitle:",macos::string(path_basename(full)));
    macos::set_value(win,"setContentView:",view);
    macos::set_value(view,"setShouldCloseWithWindow:",1);
    macos::set_value(view,"setPreviewItem:",url);
    macos::notify0(msg,win,macos::selector("center"));
    macos::set_value(win,"makeKeyAndOrderFront:",0);
    true
}

// KGPUI owns the editable buffer. Parked documents only need immutable
// row and glyph positions. Cache those per pane and recycle them on reflow.
struct PreviewRow {
    start: i64, end: i64, width: f32, number: i64, plain: bool,
}
var preview_rows=slice_pool<PreviewRow> { .. };
var preview_bounds=slice_pool<i64> { .. };
var preview_offsets=slice_pool<f32> { .. };
var preview_styles=slice_pool<u8> { .. };
struct Preview {
    serial: i64 = -1,
    wrap: f32 = 0,
    mode: Grammar = Grammar.Plain,
    rows: PreviewRow[:] = preview_rows.items[..0],
    edges: i64[:] = preview_bounds.items[..0],
    positions: f32[:] = preview_offsets.items[..0],
    colors: u8[:] = preview_styles.items[..0],
}
var previews: Preview[PANE_LIMIT] = [Preview { .. };PANE_LIMIT];

fn release_preview(cache: Preview&) {
    preview_rows.free_slice(cache.rows);
    preview_bounds.free_slice(cache.edges);
    preview_offsets.free_slice(cache.positions);
    preview_styles.free_slice(cache.colors);
    cache=Preview { .. };
}

fn snapshot_layout(cache: Preview&, doc: Document, mode: Grammar, faces: const kgpui::TrueTypeFace[:], wrap: f32, size: f32, height: f32) {
    if cache.serial==doc.draft_serial && cache.wrap==wrap && cache.mode==mode { return; }
    release_preview(cache);
    var ed=kgpui::Editor { .. };
    var tl=kgpui::TextLayout { .. };
    if !ed.load_text(doc.draft) { return; }
    var widths: f32[128]=[0;128];
    let ok=tl.typeset(ed,wrap,height) { cluster =>
        cluster_advance(faces,cluster,size,widths)
    };
    if !ok { return; }
    var colors: u8[>..<]=[];
    token_styles(doc.draft,mode,colors);
    cache.rows=preview_rows.alloc_slice(tl.lines.len);
    cache.edges=preview_bounds.alloc_copy(ed.boundaries);
    cache.positions=preview_offsets.alloc_copy(tl.advances);
    cache.colors=preview_styles.alloc_copy(colors);
    var number=0;
    for i in tl.lines.len {
        let ln=tl.lines[i];
        let start=ln.start==0 || ed.hard_break(ln.start-1);
        if start { number++; }
        cache.rows[i]=PreviewRow { ln.start,ln.end,ln.width,if start { number } else { 0 },tl.measured_cells || tl.rtl[i] || colors.len==0 };
    }
    cache.serial=doc.draft_serial;
    cache.wrap=wrap;
    cache.mode=mode;
}

fn paint_preview(app: AppState&, group: i64, faces: const kgpui::TrueTypeFace[:],
                 scene: kgpui::Scene&, mask: kgpui::Rect, box: kgpui::Rect, size: f32,
                 height: f32, ink: kgpui::Color, muted: kgpui::Color) {
    let ti=find_tab_idx(app,active_tab_id_for_group(app,group));
    if ti<0 || app.tabs[ti].kind!=PaneKind.Editor { return; }
    let di=app.tabs[ti].file_idx;
    if di<0 || di>=app.documents.len { return; }
    let doc=app.documents[di];
    let mode=grammar_for(app.txt(doc.path));
    let previous=previews[group].rows.len;
    snapshot_layout(previews[group],doc,mode,faces,max(40.0,box.w),size,height);
    let cache=previews[group];
    if cache.rows.len!=previous { app.preview_relayout=true; }
    let first=clamp(((mask.y-box.y)/height) as! i64,0,cache.rows.len);
    for i in first..cache.rows.len {
        let y=box.y+i*height;
        if y>=mask.y+mask.h { break; }
        let ln=cache.rows[i];
        if ln.number>0 {
            let label=str(ln.number);
            scene.label(mask,kgpui::Rect {box.x-12-label.len*6,y,44,height},muted,label,10,true,false);
        }
        if ln.start==ln.end { continue; }
        if ln.plain {
            let text=doc.draft[cache.edges[ln.start]..cache.edges[ln.end]];
            scene.label(mask,kgpui::Rect {box.x,y,max(box.w,ln.width+4),height},ink,text,size,true,false);
        } else {
            paint_token_runs(doc.draft,cache.edges,cache.positions,kgpui::TextLine {ln.start,ln.end,ln.width},
                cache.colors,scene,mask,kgpui::Rect {box.x,y,box.w,height},size,ink,app.dark_mode);
        }
    }
}
