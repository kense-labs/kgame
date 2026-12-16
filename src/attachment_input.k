namespace kgame;
import kgpui;
import kgpui.macos;
import std;
import ffi;
import gfx;
import os;

// This layer queues local draft attachments only. Never open a file in a
// drag callback or read the general pasteboard during hover / frame updates.
fn file_input_error(app:AppState&,now:i64,zh:const u8[:],en:const u8[:]) -> bool {
    show_toast(app,tr(app.zh_locale,zh,en),true,now);
    true
}
fn file_input_full(app:AppState&,sid:i64,n:i64,now:i64) -> bool {
    if n<=ATTACHMENT_LIMIT-attachment_count(app,sid) { return false; }
    file_input_error(app,now,"每条消息最多 8 个附件","Up to 8 attachments per message")
}

// Finder may advertise a filename as text and a preview image alongside
// each file URL. Use the actual URLs once. Preserve normal text pastes.
fn file_input_item(app:AppState&,sid:i64,item:kgpui::ClipboardItem&,now:i64) -> bool {
    if sid<=0 || sid!=attachment_owner(app) || !item.valid_item() { return false; }
    var paths=0;
    var images=0;
    var text=false;
    for e in item.entries {
        match e.kind {
            Path => {
                if e.end-e.start<2 || item.bytes[e.start]!='/' {
                    return file_input_error(app,now,"请选择本机文件","Choose a local file");
                }
                paths++;
            },
            Text => { if e.end>e.start { text=true; } },
            _ => { images++; },
        }
    }
    if paths==0 && (text || images==0) { return false; }
    if file_input_full(app,sid,if paths>0 { paths } else { images },now) { return true; }
    for e in item.entries {
        let data=item.bytes[e.start..e.end];
        if e.kind==kgpui::ClipboardKind.Path {
            let _=attachment_path(app,sid,data,now);
        } else if paths==0 && e.kind!=kgpui::ClipboardKind.Text {
            let name=str(tr(app.zh_locale,"粘贴的图片 ","Pasted image "),app.file_serial+1,".",e.kind.image_extension());
            let _=attachment_image(app,sid,name,data,now);
        }
    }
    // A known attachment that was rejected (e.g. duplicate) is still handled.
    // Never fall through and also paste a textual path into the prompt.
    true
}

// Resolve the panel's selection as a batch. The panel owns all URLs, so
// copy each validated UTF-8 path before the autorelease pool is drained.
fn file_selected(app:AppState&,sid:i64,urls:u64,now:i64) -> bool {
    if sid<=0 || sid!=attachment_owner(app) { return false; }
    let n=macos::get(urls,"count");
    if n==0 || file_input_full(app,sid,n as i64,now) { return true; }
    var item=kgpui::ClipboardItem {..};
    for i in n {
        let url=macos::call(urls,"objectAtIndex:",i);
        let host=ffi::cstr(macos::get(macos::get(url,"host"),"UTF8String"));
        if macos::flag0(macos::system.msg,url,macos::selector("isFileURL"))==0 ||
            (host.len>0 && host!="localhost") ||
            !macos::append_path(macos::get(url,"path"),item,kgpui::DROP_BYTE_LIMIT) {
            return file_input_error(app,now,"无法读取所选文件路径","Could not read the selected file paths");
        }
    }
    file_input_item(app,sid,item,now)
}

// AppKit copies this LP64 stack block for asynchronous delivery on the
// main thread. It captures numbers only. A late completion must never
// dereference a released panel or enqueue files in a different chat.
struct FileSheet {
    panel:u64=0, serial:i64=0, sid:i64= -1, worktree:i64= -1, revision:i64= -1,
    done:bool=false, accepted:bool=false,
}
var file_sheet=FileSheet {..};
var file_sheet_serial:i64=0;
extern ptr fn file_begin_sheet(fp:u64,panel:u64,sel:u64,parent:u64,completion:u64);
export raw "kgame_attachment_panel_done" fn file_sheet_done(handler:u64,response:i64) {
    if file_sheet.panel==0 || file_sheet.done || ffi::load_u64(handler+32)!=(file_sheet.sid as u64) ||
       ffi::load_u64(handler+40)!=(file_sheet.serial as u64) { return; }
    file_sheet.accepted=response==1;
    file_sheet.done=true;
}
fn file_sheet_start(app:AppState&,sid:i64,panel:u64,parent:u64) -> bool {
    if panel==0 || parent==0 || sid<=0 || file_sheet.panel!=0 || sid!=attachment_owner(app) { return false; }
    var storage:u8[48]=[0;48];
    file_sheet_serial++;
    let handler=web_handler(storage,c_fn_ptr(file_sheet_done),sid,file_sheet_serial);
    if handler==0 { return false; }
    file_sheet=FileSheet {panel:macos::get(panel,"retain"),serial:file_sheet_serial,sid:sid,
        worktree:app.active_worktree_id,revision:ed_composer.revision,..};
    file_begin_sheet(macos::system.msg,panel,macos::selector("beginSheetModalForWindow:completionHandler:"),parent,handler);
    true
}
fn file_sheet_release() {
    let sheet=file_sheet;
    if sheet.panel==0 { return; }
    file_sheet=FileSheet {..};
    if !sheet.done { macos::notify1(macos::system.msg,sheet.panel,macos::selector("cancel:"),0); }
    macos::notify0(macos::system.msg,sheet.panel,macos::selector("release"));
}
fn file_sheet_poll(app:AppState&,now:i64) -> bool {
    if !file_sheet.done { return false; }
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    defer file_sheet_release();
    if !file_sheet.accepted || file_sheet.worktree!=app.active_worktree_id || file_sheet.sid!=attachment_owner(app) ||
       file_sheet.revision!=ed_composer.revision || app.github_login_open { return true; }
    let urls=macos::get(file_sheet.panel,"URLs");
    file_selected(app,file_sheet.sid,urls,now)
}

fn file_browse(app:AppState&,now:i64) -> bool {
    if file_sheet.panel!=0 { return true; }
    let sid=attachment_owner(app);
    if sid<=0 { return false; }
    if file_input_full(app,sid,1,now) { return true; }
    if !macos::load_appkit() { return file_input_error(app,now,"无法打开文件选择器","Could not open the file picker"); }
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    let parent=sdl::cocoa_window();
    if parent==0 || macos::get(parent,"attachedSheet")!=0 {
        return file_input_error(app,now,"无法打开文件选择器","Could not open the file picker");
    }
    let panel=macos::get(macos::cls("NSOpenPanel"),"openPanel");
    if panel==0 { return file_input_error(app,now,"无法打开文件选择器","Could not open the file picker"); }
    macos::set_value(panel,"setCanChooseFiles:",1);
    macos::set_value(panel,"setCanChooseDirectories:",0);
    macos::set_value(panel,"setAllowsMultipleSelection:",1);
    macos::set_value(panel,"setCanCreateDirectories:",0);
    macos::set_value(panel,"setTitle:",macos::string(tr(app.zh_locale,"打开","Open")));
    macos::set_value(panel,"setPrompt:",macos::string(tr(app.zh_locale,"打开","Open")));
    if !file_sheet_start(app,sid,panel,parent) {
        return file_input_error(app,now,"无法打开文件选择器","Could not open the file picker");
    }
    true
}

// Pick one representation per pasteboard item, preferring compact bitmaps.
// Check the native length before copying. Some screenshots include a TIFF
// much larger than the PNG, and browser images can also advertise HTML.
fn file_image_type(types:u64) -> kgpui::ClipboardKind {
    for kind in kgpui::CLIPBOARD_IMAGES {
        if kind!=kgpui::ClipboardKind.Svg && macos::has_type(types,macos::uti(kind)) { return kind; }
    }
    if macos::has_type(types,macos::uti(kgpui::ClipboardKind.Svg)) { return kgpui::ClipboardKind.Svg; }
    kgpui::ClipboardKind.Text
}
fn file_paste(app:AppState&,now:i64) -> bool {
    let sid=attachment_owner(app);
    if sid<=0 || !app.window_focused || app.active_editor_id!=ED_COMPOSER || app.pty_focused { return false; }
    var board=macos::Pasteboard {..};
    if !board.open(macos::BoardKind.General) { return false; }
    defer board.close();
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    let pb=board.native();
    let version=macos::get(pb,"changeCount");
    let types=macos::get(pb,"types");
    var item=kgpui::ClipboardItem {..};
    if macos::has_type(types,"public.file-url") || macos::has_type(types,"NSFilenamesPboardType") {
        if !macos::read_drop_files(pb,item) {
            return file_input_error(app,now,"无法粘贴文件，请选择本机文件","Could not paste files. Choose local files.");
        }
    } else {
        if file_image_type(types)==kgpui::ClipboardKind.Text { return false; }
        if macos::has_type(types,"public.utf8-plain-text") {
            let text=macos::call(pb,"dataForType:",macos::string("public.utf8-plain-text"));
            if macos::get(text,"length")>0 { return false; }
        }
        let objects=macos::get(pb,"pasteboardItems");
        let n=macos::get(objects,"count");
        if n==0 { return false; }
        if file_input_full(app,sid,n as i64,now) { return true; }
        for i in n {
            let obj=macos::call(objects,"objectAtIndex:",i);
            let kind=file_image_type(macos::get(obj,"types"));
            if kind==kgpui::ClipboardKind.Text { return false; }
            let data=macos::call(obj,"dataForType:",macos::string(macos::uti(kind)));
            let size=macos::get(data,"length");
            if size>PICTURE_LIMIT { return file_input_error(app,now,"原图不能超过 16 MiB","Source image exceeds 16 MiB"); }
            var bytes:u8[>..]=[];
            if size==0 || !ffi::bytes(macos::get(data,"bytes"),size as i64,bytes) || !item.add_entry(kind,bytes) {
                return file_input_error(app,now,"无法粘贴图像","Could not paste the image");
            }
        }
    }
    if version!=macos::get(pb,"changeCount") {
        return file_input_error(app,now,"剪贴板已更改，请重新粘贴","Clipboard changed. Paste again.");
    }
    file_input_item(app,sid,item,now)
}

var file_host=macos::FileDropHost {..};
var file_zone=kgpui::Target {..};
var file_window_h:f32=0;
var file_hover_sid:i64= -1;
var file_drag_session:i64=0;

fn file_drag_sid() -> i64 { file_hover_sid }
fn file_drop_release() {
    file_host.close();
    file_zone=kgpui::Target {..};
    file_window_h=0;
    file_hover_sid= -1;
    file_drag_session=0;
}
fn file_drop_target(app:AppState&,tree:kgpui::Tree&) -> kgpui::Target {
    let off=kgpui::Target {..};
    let sid=attachment_owner(app);
    if sid<=0 || app.drag_target!=DragTarget.None || app.tab_drag.phase==kgpui::DragPhase.Active { return off; }
    let rect=element_rect(tree,COMPOSER_BOX+app.focused_group);
    if rect.w<=1 || rect.h<=1 { return off; }
    for tab in app.web_tabs {
        if !tab.visible { continue; }
        let overlap=kgpui::intersection(rect,element_rect(tree,WEB_NODE+tab.tab));
        if overlap.w>0 && overlap.h>0 { return off; }
    }
    kgpui::Target {id:sid,bounds:rect,enabled:true,..}
}
fn file_drop_frame(rect:kgpui::Rect,bounds:macos::AXRect,flipped:bool) -> macos::AXRect {
    let y=if flipped { rect.y as f64 } else { bounds.h-rect.y-rect.h };
    macos::AXRect {bounds.x+rect.x,bounds.y+y,rect.w,rect.h}
}
fn file_drop_install(target:kgpui::Target,parent:u64=0) -> bool {
    if !macos::load_appkit() { return false; }
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    if !file_host.install(target.bounds,[target],parent) { return false; }
    let content=macos::get(file_host.view,"superview");
    if content==0 { return false; }
    // FileDropHost forwards mouse presses to the SDL responder. Restrict
    // its view to the clipped composer only, even beside a native WebKit tab.
    let bounds=macos::ax_rect(macos::system.msg,content,macos::selector("bounds"));
    let flipped=web_flag(content,"isFlipped");
    let frame=file_drop_frame(target.bounds,bounds,flipped);
    // Keep the view pinned to the top until layout catches up to a resize.
    macos::set_value(file_host.view,"setAutoresizingMask:",if flipped { 32 } else { 8 });
    macos::ax_set_rect(macos::system.msg,file_host.view,macos::selector("setFrame:"),frame);
    file_zone=target;
    true
}
fn file_drop_events(app:AppState&,target:kgpui::Target,batch:kgpui::FileDrops&,now:i64) -> bool {
    let before=file_hover_sid;
    var dirty=false;
    for i in batch.events.len {
        let e=batch.events[i];
        if e.phase==kgpui::FileDropPhase.Entered { file_drag_session=e.session; }
        if e.phase==kgpui::FileDropPhase.Submit {
            var item=kgpui::ClipboardItem {..};
            let sid=batch.take_drop(i,[target],item);
            if e.session!=file_drag_session { continue; }
            file_hover_sid= -1;
            file_drag_session=0;
            if sid>0 && file_input_item(app,sid,item,now) { dirty=true; }
            continue;
        }
        if e.session!=file_drag_session { continue; }
        if e.phase==kgpui::FileDropPhase.Exited || e.phase==kgpui::FileDropPhase.Ended {
            file_hover_sid= -1;
            file_drag_session=0;
        } else {
            let over=target.enabled && e.target==target.id && target.id==attachment_owner(app) &&
                target.bounds.inside(e.position.x,e.position.y);
            file_hover_sid=if over { target.id } else { -1 };
        }
    }
    dirty || before!=file_hover_sid
}
fn file_drop_tick(app:AppState&,tree:kgpui::Tree&,now:i64) -> bool {
    let before=file_hover_sid;
    let target=file_drop_target(app,tree);
    // A local button can open a menu on mouseDown. Removing that NSView
    // now breaks its nextResponder chain before SDL receives mouseUp.
    // Keep the view still for the rest of the click and discard stale
    // packets. Finder drags do not own a local SDL mouse button.
    if file_host.view!=0 && app.window_focused &&
       (gfx::mouse_down(gfx::MOUSE_LEFT) || gfx::mouse_down(gfx::MOUSE_RIGHT) || gfx::mouse_down(gfx::MOUSE_MIDDLE)) {
        var ignored=kgpui::FileDrops {..};
        let _=file_host.drain(ignored);
        file_hover_sid= -1;
        file_drag_session=0;
        return before>=0;
    }
    if !target.enabled || target.id!=file_zone.id { file_drop_release(); }
    if !target.enabled { return before>=0; }
    // AppKit's Y origin is normally at the bottom. A height change can
    // move the native frame even if the logical composer rect is unchanged.
    if file_host.view==0 || file_zone.bounds!=target.bounds || file_window_h!=app.viewport_h {
        if !file_drop_install(target) { file_drop_release(); return before>=0; }
        file_window_h=app.viewport_h;
    }
    var batch=kgpui::FileDrops {..};
    if file_host.drain(batch)==0 { return before!=file_hover_sid; }
    file_drop_events(app,target,batch,now) || before!=file_hover_sid
}
