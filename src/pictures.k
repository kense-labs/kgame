namespace kgame;
import channel;
import kgpui;
import kgpui.desktop;
import os;
import std;

let PICTURE_LIMIT:i64=16777216;
let PICTURE_BUDGET:i64=201326592;
struct Picture {
    key:i64=0,
    w:i64=0,
    h:i64=0,
    failed:bool=false,
}
struct PictureJob {
    key:i64=0,
    thread:i64= -1,
    pipe:channel::ByteChannel,
}
fn picture_path(path:const u8[:]) -> bool {
    for ext in [".png",".jpg",".jpeg",".gif",".webp",".bmp",".ico",".tiff",".tif",".ppm",".pgm",".pbm",".pnm"] {
        if path.len>ext.len && str_contains_ci(path[path.len-ext.len..],ext) { return true; }
    }
    false
}
fn new_picture(app:AppState&) -> Picture {
    app.picture_serial++;
    Picture {key:730000000+app.picture_serial,..}
}
fn retire_picture(app:AppState&, pic:Picture) {
    if pic.w>0 {
        app.picture_retired.push(pic.key);
        app.picture_bytes-=pic.w*pic.h*4;
    }
}
fn is_photo(app:AppState&,i:i64) -> bool {
    i>=0 && i<app.documents.len && app.documents[i].photo.key!=0
}
fn refresh_photo(app:AppState&,di:i64) {
    retire_picture(app,app.documents[di].photo);
    let next=new_picture(app);
    app.documents[di].photo=next;
    app.documents[di].loaded=true;
}
fn picture_document(app:AppState&,dir:const u8[:],path:const u8[:]) -> i64 {
    for i in app.documents.len {
        let doc=app.documents[i];
        if str_eq(dir,app.txt(doc.dir)) && str_eq(path,app.txt(doc.path)) {
            if doc.photo.failed { refresh_photo(app,i); }
            return i;
        }
    }
    let i=app.documents.len;
    app.documents.push(Document {dir:app.put_txt(dir),path:app.put_txt(path),..});
    refresh_photo(app,i);
    i
}

// Sources 0, 1, 2 are HEAD, index and disk. Never invoke a diff driver,
// textconv or network fetch to produce an image. Only publish frame zero.
thread_fn read_picture(var dir:u8[>..],var path:u8[>..],source:i64,pipe:channel::ByteChannel) {
    defer channel::close(pipe);
    var data:u8[>..]=[];
    if source==2 {
        let full=str(dir,"/",path);
        if !document_path_ok(dir,path) || stat_size(full,false)>PICTURE_LIMIT || !read_file(full,data) { return; }
    } else {
        let rev=str(if source==0 { "HEAD:./" } else { ":./" },path);
        var size:u8[>..]=[];
        var err:u8[>..]=[];
        if run_cmd_sync(["/usr/bin/git","--no-lazy-fetch","cat-file","-s",rev],dir,size,err,2500)!=0 ||
            parse_i64_prefix(size)>PICTURE_LIMIT { return; }
        if run_cmd_sync(["/usr/bin/git","--no-lazy-fetch","cat-file","blob",rev],dir,data,err,3500)!=0 { return; }
    }
    var image=kgpui::RenderImage { .. };
    if data.len==0 || data.len>PICTURE_LIMIT || !image.decode_image(data) { return; }
    let n=image.width*image.height*4;
    if n<=0 || n>67108864 || n>image.pixels.len { return; }
    let _=channel::try_send(pipe,to_bytes([image.width,image.height]));
    let _=channel::try_send(pipe,image.pixels[..n]);
}

fn queue_picture(app:AppState&,pic:Picture,path:Span,source:i64) -> bool {
    if pic.key==0 || pic.failed || pic.w>0 { return false; }
    let pipe=channel::open_bytes(2,67108864);
    let worker=thread_spawn(read_picture,str(active_worktree_dir(app)),str(app.txt(path)),source,pipe);
    app.picture_job=PictureJob {pic.key,worker,pipe};
    true
}

fn finish_picture(images:desktop::Images&,job:PictureJob,room:i64) -> Picture {
    let _=thread_wait(job.thread);
    defer channel::release(job.pipe);
    var meta:u8[>..]=[];
    var rgba:u8[>..]=[];
    let fail=Picture {key:job.key,failed:true,..};
    if channel::try_recv(job.pipe,meta)!=1 || channel::try_recv(job.pipe,rgba)!=1 || rgba.len>room { return fail; }
    let dims,ok=from_bytes<i64[>..]>(meta);
    if !ok || dims.len!=2 || rgba.len!=dims[0]*dims[1]*4 || !images.upload_asset(kgpui::Asset {job.key,1,dims[0],dims[1]},rgba) { return fail; }
    Picture {key:job.key,w:dims[0],h:dims[1],..}
}

fn release_pictures(app:AppState&) {
    if app.picture_job.key==0 { return; }
    let _=thread_wait(app.picture_job.thread);
    channel::release(app.picture_job.pipe);
    app.picture_job=PictureJob { .. };
}

// A single bounded worker keeps the window responsive. A new generation on
// refresh/close prevents an old reply from replacing a newer file.
fn poll_pictures(app:AppState&,images:desktop::Images&) -> bool {
    for key in app.picture_retired { let _=images.unload_asset(key); }
    app.picture_retired.clear();
    var changed=false;
    let job=app.picture_job;
    if job.key!=0 {
        if !channel::is_closed(job.pipe) { return false; }
        let pic=finish_picture(images,job,PICTURE_BUDGET-app.picture_bytes);
        app.picture_job=PictureJob { .. };
        for i in app.documents.len {
            if app.documents[i].photo.key==pic.key { app.documents[i].photo=pic; changed=true; break; }
        }
        for i in app.parts.len {
            if app.parts[i].old.key==pic.key { app.parts[i].old=pic; changed=true; break; }
            if app.parts[i].fresh.key==pic.key { app.parts[i].fresh=pic; changed=true; break; }
        }
        if changed { app.picture_bytes+=pic.w*pic.h*4; }
        else if pic.w>0 { let _=images.unload_asset(pic.key); }
    }
    if app.top_view!=TopView.Workspace { return changed; }
    let layout=compute_effective_layout(app);
    if app.apps_panel_open && app.apps_tab==AppsTab.Files && is_photo(app,app.editor_doc) {
        if queue_picture(app,app.documents[app.editor_doc].photo,app.documents[app.editor_doc].path,2) { return changed; }
    }
    for g in 0..PANE_LIMIT {
        if !group_visible(layout,g) { continue; }
        let ti=find_tab_idx(app,active_tab_id_for_group(app,g));
        if ti<0 || app.tabs[ti].kind!=PaneKind.Editor { continue; }
        let di=app.tabs[ti].file_idx;
        if is_photo(app,di) && queue_picture(app,app.documents[di].photo,app.documents[di].path,2) { return changed; }
    }
    if app.parts.len>0 && visible_diff(app) {
        for part in app.parts {
            if !part.image || part.folded || part.file>=app.diff_files.len { continue; }
            let path=app.diff_files[part.file].path;
            let base=if part.staged { 0 } else { 1 };
            if queue_picture(app,part.old,path,base) || queue_picture(app,part.fresh,path,base+1) { break; }
        }
    }
    changed
}
