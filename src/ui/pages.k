namespace kgame;
import kgpui;
import std;

fn build_page_header(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, eff: EffectiveLayout,
                     title: const u8[:], subtitle: const u8[:]) {
    let pl_inset: f32 = max(14.0,title_content_left(app,eff));
    let _ = ui.container(parent, kgpui::div(if eff.traffic_in_center { ID_TITLE_DRAG } else { uid() })
        .flex_row().items_center().justify_between().w_full().h(HEADER_H).pl(pl_inset).pr(12).gap(8).flex_shrink_0().overflow_hidden()
        .bg(th.bg_canvas)) { u, hdr =>
        let _ = u.container(hdr, kgpui::div(uid()).flex_row().items_center().gap(6).flex_1().min_w(0)) { u2, l =>
            let _ = el_nowrap(u2, l, title, 13, th.ink_primary, 500);
            if !eff.compact && subtitle.len > 0 {
                let _ = el_label_grow(u2, l, subtitle, 12, th.ink_faint, 400);
            }
        };
        let _ = el_icon_btn(u, hdr, ICON_CLOSE, th, ACT_NAV_WORKSPACE, false, 28, 13, "Back to Chat");
    };
}

// Keep card borders separate from their inset row dividers.
fn settings_canvas(th:Theme) -> kgpui::Rgba {
    if th.dark { c_rgb(0x141414) } else { th.bg_canvas }
}
fn settings_surface(th:Theme) -> kgpui::Rgba {
    if th.dark { c_rgb(0x1f1f1f) } else { th.bg_surface }
}
fn settings_stroke(th:Theme) -> kgpui::Rgba {
    if th.dark { c_rgb(0x313131) } else { th.border_subtle }
}
fn settings_card(th:Theme) -> kgpui::Element {
    kgpui::div(uid()).flex_col().w_full().min_w(0).flex_shrink_0().rounded(17).overflow_hidden()
        .bg(settings_surface(th)).border_1().border_color(settings_stroke(th))
}

// KGPUI clips overflow to a rectangle. Match the first and last row fills
// to the inside of the 17 pt card, including search, hover and press states.
fn settings_card_rows<F>(ui:kgpui::Elements&,parent:i64,th:Theme,name:const u8[:] = "",role:kgpui::Role=kgpui::Role.Group) {
    var el=settings_card(th);
    if name.len>0 { el=el.accessible(role); }
    let card=ui.child(parent,el,"",name);
    if card<0 { return; }
    F(&ui,card);
    let first=card+1;
    if first>=ui.records.len || ui.records[first].parent!=card { return; }
    var last=ui.records.len-1;
    while last>=first && ui.records[last].parent!=card { last=ui.records[last].parent; }
    ui.records[first].element=ui.records[first].element.rounded_t(16);
    if last>=first { ui.records[last].element=ui.records[last].element.rounded_b(16); }
}

fn settings_divider(ui:kgpui::Elements&,parent:i64,th:Theme) {
    let _=ui.container(parent,kgpui::div(uid()).px(12).w_full().flex_shrink_0()) { u,inset =>
        let _=u.child(inset,kgpui::div(uid()).w_full().h(1).bg(if th.dark { c_rgb(0x292929) } else { th.border_subtle }));
    };
}

fn settings_caption(ui:kgpui::Elements&,parent:i64,title:const u8[:],th:Theme) {
    let _=ui.child(parent,kgpui::div(uid()).w_full().pl(8).pr(8).text_left().text_size(13).line_height(18)
        .font_weight(500).text_color(th.ink_secondary).accessible(kgpui::Role.Heading).aria_level(2),title);
}

fn setting_text(ui:kgpui::Elements&,parent:i64,title:const u8[:],description:const u8[:],th:Theme,compact:bool=false) {
    var el=kgpui::div(uid()).flex_col().min_w(0).gap(1);
    el=if compact { el.w_full() } else { el.flex_1() };
    let _=ui.container(parent,el) { u,body =>
        let _=u.child(body,kgpui::div(uid()).w_full().text_size(14).line_height(20).text_color(th.ink_primary)
            .font_weight(400).text_left().whitespace_normal(),title);
        if description.len>0 {
            let _=u.child(body,kgpui::div(uid()).w_full().text_size(14).line_height(20).text_color(th.ink_secondary)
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
    settings_card_rows(ui,parent,th) { u,card =>
        var first=true;
        for i in settings_rows.len {
            let row=settings_rows[i];
            if settings_target_page(row.id)!=page || page==SET_VOICE { continue; }
            if !first { settings_divider(u,card,th); }
            first=false;
            let on=setting_enabled(app,row.action);
            let hint=setting_description(row,app.zh_locale,app.submit_with_mod);
            let el=setting_row(row.id,th).hover(th.bg_hover).pressed(th.bg_active)
                .accessible(kgpui::Role.Switch,if on { 1 } else { 0 }).on_click(row.action);
            let _=u.container(card,el,row.ax) { v,item =>
                let _=v.aria_description(item,hint);
                setting_text(v,item,tr(app.zh_locale,row.cn,row.en),hint,th);
                let motion=if row.action==ACT_MOD_SUBMIT { app.chat.submit_motion }
                    else if i<app.motion.preferences.len { app.motion.preferences[i] } else { ToggleMotion {..} };
                let target:f32=if on { 1 } else { 0 };
                let thumb=uid();
                let _=v.child(item,kgpui::div(thumb).w(32).h(20).rounded_full().flex_shrink_0());
                paint_reg_switch(thumb,if motion.ready { motion.thumb } else { target },
                    if motion.ready { motion.track } else { target },if th.dark { c_rgb(0x1472da) } else { th.codex_accent },
                    if th.dark { c_rgb(0x313131) } else { c_rgba(0x101010,0.15) });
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
                let _=el_icon_btn(v,bar,ICON_ARROW_UP,th,if start>0 { ACT_VOICE_PAGE_BACK } else { 0 },false,26,14,"Previous voices");
                let _=el_icon_btn(v,bar,ICON_ARROW_DOWN,th,if end<count { ACT_VOICE_PAGE_NEXT } else { 0 },false,26,14,"Next voices");
            };
        }
    };
}

fn settings_link(ui:kgpui::Elements&,parent:i64,th:Theme,text:const u8[:],act:i64,ax:const u8[:],icon:i64=ICON_CHEVRON_RIGHT) {
    let btn=kgpui::div(uid()).flex_row().items_center().flex_shrink_0().h(28).gap(5).px(8).rounded(8)
        .border_1().border_color(if th.dark { c_rgb(0x393939) } else { th.border }).hover(th.bg_hover).pressed(th.bg_active).on_click(act);
    let _=ui.container(parent,btn,ax) { u,row =>
        let _=el_nowrap(u,row,text,14,th.ink_primary,418);
        let _=el_icon(u,row,icon,13,th.ink_muted);
    };
}
fn settings_quick_switch(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,i:i64) {
    let row=settings_rows[i];
    let on=setting_enabled(app,row.action);
    let key=if settings_target_page(row.id)==SET_GENERAL { row.id } else { uid() };
    let height:f32=if row.action==SET_RESTORE_LAYOUT { 51 } else if row.action==ACT_TOGGLE_REDUCED_MOTION { 46 } else { 45 };
    // Keep the label and thumb on whole points in the odd-height rows.
    let top:f32=if height==46 { 12 } else { 11 };
    let toggle=setting_row(key,th).pt(top).min_h(height).hover(th.bg_hover).pressed(th.bg_active)
        .accessible(kgpui::Role.Switch,if on { 1 } else { 0 }).on_click(row.action);
    let _=ui.container(parent,toggle,row.ax) { u,item =>
        setting_text(u,item,tr(app.zh_locale,row.cn,row.en),"",th);
        let m=app.motion.preferences[i];
        let target:f32=if on { 1 } else { 0 };
        let thumb=uid();
        let _=u.child(item,kgpui::div(thumb).w(32).h(20).rounded_full().flex_shrink_0());
        paint_reg_switch(thumb,if m.ready { m.thumb } else { target },if m.ready { m.track } else { target },
            if th.dark { c_rgb(0x1472da) } else { th.codex_accent },if th.dark { c_rgb(0x313131) } else { c_rgba(0x101010,0.15) });
    };
}
fn settings_general(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let zh=app.zh_locale;
    let signed=app.github_account.signed_in;
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).gap(16)) { u,sec =>
        settings_card_rows(u,sec,th) { v,card =>
            let _=v.container(card,setting_row(SET_GENERAL+1,th).gap(8)) { w,row =>
                let _=el_label_grow(w,row,if signed { github_display_name(app) } else { tr(zh,"GitHub 账号","GitHub account") },14,th.ink_primary,418);
                if signed {
                    settings_link(w,row,th,tr(zh,"管理","Manage"),ACT_GH_OPEN_PROFILE,"Open GitHub Profile",ICON_EXTERNAL_LINK);
                } else {
                    settings_link(w,row,th,tr(zh,"登录","Sign in"),ACT_GH_OPEN_LOGIN,"Sign in with GitHub",ICON_GITHUB);
                }
            };
        };
        let _=u.container(sec,kgpui::div(uid()).flex_col().w_full().min_w(0).pt(20).gap(12)) { a,section =>
            settings_caption(a,section,tr(zh,"应用","App"),th);
            settings_card_rows(a,section,th) { v,card =>
                let _=v.container(card,setting_row(uid(),th).gap(8)) { w,row =>
                    let version=if updates.available.len>0 && updates.error==UpdateError.None {
                        str(tr(zh,"版本 ","Version "),KGAME_VERSION," → ",updates.available)
                    } else { str(tr(zh,"版本 ","Version "),KGAME_VERSION) };
                    setting_text(w,row,version,update_description(zh),th);
                    settings_update_button(w,row,th,zh);
                };
                settings_divider(v,card,th);
                let _=v.container(card,setting_row(uid(),th).pb(11).gap(8)) { w,row =>
                    setting_text(w,row,tr(zh,"编辑器与终端","Editor & Terminal"),"",th);
                    settings_link(w,row,th,tr(zh,"设置","Settings"),SET_EDITOR,"Settings: Editor & Terminal");
                };
                settings_divider(v,card,th);
                settings_quick_switch(v,card,app,th,16);
            };
        };
        settings_card_rows(u,sec,th) { v,card =>
            let _=v.container(card,setting_row(uid(),th,width<350).min_h(66).gap(8)) { w,row =>
                setting_text(w,row,tr(zh,"语言","Language"),tr(zh,"选择菜单和消息的首选语言。","Choose the language for menus and messages."),th,width<350);
                settings_link(w,row,th,if zh { "简体中文" } else { "English" },SET_APPEARANCE+2,"Choose interface language");
            };
        };
        settings_card_rows(u,sec,th) { v,card =>
            for i in [2,12,13,14,3,15] {
                if i!=2 { settings_divider(v,card,th); }
                settings_quick_switch(v,card,app,th,i);
            }
        };
        settings_card_rows(u,sec,th) { v,card =>
            settings_quick_switch(v,card,app,th,17);
        };
        settings_caption(u,sec,tr(zh,"本地环境","Local environment"),th);
        settings_card_rows(u,sec,th) { v,card =>
            if signed {
                let _=v.container(card,setting_row(uid(),th,width<460)) { w,row =>
                    let login=app.txt(app.github_account.login);
                    setting_text(w,row,str("@",login),app.txt(app.github_account.email),th,width<460);
                    let _=w.container(row,kgpui::div(uid()).flex_row().flex_wrap().gap(6)) { a,acts =>
                        settings_link(a,acts,th,tr(zh,"刷新","Refresh"),ACT_GH_REFRESH,"Refresh GitHub Account",ICON_REFRESH);
                        settings_link(a,acts,th,tr(zh,"退出登录","Sign out"),ACT_GH_SIGN_OUT,"Sign Out of GitHub",ICON_ARROW_LEFT);
                    };
                };
                settings_divider(v,card,th);
            }
            let _=v.container(card,setting_row(uid(),th).gap(8)) { w,row =>
                setting_text(w,row,tr(zh,"默认模型","Default model"),"",th);
                settings_link(w,row,th,tr(zh,"模型设置","Configure"),SET_MODELS,"Configure default model");
            };
            settings_divider(v,card,th);
            let _=v.container(card,setting_row(uid(),th).gap(8)) { w,row =>
                setting_text(w,row,tr(zh,"快捷键","Keyboard Shortcuts"),"",th);
                settings_link(w,row,th,tr(zh,"查看","View"),SET_KEYS,"View keyboard shortcuts");
            };
            settings_divider(v,card,th);
            let _=v.container(card,setting_row(SET_GENERAL+2,th)) { w,row =>
                let dir=app.txt(app.kar_store_dir);
                setting_text(w,row,tr(zh,"本地会话目录","Local Session Storage"),
                    if dir.len>0 { dir } else { tr(zh,"未配置","Not configured") },th);
                let _=el_nowrap(w,row,str(app.kar_total_chats,tr(zh," 个对话"," chats")),12,th.ink_muted);
            };
            settings_divider(v,card,th);
            let _=v.container(card,setting_row(SET_GENERAL+3,th)) { w,row =>
                setting_text(w,row,tr(zh,"已打开项目与工作树","Projects & Worktrees"),
                    str(app.projects.len,tr(zh," 个项目 · "," projects · "),app.worktrees.len,tr(zh," 个工作树"," worktrees")),th);
                let _=el_pill_btn(w,row,tr(zh,"打开文件夹","Open Folder"),ICON_FOLDER_PLUS,th,ACT_OPEN_FOLDER,false,false,28,"Open Folder");
            };
        };
    };
}

fn settings_remote(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let zh=app.zh_locale;
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).gap(12)) { u,sec =>
        settings_caption(u,sec,tr(zh,"移动端 Web 伴侣与注意力收件箱","Mobile Web Companion & Attention Inbox"),th);
        settings_card_rows(u,sec,th) { v,card =>
            let _=v.container(card,setting_row(uid(),th,width<540)) { w,row =>
                let c_desc = if app.companion_running { app.txt(app.companion_web_url) }
                    else { tr(zh,"启用带 128 位配对令牌的移动端 Web 控制面板（支持审批、发送消息与中断）。","Enable a 128-bit token-authenticated mobile web control plane (approve, send, stop).") };
                setting_text(w,row,tr(zh,"移动端 Web 伴侣","Mobile Web Companion"),c_desc,th,width<540);
                let _=w.container(row,kgpui::div(uid()).flex_row().flex_wrap().items_center().gap(6).flex_shrink_0()) { a,acts =>
                    if app.companion_running {
                        let _=el_pill_btn(a,acts,tr(zh,"复制链接","Copy URL"),0,th,ACT_COPY_WEB_COMPANION_URL,false,false,26,"Copy mobile companion URL");
                        let _=el_pill_btn(a,acts,tr(zh,"轮换令牌","Rotate"),0,th,ACT_COMPANION_ROTATE,false,false,26,"Rotate pairing token");
                    }
                    let _=el_pill_btn(a,acts,if app.companion_lan_mode { "LAN" } else { "Local" },0,th,ACT_COMPANION_LAN,false,app.companion_lan_mode,26,"Toggle LAN bind mode");
                    let _=el_pill_btn(a,acts,if app.companion_running { tr(zh,"停止","Stop") } else { tr(zh,"启动","Start") },0,th,ACT_COMPANION_TOGGLE,true,false,26,"Toggle Mobile Companion");
                };
            };
            settings_divider(v,card,th);
            let attn_n = attention_inbox_count(app);
            let _=v.container(card,setting_row(uid(),th,width<540)) { w,row =>
                let attn_desc: u8[>..] = if attn_n > 0 { str(attn_n, tr(zh," 项待处理审批 / 报错 / 完成任务"," pending approval / error / completed items")) }
                    else { str(tr(zh,"当前没有需要立即处理的跨项目任务。","All clear across all projects and worktrees.")) };
                setting_text(w,row,tr(zh,"全局注意力收件箱","Global Attention Inbox"),attn_desc,th,width<540);
                if attn_n > 0 {
                    let _=el_pill_btn(w,row,tr(zh,"立即跳转","Jump to Next"),ICON_ARROW_RIGHT,th,ACT_INBOX_JUMP_TOP,true,false,26,"Jump to highest-priority attention item");
                } else {
                    let _=el_badge(w,row,tr(zh,"已清空","All clear"),th.ready_bg,th.ready);
                }
            };
        };
    };
}

fn settings_voice(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,compact:bool) {
    let zh=app.zh_locale;
    let count=voice_names(voice_uses_zh(app));
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).gap(8)) { u,section =>
        settings_caption(u,section,tr(zh,"语音与听写","Voice & Dictation"),th);
        settings_card_rows(u,section,th) { v,card =>
            for pref in settings_rows {
                if pref.id<SET_VOICE+1 || pref.id>SET_VOICE+3 { continue; }
                if pref.id!=SET_VOICE+1 { settings_divider(v,card,th); }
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
        let _=u.container(section,kgpui::div(uid()).flex_row().w_full().min_w(0).px(4).gap(6).items_start()) { v,info =>
            let _=el_icon(v,info,ICON_SHIELD,14,th.ink_muted);
            let _=v.child(info,kgpui::div(uid()).flex_1().min_w(0).text_left().text_size(12).line_height(16).text_color(th.ink_muted).whitespace_normal(),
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
    let selected_bg=if th.dark { c_rgb(0x232323) } else { th.bg_active };
    let fg=if selected { if th.dark { c_rgb(0xf5f5f5) } else { th.ink_primary } }
        else if th.dark { c_rgb(0xb9b9b9) } else { th.ink_secondary };
    let el=kgpui::div(id).flex_row().items_center().w_full().min_w(0).h(32).px(8).gap(8).rounded(8).flex_shrink_0()
        .bg(if selected { selected_bg } else { rgba(0,0,0,0) })
        .hover(if selected || th.dark { selected_bg } else { th.bg_hover }).pressed(th.bg_active)
        .accessible(kgpui::Role.Tab).aria_selected(selected).on_click(id);
    let _=ui.container(parent,el,ax) { u,row =>
        sidebar_icon(u,row,icon,if selected { fg } else if th.dark { c_rgb(0xa7a7a7) } else { th.ink_muted },16);
        if id==SET_GUIDE {
            let _=u.container(row,kgpui::div(uid()).flex_row().items_center().gap(1).min_w(0)) { v,link =>
                let _=el_nowrap(v,link,label,14,fg,418,NAV_LETTER_SPACING);
                let _=v.container(link,kgpui::div(uid()).mt(2).flex_shrink_0()) { w,arrow =>
                    let _=el_icon(w,arrow,ICON_IDE_ARROW,10,if th.dark { c_rgb(0x505050) } else { th.ink_faint });
                };
            };
        } else {
            // Align the Latin cap height with the surrounding CJK labels.
            let latin=id==SET_BETA;
            let _=u.child(row,kgpui::div(uid()).flex_1().min_w(0).mb(if latin { 0.5 } else { 0 })
                .text_size(14).font_weight(if selected { 500 } else { 418 }).text_color(fg)
                .letter_spacing(if latin { -0.30 } else { NAV_LETTER_SPACING }).text_left().truncate(),label);
        }
    };
}

fn settings_search(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let open=app.palette_open && app.picker==Picker.Settings;
    let button=kgpui::div(SETTINGS_SEARCH).flex_row().items_center().gap(8).w_full().min_w(0).h(32).pl(8).pr(6).rounded(8)
        .bg(settings_surface(th)).border_1().border_color(if open { th.focus_ring } else { th.border })
        .hover(th.pill_hover).pressed(th.pill_pressed).accessible(kgpui::Role.Button).aria_expanded(open).on_click(ACT_OPEN_PALETTE);
    let _=ui.container(parent,button,"Search Settings") { u,row =>
        let _=u.aria_keyshortcuts(row,"Meta+K");
        let _=el_icon(u,row,ICON_SEARCH,16,if th.dark { c_rgb(0xacacac) } else { th.ink_muted });
        let _=el_label_grow(u,row,tr(app.zh_locale,"搜索设置","Search Settings"),14,search_hint_ink(th),500,NAV_LETTER_SPACING);
    };
}

fn settings_nav(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,active:i64) {
    let _=ui.container(parent,kgpui::div(SETTINGS_SCROLL).track_scroll().flex_col().flex_1().min_h(0).w_full()
        .px(8).pb(16).gap(12).overflow_hidden().accessible(kgpui::Role.TabList),"Settings") { u,sc =>
        for group in 0..3 {
            let label=settings_group(app.zh_locale,group);
            let _=u.container(sc,kgpui::div(uid()).flex_col().w_full().gap(1).flex_shrink_0().accessible(kgpui::Role.Group),label) { v,list =>
                for page in settings_pages {
                    if page.group!=group || settings_parent(page.id)!=page.id { continue; }
                    settings_nav_row(v,list,th,page.icon,tr(app.zh_locale,page.cn,page.en),page.id,settings_parent(active)==page.id,page.ax);
                }
                if group==2 {
                    settings_nav_row(v,list,th,ICON_BOOK,tr(app.zh_locale,"文档","Documentation"),SET_GUIDE,false,"Settings: Documentation");
                }
            };
        }
    };
}

fn settings_project_links(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    if app.projects.len==0 { return; }
    settings_card_rows(ui,parent,th) { v,list =>
        var first=true;
        for proj in app.projects {
            if proj.id<0 || proj.id>=SET_LIMIT-SET_PROJECT { continue; }
            if !first { settings_divider(v,list,th); }
            first=false;
            let name=app.txt(proj.name);
            let row=setting_row(uid(),th).gap(8).hover(th.bg_hover).pressed(th.bg_active).on_click(SET_PROJECT+proj.id);
            let _=v.container(list,row,str("Settings Project: ",name)) { w,item =>
                let _=el_icon(w,item,ICON_FOLDER,16,th.ink_muted);
                let _=el_label_grow(w,item,name,14,th.ink_primary,418);
                let _=el_icon(w,item,ICON_CHEVRON_RIGHT,14,th.ink_muted);
            };
        }
    };
}

fn settings_compact_header(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let menu=settings_location.menu;
    let left:f32=if app.native_titlebar_active { 76 } else { 12 };
    let _=ui.container(parent,kgpui::div(ID_TITLE_DRAG).flex_row().items_center().w_full().min_w(0)
        .pl(left).pr(12).h(HEADER_H).gap(6).flex_shrink_0().bg(th.bg_shell).border_b_1().border_color(th.border_subtle)) { u,bar =>
        let _=el_icon_btn(u,bar,ICON_CLOSE,th,SET_CLOSE,false,28,14,"Back to App",SETTINGS_BACK);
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

fn settings_sidebar(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32,traffic:bool,active:i64,radius:f32) {
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w(width).h_full().min_h(0).flex_shrink_0()
        .rounded_l(radius).bg(if th.dark { c_rgb(0x101010) } else { th.bg_shell }).accessible(kgpui::Role.Navigation),"Settings Navigation") { u,side =>
        let _=u.container(side,kgpui::div(uid()).flex_col().w_full().px(12).pt(if traffic { 44 } else { 12 }).pb(18).flex_shrink_0()) { v,top =>
            settings_search(v,top,app,th,width-24);
        };
        settings_nav(u,side,app,th,active);
    };
}

fn cli_status_label(rt:DetectedRuntime,zh:bool) -> const u8[:] {
    if rt.cli_status==CliStatus.Installing { return tr(zh,"安装中…","Installing…"); }
    if rt.bin_path.len==0 { return tr(zh,"未安装","Not installed"); }
    match rt.cli_status {
        SigningIn => tr(zh,"等待授权","Awaiting sign-in"),
        SignedIn => tr(zh,"已登录","Signed in"),
        SignedOut => tr(zh,"未登录","Signed out"),
        Failed => tr(zh,"未能验证","Unverified"),
        _ => tr(zh,"检查中…","Checking…"),
    }
}

fn settings_cli_button(ui:kgpui::Elements&,parent:i64,rt:DetectedRuntime,zh:bool,th:Theme,needs_model:bool) {
    let b=rt.backend_id;
    let installing=rt.cli_status==CliStatus.Installing;
    let action=if installing { CLI_CANCEL } else if rt.bin_path.len==0 { CLI_INSTALL } else if rt.cli_status==CliStatus.SigningIn { CLI_CANCEL }
        else if rt.cli_status==CliStatus.SignedIn { CLI_CHECK }
        else if rt.cli_status==CliStatus.SignedOut || rt.cli_status==CliStatus.Failed { CLI_LOGIN } else { 0 };
    let enable=action==CLI_CHECK && needs_model;
    let integrated=action==CLI_INSTALL && provider_installer(b).len>0;
    let title=if integrated { tr(zh,"安装并登录","Install and sign in") }
        else if action==CLI_INSTALL { tr(zh,"安装指南","Install guide") } else if action==CLI_CANCEL { tr(zh,"取消","Cancel") }
        else if enable { tr(zh,"启用","Enable") } else if action==CLI_CHECK { tr(zh,"刷新","Refresh") }
        else if action==0 { tr(zh,"检查中","Checking") } else { tr(zh,"一键登录","Sign in") };
    let ax=if installing { "Cancel installation of " } else if integrated { "Install and sign in to " } else if action==CLI_INSTALL { "Install " } else if action==CLI_CANCEL { "Cancel sign-in to " }
        else if enable { "Enable " } else if action==0 { "Checking sign-in to " }
        else if action==CLI_CHECK { "Check sign-in to " } else { "Sign in to " };
    let _=el_pill_btn(ui,parent,title,if action==CLI_INSTALL && !integrated { ICON_EXTERNAL_LINK } else { 0 },th,
        if action>0 { action+b } else { 0 },false,false,26,str(ax,backend_name(b)));
}

fn settings_models(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let zh=app.zh_locale;
    let b=settings_backend(app);
    let dirty=settings_dirty(app);
    settings_location.models.query=ed_settings_model.revision;
    settings_location.models.prefs=app.model_prefs.revision;
    settings_location.models.codex=app.codex_models.revision;
    settings_location.models.claude=app.claude_models.revision;
    settings_location.models.grok=app.grok_models.revision;
    settings_model_defaults(ui,parent,app,th,width);
    // Keep first-time setup in view until at least one provider is usable.
    var configured=false;
    for provider in 0..BACKEND_COUNT {
        if (provider<5 && provider_key_for_backend(app,provider).len>0) || model_provider_verified(app,provider) {
            configured=true;
            break;
        }
    }
    if configured {
        settings_model_list(ui,parent,app,th,width);
        settings_api_cards(ui,parent,app,th);
    }
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).gap(8)) { u,section =>
        let _=u.container(section,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).gap(8).pl(4)) { v,bar =>
            let _=el_label_grow(v,bar,tr(zh,"模型服务商","Model providers"),13,th.ink_secondary,500);
            let _=el_pill_btn(v,bar,tr(zh,"重新扫描","Rescan"),ICON_REFRESH,th,if dirty || provider_login_busy() { 0 } else { ACT_REFRESH_PROVIDERS },
                false,false,28,"Rescan Providers",SETTINGS_FRAME+3);
        };
        if app.runtimes.len==0 {
            let _=el_text(u,section,tr(zh,"尚无扫描结果。","No scan results yet."),13,th.ink_muted);
        } else {
            let _=u.container(section,settings_card(th).p(4).accessible(kgpui::Role.RadioGroup),"AI Providers") { v,card =>
                for i in app.runtimes.len {
                    let rt=app.runtimes[i];
                    let chosen=rt.backend_id==b;
                    let prov=backend_to_provider(rt.backend_id);
                    let label=app.txt(rt.name);
                    let state=if rt.backend_id<=4 {
                        if rt.available { tr(zh,"已配置密钥","Key configured") } else { tr(zh,"需要密钥","Key required") }
                    } else if rt.backend_id==5 {
                        if rt.available { tr(zh,"在线","Online") } else { tr(zh,"离线","Offline") }
                    } else { cli_status_label(rt,zh) };
                    if i>0 { settings_divider(v,card,th); }
                    // A rectangular overflow clip cannot mask a child hover
                    // at the rounded card edge. Inset every interactive row.
                    let cli=provider_login_backend(rt.backend_id);
                    let _=v.container(card,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).gap(6).pr(if cli { 6 } else { 0 })) { x,line =>
                        var el=setting_row(SET_MODELS+10+rt.backend_id,th).flex_1().gap(10).px(8).py(10).rounded(12)
                            .accessible(kgpui::Role.RadioButton,if chosen { 1 } else { 0 });
                        if chosen && settings_location.target!=el.id { el=el.bg(th.bg_active); }
                        if !chosen && dirty { el.disabled=true; el=el.opacity(0.55); }
                        else { el=el.hover(th.bg_hover).pressed(th.bg_active).on_click(if chosen { SET_MODELS+2 } else { ACT_SET_BACKEND_BASE+rt.backend_id }); }
                        let _=x.container(line,el,str("Select Provider: ",label)) { w,row =>
                            let _=w.aria_description(row,state);
                            let _=el_icon(w,row,provider_icon(prov),16,provider_color(prov,th));
                            if width<390 { setting_text(w,row,label,state,th); }
                            else {
                                let _=el_label_grow(w,row,label,14,th.ink_primary);
                                let _=el_nowrap(w,row,state,12,if rt.available && (!cli || rt.cli_status==CliStatus.SignedIn) { th.ready } else { th.ink_muted });
                            }
                            if chosen { let _=el_icon(w,row,ICON_CHECK,14,th.ink_primary); }
                            else { let _=w.child(row,kgpui::div(uid()).size(14).flex_shrink_0()); }
                        };
                        if cli { settings_cli_button(x,line,rt,zh,th,provider_cli_needs_model(app,rt.backend_id)); }
                    };
                }
            };
            let _=el_text(u,section,tr(zh,"在浏览器授权后即可使用 CLI 模型。已在终端登录？点击「启用」。如需设为默认，请选择服务商并保存。","Sign in through your browser to use a CLI model. Already signed in from Terminal? Click Enable. Select and save a provider to make it the default."),12,th.ink_muted,400,false);
        }
    };
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).gap(8)) { u,section =>
        settings_caption(u,section,str(backend_name(b),tr(zh," 配置"," Configuration")),th);
        settings_card_rows(u,section,th,"Provider configuration",kgpui::Role.Form) { v,card =>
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
                let _=v.container(card,setting_row(id,th,stack).rounded(16)) { w,row =>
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
    if !configured {
        settings_model_list(ui,parent,app,th,width);
        settings_api_cards(ui,parent,app,th);
    }
    settings_terminal_clis(ui,parent,app,th);
}

fn settings_terminal_clis(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let zh=app.zh_locale;
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).gap(8)) { u,section =>
        settings_caption(u,section,tr(zh,"终端 CLI","Terminal CLIs"),th);
        settings_card_rows(u,section,th,"Terminal CLIs",kgpui::Role.List) { v,card =>
            var first=true;
            for slot in adapter_ids.len {
                let id=adapter_ids[slot];
                let i=adapter_index(app,id);
                if i<0 { continue; }
                let ad=app.cli_adapters[i];
                let name=app.txt(ad.name);
                let installing=slot==adapter_active;
                let guide=!ad.available && adapter_guide(id).len>0;
                let button=if installing { tr(zh,"取消","Cancel") } else if ad.available { tr(zh,"打开","Open") }
                    else if guide { tr(zh,"安装指南","Install guide") } else { tr(zh,"安装","Install") };
                let action=if installing { ADAPTER_CANCEL+slot } else if ad.available { ADAPTER_OPEN+slot }
                    else if adapter_active>=0 { 0 } else { ADAPTER_INSTALL+slot };
                if !first { settings_divider(v,card,th); }
                first=false;
                let _=v.container(card,setting_row(uid(),th).gap(8),name) { w,row =>
                    let _=el_label_grow(w,row,name,14,th.ink_primary);
                    if installing { let _=el_nowrap(w,row,tr(zh,"正在安装…","Installing…"),12,th.ink_muted); }
                    let _=el_pill_btn(w,row,button,if guide { ICON_EXTERNAL_LINK } else { 0 },th,action,false,false,26,
                        str(button," ",name));
                };
            }
        };
        let _=el_text(u,section,tr(zh,"按需安装，首次安装会下载共享的 Node.js。打开后在独立终端登录和选择模型。手动安装后请重新扫描。",
            "Install individually. The first install downloads a shared Node.js runtime. Open a terminal to sign in and choose a model. Rescan after manual installs."),12,th.ink_muted,400,false);
    };
}

fn settings_provider_actions(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,inset:f32,offset:f32) {
    let zh=app.zh_locale;
    let b=settings_backend(app);
    let dirty=settings_dirty(app);
    let ready=backend_is_ready(app,b) && (b<6 || usable_model_id(app,b,configured_model(app,b)));
    let valid=settings_provider_valid(b);
    let selection=b!=app.provider_cfg.active_backend;
    let can_test=ready && !dirty && !selection && valid && find_worktree_idx(app,app.active_worktree_id)>=0;
    let hint=if !valid { tr(zh,"请输入模型 ID 和有效的 HTTPS 或本机服务地址。","Enter a model ID and a valid HTTPS or localhost endpoint.") }
        else if dirty { tr(zh,"修改尚未保存。请先保存或放弃修改，再切换服务或测试。","Save or discard changes before switching providers or testing.") }
        else if selection { tr(zh,"保存后将此服务商设为默认。","Save to use this provider by default.") }
        else if !can_test { tr(zh,"需要可用的模型服务和工作区才能测试。","Testing requires a configured provider and an open workspace.") }
        else { tr(zh,"测试会新建对话并发送一条测试消息。","Testing sends one message in a new chat.") };
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).flex_shrink_0()
        .pl(inset+offset).pr(inset-offset).pt(10).pb(12).gap(8).items_center().border_t_1().border_color(th.border_subtle)
        .accessible(kgpui::Role.Group),"Provider actions") { u,bar =>
        let _=u.container(bar,kgpui::div(uid()).flex_col().w_full().max_w(680).min_w(0).gap(8)) { v,inner =>
            let _=el_text(v,inner,hint,12,th.ink_muted,400,false);
            let _=v.container(inner,kgpui::div(uid()).flex_row().flex_wrap().items_center().w_full().gap(8)) { x,actions =>
                let _=el_pill_btn(x,actions,tr(zh,"保存","Save"),ICON_CHECK,th,if valid && !provider_login_busy() { ACT_SAVE_PROVIDER_CFG } else { 0 },
                    true,false,28,"Save Config",SETTINGS_FRAME+4);
                if dirty || selection {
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
        let _=u.container(group,kgpui::div(uid()).flex_row().items_center().w_full().pl(4).gap(8)) { v,bar =>
            let _=el_label_grow(v,bar,str(tr(zh,"本地终端运行中","Running Terminals"),"  ",live_terminal_count(app)),12,th.ink_secondary,500);
            let _=el_pill_btn(v,bar,tr(zh,"打开终端","Open Terminal"),ICON_TERMINAL,th,if has_workspace { ACT_APPS_SELECT_BASE+3 } else { 0 },
                true,false,28,"Open Terminal",SET_EDITOR+3);
        };
        settings_card_rows(u,group,th) { v,card =>
            var first=true;
            let tab=apps_find_tab_of_kind(app,PaneKind.Terminal);
            let panel_key=if tab>=0 { selected_shell(app,app.tabs[tab].id) } else { 0 };
            for t in app.terminals {
                if !t.attempted { continue; }
                let drawer=t.key<0 && t.key== -app.active_worktree_id && t.worktree_id==app.active_worktree_id;
                if !first { settings_divider(v,card,th); }
                first=false;
                let _=v.container(card,setting_row(uid(),th).gap(10)) { w,row =>
                    let _=el_status_dot(w,row,if t.running { AgentStatus.Ready } else { AgentStatus.Idle },th);
                    let kind=if t.key<0 { tr(zh,"悬浮终端","Drawer") } else { "zsh" };
                    let state=if t.running { str("PID ",t.child_pid," · ",t.cols," × ",t.rows) } else { str(tr(zh,"已退出","Exited")) };
                    setting_text(w,row,str(kind," · ",state),t.cwd_bytes,th);
                    // These actions can only focus the current workspace's drawer or selected shell.
                    if t.running && t.worktree_id==app.active_worktree_id && (drawer || (panel_key>0 && t.key==panel_key)) {
                        let act=if drawer { ACT_TOGGLE_FLOATING_TERM } else { ACT_APPS_SELECT_BASE+3 };
                        let _=el_icon_btn(w,row,ICON_ARROW_RIGHT,th,act,false,28,14,"Go to terminal");
                    }
                };
            }
            if first {
                let _=v.container(card,setting_row(uid(),th)) { w,item =>
                    let hint=if has_workspace { tr(zh,"打开应用面板中的终端后可在此查看运行状态。","Open Terminal in the Apps panel to see active shells here.") }
                        else { tr(zh,"请先打开本地文件夹。","Open a local folder first.") };
                    setting_text(w,item,tr(zh,"暂无运行中的终端","No running terminals"),hint,th);
                };
            }
        };
    };
}

fn settings_shortcuts(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    settings_card_rows(ui,parent,th,"Keyboard Shortcuts",kgpui::Role.List) { u,list =>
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
    settings_card_rows(ui,parent,th) { u,card =>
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

fn settings_content(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,page:SettingsPage,project:i64,width:f32,single:bool) {
    let inset:f32=if single || width<500 { 16 } else { 32 };
    let column=min(680.0,width-2*inset);
    // On wide dialogs, center the capped column relative to the outside
    // edge of the sidebar. The inset frame contributes one point.
    let offset:f32=if !single && column==680 { 1 } else { 0 };
    let title=if project>=0 { app.txt(app.projects[project].name) } else { tr(app.zh_locale,page.cn,page.en) };
    let models=project<0 && page.id==SET_MODELS;
    // The frame owns the canvas. Rectangular scissoring cannot clip a
    // second panel or footer fill to the two rounded right corners.
    let _=ui.container(parent,kgpui::div(uid()).flex_col().flex_1().min_w(0).min_h(0).overflow_hidden()
        .accessible(kgpui::Role.TabPanel),title) { u,panel =>
        let _=u.container(panel,kgpui::div(SETTINGS_BODY).track_scroll(app.settings_scroll).flex_col().items_center().flex_1()
            .min_w(0).min_h(0).pl(inset+offset).pr(inset-offset).pt(if single { 20 } else { 48 }).pb(if models { 20 } else { 48 }).overflow_hidden()) { v,scroll =>
            let _=v.container(scroll,kgpui::div(SETTINGS_COLUMN).flex_col().w_full().max_w(680).min_w(0).flex_shrink_0().gap(20)
                .opacity(0.86+app.motion.cur_view_fade*0.14)) { w,content =>
                let _=w.child(content,kgpui::div(uid()).w_full().min_w(0).text_left().text_color(th.ink_primary)
                    .pl(8).text_size(17).line_height(24).font_weight(500).truncate().accessible(kgpui::Role.Heading).aria_level(1),title);
                let _=w.container(content,kgpui::div(uid()).flex_col().w_full().min_w(0).flex_shrink_0().gap(28)) { x,groups =>
                    if project>=0 { settings_project(x,groups,app,th,app.projects[project]); }
                    else if page.id==SET_GENERAL { settings_general(x,groups,app,th,column); }
                    else if page.id==SET_REMOTE { settings_remote(x,groups,app,th,column); }
                    else if page.id==SET_INTELLIGENCE {
                        settings_intelligence(x,groups,app,th,column);
                        settings_project_links(x,groups,app,th);
                    }
                    else if page.id==SET_USAGE { settings_usage(x,groups,app,th,column); }
                    else if page.id==SET_BETA { settings_beta(x,groups,app,th,column); }
                    else if page.id==SET_CONVERSATIONS {
                        settings_switches(x,groups,app,th,SET_CHAT);
                        settings_card_rows(x,groups,th) { a,card =>
                            let _=a.container(card,setting_row(uid(),th)) { b,row =>
                                setting_text(b,row,tr(app.zh_locale,"语音聊天","Voice chat"),"",th);
                                settings_link(b,row,th,tr(app.zh_locale,"语音设置","Voice settings"),SET_VOICE,"Chat voice settings");
                            };
                        };
                    }
                    else if page.id==SET_MODELS { settings_models(x,groups,app,th,column); }
                    else if page.id==SET_VOICE { settings_voice(x,groups,app,th,column<=500); }
                    else if page.id==SET_EDITOR {
                        settings_switches(x,groups,app,th,SET_EDITOR);
                        settings_terminals(x,groups,app,th);
                    }
                    else if page.id==SET_KEYS { settings_shortcuts(x,groups,app,th,column); }
                    else { settings_switches(x,groups,app,th,page.id); }
                };
            };
        };
        if models { settings_provider_actions(u,panel,app,th,inset,offset); }
    };
}

let SETTINGS_BODY:i64=95000964;
let SETTINGS_DIM:i64=95000965;

fn build_settings_shell(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,eff:EffectiveLayout) {
    let page=settings_current_page(app);
    let project=if page.id==SET_GENERAL && settings_location.target>=SET_PROJECT {
        find_project_idx(app,settings_location.target-SET_PROJECT)
    } else { -1 };
    let active=if project>=0 { settings_location.target } else { page.id };
    let single=app.viewport_w<636;
    let sidebar:f32=if single { 0 } else { 240 };
    let floating=app.viewport_w>=684;
    let w=if floating { min(1200.0,app.viewport_w-48.0) } else { app.viewport_w };
    let h=if floating { min(800.0,app.viewport_h-48.0) } else { app.viewport_h };
    let x=(app.viewport_w-w)*0.5;
    let y=(app.viewport_h-h)*0.5;
    let traffic=app.native_titlebar_active && x<76 && y<38;
    let _=ui.child(parent,kgpui::div(SETTINGS_DIM).absolute().left(0).top(0).size_full()
        .bg(c_rgba(0x000000,0.42)).on_click(SET_CLOSE,false),"","Dismiss settings");
    var frame=kgpui::div(SETTINGS_FRAME).absolute().top(y).left(x).w(w).h(h).min_h(0).min_w(0).overflow_hidden()
        .bg(settings_canvas(th)).track_pointer().accessible(kgpui::Role.Dialog);
    let radius:f32=20;
    if floating { frame=frame.rounded(radius).border_1().border_color(settings_stroke(th)); }
    frame=if single { frame.flex_col() } else { frame.flex_row() };
    let _=ui.container(parent,frame,tr(app.zh_locale,"设置","Settings")) { v,shell =>
        if single {
            settings_compact_header(v,shell,app,th);
            if settings_location.menu { settings_nav(v,shell,app,th,active); return; }
        } else { settings_sidebar(v,shell,app,th,sidebar,traffic,active,if floating { radius-1 } else { 0 }); }
        settings_content(v,shell,app,th,page,project,w-sidebar-(if floating { 2 } else { 0 }),single);
        if !single {
            let close=kgpui::div(SETTINGS_BACK).absolute().top(12).right(12).w(28).h(28).rounded_full().border_1()
                .border_color(th.border).bg(settings_surface(th)).hover(th.bg_hover).pressed(th.bg_active)
                .items_center().justify_center().on_click(SET_CLOSE);
            let _=v.container(shell,close,"Back to App") { a,btn =>
                let _=a.aria_keyshortcuts(btn,"Escape");
                let _=el_icon(a,btn,ICON_CLOSE,14,th.ink_muted);
            };
        }
    };
    if page.id==SET_MODELS { settings_model_popup(ui,parent,app,th); }
}

fn update_label(zh:bool) -> const u8[:] {
    match updates.stage {
        Checking => tr(zh,"检查中…","Checking…"),
        Downloading => tr(zh,"下载中…","Downloading…"),
        Verifying => tr(zh,"验证中…","Verifying…"),
        Ready => tr(zh,"重启以更新","Restart to Update"),
        Installing => tr(zh,"正在重启…","Restarting…"),
        Idle => if updates.error==UpdateError.None { tr(zh,"检查更新","Check for Updates") } else { tr(zh,"重试","Retry") },
        Available => if updates.error==UpdateError.None { tr(zh,"更新","Update") } else { tr(zh,"重试","Retry") },
        Current => tr(zh,"更新","Update"),
    }
}
fn update_description(zh:bool) -> u8[>..] {
    match updates.error {
        None => {},
        Network => { return str(tr(zh,"无法连接更新服务，请检查网络后重试","Could not reach the update service. Check your connection and retry.")); },
        Timeout => { return str(tr(zh,"更新请求超时，请重试","The update request timed out. Try again.")); },
        Missing => { return str(tr(zh,"该版本的更新包不可用，请重新检查更新","The update package is unavailable. Check for updates again.")); },
        ReadOnly => { return str(tr(zh,"请将 Kgame 移至可写的应用程序文件夹后重试","Move Kgame to a writable Applications folder and retry.")); },
        Invalid => { return str(tr(zh,"更新未通过验证，原版本已保留","Update verification failed. Your current version is unchanged.")); },
        Busy => { return str(tr(zh,"另一项更新正在进行，请稍后重试","Another update is in progress. Try again shortly.")); },
        Work => { return str(tr(zh,"请先结束正在进行的任务或语音会话","Finish active tasks or voice sessions before restarting.")); },
        Terminal => { return str(tr(zh,"请先关闭运行中的终端","Close running terminal sessions before restarting.")); },
        Draft => { return str(tr(zh,"请先处理草稿并保存更改","Save changes and finish drafts before restarting.")); },
        Save => { return str(tr(zh,"设置保存失败，已取消重启","Restart cancelled because settings could not be saved.")); },
        Failed => { return str(tr(zh,"无法完成更新，请重试","Could not finish updating. Try again.")); },
    }
    str("")
}
fn settings_update_button(w:kgpui::Elements&,row:i64,th:Theme,zh:bool) {
    let current=updates.stage==UpdateStage.Current;
    let busy=update_running();
    let label=update_label(zh);
    let ax=if current || updates.stage==UpdateStage.Idle { "Check for Updates" }
        else if updates.stage==UpdateStage.Ready { "Restart to Update" }
        else if busy { update_label(false) } else { "Download Update" };
    let muted=current || busy;
    let bg=if muted { if th.dark { c_rgb(0x2c2c2c) } else { th.bg_hover } } else { th.ink_primary };
    let ink=if current { if th.dark { c_rgb(0x757575) } else { th.ink_muted } }
        else if busy { th.ink_secondary } else { th.popover };
    var btn=kgpui::div(SET_UPDATE).flex_row().items_center().justify_center().gap(6).flex_shrink_0()
        .h(28).px(11).rounded(8).bg(bg).accessible(kgpui::Role.Button);
    if zh && (current || updates.stage==UpdateStage.Available) { btn=btn.px(0).w(49.5); }
    if busy { btn.busy=true; btn.disabled=true; }
    else {
        btn=btn.on_click(SET_UPDATE);
        if !current {
            btn=btn.hover(if th.dark { c_rgb(0xe2e2e2) } else { c_rgb(0x333333) })
                .pressed(if th.dark { c_rgb(0xcecece) } else { c_rgb(0x444444) });
        }
    }
    let _=w.container(row,btn,ax) { x,button =>
        if busy { let _=el_spinner(x,button,11,ink,SPINNER_UPDATE); }
        let _=el_nowrap(x,button,label,14,ink,448);
    };
}
