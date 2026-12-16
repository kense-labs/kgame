// This executable never asks for permissions, opens an audio device or
// submits a speech task. The sole real Speech operation is method lookup.
// All other calls target the private NSObject fixture below.
import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import ui from "../vendor/ui";
import gfx;
import ffi;
import std;
import os;
import kgame from "..";

fn check(ok:bool,msg:const u8[:]) { if !ok { abort(msg); } }
extern fn create_thread(thread:u64&,attr:u64,ptr:u64,arg:u64) -> i32 = "pthread_create";
extern fn join_thread(thread:u64,res:u64) -> i32 = "pthread_join";
extern ptr fn invoke_reply(fp:u64,handler:u64,status:i64);
extern ptr fn invoke_mic(fp:u64,handler:u64,granted:u8);
extern ptr fn invoke_pair(fp:u64,handler:u64,value:u64,error:u64);
extern ptr fn make_error(fp:u64,cls:u64,sel:u64,domain:u64,code:i64,user:u64) -> u64;

var auth_status:i64=3;
var mic_status:i64=3;
var support:u8=1;
var forced:u8=0;
var ignore_setting:bool=false;
var fake_permission:u64=0;
var requests=0;
var fake_input:u64=0;
var fake_output:u64=0;
var installations=0;
var removals=0;
var engine_starts=0;
var stopped=0;
var finishes=0;
var cancelled=0;
var tasks=0;
var partial:bool=true;
var fail_engine:bool=false;
var fail_tap:bool=false;
var stored_text:u64=0;
var channel_table:u64=0;
var appends=0;
var analyzer_state=0;
var analyzer_result=false;

export raw "fixture_local_state" fn local_state(o:u64,s:u64) -> i64 { analyzer_state }
export raw "fixture_take_result" fn take_result(o:u64,s:u64) -> u64 {
    if !analyzer_result { return 0; }
    analyzer_result=false;
    o
}

export raw "fixture_auth" fn auth(o:u64,s:u64) -> i64 { auth_status }
export raw "fixture_mic" fn mic(o:u64,s:u64,media:u64) -> i64 { mic_status }
export raw "fixture_ask" fn ask(o:u64,s:u64,handler:u64) {
    requests++;
    fake_permission=kgame::speech_block_clone(kgame::speech_api.copy,handler);
}
export raw "fixture_mic_ask" fn mic_ask(o:u64,s:u64,media:u64,handler:u64) {
    ask(o,s,handler);
}
export raw "fixture_pass" fn pass(o:u64,s:u64) -> u64 { o }
export raw "fixture_init" fn init_locale(o:u64,s:u64,locale:u64) -> u64 { o }
export raw "fixture_offline" fn offline(o:u64,s:u64) -> u8 { support }
export raw "fixture_forced" fn read_forced(o:u64,s:u64) -> u8 { forced }
export raw "fixture_set_offline" fn write_forced(o:u64,s:u64,value:u8) {
    if !ignore_setting { forced=value; }
}
export raw "fixture_partial" fn request_partial(o:u64,s:u64,value:u8) {}
export raw "fixture_format" fn format_obj(o:u64,s:u64,bus:u64) -> u64 { o }
export raw "fixture_rate" fn rate(o:u64,s:u64) -> f64 { 48000.0 }
export raw "fixture_channels" fn channels(o:u64,s:u64) -> u32 { 1 }
export raw "fixture_pointer" fn pointers(o:u64,s:u64) -> u64 { channel_table }
export raw "fixture_frame_count" fn frame_count(o:u64,s:u64) -> u32 { 2 }
export raw "fixture_stride" fn stride(o:u64,s:u64) -> u64 { 2 }
export raw "fixture_append" fn append_input(o:u64,s:u64,item:u64) { appends++; }
export raw "fixture_tap" fn install(o:u64,s:u64,bus:u64,frames:u32,fmt:u64,err:u64,handler:u64) -> u8 {
    if fail_tap { return 0; }
    if bus!=0 || frames<4800 || frames>19200 || fmt!=o || err==0 { return 0; }
    fake_input=kgame::speech_block_clone(kgame::speech_api.copy,handler);
    installations++;
    1
}
export raw "fixture_record" fn record(o:u64,s:u64,request:u64,handler:u64) -> u64 {
    if support!=1 || forced!=1 || request==0 { abort("attempted network fallback"); }
    fake_output=kgame::speech_block_clone(kgame::speech_api.copy,handler);
    tasks++;
    o
}
export raw "fixture_remove" fn remove(o:u64,s:u64,bus:u64) { removals++; }
export raw "fixture_prepare" fn prepare(o:u64,s:u64) {}
export raw "fixture_start" fn start(o:u64,s:u64,error:u64) -> u8 {
    engine_starts++;
    if fail_engine { return 0; }
    1
}
export raw "fixture_stop" fn stop(o:u64,s:u64) { stopped++; }
export raw "fixture_finish" fn finish(o:u64,s:u64) { finishes++; }
export raw "fixture_cancel" fn cancel(o:u64,s:u64) { cancelled++; }
export raw "fixture_text" fn text_value(o:u64,s:u64) -> u64 { stored_text }
export raw "fixture_final" fn is_final(o:u64,s:u64) -> u8 { if partial { 0 } else { 1 } }

fn add(method:u64,cls:u64,name:const u8[:],fp:u64,encoding:const u8[:]) {
    let nul=str(encoding,"\0");
    check(macos::add_method(method,cls,macos::selector(name),fp,ffi::slice_ptr(nul))!=0,name);
}
fn pretend() -> u64 {
    let lib=ffi::dlopen("/usr/lib/libobjc.A.dylib");
    let alloc=ffi::dlsym(lib,"objc_allocateClassPair");
    let register=ffi::dlsym(lib,"objc_registerClassPair");
    let method=ffi::dlsym(lib,"class_addMethod");
    let cls=macos::allocate_class(alloc,macos::cls("NSObject"),ffi::slice_ptr("KgameFixtureForSpeechTests\0"),0);
    check(cls!=0,"fixture class");
    let metaclass=macos::lookup(ffi::dlsym(lib,"object_getClass"),cls);
    check(metaclass!=0,"fixture metaclass");
    add(method,metaclass,"authorizationStatus",c_fn_ptr(auth),"q@:");
    add(method,metaclass,"authorizationStatusForMediaType:",c_fn_ptr(mic),"q@:@");
    add(method,metaclass,"requestAuthorization:",c_fn_ptr(ask),"v@:@?");
    add(method,metaclass,"requestAccessForMediaType:completionHandler:",c_fn_ptr(mic_ask),"v@:@@?");
    add(method,cls,"initWithLocale:",c_fn_ptr(init_locale),"@@:@");
    add(method,cls,"isAvailable",c_fn_ptr(offline),"B@:");
    add(method,cls,"supportsOnDeviceRecognition",c_fn_ptr(offline),"B@:");
    add(method,cls,"requiresOnDeviceRecognition",c_fn_ptr(read_forced),"B@:");
    add(method,cls,"setRequiresOnDeviceRecognition:",c_fn_ptr(write_forced),"v@:B");
    add(method,cls,"setShouldReportPartialResults:",c_fn_ptr(request_partial),"v@:B");
    add(method,cls,"inputNode",c_fn_ptr(pass),"@@:");
    add(method,cls,"outputFormatForBus:",c_fn_ptr(format_obj),"@@:Q");
    add(method,cls,"channelCount",c_fn_ptr(channels),"I@:");
    add(method,cls,"sampleRate",c_fn_ptr(rate),"d@:");
    add(method,cls,"floatChannelData",c_fn_ptr(pointers),"^^f@:");
    add(method,cls,"frameLength",c_fn_ptr(frame_count),"I@:");
    add(method,cls,"stride",c_fn_ptr(stride),"Q@:");
    add(method,cls,"appendAudioPCMBuffer:",c_fn_ptr(append_input),"v@:@");
    add(method,cls,"installTapOnBus:bufferSize:format:error:block:",c_fn_ptr(install),"B@:QI@^@@?");
    add(method,cls,"removeTapOnBus:",c_fn_ptr(remove),"v@:Q");
    add(method,cls,"prepare",c_fn_ptr(prepare),"v@:");
    add(method,cls,"startAndReturnError:",c_fn_ptr(start),"B@:^@");
    add(method,cls,"stop",c_fn_ptr(stop),"v@:");
    add(method,cls,"endAudio",c_fn_ptr(finish),"v@:");
    add(method,cls,"cancel",c_fn_ptr(cancel),"v@:");
    add(method,cls,"recognitionTaskWithRequest:resultHandler:",c_fn_ptr(record),"@@:@@?");
    add(method,cls,"bestTranscription",c_fn_ptr(pass),"@@:");
    add(method,cls,"formattedString",c_fn_ptr(text_value),"@@:");
    add(method,cls,"isFinal",c_fn_ptr(is_final),"B@:");
    add(method,cls,"state",c_fn_ptr(local_state),"q@:");
    add(method,cls,"takeResult",c_fn_ptr(take_result),"@@:");
    macos::class_operation(register,cls);
    kgame::speech_api.request=cls;
    kgame::speech_api.recognizer=cls;
    kgame::speech_api.engine=cls;
    kgame::speech_api.capture=cls;
    kgame::speech_api.media=0;
    cls
}
fn setup(cls:u64) -> u64 {
    check(kgame::speech_session.ctx==0 && kgame::speech_api.recognizer==cls &&
        kgame::speech_api.capture==cls && kgame::speech_api.engine==cls && kgame::speech_api.request==cls,"fake classes only");
    let p=kgame::speech_context();
    check(p!=0,"context");
    kgame::speech_session=kgame::SpeechSession {phase:kgame::SPEECH_PENDING,started:clock_ns(),ctx:p,..};
    p
}
fn drop(handler:u64) {
    if handler!=0 { kgame::speech_block_drop(kgame::speech_api.release,handler); }
}
fn clear_callbacks() {
    drop(fake_permission); fake_permission=0;
    drop(fake_input); fake_input=0;
    drop(fake_output); fake_output=0;
}
// No access to K globals on this pthread. The context is retained by the
// copied Objective-C block until the main thread joins and drops the reply.
export raw "kgame_speech_thread_fixture" fn reply_thread(handler:u64) -> u64 {
    invoke_reply(ffi::load_u64(handler+16),handler,1);
    0
}
fn main() {
    if !kgame::speech_supported() { write_stdout("SKIP native Speech test requires checked macOS tap support\n"); return; }
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    let cls=pretend();
    var out:u8[>..]=[];
    var levels:f32[>..]=[];
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_IDLE,"idle");
    auth_status=0;
    let p=setup(cls);
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_PENDING && fake_permission!=0 &&
        ffi::atomic_load_i64(p)==2,"retained auth block");
    var thread:u64=0;
    check(create_thread(thread,0,c_fn_ptr(reply_thread),fake_permission)==0 && join_thread(thread,0)==0,"pthread reply");
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_DENIED && ffi::atomic_load_i64(p)==1,"speech denied");
    clear_callbacks();
    auth_status=3;
    mic_status=0;
    let _=setup(cls);
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_PENDING && fake_permission!=0,"mic pending");
    invoke_mic(ffi::load_u64(fake_permission+16),fake_permission,0);
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_MIC_DENIED,"mic denied");
    clear_callbacks();
    auth_status=0;
    let _=setup(cls);
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_PENDING && requests==3,"request speech once");
    invoke_reply(ffi::load_u64(fake_permission+16),fake_permission,3);
    clear_callbacks();
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_PENDING && requests==3,"speech status pending");
    auth_status=3;
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_PENDING && requests==4,"request mic once");
    invoke_mic(ffi::load_u64(fake_permission+16),fake_permission,1);
    clear_callbacks();
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_PENDING && requests==4,"mic status pending");
    kgame::speech_session.started=clock_ns()-121000000000;
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_TIMEOUT && tasks==0,"permission timeout");
    mic_status=3;
    support=0;
    let _=setup(cls);
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_OFFLINE_UNAVAILABLE && tasks==0,"offline unavailable");
    support=1;
    ignore_setting=true;
    let _=setup(cls);
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_OFFLINE_UNAVAILABLE && tasks==0 && installations==0,"offline flag ignored");
    ignore_setting=false;
    write_stdout("PASS fake permissions, pthread callback, on-device capability and request flag gates\n");

    let ctx=setup(cls);
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_LISTENING && forced==1 && tasks==1 && engine_starts==1,"fake launch");
    let object=macos::get(cls,"new");
    defer macos::notify0(macos::system.msg,object,macos::selector("release"));
    stored_text=macos::string("草稿");
    invoke_pair(ffi::load_u64(fake_output+16),fake_output,object,0);
    // A fixed arithmetic fixture with an interleaved second column. The
    // tap must measure only the first column and forward the object once.
    var fixture:u8[24]=[0;24];
    channel_table=ffi::slice_ptr(fixture);
    ffi::store_u64(channel_table,channel_table+8);
    ffi::store_f32(channel_table+12,1.0);
    ffi::store_f32(channel_table+16,-0.25);
    ffi::store_f32(channel_table+20,1.0);
    invoke_pair(ffi::load_u64(fake_input+16),fake_input,object,0);
    check(appends==1 && ffi::atomic_load_i64(ctx+kgame::SP_WRITERS)==0,"fake tap append completed");
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_LISTENING && out=="草稿" && levels.len==1 && levels[0]==0.5,"partial result");
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_LISTENING && out=="草稿" && levels.len==0,"consume level once");
    ffi::atomic_store_i64(ctx+kgame::SP_WRITERS,1);
    kgame::speech_finish();
    kgame::speech_finish();
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_FINISHING && finishes==0 && removals==1 && stopped==1,"wait for in-flight tap");
    ffi::atomic_store_i64(ctx+kgame::SP_WRITERS,0);
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_FINISHING && finishes==1,"end input once");
    partial=false;
    stored_text=macos::string("草稿已完成");
    invoke_pair(ffi::load_u64(fake_output+16),fake_output,object,0);
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_DONE && out=="草稿已完成" && cancelled==0,"final transcript");
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_IDLE && out.len==0,"one-shot done");
    check(ffi::atomic_load_i64(ctx)==2,"system retains both blocks");
    clear_callbacks();
    write_stdout("PASS partial replacement, meter, finish, input draining and one-shot final transcript\n");

    let stale=setup(cls);
    let _=kgame::speech_poll(out,levels);
    kgame::speech_cancel();
    kgame::speech_cancel();
    check(cancelled==1 && ffi::atomic_load_i64(stale)==2,"cancel left only copied blocks");
    let new_ctx=setup(cls);
    invoke_pair(ffi::load_u64(fake_output+16),fake_output,object,0);
    // A stale tap must ignore input without forwarding it.
    invoke_pair(ffi::load_u64(fake_input+16),fake_input,object,0);
    check(appends==1 && ffi::atomic_load_i64(new_ctx+kgame::SP_RESULT)==0,"late callback crossed session boundary");
    clear_callbacks();
    fail_tap=true;
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_AUDIO_ERROR && tasks==2 && removals==2,"failed tap");
    fail_tap=false;
    fail_engine=true;
    let _=setup(cls);
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_AUDIO_ERROR && removals==3 && cancelled==2,"engine start error");
    clear_callbacks();
    fail_engine=false;
    let _=setup(cls);
    let _=kgame::speech_poll(out,levels);
    invoke_pair(ffi::load_u64(fake_output+16),fake_output,0,object);
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_FAILED && cancelled==3,"recognizer error");
    clear_callbacks();
    let _=setup(cls);
    let _=kgame::speech_poll(out,levels);
    partial=true;
    stored_text=macos::string("预览");
    invoke_pair(ffi::load_u64(fake_output+16),fake_output,object,0);
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_LISTENING && out=="预览","preview");
    partial=false;
    stored_text=0;
    invoke_pair(ffi::load_u64(fake_output+16),fake_output,object,0);
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_FAILED && out.len==0,"invalid final must not commit preview");
    clear_callbacks();
    for order in 0..3 {
        let p=setup(cls);
        check(kgame::speech_poll(out,levels)==kgame::SPEECH_LISTENING,"start failure fixture");
        partial=true;
        stored_text=macos::string("preview");
        let invoke=ffi::load_u64(fake_output+16);
        invoke_pair(invoke,fake_output,object,0);
        check(kgame::speech_poll(out,levels)==kgame::SPEECH_LISTENING && out=="preview","error preview");
        kgame::speech_finish();
        partial=false;
        stored_text=macos::string("must not send");
        if order==0 { invoke_pair(invoke,fake_output,object,object); }
        if order==1 { invoke_pair(invoke,fake_output,object,0); invoke_pair(invoke,fake_output,0,object); }
        if order==2 { invoke_pair(invoke,fake_output,0,object); invoke_pair(invoke,fake_output,object,0); }
        let before=cancelled;
        check(kgame::speech_poll(out,levels)==kgame::SPEECH_FAILED && out.len==0 && cancelled==before+1,
            "error must win over a final transcript");
        check(ffi::atomic_load_i64(p+kgame::SP_RESULT)==0 && kgame::speech_poll(out,levels)==kgame::SPEECH_IDLE,
            "errored final left a result behind");
        clear_callbacks();
    }
    write_stdout("PASS recognition error before, with or after final text blocks delivery\n");
    let _=setup(cls);
    let _=kgame::speech_poll(out,levels);
    kgame::speech_session.started=clock_ns()-56000000000;
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_FINISHING,"automatic stop");
    kgame::speech_session.started=clock_ns()-9000000000;
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_TIMEOUT,"finalization timeout");
    clear_callbacks();
    check(kgame::speech_session.ctx==0 && installations==removals && stopped==removals,"clean shutdown");
    write_stdout("PASS cancelled and stale callbacks, device failures, recognition error and deadlines\n");

    let errors=[kgame::SPEECH_DICTATION_DISABLED,kgame::SPEECH_OFFLINE_UNAVAILABLE,
        kgame::SPEECH_DENIED,kgame::SPEECH_FAILED,kgame::SPEECH_SERVICE_ERROR];
    let codes=[201,102,1700,1110,201];
    for i in errors.len {
        let _=setup(cls);
        check(kgame::speech_poll(out,levels)==kgame::SPEECH_LISTENING,"error classifier fixture");
        let domain=if i<2 { "kLSRErrorDomain" } else { "kAFAssistantErrorDomain" };
        let err=make_error(macos::system.msg,macos::cls("NSError"),macos::selector("errorWithDomain:code:userInfo:"),
            macos::string(domain),codes[i],0);
        let invoke=ffi::load_u64(fake_output+16);
        invoke_pair(invoke,fake_output,object,err);
        invoke_pair(invoke,fake_output,0,object);
        check(kgame::speech_poll(out,levels)==errors[i] && out.len==0,"first recognition error lost its domain or code");
        clear_callbacks();
    }
    write_stdout("PASS disabled Dictation, missing assets, authorization and service errors\n");

    let baseline=tasks;
    let before=requests;
    auth_status=0;
    mic_status=0;
    let _=setup(cls);
    kgame::speech_session.analyzer=macos::get(cls,"new");
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_PENDING && requests==before,"opening analyzer requested permission");
    analyzer_state=1;
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_PENDING && requests==before+1 &&
        kgame::speech_session.awaiting==2 && fake_input==0,"local analyzer bypassed microphone permission");
    invoke_mic(ffi::load_u64(fake_permission+16),fake_permission,1);
    mic_status=3;
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_LISTENING && tasks==baseline &&
        fake_input!=0 && fake_output==0,"unexpected SFSpeech task for local analyzer");
    partial=true;
    stored_text=macos::string("局部");
    analyzer_result=true;
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_LISTENING && out=="局部","missing local preview");
    kgame::speech_finish();
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_FINISHING,"missing local finish");
    partial=false;
    stored_text=macos::string("完整句子");
    analyzer_result=true;
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_DONE && out=="完整句子","local final transcript");
    clear_callbacks();
    let _=setup(cls);
    kgame::speech_session.analyzer=macos::get(cls,"new");
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_LISTENING,"second local task");
    analyzer_state=3;
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_SERVICE_ERROR && out.len==0 &&
        tasks==baseline,"local failure replayed audio or committed stale text");
    clear_callbacks();
    auth_status=3;
    analyzer_state=2;
    let _=setup(cls);
    kgame::speech_session.analyzer=macos::get(cls,"new");
    check(kgame::speech_poll(out,levels)==kgame::SPEECH_LISTENING && tasks==baseline+1 &&
        forced==1 && kgame::speech_session.analyzer==0,"missing legacy on-device fallback");
    kgame::speech_cancel();
    clear_callbacks();
    check(installations==removals && stopped==removals,"local capture leaked its microphone tap");
    write_stdout("PASS local analyzer microphone permission, preview, final, failure and pre-capture fallback\n");
}
