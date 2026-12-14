namespace kwrok;
import kgpui;
import std;

fn build_page_header(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, eff: EffectiveLayout,
                     title: const u8[:], subtitle: const u8[:]) {
    let pl_inset: f32 = if eff.traffic_in_center { 80.0 } else { 14.0 };
    let _ = ui.container(parent, kgpui::div(if eff.traffic_in_center { ID_TITLE_DRAG } else { uid() })
        .flex_row().items_center().justify_between().w_full().h(TABBAR_H).pl(pl_inset).pr(12).gap(8).flex_shrink_0().overflow_hidden()
        .bg(th.bg_background).border_b_1().border_color(th.strip_border)) { u, hdr =>
        let _ = u.container(hdr, kgpui::div(uid()).flex_row().items_center().gap(8).flex_1().min_w(0)) { u2, l =>
            if eff.left_w < 4.0 {
                let _ = el_icon_btn(u2, l, ICON_SIDEBAR_LEFT, th, ACT_TOGGLE_SIDEBAR, false, 24, 15, "Toggle Left Sidebar");
            }
            let _ = el_icon_btn(u2, l, ICON_CLOSE, th, ACT_NAV_WORKSPACE, false, 24, 12, "Close Page");
            let _ = el_nowrap(u2, l, title, FS_BODY, th.ink_primary, 600);
            if !eff.compact && subtitle.len > 0 {
                let _ = el_label_grow(u2, l, subtitle, FS_SMALL, th.ink_faint, 400);
            }
        };
        let _ = el_pill_btn(u, hdr, tr(app.zh_locale, "返回工作台", "Back to Workbench"), ICON_KWROK, th, ACT_NAV_WORKSPACE, false, false, 24, "Back to Workbench");
    };
}

// Verbatim Orca Settings Shell (`SettingsSidebar.tsx` + `main.css:2047-2069`):
// Left: 256px `SettingsSidebar` sitting directly on `--worktree-sidebar` (#2a2a2a / #f5f5f5)
// Right: `[data-settings-card]` floating rounded card (`rounded-md`, `border-sidebar-border`, `bg-background`)!
fn build_settings_nav_row(ui: kgpui::Elements&, parent: i64, icon_id: i64, label: const u8[:], active: bool, th: Theme, action: i64, ax_name: const u8[:] = "") {
    let nm = if ax_name.len > 0 { ax_name } else { label };
    var row_el = kgpui::div(uid())
        .flex_row().items_center().gap(8).w_full().h(34).px(10).rounded(R_MD).overflow_hidden()
        .bg(if active { th.bg_active } else { rgba(0, 0, 0, 0) })
        .hover(th.bg_hover).pressed(th.bg_active)
        .accessible(kgpui::Role.Tab).aria_selected(active)
        .on_click(action);
    let _ = ui.container(parent, row_el, nm) { u, row =>
        let _ = el_icon(u, row, icon_id, 17, if active { th.ink_primary } else { th.ink_muted });
        let _ = el_label_grow(u, row, label, FS_BODY, if active { th.ink_primary } else { th.ink_secondary }, if active { 600 } else { 400 });
    };
}

fn chat_setting_text(ui:kgpui::Elements&,parent:i64,title:const u8[:],description:const u8[:],th:Theme,compact:bool) {
    var el=kgpui::div(uid()).flex_col().min_w(0).gap(3);
    el=if compact { el.w_full() } else { el.flex_1() };
    let _=ui.container(parent,el) { u,body =>
        let _=el_text(u,body,title,14,th.ink_primary,500,false);
        if description.len>0 { let _=el_text(u,body,description,13,th.ink_muted,400,false); }
    };
}
fn chat_setting_row(compact:bool,th:Theme) -> kgpui::Element {
    let el=kgpui::div(uid()).w_full().min_w(0).py(14).border_b_1().border_color(th.border_subtle);
    if compact { el.flex_col().gap(10) } else { el.flex_row().items_center().gap(22) }
}
fn voice_segments(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,lang:bool,compact:bool) {
    let count=if lang { 3 } else { 4 };
    let base=if lang { ACT_VOICE_LANG } else { ACT_VOICE_SPEED };
    let selection=if lang { app.chat.language } else { app.chat.speed };
    let labels=[tr(app.zh_locale,"跟随界面","Auto"),tr(app.zh_locale,"中文","Chinese"),tr(app.zh_locale,"英语","English")];
    let ax=["Follow interface language","Chinese","English"];
    var el=kgpui::div(uid()).flex_row().h(32).p(2).rounded(9).bg(th.bg_surface).flex_shrink_0().accessible(kgpui::Role.RadioGroup);
    el=if compact { el.w_full() } else { el.w(244) };
    let _=ui.container(parent,el,if lang { "Voice language" } else { "Speech rate" }) { u,strip =>
        for i in count {
            let chosen=i==selection;
            let name=if lang { labels[i] } else { voice_speed_label(i) };
            let _=u.container(strip,kgpui::div(74100000+base+i).flex_row().items_center().justify_center().flex_1().min_w(0).h_full().rounded(7)
                .bg(if chosen { th.bg_tab_active } else { rgba(0,0,0,0) })
                .hover(if chosen { th.bg_tab_active } else { th.bg_hover }).pressed(th.bg_active)
                .accessible(kgpui::Role.RadioButton,if chosen { 1 } else { 0 }).on_click(base+i),
                str(if lang { "Voice language " } else { "Speech rate " },if lang { ax[i] } else { name })) { v,choice =>
                let _=el_nowrap(v,choice,name,13,if chosen { th.ink_primary } else { th.ink_muted },if chosen { 500 } else { 400 });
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
    let _=ui.container(parent,chat_setting_row(false,th)) { u,row =>
        let detail=if app.submit_with_mod { tr(zh,"按 ⌘ Enter 发送，按 Enter 换行。","Press ⌘ Enter to send. Enter adds a new line.") }
            else { tr(zh,"按 Enter 发送，按 Shift Enter 换行。","Press Enter to send. Shift Enter adds a new line.") };
        chat_setting_text(u,row,tr(zh,"使用 ⌘ Enter 提交","Use ⌘ Enter to submit"),detail,th,false);
        let _=el_switch(u,row,app.submit_with_mod,th,ACT_MOD_SUBMIT,"Use Command Enter to submit",app.chat.submit_motion,74100000+ACT_MOD_SUBMIT);
    };
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).pt(8)) { u,section =>
        let _=u.child(section,kgpui::div(uid()).w_full().text_left().text_size(15).line_height(22).font_weight(600).text_color(th.ink_primary)
            .accessible(kgpui::Role.Heading),tr(zh,"语音与听写","Voice & Dictation"));
        let _=u.container(section,chat_setting_row(compact,th)) { v,row =>
            let detail=if count>0 { str(count,tr(zh," 个本机可用音色"," voices installed on this Mac")) }
                else { str(tr(zh,"此语言暂无已安装的音色。","No voices installed for this language.")) };
            chat_setting_text(v,row,tr(zh,"智能体音色","Agent voice"),detail,th,compact);
            let name=if count==0 { tr(zh,"不可用","Unavailable") } else if app.chat.voice<0 { tr(zh,"默认音色","Default voice") } else { voice_label(app.chat.voice) };
            var picker=kgpui::div(74100000+ACT_VOICE_PICKER).flex_row().items_center().h(30).px(10).gap(6).rounded(8)
                .flex_shrink_0().bg(th.bg_surface).hover(th.bg_hover).pressed(th.bg_active).border_1().border_color(th.border)
                .accessible(kgpui::Role.Button).aria_expanded(app.chat.picker);
            picker=if compact { picker.w_full() } else { picker.w(244) };
            let _=v.container(row,el_maybe_click(picker,if count>0 { ACT_VOICE_PICKER } else { 0 }),"Choose installed voice") { w,button =>
                let _=el_label_grow(w,button,name,13,th.ink_primary);
                let _=el_icon(w,button,if app.chat.picker { ICON_CLOSE } else { ICON_CHEVRON_DOWN },13,th.ink_muted);
            };
        };
        if app.chat.picker && count>0 { voice_options(u,section,app,th,count); }
        let _=u.container(section,chat_setting_row(compact,th)) { v,row =>
            chat_setting_text(v,row,tr(zh,"语速","Speech rate"),"",th,compact);
            voice_segments(v,row,app,th,false,compact);
        };
        let _=u.container(section,chat_setting_row(compact,th)) { v,row =>
            chat_setting_text(v,row,tr(zh,"语音语言","Voice language"),
                tr(zh,"默认使用界面语言。","Auto follows your interface language."),th,compact);
            voice_segments(v,row,app,th,true,compact);
        };
        let _=u.container(section,kgpui::div(uid()).flex_row().w_full().min_w(0).pt(15).gap(8).items_start()) { v,info =>
            let _=el_icon(v,info,ICON_SHIELD,15,th.ink_muted);
            let _=v.child(info,kgpui::div(uid()).flex_1().min_w(0).text_size(13).line_height(19).text_color(th.ink_muted).whitespace_normal(),
                tr(zh,"朗读仅使用这台 Mac 上已安装的 Apple 音色。更改设置不会启用麦克风、播放声音或向模型发送内容。",
                "Speech uses Apple voices installed on this Mac. Changing these settings won’t activate the microphone, play audio or send text to a model."));
        };
    };
}

fn build_settings_shell(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, eff: EffectiveLayout) {
    // 1. Verbatim `SettingsSidebar` (256px on `--worktree-sidebar`, NO right border!)
    if eff.left_w >= 4.0 {
        let _ = ui.container(parent, kgpui::div(uid())
            .flex_col().w(eff.left_w).h_full().flex_shrink_0().overflow_hidden()
            .bg(th.bg_shell)) { u, sb =>
            // Top traffic-light titlebar drag strip (`36px`)
            let _ = u.child(sb, kgpui::div(if eff.traffic_in_sidebar { ID_TITLE_DRAG } else { uid() }).w_full().h(HEADER_H).flex_shrink_0());

            // `h-12` Back to app row (`SettingsSidebar.tsx:237-249`)
            let _ = u.container(sb, kgpui::div(uid()).flex_row().items_center().w_full().h(42).px(12).flex_shrink_0()) { u2, top =>
                let _ = u2.container(top, kgpui::div(uid())
                    .flex_row().items_center().gap(8).w_full().h(32).px(10).rounded(R_SM)
                    .hover(th.bg_hover).on_click(ACT_NAV_WORKSPACE), "Back to App") { u3, back =>
                    let _ = el_icon(u3, back, ICON_ARROW_LEFT, 15, th.ink_muted);
                    let _ = el_nowrap(u3, back, tr(app.zh_locale, "返回应用", "Back to app"), FS_BODY, th.ink_secondary, 500);
                };
            };

            // Search settings capsule with ⌘K keycap
            let _ = u.container(sb, kgpui::div(uid()).w_full().px(12).pb(10).flex_shrink_0()) { u2, sw =>
                let _ = u2.container(sw, kgpui::div(uid())
                    .flex_row().items_center().justify_between().gap(6).w_full().h(30).pl(10).pr(6).rounded(R_MD)
                    .bg(th.bg_search_pill).border_1().border_color(th.border_subtle).hover(th.pill_hover).pressed(th.pill_pressed).on_click(ACT_OPEN_PALETTE), "Search Settings") { u3, sp =>
                    let _ = u3.container(sp, kgpui::div(uid()).flex_row().items_center().gap(7).flex_1().min_w(0)) { u4, l =>
                        let _ = el_icon(u4, l, ICON_SEARCH, 14, th.ink_faint);
                        let _ = el_label_grow(u4, l, tr(app.zh_locale, "搜索设置...", "Search settings..."), FS_SMALL, th.ink_faint, 500);
                    };
                    let _ = el_kbd(u3, sp, "⌘K", th);
                };
            };

            // Grouped Orca Settings Sections (`SettingsSidebar.tsx:301-385`)
            let _ = u.container(sb, kgpui::div(9001).track_scroll(app.sidebar_scroll)
                .flex_col().flex_1().min_h(0).w_full().px(12).pt(4).pb(16).gap(18).overflow_hidden()) { u2, sc =>
                // Group 1: Agents & Providers
                let _ = u2.container(sc, kgpui::div(uid()).flex_col().w_full().gap(2)) { u3, g1 =>
                    let _ = u3.container(g1, kgpui::div(uid()).px(12).pb(4)) { u4, gh =>
                        let _ = el_nowrap(u4, gh, tr(app.zh_locale, "智能体与引擎", "Agents & Models"), FS_SMALL, th.ink_faint, 500);
                    };
                    build_settings_nav_row(u3, g1, ICON_SPARKLES, "AI Providers", app.settings_section == SettingsSection.Providers, th, ACT_SETTINGS_SEC_BASE + 0, "Settings: AI Providers");
                    build_settings_nav_row(u3, g1, ICON_BRANCH, tr(app.zh_locale, "Kar 持久化存储", "Kar Store"), app.settings_section == SettingsSection.Worktrees, th, ACT_SETTINGS_SEC_BASE + 2, "Settings: Kar Store");
                    build_settings_nav_row(u3, g1, ICON_MOBILE, tr(app.zh_locale, "移动伴侣", "Mobile"), app.settings_section == SettingsSection.Mobile, th, ACT_SETTINGS_SEC_BASE + 5, "Settings: Mobile");
                };

                // Group 2: General
                let _ = u2.container(sc, kgpui::div(uid()).flex_col().w_full().gap(2)) { u3, g2 =>
                    let _ = u3.container(g2, kgpui::div(uid()).px(12).pb(4)) { u4, gh =>
                        let _ = el_nowrap(u4, gh, tr(app.zh_locale, "通用设置", "General"), FS_SMALL, th.ink_faint, 500);
                    };
                    build_settings_nav_row(u3, g2, ICON_SUN, tr(app.zh_locale, "外观与语言", "Appearance"), app.settings_section == SettingsSection.Appearance, th, ACT_SETTINGS_SEC_BASE + 1, "Settings: Appearance");
                    build_settings_nav_row(u3,g2,ICON_CHAT,tr(app.zh_locale,"聊天","Chat"),app.settings_section==SettingsSection.Chat,th,ACT_CHAT_SETTINGS,"Settings: Chat");
                    build_settings_nav_row(u3, g2, ICON_TERMINAL, tr(app.zh_locale, "PTY 终端", "Terminal"), app.settings_section == SettingsSection.Terminal, th, ACT_SETTINGS_SEC_BASE + 3, "Settings: Terminal");
                    build_settings_nav_row(u3, g2, ICON_SLIDERS, tr(app.zh_locale, "快捷键", "Keybindings"), app.settings_section == SettingsSection.Shortcuts, th, ACT_SETTINGS_SEC_BASE + 4, "Settings: Keybindings");
                };

                // Group 3: Projects (real loaded repositories!)
                let _ = u2.container(sc, kgpui::div(uid()).flex_col().w_full().gap(2)) { u3, g3 =>
                    let _ = u3.container(g3, kgpui::div(uid()).px(12).pb(4)) { u4, gh =>
                        let _ = el_nowrap(u4, gh, tr(app.zh_locale, "项目", "Projects"), FS_SMALL, th.ink_faint, 500);
                    };
                    for proj in app.projects {
                        build_settings_nav_row(u3, g3, ICON_FOLDER, app.txt(proj.name), false, th, ACT_NAV_WORKTREES, str("Settings Project: ", app.txt(proj.name)));
                    }
                };
            };
        };
    }

    // 2. Settings content pane: flush to top & right macOS window edges (zero 6px bezel conflict!),
    // clean 1px seam against SettingsSidebar and smooth 8px bottom-left curve into Status Bar.
    var card_el = kgpui::div(uid())
        .flex_col().flex_1().h_full().min_w(0).min_h(0).overflow_hidden()
        .bg(th.bg_background).border_color(th.border_subtle);
    if eff.left_w >= 4.0 { card_el = card_el.border_l_1(); }
    if app.show_status_bar {
        card_el = card_el.border_b_1();
        if eff.left_w >= 4.0 { card_el = card_el.rounded_bl(RADIUS_MD); }
    }

    let _ = ui.container(parent, card_el) { u, card =>
        // 48px Settings Header (`SettingsHeader` aligned across sidebar edge!)
        let sec_title = match app.settings_section {
            Providers => "AI Providers",
            Appearance => tr(app.zh_locale, "外观与语言", "Appearance"),
            Worktrees => tr(app.zh_locale, "Kar 持久化存储", "Kar Store"),
            Terminal => tr(app.zh_locale, "PTY 终端", "Terminal"),
            Shortcuts => tr(app.zh_locale, "快捷键", "Keybindings"),
            Chat => tr(app.zh_locale,"聊天","Chat"),
            Mobile => tr(app.zh_locale, "移动伴侣", "Mobile"),
        };
        let sec_sub = match app.settings_section {
            Providers => "~/.kwrok/providers.json",
            Appearance => "~/.kwrok/state.json",
            Worktrees => "~/.kar-k/k-v1",
            Terminal => "/bin/zsh -i",
            Shortcuts => "macOS Keymap",
            Chat => "",
            Mobile => "Local Companion TCP",
        };
        let _ = u.container(card, kgpui::div(if eff.traffic_in_center { ID_TITLE_DRAG } else { uid() })
            .flex_row().items_center().justify_between().w_full().h(48).pl(if eff.traffic_in_center { 80.0 } else { 24.0 }).pr(24).flex_shrink_0()
            .border_b_1().border_color(th.border_subtle)) { u2, hdr =>
            let _ = u2.container(hdr, kgpui::div(uid()).flex_row().items_center().gap(8)) { u3, l =>
                if eff.left_w < 4.0 {
                    let _ = el_icon_btn(u3, l, ICON_ARROW_LEFT, th, ACT_NAV_WORKSPACE, false, 24, 14, "Back to App");
                }
                let _ = el_nowrap(u3, l, sec_title, FS_TITLE, th.ink_primary, 600);
            };
            if eff.left_w<4 && app.settings_section!=SettingsSection.Chat {
                let _=el_icon_btn(u2,hdr,ICON_CHAT,th,ACT_CHAT_SETTINGS,false,28,16,"Settings: Chat");
            } else if sec_sub.len>0 { let _ = el_nowrap(u2, hdr, sec_sub, FS_XS, th.ink_faint, 400); }
        };

        // Centered max-w-[680px] Settings Content Column with smooth Codex entrance micro-lift!
        let vf = app.motion.cur_view_fade;
        let lift_y = (1.0 - vf) * 6.0;
        let _ = u.container(card, kgpui::div(9006).track_scroll(app.page_scroll)
            .flex_col().items_center().flex_1().w_full().min_w(0).min_h(0).px(24).pt(24.0 + lift_y).pb(24).opacity(0.86 + vf * 0.14).overflow_hidden()) { u2, sc =>
            let _ = u2.container(sc, kgpui::div(uid()).flex_col().w_full().max_w(680).min_w(0).gap(16)) { u3, content =>

                if app.settings_section == SettingsSection.Providers {
                    let cur_b = app.provider_cfg.active_backend;
                    let _ = u3.container(content, kgpui::div(uid()).flex_row().items_center().justify_between().w_full().min_w(0).gap(8)) { u4, hdr =>
                        let _ = el_label_grow(u4, hdr, tr(app.zh_locale, "选择模型服务", "Choose a provider"), FS_TITLE, th.ink_primary, 600);
                        let _ = el_pill_btn(u4, hdr, tr(app.zh_locale, "重新扫描", "Rescan"), ICON_REFRESH, th, ACT_REFRESH_PROVIDERS, false, false, 28, "Rescan Providers");
                    };

                    let _ = u3.container(content, kgpui::div(uid()).flex_col().w_full().min_w(0).rounded(12).overflow_hidden()
                        .bg(th.bg_surface).border_1().border_color(th.border_subtle)) { u4, rlist =>
                        for ri in app.runtimes.len {
                            let rt = app.runtimes[ri];
                            let selected = rt.backend_id == cur_b;
                            let prov = backend_to_provider(rt.backend_id);
                            let rt_ax = str("Select Provider: ", app.txt(rt.name));
                            if ri > 0 { let _ = u4.child(rlist, kgpui::div(uid()).w_full().h(1).bg(th.border_subtle)); }
                            let _ = u4.container(rlist, kgpui::div(uid())
                                .flex_row().items_center().justify_between().w_full().min_w(0).px(14).py(11).gap(10).overflow_hidden()
                                .bg(if selected { th.bg_active } else { rgba(0,0,0,0) })
                                .hover(th.bg_hover).pressed(th.bg_active).on_click(ACT_SET_BACKEND_BASE + rt.backend_id), rt_ax) { u5, row =>
                                let _ = u5.container(row, kgpui::div(uid()).flex_row().items_center().gap(9).flex_1().min_w(0)) { u6, l =>
                                    let _ = el_icon(u6, l, provider_icon(prov), 15, if rt.available { provider_color(prov, th) } else { th.ink_muted });
                                    let _ = el_nowrap(u6, l, app.txt(rt.name), FS_BODY, th.ink_primary, if selected { 600 } else { 500 });
                                    let _ = el_label_grow(u6, l, app.txt(rt.detail), FS_SMALL, th.ink_muted, 400);
                                };
                                let _ = u5.container(row, kgpui::div(uid()).flex_row().items_center().gap(8).flex_shrink_0()) { u6, r =>
                                    if rt.available {
                                        let _ = el_badge(u6, r, tr(app.zh_locale, "就绪", "Ready"), th.ready_bg, th.ready);
                                    }
                                    if selected {
                                        let _ = el_icon(u6, r, ICON_CHECK, 15, th.ink_primary);
                                    }
                                };
                            };
                        }
                    };

                    let _ = u3.container(content, kgpui::div(uid())
                        .flex_col().w_full().min_w(0).p(18).gap(11).rounded(R_XL).overflow_hidden()
                        .bg(th.bg_surface).border_1().border_color(th.border)) { u4, form =>
                        let _ = el_nowrap(u4, form, str(backend_name(cur_b), tr(app.zh_locale, " 配置", " Configuration")), FS_BODY, th.ink_primary, 600);

                        if cur_b <= 4 {
                            let _ = el_nowrap(u4, form, "API Key", FS_SMALL, th.ink_muted, 500);
                            let _ = el_editor_box(u4, form, ED_API_KEY, app, th, "sk-... / API Key (saved locally to ~/.kwrok/providers.json)", 34, FS_MONO, th.bg_background, true);
                        }

                        let _ = el_nowrap(u4, form, tr(app.zh_locale, "模型名称", "Model ID"), FS_SMALL, th.ink_muted, 500);
                        let _ = el_editor_box(u4, form, ED_MODEL, app, th, backend_default_model(cur_b), 34, FS_MONO, th.bg_background, true);

                        if cur_b < 4 || cur_b == 5 {
                            let _ = el_nowrap(u4, form, if cur_b == 5 { "Ollama Base URL" } else { tr(app.zh_locale, "自定义 Base URL（可选，留空使用官方地址）", "Custom Endpoint URL (optional — leave blank for official API)") }, FS_SMALL, th.ink_muted, 500);
                            let _ = el_editor_box(u4, form, ED_BASE_URL, app, th, if cur_b == 5 { "http://127.0.0.1:11434" } else { "https://..." }, 34, FS_MONO, th.bg_background, true);
                        }

                        let _ = u4.container(form, kgpui::div(uid()).flex_row().items_center().gap(8).pt(4)) { u5, btns =>
                            let _ = el_pill_btn(u5, btns, tr(app.zh_locale, "保存", "Save"), ICON_CHECK, th, ACT_SAVE_PROVIDER_CFG, true, false, 30, "Save Config");
                            let _ = el_pill_btn(u5, btns, tr(app.zh_locale, "发送测试消息", "Send test message"), ICON_SEND, th, ACT_TEST_PROVIDER, false, false, 30, "Test Live Stream");
                        };
                    };
                } else if app.settings_section==SettingsSection.Chat {
                    build_chat_preferences(u3,content,app,th,eff.center_w<560);
                } else if app.settings_section == SettingsSection.Appearance {
                    let rows_lbl = [
                        tr(app.zh_locale, "深色模式", "Dark mode"),
                        tr(app.zh_locale, "中文界面", "Chinese interface"),
                        tr(app.zh_locale, "减少动效", "Reduced motion"),
                        tr(app.zh_locale, "显示状态栏", "Show status bar"),
                        tr(app.zh_locale, "自动保存编辑", "Autosave files"),
                        tr(app.zh_locale, "补齐末尾换行", "Insert final newline"),
                        tr(app.zh_locale, "差异视图自动换行", "Wrap lines in diffs"),
                    ];
                    let rows_desc = [
                        tr(app.zh_locale, "在深色与浅色外观之间即时切换。", "Switch immediately between dark and light surfaces."),
                        tr(app.zh_locale, "将导航、菜单与提示切换为简体中文。", "Display navigation, menus, and tooltips in Chinese."),
                        tr(app.zh_locale, "关闭弹簧过渡与位移动效，立即定位界面元素。", "Disable spring transitions and motion cues."),
                        tr(app.zh_locale, "在窗口底部显示引擎、终端与 Git 变更状态条。", "Show the bottom bar for provider, PTY, and Git status."),
                        tr(app.zh_locale, "在停止输入或切换标签时自动写回磁盘。", "Save modified code files when idle or leaving the tab."),
                        tr(app.zh_locale, "保存代码文件时自动确保末尾包含换行符。", "Ensure saved source files end with a trailing newline."),
                        tr(app.zh_locale, "在差异审查视图中自动折行显示长代码行。", "Soft-wrap long lines inside the diff review pane."),
                    ];
                    let rows_ax = ["Dark Theme", "Chinese UI", "Reduced Motion", "Show Bottom Status Bar","Autosave","Insert final newline","Diff word wrap"];
                    let rows_on = [app.dark_mode, app.zh_locale, app.reduced_motion, app.show_status_bar,app.auto_save,app.final_newline,app.review.wrap];
                    let rows_act = [ACT_TOGGLE_THEME, ACT_TOGGLE_LANG, ACT_TOGGLE_REDUCED_MOTION, ACT_TOGGLE_STATUS_BAR,ACT_AUTO_SAVE,ACT_FINAL_NEWLINE,REVIEW_WRAP];
                    let sec_titles = [
                        tr(app.zh_locale, "界面与外观", "Interface & Appearance"),
                        tr(app.zh_locale, "编辑器与差异审查", "Editor & Diff Review"),
                    ];
                    let sec_starts = [0, 4];
                    let sec_ends = [4, 7];
                    for si in 0..2 {
                        let _ = u3.container(content, kgpui::div(uid()).flex_col().w_full().min_w(0).gap(8)) { u4, grp =>
                            let _ = u4.child(grp, kgpui::div(uid()).w_full().px(2).text_left().text_size(FS_SMALL).font_weight(500).text_color(th.ink_muted), sec_titles[si]);
                            let _ = u4.container(grp, kgpui::div(uid()).flex_col().w_full().min_w(0).rounded(12).overflow_hidden()
                                .bg(th.bg_surface).border_1().border_color(th.border_subtle)) { u5, card =>
                                for i in sec_starts[si]..sec_ends[si] {
                                    if i > sec_starts[si] { let _ = u5.child(card, kgpui::div(uid()).w_full().h(1).bg(th.border_subtle)); }
                                    let _ = u5.container(card, kgpui::div(uid())
                                        .flex_row().items_center().justify_between().w_full().min_w(0).px(16).py(13).gap(16)) { u6, r =>
                                        let _ = u6.container(r, kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(2)) { u7, txt =>
                                            let _ = el_text(u7, txt, rows_lbl[i], FS_BODY, th.ink_primary, 500, false);
                                            let _ = el_text(u7, txt, rows_desc[i], FS_SMALL, th.ink_muted, 400, false);
                                        };
                                        let _ = el_switch(u6, r, rows_on[i], th, rows_act[i], rows_ax[i], app.motion.preferences[i]);
                                    };
                                }
                            };
                        };
                    }
                } else if app.settings_section == SettingsSection.Worktrees {
                    let _ = u3.container(content, kgpui::div(uid()).flex_col().w_full().p(16).gap(8).rounded(R_XL).bg(th.bg_surface).border_1().border_color(th.border_subtle)) { u4, box =>
                        let _ = el_text(u4, box, str("Kar Store Directory: ", app.txt(app.kar_store_dir)), FS_MONO, th.ink_primary, 500, false);
                        let _ = el_text(u4, box, str("Persisted Chats: ", app.kar_total_chats, "  ·  Loaded Repositories: ", app.projects.len, "  ·  Real Git Worktrees: ", app.worktrees.len), FS_SMALL, th.ink_muted, 400, false);
                        let _ = el_text(u4, box, "Protocol: POSIX flock + atomic turn reservation (pending -> completed / acknowledged) + checkpoint rollback (/rollback <turn>).", FS_SMALL, th.ink_faint, 400, false);
                    };
                } else if app.settings_section == SettingsSection.Terminal {
                    let _ = el_nowrap(u3,content,str(tr(app.zh_locale,"运行中的终端  ","Running shells  "),live_terminal_count(app)),FS_BODY,th.ink_primary,600);
                    for t in app.terminals {
                        if !t.attempted { continue; }
                        let _ = u3.container(content,kgpui::div(uid()).flex_row().w_full().items_center().p(14).gap(10).rounded(R_XL)
                            .bg(th.bg_surface).border_1().border_color(th.border_subtle)) { u4, row =>
                            let _ = el_status_dot(u4,row,if t.running { AgentStatus.Ready } else { AgentStatus.Idle },th);
                            let _ = u4.container(row,kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(6)) { u5, text =>
                                let state = if t.running { str("PID ",t.child_pid,"  ·  ",t.cols," × ",t.rows) } else { str(tr(app.zh_locale,"已退出","Exited")) };
                                let _ = el_nowrap(u5,text,str(if t.key < 0 { "Drawer" } else { "zsh" },"  ·  ",state),FS_SMALL,th.ink_primary,500);
                                let _ = el_text(u5,text,t.cwd_bytes,FS_XS,th.ink_muted);
                            };
                            if t.key > 0 { let _ = el_icon_btn(u4,row,ICON_ARROW_RIGHT,th,ACT_SELECT_SHELL+t.key,false,26,14,"Go to terminal"); }
                        };
                    }
                    let _ = el_pill_btn(u3,content,tr(app.zh_locale,"新建终端","New terminal"),ICON_PLUS,th,ACT_NEW_TERMINAL,true,false,28,"New terminal");
                } else if app.settings_section == SettingsSection.Shortcuts {
                    let keys = ["⌘O", "⌘N", "⌘K", "⌘S", "⌘F / ⌘⌥F", "⌘G / ⌘⇧G", "⌘B", "⇧⌘B", "⌘⌥B", "⌘L", "⌘R / ⇧⌘R", "⇧⌘T", "⌘J", "⌘P", "⌘T", "⌘⌥T", "⌘W", "⌘D / ⇧⌘D", "⌘⌥A / ⌘⌥J","⌘⇧[ / ⌘⇧]","⌘⌥[ / ⌘⌥]","Ctrl+Tab", "⌘1 / ⌘2 / ⌘3 / ⌘4", "⌘5","⌘⌥W","/", "⌘,", "⇧↵", "⇧⌘Space", "Control+M", "⌘↵", "⌘/"];
                    let descs = [
                        tr(app.zh_locale, "打开本地文件夹 / Git 仓库 (NSOpenPanel)", "Open Local Folder / Git Repo (NSOpenPanel)"),
                        tr(app.zh_locale, "新建隔离 Git Worktree", "Create Isolated Git Worktree"),
                        tr(app.zh_locale, "命令面板", "Command Palette"),
                        tr(app.zh_locale, "保存当前代码文件到磁盘", "Save Active Code File to Disk"),
                        tr(app.zh_locale,"在文件内查找 / 替换","Find or replace in file"),
                        tr(app.zh_locale,"下一个 / 上一个匹配结果","Next or previous match"),
                        tr(app.zh_locale, "折叠 / 展开左侧边栏", "Toggle Left Sidebar"),
                        tr(app.zh_locale, "折叠 / 展开右侧检查器", "Toggle Right Inspector"),
                        tr(app.zh_locale,"在右侧打开浏览器","Open browser on right"),
                        tr(app.zh_locale,"选中网页地址","Focus address bar"),
                        tr(app.zh_locale,"刷新网页 / 强制刷新","Reload / hard reload"),
                        tr(app.zh_locale,"重新打开关闭的网页","Reopen closed browser tab"),
                        tr(app.zh_locale, "跳转工作区或标签页", "Jump to a workspace or tab"),
                        tr(app.zh_locale, "快速打开文件", "Quick open file"),
                        tr(app.zh_locale,"新建终端或网页标签","New terminal or browser tab"),
                        tr(app.zh_locale,"新建 AI 对话标签","New chat tab"),
                        tr(app.zh_locale,"关闭当前标签","Close current tab"),
                        tr(app.zh_locale,"终端向右 / 向下分屏","Split terminal right or down"),
                        tr(app.zh_locale, "切换底部悬浮 PTY 终端", "Toggle Floating PTY Terminal Drawer"),
                        tr(app.zh_locale,"上一个 / 下一个标签","Previous or next tab"),
                        tr(app.zh_locale,"上一个 / 下一个同类标签","Previous or next tab of the same kind"),
                        tr(app.zh_locale,"最近使用的标签","Recently used tab"),
                        tr(app.zh_locale, "单栏 / 左右 / 上下 / 三栏分屏", "Single / Split H / Split V / Triple Split"),
                        tr(app.zh_locale,"恢复自定义分屏","Restore custom layout"),
                        tr(app.zh_locale,"关闭工作树内的文件标签","Close all file tabs in worktree"),
                        tr(app.zh_locale,"在空面板搜索智能体或文件","Find an agent or file in an empty pane"),
                        tr(app.zh_locale, "打开设置与 AI Provider", "Open Settings & AI Providers"),
                        tr(app.zh_locale,"插入换行","Insert a line break"),
                        tr(app.zh_locale,"开始或停止听写","Toggle dictation"),
                        tr(app.zh_locale,"按住讲话","Hold to dictate"),
                        tr(app.zh_locale, "发送聊天消息", "Send chat message"),
                        tr(app.zh_locale,"打开或收起模型菜单","Toggle the model menu"),
                    ];
                    let _ = u3.container(content, kgpui::div(uid()).flex_col().w_full().min_w(0).rounded(12).overflow_hidden()
                        .bg(th.bg_surface).border_1().border_color(th.border_subtle)) { u4, list =>
                        for i in keys.len {
                            if i > 0 { let _ = u4.child(list, kgpui::div(uid()).w_full().h(1).bg(th.border_subtle)); }
                            let _ = u4.container(list, kgpui::div(uid())
                                .flex_row().items_center().justify_between().w_full().min_w(0).px(16).py(10)) { u5, r =>
                                let _ = el_label_grow(u5, r, descs[i], FS_SMALL, th.ink_primary, 400);
                                let _ = el_kbd(u5, r, if i==keys.len-2 && !app.submit_with_mod { "↵" } else { keys[i] }, th);
                            };
                        }
                    };
                } else {
                    let _ = el_pill_btn(u3, content, tr(app.zh_locale, "前往 Mobile Companion 页面", "Open Mobile Companion"), ICON_MOBILE, th, ACT_NAV_MOBILE, true, false, 30, "Open Mobile Companion");
                }
            };
        };
    };
}

// Orca Tasks Hub (`github-linear-tasks.poster.jpg`)
fn build_tasks_page(ui: kgpui::Elements&, parent: i64, app: AppState&, th: Theme, eff: EffectiveLayout) {
    let _ = ui.container(parent, kgpui::div(uid()).flex_col().flex_1().w_full().h_full().min_w(0).min_h(0).overflow_hidden().bg(th.bg_canvas)) { u, root =>
        build_page_header(u, root, app, th, eff,
            tr(app.zh_locale, "任务中心", "Tasks"),
            "");

        let _ = u.container(root, kgpui::div(9006).track_scroll(app.page_scroll)
            .flex_col().flex_1().w_full().min_w(0).min_h(0).items_center().px(22).py(26).overflow_hidden()) { u2, body =>

            let _ = u2.container(body, kgpui::div(uid())
                .flex_col().w_full().min_w(0).max_w(760).gap(12).flex_shrink_0()) { u3, card =>
                let _ = u3.container(card, kgpui::div(uid()).flex_row().items_center().justify_between().w_full().gap(8)) { u4, top =>
                    let seg = uid();
                    let _ = u4.container(top,kgpui::div(seg).flex_row().items_center().max_w(306).flex_1().min_w(0).h(34).p(3).rounded(9)
                        .bg(th.bg_surface)) { u5, tabs =>
                        let names = [tr(app.zh_locale,"工作树","Worktrees"),tr(app.zh_locale,"变更","Changes"),tr(app.zh_locale,"对话","Chats")];
                        let counts = [app.worktrees.len,app.diff_files.len,app.sessions.len];
                        for i in 0..3 {
                            let selected = app.task_section == i;
                            let _ = u5.container(tabs,kgpui::div(uid()).flex_row().items_center().justify_center().flex_1().h_full().rounded(5)
                                .hover(th.bg_hover).pressed(th.bg_active).accessible(kgpui::Role.Tab).aria_selected(selected)
                                .on_click(ACT_TASK_SECTION+i),names[i]) { u6, button =>
                                let _ = el_nowrap(u6,button,str(names[i],"  ",counts[i]),FS_SMALL,if selected { th.ink_primary } else { th.ink_muted },if selected { 600 } else { 400 });
                            };
                        }
                    };
                    paint_reg_segment_pill(seg,3,app.motion.cur_task_pos,5.5,th.bg_tab_active,th.border_subtle);
                    let _ = u4.container(top, kgpui::div(uid()).flex_row().items_center().gap(6)) { u5, acts =>
                        if app.task_section == 2 {
                            let _ = el_icon_btn(u5,acts,ICON_PLUS,th,ACT_NEW_KAR_SESSION,false,26,14,"New Chat");
                        } else {
                            let _ = el_icon_btn(u5,acts,ICON_PLUS,th,ACT_OPEN_CREATE_MODAL,false,26,14,"Create Worktree");
                            if app.task_section==1 { let _ = el_icon_btn(u5,acts,ICON_REFRESH,th,ACT_GIT_REFRESH,false,26,14,"Refresh Changes"); }
                        }
                    };
                };
                if app.task_section == 2 {
                    if app.sessions.len==0 { let _=el_text(u3,card,tr(app.zh_locale,"暂无对话","No chats yet"),14,th.ink_muted); }
                    for session in app.sessions {
                        let wi = find_worktree_idx(app,session.worktree_id);
                        if wi < 0 { continue; }
                        let _ = u3.container(card,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).px(12).py(9).gap(10)
                            .rounded(R_MD).hover(th.bg_hover).pressed(th.bg_active).on_click(ACT_SELECT_SESS_BASE+session.id),str("Task chat: ",app.txt(session.title))) { u4, row =>
                            let _ = el_status_dot(u4,row,session.status,th);
                            let _ = el_label_grow(u4,row,app.txt(session.title),FS_BODY,th.ink_primary,500);
                            let _ = el_label_grow(u4,row,app.txt(app.worktrees[wi].branch),FS_SMALL,th.ink_muted);
                            let _ = el_icon(u4,row,ICON_ARROW_RIGHT,13,th.ink_faint);
                        };
                    }
                    return;
                }
                if app.task_section == 0 {
                    for wt in app.worktrees {
                        let is_cur = wt.id == app.active_worktree_id;
                        let _ = u3.container(card, kgpui::div(uid())
                            .flex_row().items_center().justify_between().w_full().min_w(0).px(12).py(10).gap(10).rounded(R_MD).overflow_hidden()
                            .bg(if is_cur { th.bg_elevated } else { rgba(0, 0, 0, 0) }).hover(th.bg_hover)
                            .pressed(th.bg_active).on_click(ACT_SELECT_WT_BASE + wt.id),str("Task worktree: ",app.txt(wt.name))) { u4, row =>
                            let _ = u4.container(row, kgpui::div(uid()).flex_col().flex_1().min_w(0).gap(4)) { u5, info =>
                                let _ = u5.container(info, kgpui::div(uid()).flex_row().items_center().gap(8).min_w(0)) { u6, t1 =>
                                    let _ = el_icon(u6, t1, ICON_BRANCH, 13, if is_cur { th.ready } else { th.ink_muted });
                                    let _ = el_nowrap(u6, t1, app.txt(wt.branch), FS_SMALL, th.ink_muted, 500);
                                    let _ = el_label_grow(u6, t1, app.txt(wt.name), FS_BODY, th.ink_primary, 600);
                                };
                                let _ = u5.container(info, kgpui::div(uid()).flex_row().items_center().gap(8).min_w(0)) { u6, t2 =>
                                    if wt.changed_files > 0 {
                                        let _ = el_badge(u6, t2, str(wt.changed_files,tr(app.zh_locale," 项变更"," modified")), th.working_bg, th.working);
                                    } else {
                                        let _ = el_badge(u6, t2, tr(app.zh_locale,"无变更","Clean"), th.ready_bg, th.ready);
                                    }
                                    let _ = el_label_grow(u6, t2, app.txt(wt.path), FS_XS, th.ink_faint, 400);
                                };
                            };
                            let _ = el_icon(u4, row, ICON_ARROW_RIGHT, 14, th.ink_muted);
                        };
                    }

                    return;
                }
                let _ = u3.container(card,kgpui::div(uid()).flex_row().items_center().w_full().gap(6).pt(4).pb(6).border_b_1().border_color(th.border_subtle)) { u4, sh =>
                    let _ = el_icon(u4,sh,ICON_BRANCH,12,th.ink_faint);
                    let _ = el_label_grow(u4,sh,path_basename(active_worktree_dir(app)),FS_SMALL,th.ink_muted,500);
                    change_pager(u4,sh,app,th);
                };
                if app.diff_files.len == 0 {
                    let _ = el_nowrap(u3,card,tr(app.zh_locale,"工作树没有变更","Working tree is clean"),FS_SMALL,th.ink_muted);
                }
                let start = app.changes_page * CHANGE_PAGE_SIZE;
                for i in start..min(start+CHANGE_PAGE_SIZE,app.diff_files.len) {
                    let df = app.diff_files[i];
                    let _ = u3.container(card, kgpui::div(uid())
                        .flex_row().items_center().justify_between().w_full().min_w(0).px(12).py(8).gap(10).rounded(R_MD).overflow_hidden()
                        .hover(th.bg_hover).pressed(th.bg_active).on_click(ACT_DIFF_FILE_BASE + i),str("Task diff: ",app.txt(df.path))) { u4, row =>
                        let _ = u4.container(row, kgpui::div(uid()).flex_row().items_center().gap(8).flex_1().min_w(0)) { u5, l =>
                            let _ = el_icon(u5, l, ICON_DIFF, 13, th.git_modified);
                            let _ = el_label_grow(u5, l, app.txt(df.path), FS_BODY, th.ink_secondary, 500);
                        };
                        let _ = u4.container(row, kgpui::div(uid()).flex_row().items_center().gap(6).flex_shrink_0()) { u5, r =>
                            if df.staged { let _=el_nowrap(u5,r,tr(app.zh_locale,"已暂存","Staged"),FS_SM,th.ink_muted); }
                            if df.additions > 0 { let _ = el_nowrap(u5, r, str("+", df.additions), FS_MICRO, th.git_added, 500); }
                            if df.deletions > 0 { let _ = el_nowrap(u5, r, str("-", df.deletions), FS_MICRO, th.git_deleted, 500); }
                            let _ = el_icon(u5, r, ICON_ARROW_RIGHT, 13, th.ink_faint);
                        };
                    };
                }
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
