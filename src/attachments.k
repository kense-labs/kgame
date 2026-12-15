namespace kwrok;
import kgpui;
import kgpui.desktop;
import gfx;
import os;
import std;
import math;
import ffi;
import channel;
import slice_pool;

let ATTACHMENT_LIMIT:i64=8;
let ATTACHMENT_TOTAL:i64=12582912;
let ATTACHMENT_TEXT:i64=131072;
let ATTACHMENT_BYTES:i64=8388608;
let ATTACHMENT_ACTION:i64=24000000;
let ATTACHMENT_REMOVE:i64=25000000;
let ATTACHMENT_THUMB:i64=80000000;
let ATTACHMENT_BADGE:i64=81000000;
let ATTACHMENT_ASSET:i64=900000000;
let ATTACHMENT_GRID:i64=82000000;
let ACT_FILE_BROWSE:i64=1970;
let ACT_FILE_ADD:i64=1971;
let ACT_FILE_CLOSE:i64=1972;
let ACT_FILE_PREV:i64=1973;
let ACT_FILE_NEXT:i64=1974;
let ACT_FILE_ZOOM:i64=1975;
let ACT_FILE_MINUS:i64=1976;
let ACT_FILE_FIT:i64=1977;
let ACT_FILE_DISCARD:i64=1978;
let ACT_FILE_LOCAL:i64=1979;
let ACT_MENU_PASTE:i64=1980;
let FILE_OVERLAY:i64=9870;
let FILE_PREVIEW:i64=9871;
let FILE_SCROLL:i64=9872;
let FILE_DISMISS:i64=9873;
let FILE_REMOVE_MENU:i64=9874;

var attachment_bytes=slice_pool<u8>{..};
// Only the label and the source identifier live in the text arena. Contents
// belong to a disposable, per-message snapshot, never a saved session field.
struct Attachment {
    token:i64, sid:i64, worktree:i64, message:i64= -1, label:Span, source:Span,
    image:bool=false, ready:bool=false, started:i64,
    w:i64=0,h:i64=0, original_w:i64=0, original_h:i64=0, size:i64=0,
    data:u8[:]=attachment_bytes.items[..0],
    // Only browser crops carry these spans. A filename never marks an
    // ordinary image as a note. The original prompt remains intact for Kar.
    note_header:Span, note_tag:Span, note_text:Span, note_start:i64= -1, note_size:i64=0,
}
struct FileView {
    token:i64= -1, sid:i64= -1, message:i64= -1, worktree:i64= -1,
    open:bool=false, menu:bool=false, dragging:bool=false, zoom:i64=0, scroll:bool=false,
    dx:f32=0,dy:f32=0,ox:f32=0,oy:f32=0,anchor:kgpui::Rect, motion:MenuMotion=MenuMotion {..},
}
struct FileJob {
    token:i64= -1, worker:i64= -1, pipe:channel::ByteChannel,
}
// A one-byte worker reply is a failure. A successful job starts with the
// existing five-word image/text header, followed by the snapshot data.
let FILE_UNREADABLE:u8=1;
let FILE_EMPTY:u8=2;
let FILE_INPUT_LIMIT:u8=3;
let FILE_TEXT_LIMIT:u8=4;
let FILE_TEXT_INVALID:u8=5;
let FILE_IMAGE_INVALID:u8=6;
let FILE_TURN_LIMIT:u8=7;
let FILE_CACHE_LIMIT:u8=8;
let FILE_UPLOAD_FAILED:u8=9;
struct FileIssue {
    sid:i64,worktree:i64,label:Span,reason:u8,count:i64=1,toast:Span=Span {0,0},
    crop:Span=Span {0,0},after_token:i64=0,checked_revision:i64= -1,
}

// Only a failed browser export can create this guard. Match the generated
// filename and coordinate line, leaving the editable note text unrestricted.
fn attachment_failed_crop(app:AppState&,f:Attachment) -> Span {
    if !f.image || f.message>=0 || f.note_header.len==0 || f.label.len==0 { return arena_empty(); }
    let header=app.txt(f.note_header);
    let key=str(app.txt(f.label),"\nx=");
    for at in header.len {
        if header[at]!=key[0] || !str_starts_with(header[at..],key) { continue; }
        var end=at+key.len;
        while end<header.len && header[end]!='\n' { end++; }
        return Span {f.note_header.start+at,end-at};
    }
    arena_empty()
}

fn attachment_missing_crop(app:AppState&,sid:i64,subject:const u8[:],now:i64) -> bool {
    if app.file_issues.len==0 || sid!=app.composer_session { return false; }
    var used:i64[ATTACHMENT_LIMIT]=[0;ATTACHMENT_LIMIT];
    var count=0;
    for i in app.file_issues.len {
        let issue=app.file_issues[i];
        if issue.sid!=sid || issue.worktree!=app.active_worktree_id || issue.crop.len==0 ||
           !str_contains_ci(subject,app.txt(issue.crop)) { continue; }
        // Existing images and other notes already in this batch cannot
        // stand in for a missing crop. Each fresh image covers one failure.
        var replacement:i64=0;
        for f in app.attachments {
            if f.sid!=sid || f.worktree!=issue.worktree || f.message>=0 || !f.ready || !f.image ||
               f.token<=issue.after_token || (f.note_header.len>0 && app.txt(f.label)!=app.txt(issue.label)) { continue; }
            var taken=false;
            for j in count { if used[j]==f.token { taken=true; break; } }
            if !taken { replacement=f.token; break; }
        }
        if replacement==0 || count>=ATTACHMENT_LIMIT {
            show_toast(app,tr(app.zh_locale,"批注截图未加载。请补充图片或移除对应批注后发送。",
                "A screenshot failed to load. Add an image or remove its annotation before sending."),true,now);
            app.file_issues[i].toast=app.toast_text;
            return true;
        }
        used[count]=replacement;
        count++;
    }
    false
}
fn attachment_reason(zh:bool,code:u8) -> const u8[:] {
    if code==FILE_UNREADABLE { return tr(zh,"无法读取，请检查文件路径和权限","Check file location and read permissions"); }
    if code==FILE_EMPTY { return tr(zh,"文件为空","File is empty"); }
    if code==FILE_INPUT_LIMIT { return tr(zh,"源文件超过 16 MiB","File exceeds 16 MiB"); }
    if code==FILE_TEXT_LIMIT { return tr(zh,"文本超过 128 KiB","Text exceeds 128 KiB"); }
    if code==FILE_TEXT_INVALID { return tr(zh,"需要 UTF-8 纯文本或支持的图片","Use UTF-8 text or a supported image"); }
    if code==FILE_IMAGE_INVALID { return tr(zh,"图片无效或边长超过 4096 像素","Invalid image or dimensions over 4096 px"); }
    if code==FILE_TURN_LIMIT { return tr(zh,"本条消息的附件超过 12 MiB","Message attachments exceed 12 MiB"); }
    if code==FILE_CACHE_LIMIT { return tr(zh,"附件缓存已满","Attachment cache is full"); }
    if code==FILE_UPLOAD_FAILED { return tr(zh,"无法载入图片预览","Could not load image preview"); }
    tr(zh,"无法处理附件，请重试","Could not process attachment. Try again")
}
fn attachment_index(app:AppState&,token:i64) -> i64 {
    for i in app.attachments.len { if app.attachments[i].token==token { return i; } }
    -1
}
fn attachment_count(app:AppState&,sid:i64,message:i64= -1) -> i64 {
    var n=0;
    for item in app.attachments { if item.sid==sid && item.message==message { n++; } }
    n
}

// Recover the user's directions from a generated browser note, never the
// URL, synthetic PNG name or screenshot coordinates. A filename by itself
// is ordinary user text. The original prompt remains intact in Kar.
fn attachment_note_caption(app:AppState&,prompt:const u8[:]) -> Span {
    let raw=canvas_user_text(prompt);
    if !str_contains_ci(raw," · design-") || !str_contains_ci(raw,".png\nx=") { return arena_empty(); }
    var out:u8[>..]=[];
    var at=0;
    var notes=false;
    var coords=false;
    var found=false;
    for end in 0..raw.len+1 {
        if end<raw.len && raw[end]!='\n' { continue; }
        let line=raw[at..end];
        at=end+1;
        if line=="网页设计批注（位置相对各自视口快照左上角，单位 px）：" ||
           line=="Web design notes (px from the top left of each captured viewport):" || line=="Web design notes" {
            notes=true;
            continue;
        }
        if notes && line.len>5 && line[0]=='#' && digit_byte(line[1]) &&
           str_contains_ci(line," · design-") && line[line.len-4..]==".png" && end<raw.len &&
           str_starts_with(raw[end+1..],"x=") {
            coords=true;
            found=true;
            continue;
        }
        if coords { coords=false; continue; }
        if out.len>0 { out.push('\n'); }
        out.append(line);
    }
    if found { app.put_txt(trim_slice(out)) } else { arena_empty() }
}

// Snapshot text attachments can be reused within the original session.
// Never reread a source path or copy part of a mixed image/text batch.
fn attachment_retry_text(app:AppState&,m:ChatMsg,now:i64) -> bool {
    let sid=m.session_id;
    if m.kind!=MsgKind.UserPrompt || m.id<0 || attachment_owner(app)!=sid ||
       attachment_count(app,sid)>0 { return false; }
    var bytes=0;
    var used=0;
    var queued=0;
    var count=0;
    for f in app.attachments {
        if f.ready { used+=f.data.len+f.w*f.h*4; }
        if f.message<0 { queued+=f.data.len; }
        if f.sid!=sid || f.message!=m.id { continue; }
        if f.worktree!=app.active_worktree_id || !f.ready || f.image ||
           f.data.len==0 || f.data.len>ATTACHMENT_TEXT { return false; }
        bytes+=f.data.len;
        count++;
    }
    if count==0 || count!=m.attachment_total || count>ATTACHMENT_LIMIT || bytes>ATTACHMENT_TOTAL ||
       queued+bytes>67108864 || used+bytes>134217728 || app.attachments.len+count>256 || app.file_serial+count>999999 { return false; }
    let end=app.attachments.len;
    for i in end {
        let f=app.attachments[i];
        if f.sid!=sid || f.message!=m.id { continue; }
        let data=str(f.data);
        app.file_serial++;
        app.attachments.push(Attachment {token:app.file_serial,sid:sid,worktree:f.worktree,label:f.label,
            ready:true,started:now,size:f.size,data:attachment_bytes.alloc_copy(data),..});
    }
    app.file_reveal=sid;
    true
}
fn attachment_owner(app:AppState&) -> i64 {
    if app.file_view.open || talk.call || talk_input_locked() || talk_listening() || ed_composer.composing ||
       app.remove_target>=0 || app.permission_menu_open || app.model_menu_open ||
       composer_menu.open || mention_menu.open || app.review.options>=0 { return -1; }
    let sid=model_owner(app);
    let si=find_session_idx(app,sid);
    if si<0 || sid!=app.composer_session || app.sessions[si].worktree_id!=app.active_worktree_id ||
       app.sessions[si].multitask || task_review_open(app,sid) { return -1; }
    sid
}
fn attachment_fail(app:AppState&,now:i64,zh:const u8[:],en:const u8[:]) -> bool {
    show_toast(app,tr(app.zh_locale,zh,en),true,now);
    false
}
fn attachment_forget(app:AppState&,i:i64) {
    if i<0 || i>=app.attachments.len { return; }
    let item=app.attachments[i];
    attachment_bytes.free_slice(item.data);
    if item.image && item.ready { app.file_retired.push(item.token); }
    for j in i..app.attachments.len-1 { app.attachments[j]=app.attachments[j+1]; }
    let _=app.attachments.pop();
    if app.file_hover==item.token { app.file_hover= -1; }
    if app.file_view.token==item.token { app.file_view=FileView {..}; }
}
fn release_attachments(app:AppState&) {
    file_sheet_release();
    app.file_issues.clear();
    if app.file_job.worker>=0 {
        let _=thread_wait(app.file_job.worker);
        channel::release(app.file_job.pipe);
        app.file_job=FileJob {..};
    }
    while app.attachments.len>0 { attachment_forget(app,app.attachments.len-1); }
    app.file_retired.clear();
    app.file_view=FileView {..};
}
fn attachment_push(app:AppState&,sid:i64,label:const u8[:],path:const u8[:],raw:const u8[:],now:i64) -> bool {
    if sid<0 || attachment_owner(app)!=sid { return false; }
    if !turn_safe_name(label) { return attachment_fail(app,now,"文件名无效","Invalid file name"); }
    if attachment_count(app,sid)>=ATTACHMENT_LIMIT { return attachment_fail(app,now,"每条消息最多 8 个附件","Up to 8 attachments per message"); }
    if raw.len>PICTURE_LIMIT { return attachment_fail(app,now,"原图不能超过 16 MiB","Source image exceeds 16 MiB"); }
    var queued=raw.len;
    for f in app.attachments {
        if f.message>=0 { continue; }
        queued+=f.data.len;
        if f.sid==sid && path.len>0 && str_eq(app.txt(f.source),path) {
            return attachment_fail(app,now,"此文件已添加","File already attached");
        }
    }
    if queued>67108864 || app.attachments.len>=256 || app.file_serial>=999999 {
        return attachment_fail(app,now,"附件缓存已满，请先移除未发送的文件","Remove some unsent files before adding more");
    }
    app.file_serial++;
    app.attachments.push(Attachment {token:app.file_serial,sid:sid,worktree:app.active_worktree_id,
        label:app.put_txt(label),source:app.put_txt(path),image:raw.len>0 || picture_path(label),
        started:now,data:attachment_bytes.alloc_copy(raw),..});
    app.file_reveal=sid;
    app.active_editor_id=ED_COMPOSER;
    app.pty_focused=false;
    true
}
fn attachment_path(app:AppState&,sid:i64,path:const u8[:],now:i64) -> bool {
    if path.len<2 || path[0]!='/' || !kgpui::valid_utf8(path) { return false; }
    for c in path { if c==0 { return false; } }
    attachment_push(app,sid,path_basename(path),path,"",now)
}
fn attachment_image(app:AppState&,sid:i64,label:const u8[:],encoded:const u8[:],now:i64) -> bool {
    if encoded.len==0 { return attachment_fail(app,now,"剪贴板没有可用图像","No clipboard image"); }
    attachment_push(app,sid,label,"",encoded,now)
}
fn insert_file_reference(app:AppState&,path:const u8[:],first:i64,last:i64,now:i64) -> bool {
    if path.len==0 || path[0]=='/' || first<0 || last<first || last>=ed_composer.boundaries.len || ed_composer.composing { return false; }
    for c in path { if c<32 || c=='"' { return attachment_fail(app,now,"文件名无法作为引用插入","Cannot insert this file name as a reference"); } }
    let value=if str_contains_ci(path," ") { str("@\"",path,"\" ") } else { str("@",path," ") };
    if !ed_composer.replace_range(first,last,value) { return false; }
    remember_file_reference(app,path,value);
    app.active_editor_id=ED_COMPOSER; app.pty_focused=false;
    true
}

// File I/O, image decoding, downsampling and thumbnail masks stay off the
// window thread. Only a matching live token can consume a worker result.
fn attachment_read_status(path:const u8[:],out:u8[>..]&) -> u8 {
    if path.len==0 || path[0]!='/' || stat_kind(path,false)!=1 { return FILE_UNREADABLE; }
    var resolved:u8[>..]=[];
    if !realpath(path,resolved) { return FILE_UNREADABLE; }
    let n=stat_size(resolved,false);
    if n<0 { return FILE_UNREADABLE; }
    if n>PICTURE_LIMIT { return FILE_INPUT_LIMIT; }
    var name=str(resolved,"\0");
    let fd=kar_c_open(name[0],0x21000004);
    if fd<0 { return FILE_UNREADABLE; }
    defer kar_c_close(fd);
    if n==0 { return FILE_EMPTY; }
    out.resize(n,0);
    var off=0;
    while off<n {
        let count=pty_read(fd,ffi::slice_ptr(out)+(off as u64),(n-off) as u64);
        if count<=0 { out.clear(); return FILE_UNREADABLE; }
        off+=count;
    }
    var next:u8[1]=[0];
    if pty_read(fd,ffi::slice_ptr(next),1)!=0 { out.clear(); return FILE_UNREADABLE; }
    0
}
fn attachment_read(path:const u8[:],out:u8[>..]&) -> bool {
    attachment_read_status(path,out)==0
}
fn attachment_width(w:i64,h:i64) -> f32 {
    if w<=0 || h<=0 { return 64; }
    round(clamp(64.0*w/h,40.0,220.0)) as f32
}
fn attachment_resample(src:const u8[:],w:i64,h:i64,width:i64,height:i64,radius:f32,out:u8[>..]&) -> bool {
    if w<=0 || h<=0 || w>4096 || h>4096 || w*h*4>src.len || width<1 || height<1 { return false; }
    let box=kgpui::Rect {0,0,width,height};
    let asset=kgpui::Asset {1,1,w,h};
    let style=kgpui::ImageStyle {fit:if radius>0 { kgpui::Fit.Cover } else { kgpui::Fit.Fill },corners:kgpui::uniform_corners(radius),..};
    let p,good=kgpui::image_plan(asset,box,box,style);
    if !good { return false; }
    var columns:kgpui::ImageTap[>..<]=[];
    for x in width { columns.push(kgpui::image_tap(x+0.5,width,p.source.x,p.source.w,w)); }
    out.resize(width*height*4,0);
    for y in height {
        let row=kgpui::image_tap(y+0.5,height,p.source.y,p.source.h,h);
        for x in width {
            let pixel=kgpui::image_sample(src,w,columns[x],row,false);
            let pos=(y*width+x)*4;
            out[pos]=kgpui::quad_byte(pixel.r);
            out[pos+1]=kgpui::quad_byte(pixel.g);
            out[pos+2]=kgpui::quad_byte(pixel.b);
            out[pos+3]=kgpui::quad_byte(pixel.a*p.image_coverage(x+0.5,y+0.5));
        }
    }
    true
}
fn attachment_decode(bytes:const u8[:],pipe:channel::ByteChannel) -> bool {
    var image=kgpui::RenderImage {..};
    if !image.decode_image(bytes) { return false; }
    let a=image.width;
    let b=image.height;
    if a<1 || b<1 || a>4096 || b>4096 || a*b*4>image.pixels.len { return false; }
    let k=min(1.0,sqrt(1966080.0/(a*b)));
    let w=max(1,floor(a*k) as! i64);
    let h=max(1,floor(b*k) as! i64);
    var scaled:u8[>..]=[];
    if k<1 && !attachment_resample(image.pixels,a,b,w,h,0,scaled) { return false; }
    let pixels=if k<1 { scaled[..] } else { image.pixels[..w*h*4] };
    var png:u8[>..]=[];
    if !encode_rgba_png(w,h,pixels,png) || png.len>ATTACHMENT_BYTES { return false; }
    let tw=(attachment_width(w,h)*2) as! i64;
    var thumb:u8[>..]=[];
    var small:u8[>..]=[];
    if !attachment_resample(pixels,w,h,tw,128,20,thumb) || !attachment_resample(pixels,w,h,64,64,8,small) { return false; }
    channel::try_send(pipe,to_bytes([w,h,a,b,bytes.len]))==1 &&
        channel::try_send(pipe,png)==1 && channel::try_send(pipe,pixels)==1 &&
        channel::try_send(pipe,thumb)==1 && channel::try_send(pipe,small)==1
}
thread_fn attachment_worker(var path:u8[>..],var data:u8[>..],picture:bool,pipe:channel::ByteChannel) {
    defer channel::close(pipe);
    if path.len>0 {
        let code=attachment_read_status(path,data);
        if code!=0 { let _=channel::try_send(pipe,[code]); return; }
    }
    if data.len==0 { let _=channel::try_send(pipe,[FILE_EMPTY]); return; }
    if data.len>PICTURE_LIMIT { let _=channel::try_send(pipe,[FILE_INPUT_LIMIT]); return; }
    let image=picture || (data.len>=8 && (data[..8]=="\x89PNG\r\n\x1a\n" || data[..2]=="\xff\xd8" ||
        data[..6]=="GIF89a" || data[..6]=="GIF87a" || (data.len>=12 && data[..4]=="RIFF" && data[8..12]=="WEBP")));
    if image {
        if !attachment_decode(data,pipe) { let _=channel::try_send(pipe,[FILE_IMAGE_INVALID]); }
        return;
    }
    if data.len>ATTACHMENT_TEXT { let _=channel::try_send(pipe,[FILE_TEXT_LIMIT]); return; }
    if !kgpui::valid_utf8(data) { let _=channel::try_send(pipe,[FILE_TEXT_INVALID]); return; }
    for c in data {
        if c<32 && c!=9 && c!=10 && c!=13 && c!=12 { let _=channel::try_send(pipe,[FILE_TEXT_INVALID]); return; }
    }
    let _=channel::try_send(pipe,to_bytes([0,0,0,0,data.len]));
    let _=channel::try_send(pipe,data);
}
fn attachment_key(token:i64,mode:i64) -> i64 { ATTACHMENT_ASSET+token*3+mode }
fn attachment_unload(images:desktop::Images&,token:i64) {
    for mode in 0..3 { let _=images.unload_asset(attachment_key(token,mode)); }
}
// A failed file is never a pending attachment. Release its slot immediately
// so that retrying the same path works, and keep the notice with its draft.
fn attachment_reject(app:AppState&,index:i64,code:u8) -> bool {
    let f=app.attachments[index];
    attachment_forget(app,index);
    let crop=attachment_failed_crop(app,f);
    var issue=FileIssue {sid:f.sid,worktree:f.worktree,label:f.label,reason:code,crop:crop,after_token:app.file_serial,..};
    for i in app.file_issues.len {
        let prior=app.file_issues[i];
        if crop.len==0 && prior.crop.len==0 && prior.sid==f.sid && prior.worktree==f.worktree && prior.toast.len==0 {
            issue.count=prior.count+1;
            app.file_issues[i]=issue;
            return true;
        }
    }
    app.file_issues.push(issue);
    true
}
fn attachment_notices(app:AppState&,now:i64) -> bool {
    if app.file_issues.len==0 { return false; }
    let owner=model_owner(app);
    var dirty=false;
    var i=app.file_issues.len;
    while i>0 {
        i--;
        let issue=app.file_issues[i];
        let si=find_session_idx(app,issue.sid);
        let live=si>=0 && app.sessions[si].worktree_id==issue.worktree;
        let active=live && owner==issue.sid && app.composer_session==issue.sid && app.active_worktree_id==issue.worktree;
        if active && issue.crop.len>0 && issue.checked_revision!=ed_composer.revision && !ed_composer.composing {
            app.file_issues[i].checked_revision=ed_composer.revision;
            if !str_contains_ci(ed_composer.text,app.txt(issue.crop)) { app.file_issues[i].crop=arena_empty(); }
        }
        if issue.toast.len==0 && live {
            if active {
                let reason=attachment_reason(app.zh_locale,issue.reason);
                let message=if issue.count==1 { str(reason," · ",app.txt(issue.label)) }
                    else { str(issue.count,tr(app.zh_locale," 个附件失败 · "," files failed · "),reason," · ",app.txt(issue.label)) };
                show_toast(app,message,true,now);
                app.file_issues[i].toast=app.toast_text;
                dirty=true;
            }
            continue;
        }
        // Only retract our own toast. A newer notification may already have
        // replaced it while the user was navigating to another project.
        if issue.toast.len>0 && issue.toast==app.toast_text {
            if active && now<app.toast_until_ms { continue; }
            if !active {
                app.toast_text=Span {0,0};
                app.toast_until_ms=0;
                dirty=true;
            }
        }
        if live && app.file_issues[i].crop.len>0 { continue; }
        app.file_issues[i]=app.file_issues[app.file_issues.len-1];
        let _=app.file_issues.pop();
    }
    dirty
}
fn attachment_finish(app:AppState&,images:desktop::Images&,job:FileJob,now:i64) -> bool {
    let _=thread_wait(job.worker);
    defer channel::release(job.pipe);
    let index=attachment_index(app,job.token);
    if index<0 { return false; }
    let f=app.attachments[index];
    var head:u8[>..]=[];
    var bytes:u8[>..]=[];
    if channel::try_recv(job.pipe,head)!=1 { return attachment_reject(app,index,0); }
    if head.len==1 { return attachment_reject(app,index,head[0]); }
    let dims,ok=from_bytes<i64[>..]>(head);
    if !ok || dims.len!=5 || channel::try_recv(job.pipe,bytes)!=1 { return attachment_reject(app,index,0); }
    var total=bytes.len;
    var used=bytes.len;
    for other in app.attachments {
        if other.token==job.token || !other.ready { continue; }
        if other.sid==f.sid && other.message<0 { total+=other.data.len; }
        used+=other.data.len+other.w*other.h*4;
    }
    let w=dims[0]; let h=dims[1];
    if total>ATTACHMENT_TOTAL { return attachment_reject(app,index,FILE_TURN_LIMIT); }
    if used+w*h*4>134217728 { return attachment_reject(app,index,FILE_CACHE_LIMIT); }
    if w>0 {
        for mode in 0..3 {
            var pixels:u8[>..]=[];
            let pw=if mode==0 { w } else if mode==1 { (attachment_width(w,h)*2) as! i64 } else { 64 };
            let ph=if mode==0 { h } else if mode==1 { 128 } else { 64 };
            if channel::try_recv(job.pipe,pixels)!=1 || pixels.len!=pw*ph*4 ||
               !images.upload_asset(kgpui::Asset {attachment_key(job.token,mode),1,pw,ph},pixels) {
                attachment_unload(images,job.token);
                return attachment_reject(app,index,FILE_UPLOAD_FAILED);
            }
        }
    }
    attachment_bytes.free_slice(app.attachments[index].data);
    app.attachments[index].data=attachment_bytes.alloc_copy(bytes);
    app.attachments[index].image=w>0;
    app.attachments[index].w=w; app.attachments[index].h=h;
    app.attachments[index].original_w=dims[2]; app.attachments[index].original_h=dims[3];
    app.attachments[index].size=dims[4];
    app.attachments[index].ready=true;
    app.attachments[index].started=now;
    app.file_reveal=f.sid;
    true
}
fn attachment_live(app:AppState&,item:Attachment) -> bool {
    let i=find_session_idx(app,item.sid);
    if i<0 || app.sessions[i].worktree_id!=item.worktree { return false; }
    if item.message<0 { return true; }
    for m in app.messages { if m.id==item.message && m.session_id==item.sid && m.kind==MsgKind.UserPrompt { return true; } }
    false
}
fn attachment_poll(app:AppState&,images:desktop::Images&,now:i64) -> bool {
    var dirty=file_sheet_poll(app,now);
    var i=app.attachments.len;
    while i>0 {
        i--;
        if !attachment_live(app,app.attachments[i]) { attachment_forget(app,i); dirty=true; }
    }
    for token in app.file_retired { attachment_unload(images,token); }
    app.file_retired.clear();
    if app.file_job.worker>=0 && channel::is_closed(app.file_job.pipe) {
        let job=app.file_job;
        app.file_job=FileJob {..};
        if attachment_finish(app,images,job,now) { dirty=true; }
    }
    if attachment_notices(app,now) { dirty=true; }
    for f in app.attachments {
        if !app.reduced_motion && now-f.started<180 { dirty=true; }
        if f.ready || app.file_job.worker>=0 { continue; }
        let pipe=channel::open_bytes(5,ATTACHMENT_BYTES);
        let worker=thread_spawn(attachment_worker,str(app.txt(f.source)),str(f.data),f.image,pipe);
        app.file_job=FileJob {f.token,worker,pipe};
        dirty=true;
    }
    dirty
}
fn attachment_prepare(app:AppState&,sid:i64,clean:const u8[:],files:TurnFile[>..<]&,data:u8[>..]&,now:i64) -> bool {
    if sid<0 || attachment_owner(app)!=sid || clean.len==0 || files.len!=0 || data.len!=0 { return false; }
    if clean[0]=='/' { return attachment_fail(app,now,"请移除附件后再执行命令","Remove attachments before running a command"); }
    for f in app.attachments {
        if f.sid!=sid || f.message>=0 { continue; }
        if f.worktree!=app.active_worktree_id || !f.ready || f.data.len==0 {
            return attachment_fail(app,now,"正在读取附件，请稍候","Wait for attachments to finish loading");
        }
        let name=app.txt(f.label);
        let mime=if f.image { "image/png" } else { "text/plain" };
        let a=Span {data.len,name.len}; data.append(name);
        let b=Span {data.len,mime.len}; data.append(mime);
        let c=Span {data.len,f.data.len}; data.append(f.data);
        files.push(TurnFile {a,b,c});
    }
    let error=turn_files_error(app,sid,files,data);
    if error.len>0 { show_toast(app,error,true,now); return false; }
    files.len>0
}
// Resolve the generated metadata once at send time. The user may have
// typed around it, changed the note, or deleted the entire generated block.
fn attachment_note_start(app:AppState&,f:Attachment,mid:i64,start:i64) -> i64 {
    let header=app.txt(f.note_header);
    let text=app.txt(f.note_text);
    if !f.image || header.len==0 || text.len==0 { return -1; }
    var i=app.messages.len;
    while i>0 {
        i--;
        let m=app.messages[i];
        if m.id!=mid || m.session_id!=f.sid || m.kind!=MsgKind.UserPrompt { continue; }
        let body=app.txt(m.body);
        let last=body.len-header.len-text.len;
        if start>last { return -1; }
        for pos in start..last+1 {
            if body[pos]!=header[0] || !str_starts_with(body[pos..],header) { continue; }
            if str_starts_with(body[pos+header.len..],text) { return pos; }
        }
        break;
    }
    -1
}
fn attachment_sent(app:AppState&,sid:i64,mid:i64) {
    if mid<0 { return; }
    for i in app.file_issues.len {
        if app.file_issues[i].sid==sid && app.file_issues[i].worktree==app.active_worktree_id {
            app.file_issues[i].crop=arena_empty();
        }
    }
    var cursor=0;
    var browser_note=false;
    for i in app.attachments.len {
        if app.attachments[i].sid==sid && app.attachments[i].message<0 {
            let f=app.attachments[i];
            if f.note_header.len>0 {
                browser_note=true;
                app.attachments[i].note_start= -1;
                app.attachments[i].note_size=0;
                let pos=attachment_note_start(app,f,mid,cursor);
                if pos>=0 {
                    let size=f.note_header.len+f.note_text.len;
                    app.attachments[i].note_start=pos;
                    app.attachments[i].note_size=size;
                    cursor=pos+size;
                }
            }
            app.attachments[i].message=mid;
            if app.attachments[i].image {
                attachment_bytes.free_slice(app.attachments[i].data);
                app.attachments[i].data=attachment_bytes.items[..0];
            }
        }
    }
    for j in app.messages.len {
        let m=app.messages[j];
        if m.session_id!=sid || m.id!=mid || m.kind!=MsgKind.UserPrompt { continue; }
        app.messages[j].attachment_total=attachment_count(app,sid,mid);
        if browser_note { app.messages[j].attachment_caption=attachment_note_caption(app,app.txt(m.body)); }
        break;
    }
    app.file_hover= -1;
}
fn attachment_can_send(app:AppState&,sid:i64) -> bool {
    for f in app.attachments { if f.sid==sid && f.message<0 && !f.ready { return false; } }
    true
}
fn attachment_current(app:AppState&) -> i64 {
    let v=app.file_view;
    if v.sid<0 || v.sid!=model_owner(app) || v.sid!=app.composer_session || v.worktree!=app.active_worktree_id { return -1; }
    let i=attachment_index(app,v.token);
    if i<0 { return -1; }
    let f=app.attachments[i];
    if f.sid!=v.sid || f.message!=v.message || f.worktree!=v.worktree || !attachment_live(app,f) { return -1; }
    i
}
fn attachment_action(app:AppState&,act:i64,now:i64) -> bool {
    let remove=act>=ATTACHMENT_REMOVE;
    let token=act-(if remove { ATTACHMENT_REMOVE } else { ATTACHMENT_ACTION });
    let i=attachment_index(app,token);
    if i<0 || app.file_view.open { return false; }
    let f=app.attachments[i];
    if f.sid!=attachment_owner(app) || f.worktree!=app.active_worktree_id || !attachment_live(app,f) { return false; }
    if remove {
        if f.message>=0 { return false; }
        attachment_forget(app,i);
        app.active_editor_id=ED_COMPOSER;
        return true;
    }
    if !f.ready { return false; }
    app.file_view=FileView {token:token,sid:f.sid,worktree:f.worktree,message:f.message,open:true,scroll:true,..};
    app.active_editor_id=ED_NONE;
    app.text_drag.id=ED_NONE;
    let _=menu_step(app.file_view.motion,true,now,app.reduced_motion);
    true
}
fn attachment_neighbor(app:AppState&,at:i64,dir:i64) -> i64 {
    let ref=app.attachments[at];
    var i=at+dir;
    while i>=0 && i<app.attachments.len {
        let f=app.attachments[i];
        if f.sid==ref.sid && f.message==ref.message && f.worktree==ref.worktree && f.ready { return i; }
        i+=dir;
    }
    -1
}
fn attachment_zoom(step:i64) -> i64 {
    let scales=[50,75,100,125,150,200,300,400];
    scales[clamp(step+2,0,7)]
}
fn attachment_close(app:AppState&,now:i64) {
    app.file_view.open=false;
    app.file_view.dragging=false;
    let _=menu_step(app.file_view.motion,false,now,app.reduced_motion);
    if model_owner(app)==app.file_view.sid { app.active_editor_id=ED_COMPOSER; }
}
fn attachment_view_action(app:AppState&,act:i64,now:i64) -> bool {
    if !app.file_view.open { return false; }
    let i=attachment_current(app);
    if i<0 || act==ACT_FILE_CLOSE || act==ACT_CLOSE_MODALS {
        attachment_close(app,now);
        return true;
    }
    let f=app.attachments[i];
    if act==ACT_FILE_DISCARD {
        if f.message>=0 { return false; }
        attachment_close(app,now);
        attachment_forget(app,i);
        return true;
    }
    if app.file_view.menu { return false; }
    if act==ACT_FILE_PREV || act==ACT_FILE_NEXT {
        let j=attachment_neighbor(app,i,if act==ACT_FILE_PREV { -1 } else { 1 });
        if j<0 { return false; }
        app.file_view.token=app.attachments[j].token;
        app.file_view.zoom=0;
        app.file_view.scroll=true;
    } else if f.image && (act==ACT_FILE_ZOOM || act==ACT_FILE_MINUS || act==ACT_FILE_FIT) {
        let delta=if act==ACT_FILE_ZOOM { 1 } else { -1 };
        app.file_view.zoom=if act==ACT_FILE_FIT { 0 } else { clamp(app.file_view.zoom+delta,-2,5) };
    } else { return false; }
    app.file_view.dx=0; app.file_view.dy=0; app.file_view.dragging=false;
    true
}
fn attachment_context(app:AppState&,tree:kgpui::Tree&,x:f32,y:f32,now:i64) -> bool {
    let sid=attachment_owner(app);
    if sid<0 { return false; }
    for f in app.attachments {
        if f.sid!=sid || f.message>=0 || !f.ready { continue; }
        let b=element_rect(tree,ATTACHMENT_THUMB+f.token);
        if b.w>0 && x>=b.x && x<b.x+b.w && y>=b.y && y<b.y+b.h && attachment_action(app,ATTACHMENT_ACTION+f.token,now) {
            app.file_view.menu=true;
            app.file_view.anchor=kgpui::Rect {x,y,0,0};
            return true;
        }
    }
    false
}
fn attachment_events(app:AppState&,tree:kgpui::Tree&,events:const gfx::Event[:],now:i64) -> bool {
    var dirty=false;
    for e in events {
        if !app.file_view.open { break; }
        if e.kind==gfx::EVENT_FOCUS_LOST {
            app.file_view.dragging=false;
            if app.file_view.menu { attachment_close(app,now); return true; }
        }
        if e.kind==gfx::EVENT_MOUSE_BUTTON && e.button==gfx::MOUSE_LEFT {
            app.file_view.dragging=false;
            if e.down && !app.file_view.menu && hit_element_bounds(tree,FILE_PREVIEW,e.x,e.y) {
                if e.clicks>=2 { return attachment_view_action(app,if app.file_view.zoom==0 { ACT_FILE_ZOOM } else { ACT_FILE_FIT },now); }
                app.file_view.dragging=app.file_view.zoom>0;
                app.file_view.ox=e.x-app.file_view.dx;
                app.file_view.oy=e.y-app.file_view.dy;
            }
        }
        if e.kind==gfx::EVENT_MOUSE_MOTION && app.file_view.dragging {
            app.file_view.dx=e.x-app.file_view.ox;
            app.file_view.dy=e.y-app.file_view.oy;
            dirty=true;
        }
        if e.kind==gfx::EVENT_MOUSE_WHEEL {
            let ci=attachment_current(app);
            if ci>=0 && app.attachments[ci].image && !app.file_view.menu && e.y!=0 {
                if attachment_view_action(app,if e.y>0 { ACT_FILE_ZOOM } else { ACT_FILE_MINUS },now) { dirty=true; }
            } else { dirty=true; }
        }
        if e.kind!=gfx::EVENT_KEY || !e.down { continue; }
        let sc=e.scancode;
        let mod=(e.mods & (gfx::MOD_GUI | gfx::MOD_CTRL))!=0;
        var act=0;
        if sc==gfx::scancode("Escape") { act=ACT_FILE_CLOSE; }
        else if sc==gfx::scancode("Left") { act=ACT_FILE_PREV; }
        else if sc==gfx::scancode("Right") { act=ACT_FILE_NEXT; }
        else if sc==gfx::scancode("Delete") || sc==gfx::scancode("Backspace") { act=ACT_FILE_DISCARD; }
        else if mod && sc==gfx::scancode("0") { act=ACT_FILE_FIT; }
        else if mod && sc==gfx::scancode("=") { act=ACT_FILE_ZOOM; }
        else if mod && sc==gfx::scancode("-") { act=ACT_FILE_MINUS; }
        if act!=0 && attachment_view_action(app,act,now) { dirty=true; }
    }
    dirty
}
fn attachment_tick(app:AppState&,tree:kgpui::Tree&,x:f32,y:f32,focus:i64,now:i64) -> bool {
    var dirty=false;
    if app.file_view.open || app.file_view.motion.value>0 || app.file_view.motion.opened {
        if attachment_current(app)<0 { app.file_view=FileView {..}; return true; }
        let before=app.file_view.motion.value;
        dirty=menu_step(app.file_view.motion,app.file_view.open,now,app.reduced_motion) || before!=app.file_view.motion.value;
    }
    var token:i64= -1;
    if !app.file_view.open && app.attachments.len>0 {
        let sid=attachment_owner(app);
        for f in app.attachments {
            if f.sid!=sid || f.message>=0 { continue; }
            let b=element_rect(tree,ATTACHMENT_THUMB+f.token);
            if b.w>0 && ((x>=b.x && x<=b.x+b.w+5 && y>=b.y-5 && y<=b.y+b.h) ||
                focus==ATTACHMENT_BADGE+f.token || focus==ATTACHMENT_THUMB+f.token) { token=f.token; break; }
        }
    }
    if token!=app.file_hover { app.file_hover=token; dirty=true; }
    dirty
}
