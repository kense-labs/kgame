namespace kgame;
import kgpui;
import std;

let MODEL_SETTINGS_BASE:i64=94400000;
let MODEL_SETTINGS_DEFAULT:i64=MODEL_SETTINGS_BASE+1;
let MODEL_SETTINGS_EXPLORE:i64=MODEL_SETTINGS_BASE+2;
let MODEL_SETTINGS_DISMISS:i64=MODEL_SETTINGS_BASE+3;
let MODEL_SETTINGS_CLEAR:i64=MODEL_SETTINGS_BASE+4;
let MODEL_SETTINGS_REFRESH:i64=MODEL_SETTINGS_BASE+5;
let MODEL_SETTINGS_MORE:i64=MODEL_SETTINGS_BASE+6;
let MODEL_SETTINGS_API:i64=MODEL_SETTINGS_BASE+10;
let MODEL_SETTINGS_ADD:i64=MODEL_SETTINGS_BASE+20;
let MODEL_SETTINGS_TOGGLE:i64=MODEL_SETTINGS_BASE+30;
let MODEL_SETTINGS_PICK:i64=MODEL_SETTINGS_TOGGLE+MODEL_SLOT_COUNT;
let MODEL_SETTINGS_END:i64=MODEL_SETTINGS_PICK+MODEL_SLOT_COUNT+1;
let MODEL_SETTINGS_VISIBLE:i64=12;

struct ModelSettingsView {
    popup:i64=0, primary:kgpui::Rect, explore:kgpui::Rect, expanded:bool=false,
    cursor:i64= -1, reveal:bool=false,
    animated:i64=0, motion:ToggleMotion=ToggleMotion {..},
    query:i64= -1, prefs:i64= -1, codex:i64= -1, claude:i64= -1, grok:i64= -1,
}

fn settings_model_tick(app:AppState&,now:i64) -> bool {
    if settings_location.models.animated==0 { return false; }
    let m=settings_location.models.motion;
    if !toggle_step(settings_location.models.motion,m.on,now,app.reduced_motion) {
        settings_location.models.animated=0;
    }
    true
}

fn settings_model_current(app:AppState&) -> bool {
    let view=settings_location.models;
    view.query==ed_settings_model.revision && view.prefs==app.model_prefs.revision &&
        view.codex==app.codex_models.revision && view.claude==app.claude_models.revision && view.grok==app.grok_models.revision
}

fn settings_provider_valid(b:i64) -> bool {
    let url=trim_slice(ed_base_url.text);
    trim_slice(ed_model.text).len>0 && (b!=5 || url.len>0) && (b>=6 || turn_endpoint_ok(url))
}

fn settings_model_move(app:AppState&,delta:i64) {
    var slot=settings_location.models.cursor;
    for i in 0..MODEL_SLOT_COUNT+1 {
        slot+=delta;
        if slot< -1 { slot=MODEL_SLOT_COUNT-1; }
        if slot>=MODEL_SLOT_COUNT { slot= -1; }
        if slot== -1 || settings_model_enabled(app,slot) {
            settings_location.models.cursor=slot;
            settings_location.models.reveal=true;
            return;
        }
    }
}

fn settings_model_action(app:AppState&,act:i64,now:i64) -> bool {
    if app.top_view!=TopView.Settings || app.settings_section!=SettingsSection.Providers ||
       app.palette_open || app.create_modal_open || settings_location.menu { return false; }
    let zh=app.zh_locale;
    let popup=settings_location.models.popup;
    if act==MODEL_SETTINGS_DISMISS {
        settings_location.models.popup=0;
        return popup!=0;
    }
    if popup!=0 && act<MODEL_SETTINGS_PICK { return false; }
    if act==MODEL_SETTINGS_DEFAULT || act==MODEL_SETTINGS_EXPLORE {
        settings_location.models.popup=act;
        settings_location.models.cursor=if act==MODEL_SETTINGS_DEFAULT { settings_default_slot(app) } else { settings_explore_slot(app) };
        settings_location.models.reveal=true;
        app.active_editor_id=ED_NONE;
        app.text_drag.id=ED_NONE;
        return true;
    }
    if act==MODEL_SETTINGS_CLEAR {
        editor_set(ED_SETTINGS_MODEL,"");
        app.active_editor_id=ED_SETTINGS_MODEL;
        return true;
    }
    if act==MODEL_SETTINGS_MORE {
        settings_location.models.expanded=!settings_location.models.expanded;
        return true;
    }
    if act==MODEL_SETTINGS_REFRESH {
        if settings_dirty(app) || provider_login_busy() { return false; }
        if !settings_refresh_models(app,now) {
            show_toast(app,tr(zh,"没有可刷新的 CLI","No installed CLI to refresh"),false,now);
        }
        return true;
    }
    // Never apply a click queued for an older search or a previous CLI catalog.
    if !settings_model_current(app) || ed_settings_model.composing { return false; }
    let old=app.model_prefs;
    var changed=false;
    var toggle=false;
    var before=false;
    if act>=MODEL_SETTINGS_API && act<MODEL_SETTINGS_API+5 {
        let b=act-MODEL_SETTINGS_API;
        if settings_dirty(app) { return false; }
        if provider_key_for_backend(app,b).len==0 {
            if !settings_browse_provider(app,b) { return false; }
            settings_location.editing_backend=b;
            settings_location.target=SET_MODELS+1;
            app.active_editor_id=ED_API_KEY;
            return true;
        }
        before=settings_api_enabled(app,b);
        changed=settings_toggle_api(app,b);
        toggle=true;
    } else if act>=MODEL_SETTINGS_ADD && act<MODEL_SETTINGS_ADD+6 {
        changed=settings_add_model(app,act-MODEL_SETTINGS_ADD,trim_slice(ed_settings_model.text));
        if !changed {
            show_toast(app,tr(zh,"无法添加，请检查模型 ID、服务商和已添加的模型数量","Check the model ID, provider and custom model limit"),true,now);
            return true;
        }
    } else if act>=MODEL_SETTINGS_TOGGLE && act<MODEL_SETTINGS_PICK {
        let slot=act-MODEL_SETTINGS_TOGGLE;
        if !settings_model_matches(app,slot,trim_slice(ed_settings_model.text)) { return false; }
        before=settings_model_enabled(app,slot);
        changed=settings_toggle_model(app,slot);
        toggle=true;
    } else if act>=MODEL_SETTINGS_PICK && act<MODEL_SETTINGS_END && popup!=0 {
        let slot=act-MODEL_SETTINGS_PICK-1;
        changed=if popup==MODEL_SETTINGS_DEFAULT { settings_choose_default(app,slot) } else { settings_choose_explore(app,slot) };
        settings_location.models.popup=0;
    }
    if !changed { return false; }
    if !save_default_state(app) {
        app.model_prefs=old;
        show_toast(app,tr(zh,"无法保存模型设置","Could not save model settings"),true,now);
        return true;
    }
    if toggle {
        let snap=settings_location.models.animated!=act;
        settings_location.models.animated=act;
        if snap { let _=toggle_step(settings_location.models.motion,before,now,true); }
        let _=toggle_step(settings_location.models.motion,!before,now,app.reduced_motion);
    }
    true
}
