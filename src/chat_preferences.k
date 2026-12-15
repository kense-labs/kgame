namespace kwrok;
import std;

let ACT_VOICE_LANG:i64=1852;       // +0 follow interface, +1 Chinese, +2 English
let ACT_VOICE_SPEED:i64=1855;      // +0..3
let ACT_VOICE_DEFAULT:i64=1859;
let ACT_VOICE_PREV:i64=1860;
let ACT_VOICE_NEXT:i64=1861;
let ACT_VOICE_PICKER:i64=1862;
let ACT_VOICE_PAGE_BACK:i64=1863;
let ACT_VOICE_PAGE_NEXT:i64=1864;
let ACT_VOICE_ROW:i64=1870;        // + visible row, never a persistent index
let VOICE_PAGE_SIZE:i64=6;

struct ChatPrefs {
    language:i64=0, voice:i64= -1, speed:i64=1,
    picker:bool=false, page:i64=0,
    submit_motion:ToggleMotion,
}
fn voice_uses_zh(app:AppState&) -> bool {
    app.chat.language==1 || (app.chat.language==0 && app.zh_locale)
}
fn voice_speed(app:AppState&) -> f32 {
    let choices:f32[4]=[0.75,1.0,1.2,1.5];
    choices[clamp(app.chat.speed,0,3)]
}
fn voice_speed_label(index:i64) -> const u8[:] {
    let names=["0.75×","1×","1.2×","1.5×"];
    names[clamp(index,0,3)]
}
fn reset_chat_voice(app:AppState&) {
    app.chat.voice= -1;
    app.chat.picker=false;
    app.chat.page=0;
}
// Persist an installed Apple voice identifier. List positions can change
// after macOS updates, a language change or removal of a voice.
fn chat_voice_identifier(app:AppState&) -> const u8[:] {
    let i=app.chat.voice;
    if i<0 || i>=voice_names(voice_uses_zh(app)) { return ""; }
    let v=voice_entry(i);
    voice_bytes[v.id..v.label]
}
fn restore_chat_voice(app:AppState&,id:const u8[:]) {
    reset_chat_voice(app);
    if !voice_allowed(id,0) { return; }
    let n=voice_names(voice_uses_zh(app));
    for i in n {
        let v=voice_entry(i);
        if voice_bytes[v.id..v.label]==id { app.chat.voice=i; return; }
    }
}
fn chat_preference_action(app:AppState&,act:i64,now:i64) -> bool {
    if act==ACT_MOD_SUBMIT {
        app.submit_with_mod=!app.submit_with_mod;
    } else if act>=ACT_VOICE_LANG && act<ACT_VOICE_LANG+3 {
        let old=voice_uses_zh(app);
        app.chat.language=act-ACT_VOICE_LANG;
        if old!=voice_uses_zh(app) { reset_chat_voice(app); }
    } else if act>=ACT_VOICE_SPEED && act<ACT_VOICE_SPEED+4 {
        app.chat.speed=act-ACT_VOICE_SPEED;
    } else if act==ACT_VOICE_DEFAULT {
        reset_chat_voice(app);
    } else {
        let count=voice_names(voice_uses_zh(app));
        if count==0 { return false; }
        if act==ACT_VOICE_PICKER {
            app.chat.picker=!app.chat.picker;
            app.chat.page=max(0,app.chat.voice)/VOICE_PAGE_SIZE;
            return true;
        }
        if act==ACT_VOICE_PAGE_BACK || act==ACT_VOICE_PAGE_NEXT {
            if !app.chat.picker { return false; }
            let page=app.chat.page+(if act==ACT_VOICE_PAGE_NEXT { 1 } else { -1 });
            if page<0 || page*VOICE_PAGE_SIZE>=count { return false; }
            app.chat.page=page;
            return true;
        }
        if act==ACT_VOICE_PREV || act==ACT_VOICE_NEXT {
            let index=app.chat.voice+(if act==ACT_VOICE_NEXT { 1 } else { -1 });
            app.chat.voice=if index>=count { -1 } else if index< -1 { count-1 } else { index };
        } else if act>=ACT_VOICE_ROW && act<ACT_VOICE_ROW+VOICE_PAGE_SIZE && app.chat.picker {
            let index=app.chat.page*VOICE_PAGE_SIZE+act-ACT_VOICE_ROW;
            if index<0 || index>=count { return false; }
            app.chat.voice=index;
        } else { return false; }
    }
    app.chat.picker=false;
    if !save_default_state(app) {
        show_toast(app,tr(app.zh_locale,"聊天设置仅本次生效，无法保存到磁盘","Chat settings apply until you quit. Could not save to disk."),true,now);
    }
    true
}
