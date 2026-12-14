namespace kwrok;
import kgpui;
import gfx;
import math;
import slice_pool;
import std;

// A mark refers to a frozen, visible viewport, not to a DOM node. Captures
// are shared by marks from the same pass and never follow a live navigation.
let ACT_WEB_DESIGN:i64=93000000;
let DESIGN_EXIT:i64=0;
let DESIGN_QUEUE:i64=1;
let DESIGN_ALL:i64=2;
let DESIGN_SAVE:i64=3;
let DESIGN_CANCEL:i64=4;
let DESIGN_FOCUS:i64=5;
let DESIGN_ATTACH:i64=6;
let DESIGN_VIEWPORT:i64=7;
let DESIGN_PICK:i64=10;
let DESIGN_TOGGLE:i64=20;
let DESIGN_DELETE:i64=30;
let DESIGN_LIMIT:i64=8;
let DESIGN_FRAMES:i64=9; // one free viewport even with eight different sources
let DESIGN_MEMORY:i64=134217728;
let DESIGN_DRAW:i64=32;
let DESIGN_MOVE:i64=16;

fn design_button(group:i64,cmd:i64) -> i64 { ACT_WEB_DESIGN+group*100+cmd }
fn design_asset(serial:i64) -> i64 { 960000000+serial }

var design_pixels=slice_pool<u8>{..};
struct DesignFrame {
    serial:i64, url:Span, zoom:i64, viewport_w:i64, viewport_h:i64,
    w:i64,h:i64, rgba:u8[:]=design_pixels.items[..0],
}
struct DesignNote {
    number:i64,frame:i64,area:kgpui::Rect,text:Span,selected:bool,
}
struct DesignDrag {
    mode:i64, start:kgpui::Point, before:kgpui::Rect,
}
struct WebDesign {
    active:bool, queue:bool, editing:bool, edit_index:i64= -1,
    request:i64, started:i64, latest:i64= -1, cache_full:bool,
    count:i64, counter:i64, draft:DesignNote, drag:DesignDrag,
    notes:DesignNote[DESIGN_LIMIT]=[DesignNote {..};DESIGN_LIMIT],
    frames:DesignFrame[DESIGN_FRAMES]=[DesignFrame {..};DESIGN_FRAMES],
}

fn design_frame(d:WebDesign) -> i64 { if d.editing { d.draft.frame } else { d.latest } }
fn design_selected(d:WebDesign) -> i64 {
    var n=0;
    for j in d.count { if d.notes[j].selected { n++; } }
    n
}
fn web_design_collect(app:AppState&,i:i64) {
    let d=app.web_tabs[i].design;
    for k in DESIGN_FRAMES {
        let f=d.frames[k];
        if f.serial<=0 || (d.active && d.latest==k) { continue; }
        var used=false;
        for n in d.count { if d.notes[n].frame==k { used=true; break; } }
        if used { continue; }
        if f.rgba.len>0 {
            app.web_retired.push(design_asset(f.serial));
            design_pixels.free_slice(f.rgba);
        }
        app.web_tabs[i].design.frames[k]=DesignFrame {..};
    }
}
fn web_design_release(app:AppState&,i:i64) {
    app.web_tabs[i].design.active=false;
    app.web_tabs[i].design.count=0;
    web_design_collect(app,i);
}
fn web_design_failed(app:AppState&,i:i64) {
    app.web_tabs[i].design.latest= -1;
    app.web_tabs[i].design.request=0;
    web_design_collect(app,i);
}
fn web_design_ready(p:WebTab) -> bool {
    !p.design.active && p.view!=0 && p.visible && p.url.len>0 && !p.pending && !p.loading && !p.failed
}
fn web_design_start(app:AppState&,i:i64,now:i64) -> bool {
    let p=app.web_tabs[i];
    if p.design.active || p.owner!=app.active_worktree_id { return false; }
    if !web_design_ready(p) && p.design.count==0 { return false; }
    let frame=if web_design_ready(p) { web_capture(app,i) } else { DesignFrame {..} };
    if frame.serial==0 && p.design.count==0 {
        show_toast(app,tr(app.zh_locale,"网页尚未就绪，请稍后再试","Page is not ready to capture"),true,now);
        return true;
    }
    web_park(app);
    app.web_find= -1;
    app.web_tabs[i].more=false;
    app.web_tabs[i].design.cache_full=false;
    app.active_editor_id=ED_NONE;
    app.pty_focused=false;
    // The user can still review old captures if the live page failed.
    if frame.serial==0 {
        app.web_tabs[i].design.active=true;
        app.web_tabs[i].design.queue=true;
        return true;
    }
    for k in DESIGN_FRAMES {
        if p.design.frames[k].serial!=0 { continue; }
        app.web_tabs[i].design.frames[k]=frame;
        app.web_tabs[i].design.latest=k;
        app.web_tabs[i].design.request=frame.serial;
        app.web_tabs[i].design.started=now;
        app.web_tabs[i].design.active=true;
        return true;
    }
    false
}

// The address and note fields cannot be displayed together. Reuse the KGPUI
// editor so IME, undo, grapheme selection and horizontal reveal keep working.
fn web_design_focus(app:AppState&,i:i64) {
    let p=app.web_tabs[i];
    if app.web_editing!=p.tab {
        web_park(app);
        app.web_editing=p.tab;
        editor_set(ED_ADDRESS,app.txt(p.design.draft.text));
    }
    app.active_editor_id=ED_ADDRESS;
    app.pty_focused=false;
}
fn web_design_edit(app:AppState&,i:i64,n:i64,area:kgpui::Rect,now:i64) {
    let d=app.web_tabs[i].design;
    if n<0 && d.count>=DESIGN_LIMIT {
        show_toast(app,tr(app.zh_locale,"本页最多保留 8 条批注，请先移除一条","Remove a note first (8 per tab)"),false,now);
        return;
    }
    let note=if n>=0 { d.notes[n] } else { DesignNote {frame:d.latest,area:area,selected:true,..} };
    if n<0 && app.web_tabs[i].view!=0 && d.latest>=0 {
        let nx = area.x + area.w * 0.5;
        let ny = area.y + area.h * 0.5;
        let _ = web_eval_js(app.web_tabs[i], WEB_PROBE_DOM, web_probe_inspect_point_js(nx, ny));
    }
    app.web_tabs[i].design.queue=false;
    app.web_tabs[i].design.edit_index=n;
    app.web_tabs[i].design.draft=note;
    app.web_tabs[i].design.editing=true;
    web_design_focus(app,i);
}
fn web_design_cancel(app:AppState&,i:i64) {
    if app.web_editing==app.web_tabs[i].tab {
        app.web_editing= -1;
        if app.active_editor_id==ED_ADDRESS { app.active_editor_id=ED_NONE; }
        if app.text_drag.id==ED_ADDRESS { app.text_drag.id=ED_NONE; }
        editor_set(ED_ADDRESS,"");
    }
    app.web_tabs[i].design.editing=false;
    app.web_tabs[i].design.edit_index= -1;
    app.web_tabs[i].design.draft=DesignNote {..};
    app.web_tabs[i].design.drag=DesignDrag {..};
}
fn web_design_leave(app:AppState&,i:i64,now:i64) -> bool {
    let d=app.web_tabs[i].design;
    if d.editing {
        let bound=app.web_editing==app.web_tabs[i].tab;
        let text=if bound { ed_address.text[..] } else { app.txt(d.draft.text) };
        let dirty=if d.edit_index<0 { text.len>0 } else {
            let prior=d.notes[d.edit_index];
            prior.area!=d.draft.area || !str_eq(app.txt(prior.text),text)
        };
        if dirty || (bound && ed_address.composing) {
            show_toast(app,tr(app.zh_locale,"请先保存或取消当前批注","Save or cancel this note first"),false,now);
            return false;
        }
        web_design_cancel(app,i);
    }
    app.web_tabs[i].design.active=false;
    app.web_tabs[i].design.queue=false;
    app.web_tabs[i].design.request=0;
    app.web_tabs[i].design.latest= -1;
    app.web_tabs[i].design.drag=DesignDrag {..};
    web_design_collect(app,i);
    true
}
fn web_design_save(app:AppState&,i:i64,now:i64) -> bool {
    let d=app.web_tabs[i].design;
    if !d.editing || d.drag.mode!=0 { return false; }
    let bound=app.web_editing==app.web_tabs[i].tab;
    if bound && ed_address.composing { return true; }
    let text=trim_slice(if bound { ed_address.text[..] } else { app.txt(d.draft.text) });
    if text.len==0 || text.len>4096 {
        show_toast(app,tr(app.zh_locale,"请填写 4 KiB 内的批注","Enter a note of up to 4 KiB"),true,now);
        return true;
    }
    var note=d.draft;
    if !str_eq(app.txt(note.text),text) { note.text=app.put_txt(text); }
    if d.edit_index<0 {
        note.number=d.counter+1;
        app.web_tabs[i].design.counter=note.number;
        app.web_tabs[i].design.notes[d.count]=note;
        app.web_tabs[i].design.count++;
    } else {
        app.web_tabs[i].design.notes[d.edit_index]=note;
    }
    web_design_cancel(app,i);
    true
}
fn web_design_delete(app:AppState&,i:i64,n:i64) {
    let count=app.web_tabs[i].design.count;
    for j in n+1..count { app.web_tabs[i].design.notes[j-1]=app.web_tabs[i].design.notes[j]; }
    app.web_tabs[i].design.notes[count-1]=DesignNote {..};
    app.web_tabs[i].design.count--;
    if count==1 { app.web_tabs[i].design.queue=false; }
    web_design_collect(app,i);
}

fn web_design_action(app:AppState&,action:i64,now:i64) -> bool {
    let g=(action-ACT_WEB_DESIGN)/100;
    let cmd=(action-ACT_WEB_DESIGN)%100;
    if app.top_view!=TopView.Workspace || app.floating_terminal_open { return false; }
    var tid=active_tab_id_for_group(app,g);
    var i=web_index(app,tid);
    var in_apps=false;
    if app.apps_panel_open && app.apps_tab==AppsTab.Browser {
        let cur=current_web(app);
        if cur>=0 { i=cur; tid=app.web_tabs[i].tab; in_apps=true; }
    }
    if !in_apps && (i<0 || !group_visible(compute_effective_layout(app),g)) { return false; }
    if i<0 || app.web_tabs[i].owner!=app.active_worktree_id { return false; }
    let d=app.web_tabs[i].design;
    if !d.active || d.drag.mode!=0 { return false; }
    if !in_apps && app.focused_group!=g && !select_tab(app,tid,now) { return false; }
    if cmd==DESIGN_EXIT { let _=web_design_leave(app,i,now); return true; }
    if d.editing {
        if cmd==DESIGN_SAVE { return web_design_save(app,i,now); }
        if cmd==DESIGN_CANCEL { web_design_cancel(app,i); return true; }
        if cmd==DESIGN_FOCUS { web_design_focus(app,i); return true; }
        if d.edit_index>=0 && cmd==DESIGN_DELETE+d.edit_index {
            web_design_cancel(app,i);
            web_design_delete(app,i,d.edit_index);
            return true;
        }
        return false;
    }
    if cmd==DESIGN_VIEWPORT && d.request==0 && d.latest>=0 && !d.queue {
        web_design_edit(app,i,-1,kgpui::Rect {0,0,1,1},now);
        return true;
    }
    if d.count==0 { return false; }
    if cmd==DESIGN_QUEUE { app.web_tabs[i].design.queue=!d.queue; return true; }
    if cmd==DESIGN_ATTACH { return web_design_attach(app,i,now); }
    if cmd==DESIGN_ALL && d.queue {
        let choose=design_selected(d)<d.count;
        for j in d.count { app.web_tabs[i].design.notes[j].selected=choose; }
        return true;
    }
    let n=cmd%10;
    if n>=d.count { return false; }
    if cmd==DESIGN_PICK+n && (d.queue || d.notes[n].frame==d.latest) {
        web_design_edit(app,i,n,d.notes[n].area,now);
        return true;
    }
    if !d.queue { return false; }
    if cmd==DESIGN_TOGGLE+n { app.web_tabs[i].design.notes[n].selected=!d.notes[n].selected; return true; }
    if cmd==DESIGN_DELETE+n { web_design_delete(app,i,n); return true; }
    false
}

struct DesignCrop { x:i64,y:i64,w:i64,h:i64 }

fn design_crop(f:DesignFrame,a:kgpui::Rect) -> DesignCrop {
    if f.w<1 || f.h<1 || a.w<=0 || a.h<=0 { return DesignCrop {..}; }
    let x=clamp(round(a.x*f.w) as! i64,0,f.w-1);
    let y=clamp(round(a.y*f.h) as! i64,0,f.h-1);
    let right=clamp(round((a.x+a.w)*f.w) as! i64,x+1,f.w);
    let bottom=clamp(round((a.y+a.h)*f.h) as! i64,y+1,f.h);
    DesignCrop {x,y,right-x,bottom-y}
}

// Export from the original clean pixels. UI masks, numbers and adjacent
// page content never become part of an attachment. Fit the draft budget
// before handing the PNG to the normal thumbnail/attachment worker.
fn design_png(f:DesignFrame,c:DesignCrop,limit:i64,out:u8[>..]&) -> bool {
    if c.w<1 || c.h<1 || c.x<0 || c.y<0 || c.x+c.w>f.w || c.y+c.h>f.h ||
       f.rgba.len!=f.w*f.h*4 || limit<=8192 { return false; }
    let pixels=min(1966080,(limit-8192)/4);
    let scale=min(1.0,min(4096.0/max(c.w,c.h),sqrt(pixels*1.0/(c.w*c.h))));
    let w=max(1,floor(c.w*scale) as! i64);
    let h=max(1,floor(c.h*scale) as! i64);
    var raw:u8[>..]=[];
    if w==c.w && h==c.h {
        for y in h {
            let start=((c.y+y)*f.w+c.x)*4;
            raw.append(f.rgba[start..start+w*4]);
        }
    } else {
        var columns:kgpui::ImageTap[>..<]=[];
        for x in w { columns.push(kgpui::image_tap(x+0.5,w,c.x,c.w,c.x+c.w)); }
        for y in h {
            let row=kgpui::image_tap(y+0.5,h,c.y,c.h,c.y+c.h);
            for x in w {
                let p=kgpui::image_sample(f.rgba,f.w,columns[x],row,false);
                raw.append([kgpui::quad_byte(p.r),kgpui::quad_byte(p.g),kgpui::quad_byte(p.b),kgpui::quad_byte(p.a)]);
            }
        }
    }
    encode_rgba_png(w,h,raw,out) && out.len<=min(limit,ATTACHMENT_BYTES)
}

fn design_location(app:AppState&,f:DesignFrame) -> const u8[:] {
    let url=web_saved(app.txt(f.url));
    if url.len==0 || url[0]=='/' { return ""; }
    for i in url.len { if url[i]=='?' || url[i]=='#' || url[i]<32 { return url[..i]; } }
    url
}
fn design_target(app:AppState&,tid:i64) -> i64 {
    let ti=find_tab_idx(app,tid);
    if ti<0 || app.tabs[ti].worktree_id!=app.active_worktree_id { return -1; }
    // active_session_id can fall back to another worktree. Only a bound
    // composer or this tab's originating chat is a valid destination here.
    for sid in [app.composer_session,app.tabs[ti].session_id] {
        let si=find_session_idx(app,sid);
        if sid>0 && si>=0 && app.sessions[si].worktree_id==app.active_worktree_id { return si; }
    }
    -1
}
fn design_name(n:DesignNote,f:DesignFrame) -> u8[>..] { str("design-",f.serial,"-",n.number,".png") }

fn web_design_attach(app:AppState&,i:i64,now:i64) -> bool {
    let page=app.web_tabs[i];
    let d=page.design;
    let count=design_selected(d);
    if count==0 || !d.active || d.editing || current_web(app)!=i || page.owner!=app.active_worktree_id { return false; }
    let si=design_target(app,page.tab);
    if si<0 || app.sessions[si].multitask || task_review_open(app,app.sessions[si].id) {
        return file_input_error(app,now,"请先在当前工作树打开普通对话","Open a single chat in this worktree first");
    }
    let sid=app.sessions[si].id;
    if talk.call || talk_listening() || talk_input_locked() || ed_composer.composing || !attachment_can_send(app,sid) {
        return file_input_error(app,now,"请先结束语聊、输入或附件加载","Finish voice chat, text composition or attachment loading first");
    }
    if file_input_full(app,sid,count,now) { return true; }
    var room=ATTACHMENT_TOTAL;
    for f in app.attachments { if f.sid==sid && f.message<0 { room-=f.data.len; } }
    var pending:u8[>..]=[];
    var spans:Span[DESIGN_LIMIT]=[Span {..};DESIGN_LIMIT];
    var text=str(tr(app.zh_locale,"网页设计批注（位置相对各自视口快照左上角，单位 px）：",
        "Web design notes (px from the top left of each captured viewport):"));
    var remaining=count;
    for j in d.count {
        let n=d.notes[j];
        if !n.selected { continue; }
        let f=d.frames[n.frame];
        let c=design_crop(f,n.area);
        var png:u8[>..]=[];
        if !design_png(f,c,room/remaining,png) {
            return file_input_error(app,now,"无法裁剪截图或草稿附件空间不足","Cannot crop screenshot or draft has insufficient attachment space");
        }
        room-=png.len;
        remaining--;
        spans[j]=Span {pending.len,png.len};
        pending.append(png);
        text.append(str("\n\n#",n.number," · ",design_location(app,f)," · ",design_name(n,f),
            "\nx=",c.x,", y=",c.y,", ",c.w,"×",c.h," / ",f.w,"×",f.h," px · ",
            f.viewport_w,"×",f.viewport_h," pt · ",f.zoom,"%\n",app.txt(n.text)));
    }
    if page.probe.selector.len > 0 || page.probe.error_count > 0 || page.probe.net_fail_count > 0 {
        var pctx: u8[>..] = [];
        web_probe_format_context(app, i, true, true, pctx);
        if pctx.len > 0 {
            text.append("\n\n");
            text.append(pctx);
        }
    }
    var chat:i64= -1;
    for t in app.tabs {
        if t.worktree_id==page.owner && t.kind==PaneKind.Chat && t.session_id==sid { chat=t.id; break; }
    }
    if chat<0 {
        let s=app.sessions[si];
        chat=ensure_pane_tab(app,app.focused_group,PaneKind.Chat,str(app.txt(s.title)),s.provider,sid,-1);
    }
    if !select_tab(app,chat,now) || attachment_owner(app)!=sid {
        let _=select_tab(app,page.tab,now);
        return file_input_error(app,now,"无法打开目标草稿","Cannot open the target draft");
    }
    let first=app.attachments.len;
    let reveal=app.file_reveal;
    var ok=true;
    for j in d.count {
        let s=spans[j];
        if s.len==0 { continue; }
        let n=d.notes[j];
        if !attachment_image(app,sid,design_name(n,d.frames[n.frame]),pending[s.start..s.start+s.len],now) { ok=false; break; }
    }
    let end=max(0,ed_composer.boundaries.len-1);
    if !ok || !ed_composer.replace_range(end,end,str(if ed_composer.text.len>0 { "\n\n" } else { "" },text)) {
        while app.attachments.len>first { attachment_forget(app,app.attachments.len-1); }
        app.file_reveal=reveal;
        let _=select_tab(app,page.tab,now);
        return file_input_error(app,now,"未添加批注，请检查草稿和附件容量","No notes added. Check draft and attachment capacity.");
    }
    inline_sync(app);
    // A keyboard activation may itself have been Return. Do not forward
    // that same keystroke into the chat composer as a submit operation.
    app.active_editor_id=ED_NONE;
    app.web_tabs[i].design.queue=false;
    for j in d.count { app.web_tabs[i].design.notes[j].selected=false; }
    show_toast(app,tr(app.zh_locale,"已加入对话草稿，尚未发送","Added to chat draft · not sent"),false,now);
    true
}

// Selection geometry is normalized to the fitted image, never the outer
// pane or its letterboxing. The hit slop and minimum size are logical points.
fn design_point(r:kgpui::Rect,x:f32,y:f32) -> kgpui::Point {
    kgpui::Point {clamp((x-r.x)/r.w,0.0,1.0),clamp((y-r.y)/r.h,0.0,1.0)}
}
fn design_drag_mode(a:kgpui::Rect,p:kgpui::Point,r:kgpui::Rect) -> i64 {
    let dx=min(8.0/r.w,a.w/3);
    let dy=min(8.0/r.h,a.h/3);
    if p.x<a.x-dx || p.x>a.x+a.w+dx || p.y<a.y-dy || p.y>a.y+a.h+dy { return DESIGN_DRAW; }
    let h=if p.x<=a.x+dx { 1 } else if p.x>=a.x+a.w-dx { 2 } else { 0 };
    let v=if p.y<=a.y+dy { 4 } else if p.y>=a.y+a.h-dy { 8 } else { 0 };
    if h+v==0 { DESIGN_MOVE } else { h+v }
}
fn design_drag_area(d:DesignDrag,p:kgpui::Point,r:kgpui::Rect) -> kgpui::Rect {
    let a=d.before;
    let dx=p.x-d.start.x; let dy=p.y-d.start.y;
    if d.mode==DESIGN_DRAW { return kgpui::Rect {min(p.x,d.start.x),min(p.y,d.start.y),abs(dx),abs(dy)}; }
    if d.mode==DESIGN_MOVE {
        return kgpui::Rect {clamp(a.x+dx,0.0,1.0-a.w),clamp(a.y+dy,0.0,1.0-a.h),a.w,a.h};
    }
    var left=a.x; var top=a.y; var right=a.x+a.w; var bottom=a.y+a.h;
    let min_w=min(a.w,12.0/r.w); let min_h=min(a.h,12.0/r.h);
    if (d.mode&1)!=0 { left=clamp(left+dx,0.0,right-min_w); }
    if (d.mode&2)!=0 { right=clamp(right+dx,left+min_w,1.0); }
    if (d.mode&4)!=0 { top=clamp(top+dy,0.0,bottom-min_h); }
    if (d.mode&8)!=0 { bottom=clamp(bottom+dy,top+min_h,1.0); }
    kgpui::Rect {left,top,right-left,bottom-top}
}
fn web_design_stop_drag(d:WebDesign&) {
    d.draft.area=d.drag.before;
    d.drag=DesignDrag {..};
}
fn design_surface_at(tree:kgpui::Tree&,id:i64,g:i64,x:f32,y:f32) -> bool {
    // A button can dismiss its overlay before the same frame's pointer
    // events run. Respect the targets of the frame that actually got hit.
    let hit=tree.hit_target(kgpui::Point {x,y});
    hit==id || (hit>=design_button(g,50) && hit<design_button(g,60))
}
fn web_design_event(app:AppState&,tree:kgpui::Tree&,e:gfx::Event,now:i64) -> bool {
    if app.web_tabs.len==0 { return false; }
    let escape=e.kind==gfx::EVENT_KEY && e.down && e.scancode==gfx::scancode("Escape");
    let button=e.kind==gfx::EVENT_MOUSE_BUTTON && e.button==gfx::MOUSE_LEFT;
    let motion=e.kind==gfx::EVENT_MOUSE_MOTION;
    if !escape && !button && !motion && e.kind!=gfx::EVENT_FOCUS_LOST { return false; }
    let open=app.top_view==TopView.Workspace && desktop_surface_open(app);
    for i in app.web_tabs.len {
        if !app.web_tabs[i].design.active || (motion && app.web_tabs[i].design.drag.mode==0) { continue; }
        let page=app.web_tabs[i];
        let d=page.design;
        let focus=page.owner==app.active_worktree_id && page.tab==active_tab_id_for_group(app,app.focused_group);
        if d.drag.mode!=0 && (!open || !focus || e.kind==gfx::EVENT_FOCUS_LOST || escape) {
            web_design_stop_drag(app.web_tabs[i].design);
            return true;
        }
        if !open || page.owner!=app.active_worktree_id { continue; }
        if escape && focus {
            if e.repeat { return true; }
            if d.queue { app.web_tabs[i].design.queue=false; }
            else if d.editing && app.web_editing==page.tab && ed_address.composing { ed_address.cancel_composition(); }
            else if d.editing { web_design_cancel(app,i); }
            else { let _=web_design_leave(app,i,now); }
            return true;
        }
        if d.queue || (!button && !motion) || (d.drag.mode==0 && (motion || !e.down)) { continue; }
        let k=design_frame(d);
        if k<0 || d.frames[k].rgba.len==0 { continue; }
        let r=element_rect(tree,design_asset(d.frames[k].serial));
        if r.w<12 || r.h<12 {
            if d.drag.mode!=0 { web_design_stop_drag(app.web_tabs[i].design); return true; }
            continue;
        }
        let p=design_point(r,e.x,e.y);
        if button && e.down {
            if !kgpui::inside(r,e.x,e.y) || app.text_drag.id!=ED_NONE { continue; }
            let ti=find_tab_idx(app,page.tab);
            if ti<0 || active_tab_id_for_group(app,app.tabs[ti].group)!=page.tab { continue; }
            if !design_surface_at(tree,design_asset(d.frames[k].serial),app.tabs[ti].group,e.x,e.y) { return false; }
            if !focus && !select_tab(app,page.tab,now) { return false; }
            let mode=if d.editing { design_drag_mode(d.draft.area,p,r) } else { DESIGN_DRAW };
            app.web_tabs[i].design.drag=DesignDrag {mode,p,d.draft.area};
            return true;
        }
        if d.drag.mode==0 { continue; }
        var a=design_drag_area(d.drag,p,r);
        if motion { app.web_tabs[i].design.draft.area=a; return true; }
        web_design_stop_drag(app.web_tabs[i].design);
        if d.drag.mode==DESIGN_DRAW {
            let w=a.w*r.w; let h=a.h*r.h;
            if w*w+h*h<25 {
                // A point mark includes a small, movable crop around the click.
                let sw=min(1.0,104.0/r.w); let sh=min(1.0,64.0/r.h);
                a=kgpui::Rect {clamp(p.x-sw/2,0.0,1.0-sw),clamp(p.y-sh/2,0.0,1.0-sh),sw,sh};
            } else if w<12 || h<12 {
                show_toast(app,tr(app.zh_locale,"框选区域至少为 12 × 12","Select at least 12 × 12 points"),false,now);
                return true;
            }
        }
        if d.editing { app.web_tabs[i].design.draft.area=a; web_design_focus(app,i); }
        else { web_design_edit(app,i,-1,a,now); }
        return true;
    }
    false
}
