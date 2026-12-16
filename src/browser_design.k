namespace kwrok;
import kgpui;
import gfx;
import math;
import os;
import slice_pool;
import std;
import json;

// A DOM hit proposes a rectangle. The saved mark always refers to the
// original viewport pixels and never follows a live navigation.
let ACT_WEB_DESIGN:i64=93000000;
let DESIGN_EXIT:i64=0;
let DESIGN_QUEUE:i64=1;
let DESIGN_ALL:i64=2;
let DESIGN_SAVE:i64=3;
let DESIGN_CANCEL:i64=4;
let DESIGN_FOCUS:i64=5;
let DESIGN_ATTACH:i64=6;
let DESIGN_VIEWPORT:i64=7;
let DESIGN_OPTIONS:i64=8;
let DESIGN_PARENT:i64=40;
let DESIGN_CHILD:i64=41;
let DESIGN_DOM:i64=91;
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
    device_w:i64=0, device_h:i64=0,
    w:i64,h:i64, rgba:u8[:]=design_pixels.items[..0],
}
struct DesignNote {
    number:i64,frame:i64,area:kgpui::Rect,text:Span,selected:bool,
    tag:Span, detail:Span,
    // A parent's center may hit a different child than the one clicked.
    hit_point:kgpui::Point, hit_depth:i64,
}
struct DesignDrag {
    mode:i64, start:kgpui::Point, before:kgpui::Rect,
}
struct DesignMotion {
    mode:MenuMotion, selection:MenuMotion, editor:MenuMotion, options:MenuMotion, queue:MenuMotion,
}
struct WebDesign {
    motion:DesignMotion=DesignMotion {..},
    active:bool, queue:bool, editing:bool, edit_index:i64= -1,
    request:i64, capture_deadline:i64, latest:i64= -1, cache_full:bool,
    count:i64, counter:i64, draft:DesignNote, drag:DesignDrag,
    options:bool, interact:bool, lookup:i64, probe_at:i64, point:kgpui::Point, depth:i64,
    lookup_deadline:i64=0, adjust_steps:i64=0, save_revision:i64= -1,
    resume_until:i64, resume_view:u64, stable_after:i64,
    probe_point:kgpui::Point, probe_depth:i64, hover_pending:bool, hover_point:kgpui::Point,
    hover:kgpui::Rect, caption:Span, caption_capacity:i64,
    notes:DesignNote[DESIGN_LIMIT]=[DesignNote {..};DESIGN_LIMIT],
    frames:DesignFrame[DESIGN_FRAMES]=[DesignFrame {..};DESIGN_FRAMES],
}

// A press must not flash the provisional point crop between a DOM hover
// and its confirmed click. Dragging still draws directly under the pointer.
fn design_waiting_hit(d:WebDesign) -> bool {
    d.editing && d.lookup!=0 && d.draft.tag.len==0
}
fn design_show_hover(d:WebDesign) -> bool {
    if design_waiting_hit(d) { return true; }
    !d.editing && (d.drag.mode==0 || (d.drag.mode==DESIGN_DRAW && d.draft.area==d.drag.before))
}
fn design_step(m:MenuMotion&,show:bool,now:i64,reduced:bool) -> bool {
    let old=m.value;
    let moving=menu_step(m,show,now,reduced);
    moving || old!=m.value
}
fn design_motion_step(d:WebDesign&,now:i64,reduced:bool) -> bool {
    let canvas=d.active && !d.interact && !d.queue && d.request==0;
    let editing=canvas && d.editing && !design_waiting_hit(d);
    let selected=canvas && (editing || d.hover.w>0 || d.drag.mode!=0);
    let mode=design_step(d.motion.mode,d.active,now,reduced);
    let selection=design_step(d.motion.selection,selected,now,reduced || d.drag.mode!=0);
    let editor=design_step(d.motion.editor,editing && d.drag.mode==0,now,reduced);
    let options=design_step(d.motion.options,editing && d.options,now,reduced);
    let queue=design_step(d.motion.queue,d.active && d.queue,now,reduced);
    mode || selection || editor || options || queue
}
fn web_design_tick(app:AppState&,now:i64) -> bool {
    let i=current_web(app);
    if i<0 { return false; }
    let d=app.web_tabs[i].design;
    if !d.active && !d.motion.mode.opened && d.motion.mode.value==0 { return false; }
    // Drain the final pointer position at frame cadence. Do not wait for
    // the slower WebKit navigation poll or issue concurrent DOM probes.
    if d.active && d.hover_pending && d.lookup==0 && !d.editing && !d.queue && !d.interact &&
        d.drag.mode==0 && app.web_tabs[i].owner==app.active_worktree_id && desktop_surface_open(app) {
        design_probe_hover(app.web_tabs[i],now);
    }
    design_motion_step(app.web_tabs[i].design,now,app.reduced_motion)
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
    design_cancel_lookup(app.web_tabs[i].design);
    web_design_collect(app,i);
}
fn web_design_ready(p:WebTab) -> bool {
    !p.design.active && p.view!=0 && p.visible && p.url.len>0 && !p.pending && !p.loading && !p.failed
}
// A redirect or a temporarily covered web view affects capture readiness,
// never the toolbar's ink, hit target or ability to accept one click.
fn web_can_annotate(p:WebTab) -> bool {
    !p.design.active && p.url.len>0 && (!p.failed || p.design.count>0)
}
fn web_design_wait(app:AppState&,i:i64,now:i64) {
    let view=app.web_tabs[i].view;
    app.web_tabs[i].design.active=true;
    app.web_tabs[i].design.interact=true;
    app.web_tabs[i].design.resume_view=view;
    app.web_tabs[i].design.resume_until=now+10000;
    app.web_tabs[i].design.stable_after=now+140;
    app.web_check=0;
}
// WebKit can begin another navigation between requesting and delivering a
// snapshot. Discard its serial and wait on the same view, within the original
// deadline. A late callback must never replace the new document's image.
fn web_design_redirect(app:AppState&,i:i64,now:i64) {
    let deadline=app.web_tabs[i].design.capture_deadline;
    web_design_failed(app,i);
    web_design_wait(app,i,now);
    app.web_tabs[i].design.resume_until=deadline;
}
fn web_design_start(app:AppState&,i:i64,now:i64) -> bool {
    let p=app.web_tabs[i];
    if !web_can_annotate(p) || p.owner!=app.active_worktree_id { return false; }
    let frame=if web_design_ready(p) { web_capture(app,i) } else { DesignFrame {..} };
    let waiting=frame.serial==0 && !p.failed && (!p.visible || !web_same_document(app,p));
    if !waiting && frame.serial==0 && p.design.count==0 {
        show_toast(app,tr(app.zh_locale,"网页尚未就绪，请稍后再试","Page is not ready to capture"),true,now);
        return true;
    }
    web_park(app);
    app.web_find= -1;
    app.web_tabs[i].more=false;
    app.web_tabs[i].design.cache_full=false;
    app.active_editor_id=ED_NONE;
    app.pty_focused=false;
    if waiting {
        web_design_wait(app,i,now);
        return true;
    }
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
        app.web_tabs[i].design.capture_deadline=now+10000;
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
fn design_cancel_lookup(d:WebDesign&) {
    d.lookup=0;
    d.lookup_deadline=0;
    d.hover_pending=false;
    d.adjust_steps=0;
    d.save_revision= -1;
}
// No page text, form values or HTML. Only a clipped box and a short label.
fn design_lookup(page:WebTab&,point:kgpui::Point,depth:i64) -> bool {
    let d=page.design;
    if !d.active || d.interact || d.queue || d.request!=0 || d.latest<0 || d.drag.mode!=0 ||
       page.view==0 || page.pending || page.loading || page.failed || design_frame(d)!=d.latest ||
       page.url!=d.frames[d.latest].url || depth<0 || depth>15 { return false; }
    let script=str("(()=>{const w=innerWidth,h=innerHeight;let e=document.elementFromPoint(",
        clamp(point.x,0.0,1.0),"*w,",clamp(point.y,0.0,1.0),"*h);for(let i=0;e&&i<",depth,";i++)e=e.parentElement;",
        "if(!e||e===document.documentElement)return '';const r=e.getBoundingClientRect(),p=v=>Math.round(Math.max(0,Math.min(1,v))*100000);",
        "return JSON.stringify({tag:e.localName.slice(0,24),cls:(e.classList[0]||'').slice(0,36),",
        "x:p(r.left/w),y:p(r.top/h),right:p(r.right/w),bottom:p(r.bottom/h)})})()");
    if !web_eval_js(page,DESIGN_DOM,script) { return false; }
    page.design.lookup_deadline=clock_ns()+2000000000;
    page.design.probe_point=point;
    page.design.probe_depth=depth;
    true
}
fn design_valid_label(text:const u8[:]) -> bool {
    for c in text {
        if !(c>='a' && c<='z') && !(c>='A' && c<='Z') && !(c>='0' && c<='9') && c!='-' && c!='_' { return false; }
    }
    true
}
fn design_accept_hit(app:AppState&,i:i64,data:const u8[:]) -> bool {
    let page=app.web_tabs[i];
    let d=page.design;
    if !d.active || d.interact || d.queue || d.hover_pending || d.drag.mode!=0 || d.latest<0 || design_frame(d)!=d.latest ||
       page.url!=d.frames[d.latest].url || page.loading || page.pending || page.failed ||
       page.owner!=app.active_worktree_id || current_web(app)!=i || data.len<2 || data.len>512 { return false; }
    var nodes:json::Node[>..]=[];
    var decoded:u8[>..]=[];
    let root,err=json::parse(data,nodes,decoded);
    if err.len>0 { return false; }
    let x,ax=json::as_i64(json::member(root,"x"));
    let y,ay=json::as_i64(json::member(root,"y"));
    let right,ar=json::as_i64(json::member(root,"right"));
    let bottom,ab=json::as_i64(json::member(root,"bottom"));
    let tag=kar_json_field(root,"tag");
    let cls=kar_json_field(root,"cls");
    if !ax || !ay || !ar || !ab || x<0 || y<0 || right>100000 || bottom>100000 || right<=x || bottom<=y ||
       tag.len==0 || tag.len>24 || !design_valid_label(tag) { return false; }
    let r=kgpui::Rect {x/100000.0,y/100000.0,(right-x)/100000.0,(bottom-y)/100000.0};
    if !kgpui::inside(r,d.probe_point.x,d.probe_point.y) { return false; }
    // An empty reply at the root must not consume an Up/Down step.
    app.web_tabs[i].design.point=d.probe_point;
    app.web_tabs[i].design.depth=d.probe_depth;
    let label=if cls.len>0 && cls.len<=36 && design_valid_label(cls) { str(tag," .",cls) } else { str(tag) };
    if d.editing {
        app.web_tabs[i].design.draft.area=r;
        app.web_tabs[i].design.draft.tag=app.put_txt(tag);
        app.web_tabs[i].design.draft.detail=app.put_txt(label);
    } else {
        app.web_tabs[i].design.hover=r;
        var cap=d.caption_capacity;
        let desc=web_probe_store(app,d.caption,cap,label);
        app.web_tabs[i].design.caption=desc;
        app.web_tabs[i].design.caption_capacity=cap;
    }
    true
}
// Keep exactly one DOM query in flight. A quick sequence of arrow keys
// walks the hierarchy from each confirmed hit, including off-centre clicks.
// A pending Save belongs to this tab and this revision of the note only.
fn design_apply_hit(app:AppState&,i:i64,serial:i64,data:const u8[:]) -> bool {
    let page=app.web_tabs[i];
    let d=page.design;
    if serial<=0 || d.lookup!=serial { return false; }
    app.web_tabs[i].design.lookup=0;
    app.web_tabs[i].design.lookup_deadline=0;
    if d.editing { app.web_tabs[i].design.hover=kgpui::Rect {..}; }
    if d.hover_pending { return false; }
    let hit=design_accept_hit(app,i,data);
    if hit && d.adjust_steps!=0 {
        let delta=if d.adjust_steps>0 { 1 } else { -1 };
        let depth=d.probe_depth+delta;
        if depth>=0 && depth<=15 && design_lookup(app.web_tabs[i],d.probe_point,depth) {
            app.web_tabs[i].design.adjust_steps-=delta;
            return true;
        }
    }
    app.web_tabs[i].design.adjust_steps=0;
    app.web_tabs[i].design.save_revision= -1;
    if d.save_revision<0 || !d.editing || app.web_editing!=page.tab || ed_address.revision!=d.save_revision ||
       ed_address.composing || current_web(app)!=i || !desktop_surface_open(app) { return hit || design_waiting_hit(d); }
    if !hit {
        show_toast(app,tr(app.zh_locale,"未能定位元素，请确认选区后再保存","Check the selected area and save again."),false,app.motion.now_ms);
        return true;
    }
    web_design_save(app,i,app.motion.now_ms)
}
fn design_adjust(page:WebTab&,up:bool) -> bool {
    let d=page.design;
    if d.lookup!=0 || d.hover_pending {
        let base=if d.hover_pending { 0 } else { d.probe_depth };
        page.design.adjust_steps=clamp(d.adjust_steps+(if up { 1 } else { -1 }),-base,15-base);
        return true;
    }
    if d.editing && d.draft.tag.len==0 {
        let delta=if up { -0.01 } else { 0.01 };
        page.design.draft.area.y=clamp(d.draft.area.y+delta,0.0,1.0-d.draft.area.h);
        return true;
    }
    if !d.editing && d.hover.w<=0 { return false; }
    design_lookup(page,d.point,if up { d.depth+1 } else { max(0,d.depth-1) })
}
fn web_design_edit(app:AppState&,i:i64,n:i64,area:kgpui::Rect,now:i64) {
    let d=app.web_tabs[i].design;
    if n<0 && d.count>=DESIGN_LIMIT {
        show_toast(app,tr(app.zh_locale,"本页最多保留 8 条批注，请先移除一条","Remove a note first (8 per tab)"),false,now);
        return;
    }
    let note=if n>=0 { d.notes[n] } else { DesignNote {frame:d.latest,area:area,selected:true,..} };
    design_cancel_lookup(app.web_tabs[i].design);
    app.web_tabs[i].design.hover=kgpui::Rect {..};
    app.web_tabs[i].design.options=false;
    app.web_tabs[i].design.point=if note.tag.len>0 { note.hit_point } else { kgpui::Point {area.x+area.w/2,area.y+area.h/2} };
    app.web_tabs[i].design.depth=note.hit_depth;
    app.web_tabs[i].design.queue=false;
    app.web_tabs[i].design.edit_index=n;
    app.web_tabs[i].design.draft=note;
    app.web_tabs[i].design.editing=true;
    web_design_focus(app,i);
}
fn web_design_cancel(app:AppState&,i:i64) {
    design_cancel_lookup(app.web_tabs[i].design);
    app.web_tabs[i].design.hover=kgpui::Rect {..};
    app.web_tabs[i].design.options=false;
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
    design_cancel_lookup(app.web_tabs[i].design);
    app.web_tabs[i].design.interact=false;
    app.web_tabs[i].design.resume_until=0;
    app.web_tabs[i].design.resume_view=0;
    app.web_tabs[i].design.stable_after=0;
    app.web_tabs[i].design.hover=kgpui::Rect {..};
    app.web_tabs[i].design.queue=false;
    app.web_tabs[i].design.request=0;
    app.web_tabs[i].design.latest= -1;
    app.web_tabs[i].design.drag=DesignDrag {..};
    web_design_collect(app,i);
    true
}

// Keep at most one normal hover request in flight and remember the last
// pointer coordinate even when motion stops before the throttle expires.
fn design_probe_hover(page:WebTab&,now:i64) {
    let d=page.design;
    if d.request!=0 || !d.hover_pending || now-d.probe_at<24 || (d.lookup!=0 && now-d.probe_at<500) { return; }
    page.design.hover_pending=false;
    page.design.lookup=0;
    page.design.probe_at=now;
    if !design_lookup(page,d.hover_point,0) { design_cancel_lookup(page.design); }
}

// A live divider resize keeps WebKit in place. Other drags and overlays
// still suspend interaction just as they do on a frozen page.
fn design_live_resize(app:AppState&) -> bool {
    web_divider_drag(app) && app.tab_drag.phase==kgpui::DragPhase.Idle && !web_blocked(app)
}

// A Space interaction may have followed a link. Keep WebKit visible until
// its URL and loading state have settled, then capture this tab only.
fn web_design_poll(app:AppState&,i:i64,now:i64) -> bool {
    let page=app.web_tabs[i];
    let d=page.design;
    if !d.active { return false; }
    let here=page.owner==app.active_worktree_id && current_web(app)==i;
    if d.interact {
        let resizing=design_live_resize(app);
        if !here || (!resizing && !desktop_surface_open(app)) || (d.resume_until>0 &&
           ((d.resume_view!=0 && page.view!=d.resume_view) || app.active_editor_id!=ED_NONE)) {
            return web_design_leave(app,i,now);
        }
        if d.resume_until==0 || resizing { return false; }
        if page.failed || now>=d.resume_until {
            let _=web_design_leave(app,i,now);
            show_toast(app,tr(app.zh_locale,"网页未能就绪，请重新开启批注","Page not ready. Open Annotate again."),true,now);
            return true;
        }
        if d.resume_view==0 && page.view!=0 { app.web_tabs[i].design.resume_view=page.view; }
        if !page.visible || !web_same_document(app,page) {
            app.web_tabs[i].design.stable_after=now+140;
            return false;
        }
        if now<d.stable_after { return false; }
        let _=web_design_leave(app,i,now);
        let _=web_design_start(app,i,now);
        if app.web_tabs[i].design.request>0 { app.web_tabs[i].design.capture_deadline=d.resume_until; }
        return true;
    }
    if !here && d.request>0 { return web_design_leave(app,i,now); }
    if !here || d.queue || !desktop_surface_open(app) {
        design_cancel_lookup(app.web_tabs[i].design);
        app.web_tabs[i].design.hover=kgpui::Rect {..};
        return d.hover.w>0;
    }
    if d.hover_pending && !d.editing && d.drag.mode==0 { design_probe_hover(app.web_tabs[i],now); }
    else if d.lookup!=0 && d.lookup_deadline>0 && clock_ns()>=d.lookup_deadline {
        return design_apply_hit(app,i,d.lookup,"");
    }
    false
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
    if d.lookup!=0 {
        // The temporary click crop is only a placeholder until WebKit
        // reports the element. Keep editing if the user changes the text.
        if bound { app.web_tabs[i].design.save_revision=ed_address.revision; }
        return true;
    }
    var note=d.draft;
    note.hit_point=if note.tag.len>0 { d.point } else { kgpui::Point {..} };
    note.hit_depth=if note.tag.len>0 { d.depth } else { 0 };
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
        if cmd==DESIGN_OPTIONS { app.web_tabs[i].design.options=!d.options; return true; }
        if d.options && cmd==DESIGN_VIEWPORT {
            design_cancel_lookup(app.web_tabs[i].design);
            app.web_tabs[i].design.draft.area=kgpui::Rect {0,0,1,1};
            app.web_tabs[i].design.draft.tag=arena_empty();
            app.web_tabs[i].design.draft.detail=arena_empty();
            app.web_tabs[i].design.options=false;
            return true;
        }
        if d.options && (cmd==DESIGN_PARENT || cmd==DESIGN_CHILD) {
            let _=design_adjust(app.web_tabs[i],cmd==DESIGN_PARENT);
            return true;
        }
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
    var headers:Span[DESIGN_LIMIT]=[Span {..};DESIGN_LIMIT];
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
        let block_start=if remaining==count-1 { 0 } else { text.len };
        text.append(str("\n\n#",n.number," · ",design_location(app,f)," · ",design_name(n,f),
            "\nx=",c.x,", y=",c.y,", ",c.w,"×",c.h," / ",f.w,"×",f.h," px · ",
            f.viewport_w,"×",f.viewport_h," pt · "));
        if f.device_w>0 { text.append(str(f.device_w,"×",f.device_h," CSS px · ")); }
        text.append(str(f.zoom,"%\n"));
        if n.tag.len>0 { text.append(app.txt(n.tag)); text.append(": "); }
        headers[j]=Span {block_start,text.len-block_start};
        text.append(app.txt(n.text));
    }
    // A page probe belongs to the live tab, not to the selected snapshots.
    // Only the explicit diagnostics action may add its contents to a draft.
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
        let k=app.attachments.len-1;
        let header=headers[j];
        app.attachments[k].note_header=app.put_txt(text[header.start..header.start+header.len]);
        app.attachments[k].note_tag=n.tag;
        app.attachments[k].note_text=n.text;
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
    let space=e.kind==gfx::EVENT_KEY && e.scancode==gfx::scancode("Space");
    let up=e.scancode==gfx::scancode("Up");
    let arrow=e.kind==gfx::EVENT_KEY && e.down && (up || e.scancode==gfx::scancode("Down"));
    if !escape && !button && !motion && !space && !arrow && e.kind!=gfx::EVENT_FOCUS_LOST { return false; }
    let open=app.top_view==TopView.Workspace && desktop_surface_open(app);
    for i in app.web_tabs.len {
        if !app.web_tabs[i].design.active { continue; }
        let page=app.web_tabs[i];
        let d=page.design;
        let focus=page.owner==app.active_worktree_id && current_web(app)==i;
        if d.interact {
            let resizing=design_live_resize(app);
            if !focus || (!open && !resizing) || escape || e.kind==gfx::EVENT_FOCUS_LOST {
                let _=web_design_leave(app,i,now);
                // The shell owns the pointer until release or focus loss.
                return !(web_divider_drag(app) && (button || motion || e.kind==gfx::EVENT_FOCUS_LOST));
            }
            if resizing && button && !e.down && d.resume_until>0 {
                // Space came up first. Capture after the final frame has
                // been applied, even if this was a long drag.
                app.web_tabs[i].design.resume_until=now+10000;
                app.web_check=0;
            }
            if space && !e.down && d.resume_until==0 {
                app.web_tabs[i].design.resume_until=now+10000;
                app.web_tabs[i].design.resume_view=page.view;
                app.web_check=0;
                return true;
            }
            if space { return true; }
            continue;
        }
        if d.drag.mode!=0 && (!open || !focus || e.kind==gfx::EVENT_FOCUS_LOST || escape) {
            web_design_stop_drag(app.web_tabs[i].design);
            return true;
        }
        if !open || page.owner!=app.active_worktree_id { continue; }
        if focus && !app.pty_focused && !d.queue && d.drag.mode==0 && d.request==0 && d.latest>=0 &&
           (e.mods & (gfx::MOD_GUI|gfx::MOD_CTRL|gfx::MOD_ALT|gfx::MOD_SHIFT))==0 {
            if space && e.down && !e.repeat && !d.editing && app.active_editor_id==ED_NONE {
                app.web_tabs[i].design.interact=true;
                design_cancel_lookup(app.web_tabs[i].design);
                app.web_tabs[i].design.hover=kgpui::Rect {..};
                return true;
            }
            if arrow && (app.active_editor_id==ED_NONE || (d.editing && app.active_editor_id==ED_ADDRESS &&
                app.web_editing==page.tab && !ed_address.composing && ed_address.text.len==0)) {
                return design_adjust(app.web_tabs[i],up);
            }
        }
        if escape && focus && !app.pty_focused && (app.active_editor_id==ED_NONE ||
           (app.active_editor_id==ED_ADDRESS && app.web_editing==page.tab && d.editing)) {
            if e.repeat { return true; }
            if d.queue { app.web_tabs[i].design.queue=false; }
            else if d.editing && app.web_editing==page.tab && ed_address.composing { ed_address.cancel_composition(); }
            else if d.options { app.web_tabs[i].design.options=false; }
            else if d.editing { web_design_cancel(app,i); }
            else { let _=web_design_leave(app,i,now); }
            return true;
        }
        if d.queue || (!button && !motion) || (d.drag.mode==0 && !motion && !e.down) { continue; }
        // The pointer can settle over the page before WebKit delivers the
        // capture. Keep its last position, without replaying any clicks.
        if d.request>0 && motion && focus && !d.editing {
            let live=element_rect(tree,WEB_NODE+page.tab);
            let inside=live.w>=12 && live.h>=12 && kgpui::inside(live,e.x,e.y);
            app.web_tabs[i].design.hover_pending=inside;
            if inside { app.web_tabs[i].design.hover_point=design_point(live,e.x,e.y); }
            continue;
        }
        let k=design_frame(d);
        if k<0 || d.frames[k].rgba.len==0 { continue; }
        let r=element_rect(tree,design_asset(d.frames[k].serial));
        if r.w<12 || r.h<12 {
            if d.drag.mode!=0 { web_design_stop_drag(app.web_tabs[i].design); return true; }
            continue;
        }
        let p=design_point(r,e.x,e.y);
        if motion && d.drag.mode==0 {
            if d.editing || !focus { continue; }
            if !kgpui::inside(r,e.x,e.y) || !design_surface_at(tree,design_asset(d.frames[k].serial),app.focused_group,e.x,e.y) {
                design_cancel_lookup(app.web_tabs[i].design);
                app.web_tabs[i].design.hover=kgpui::Rect {..};
                return d.hover.w>0;
            }
            app.web_tabs[i].design.hover_pending=true;
            app.web_tabs[i].design.hover_point=p;
            app.web_tabs[i].design.adjust_steps=0;
            design_probe_hover(app.web_tabs[i],now);
            if d.hover.w>0 && !kgpui::inside(d.hover,p.x,p.y) {
                app.web_tabs[i].design.hover=kgpui::Rect {..};
                return true;
            }
            continue;
        }
        if button && e.down {
            if !kgpui::inside(r,e.x,e.y) || app.text_drag.id!=ED_NONE { continue; }
            if !focus { continue; }
            if !design_surface_at(tree,design_asset(d.frames[k].serial),app.focused_group,e.x,e.y) { return false; }
            let mode=if d.editing { design_drag_mode(d.draft.area,p,r) } else { DESIGN_DRAW };
            design_cancel_lookup(app.web_tabs[i].design);
            app.web_tabs[i].design.options=false;
            app.web_tabs[i].design.drag=DesignDrag {mode,p,d.draft.area};
            return true;
        }
        if d.drag.mode==0 { continue; }
        var a=design_drag_area(d.drag,p,r);
        if motion {
            // Keep the hover steady through normal click jitter.
            if d.drag.mode==DESIGN_DRAW && a.w*r.w*a.w*r.w+a.h*r.h*a.h*r.h<25 {
                app.web_tabs[i].design.draft.area=d.drag.before;
            } else { app.web_tabs[i].design.draft.area=a; }
            return true;
        }
        web_design_stop_drag(app.web_tabs[i].design);
        var click=false;
        if d.drag.mode==DESIGN_DRAW {
            let w=a.w*r.w; let h=a.h*r.h;
            if w*w+h*h<25 {
                click=true;
                // A point mark includes a small, movable crop around the click.
                let sw=min(1.0,104.0/r.w); let sh=min(1.0,64.0/r.h);
                a=kgpui::Rect {clamp(p.x-sw/2,0.0,1.0-sw),clamp(p.y-sh/2,0.0,1.0-sh),sw,sh};
            } else if w<12 || h<12 {
                show_toast(app,tr(app.zh_locale,"框选区域至少为 12 × 12","Select at least 12 × 12 points"),false,now);
                return true;
            }
        }
        if d.editing {
            if d.drag.mode!=DESIGN_DRAW && a==d.drag.before { web_design_focus(app,i); return true; }
            app.web_tabs[i].design.draft.area=a;
            app.web_tabs[i].design.draft.tag=arena_empty();
            app.web_tabs[i].design.draft.detail=arena_empty();
            web_design_focus(app,i);
        }
        else { web_design_edit(app,i,-1,a,now); }
        if click && app.web_tabs[i].design.editing && k==d.latest {
            let hovered=kgpui::inside(d.hover,p.x,p.y);
            let depth=if hovered { d.depth } else { 0 };
            if design_lookup(app.web_tabs[i],p,depth) && hovered {
                app.web_tabs[i].design.hover=d.hover;
            }
        }
        return true;
    }
    false
}
