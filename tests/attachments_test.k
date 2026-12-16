import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import os;
import kgame from "..";

// The only executable in the test runtime list is this test binary. Its
// child branch reads the temporary turn created by the app and exits.
fn check(ok:bool,message:const u8[:]) {
    if !ok { abort(message); }
}
fn cli_fixture() {
    let argv=args();
    check(argv.len==9 && argv[1]=="exec" && argv[2]=="--model" && argv[3]=="gpt-4.1" &&
        argv[4]=="--json" && argv[5]=="--image" && argv[7]=="--" && argv[8]=="-","fixture arguments");
    var prompt:u8[>..]=[];
    read_stdin(prompt);
    check(kgame::str_starts_with(prompt,"Please review the attached files.") &&
        kgame::str_contains_ci(prompt,"first snapshot") && !kgame::str_contains_ci(prompt,"edited later") &&
        !kgame::str_contains_ci(prompt,"other draft"),"wrong snapshot sent");
    var image:u8[>..]=[];
    check(kgame::str_starts_with(argv[6],"/tmp/kgame-turn-") && read_file(argv[6],image) &&
        kgame::turn_png(image) && kgame::turn_png_number(image,16)==2,"image snapshot");
    write_stdout("{\"type\":\"item.completed\",\"item\":{\"type\":\"agent_message\",\"text\":\"verified snapshot\"}}\n");
}
fn select_chat(app:kgame::AppState&,sid:i64) {
    let _=kgame::ensure_pane_tab(app,0,kgame::PaneKind.Chat,"Offline",kgame::ProviderKind.CodexCli,sid,-1);
    app.active_editor_id=kgame::ED_COMPOSER;
    check(kgame::attachment_owner(app)==sid,"active attachment owner");
}
fn setup(app:kgame::AppState&,dir:const u8[:]) {
    app.zh_locale=false;
    app.active_worktree_id=20;
    app.worktrees.push(kgame::WorktreeInfo {id:20,path:app.put_txt(dir),..});
    for sid in [10,11] {
        app.sessions.push(kgame::SessionInfo {id:sid,worktree_id:20,provider:kgame::ProviderKind.CodexCli,
            model:app.put_txt("gpt-4.1"),title:app.put_txt("Offline"),..});
    }
    app.viewport_w=980; app.viewport_h=640;
    app.kar_store_dir=app.put_txt(dir);
    var exe:u8[>..]=[];
    let argv=args();
    check(realpath(argv[0],exe) && exe.len>1 && exe[0]=='/',"resolve offline fixture");
    app.runtimes.push(kgame::DetectedRuntime {backend_id:7,available:false,bin_path:app.put_txt(exe),..});
    select_chat(app,10);
}
fn settle(app:kgame::AppState&,images:desktop::Images&) {
    let end=clock_ns()+12000000000;
    while clock_ns()<end {
        let _=kgame::attachment_poll(app,images,500);
        if app.file_job.worker<0 { return; }
        sleep_ms(2);
    }
    abort("attachment worker timed out");
}
fn has_asset(images:desktop::Images&,token:i64,mode:i64,w:i64,h:i64) -> bool {
    let t=images.assets.get(kgame::attachment_key(token,mode));
    guard t else { return false; }
    t.width==w && t.height==h && t.handle.id!=0
}
fn check_external_files(dir:const u8[:],images:desktop::Images&) {
    var app=kgame::AppState {..};
    setup(app,dir);
    defer kgame::release_attachments(app);
    let outside=kgame::turn_private_dir();
    check(outside.len>0 && outside!=dir,"separate attachment folder");
    defer { let _=delete_dir(outside); }
    let one=str(outside,"/说明 draft #1.txt");
    let two=str(outside,"/notes 100%.md");
    defer { let _=delete_file(one); let _=delete_file(two); }
    check(write_file(one,"第一个文件") && write_file(two,"second file"),"external fixtures");
    check(macos::load_appkit(),"AppKit");
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    let urls=macos::get(macos::cls("NSMutableArray"),"array");
    for path in [one[..],two[..]] {
        let url=macos::call(macos::cls("NSURL"),"fileURLWithPath:",macos::string(path));
        macos::set_value(urls,"addObject:",url);
    }
    kgame::editor_set(kgame::ED_COMPOSER,"保留草稿");
    check(kgame::file_selected(app,10,urls,25) && app.attachments.len==2 &&
        app.file_job.worker<0 && !app.attachments[0].ready,"queue without decoding in picker");
    settle(app,images);
    check(app.attachments.len==2 && app.attachments[0].ready && app.attachments[1].ready &&
        app.txt(app.attachments[0].label)=="说明 draft #1.txt" && app.attachments[0].data=="第一个文件" &&
        app.txt(app.attachments[1].label)=="notes 100%.md" && app.attachments[1].data=="second file" &&
        app.active_editor_id==kgame::ED_COMPOSER && kgame::ed_composer.text=="保留草稿","external file names and contents");
}
fn check_readers(dir:const u8[:],images:desktop::Images&) {
    var app=kgame::AppState {..};
    setup(app,dir);
    defer kgame::release_attachments(app);
    let path=str(dir,"/test.txt");
    let link=str(dir,"/alias.txt");
    defer { let _=delete_file(link); let _=delete_file(path); }
    kgame::editor_set(kgame::ED_COMPOSER,"untouched");
    check(!kgame::attachment_path(app,10,"relative",0) && !kgame::attachment_path(app,10,"/a\0b",0) &&
        !kgame::attachment_image(app,10,"bad/name.png","image",0) &&
        !kgame::attachment_image(app,10,"empty.png","",0),"invalid input");
    var buf:u8[>..]=[];
    check(write_file(path,"private") && symlink(path,link) &&
        !kgame::attachment_read(link,buf) && !kgame::attachment_read(dir,buf),"symlink or directory accepted");
    var excess:u8[>..]=[];
    excess.resize(kgame::PICTURE_LIMIT+1,17);
    check(!kgame::attachment_image(app,10,"large.png",excess,0),"image size limit");
    check(write_file(path,excess) && kgame::attachment_path(app,10,path,1),"queue oversized source");
    settle(app,images);
    check(app.attachments.len==0 && kgame::str_contains_ci(app.txt(app.toast_text),"16 MiB"),"source limit warning");
    excess.clear();
    excess.resize(kgame::ATTACHMENT_TEXT+1,'a');
    check(write_file(path,excess) && kgame::attachment_path(app,10,path,1),"queue oversized text");
    settle(app,images);
    check(app.attachments.len==0 && app.toast_is_warning && kgame::str_contains_ci(app.txt(app.toast_text),"128 KiB"),"oversized text");
    for invalid in ["","\x00binary","\xff\xf0","a\x01b"] {
        check(write_file(path,invalid) && kgame::attachment_path(app,10,path,1),"queue invalid text");
        settle(app,images);
        let reason=if invalid.len==0 { "empty" } else { "UTF-8" };
        check(app.attachments.len==0 && kgame::ed_composer.text=="untouched" &&
            kgame::str_contains_ci(app.txt(app.toast_text),reason),"invalid text reached draft or wrong reason");
    }
    check(kgame::attachment_image(app,10,"bad.png","not an image",2),"queue invalid image");
    settle(app,images);
    check(app.attachments.len==0 && app.messages.len==0 &&
        kgame::str_contains_ci(app.txt(app.toast_text),"Invalid image"),"invalid image published or wrong reason");
    let _=excess.pop();
    check(write_file(path,excess) && kgame::attachment_path(app,10,path,3) &&
        !kgame::attachment_path(app,10,path,3),"duplicate file");
    settle(app,images);
    check(app.attachments.len==1 && app.attachments[0].ready && app.attachments[0].data==excess,
        "128 KiB boundary");
    check(kgame::handle_action(app,kgame::ATTACHMENT_REMOVE+app.attachments[0].token,4) &&
        app.attachments.len==0 && app.active_editor_id==kgame::ED_COMPOSER,"remove draft");
    for i in 0..kgame::ATTACHMENT_LIMIT {
        check(kgame::attachment_path(app,10,str(dir,"/",i,".txt"),4),"attachment capacity");
    }
    check(!kgame::attachment_path(app,10,path,4) && kgame::attachment_count(app,10)==8,
        "loading attachments did not count");
    app.sessions[0].worktree_id=21;
    settle(app,images);
    check(app.attachments.len==0 && app.file_job.worker<0,"moved session retained files");
}
fn check_background_failure(dir:const u8[:],images:desktop::Images&) {
    var app=kgame::AppState {..};
    setup(app,dir);
    defer kgame::release_attachments(app);
    let path=str(dir,"/missing.txt");
    defer { let _=delete_file(path); }
    app.sessions[1].worktree_id=21;
    app.worktrees.push(kgame::WorktreeInfo {id:21,path:app.put_txt(dir),..});
    kgame::editor_set(kgame::ED_COMPOSER,"original draft");
    check(kgame::attachment_path(app,10,str(dir,"/also-gone.txt"),1) && kgame::attachment_path(app,10,path,1) &&
        kgame::attachment_poll(app,images,2) &&
        app.file_job.worker>=0,"start missing file worker");
    app.active_worktree_id=21;
    select_chat(app,11);
    kgame::show_toast(app,"other notice",false,10);
    settle(app,images);
    check(app.attachments.len==0 && app.txt(app.toast_text)=="other notice" && !app.toast_is_warning,
        "background failure notified another project");
    app.active_worktree_id=20;
    select_chat(app,10);
    check(kgame::attachment_poll(app,images,600) && app.toast_is_warning && kgame::str_contains_ci(app.txt(app.toast_text),"2 files failed") &&
        kgame::str_contains_ci(app.txt(app.toast_text),"permissions") && kgame::str_contains_ci(app.txt(app.toast_text),"missing.txt") &&
        kgame::ed_composer.text=="original draft","missing failure notice on return");
    app.active_worktree_id=21;
    select_chat(app,11);
    let _=kgame::attachment_poll(app,images,601);
    check(app.toast_text.len==0,"attachment warning followed another chat");
    app.active_worktree_id=20;
    select_chat(app,10);
    let _=kgame::attachment_poll(app,images,602);
    check(app.toast_text.len==0 && write_file(path,"retry") && kgame::attachment_path(app,10,path,603),
        "notice repeated or rejected retry");
    settle(app,images);
    check(app.attachments.len==1 && app.attachments[0].ready && app.attachments[0].data=="retry","retry failed");
}
fn check_delayed(dir:const u8[:],images:desktop::Images&) {
    var app=kgame::AppState {..};
    setup(app,dir);
    defer kgame::release_attachments(app);
    var png:u8[>..]=[];
    check(kgame::encode_rgba_png(1,1,[40,70,200,255],png) && kgame::attachment_image(app,10,"paste.png",png,1),
        "queue image");
    let token=app.attachments[0].token;
    check(kgame::attachment_poll(app,images,2) && app.file_job.token==token,"worker not started");
    check(!kgame::handle_action(app,kgame::ATTACHMENT_ACTION+token,2) && !app.file_view.open &&
        kgame::handle_action(app,kgame::ATTACHMENT_REMOVE+token,2),"open or remove while loading");
    check(kgame::attachment_image(app,10,"replacement.png",png,3),"replacement");
    let next=app.attachments[0].token;
    check(next!=token,"reused token");
    select_chat(app,11);
    kgame::editor_set(kgame::ED_COMPOSER,"other draft");
    settle(app,images);
    check(kgame::attachment_count(app,11)==0 && app.attachments.len==1 && app.attachments[0].token==next &&
        app.attachments[0].ready && kgame::ed_composer.text=="other draft" &&
        !has_asset(images,token,0,1,1) && has_asset(images,next,0,1,1),"late worker replaced another draft");
    select_chat(app,10);
    check(kgame::handle_action(app,kgame::ATTACHMENT_ACTION+next,4) &&
        kgame::handle_action(app,kgame::ACT_FILE_DISCARD,4) && !app.file_view.open &&
        app.active_editor_id==kgame::ED_COMPOSER,"discard from preview");
    settle(app,images);
    check(!has_asset(images,next,0,1,1) && !has_asset(images,next,1,128,128) &&
        !has_asset(images,next,2,64,64),"removed texture retained");
    check(kgame::attachment_image(app,10,"orphan.png",png,4) && kgame::attachment_poll(app,images,5),
        "queue orphan");
    app.sessions.clear();
    settle(app,images);
    check(app.attachments.len==0,"session removed during decode");
}
fn send(app:kgame::AppState&) -> bool { kgame::handle_action(app,kgame::ACT_SEND_CHAT,700) }
fn check_failed_crop(dir:const u8[:],images:desktop::Images&) {
    var app=kgame::AppState {..};
    setup(app,dir);
    defer kgame::release_attachments(app);
    let name="design-7-1.png";
    let header="Web design notes\n\n#1 · page.html · design-7-1.png\nx=4, y=7, 32×32 / 640×480 px · 100%\ndiv: ";
    let body=str(header,"keep this instruction");
    kgame::editor_set(kgame::ED_COMPOSER,body);
    check(!kgame::attachment_missing_crop(app,10,body,1),"plain text was mistaken for a failed screenshot");
    check(kgame::attachment_image(app,10,name,"invalid",2),"queue cancellable screenshot");
    app.attachments[0].note_header=app.put_txt(header);
    check(kgame::handle_action(app,kgame::ATTACHMENT_REMOVE+app.attachments[0].token,3) &&
        !kgame::attachment_missing_crop(app,10,body,4),"manual removal blocked submission");
    check(kgame::attachment_image(app,10,name,"invalid",5),"queue failed screenshot");
    app.attachments[0].note_header=app.put_txt(header);
    check(kgame::attachment_poll(app,images,6),"start crop decoder");
    select_chat(app,11);
    kgame::editor_set(kgame::ED_COMPOSER,body);
    settle(app,images);
    check(app.attachments.len==0 && !kgame::attachment_missing_crop(app,11,body,7),
        "missing crop blocked another session with identical text");
    select_chat(app,10);
    let _=kgame::attachment_poll(app,images,8);
    let _=kgame::attachment_poll(app,images,9000);
    check(send(app) && app.messages.len==0 && app.streams.len==0 && app.toast_is_warning &&
        kgame::str_contains_ci(app.txt(app.toast_text),"screenshot") && kgame::ed_composer.text==body,
        "sent a failed crop as a text-only request after its warning expired");
    var png:u8[>..]=[];
    check(kgame::encode_rgba_png(1,1,[5,20,70,255],png) && kgame::attachment_image(app,10,"replacement.png",png,10),
        "queue replacement");
    check(kgame::attachment_missing_crop(app,10,body,11),"pending replacement accepted");
    settle(app,images);
    check(app.attachments.len==1 && !kgame::attachment_missing_crop(app,10,body,12),"ready replacement rejected");
    check(kgame::attachment_image(app,10,"design-7-2.png","invalid",13),"queue another failed screenshot");
    let next="\n\n#2 · page.html · design-7-2.png\nx=9, y=2, 88×44 / 640×480 px · 100%\n";
    app.attachments[1].note_header=app.put_txt(next);
    let both=str(body,next,"second");
    kgame::editor_set(kgame::ED_COMPOSER,both);
    settle(app,images);
    check(kgame::attachment_missing_crop(app,10,both,14) && !kgame::attachment_missing_crop(app,10,body,15),
        "one replacement covered multiple failed crops or a deleted paragraph still blocked sending");
    kgame::editor_set(kgame::ED_COMPOSER,"keep this instruction");
    settle(app,images);
    check(kgame::handle_action(app,kgame::ATTACHMENT_REMOVE+app.attachments[0].token,16) &&
        !kgame::attachment_missing_crop(app,10,kgame::ed_composer.text,17),"could not remove generated paragraphs");
    settle(app,images);
    kgame::editor_set(kgame::ED_COMPOSER,"");
}
fn key(name:const u8[:],mods:i32=0) -> gfx::Event {
    let code=gfx::scancode(name);
    check(code>0,"invalid preview key");
    gfx::Event {kind:gfx::EVENT_KEY,scancode:code as i32,mods:mods,down:true,..}
}
fn named(sem:kgpui::Semantics&,name:const u8[:]) -> kgpui::SemanticNode {
    for n in sem.nodes { if sem.bytes[n.name..n.value]==name { return n; } }
    abort(str("missing preview control ",name));
}
fn click_at(tree:kgpui::Tree&,els:kgpui::Elements&,state:kgpui::State&,b:kgpui::Rect) -> i64 {
    let x=b.x+b.w/2;
    let y=b.y+b.h/2;
    let _=kgpui::dispatch(state,tree.targets,kgpui::Input {x:x,y:y,down:true,..});
    let id=kgpui::dispatch(state,tree.targets,kgpui::Input {x:x,y:y,up:true,..});
    els.element_action(tree,id)
}
fn check_icon(px:const u8[:],r:kgpui::Rect) {
    check(r.w==28 && r.h==28 && r.x>=0 && r.y>=0 && r.x+r.w<=1806 && r.y+r.h<=1188,
        "clipped zoom control");
    var light=0;
    var dark=255;
    let top=(r.y*2) as! i64;
    let left=(r.x*2) as! i64;
    for y in top..top+56 {
        for x in left..left+56 {
            let intensity=px[(y*3612+x)*4] as i64;
            light=max(light,intensity);
            dark=min(dark,intensity);
        }
    }
    check(light-dark>32,"empty icon on GPU surface");
}
fn check_large_preview(app:kgame::AppState&,host:desktop::Host&,images:desktop::Images&,token:i64) {
    app.viewport_w=1806;
    app.viewport_h=1188;
    app.reduced_motion=true;
    var tree=kgpui::Tree {..};
    var els=kgpui::Elements {..};
    var scene=kgpui::Scene {..};
    var sem=kgpui::Semantics {..};
    let th=kgame::dark_theme();
    let fonts=kgame::ui_fonts(kgame::live_book,2);
    check(kgame::handle_action(app,kgame::ATTACHMENT_ACTION+token,600),"open Retina preview");
    let _=kgame::attachment_tick(app,tree,0,0,0,900);
    check(app.file_view.motion.value==1,"missing fully visible preview");
    for step in 0..2 {
        kgame::reset_frame_uids();
        kgame::paint_clear();
        check(host.render_view(tree,els,fonts) { u =>
            let root=u.child(-1,kgpui::div(1).size_full().accessible(kgpui::Role.Window));
            kgame::build_file_view(u,root,app,th);
        },"Retina layout");
        check(host.begin_frame(tree,[]) && host.viewport.w==1806 && host.viewport.h==1188,
            "incorrect physical or logical size");
        check(els.paint_elements_with(tree,host.state,scene,host.pixel_scale) { canvas,index,node =>
            kgame::paint_custom_node(app,kgame::live_book,th,canvas,node)
        },"Retina preview failed to paint");
        check(els.describe_elements(tree,host.state,sem) && host.finish_frame(scene,images,0.2,fonts),
            "preview AX or GPU submission");
        let preview=kgame::element_rect(tree,kgame::FILE_PREVIEW);
        check(preview.w>=970 && preview.h>=640,"unexpected preview size");
        let pixels=gfx::read_pixels(gfx::screen());
        check(pixels.len==3612*2376*4,"missing preview framebuffer");
        let center=((preview.y+preview.h/2)*2) as! i64;
        let offset=(center*3612+((preview.x+preview.w/4)*2) as! i64)*4;
        check(pixels[offset]>=9 && pixels[offset]<=14 && pixels[offset+1]>=19 && pixels[offset+1]<=24,
            "preview did not display the uploaded image");
        let names=["Zoom out","Zoom in","Fit to window","Previous attachment","Close attachment preview","Remove from preview"];
        let actions=[kgame::ACT_FILE_MINUS,kgame::ACT_FILE_ZOOM,kgame::ACT_FILE_FIT,kgame::ACT_FILE_PREV,
            kgame::ACT_FILE_CLOSE,kgame::ACT_FILE_DISCARD];
        for j in names.len {
            let node=named(sem,names[j]);
            check_icon(pixels,node.bounds);
            check(node.enabled && click_at(tree,els,host.state,node.bounds)==actions[j],str("obscured ",names[j]));
        }
        let label=named(sem,if step==0 { "Zoom: 100%" } else { "Zoom: 125%" });
        check(label.bounds.w==42,"zoom label clipped");
        let next=named(sem,if step==0 { "Zoom in" } else { "Fit to window" });
        let action=click_at(tree,els,host.state,next.bounds);
        check(kgame::handle_action(app,action,910+step) && app.file_view.zoom==1-step,"zoom action");
    }
    let close=named(sem,"Close attachment preview");
    check(kgame::handle_action(app,click_at(tree,els,host.state,close.bounds),920) && !app.file_view.open,
        "could not close large preview");
    write_stdout("PASS 1806x1188 @2x preview, rendered image, toolbar hit targets and 100% → 125% → fit\n");
}
fn preview_layout(app:kgame::AppState&,tree:kgpui::Tree&,elements:kgpui::Elements&,state:kgpui::State&) {
    let th=kgame::dark_theme();
    let vp=kgpui::Rect {0,0,app.viewport_w,app.viewport_h};
    app.plan.frames[0]=vp;
    kgame::reset_frame_uids();
    kgame::paint_clear();
    check(elements.render_elements(tree,state,vp) { u =>
        let root=u.child(-1,kgpui::div(1).size_full().accessible(kgpui::Role.Window));
        kgame::build_composer(u,root,app,th,0,10,vp.w,true,true,0,26,0);
        kgame::build_file_view(u,root,app,th);
        let _=u.measure_fonts(kgame::live_book.ui_faces,14,2);
    },"attachment grid layout");
}
fn check_preview(app:kgame::AppState&,text:i64,image:i64) {
    var tree=kgpui::Tree {..};
    var elements=kgpui::Elements {..};
    var state=kgpui::State {..};
    app.viewport_w=820;
    app.viewport_h=540;
    app.reduced_motion=true;
    preview_layout(app,tree,elements,state);
    let tile=kgame::element_rect(tree,kgame::ATTACHMENT_THUMB+text);
    let thumb=kgame::element_rect(tree,kgame::ATTACHMENT_THUMB+image);
    let badge=kgame::element_rect(tree,kgame::ATTACHMENT_BADGE+image);
    check(tile.h==64 && tile.w==172 && thumb.h==64 && thumb.w==128 &&
        click_at(tree,elements,state,thumb)==kgame::ATTACHMENT_ACTION+image &&
        click_at(tree,elements,state,badge)==kgame::ATTACHMENT_REMOVE+image,"thumbnail hit targets");
    check(kgame::attachment_tick(app,tree,tile.x+10,tile.y+2,0,500) && app.file_hover==text &&
        kgame::attachment_tick(app,tree,0,0,0,510) && app.file_hover== -1,"thumbnail hover");
    check(kgame::attachment_context(app,tree,tile.x+10,tile.y+2,511) && app.file_view.menu &&
        !kgame::handle_action(app,kgame::ACT_FILE_NEXT,512),"context menu followed selection");
    check(kgame::attachment_events(app,tree,[gfx::Event {kind:gfx::EVENT_FOCUS_LOST,..}],513) &&
        !app.file_view.open && app.active_editor_id==kgame::ED_COMPOSER,"context menu focus loss");
    check(kgame::handle_action(app,click_at(tree,elements,state,tile),520) &&
        app.file_view.open && app.active_editor_id==kgame::ED_NONE &&
        !kgame::handle_action(app,kgame::ACT_FILE_PREV,521) && !kgame::handle_action(app,kgame::ACT_FILE_ZOOM,522) &&
        !send(app) && app.messages.len==0,"preview isolation");
    preview_layout(app,tree,elements,state);
    var sem=kgpui::Semantics {..};
    check(elements.describe_elements(tree,state,sem) && kgame::element_rect(tree,kgame::FILE_SCROLL).h>330 &&
        kgame::element_rect(tree,kgame::FILE_PREVIEW).h==0,"text preview missing or clipped");
    let next=named(sem,"Next attachment");
    check(click_at(tree,elements,state,next.bounds)==kgame::ACT_FILE_NEXT &&
        kgame::str_contains_ci(sem.bytes,"first snapshot") && !kgame::str_contains_ci(sem.bytes,"other draft"),
        "text preview controls or session isolation");
    check(kgame::attachment_events(app,tree,[key("Right"),key("=",gfx::MOD_GUI)],530) &&
        app.file_view.token==image && app.file_view.zoom==1 && !kgame::handle_action(app,kgame::ACT_FILE_NEXT,540),
        "escaped draft when navigating");
    preview_layout(app,tree,elements,state);
    let canvas=kgame::element_rect(tree,kgame::FILE_PREVIEW);
    check(canvas.w>700 && canvas.h>330 && kgame::element_rect(tree,kgame::FILE_SCROLL).h==0,"image canvas");
    let down=gfx::Event {kind:gfx::EVENT_MOUSE_BUTTON,down:true,button:gfx::MOUSE_LEFT,clicks:1,x:120,y:130,..};
    let move=gfx::Event {kind:gfx::EVENT_MOUSE_MOTION,x:140,y:140,..};
    check(kgame::attachment_events(app,tree,[down,move],550) && app.file_view.dragging &&
        app.file_view.dx==20 && app.file_view.dy==10,"image pan");
    check(kgame::attachment_events(app,tree,[key("0",gfx::MOD_GUI),key("Left")],560) &&
        app.file_view.token==text && !app.file_view.dragging && app.file_view.zoom==0 &&
        app.file_view.dx==0 && app.file_view.dy==0,"pan persisted on text");
    check(kgame::attachment_events(app,tree,[key("Escape")],570) && !app.file_view.open &&
        app.active_editor_id==kgame::ED_COMPOSER && kgame::ed_composer.text=="pending draft","escape lost draft");
    check(kgame::handle_action(app,kgame::ATTACHMENT_ACTION+image,580),"reopen");
    let _=kgame::ensure_pane_tab(app,0,kgame::PaneKind.Chat,"Offline",kgame::ProviderKind.CodexCli,11,-1);
    check(kgame::attachment_tick(app,tree,0,0,0,590) && !app.file_view.open &&
        !kgame::handle_action(app,kgame::ATTACHMENT_REMOVE+image,595),"cross-session preview or removal");
    select_chat(app,10);
}
fn check_send(dir:const u8[:],host:desktop::Host&,images:desktop::Images&) {
    var app=kgame::AppState {..};
    setup(app,dir);
    defer kgame::release_attachments(app);
    let note=str(dir,"/说明 1.txt");
    let photo=str(dir,"/no-extension");
    let other=str(dir,"/other.txt");
    defer { let _=delete_file(note); let _=delete_file(photo); let _=delete_file(other); }
    check(write_file(note,"first snapshot\n中文内容") && write_file(other,"other draft") &&
        kgame::write_rgba_png(photo,2,1,[10,20,30,255,40,50,60,255]),"temporary files");
    check(!send(app) && app.messages.len==0 && app.streams.len==0,"empty message");
    kgame::editor_set(kgame::ED_COMPOSER,"pending draft");
    check(kgame::attachment_path(app,10,note,1) && kgame::attachment_path(app,10,photo,1) && send(app) &&
        app.streams.len==0 && app.messages.len==0 && kgame::ed_composer.text=="pending draft",
        "sent while loading");
    check(kgame::handle_action(app,kgame::ACT_MULTITASK,2) && !app.sessions[0].multitask,"multitask shared attachments");
    select_chat(app,11);
    check(kgame::attachment_path(app,11,other,3),"second session");
    settle(app,images);
    select_chat(app,10);
    let text=app.attachments[0];
    let pic=app.attachments[1];
    check(text.ready && !text.image && pic.ready && pic.image && pic.w==2 && pic.h==1 && kgame::turn_png(pic.data),
        "extensionless image or text decode");
    check(has_asset(images,pic.token,0,2,1) && has_asset(images,pic.token,1,256,128) &&
        has_asset(images,pic.token,2,64,64),"missing full or thumbnail texture");
    check_preview(app,text.token,pic.token);
    check_large_preview(app,host,images,pic.token);
    check(write_file(note,"edited later") && delete_file(photo) && send(app) && app.streams.len==0 &&
        app.messages.len==0 && kgame::ed_composer.text=="pending draft" && kgame::attachment_count(app,10)==2,
        "missing backend discarded draft");
    app.runtimes[0].available=true;
    app.runtimes[0].cli_status=kgame::CliStatus.SignedIn;
    app.provider_cfg.models[7]=app.put_txt("gpt-4.1");
    app.sessions[0].model=app.put_txt("text-only");
    check(send(app) && app.streams.len==0 && app.messages.len==0 && kgame::ed_composer.text=="pending draft",
        "unsupported model took image");
    app.sessions[0].model=app.put_txt("gpt-4.1");
    kgame::editor_set(kgame::ED_COMPOSER,"/multitask");
    check(send(app) && !app.sessions[0].multitask && kgame::ed_composer.text=="/multitask" &&
        app.messages.len==0 && app.streams.len==0,"slash command executed");
    kgame::editor_set(kgame::ED_COMPOSER,"pending draft");
    app.kar_store_dir=app.put_txt(note);
    check(send(app) && app.streams.len==0 && app.messages.len==0 && kgame::ed_composer.text=="pending draft" &&
        kgame::attachment_count(app,10)==2 && app.txt(app.sessions[0].title)=="Offline",
        "failure to reserve leaked or lost draft");
    app.kar_store_dir=app.put_txt(dir);
    var files:kgame::TurnFile[>..<]=[];
    var data:u8[>..]=[];
    check(kgame::attachment_prepare(app,10,"test",files,data,700) && files.len==2 &&
        kgame::turn_bytes(data,files[0].bytes)=="first snapshot\n中文内容" &&
        kgame::turn_bytes(data,files[1].bytes)==pic.data,"source reread at send");
    kgame::editor_set(kgame::ED_COMPOSER,"   ");
    check(send(app) && app.streams.len==1 && app.messages.len==2 && kgame::ed_composer.text.len==0,
        "attachment-only submission");
    let mid=app.messages[0].id;
    let stage=str(app.txt(app.streams[0].turn_dir));
    let store=str(dir,"/",app.txt(app.streams[0].chat_id));
    defer {
        for name in ["0","1","preferences.json"] { let _=delete_file(str(store,"/",name)); }
        let _=delete_dir(store);
        let _=delete_file(str(dir,"/latest"));
    }
    check(app.txt(app.messages[0].body)=="Please review the attached files." && app.messages[0].attachment_total==2 &&
        kgame::attachment_count(app,10)==0 && kgame::attachment_count(app,10,mid)==2 &&
        kgame::attachment_count(app,11)==1 && app.attachments[1].data.len==0 &&
        app.attachments[0].data=="first snapshot\n中文内容" && has_asset(images,pic.token,0,2,1),"message ownership");
    let end=clock_ns()+8000000000;
    while app.streams.len>0 && clock_ns()<end {
        let _=kgame::poll_ai_stream(app,1000);
        sleep_ms(3);
    }
    if app.streams.len>0 { kgame::stop_live_ai_stream(app,10,1100); abort("fixture timed out"); }
    check(!is_dir(stage) && app.txt(app.messages[1].body)=="verified snapshot","wrong fixture response or retained staging");
    var stored:u8[>..]=[];
    check(read_file(str(store,"/1"),stored) && kgame::str_contains_ci(stored,"\"attachment_count\":2") &&
        !kgame::str_contains_ci(stored,"first snapshot") &&
        !kgame::str_contains_ci(stored,"说明 1.txt") && !kgame::str_contains_ci(stored,"no-extension"),
        "attachment bytes or file names persisted");
    check(!kgame::handle_action(app,kgame::ATTACHMENT_REMOVE+pic.token,1110) &&
        kgame::handle_action(app,kgame::ATTACHMENT_ACTION+pic.token,1120) &&
        !kgame::handle_action(app,kgame::ACT_FILE_DISCARD,1130) &&
        kgame::handle_action(app,kgame::ACT_FILE_PREV,1140) && app.file_view.token==text.token &&
        kgame::handle_action(app,kgame::ACT_FILE_CLOSE,1150),"sent item mutation or gallery navigation");
    app.messages.clear();
    settle(app,images);
    check(app.attachments.len==1 && kgame::attachment_count(app,11)==1 &&
        !has_asset(images,pic.token,0,2,1),"retired message assets");
}
fn main() {
    let argv=args();
    if argv.len>1 { cli_fixture(); return; }
    kgame::init_editors();
    let dir=kgame::turn_private_dir();
    check(dir.len>0,"temporary directory");
    defer { let _=delete_dir(dir); }
    var host=desktop::Host {..};
    var images=desktop::Images {..};
    check(host.open("Offline attachment test",3612,2376,true),"offscreen texture surface");
    defer host.close(images);
    host.pixel_scale=2;
    kgame::load_system_fonts(kgame::live_book);
    kgame::live_font_scale=2;
    check(kgame::upload_icon_atlas(images),"icon textures");
    check_external_files(dir,images);
    check_readers(dir,images);
    check_background_failure(dir,images);
    check_delayed(dir,images);
    check_failed_crop(dir,images);
    check_send(dir,host,images);
    write_stdout("PASS local files, offscreen images, worker cancellation, isolation and offline turns\n");
}
