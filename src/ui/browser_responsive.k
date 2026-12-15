namespace kwrok;
import kgpui;
import kgpui.macos;
import std;
import math;

let WEB_RP_DEVICE:i64=94300000;
let WEB_RP_ROTATE:i64=94300001;
let WEB_RP_ZOOM:i64=94300002;
let WEB_RP_XRAY:i64=94300003;
let WEB_RP_RULERS:i64=94300004;
let WEB_RP_WIDTH:i64=94300005;
let WEB_RP_HEIGHT:i64=94300006;
let WEB_RP_APPLY:i64=94300007;
let WEB_RP_CANCEL:i64=94300008;
let WEB_RP_MORE:i64=94300009;
let WEB_RP_AUTO:i64=94300010;
let WEB_RP_PHONE:i64=94300011;
let WEB_RP_TABLET:i64=94300012;
let WEB_RP_DESKTOP:i64=94300013;
let WEB_RP_FIT:i64=94300020;
let WEB_RP_END:i64=94300100;
let WEB_RP_BAR:i64=75200000;
let WEB_RP_NODE:i64=75200100;

// Values are CSS pixels. A zero width follows the available pane. Zoom is
// the requested preview scale in percent, with 0 meaning fit automatically.
struct WebResponsive {
    active:bool=false,
    xray:bool=false,
    rulers:bool=false,
    width:i64=0,
    height:i64=0,
    zoom:i64=0,
    menu:i64=0,
    room_w:f32=0,
    room_h:f32=0,
}
struct WebResponsiveLayout {
    x:f32=0, y:f32=0, w:f32=0, h:f32=0,
    scale:f32=1, width:i64=0, height:i64=0,
}

fn web_responsive_layout(page:WebTab,width:f32,height:f32) -> WebResponsiveLayout {
    let r=page.responsive;
    if width<=0 || height<=0 { return WebResponsiveLayout {..}; }
    if !r.active { return WebResponsiveLayout {0,0,width,height,1,round(width) as i64,round(height) as i64}; }
    let inset:f32=if r.rulers { 24.0 } else { 0.0 };
    let avail_w=max(1.0,width-inset);
    let avail_h=max(1.0,height-inset);
    let requested:f32=if r.zoom>0 { r.zoom/100.0 } else { 1.0 };
    if r.width<=0 || r.height<=0 {
        return WebResponsiveLayout {inset,inset,avail_w,avail_h,requested,
            max(1,round(avail_w/requested) as i64),max(1,round(avail_h/requested) as i64)};
    }
    let scale:f32=min(requested,min(avail_w/r.width,avail_h/r.height));
    let w:f32=r.width*scale;
    let h:f32=r.height*scale;
    WebResponsiveLayout {inset+(avail_w-w)/2.0,inset+(avail_h-h)/2.0,w,h,scale,r.width,r.height}
}

fn web_responsive_field(id:i64) -> bool { id==ED_WEB_WIDTH || id==ED_WEB_HEIGHT }

// Editor storage is shared by the visible tab only. A stale commit after
// navigation or tab replacement must never change the next tab's viewport.
var web_rp_owner:i64= -1;
var web_rp_field:i64=0;
var web_rp_initial:i64=0;
fn web_responsive_prepare(app:AppState&,i:i64,width:f32,height:f32) {
    if i<0 || i>=app.web_tabs.len || !app.web_tabs[i].responsive.active { return; }
    app.web_tabs[i].responsive.room_w=width;
    app.web_tabs[i].responsive.room_h=height;
    let page=app.web_tabs[i];
    if web_rp_owner!=page.tab {
        if web_responsive_field(app.active_editor_id) { app.active_editor_id=ED_NONE; }
        web_rp_owner=page.tab;
        web_rp_field=ED_NONE;
    } else if web_rp_field!=app.active_editor_id { web_rp_field=ED_NONE; }
    let layout=web_responsive_layout(page,width,height);
    let w=str(layout.width);
    let h=str(layout.height);
    if web_rp_field!=ED_WEB_WIDTH && !str_eq(ed_web_width.text,w) { editor_set(ED_WEB_WIDTH,w); }
    if web_rp_field!=ED_WEB_HEIGHT && !str_eq(ed_web_height.text,h) { editor_set(ED_WEB_HEIGHT,h); }
}

fn web_rp_number(text:const u8[:]) -> i64 {
    let s=trim_slice(text);
    if s.len==0 || s.len>4 { return 0; }
    for c in s { if !digit_byte(c) { return 0; } }
    let n=parse_i64_prefix(s);
    if n>=100 && n<=4096 { n } else { 0 }
}

fn web_rp_size(page:WebTab&,w:i64,h:i64) {
    page.responsive.width=w;
    page.responsive.height=h;
    page.viewport_preset=w;
    page.responsive.zoom=0;
    page.responsive.menu=0;
}
fn web_rp_commit(app:AppState&,i:i64) -> bool {
    if i<0 || i>=app.web_tabs.len || web_rp_owner!=app.web_tabs[i].tab ||
       app.web_tabs[i].owner!=app.active_worktree_id || !app.web_tabs[i].responsive.active ||
       web_rp_field!=app.active_editor_id { return false; }
    let r=app.web_tabs[i].responsive;
    let frame=web_responsive_layout(app.web_tabs[i],r.room_w,r.room_h);
    let wide=web_rp_field==ED_WEB_WIDTH;
    if !web_responsive_field(web_rp_field) || (wide && ed_web_width.composing) || (!wide && ed_web_height.composing) { return false; }
    let value=if wide { web_rp_number(ed_web_width.text) } else { web_rp_number(ed_web_height.text) };
    if value==0 { return false; }
    if value!=web_rp_initial {
        web_rp_size(app.web_tabs[i],if wide { value } else { max(1,frame.width) },if wide { max(1,frame.height) } else { value });
        app.web_dirty=true;
    }
    true
}
fn web_rp_release(app:AppState&) {
    if web_responsive_field(app.active_editor_id) { app.active_editor_id=ED_NONE; }
    if web_responsive_field(app.text_drag.id) { app.text_drag.id=ED_NONE; }
    web_rp_field=ED_NONE;
    web_rp_owner= -1;
}
fn web_responsive_park(app:AppState&) {
    if web_responsive_field(app.active_editor_id) {
        let _=web_rp_commit(app,web_index(app,web_rp_owner));
    }
    web_rp_release(app);
}

// A document-local style sheet changes painting only. No DOM content,
// browser credentials or network requests are involved.
fn web_responsive_xray(page:WebTab) {
    if page.view==0 || !macos::load_appkit() { return; }
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    let enabled=page.responsive.active && page.responsive.xray;
    let js=str("(()=>{const k=Symbol.for('kwork.viewport.outline');",
        "const old=document[k];if(old){if(old instanceof CSSStyleSheet)document.adoptedStyleSheets=document.adoptedStyleSheets.filter(s=>s!==old);else old.remove();delete document[k];}",
        if enabled { "const css='body,body *{outline:1px solid rgba(38,145,255,.78)!important;outline-offset:-1px!important}';try{const s=new CSSStyleSheet();s.replaceSync(css);document.adoptedStyleSheets=[...document.adoptedStyleSheets,s];document[k]=s;}catch(e){const s=document.createElement('style');s.textContent=css;(document.head||document.documentElement).append(s);document[k]=s;}" } else { "" },
        "})()");
    let _=macos::pair(page.view,"evaluateJavaScript:completionHandler:",macos::string(js),0);
}

fn web_responsive_toggle(app:AppState&,i:i64) {
    if i<0 || i>=app.web_tabs.len || app.web_tabs[i].design.active { return; }
    web_park(app);
    app.web_tabs[i].more=false;
    app.web_tabs[i].responsive.menu=0;
    app.web_tabs[i].responsive.active=!app.web_tabs[i].responsive.active;
    if app.web_tabs[i].responsive.active {
        let w=app.web_tabs[i].viewport_preset;
        if w>0 && w!=app.web_tabs[i].responsive.width {
            web_rp_size(app.web_tabs[i],w,if w==390 { 844 } else if w==768 { 1024 } else { 800 });
        }
        app.web_tabs[i].viewport_preset=app.web_tabs[i].responsive.width;
    } else {
        app.web_tabs[i].viewport_preset=0;
        if app.web_tabs[i].responsive.xray {
            app.web_tabs[i].responsive.xray=false;
            if app.web_enabled { web_responsive_xray(app.web_tabs[i]); }
        }
    }
    app.web_dirty=true;
}

fn web_rp_zoom_value(action:i64) -> i64 {
    let values=[0,5,10,15,20,25,33,50,67,75,90,100,125,150,200];
    let index=action-WEB_RP_FIT;
    if index>=0 && index<values.len { values[index] } else { -1 }
}
fn web_rp_max_zoom(r:WebResponsive) -> i64 {
    if r.width==0 || r.height==0 { return 200; }
    let margin:f32=if r.rulers { 24.0 } else { 0.0 };
    max(1,floor(100.0*min((r.room_w-margin)/r.width,(r.room_h-margin)/r.height)) as i64)
}
fn web_rp_focus(app:AppState&,i:i64,id:i64) {
    if i<0 || i>=app.web_tabs.len || !web_responsive_field(id) || !app.web_tabs[i].responsive.active ||
       app.web_tabs[i].design.active || app.web_tabs[i].owner!=app.active_worktree_id { return; }
    if web_rp_field==id && app.active_editor_id==id && web_rp_owner==app.web_tabs[i].tab { return; }
    web_park(app);
    let r=app.web_tabs[i].responsive;
    app.web_tabs[i].responsive.menu=0;
    web_responsive_prepare(app,i,r.room_w,r.room_h);
    web_rp_field=id;
    app.active_editor_id=id;
    app.pty_focused=false;
    if id==ED_WEB_WIDTH {
        web_rp_initial=web_rp_number(ed_web_width.text);
        let _=ed_web_width.select_range(0,max(0,ed_web_width.boundaries.len-1));
    } else {
        web_rp_initial=web_rp_number(ed_web_height.text);
        let _=ed_web_height.select_range(0,max(0,ed_web_height.boundaries.len-1));
    }
}

fn web_responsive_action(app:AppState&,act:i64,now:i64) -> bool {
    if act<WEB_RP_DEVICE || act>=WEB_RP_END || app.create_modal_open || app.palette_open ||
       app.github_login_open || app.file_view.open || app.floating_terminal_open { return false; }
    let i=current_web(app);
    if i<0 || app.web_tabs[i].owner!=app.active_worktree_id || !app.web_tabs[i].responsive.active ||
       app.web_tabs[i].design.active { return false; }
    if act==WEB_RP_WIDTH || act==WEB_RP_HEIGHT {
        web_rp_focus(app,i,if act==WEB_RP_WIDTH { ED_WEB_WIDTH } else { ED_WEB_HEIGHT });
        return true;
    }
    if act==WEB_RP_CANCEL {
        web_rp_release(app);
        app.web_tabs[i].responsive.menu=0;
        return true;
    }
    if act==WEB_RP_APPLY {
        if !web_responsive_field(app.active_editor_id) || web_rp_owner!=app.web_tabs[i].tab { return false; }
        if !web_rp_commit(app,i) {
            show_toast(app,tr(app.zh_locale,"请输入 100 到 4096 之间的整数","Enter a whole number between 100 and 4096"),true,now);
        } else { web_rp_release(app); }
        return true;
    }
    let zoom=web_rp_zoom_value(act);
    if act>WEB_RP_MORE && (act<WEB_RP_AUTO || act>WEB_RP_DESKTOP) && zoom<0 { return false; }
    web_park(app);
    let page=app.web_tabs[i];
    let r=page.responsive;
    app.web_tabs[i].responsive.menu=0;
    if act==WEB_RP_DEVICE || act==WEB_RP_ZOOM || act==WEB_RP_MORE {
        if r.menu!=act { app.web_tabs[i].responsive.menu=act; }
    } else if act>=WEB_RP_AUTO && act<=WEB_RP_DESKTOP {
        let widths=[0,390,768,1280];
        let heights=[0,844,1024,800];
        web_rp_size(app.web_tabs[i],widths[act-WEB_RP_AUTO],heights[act-WEB_RP_AUTO]);
    } else if act==WEB_RP_ROTATE {
        let box=web_responsive_layout(page,r.room_w,r.room_h);
        if box.width<=0 || box.height<=0 { return false; }
        web_rp_size(app.web_tabs[i],box.height,box.width);
    } else if act==WEB_RP_RULERS {
        app.web_tabs[i].responsive.rulers=!r.rulers;
    } else if act==WEB_RP_XRAY {
        if !app.web_enabled || page.view==0 || page.failed || page.url.len==0 {
            show_toast(app,tr(app.zh_locale,"请先打开网页","Open a page first"),true,now);
            return true;
        }
        app.web_tabs[i].responsive.xray=!r.xray;
        web_responsive_xray(app.web_tabs[i]);
    } else if zoom>=0 {
        app.web_tabs[i].responsive.zoom=zoom;
    } else { return false; }
    app.web_dirty=true;
    true
}

fn web_rp_id(action:i64) -> i64 { WEB_RP_NODE+action-WEB_RP_DEVICE }
fn web_rp_choice(ui:kgpui::Elements&,parent:i64,th:Theme,action:i64,label:const u8[:],name:const u8[:],active:bool,w:f32,arrow:bool) {
    let _=ui.container(parent,kgpui::div(web_rp_id(action)).flex_row().items_center().justify_center().w(w).h(24).gap(3)
        .rounded(6).flex_shrink_0().overflow_hidden().bg(if active { th.bg_active } else { rgba(0,0,0,0) })
        .hover(th.bg_hover).pressed(th.bg_active).accessible(kgpui::Role.Button).on_click(action),name) { u,btn =>
        let _=el_nowrap(u,btn,label,12,if active { th.ink_primary } else { th.ink_secondary },450);
        if arrow { let _=el_icon(u,btn,ICON_CHEVRON_DOWN,12,th.ink_muted); }
    };
}
fn web_rp_field_box(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,id:i64) {
    let focused=app.active_editor_id==id;
    let wide=id==ED_WEB_WIDTH;
    let node=9200+id;
    let value=if wide { ed_web_width.text[..] } else { ed_web_height.text[..] };
    let invalid=focused && web_rp_number(value)==0;
    var e=kgpui::div(node).flex_row().items_center().justify_center().h(20).w(if wide { 36 } else { 37 }).flex_shrink_0()
        .rounded(4).overflow_hidden().bg(if th.dark { c_rgb(0x2b2b2b) } else { th.bg_surface })
        .border_1().border_color(if invalid { th.danger } else if focused { th.focus_ring } else { th.border_subtle })
        .accessible(kgpui::Role.TextField).track_focus().on_click(if wide { WEB_RP_WIDTH } else { WEB_RP_HEIGHT });
    e.cursor=kgpui::CursorStyle.IBeam;
    let index=ui.child(parent,e,"",editor_ax_name(id));
    if index>=0 { let _=ui.aria_value(index,value); }
    paint_reg_editor(node,id,12,16,th.ink_primary,th.ink_muted,"",focused);
}
fn web_rp_devices(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,r:WebResponsive,width:f32) {
    let zh=app.zh_locale;
    let tight=width<375;
    let labels=[if tight { tr(zh,"适应","Auto") } else { tr(zh,"自适应","Responsive") },
        tr(zh,"手机","Phone"),tr(zh,"平板","Tablet"),if tight { tr(zh,"桌面","PC") } else { tr(zh,"桌面","Desktop") }];
    let names=["Responsive viewport","Phone 390 × 844","Tablet 768 × 1024","Desktop 1280 × 800"];
    let widths=[0,390,768,1280];
    let heights=[0,844,1024,800];
    let w:f32=min(88.0,max(39.0,(width-(if width<365 { 44.0 } else { 60.0 }))/4.0));
    for j in 4 {
        let active=(r.width==widths[j] && r.height==heights[j]) || (r.height==widths[j] && r.width==heights[j]);
        web_rp_choice(ui,parent,th,WEB_RP_AUTO+j,labels[j],names[j],active,w,false);
    }
}

fn web_rp_zooms(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,r:WebResponsive,width:f32) {
    let ceiling=web_rp_max_zoom(r);
    let max_choices=if width<290 { 3 } else if width<390 { 4 } else { 6 };
    let w:f32=min(56.0,max(39.0,(width-(if width<365 { 50.0 } else { 68.0 }))/(max_choices+1)));
    web_rp_choice(ui,parent,th,WEB_RP_FIT,tr(app.zh_locale,"适应","Fit"),"Fit viewport",r.zoom==0,w,false);
    var count:i64=0;
    for j in 0..14 {
        let act=WEB_RP_FIT+14-j;
        let z=web_rp_zoom_value(act);
        if z>ceiling || count>=max_choices { continue; }
        if max_choices<=4 && ceiling>=125 && (z>150 || z==125 || (max_choices==3 && z==75)) { continue; }
        if ceiling>=100 && (z==90 || z==67 || z==33) { continue; }
        web_rp_choice(ui,parent,th,act,str(z,"%"),str("Viewport zoom ",z,"%"),z==r.zoom,w,false);
        count++;
    }
}

fn web_rp_tools(ui:kgpui::Elements&,parent:i64,th:Theme,r:WebResponsive) {
    let _=el_icon_btn(ui,parent,ICON_CROSSHAIR,th,WEB_RP_XRAY,r.xray,28,16,"Toggle X-ray mode",web_rp_id(WEB_RP_XRAY));
    let _=el_icon_btn(ui,parent,ICON_SLIDERS,th,WEB_RP_RULERS,r.rulers,28,16,"Toggle rulers",web_rp_id(WEB_RP_RULERS));
}

fn web_responsive_bar(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,page:WebTab,g:i64,width:f32) {
    let r=page.responsive;
    if !r.active { return; }
    let tight=width<365;
    let narrow=width<287;
    let zh=app.zh_locale;
    let _=ui.container(parent,kgpui::div(WEB_RP_BAR).flex_row().items_center().w_full().h(44)
        .px(if tight { 4 } else { 12 }).gap(if tight || r.menu!=0 { 2 } else { 6 }).flex_shrink_0()
        .overflow_hidden().border_b_1().border_color(th.border_subtle).bg(th.bg_canvas)) { u,bar =>
        if r.menu!=0 {
            let _=el_icon_btn(u,bar,ICON_ARROW_LEFT,th,WEB_RP_CANCEL,false,26,14,"Back to viewport controls",web_rp_id(WEB_RP_CANCEL));
            if r.menu==WEB_RP_DEVICE { web_rp_devices(u,bar,app,th,r,width); }
            if r.menu==WEB_RP_ZOOM { web_rp_zooms(u,bar,app,th,r,width); }
            if r.menu==WEB_RP_MORE {
                web_rp_choice(u,bar,th,WEB_RP_ZOOM,tr(zh,"缩放","Zoom"),"Viewport zoom",false,60,true);
                web_rp_tools(u,bar,th,r);
            }
        } else {
            if tight {
                let _=el_icon_btn(u,bar,ICON_MOBILE,th,WEB_RP_DEVICE,false,26,15,"Device",web_rp_id(WEB_RP_DEVICE));
            } else {
                web_rp_choice(u,bar,th,WEB_RP_DEVICE,tr(zh,"设备","Device"),"Device",false,68,true);
            }
            web_rp_field_box(u,bar,app,th,ED_WEB_WIDTH);
            let _=el_nowrap(u,bar,"×",12,th.ink_muted);
            web_rp_field_box(u,bar,app,th,ED_WEB_HEIGHT);
            let _=el_icon_btn(u,bar,ICON_REFRESH,th,WEB_RP_ROTATE,false,28,16,"Rotate viewport",web_rp_id(WEB_RP_ROTATE));
            if !narrow {
                let box=web_responsive_layout(page,r.room_w,r.room_h);
                let label=if r.zoom==0 { str(tr(zh,"适应","Fit")) } else { str(round(box.scale*100.0) as i64,"%") };
                web_rp_choice(u,bar,th,WEB_RP_ZOOM,label,"Viewport zoom",false,54,true);
            }
            let _=u.child(bar,kgpui::div(uid()).min_w(0).flex_1());
            if narrow {
                let _=el_icon_btn(u,bar,ICON_MORE_H,th,WEB_RP_MORE,false,26,15,"More viewport controls",web_rp_id(WEB_RP_MORE));
            } else { web_rp_tools(u,bar,th,r); }
        }
    };
}

fn web_responsive_rulers(ui:kgpui::Elements&,parent:i64,th:Theme,page:WebTab,layout:WebResponsiveLayout) {
    if !page.responsive.active || !page.responsive.rulers || layout.w<=0 || layout.h<=0 || layout.scale<=0 { return; }
    let step=if layout.scale>=0.8 { 20 } else if layout.scale>=0.35 { 50 } else if layout.scale>=0.14 { 100 } else { 250 };
    let x=layout.x;
    let y=layout.y;
    let _=ui.child(parent,kgpui::div(uid()).absolute().left(x).top(y-1).w(layout.w).h(1).bg(th.border));
    let _=ui.child(parent,kgpui::div(uid()).absolute().left(x-1).top(y).h(layout.h).w(1).bg(th.border));
    for axis in 2 {
        let limit=if axis==0 { layout.width } else { layout.height };
        for tick in 0..min(256,limit/step+1) {
            let v=tick*step;
            let offset=round(v*layout.scale);
            let major=tick%5==0;
            let len:f32=if major { 7 } else { 4 };
            if axis==0 {
                let _=ui.child(parent,kgpui::div(uid()).absolute().left(x+offset).top(y-len).w(1).h(len).bg(th.ink_faint));
                if major && offset+12<layout.w {
                    let _=ui.child(parent,kgpui::div(uid()).absolute().left(x+offset-8).top(y-20).text_size(9).text_color(th.ink_muted).whitespace_nowrap(),str(v));
                }
            } else {
                let _=ui.child(parent,kgpui::div(uid()).absolute().left(x-len).top(y+offset).w(len).h(1).bg(th.ink_faint));
                if major && tick>0 && offset+6<layout.h {
                    let _=ui.child(parent,kgpui::div(uid()).absolute().left(x-23).top(y+offset-12).text_size(8).text_color(th.ink_muted).whitespace_nowrap(),str(v));
                }
            }
        }
    }
}
