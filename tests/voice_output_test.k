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

fn main() {
    // No valid request ever goes to voice_say, even on a fully equipped
    // machine. Only metadata lookup and pure input validation run here.
    check(!kgame::voice_speaking() && kgame::voice_synth==0,"speech initialized on startup");
    check(kgame::voice_language("zh-CN",true) && kgame::voice_language("zh-Hant-TW",true) &&
        kgame::voice_language("EN_us",false) && !kgame::voice_language("enochian",false) &&
        !kgame::voice_language("en-GB",true) && !kgame::voice_language("de-DE",false),"voice language boundary");
    check(kgame::voice_allowed("com.apple.voice.fixture",0) &&
        !kgame::voice_allowed("com.apple.voice.fixture",2) &&
        !kgame::voice_allowed("com.apple.voice.fixture",3) &&
        !kgame::voice_allowed("com.applethirdparty.speech",0) &&
        !kgame::voice_allowed("org.example.speech",0),"personal or external voices accepted");
    let speeds:f32[4]=[0.75,1.0,1.2,1.5];
    for speed in speeds {
        check(kgame::voice_input_ok("中文\nsample", -1,speed),"valid speed rejected");
    }
    let invalid:u8[2]=[0xc2,0x21];
    check(!kgame::voice_input_ok("",-1,1) && !kgame::voice_input_ok(" \t\n",-1,1) &&
        !kgame::voice_input_ok("a\0b",-1,1) && !kgame::voice_input_ok(invalid,-1,1) &&
        !kgame::voice_input_ok("sample",-2,1) && !kgame::voice_input_ok("sample",0,1.1),
        "invalid speech input accepted");
    check(!kgame::voice_say("",false,-1,1) && !kgame::voice_cached && kgame::voice_synth==0,
        "empty input reached native subsystem");
    for zh in [true,false,true] {
        let n=kgame::voice_names(zh);
        check(n>=0 && n==kgame::voice_names(zh) && kgame::voice_label(-1).len==0 &&
            kgame::voice_label(n).len==0,"invalid or unstable voice index");
        for i in n {
            let label=kgame::voice_label(i);
            check(label.len>0 && kgpui::valid_utf8(label),"invalid installed voice label");
            let v=kgame::voice_entry(i);
            check(kgame::voice_allowed(kgame::voice_bytes[v.id..v.label],0),"untrusted voice in cache");
            if i>0 { check(!kgame::voice_before(v,kgame::voice_entry(i-1)),"unstable ordering"); }
        }
        check(kgame::voice_synth==0 && !kgame::voice_speaking(),"availability check started speech");
        write_stdout(str(if zh { "zh" } else { "en" }," installed voices ",n,"\n"));
    }
    kgame::voice_silence();
    kgame::voice_silence();
    check(!kgame::voice_speaking(),"idle stop not idempotent");
    write_stdout("PASS local speech capability and input validation without synthesis\n");
}
