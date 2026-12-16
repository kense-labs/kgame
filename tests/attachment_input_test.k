import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import os;
import ffi;
import kgame from "..";

// Synthetic KGPUI packets and a detached view. No window, pasteboard access,
// worker, file reads or live provider.
fn check(ok:bool,message:const u8[:]) {
    if !ok { abort(message); }
}
fn focus(app:kgame::AppState&,sid:i64) {
    let _=kgame::ensure_pane_tab(app,0,kgame::PaneKind.Chat,"Offline",kgame::ProviderKind.OpenAI,sid,-1);
    app.active_editor_id=kgame::ED_COMPOSER;
    check(kgame::attachment_owner(app)==sid,"active chat");
}
fn setup(app:kgame::AppState&) {
    app.viewport_w=980;
    app.viewport_h=640;
    app.active_worktree_id=7;
    app.worktrees.push(kgame::WorktreeInfo {id:7,project_id:6,..});
    for i in 10..12 {
        app.sessions.push(kgame::SessionInfo {id:i,worktree_id:7,provider:kgame::ProviderKind.OpenAI,
            model:app.put_txt("offline"),..});
    }
    focus(app,10);
    kgame::editor_set(kgame::ED_COMPOSER,"不要改动的草稿");
}
fn input_items() {
    var app=kgame::AppState {..};
    setup(app);
    defer kgame::release_attachments(app);
    app.zh_locale=false;
    var item=kgpui::ClipboardItem {..};
    check(item.add_entry(kgpui::ClipboardKind.Text,"hello","","<b>hello</b>") &&
        !kgame::file_input_item(app,10,item,10),"intercepted text");
    check(item.add_entry(kgpui::ClipboardKind.Png,"preview") &&
        !kgame::file_input_item(app,10,item,11),"intercepted rich text");
    check(item.add_entry(kgpui::ClipboardKind.Path,"/mock/测试 1.txt") &&
        item.add_entry(kgpui::ClipboardKind.Path,"/mock/next.png") &&
        kgame::file_input_item(app,10,item,12) && app.attachments.len==2,"multi-file selection");
    check(app.txt(app.attachments[0].label)=="测试 1.txt" && app.txt(app.attachments[1].source)=="/mock/next.png" &&
        !app.attachments[0].image && app.attachments[1].image && !app.attachments[1].ready,"wrong file order or preview");
    check(kgame::file_input_item(app,10,item,13) && app.attachments.len==2 && app.toast_is_warning,
        "duplicate also pasted text");
    item.reset_clipboard();
    check(item.add_entry(kgpui::ClipboardKind.Text,"","","<img>") &&
        item.add_entry(kgpui::ClipboardKind.Png,"\x89PNG\r\n\x1a\n\0binary") &&
        item.add_entry(kgpui::ClipboardKind.Tiff,"II\0image") &&
        kgame::file_input_item(app,10,item,14) && app.attachments.len==4,"image-only paste");
    item.reset_clipboard();
    check(app.txt(app.attachments[2].label)=="Pasted image 3.png" &&
        app.txt(app.attachments[3].label)=="Pasted image 4.tiff" &&
        app.attachments[2].data=="\x89PNG\r\n\x1a\n\0binary" && app.attachments[3].data=="II\0image" &&
        app.attachments[2].source.len==0,"image bytes not retained in draft");
    check(item.add_entry(kgpui::ClipboardKind.Path,"relative.txt") &&
        kgame::file_input_item(app,10,item,15) && app.attachments.len==4 &&
        app.txt(app.toast_text)=="Choose a local file","relative path");
    item.reset_clipboard();
    for i in 0..5 {
        check(item.add_entry(kgpui::ClipboardKind.Path,str("/mock/",i,".txt")),"pack files");
    }
    check(kgame::file_input_item(app,10,item,16) && app.attachments.len==4 &&
        app.txt(app.toast_text)=="Up to 8 attachments per message","overflow partially queued");
    check(kgame::ed_composer.text=="不要改动的草稿" && app.messages.len==0 && app.file_job.worker<0,
        "input changed prompt, sent or launched a worker");
    focus(app,11);
    check(!kgame::file_input_item(app,10,item,17) && kgame::attachment_count(app,11)==0,"stale owner on selection");
    check(kgame::file_input_item(app,11,item,18) && kgame::attachment_count(app,11)==5 &&
        kgame::attachment_count(app,10)==4,"capacity leaked across sessions");
    focus(app,10);
    check(kgame::ed_composer.text=="不要改动的草稿","lost draft on return");
    app.sessions[0].multitask=true;
    check(!kgame::file_input_item(app,10,item,19) && app.attachments.len==9,"multitask ingress");
    app.sessions[0].multitask=false;
    item.entries[0].end=item.bytes.len+10;
    check(!kgame::file_input_item(app,10,item,20),"invalid packet");
}
fn mount(app:kgame::AppState&,tree:kgpui::Tree&,web_x:f32) -> kgpui::Target {
    var state=kgpui::State {..};
    var els=kgpui::Elements {..};
    check(els.render_elements(tree,state,kgpui::Rect {0,0,980,640}) { u =>
        let root=u.child(-1,kgpui::div(1).size_full());
        let _=u.child(root,kgpui::div(kgame::COMPOSER_BOX).absolute().left(20).top(60).w(400).h(100));
        let _=u.child(root,kgpui::div(kgame::WEB_NODE+70).absolute().left(web_x).top(0).w(300).h(640));
    },"mount split");
    kgame::file_drop_target(app,tree)
}
fn check_target() {
    var app=kgame::AppState {..};
    setup(app);
    var tree=kgpui::Tree {..};
    check(!kgame::file_drop_target(app,tree).enabled,"no composer");
    app.web_tabs.push(kgame::WebTab {tab:70,owner:7,visible:true,..});
    let target=mount(app,tree,420);
    check(target.enabled && target.id==10 && target.bounds==(kgpui::Rect {20,60,400,100}),"input bounds");
    let bounds=macos::AXRect {1,2,980,640};
    check(kgame::file_drop_frame(target.bounds,bounds,true)==(macos::AXRect {21,62,400,100}) &&
        kgame::file_drop_frame(target.bounds,bounds,false)==(macos::AXRect {21,482,400,100}),"native Y flip");
    check(!mount(app,tree,419).enabled,"overlay covers WebKit");
    app.web_tabs[0].visible=false;
    check(kgame::file_drop_target(app,tree).enabled,"hidden WebKit blocked composer");
    app.file_view.open=true;
    check(!kgame::file_drop_target(app,tree).enabled,"preview accepted drop");
    app.file_view.open=false;
    app.palette_open=true;
    check(!kgame::file_drop_target(app,tree).enabled,"palette accepted drop");
    app.palette_open=false;
    app.drag_target=kgame::DragTarget.PaneCut;
    check(!kgame::file_drop_target(app,tree).enabled,"resizing accepted drop");
    app.drag_target=kgame::DragTarget.None;
    app.window_focused=false;
    check(kgame::file_drop_target(app,tree).enabled,"external drag requires key window");
}
fn check_drop() {
    var app=kgame::AppState {..};
    setup(app);
    defer kgame::release_attachments(app);
    var batch=kgpui::FileDrops {..};
    var drag=kgpui::FileDrag {..};
    var item=kgpui::ClipboardItem {..};
    let target=kgpui::Target {id:10,bounds:kgpui::Rect {20,60,400,100},enabled:true,..};
    let here=kgpui::Point {24,64};
    let away=kgpui::Point {420,64};
    check(item.add_entry(kgpui::ClipboardKind.Path,"/mock/abc.txt"),"file packet");
    check(drag.enter_files(here,10) && batch.record_drop(drag,kgpui::FileDropPhase.Entered,item) &&
        kgame::file_drop_events(app,target,batch,1) && kgame::file_drag_sid()==10 &&
        app.attachments.len==0,"hover loaded file or missing highlight");
    batch.clear_drops();
    check(drag.track_files(drag.serial,away,0) && batch.record_drop(drag,kgpui::FileDropPhase.Pending,item) &&
        kgame::file_drop_events(app,target,batch,2) && kgame::file_drag_sid()== -1,"outside still highlighted");
    batch.clear_drops();
    check(drag.track_files(drag.serial,here,10) && batch.record_drop(drag,kgpui::FileDropPhase.Pending,item) &&
        drag.submit_files(drag.serial,here,10) && batch.record_drop(drag,kgpui::FileDropPhase.Submit,item) &&
        batch.record_drop(drag,kgpui::FileDropPhase.Exited,item) && drag.exit_files(drag.serial) &&
        kgame::file_drop_events(app,target,batch,3) && batch.events[1].consumed &&
        kgame::file_drag_sid()== -1 && app.attachments.len==1,"submit");
    check(!kgame::file_drop_events(app,target,batch,4) && app.attachments.len==1 && !app.toast_is_warning,
        "submit replayed");
    item.reset_clipboard();
    check(item.add_entry(kgpui::ClipboardKind.Path,"/mock/late.txt"),"stale drop packet");
    for i in 0..3 {
        batch.clear_drops();
        check(drag.enter_files(here,10) && batch.record_drop(drag,kgpui::FileDropPhase.Entered,item) &&
            kgame::file_drop_events(app,target,batch,5) && kgame::file_drag_sid()==10,"reenter");
        batch.clear_drops();
        var current=target;
        if i==0 { current.bounds.x=100; }
        if i==1 { app.model_menu_open=true; }
        if i==2 { focus(app,11); current.id=11; }
        check(drag.submit_files(drag.serial,here,10) && batch.record_drop(drag,kgpui::FileDropPhase.Submit,item) &&
            drag.exit_files(drag.serial) && kgame::file_drop_events(app,current,batch,6) && batch.events[0].consumed &&
            kgame::file_drag_sid()== -1 && app.attachments.len==1,"stale submit routed");
        app.model_menu_open=false;
    }
    check(app.messages.len==0 && app.file_job.worker<0 && kgame::file_host.view==0,"unexpected side effects");
    kgame::file_drop_release();
}
var last_selector:u64=0;
var deliveries:i64=0;
export raw "kgame_file_input_test_event" fn receive(view:u64,sel:u64,event:u64) {
    last_selector=sel;
    deliveries++;
}
extern ptr fn hit(fp:u64,view:u64,sel:u64,point:macos::NativePoint) -> u64;

// A detached test object copies the block exactly as an asynchronous
// AppKit API would. Invoke it only after the stack frame has returned.
var pending:u64=0;
var result_urls:u64=0;
var block_copy:u64=0;
var block_release:u64=0;
var cancelled=false;
extern ptr fn respond_sheet(fp:u64,handler:u64,response:i64);
export raw "kgame_test_sheet_begin" fn begin_sheet(view:u64,sel:u64,parent:u64,handler:u64) {
    if parent==view && handler!=0 { pending=kgame::speech_block_clone(block_copy,handler); }
}
export raw "kgame_test_sheet_urls" fn panel_urls(view:u64,sel:u64) -> u64 { result_urls }
export raw "kgame_test_sheet_cancel" fn cancel_sheet(view:u64,sel:u64,sender:u64) { cancelled=true; }
fn start_sheet(app:kgame::AppState&,view:u64) -> u64 {
    pending=0;
    check(kgame::file_sheet_start(app,10,view,view) && pending!=0 && !kgame::file_sheet_poll(app,100),
        "picker should return before completion");
    check(!kgame::file_sheet_start(app,10,view,view),"duplicate picker");
    pending
}
fn check_sheet(view:u64,urls:u64) {
    let sys=ffi::dlopen("/usr/lib/libSystem.B.dylib");
    check(sys!=0,"libSystem");
    defer ffi::dlclose(sys);
    block_copy=ffi::dlsym(sys,"_Block_copy");
    block_release=ffi::dlsym(sys,"_Block_release");
    check(block_copy!=0 && block_release!=0,"Block runtime");
    result_urls=urls;
    var app=kgame::AppState {..};
    setup(app);
    defer kgame::release_attachments(app);
    let before=kgame::ed_composer.selection;
    let first=start_sheet(app,view);
    defer kgame::speech_block_drop(block_release,first);
    check(kgame::handle_action(app,kgame::ACT_SEND_CHAT,100) && app.messages.len==0 && app.streams.len==0 &&
        kgame::handle_action(app,kgame::ACT_MULTITASK,100) && !app.sessions[0].multitask,
        "a pending picker must keep its draft and mode");
    respond_sheet(ffi::load_u64(first+16),first,0);
    check(kgame::file_sheet_poll(app,101) && kgame::file_sheet.panel==0 && app.attachments.len==0 &&
        kgame::ed_composer.text=="不要改动的草稿" && kgame::ed_composer.selection==before &&
        app.active_editor_id==kgame::ED_COMPOSER && !app.pty_focused,"cancel lost focus or changed the draft");
    let stale=start_sheet(app,view);
    defer kgame::speech_block_drop(block_release,stale);
    respond_sheet(ffi::load_u64(first+16),first,1);
    check(!kgame::file_sheet_poll(app,102),"old completion consumed a new sheet");
    focus(app,11);
    respond_sheet(ffi::load_u64(stale+16),stale,1);
    check(kgame::file_sheet_poll(app,103) && app.attachments.len==0,"picker followed a different session");
    focus(app,10);
    kgame::editor_set(kgame::ED_COMPOSER,"新的草稿");
    let accepted=start_sheet(app,view);
    defer kgame::speech_block_drop(block_release,accepted);
    respond_sheet(ffi::load_u64(accepted+16),accepted,1);
    check(kgame::handle_action(app,kgame::ACT_SEND_CHAT,104) && app.messages.len==0 && app.streams.len==0 &&
        kgame::ed_composer.text=="新的草稿" && kgame::file_sheet.done,
        "sheet confirmation sent the text without its files before the next poll");
    check(app.attachments.len==0 && kgame::file_sheet_poll(app,104) && app.attachments.len==2 &&
        app.txt(app.attachments[0].source)=="/mock/first file.txt" &&
        app.txt(app.attachments[1].source)=="/mock/图片 2.png" && app.file_job.worker<0 &&
        kgame::ed_composer.text=="新的草稿" && app.active_editor_id==kgame::ED_COMPOSER &&
        !kgame::file_sheet_poll(app,105),"asynchronous multi-selection with spaces and Unicode");
    let closing=start_sheet(app,view);
    defer kgame::speech_block_drop(block_release,closing);
    kgame::file_sheet_release();
    respond_sheet(ffi::load_u64(closing+16),closing,1);
    check(cancelled && !kgame::file_sheet_poll(app,106) && app.attachments.len==2,"callback after shutdown");
    result_urls=0;
}
fn check_responder() {
    // Send selectors directly to a detached test view with a nil payload.
    // No event is posted, monitored, read from a window, or sent to SDL.
    check(macos::load_appkit(),"AppKit");
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    let lib=ffi::dlopen("/usr/lib/libobjc.A.dylib");
    check(lib!=0,"Objective-C runtime");
    defer ffi::dlclose(lib);
    let alloc=ffi::dlsym(lib,"objc_allocateClassPair");
    let add=ffi::dlsym(lib,"class_addMethod");
    let register=ffi::dlsym(lib,"objc_registerClassPair");
    check(alloc!=0 && add!=0 && register!=0,"runtime methods");
    let cls=macos::allocate_class(alloc,macos::cls("NSView"),ffi::slice_ptr("KgameInputTestView\0"),0);
    check(cls!=0,"test responder");
    let methods=["mouseDown:","mouseDragged:","mouseUp:","rightMouseDown:","rightMouseUp:","scrollWheel:"];
    for name in methods {
        check(macos::add_method(add,cls,macos::selector(name),c_fn_ptr(receive),ffi::slice_ptr("v@:@\0"))!=0,name);
    }
    check(macos::add_method(add,cls,macos::selector("beginSheetModalForWindow:completionHandler:"),c_fn_ptr(begin_sheet),
        ffi::slice_ptr("v@:@@?\0"))!=0 && macos::add_method(add,cls,macos::selector("URLs"),c_fn_ptr(panel_urls),
        ffi::slice_ptr("@@:\0"))!=0 && macos::add_method(add,cls,macos::selector("cancel:"),c_fn_ptr(cancel_sheet),
        ffi::slice_ptr("v@:@\0"))!=0,"detached panel methods");
    macos::class_operation(register,cls);
    let view=macos::get(cls,"new");
    check(view!=0 && macos::get(view,"window")==0,"must be detached");
    let msg=macos::system.msg;
    defer macos::notify0(msg,view,macos::selector("release"));
    macos::ax_set_rect(msg,view,macos::selector("setFrame:"),macos::AXRect {0,0,820,540});
    let zone=kgpui::Target {id:10,bounds:kgpui::Rect {110,60,350,100},enabled:true,..};
    check(kgame::file_drop_install(zone,view),"install native destination");
    let host=kgame::file_host.view;
    let test=macos::selector("hitTest:");
    check(macos::get(host,"window")==0 && macos::get(host,"nextResponder")==view &&
        macos::flag0(msg,host,macos::selector("acceptsFirstResponder"))==0,"drop host stole keyboard focus");
    check(hit(msg,view,test,macos::NativePoint {111,390})==host &&
        hit(msg,view,test,macos::NativePoint {465,390})==view &&
        hit(msg,view,test,macos::NativePoint {111,379})==view,"native hit area covers another pane");
    for name in methods {
        let sel=macos::selector(name);
        let before=deliveries;
        macos::notify1(msg,host,sel,0);
        check(last_selector==sel && deliveries==before+1,str("native view swallowed ",name));
    }
    kgame::file_drop_release();
    check(hit(msg,view,test,macos::NativePoint {111,390})==view && kgame::file_host.view==0,"destination not removed");
    // NSOpenPanel returns an NSArray<NSURL *>. Build the result directly
    // without opening a picker or querying any file at the fixture URLs.
    var app=kgame::AppState {..};
    setup(app);
    defer kgame::release_attachments(app);
    let urls=macos::get(macos::cls("NSMutableArray"),"array");
    let url=macos::cls("NSURL");
    for s in ["file:///mock/first%20file.txt","file://localhost/mock/%E5%9B%BE%E7%89%87%202.png"] {
        macos::set_value(urls,"addObject:",macos::call(url,"URLWithString:",macos::string(s)));
    }
    check(!kgame::file_selected(app,11,urls,30) && app.attachments.len==0,"picker owner changed");
    macos::set_value(urls,"addObject:",macos::call(url,"URLWithString:",macos::string("file://example.invalid/wrong")));
    check(kgame::file_selected(app,10,urls,31) && app.attachments.len==0 && app.toast_is_warning,"remote URL");
    macos::notify0(msg,urls,macos::selector("removeLastObject"));
    check(kgame::file_selected(app,10,urls,32) && app.attachments.len==2 &&
        app.txt(app.attachments[0].source)=="/mock/first file.txt" &&
        app.txt(app.attachments[1].label)=="图片 2.png" && app.file_job.worker<0,"picker paths");
    check_sheet(view,urls);
    let types=macos::get(macos::cls("NSMutableArray"),"array");
    for s in ["public.html","public.tiff","public.png"] { macos::set_value(types,"addObject:",macos::string(s)); }
    check(kgame::file_image_type(types)==kgpui::ClipboardKind.Png,"clipboard used TIFF over PNG");
    write_stdout("PASS detached NSView, async multi-selection, cancellation, late replies and native URL selection\n");
}
fn main() {
    kgame::init_editors();
    input_items();
    check_target();
    check_drop();
    check_responder();
    write_stdout("PASS attachment selection, paste routing, native bounds and drop ownership\n");
}
