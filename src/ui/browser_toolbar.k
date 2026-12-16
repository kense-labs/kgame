namespace kgame;
import kgpui;
import gfx;
import std;
import math;

let WEB_MORE_PANEL:i64=75300000;
let WEB_MORE_BTN:i64=75300001;
let WEB_MORE_ROW:i64=75300100;
let ID_DIV_WEB_CONSOLE:i64=75300200;
let WEB_TOOLBAR:i64=75300201;
let WEB_HOST_LABEL:i64=75300202;
let WEB_PATH_LABEL:i64=75300203;
let WEB_ANNOTATE_BTN:i64=75300204;
let WEB_RESPONSIVE_BTN:i64=75300205;
let WEB_CONSOLE_BTN:i64=75300206;

fn web_console_width(width:f32,wanted:f32) -> f32 {
    clamp(if wanted>0 { wanted } else { 500.0 },250.0,max(250.0,width-221))
}

// This is presentation only. Editing, copying and navigation keep the URL.
fn web_address_parts(url:const u8[:]) -> const u8[:],const u8[:] {
    if !web_http(url) { return url,""; }
    let start=if str_starts_with(url,"https://") { 8 } else { 7 };
    var end=start;
    while end<url.len && url[end]!='/' && url[end]!='?' && url[end]!='#' {
        if url[end]=='@' { return "",""; }
        end++;
    }
    return url[start..end],url[end..];
}

fn web_read_address(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,page:WebTab,g:i64,width:f32) {
    let _=ui.container(parent,kgpui::div(uid()).flex_row().items_center().h(32).flex_1().min_w(0).px(8)
        .overflow_hidden().rounded(8).hover(th.bg_hover).pressed(th.bg_active).on_click(web_button(g,WEB_ADDRESS)),"Edit address") { v,row =>
        if page.url.len==0 {
            let _=el_label_grow(v,row,tr(app.zh_locale,"搜索或输入 URL","Search or enter URL"),14,th.ink_faint);
        } else {
            let host,path=web_address_parts(app.txt(page.url));
            let _=v.child(row,kgpui::div(WEB_HOST_LABEL).min_w(0).text_left().text_size(14).line_height(20)
                .text_color(if th.dark { c_rgb(0xd4d4d4) } else { th.ink_primary }).truncate(),host);
            let _=v.child(row,kgpui::div(WEB_PATH_LABEL).ml(-2).flex_1().min_w(0).text_left().text_size(14).line_height(20)
                .text_color(if th.dark { c_rgb(0x606060) } else { th.ink_muted }).truncate(),path);
            if page.zoom!=100 && !page.responsive.active && width>=450 {
                let _=el_nowrap(v,row,str(page.zoom,"%"),FS_XS,th.ink_muted);
            }
        }
    };
}

fn web_toolbar_end(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,page:WebTab,g:i64,width:f32) {
    if page.url.len>0 {
        let wide=width>=510;
        let enabled=web_can_annotate(page);
        let ink=if !enabled { th.ink_faint } else if th.dark { c_rgb(0xb8b8b8) } else { th.ink_secondary };
        let w:f32=if !wide { 28 } else if app.zh_locale { 62 } else { 94 };
        let btn=kgpui::div(WEB_ANNOTATE_BTN).ml(-1).flex_row().items_center().justify_center().gap(4).w(w).h(24)
            .rounded(6).hover(th.bg_hover).pressed(th.bg_active).flex_shrink_0();
        let _=ui.container(parent,el_maybe_click(btn,if enabled { web_button(g,WEB_DESIGN) } else { 0 }),"Design Mode") { u,b =>
            let _=el_icon(u,b,ICON_WEB_ANNOTATE,16,ink);
            if wide { let _=el_nowrap(u,b,tr(app.zh_locale,"批注","Annotate"),14,ink,500); }
        };
        if width>=360 {
            let _=ui.child(parent,kgpui::div(uid()).w(1).h(28).ml(2.5).mr(1.5).bg(th.border_subtle).flex_shrink_0());
            let _=el_icon_btn(ui,parent,ICON_MOBILE,th,web_button(g,WEB_RESPONSIVE),page.responsive.active,28,14.5,"Responsive design mode",WEB_RESPONSIVE_BTN);
            let _=el_icon_btn(ui,parent,ICON_WEB_CONSOLE,th,web_button(g,WEB_CONSOLE),page.console_open,28,15,
                if page.console_open { "Hide console" } else { "Show console" },WEB_CONSOLE_BTN);
        }
    }
    let _=el_icon_btn(ui,parent,ICON_MORE_H,th,web_button(g,WEB_MORE),page.more,28,14,"Browser options",WEB_MORE_BTN);
}

fn web_more_open(app:AppState&) -> bool {
    let i=current_web(app);
    i>=0 && app.web_tabs[i].more
}
fn web_more_close(page:WebTab&) {
    page.more=false;
    page.clear_choice=0;
    page.more_index= -1;
    page.more_motion=MenuMotion {..};
}
fn web_more_tick(app:AppState&,now:i64) -> bool {
    let i=current_web(app);
    if i<0 || !app.web_tabs[i].more { return false; }
    let old=app.web_tabs[i].more_motion.value;
    let moving=menu_step(app.web_tabs[i].more_motion,true,now,app.reduced_motion);
    moving || old!=app.web_tabs[i].more_motion.value
}

fn web_more_action(app:AppState&,i:i64,cmd:i64,now:i64) -> bool {
    let page=app.web_tabs[i];
    if !page.more || page.owner!=app.active_worktree_id { return false; }
    if cmd==WEB_CANCEL_CLEAR { web_more_close(app.web_tabs[i]); return true; }
    if cmd==WEB_CONFIRM {
        if page.clear_choice<WEB_CLEAR_HISTORY || page.clear_choice>WEB_CLEAR_CACHE { return false; }
        web_more_close(app.web_tabs[i]);
        return web_option_action(app,i,page.clear_choice,now);
    }
    if page.clear_choice!=0 { return false; }
    if cmd==WEB_REFRESH_PORTS {
        if page.url.len!=0 { return false; }
        web_more_close(app.web_tabs[i]);
        return web_refresh_ports(app,now);
    }
    if cmd>=WEB_CLEAR_HISTORY && cmd<=WEB_CLEAR_CACHE {
        app.web_tabs[i].clear_choice=cmd;
        app.web_tabs[i].more_index=0;
        return true;
    }
    web_more_close(app.web_tabs[i]);
    web_option_action(app,i,cmd,now)
}

fn web_menu_label(zh:bool,cmd:i64) -> const u8[:] {
    if cmd==WEB_REFRESH_PORTS { return tr(zh,"刷新本地端口","Refresh local ports"); }
    if cmd==WEB_COPY_URL { return tr(zh,"复制 URL","Copy URL"); }
    if cmd==WEB_CAPTURE { return tr(zh,"截取屏幕截图","Take screenshot"); }
    if cmd==WEB_HARD { return tr(zh,"强制重新加载","Hard reload"); }
    if cmd==WEB_CLEAR_HISTORY { return tr(zh,"清除浏览历史记录","Clear browsing history"); }
    if cmd==WEB_CLEAR_COOKIES { return tr(zh,"清除 Cookie","Clear cookies"); }
    if cmd==WEB_CLEAR_CACHE { return tr(zh,"清除缓存","Clear cache"); }
    if cmd==WEB_CONFIRM { return tr(zh,"确认清除","Confirm clear"); }
    if cmd==WEB_CANCEL_CLEAR { return tr(zh,"取消","Cancel"); }
    if cmd==WEB_RESPONSIVE { return tr(zh,"响应式设计模式","Responsive design mode"); }
    if cmd==WEB_CONSOLE { return tr(zh,"控制台","Console"); }
    if cmd==WEB_ZOOM_IN { return tr(zh,"放大","Zoom in"); }
    if cmd==WEB_ZOOM_OUT { return tr(zh,"缩小","Zoom out"); }
    tr(zh,"重置缩放","Reset zoom")
}

fn web_menu_rows(page:WebTab,compact:bool) -> i64[>..] {
    var rows:i64[>..]=[];
    if page.clear_choice!=0 { rows.push(WEB_CANCEL_CLEAR); rows.push(WEB_CONFIRM); return rows; }
    if page.url.len>0 {
        if compact { rows.push(WEB_RESPONSIVE); rows.push(WEB_CONSOLE); }
        rows.push(WEB_COPY_URL); rows.push(WEB_CAPTURE); rows.push(WEB_HARD);
    } else {
        rows.push(WEB_ZOOM_IN); rows.push(WEB_RESET); rows.push(WEB_ZOOM_OUT);
        rows.push(WEB_REFRESH_PORTS);
    }
    rows.push(WEB_CLEAR_HISTORY); rows.push(WEB_CLEAR_COOKIES); rows.push(WEB_CLEAR_CACHE);
    rows
}

fn web_more_events(app:AppState&,tree:kgpui::Tree&,events:const gfx::Event[:],now:i64) -> bool {
    let i=current_web(app);
    if i<0 || !app.web_tabs[i].more { return false; }
    let page=app.web_tabs[i];
    let rows=web_menu_rows(page,element_rect(tree,APPS_PANEL_NODE).w<360);
    var pos=page.more_index;
    for e in events {
        if e.kind==gfx::EVENT_FOCUS_LOST || (e.kind==gfx::EVENT_KEY && e.down && e.scancode==gfx::scancode("Escape")) {
            web_more_close(app.web_tabs[i]); return true;
        }
        if e.kind==gfx::EVENT_MOUSE_MOTION {
            pos= -1;
            for j in rows.len { if hit_element_bounds(tree,WEB_MORE_ROW+j,e.x,e.y) { pos=j; break; } }
        }
        if e.kind!=gfx::EVENT_KEY || !e.down { continue; }
        if e.scancode==gfx::scancode("Up") { pos=if pos<=0 { rows.len-1 } else { pos-1 }; }
        if e.scancode==gfx::scancode("Down") { pos=(pos+1)%rows.len; }
        if !e.repeat && pos>=0 && pos<rows.len && (e.scancode==gfx::scancode("Return") || e.scancode==gfx::scancode("KP Enter")) {
            return web_action(app,web_button(app.focused_group,rows[pos]),now);
        }
    }
    app.web_tabs[i].more_index=pos;
    pos!=page.more_index
}

fn web_options_menu(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,eff:EffectiveLayout) {
    let i=current_web(app);
    if i<0 || !app.web_tabs[i].more { return; }
    let page=app.web_tabs[i];
    let zh=app.zh_locale;
    let rows=web_menu_rows(page,eff.right_w<360);
    var backdrop=kgpui::div(uid()).absolute().top(0).left(0).size_full().on_click(ACT_CLOSE_POPOVERS,false);
    backdrop.cursor=kgpui::CursorStyle.Arrow;
    let _=ui.child(parent,backdrop);
    let p=if app.reduced_motion { 1.0 } else { max(0.01,page.more_motion.value) };
    let h:f32=if page.clear_choice!=0 { 136.0 } else { 12.0+32*rows.len+(if page.url.len>0 { 26.0 } else { 13.0 }) };
    let top=max(4.0,min(app.viewport_h-h-6,apps_header_height(eff.right_w,apps_tab_count(app))+47));
    let card=kgpui::div(WEB_MORE_PANEL).absolute().right(12).top(top).w(220).h(min(h,app.viewport_h-top-4))
        .flex_col().p(5).rounded(14).bg(th.popover).border_1().border_color(if th.dark { c_rgb(0x393939) } else { th.border })
        .opacity(p).centered_scale(0.98+0.02*p).overflow_hidden().track_scroll().track_pointer().accessible(kgpui::Role.Menu);
    let _=ui.container(parent,card,"Browser options menu") { u,box =>
        picker_shadow(u,box,th);
        if page.clear_choice!=0 {
            let _=u.child(box,kgpui::div(uid()).h(60).w_full().p(8).text_size(13).line_height(18).text_left()
                .text_color(th.ink_primary).whitespace_normal(),str(web_menu_label(zh,page.clear_choice),tr(zh,"？仅影响当前工作树。","? Only affects this worktree.")));
        }
        for j in rows.len {
            let cmd=rows[j];
            if cmd==WEB_CAPTURE || cmd==WEB_CLEAR_HISTORY {
                let _=u.child(box,kgpui::div(uid()).h(1).mx(8).my(6).bg(th.border_subtle).flex_shrink_0());
            }
            let label=web_menu_label(zh,cmd);
            let row=kgpui::div(WEB_MORE_ROW+j).flex_row().items_center().h(32).px(8).w_full().rounded(8).flex_shrink_0()
                .bg(if page.more_index==j { th.bg_active } else { rgba(0,0,0,0) }).pressed(th.bg_active)
                .accessible(kgpui::Role.MenuItem).on_click(web_button(app.focused_group,cmd));
            let _=u.container(box,row,web_menu_label(false,cmd)) { v,b =>
                let _=el_label_grow(v,b,label,14,if cmd==WEB_CONFIRM { th.danger } else { th.ink_primary });
                if cmd==WEB_RESET { let _=el_nowrap(v,b,str(page.zoom,"%"),13,th.ink_muted); }
            };
        }
    };
}
