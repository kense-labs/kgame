namespace kgame;
import std;
import ffi;
import kgpui;
import kgpui.macos;

// Main-thread only. Keep the framework loaded for the process lifetime.
// Enumeration caches UTF-8 metadata, never native voice objects or text.
// No synthesizer is created until the user explicitly requests speech.
extern ptr fn voice_set_rate(fp:u64,obj:u64,selector:u64,rate:f32);
var voice_library:u64=0;
var voice_synth:u64=0;
var voice_base_rate:f32=0;
var voice_cached=false;
var voice_zh=false;
struct LocalVoice {
    id:i64, label:i64, end:i64, rank:i64,
}
var voice_bytes:u8[>..]=[];
var voice_en_rows:LocalVoice[>..]=[];
var voice_zh_rows:LocalVoice[>..]=[];

fn voice_language(lang:const u8[:],zh:bool) -> bool {
    let prefix=if zh { "zh" } else { "en" };
    lang.len>=2 && (lang[0]|32)==prefix[0] && (lang[1]|32)==prefix[1] &&
        (lang.len==2 || (lang.len>3 && (lang[2]=='-' || lang[2]=='_')))
}
fn voice_allowed(id:const u8[:],traits:u64) -> bool {
    // AVSpeechSynthesisVoiceTraitIsPersonalVoice is bit 1. Exclude third
    // party speech-provider extensions even when installed on this Mac.
    (traits&2)==0 && id.len>10 && id[..10]=="com.apple."
}
fn voice_traits(v:u64) -> u64 {
    // Personal Voice and this selector both appeared in macOS 14.
    let sel=macos::selector("voiceTraits");
    if macos::flag1(macos::system.msg,v,macos::selector("respondsToSelector:"),sel)==0 { return 0; }
    macos::send0(macos::system.msg,v,sel)
}
fn voice_property(v:u64,key:const u8[:]) -> u8[>..] {
    ffi::cstr(macos::get(macos::get(v,key),"UTF8String"))
}
fn voice_installed(id:const u8[:],zh:bool) -> u64 {
    // The identifier lookup returns nil for an uninstalled voice. Never
    // fall through to an unspecified voice, another language or a provider.
    if !voice_allowed(id,0) { return 0; }
    let v=macos::call(macos::cls("AVSpeechSynthesisVoice"),"voiceWithIdentifier:",macos::string(id));
    if v==0 || !voice_allowed(id,voice_traits(v)) || voice_property(v,"identifier")!=id ||
       !voice_language(voice_property(v,"language"),zh) { return 0; }
    v
}
fn voice_before(a:LocalVoice,b:LocalVoice) -> bool {
    if a.rank!=b.rank { return a.rank<b.rank; }
    for i in 0..min(a.label-a.id,b.label-b.id) {
        if voice_bytes[a.id+i]!=voice_bytes[b.id+i] { return voice_bytes[a.id+i]<voice_bytes[b.id+i]; }
    }
    a.label-a.id<b.label-b.id
}
fn voice_cache() {
    if voice_cached { return; }
    voice_cached=true;
    if !macos::load_appkit() { return; }
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    voice_library=ffi::dlopen("/System/Library/Frameworks/AVFAudio.framework/AVFAudio");
    if voice_library==0 { voice_library=ffi::dlopen("/System/Library/Frameworks/AVFoundation.framework/AVFoundation"); }
    if voice_library==0 || macos::cls("AVSpeechSynthesizer")==0 || macos::cls("AVSpeechUtterance")==0 { return; }
    let rate=ffi::dlsym(voice_library,"AVSpeechUtteranceDefaultSpeechRate");
    if rate==0 { return; }
    voice_base_rate=ffi::load_f32(rate);
    if !(voice_base_rate>0 && voice_base_rate<=1) { return; }
    let list=macos::get(macos::cls("AVSpeechSynthesisVoice"),"speechVoices");
    let count=macos::get(list,"count");
    for i in 0..count {
        let item=macos::call(list,"objectAtIndex:",i);
        let traits=voice_traits(item);
        let id=voice_property(item,"identifier");
        if !voice_allowed(id,traits) || !kgpui::valid_utf8(id) { continue; }
        let lang=voice_property(item,"language");
        let zh=voice_language(lang,true);
        if (!zh && !voice_language(lang,false)) || !kgpui::valid_utf8(lang) || voice_installed(id,zh)==0 { continue; }
        let name=voice_property(item,"name");
        if name.len==0 || !kgpui::valid_utf8(name) { continue; }
        let quality=macos::get(item,"quality");
        // A language-matched, non-novelty voice is the default. Inside a
        // region prefer a locally installed premium or enhanced rendition.
        var rank=if lang=="zh-CN" || lang=="en-US" { 0 } else { 4 };
        if (traits&1)!=0 { rank+=8; }
        rank+=if quality==3 { 0 } else if quality==2 { 1 } else { 2 };
        let start=voice_bytes.len;
        voice_bytes.append(id);
        let label=voice_bytes.len;
        voice_bytes.append(name);
        voice_bytes.append(" · ");
        voice_bytes.append(lang);
        let entry=LocalVoice {start,label,voice_bytes.len,rank};
        if zh { voice_zh_rows.push(entry); } else { voice_en_rows.push(entry); }
    }
    sort(voice_zh_rows) { a,b => voice_before(a,b) };
    sort(voice_en_rows) { a,b => voice_before(a,b) };
}

// Call before reading labels. Indices are language-relative and session
// local. Reset the UI selection to -1 on a language change.
fn voice_names(zh:bool) -> i64 {
    voice_cache();
    voice_zh=zh;
    if zh { voice_zh_rows.len } else { voice_en_rows.len }
}
fn voice_entry(index:i64) -> LocalVoice {
    if index>=0 {
        if voice_zh && index<voice_zh_rows.len { return voice_zh_rows[index]; }
        if !voice_zh && index<voice_en_rows.len { return voice_en_rows[index]; }
    }
    LocalVoice { .. }
}
fn voice_label(index:i64) -> const u8[:] {
    let entry=voice_entry(index);
    voice_bytes[entry.label..entry.end]
}
fn voice_input_ok(text:const u8[:],index:i64,speed:f32) -> bool {
    if index< -1 || !(speed==0.75 || speed==1 || speed==1.2 || speed==1.5) || !kgpui::valid_utf8(text) { return false; }
    var content=false;
    for c in text {
        if c==0 { return false; }
        if c>32 { content=true; }
    }
    content
}
fn voice_speaking() -> bool {
    voice_synth!=0 && macos::flag0(macos::system.msg,voice_synth,macos::selector("isSpeaking"))!=0
}
// Also call at shutdown. Stop immediately, clear pending utterances, and
// release the one retained synthesizer. Repeated calls are harmless.
fn voice_silence() {
    if voice_synth==0 { return; }
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    let synth=voice_synth;
    voice_synth=0;
    let _=macos::flag1(macos::system.msg,synth,macos::selector("stopSpeakingAtBoundary:"),0);
    macos::notify0(macos::system.msg,synth,macos::selector("release"));
}
fn voice_say(text:const u8[:],zh:bool,index:i64,speed:f32) -> bool {
    if !voice_input_ok(text,index,speed) { return false; }
    let count=voice_names(zh);
    if count==0 || index>=count { return false; }
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    let entry=voice_entry(max(0,index));
    let v=voice_installed(voice_bytes[entry.id..entry.label],zh);
    if v==0 { return false; }
    let value=macos::string(text);
    if value==0 { return false; }
    let utterance=macos::call(macos::cls("AVSpeechUtterance"),"speechUtteranceWithString:",value);
    if utterance==0 { return false; }
    macos::set_value(utterance,"setVoice:",v);
    voice_set_rate(macos::system.msg,utterance,macos::selector("setRate:"),voice_base_rate*speed);
    let synth=macos::get(macos::cls("AVSpeechSynthesizer"),"new");
    if synth==0 { return false; }
    voice_silence();
    voice_synth=synth;
    macos::notify1(macos::system.msg,synth,macos::selector("speakUtterance:"),utterance);
    true
}
