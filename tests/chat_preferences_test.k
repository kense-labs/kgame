import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import os;
import kgame from "..";

fn check(ok:bool,why:const u8[:]) {
    if !ok { abort(why); }
}
fn change(app:kgame::AppState&,act:i64) {
    check(kgame::handle_action(app,act,70),"preference action ignored");
    check(kgame::voice_synth==0 && app.streams.len==0,"settings launched speech or a model");
}
fn check_layout(app:kgame::AppState&,book:kgame::FontBook&,width:f32) {
    app.viewport_w=width;
    app.viewport_h=940;
    app.top_view=kgame::TopView.Settings;
    app.reduced_motion=true;
    let bounds=kgpui::Rect {0,0,width,app.viewport_h};
    var found=0;
    for sec in [kgame::SettingsSection.Chat, kgame::SettingsSection.Voice] {
        app.settings_section=sec;
        let _=kgame::step_motion(app.motion,kgame::build_motion_targets(app,200),200);
        var tree=kgpui::Tree { .. };
        var elements=kgpui::Elements { .. };
        var state=kgpui::State { .. };
        check(elements.render_elements(tree,state,bounds) { u =>
            kgame::build_root_ui(u,app);
            let _=u.measure_fonts(book.ui_faces,14,1);
        },"chat preferences did not render");
        var ax=kgpui::Semantics { .. };
        check(elements.describe_elements(tree,state,ax),"chat settings accessibility");
        for node in ax.nodes {
            let act=elements.element_action(tree,node.id);
            if (act>=kgame::ACT_MOD_SUBMIT && act<=kgame::ACT_VOICE_SPEED+3) || act==kgame::ACT_VOICE_PICKER {
                if node.role!=kgpui::Role.Button && node.role!=kgpui::Role.Switch && node.role!=kgpui::Role.RadioButton { continue; }
                let b=node.bounds;
                check(b.x>=0 && b.x+b.w<=width+0.1 && b.h>=19 && b.w>=31,"chat control clipped");
                let target=tree.hit_target(kgpui::Point {b.x+b.w/2,b.y+b.h/2});
                check(elements.element_action(tree,target)==act,"chat control obscured");
                found++;
            }
        }
    }
    app.settings_section=kgame::SettingsSection.Chat;
    let expected=if kgame::voice_names(kgame::voice_uses_zh(app))>0 { 9 } else { 8 };
    check(found==expected,"missing chat controls");
}
fn main() {
    let root=str("/tmp/kgame-chat-prefs-",getpid(),"-",time_ns());
    check(make_dir(root) && setenv("HOME",root),"isolated home");
    defer {
        let _=delete_file(str(root,"/.kwrok/state.json"));
        let _=delete_dir(str(root,"/.kwrok"));
        let _=delete_dir(root);
    }
    var app=kgame::AppState { .. };
    kgame::init_editors();
    kgame::editor_set(kgame::ED_COMPOSER,"private unsent text");
    check(kgame::apply_state_json(app,"{\"version\":7,\"zh_locale\":true}") &&
        kgame::voice_uses_zh(app) && app.chat.voice== -1 && app.chat.speed==1 && kgame::voice_speed(app)==1 && !app.submit_with_mod,
        "legacy default preferences");
    check(kgame::apply_state_json(app,"{\"voice_language\":9,\"voice_speed\":-1,\"voice_id\":\"org.example.test\",\"submit_with_mod\":1}") &&
        app.chat.language==0 && app.chat.voice== -1 && app.chat.speed==1 && !app.submit_with_mod,
        "malformed preferences accepted");
    check(kgame::apply_state_json(app,"{\"voice_speed\":2}") && app.chat.speed==2 && kgame::voice_speed(app)==1.2,
        "existing 1.2× speech rate was reset");
    check(!kgame::handle_action(app,kgame::ACT_MOD_SUBMIT,25) &&
        kgame::handle_action(app,kgame::ACT_CHAT_SETTINGS,26) &&
        app.top_view==kgame::TopView.Settings && app.settings_section==kgame::SettingsSection.Chat &&
        kgame::settings_current_page(app).id==kgame::SET_CONVERSATIONS,"open Chat settings");
    change(app,kgame::ACT_MOD_SUBMIT);
    check(app.submit_with_mod,"send modifier");
    change(app,kgame::ACT_VOICE_LANG+2);
    check(!kgame::voice_uses_zh(app),"explicit English readout");
    let speeds:f32[4]=[0.75,1,1.2,1.5];
    for i in speeds.len {
        change(app,kgame::ACT_VOICE_SPEED+i);
        check(kgame::voice_speed(app)==speeds[i] && kgame::voice_input_ok("check",-1,kgame::voice_speed(app)),"rate mismatch");
    }
    let n=kgame::voice_names(false);
    if n>0 {
        check(!kgame::chat_preference_action(app,kgame::ACT_VOICE_ROW,0),"closed picker accepted click");
        change(app,kgame::ACT_VOICE_PREV);
        check(app.chat.voice==n-1,"previous voice wrap");
        change(app,kgame::ACT_VOICE_NEXT);
        check(app.chat.voice== -1,"cycle to default voice");
        change(app,kgame::ACT_VOICE_PICKER);
        if n>kgame::VOICE_PAGE_SIZE { change(app,kgame::ACT_VOICE_PAGE_NEXT); }
        let index=app.chat.page*kgame::VOICE_PAGE_SIZE;
        change(app,kgame::ACT_VOICE_ROW);
        check(!app.chat.picker && app.chat.voice==index,"incorrect voice page selection");
    }
    var disk:u8[>..]=[];
    check(read_file(kgame::state_file_path(),disk) && !kgame::str_contains_ci(disk,"private unsent text"),
        "draft leaked into preferences");
    var restored=kgame::AppState { .. };
    check(kgame::load_default_state(restored) && restored.submit_with_mod && restored.chat.speed==3 &&
        restored.chat.language==2 && restored.chat.voice==app.chat.voice && !restored.chat.picker,
        "chat settings not restored");
    kgame::restore_chat_voice(restored,"com.apple.voice.not-installed");
    check(restored.chat.voice== -1,"unavailable voice did not fall back");
    change(app,kgame::ACT_VOICE_LANG);
    check(app.chat.voice== -1 && kgame::voice_uses_zh(app),"language switch recycled wrong voice");
    var book=kgame::FontBook { .. };
    kgame::load_system_fonts(book);
    for zh in [true,false] {
        app.zh_locale=zh;
        app.dark_mode=zh;
        for width in [320,720,1240] { check_layout(app,book,width); }
        if kgame::voice_names(zh)>0 {
            change(app,kgame::ACT_VOICE_PICKER);
            check_layout(app,book,320);
            check_layout(app,book,1240);
            change(app,kgame::ACT_VOICE_DEFAULT);
        }
    }
    check(kgame::voice_synth==0 && app.streams.len==0,"preferences started speech");
    kgame::out_line("PASS chat settings, language, rates, local voice selection, persistence, narrow layout and accessible clicks");
}
