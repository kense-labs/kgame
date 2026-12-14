namespace kwrok;
import kgpui;
import std;
import src.ui.tasks;

fn build_page_header(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, eff: EffectiveLayout,
                     title: const u8[:], subtitle: const u8[:]) {
    let pl_inset: f32 = if eff.traffic_in_center { 80.0 } else { 14.0 };
    let _ = ui.container(parent, kgpui::div(if eff.traffic_in_center { ID_TITLE_DRAG } else { uid() })
        .flex_row().items_center().justify_between().w_full().h(TABBAR_H).pl(pl_inset).pr(12).gap(8).flex_shrink_0().overflow_hidden()
        .bg(th.bg_background).border_b_1().border_color(th.strip_border)) { u, hdr =>
        let _ = u.container(hdr, kgpui::div(uid()).flex_row().items_center().gap(8).flex_1().min_w(0)) { u2, l =>
            if eff.left_w < 4.0 && (app.top_view!=TopView.Tasks || app.viewport_w>=720) {
                let _ = el_icon_btn(u2, l, ICON_SIDEBAR_LEFT, th, ACT_TOGGLE_SIDEBAR, false, 24, 15, "Toggle Left Sidebar");
            }
            let _ = el_icon_btn(u2, l, ICON_CLOSE, th, ACT_NAV_WORKSPACE, false, 24, 12, "Close Page");
            let _ = el_nowrap(u2, l, title, FS_BODY, th.ink_primary, 600);
            if !eff.compact && subtitle.len > 0 {
                let _ = el_label_grow(u2, l, subtitle, FS_SMALL, th.ink_faint, 400);
            }
        };
        if app.top_view==TopView.Tasks && eff.center_w<400 {
            let _=el_icon_btn(u,hdr,ICON_KWROK,th,ACT_NAV_WORKSPACE,false,26,15,"Back to Workbench");
        } else {
            let _ = el_pill_btn(u, hdr, tr(app.zh_locale, "返回工作台", "Back to Workbench"), ICON_KWROK, th, ACT_NAV_WORKSPACE, false, false, 24, "Back to Workbench");
        }
    };
}

// Grok Build settings: 13/18 body, 12/16 section captions, 12px insets
// on both the setting row and its hairline. Match the container breakpoint,
// not the window width, when moving a control below its description.
fn settings_card(th:Theme) -> kgpui::Element {
    kgpui::div(uid()).flex_col().w_full().min_w(0).flex_shrink_0().rounded(16).overflow_hidden()
        .bg(th.bg_surface).border_1().border_color(th.border_subtle)
}

fn settings_divider(ui:kgpui::Elements&,parent:i64,th:Theme) {
    let _=ui.container(parent,kgpui::div(uid()).px(12).w_full().flex_shrink_0()) { u,inset =>
        let _=u.child(inset,kgpui::div(uid()).w_full().h(1).bg(th.border_subtle));
    };
}

fn settings_caption(ui:kgpui::Elements&,parent:i64,title:const u8[:],th:Theme) {
    let _=ui.child(parent,kgpui::div(uid()).w_full().pl(8).pr(4).text_left().text_size(12).line_height(16)
        .font_weight(400).text_color(th.ink_secondary).accessible(kgpui::Role.Heading).aria_level(2),title);
}

fn setting_text(ui:kgpui::Elements&,parent:i64,title:const u8[:],description:const u8[:],th:Theme,compact:bool=false) {
    var el=kgpui::div(uid()).flex_col().min_w(0).gap(1);
    el=if compact { el.w_full() } else { el.flex_1() };
    let _=ui.container(parent,el) { u,body =>
        let _=u.child(body,kgpui::div(uid()).w_full().text_size(13).line_height(18).text_color(th.ink_primary)
            .font_weight(400).text_left().whitespace_normal(),title);
        if description.len>0 {
            let _=u.child(body,kgpui::div(uid()).w_full().text_size(13).line_height(18).text_color(th.ink_muted)
                .font_weight(400).text_left().whitespace_normal(),description);
        }
    };
}

fn setting_row(id:i64, th:Theme, compact:bool=false) -> kgpui::Element {
    var el=kgpui::div(id).w_full().min_w(0).p(12).flex_shrink_0();
    if settings_location.target==id { el=el.bg(th.codex_accent_soft); }
    if compact { el.flex_col().gap(12) } else { el.flex_row().items_center().gap(20) }
}

fn settings_switches(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,page:i64) {
    let _=ui.container(parent,settings_card(th)) { u,card =>
        var first=true;
        for i in settings_rows.len {
            let row=settings_rows[i];
            if settings_target_page(row.id)!=page || (page==SET_CHAT && row.action!=ACT_MOD_SUBMIT) { continue; }
            if !first { settings_divider(u,card,th); }
            first=false;
            let on=setting_enabled(app,row.action);
            let hint=setting_description(row,app.zh_locale,app.submit_with_mod);
            // One semantic switch and one keyboard stop. Labels and whitespace
            // are part of the same hit target as the painted thumb.
            let el=setting_row(row.id,th).hover(th.bg_hover).pressed(th.bg_active)
                .accessible(kgpui::Role.Switch,if on { 1 } else { 0 }).on_click(row.action);
            let _=u.container(card,el,row.ax) { v,item =>
                let _=v.aria_description(item,hint);
                setting_text(v,item,tr(app.zh_locale,row.cn,row.en),hint,th);
                let motion=if row.action==ACT_MOD_SUBMIT { app.chat.submit_motion }
                    else if i<app.motion.preferences.len { app.motion.preferences[i] } else { ToggleMotion {..} };
                let target:f32=if on { 1 } else { 0 };
                let thumb=uid();
                let _=v.child(item,kgpui::div(thumb).w(30).h(18).rounded_full().flex_shrink_0());
                paint_reg_switch(thumb,if motion.ready { motion.thumb } else { target },
                    if motion.ready { motion.track } else { target },th.codex_accent,
                    if th.dark { c_rgba(0xffffff,0.13) } else { c_rgba(0x101010,0.15) });
            };
        }
    };
}

fn voice_segments(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,lang:bool,compact:bool) {
    let count=if lang { 3 } else { 4 };
    let base=if lang { ACT_VOICE_LANG } else { ACT_VOICE_SPEED };
    let selection=if lang { app.chat.language } else { app.chat.speed };
    let labels=[tr(app.zh_locale,"跟随界面","Auto"),tr(app.zh_locale,"中文","Chinese"),tr(app.zh_locale,"英语","English")];
    let ax=["Follow interface language","Chinese","English"];
    var el=kgpui::div(uid()).flex_row().h(28).p(2).rounded(8).bg(th.bg_background).flex_shrink_0().accessible(kgpui::Role.RadioGroup);
    el=if compact { el.w_full() } else { el.w(224) };
    let _=ui.container(parent,el,if lang { "Voice language" } else { "Speech rate" }) { u,strip =>
        for i in count {
            let chosen=i==selection;
            let name=if lang { labels[i] } else { voice_speed_label(i) };
            let _=u.container(strip,kgpui::div(74100000+base+i).flex_row().items_center().justify_center().flex_1().min_w(0).h_full().rounded(6)
                .bg(if chosen { th.bg_tab_active } else { rgba(0,0,0,0) })
                .hover(if chosen { th.bg_tab_active } else { th.bg_hover }).pressed(th.bg_active)
                .accessible(kgpui::Role.RadioButton,if chosen { 1 } else { 0 }).on_click(base+i),
                str(if lang { "Voice language " } else { "Speech rate " },if lang { ax[i] } else { name })) { v,choice =>
                let _=el_nowrap(v,choice,name,12,if chosen { th.ink_primary } else { th.ink_muted },if chosen { 500 } else { 400 });
            };
        }
    };
}
fn voice_options(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,count:i64) {
    let start=app.chat.page*VOICE_PAGE_SIZE;
    let end=min(count,start+VOICE_PAGE_SIZE);
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).p(5).gap(1).rounded(12)
        .bg(th.popover).border_1().border_color(th.border).accessible(kgpui::Role.ListBox),"Installed voices") { u,list =>
        for j in 0..end-start+1 {
            let i=if j==0 { -1 } else { start+j-1 };
            let selected=i==app.chat.voice;
            let name=if j==0 { tr(app.zh_locale,"默认音色","Default voice") } else { voice_label(i) };
            let act=if j==0 { ACT_VOICE_DEFAULT } else { ACT_VOICE_ROW+j-1 };
            let _=u.container(list,kgpui::div(74200000+i+1).flex_row().items_center().w_full().min_w(0).h(30).px(9).gap(8).rounded(7)
                .bg(if selected { th.bg_hover } else { rgba(0,0,0,0) }).hover(th.bg_hover).pressed(th.bg_active)
                .accessible(kgpui::Role.ListBoxOption).aria_selected(selected).on_click(act),str("Voice ",if i<0 { "Default" } else { name })) { v,row =>
                let _=el_label_grow(v,row,name,13,th.ink_primary);
                if selected { let _=el_icon(v,row,ICON_CHECK,14,th.ink_primary); }
            };
        }
        if count>VOICE_PAGE_SIZE {
            let _=u.container(list,kgpui::div(uid()).flex_row().w_full().items_center().gap(6).h(34).px(5)
                .border_t_1().border_color(th.border_subtle)) { v,bar =>
                let _=el_label_grow(v,bar,str(start+1,"–",end," / ",count),12,th.ink_muted);
                let _=el_icon_btn(v,bar,ICON_ARROW_LEFT,th,if start>0 { ACT_VOICE_PAGE_BACK } else { 0 },false,26,14,"Previous voices");
                let _=el_icon_btn(v,bar,ICON_ARROW_RIGHT,th,if end<count { ACT_VOICE_PAGE_NEXT } else { 0 },false,26,14,"Next voices");
            };
        }
    };
}
fn build_chat_preferences(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,compact:bool) {
    let zh=app.zh_locale;
    let count=voice_names(voice_uses_zh(app));
    settings_switches(ui,parent,app,th,SET_CHAT);
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).gap(8)) { u,section =>
        settings_caption(u,section,tr(zh,"语音与听写","Voice & Dictation"),th);
        let _=u.container(section,settings_card(th)) { v,card =>
            for pref in settings_rows {
                if pref.id<SET_CHAT+2 || pref.id>SET_CHAT+4 { continue; }
                if pref.id!=SET_CHAT+2 { settings_divider(v,card,th); }
                let _=v.container(card,setting_row(pref.id,th,compact)) { w,row =>
                    let title=tr(zh,pref.cn,pref.en);
                    if pref.action!=ACT_VOICE_PICKER {
                        setting_text(w,row,title,setting_description(pref,zh,app.submit_with_mod),th,compact);
                        voice_segments(w,row,app,th,pref.action==ACT_VOICE_LANG,compact);
                    } else {
                        let detail=if count>0 { str(count,tr(zh," 个本机可用音色"," voices installed on this Mac")) }
                            else { str(tr(zh,"此语言未安装音色。","No voices installed for this language.")) };
                        setting_text(w,row,title,detail,th,compact);
                        let name=if count==0 { tr(zh,"不可用","Unavailable") }
                            else if app.chat.voice<0 || app.chat.voice>=count { tr(zh,"默认音色","Default voice") }
                            else { voice_label(app.chat.voice) };
                        var picker=kgpui::div(74100000+ACT_VOICE_PICKER).flex_row().items_center().h(28).px(10).gap(6).rounded(8)
                            .flex_shrink_0().bg(th.bg_background).hover(th.bg_hover).pressed(th.bg_active).border_1().border_color(th.border)
                            .accessible(kgpui::Role.Button).aria_expanded(app.chat.picker && count>0);
                        picker=if compact { picker.w_full() } else { picker.w(224) };
                        let _=w.container(row,el_maybe_click(picker,if count>0 { pref.action } else { 0 }),pref.ax) { x,button =>
                            let _=x.aria_value(button,name);
                            let _=el_label_grow(x,button,name,13,th.ink_primary);
                            let _=el_icon(x,button,if app.chat.picker { ICON_CLOSE } else { ICON_CHEVRON_DOWN },13,th.ink_muted);
                        };
                    }
                };
                if pref.action==ACT_VOICE_PICKER && app.chat.picker && count>0 { voice_options(v,card,app,th,count); }
            }
        };
        let _=u.container(section,kgpui::div(uid()).flex_row().w_full().min_w(0).px(8).gap(6).items_start()) { v,info =>
            let _=el_icon(v,info,ICON_SHIELD,14,th.ink_muted);
            let _=v.child(info,kgpui::div(uid()).flex_1().min_w(0).text_size(12).line_height(16).text_color(th.ink_muted).whitespace_normal(),
                tr(zh,"朗读使用本机 Apple 音色。更改这些设置不会启用麦克风或发送消息。",
                "Speech uses local Apple voices. Changing these settings won’t activate the microphone or send a message."));
        };
    };
}

let SETTINGS_SCROLL:i64=95000950;
let SETTINGS_SEARCH:i64=95000951;
let SETTINGS_BACK:i64=95000952;
let SETTINGS_FRAME:i64=95000953;
let SETTINGS_COLUMN:i64=95000954;

fn settings_nav_row(ui:kgpui::Elements&,parent:i64,th:Theme,icon:i64,label:const u8[:],id:i64,selected:bool,ax:const u8[:]) {
    let el=kgpui::div(id).flex_row().items_center().w_full().min_w(0).h(30).px(8).gap(6).rounded(8).flex_shrink_0()
        .bg(if selected { th.bg_active } else { rgba(0,0,0,0) })
        .hover(if selected { th.bg_active } else { th.bg_hover }).pressed(th.bg_active)
        .accessible(kgpui::Role.Tab).aria_selected(selected).on_click(id);
    let _=ui.container(parent,el,ax) { u,row =>
        sidebar_icon(u,row,icon,if selected { th.ink_primary } else { th.ink_muted },14);
        let _=el_label_grow(u,row,label,13,if selected { th.ink_primary } else { th.ink_secondary },400);
    };
}

fn settings_search(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let open=app.palette_open && app.picker==Picker.Settings;
    let button=kgpui::div(SETTINGS_SEARCH).flex_row().items_center().gap(6).w_full().min_w(0).h(32).pl(9).pr(6).rounded(8)
        .bg(th.bg_search_pill).border_1().border_color(if open { th.focus_ring } else { th.border_subtle })
        .hover(th.pill_hover).pressed(th.pill_pressed).accessible(kgpui::Role.Button).aria_expanded(open).on_click(ACT_OPEN_PALETTE);
    let _=ui.container(parent,button,"Search Settings") { u,row =>
        let _=u.aria_keyshortcuts(row,"Meta+K");
        let _=el_icon(u,row,ICON_SEARCH,14,th.ink_muted);
        let _=el_label_grow(u,row,tr(app.zh_locale,"搜索设置","Search Settings"),13,th.ink_muted);
        if width>=178 || (app.zh_locale && width>=136) { let _=el_kbd(u,row,"⌘K",th); }
    };
}

fn settings_nav(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,active:i64) {
    // A separate scroll owner keeps the workspace history and settings independent.
    let _=ui.container(parent,kgpui::div(SETTINGS_SCROLL).track_scroll().flex_col().flex_1().min_h(0).w_full()
        .px(8).pb(16).gap(12).overflow_hidden().accessible(kgpui::Role.TabList),"Settings") { u,sc =>
        for group in 0..4 {
            if group==3 && app.projects.len==0 { continue; }
            let label=settings_group(app.zh_locale,group);
            let _=u.container(sc,kgpui::div(uid()).flex_col().w_full().gap(1).flex_shrink_0().accessible(kgpui::Role.Group),label) { v,list =>
                let _=v.child(list,kgpui::div(uid()).w_full().pl(11).py(4).text_left().text_size(12).line_height(16)
                    .text_color(th.ink_muted).font_weight(400),label);
                for page in settings_pages {
                    if page.group==group {
                        settings_nav_row(v,list,th,page.icon,tr(app.zh_locale,page.cn,page.en),page.id,active==page.id,page.ax);
                    }
                }
                if group==3 {
                    for proj in app.projects {
                        if proj.id<0 || proj.id>=SET_LIMIT-SET_PROJECT { continue; }
                        let id=SET_PROJECT+proj.id;
                        let name=app.txt(proj.name);
                        settings_nav_row(v,list,th,ICON_FOLDER,name,id,active==id,str("Settings Project: ",name));
                    }
                }
            };
        }
    };
}

fn settings_compact_header(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let menu=settings_location.menu;
    let left:f32=if app.native_titlebar_active { 80 } else { 12 };
    let _=ui.container(parent,kgpui::div(ID_TITLE_DRAG).flex_row().items_center().w_full().min_w(0)
        .pl(left).pr(12).h(48).gap(6).flex_shrink_0().bg(th.bg_shell)) { u,bar =>
        let _=el_icon_btn(u,bar,ICON_CLOSE,th,ACT_NAV_WORKSPACE,false,28,13,"Back to App",SETTINGS_BACK);
        let _=u.container(bar,kgpui::div(SET_CATEGORIES).flex_row().items_center().gap(5).h(30).px(6).rounded(8)
            .hover(th.bg_hover).pressed(th.bg_active).aria_expanded(menu).on_click(SET_CATEGORIES),"Settings categories") { v,button =>
            let _=el_icon(v,button,if menu { ICON_ARROW_LEFT } else { ICON_SIDEBAR_LEFT },14,th.ink_secondary);
            if app.viewport_w>=400 { let _=el_nowrap(v,button,tr(app.zh_locale,"设置","Settings"),13,th.ink_primary); }
        };
        let _=u.container(bar,kgpui::div(uid()).flex_1().min_w(0)) { v,slot =>
            settings_search(v,slot,app,th,app.viewport_w-left-136);
        };
    };
}

fn settings_sidebar(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32,traffic:bool,active:i64) {
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w(width).h_full().min_h(0).flex_shrink_0()
        .bg(th.bg_shell).accessible(kgpui::Role.Navigation),"Settings Navigation") { u,side =>
        if traffic { let _=u.child(side,kgpui::div(ID_TITLE_DRAG).w_full().h(HEADER_H).flex_shrink_0()); }
        let _=u.container(side,kgpui::div(uid()).flex_col().w_full().px(12).pt(12).pb(18).gap(8).flex_shrink_0()) { v,top =>
            let _=v.container(top,kgpui::div(SETTINGS_BACK).flex_row().items_center().gap(8).w_full().h(28).px(7).rounded(8)
                .hover(th.bg_hover).pressed(th.bg_active).on_click(ACT_NAV_WORKSPACE),"Back to App") { w,row =>
                let _=el_icon(w,row,ICON_ARROW_LEFT,14,th.ink_muted);
                let _=el_label_grow(w,row,tr(app.zh_locale,"返回应用","Back to app"),13,th.ink_secondary);
            };
            settings_search(v,top,app,th,width-24);
        };
        settings_nav(u,side,app,th,active);
    };
}

fn settings_models(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let zh=app.zh_locale;
    let b=app.provider_cfg.active_backend;
    let dirty=settings_dirty(app);
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).gap(8)) { u,section =>
        let _=u.container(section,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).gap(8).pl(8)) { v,bar =>
            let _=el_label_grow(v,bar,tr(zh,"默认模型服务","Default Provider"),12,th.ink_secondary);
            let _=el_pill_btn(v,bar,tr(zh,"重新扫描","Rescan"),ICON_REFRESH,th,if dirty { 0 } else { ACT_REFRESH_PROVIDERS },
                false,false,28,"Rescan Providers",SETTINGS_FRAME+3);
        };
        if app.runtimes.len==0 {
            let _=el_text(u,section,tr(zh,"尚无扫描结果。","No scan results yet."),13,th.ink_muted);
        } else {
            let _=u.container(section,settings_card(th).accessible(kgpui::Role.RadioGroup),"AI Providers") { v,card =>
                for i in app.runtimes.len {
                    let rt=app.runtimes[i];
                    let chosen=rt.backend_id==b;
                    let prov=backend_to_provider(rt.backend_id);
                    let label=app.txt(rt.name);
                    let state=if rt.backend_id<=4 {
                        if rt.available { tr(zh,"已配置密钥","Key configured") } else { tr(zh,"需要密钥","Key required") }
                    } else if rt.backend_id==5 {
                        if rt.available { tr(zh,"在线","Online") } else { tr(zh,"离线","Offline") }
                    } else if rt.available { tr(zh,"已安装","Installed") } else { tr(zh,"未找到","Not found") };
                    if i>0 { settings_divider(v,card,th); }
                    var el=setting_row(SET_MODELS+10+rt.backend_id,th).gap(10).py(10)
                        .hover(th.bg_hover).pressed(th.bg_active).accessible(kgpui::Role.RadioButton,if chosen { 1 } else { 0 });
                    if !chosen && dirty { el.disabled=true; el=el.opacity(0.55); }
                    else { el=el.on_click(if chosen { SET_MODELS+2 } else { ACT_SET_BACKEND_BASE+rt.backend_id }); }
                    let _=v.container(card,el,str("Select Provider: ",label)) { w,row =>
                        let _=w.aria_description(row,state);
                        let _=el_icon(w,row,provider_icon(prov),15,if rt.available { provider_color(prov,th) } else { th.ink_muted });
                        if width<390 { setting_text(w,row,label,state,th); }
                        else {
                            let _=el_label_grow(w,row,label,13,th.ink_primary);
                            let _=el_nowrap(w,row,state,12,if rt.available { th.ready } else { th.ink_muted });
                        }
                        if chosen { let _=el_icon(w,row,ICON_CHECK,14,th.ink_primary); }
                        else { let _=w.child(row,kgpui::div(uid()).size(14).flex_shrink_0()); }
                    };
                }
            };
        }
    };
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).gap(8)) { u,section =>
        settings_caption(u,section,str(backend_name(b),tr(zh," 配置"," Configuration")),th);
        let _=u.container(section,settings_card(th).accessible(kgpui::Role.Form),"Provider configuration") { v,card =>
            let fields=[ED_API_KEY,ED_MODEL,ED_BASE_URL];
            let labels=[tr(zh,"API 密钥","API Key"),tr(zh,"默认模型","Default Model"),tr(zh,"服务地址","Base URL")];
            let hints=[tr(zh,"保存在本机 providers.json 中。","Saved locally in providers.json."),
                tr(zh,"新建对话默认使用此模型。","Used by default for new chats."),
                if b==5 { tr(zh,"本机 Ollama 服务地址。","Address of your Ollama server.") }
                else { tr(zh,"留空使用官方地址。","Leave blank for the official API.") }];
            let placeholder=["API Key",backend_default_model(b),if b==5 { "http://127.0.0.1:11434" } else { "https://…" }];
            var first=true;
            for i in fields.len {
                let id=SET_MODELS+1+i;
                if !settings_visible_field(b,id) { continue; }
                if !first { settings_divider(v,card,th); }
                first=false;
                let stack=width<=500;
                let _=v.container(card,setting_row(id,th,stack)) { w,row =>
                    setting_text(w,row,labels[i],hints[i],th,stack);
                    var slot=kgpui::div(uid()).min_w(0).flex_shrink_0();
                    slot=if stack { slot.w_full() } else { slot.w(246) };
                    let _=w.container(row,slot) { x,editor =>
                        let _=el_editor_box(x,editor,fields[i],app,th,placeholder[i],32,13,th.bg_background,true);
                    };
                };
            }
        };
    };
}

// Keep save/discard/test reachable while the provider list scrolls — matching
// Grok Build's sticky settings actions instead of burying them under runtimes.
fn settings_provider_actions(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,inset:f32) {
    let zh=app.zh_locale;
    let b=app.provider_cfg.active_backend;
    let dirty=settings_dirty(app);
    let ready=backend_is_ready(app,b);
    let valid=trim_slice(ed_model.text).len>0 && (b!=5 || trim_slice(ed_base_url.text).len>0);
    let can_test=ready && !dirty && valid && find_worktree_idx(app,app.active_worktree_id)>=0;
    let hint=if !valid { tr(zh,"请输入模型名称和必填地址。","Enter a model ID and any required address.") }
        else if dirty { tr(zh,"修改尚未保存。请先保存或放弃修改，再切换服务或测试。","Save or discard changes before switching providers or testing.") }
        else if !can_test { tr(zh,"需要可用的模型服务和工作区才能测试。","Testing requires a configured provider and an open workspace.") }
        else { tr(zh,"测试会新建对话并发送一条测试消息。","Testing sends one message in a new chat.") };
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).flex_shrink_0()
        .px(inset).pt(10).pb(12).gap(8).bg(th.bg_background).border_t_1().border_color(th.border_subtle)
        .accessible(kgpui::Role.Group),"Provider actions") { u,bar =>
        let _=u.container(bar,kgpui::div(uid()).flex_col().w_full().max_w(680).min_w(0).gap(8)) { v,inner =>
            let _=el_text(v,inner,hint,12,th.ink_muted,400,false);
            let _=v.container(inner,kgpui::div(uid()).flex_row().flex_wrap().items_center().w_full().gap(8)) { x,actions =>
                let _=el_pill_btn(x,actions,tr(zh,"保存","Save"),ICON_CHECK,th,if valid { ACT_SAVE_PROVIDER_CFG } else { 0 },
                    true,false,28,"Save Config",SETTINGS_FRAME+4);
                if dirty {
                    let _=el_pill_btn(x,actions,tr(zh,"放弃修改","Discard"),0,th,SET_DISCARD,false,false,28,"Discard changes",SET_DISCARD);
                }
                let _=el_pill_btn(x,actions,tr(zh,"发送测试消息","Send test message"),ICON_SEND,th,if can_test { ACT_TEST_PROVIDER } else { 0 },
                    false,false,28,"Test Live Stream",SETTINGS_FRAME+5);
            };
        };
    };
}

fn settings_terminals(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let zh=app.zh_locale;
    let has_workspace=find_worktree_idx(app,app.active_worktree_id)>=0;
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().gap(8)) { u,group =>
        let _=u.container(group,kgpui::div(uid()).flex_row().items_center().w_full().pl(8).gap(8)) { v,bar =>
            let _=el_label_grow(v,bar,str(tr(zh,"运行中","Running"),"  ",live_terminal_count(app)),12,th.ink_secondary);
            let _=el_pill_btn(v,bar,tr(zh,"新建终端","New terminal"),ICON_PLUS,th,if has_workspace { ACT_NEW_TERMINAL } else { 0 },
                true,false,28,"New terminal",SET_TERMINAL+1);
        };
        let _=u.container(group,settings_card(th)) { v,card =>
            var first=true;
            for t in app.terminals {
                if !t.attempted { continue; }
                let ti=if t.key>0 { find_tab_idx(app,shell_tab(app,t.key)) } else { -1 };
                let tab=ti>=0 && app.tabs[ti].kind==PaneKind.Terminal && app.tabs[ti].worktree_id==t.worktree_id &&
                    find_worktree_idx(app,t.worktree_id)>=0;
                let drawer=t.key<0 && t.key== -app.active_worktree_id && t.worktree_id==app.active_worktree_id;
                if !first { settings_divider(v,card,th); }
                first=false;
                let _=v.container(card,setting_row(uid(),th).gap(10)) { w,row =>
                    let _=el_status_dot(w,row,if t.running { AgentStatus.Ready } else { AgentStatus.Idle },th);
                    let kind=if t.key<0 { tr(zh,"悬浮终端","Drawer") } else { "zsh" };
                    let state=if t.running { str("PID ",t.child_pid," · ",t.cols," × ",t.rows) } else { str(tr(zh,"已退出","Exited")) };
                    setting_text(w,row,str(kind," · ",state),t.cwd_bytes,th);
                    if tab || drawer {
                        let act=if drawer { ACT_TOGGLE_FLOATING_TERM } else { ACT_SELECT_SHELL+t.key };
                        let _=el_icon_btn(w,row,ICON_ARROW_RIGHT,th,act,false,28,14,"Go to terminal");
                    }
                };
            }
            if first {
                let _=v.container(card,setting_row(uid(),th)) { w,item =>
                    let hint=if has_workspace { tr(zh,"新建终端后可在这里查看运行状态。","Start a terminal to see its status here.") }
                        else { tr(zh,"请先打开本地文件夹。","Open a local folder first.") };
                    setting_text(w,item,tr(zh,"暂无终端","No terminals yet"),hint,th);
                };
            }
        };
    };
}

fn settings_shortcuts(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let _=ui.container(parent,settings_card(th).accessible(kgpui::Role.List),"Keyboard Shortcuts") { u,list =>
        for i in settings_keys.len {
            if i>0 { settings_divider(u,list,th); }
            let key=settings_keys[i];
            let combo=settings_key(key,app.submit_with_mod);
            let label=tr(app.zh_locale,key.cn,key.en);
            let stack=width<380 && combo.len>13;
            let el=setting_row(SET_KEYS+1+i,th,stack).py(10).gap(8).accessible(kgpui::Role.ListItem);
            let _=u.container(list,el,str(label,"  ",combo)) { v,row =>
                setting_text(v,row,label,"",th,stack);
                let _=el_kbd(v,row,combo,th);
            };
        }
    };
}

fn settings_project(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,proj:ProjectInfo) {
    let zh=app.zh_locale;
    let _=ui.container(parent,settings_card(th)) { u,card =>
        let _=u.container(card,setting_row(uid(),th)) { v,row =>
            setting_text(v,row,if proj.is_git { tr(zh,"Git 仓库","Git Repository") } else { tr(zh,"本地文件夹","Local Folder") },
                app.txt(proj.path),th);
        };
        for wt in app.worktrees {
            if wt.project_id!=proj.id { continue; }
            settings_divider(u,card,th);
            let name=if proj.is_git && wt.branch.len>0 { app.txt(wt.branch) } else { app.txt(wt.name) };
            let _=u.container(card,setting_row(uid(),th).gap(10).hover(th.bg_hover).pressed(th.bg_active)
                .on_click(ACT_SELECT_WT_BASE+wt.id),str("Open worktree: ",app.txt(wt.path))) { v,row =>
                let _=el_icon(v,row,if proj.is_git { ICON_BRANCH } else { ICON_FOLDER },14,th.ink_muted);
                setting_text(v,row,name,app.txt(wt.path),th);
                if wt.id==app.active_worktree_id { let _=el_nowrap(v,row,tr(zh,"当前","Current"),12,th.ink_muted); }
                let _=el_icon(v,row,ICON_CHEVRON_RIGHT,13,th.ink_muted);
            };
        }
    };
}

fn settings_store(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let zh=app.zh_locale;
    let _=ui.container(parent,settings_card(th)) { u,card =>
        let _=u.container(card,setting_row(SET_STORE+1,th)) { v,row =>
            let path=app.txt(app.kar_store_dir);
            setting_text(v,row,tr(zh,"本地存储目录","Local Store Directory"),
                if path.len>0 { path } else { tr(zh,"未配置","Not configured") },th);
        };
        let titles=[tr(zh,"已保存的对话","Persisted Chats"),tr(zh,"已加载的项目","Loaded Projects"),tr(zh,"工作树","Worktrees")];
        let counts=[app.kar_total_chats,app.projects.len,app.worktrees.len];
        for i in titles.len {
            settings_divider(u,card,th);
            let _=u.container(card,setting_row(SET_STORE+2+i,th)) { v,row =>
                let _=el_label_grow(v,row,titles[i],13,th.ink_primary);
                let _=el_nowrap(v,row,str(counts[i]),13,th.ink_secondary);
            };
        }
    };
}

fn settings_companion(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,compact:bool) {
    let zh=app.zh_locale;
    let _=ui.container(parent,settings_card(th)) { u,card =>
        let _=u.container(card,setting_row(SET_COMPANION+1,th,compact)) { v,row =>
            let state=if app.companion_running { tr(zh,"服务运行中","Server Listening") } else { tr(zh,"服务未启动","Server Stopped") };
            setting_text(v,row,state,tr(zh,"仅在本机提供工作区状态，不支持手机配对。",
                "Workspace status is available only on this Mac. Phone pairing is unavailable."),th,compact);
            let _=el_pill_btn(v,row,tr(zh,"管理服务","Manage Service"),ICON_MOBILE,th,ACT_NAV_MOBILE,false,false,28,"Open Mobile Companion");
        };
    };
}

fn settings_content(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,page:SettingsPage,project:i64,width:f32,single:bool) {
    let inset:f32=if single { 16 } else { 28 };
    let column=min(680.0,width-2*inset);
    let title=if project>=0 { app.txt(app.projects[project].name) } else { tr(app.zh_locale,page.cn,page.en) };
    let models=project<0 && page.id==SET_MODELS;
    let _=ui.container(parent,kgpui::div(uid()).flex_col().flex_1().min_w(0).min_h(0).overflow_hidden().bg(th.bg_background)
        .accessible(kgpui::Role.TabPanel),title) { u,panel =>
        let _=u.container(panel,kgpui::div(9006).track_scroll(app.page_scroll).flex_col().items_center().flex_1()
            .min_w(0).min_h(0).px(inset).pt(if single { 20 } else { 48 }).pb(if models { 20 } else { 48 }).overflow_hidden()) { v,scroll =>
            let _=v.container(scroll,kgpui::div(SETTINGS_COLUMN).flex_col().w_full().max_w(680).min_w(0).flex_shrink_0().gap(20)
                .opacity(0.86+app.motion.cur_view_fade*0.14)) { w,content =>
                let _=w.child(content,kgpui::div(uid()).w_full().min_w(0).text_left().text_color(th.ink_primary)
                    .text_size(22).line_height(26).font_weight(500).truncate().accessible(kgpui::Role.Heading).aria_level(1),title);
                let _=w.container(content,kgpui::div(uid()).flex_col().w_full().min_w(0).flex_shrink_0().gap(36)) { x,groups =>
                    if project>=0 { settings_project(x,groups,app,th,app.projects[project]); }
                    else if page.id==SET_MODELS { settings_models(x,groups,app,th,column); }
                    else if page.id==SET_CHAT { build_chat_preferences(x,groups,app,th,column<=500); }
                    else if page.id==SET_KEYS { settings_shortcuts(x,groups,app,th,column); }
                    else if page.id==SET_STORE { settings_store(x,groups,app,th); }
                    else if page.id==SET_TERMINAL { settings_terminals(x,groups,app,th); }
                    else if page.id==SET_COMPANION { settings_companion(x,groups,app,th,column<=500); }
                    else { settings_switches(x,groups,app,th,page.id); }
                };
            };
        };
        if models { settings_provider_actions(u,panel,app,th,inset); }
    };
}

fn build_settings_shell(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,eff:EffectiveLayout) {
    let page=settings_current_page(app);
    let project=if page.id==SET_STORE && settings_location.target>=SET_PROJECT {
        find_project_idx(app,settings_location.target-SET_PROJECT)
    } else { -1 };
    let active=if project>=0 { settings_location.target } else { page.id };
    let single=app.viewport_w<636;
    let available=app.viewport_h-(if app.show_status_bar { STATUSBAR_H } else { 0.0 });
    let floating=app.viewport_w>=1000 && available>=700;
    let width=if floating { clamp(app.viewport_w*0.75,960.0,1200.0) } else { app.viewport_w };
    let height=if floating { clamp(app.viewport_h*0.8,640.0,800.0) } else { available };
    let sidebar=if single { 0.0 } else { clamp(width-557.0,180.0,240.0) };
    let traffic=(eff.traffic_in_sidebar || eff.traffic_in_center) && available-height<2*HEADER_H;
    let _=ui.container(parent,kgpui::div(uid()).size_full().items_center().justify_center().overflow_hidden()
        .bg(if floating { th.bg_app_canvas } else { th.bg_shell })) { u,root =>
        var frame=kgpui::div(SETTINGS_FRAME).w(width).h(height).min_h(0).min_w(0).overflow_hidden().bg(th.bg_shell)
            .accessible(kgpui::Role.Region);
        frame=if single { frame.flex_col() } else { frame.flex_row() };
        if floating { frame=frame.rounded(20).shadow_xl().border_1().border_color(th.border); }
        let _=u.container(root,frame,tr(app.zh_locale,"设置","Settings")) { v,dialog =>
            if single {
                settings_compact_header(v,dialog,app,th);
                if settings_location.menu { settings_nav(v,dialog,app,th,active); return; }
            } else { settings_sidebar(v,dialog,app,th,sidebar,traffic,active); }
            settings_content(v,dialog,app,th,page,project,width-sidebar,single);
        };
    };
}

fn build_tasks_page(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,eff:EffectiveLayout) {
    let scope=task_page_scope(app);
    let inset:f32=if eff.center_w<480 { 12 } else { 28 };
    let width=min(760.0,eff.center_w-2*inset);
    let _=ui.container(parent,kgpui::div(uid()).flex_col().flex_1().w_full().h_full().min_w(0).min_h(0).overflow_hidden()
        .bg(th.bg_canvas)) { u,root =>
        build_page_header(u,root,app,th,eff,tr(app.zh_locale,"任务","Tasks"),"");
        // Keep the view selector, refresh and pagination visible above long lists.
        let _=u.container(root,kgpui::div(uid()).flex_col().items_center().w_full().px(inset).pt(16).flex_shrink_0()) { v,head =>
            let _=v.container(head,kgpui::div(uid()).flex_col().w_full().max_w(760).min_w(0).gap(10).pb(4)
                .border_b_1().border_color(th.border_subtle)) { w,tools =>
                task_tabs(w,tools,app,th,scope,width);
                task_toolbar(w,tools,app,th,scope,width);
            };
        };
        let _=u.container(root,kgpui::div(9006).track_scroll(app.page_scroll).flex_col().items_center().flex_1()
            .w_full().min_w(0).min_h(0).px(inset).pt(6).pb(24).overflow_hidden()) { v,scroll =>
            let _=v.container(scroll,kgpui::div(TASK_LIST).flex_col().w_full().max_w(760).min_w(0).gap(2).flex_shrink_0()) { w,rows =>
                if app.task_section==0 { task_worktrees(w,rows,app,th); }
                else if app.task_section==1 { task_changes(w,rows,app,th,scope); }
                else { task_chats(w,rows,app,th,scope); }
            };
        };
    };
}

fn build_worktrees_page(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,eff:EffectiveLayout) {
    let zh=app.zh_locale;
    let _=ui.container(parent,kgpui::div(uid()).flex_col().flex_1().w_full().h_full().min_w(0).min_h(0).overflow_hidden().bg(th.bg_canvas)) { u,root =>
        build_page_header(u,root,app,th,eff,tr(zh,"工作树","Worktrees"),"");
        let _=u.container(root,kgpui::div(9006).track_scroll(app.page_scroll).flex_col().flex_1().items_center().w_full()
            .min_w(0).min_h(0).px(20).py(24).overflow_hidden()) { v,scroll =>
            let _=v.container(scroll,kgpui::div(uid()).flex_col().w_full().max_w(880).min_w(0).flex_shrink_0().gap(22)) { w,body =>
                let _=w.container(body,kgpui::div(uid()).flex_row().w_full().min_w(0).items_center().gap(8)) { z,bar =>
                    let _=el_label_grow(z,bar,tr(zh,"本地工作树","Local worktrees"),18,th.ink_primary,600);
                    let _=el_pill_btn(z,bar,tr(zh,"添加项目","Add project"),ICON_FOLDER_PLUS,th,ACT_OPEN_FOLDER,false,false,30,"Add project to board");
                    let _=el_pill_btn(z,bar,tr(zh,"新建工作树","New worktree"),ICON_PLUS,th,ACT_OPEN_CREATE_MODAL,true,false,30,"New worktree from board");
                };
                for proj in app.projects {
                    let _=w.container(body,kgpui::div(uid()).flex_col().w_full().min_w(0).gap(8).flex_shrink_0()) { z,section =>
                        let _=z.container(section,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).gap(7).px(3)) { a,h =>
                            let _=el_icon(a,h,ICON_FOLDER,15,th.ink_muted);
                            let _=el_label_grow(a,h,app.txt(proj.name),FS_BODY,th.ink_secondary,500);
                        };
                        let _=z.container(section,kgpui::div(uid()).flex_col().w_full().min_w(0).rounded(12).overflow_hidden()
                            .border_1().border_color(th.border_subtle).bg(th.bg_surface)) { a,list =>
                            var n=0;
                            for wt in app.worktrees {
                                if wt.project_id!=proj.id { continue; }
                                let current=wt.id==app.active_worktree_id;
                                let branch=app.txt(wt.branch);
                                let path=app.txt(wt.path);
                                if n>0 { let _=a.child(list,kgpui::div(uid()).w_full().h(1).bg(th.border_subtle),""); }
                                n++;
                                let _=a.container(list,kgpui::div(uid()).flex_row().items_center().gap(7).w_full().min_w(0).h(66).px(9)) { b,row =>
                                    let _=b.container(row,kgpui::div(uid()).flex_row().items_center().gap(10).flex_1().min_w(0).px(7).h(54).rounded(8)
                                        .hover(th.bg_hover).pressed(th.bg_active).on_click(ACT_SELECT_WT_BASE+wt.id),str("Open worktree: ",path)) { c,content =>
                                        let _=el_icon(c,content,ICON_BRANCH,16,if current { th.ink_primary } else { th.ink_muted });
                                        let _=c.container(content,kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(5)) { d,col =>
                                            let _=el_text(d,col,if proj.is_git { branch } else { app.txt(wt.name) },FS_BODY,th.ink_primary,500);
                                            let _=el_text(d,col,path,FS_SM,th.ink_muted);
                                        };
                                    };
                                    if wt.is_primary && proj.is_git { let _=el_nowrap(b,row,tr(zh,"主目录","Primary"),FS_SM,th.ink_muted); }
                                    if wt.changed_files>0 { let _=el_nowrap(b,row,str(wt.changed_files,tr(zh," 项变更"," changed")),FS_SM,th.amber); }
                                    if current { let _=el_badge(b,row,tr(zh,"当前","Current"),th.bg_active,th.ink_secondary); }
                                    let _=el_icon_btn(b,row,ICON_ARROW_RIGHT,th,ACT_SELECT_WT_BASE+wt.id,false,28,14,str("Switch to: ",branch));
                                    if !wt.is_primary {
                                        let _=el_icon_btn(b,row,ICON_TRASH,th,ACT_REMOVE_WT_BASE+wt.id,false,28,14,str("Remove worktree: ",branch));
                                    }
                                };
                            }
                        };
                    };
                }
            };
        };
    };
}

fn build_mobile_page(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, eff: EffectiveLayout) {
    let _ = ui.container(parent, kgpui::div(uid()).flex_col().flex_1().w_full().h_full().min_w(0).min_h(0).overflow_hidden().bg(th.bg_canvas)) { u, root =>
        build_page_header(u, root, app, th, eff,
            tr(app.zh_locale, "本机状态服务", "Companion Status"),
            tr(app.zh_locale, "仅限本机访问", "Only available on this Mac"));

        let _ = u.container(root, kgpui::div(9006).track_scroll(app.page_scroll)
            .flex_col().flex_1().w_full().min_w(0).min_h(0).p(24).gap(16).overflow_hidden()) { u2, body =>
            let _ = u2.container(body, kgpui::div(uid())
                .flex_row().items_center().justify_between().w_full().min_w(0).p(18).gap(16).rounded(R_XL).overflow_hidden()
                .bg(th.bg_surface).border_1().border_color(th.border)) { u3, card =>
                let _ = u3.container(card, kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(8)) { u4, info =>
                    let _ = el_nowrap(u4, info, if app.companion_running { tr(app.zh_locale, "服务运行中", "Server Listening") } else { tr(app.zh_locale, "服务未启动", "Server Stopped") }, FS_TITLE, if app.companion_running { th.ready } else { th.ink_primary }, 600);
                    let mob_desc: u8[>..] = if app.companion_running {
                        str(app.txt(app.companion_url))
                    } else {
                        str(tr(app.zh_locale, "启动后可在本机读取工作树数量、会话数量和终端状态。", "Read workspace counts and terminal status from a local JSON endpoint."))
                    };
                    let _ = el_text(u4, info, mob_desc, FS_SMALL, th.ink_muted, 400, false);
                    let _ = el_text(u4,info,tr(app.zh_locale,"仅限这台 Mac 使用，暂不支持手机配对。","This endpoint is local to this Mac. Phone pairing is unavailable."),FS_SMALL,th.ink_muted,400,false);
                    let _ = u4.container(info, kgpui::div(uid()).flex_row().items_center().gap(8).pt(4)) { u5, b =>
                        let _ = el_pill_btn(u5, b, if app.companion_running { tr(app.zh_locale, "停止服务", "Stop Server") } else { tr(app.zh_locale, "启动伴侣服务", "Start Companion Server") }, ICON_MOBILE, th, ACT_COMPANION_TOGGLE, !app.companion_running, app.companion_running, 28, "Toggle Companion Server");
                    };
                };

                if app.companion_running {
                    let _ = el_pill_btn(u3,card,tr(app.zh_locale,"复制地址","Copy URL"),0,th,ACT_COPY_STATUS_URL,false,false,28,"Copy Local Status URL");
                }
            };
        };
    };
}
