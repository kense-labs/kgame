import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import os;
import kwrok from "..";

fn check(ok:bool,why:const u8[:]) {
    if !ok { abort(why); }
}

fn main() {
    // No valid request ever goes to voice_say, even on a fully equipped
    // machine. Only metadata lookup and pure input validation run here.
    check(!kwrok::voice_speaking() && kwrok::voice_synth==0,"speech initialized on startup");
    check(kwrok::voice_language("zh-CN",true) && kwrok::voice_language("zh-Hant-TW",true) &&
        kwrok::voice_language("EN_us",false) && !kwrok::voice_language("enochian",false) &&
        !kwrok::voice_language("en-GB",true) && !kwrok::voice_language("de-DE",false),"voice language boundary");
    check(kwrok::voice_allowed("com.apple.voice.fixture",0) &&
        !kwrok::voice_allowed("com.apple.voice.fixture",2) &&
        !kwrok::voice_allowed("com.apple.voice.fixture",3) &&
        !kwrok::voice_allowed("com.applethirdparty.speech",0) &&
        !kwrok::voice_allowed("org.example.speech",0),"personal or external voices accepted");
    let speeds:f32[4]=[0.75,1.0,1.2,1.5];
    for speed in speeds {
        check(kwrok::voice_input_ok("中文\nsample", -1,speed),"valid speed rejected");
    }
    let invalid:u8[2]=[0xc2,0x21];
    check(!kwrok::voice_input_ok("",-1,1) && !kwrok::voice_input_ok(" \t\n",-1,1) &&
        !kwrok::voice_input_ok("a\0b",-1,1) && !kwrok::voice_input_ok(invalid,-1,1) &&
        !kwrok::voice_input_ok("sample",-2,1) && !kwrok::voice_input_ok("sample",0,1.1),
        "invalid speech input accepted");
    check(!kwrok::voice_say("",false,-1,1) && !kwrok::voice_cached && kwrok::voice_synth==0,
        "empty input reached native subsystem");
    for zh in [true,false,true] {
        let n=kwrok::voice_names(zh);
        check(n>=0 && n==kwrok::voice_names(zh) && kwrok::voice_label(-1).len==0 &&
            kwrok::voice_label(n).len==0,"invalid or unstable voice index");
        for i in n {
            let label=kwrok::voice_label(i);
            check(label.len>0 && kgpui::valid_utf8(label),"invalid installed voice label");
            let v=kwrok::voice_entry(i);
            check(kwrok::voice_allowed(kwrok::voice_bytes[v.id..v.label],0),"untrusted voice in cache");
            if i>0 { check(!kwrok::voice_before(v,kwrok::voice_entry(i-1)),"unstable ordering"); }
        }
        check(kwrok::voice_synth==0 && !kwrok::voice_speaking(),"availability check started speech");
        write_stdout(str(if zh { "zh" } else { "en" }," installed voices ",n,"\n"));
    }
    kwrok::voice_silence();
    kwrok::voice_silence();
    check(!kwrok::voice_speaking(),"idle stop not idempotent");
    write_stdout("PASS local speech capability and input validation without synthesis\n");
}
