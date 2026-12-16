namespace kwrok;
import kgpui;
import std;

fn settings_model_thumb(ui:kgpui::Elements&,parent:i64,th:Theme,act:i64,on:bool) {
    let target:f32=if on { 1 } else { 0 };
    let moving=settings_location.models.animated==act;
    let motion=settings_location.models.motion;
    let thumb=uid();
    let _=ui.child(parent,kgpui::div(thumb).w(32).h(20).rounded_full().flex_shrink_0());
    paint_reg_switch(thumb,if moving { motion.thumb } else { target },if moving { motion.track } else { target },
        if th.dark { c_rgb(0x1472da) } else { th.codex_accent },if th.dark { c_rgb(0x313131) } else { c_rgba(0x101010,0.15) });
}

fn settings_model_defaults(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let zh=app.zh_locale;
    let stack=width<430;
    settings_card_rows(ui,parent,th,"Default models") { u,card =>
        for i in 0..2 {
            if i>0 { settings_divider(u,card,th); }
            let act=if i==0 { MODEL_SETTINGS_DEFAULT } else { MODEL_SETTINGS_EXPLORE };
            let slot=if i==0 { settings_default_slot(app) } else { settings_explore_slot(app) };
            let fallback=if i==0 { tr(zh,"上次使用","Last used") } else { tr(zh,"选择模型","Select model") };
            let name=if slot<0 { str(fallback) } else { model_label(app,model_slot_backend(slot),settings_model_id(app,slot)) };
            let label=if i==0 { tr(zh,"默认模型","Default model") } else { tr(zh,"默认 Explore 模型","Default Explore model") };
            let hint=if i==0 { tr(zh,"新智能体默认使用的模型","Model used by default for new agents") }
                else { tr(zh,"选择一个模型，或默认沿用当前智能体的模型","Choose a model or inherit the current agent’s model") };
            let _=u.container(card,setting_row(uid(),th,stack).min_h(67)) { v,row =>
                setting_text(v,row,label,hint,th,stack);
                let btn=kgpui::div(act).flex_row().items_center().flex_shrink_0().max_w(min(218.0,width-28)).h(28)
                    .gap(5).px(8).rounded(8).border_1().border_color(if th.dark { c_rgb(0x393939) } else { th.border })
                    .hover(th.bg_hover).pressed(th.bg_active).aria_expanded(settings_location.models.popup==act).on_click(act);
                let _=v.container(row,btn,if i==0 { "Default model" } else { "Default Explore model" }) { w,pill =>
                    let _=w.aria_value(pill,name);
                    let _=w.child(pill,kgpui::div(uid()).min_w(0).text_color(th.ink_primary).text_size(14).font_weight(418).text_left().truncate(),name);
                    let _=el_icon(w,pill,ICON_CHEVRON_DOWN,13,th.ink_muted);
                };
            };
        }
    };
}

fn settings_model_popup(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let mode=settings_location.models.popup;
    if mode==0 || settings_location.menu || app.palette_open { return; }
    let zh=app.zh_locale;
    let primary=mode==MODEL_SETTINGS_DEFAULT;
    let anchor=if primary { settings_location.models.primary } else { settings_location.models.explore };
    let selected=if primary { settings_default_slot(app) } else { settings_explore_slot(app) };
    var count=1;
    for slot in 0..MODEL_SLOT_COUNT { if settings_model_enabled(app,slot) { count++; } }
    let w=min(310.0,app.viewport_w-16);
    let height=min(min(330.0,app.viewport_h-16),12.0+32.0*count);
    let x=clamp(anchor.x+anchor.w-w,8.0,app.viewport_w-w-8);
    let y=clamp(if anchor.y+anchor.h+height+12<=app.viewport_h { anchor.y+anchor.h+4 }
        else { anchor.y-height-4 },8.0,app.viewport_h-height-8);
    let _=ui.child(parent,kgpui::div(uid()).absolute().top(0).left(0).size_full().on_click(MODEL_SETTINGS_DISMISS,false),"","Dismiss model choices");
    let id=MODEL_SETTINGS_END+mode-MODEL_SETTINGS_BASE;
    let popup=kgpui::div(id).absolute().top(y).left(x).w(w).h(height).flex_col().p(5).rounded(14)
        .border_1().border_color(th.border).bg(th.popover).track_scroll(kgpui::scroll_handle(id))
        .overflow_hidden().track_pointer().accessible(kgpui::Role.ListBox);
    let _=ui.container(parent,popup,"Model choices") { u,menu =>
        picker_shadow(u,menu,th);
        for i in 0..MODEL_SLOT_COUNT+1 {
            let slot=i-1;
            if slot>=0 && !settings_model_enabled(app,slot) { continue; }
            let b=model_slot_backend(slot);
            let fallback=if primary { tr(zh,"上次使用","Last used") } else { tr(zh,"默认","Default") };
            let name=if slot<0 { str(fallback) } else { model_label(app,b,settings_model_id(app,slot)) };
            let checked=slot==selected;
            let act=MODEL_SETTINGS_PICK+i;
            var el=kgpui::div(act).flex_row().items_center().w_full().min_w(0).h(32).px(8).gap(6).rounded(8)
                .flex_shrink_0().hover(th.bg_hover).pressed(th.bg_active).on_click(act)
                .accessible(kgpui::Role.RadioButton,if checked { 1 } else { 0 });
            if slot==settings_location.models.cursor { el=el.bg(th.bg_active); }
            let ax=if b<0 { str("Choose model: ",name) } else { str("Choose model: ",backend_name(b)," ",name) };
            let _=u.container(menu,el,ax) { v,row =>
                let _=el_label_grow(v,row,name,14,th.ink_primary);
                if b>=0 { let _=el_nowrap(v,row,backend_name(b),12,th.ink_muted); }
                if checked { let _=el_icon(v,row,ICON_CHECK,14,th.ink_secondary); }
            };
        }
    };
}

fn settings_model_list(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let zh=app.zh_locale;
    let q=trim_slice(ed_settings_model.text);
    let filter=q.len>0;
    let show_all=filter || settings_location.models.expanded;
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).gap(12)) { u,section =>
        settings_caption(u,section,tr(zh,"可用模型","Available models"),th);
        settings_card_rows(u,section,th,"Available model catalog") { v,card =>
            let _=v.container(card,kgpui::div(uid()).flex_row().items_center().w_full().min_w(0).h(52).px(12).gap(4)) { w,bar =>
                let _=el_icon(w,bar,ICON_SEARCH,16,th.ink_muted);
                let _=w.container(bar,kgpui::div(uid()).flex_1().min_w(0)) { a,input =>
                    let _=el_editor_box(a,input,ED_SETTINGS_MODEL,app,th,tr(zh,"添加或搜索模型","Add or search models"),32,14,rgba(0,0,0,0),false);
                };
                if filter { let _=el_icon_btn(w,bar,ICON_CLOSE,th,MODEL_SETTINGS_CLEAR,false,28,14,"Clear model search"); }
                let _=el_icon_btn(w,bar,ICON_REFRESH,th,if provider_login_busy() || settings_dirty(app) { 0 }
                    else { MODEL_SETTINGS_REFRESH },false,28,16,"Refresh available models");
            };
            var count=0;
            for slot in 0..MODEL_SLOT_COUNT {
                if !settings_model_matches(app,slot,q) { continue; }
                count++;
                if !show_all && count>MODEL_SETTINGS_VISIBLE { continue; }
                let b=model_slot_backend(slot);
                let name=model_label(app,b,settings_model_id(app,slot));
                let act=MODEL_SETTINGS_TOGGLE+slot;
                let enabled=settings_model_enabled(app,slot);
                settings_divider(v,card,th);
                let el=setting_row(act,th).py(0).h(43).gap(10).hover(th.bg_hover).pressed(th.bg_active)
                    .accessible(kgpui::Role.Switch,if enabled { 1 } else { 0 }).on_click(act);
                let _=v.container(card,el,str("Toggle model: ",backend_name(b)," ",name)) { w,row =>
                    let _=el_icon(w,row,provider_icon(backend_to_provider(b)),16,provider_color(backend_to_provider(b),th));
                    let _=el_label_grow(w,row,name,14,th.ink_primary);
                    if width>=400 { let _=el_nowrap(w,row,backend_name(b),12,th.ink_muted); }
                    settings_model_thumb(w,row,th,act,enabled);
                };
            }
            if count>MODEL_SETTINGS_VISIBLE && !filter {
                let more=count-MODEL_SETTINGS_VISIBLE;
                let text=if show_all { str(tr(zh,"收起","Show less")) } else if zh { str("再显示 ",more," 项") } else { str("Show ",more," more") };
                settings_divider(v,card,th);
                let _=v.container(card,setting_row(MODEL_SETTINGS_MORE,th).py(0).h(43).hover(th.bg_hover).pressed(th.bg_active)
                    .aria_expanded(show_all).on_click(MODEL_SETTINGS_MORE),"Show more models") { w,row =>
                    let _=el_label_grow(w,row,text,14,th.ink_secondary);
                    let _=el_icon(w,row,if show_all { ICON_CHEVRON_UP } else { ICON_CHEVRON_DOWN },14,th.ink_muted);
                };
            }
            var offered=false;
            if filter && model_id_ok(q) {
                for b in 0..6 {
                    if !model_provider_verified(app,b) || configured_model(app,b)==q { continue; }
                    var duplicate=false;
                    for i in 0..MODEL_CUSTOM_PER_API {
                        if app.txt(app.model_prefs.custom[b*MODEL_CUSTOM_PER_API+i])==q { duplicate=true; }
                    }
                    if duplicate { continue; }
                    offered=true;
                    settings_divider(v,card,th);
                    let _=v.container(card,setting_row(uid(),th).py(0).h(43).gap(8).hover(th.bg_hover).pressed(th.bg_active)
                        .on_click(MODEL_SETTINGS_ADD+b),str("Add model to ",backend_name(b))) { w,row =>
                        let _=el_icon(w,row,ICON_PLUS,16,th.ink_muted);
                        let _=el_label_grow(w,row,str(tr(zh,"添加到 ","Add to "),backend_name(b)),14,th.ink_primary);
                    };
                }
            }
            if count==0 && !offered {
                settings_divider(v,card,th);
                let _=v.container(card,setting_row(uid(),th)) { w,row =>
                    let _=el_text(w,row,if filter { tr(zh,"未找到匹配的模型","No matching models") }
                        else { tr(zh,"登录 CLI 或配置 API 密钥后，可在此选择模型。","Sign in to a CLI or configure an API key to see available models.") },14,th.ink_muted,400,false);
                };
            }
        };
    };
}

fn settings_api_cards(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme) {
    let zh=app.zh_locale;
    let _=ui.container(parent,kgpui::div(uid()).flex_col().w_full().min_w(0).gap(12)) { u,section =>
        settings_caption(u,section,tr(zh,"API 密钥","API keys"),th);
        let _=el_text(u,section,tr(zh,"通过 API 按服务商的费率使用模型","Use models at your provider’s API rates"),14,th.ink_secondary,400,false);
        for b in [1,0,4,2,3] {
            let act=MODEL_SETTINGS_API+b;
            let enabled=settings_api_enabled(app,b);
            let labels=["Anthropic",tr(zh,"OpenAI 兼容","OpenAI-compatible"),"OpenRouter","DeepSeek","Google"];
            let text=if zh { str("使用 ",labels[b]," API 密钥") } else { str("Use ",labels[b]," API key") };
            let hint=if b==1 { tr(zh,"使用自己的密钥和兼容 OpenAI 的服务地址","Use your key and an OpenAI-compatible endpoint") }
                else if b==4 { tr(zh,"使用自己的密钥访问 Gemini 模型","Use your key for Gemini models") }
                else if b==0 { tr(zh,"使用自己的密钥访问 Claude 模型","Use your key for Claude models") }
                else { tr(zh,"使用此服务商的 API 密钥访问模型","Access models with your provider’s API key") };
            settings_card_rows(u,section,th) { v,card =>
                var el=setting_row(act,th).min_h(66).accessible(kgpui::Role.Switch,if enabled { 1 } else { 0 });
                if settings_dirty(app) { el.disabled=true; el=el.opacity(0.55); }
                else { el=el.hover(th.bg_hover).pressed(th.bg_active).on_click(act); }
                let _=v.container(card,el,str("Use API key: ",backend_name(b))) { w,row =>
                    setting_text(w,row,text,hint,th);
                    settings_model_thumb(w,row,th,act,enabled);
                };
            };
        }
    };
}
