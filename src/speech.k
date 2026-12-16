namespace kgame;
import kgpui;
import kgpui.macos;
import ffi;
import math;
import std;
import os;

// Only speech_start, called from an explicit user action on the main thread,
// can request permission. Loading the app or checking symbols needs no device.
let SPEECH_IDLE:i64=0;
let SPEECH_PENDING:i64=1;
let SPEECH_LISTENING:i64=2;
let SPEECH_FINISHING:i64=3;
let SPEECH_DONE:i64=4;
let SPEECH_UNAVAILABLE:i64= -1;
let SPEECH_DENIED:i64= -2;
let SPEECH_OFFLINE_UNAVAILABLE:i64= -3;
let SPEECH_AUDIO_ERROR:i64= -4;
let SPEECH_FAILED:i64= -5;
let SPEECH_TIMEOUT:i64= -6;
let SPEECH_MIC_DENIED:i64= -7;
let SPEECH_DICTATION_DISABLED:i64= -10;
let SPEECH_SERVICE_ERROR:i64= -11;

extern ptr fn speech_find_method(fp:u64,object:u64,sel:u64) -> u64;
extern ptr fn speech_block_clone(fp:u64,handler:u64) -> u64;
extern ptr fn speech_block_drop(fp:u64,handler:u64);
extern ptr fn speech_bool_set(fp:u64,object:u64,sel:u64,b:u8);
extern ptr fn speech_rate(fp:u64,object:u64,sel:u64) -> f64;
extern ptr fn speech_frames(fp:u64,object:u64,sel:u64) -> u32;
extern ptr fn speech_ask_mic(fp:u64,object:u64,sel:u64,media:u64,handler:u64);
extern ptr fn speech_install(fp:u64,object:u64,sel:u64,bus:u64,frames:u32,format:u64,error:u64&,handler:u64) -> u8;
extern ptr fn speech_engine_start(fp:u64,object:u64,sel:u64,error:u64&) -> u8;

struct SpeechRuntime {
    loaded:bool=false, supported:bool=false,
    recognizer:u64, request:u64, engine:u64, capture:u64, media:u64, analyzer_class:u64,
    stack:u64, descriptor:u64, copy:u64, release:u64,
}
struct SpeechSession {
    phase:i64=0, started:i64, ctx:u64, locale:u64, recognizer:u64, engine:u64, node:u64,
    task:u64, analyzer:u64, tapped:bool=false, ended:bool=false, awaiting:i64=0,
}
var speech_api=SpeechRuntime {..};
var speech_session=SpeechSession {..};
var speech_text:u8[>..]=[];

// Each operation owns a separate context. Its audio and permission handlers
// can be called from foreign threads. They never read K globals or use
// AppState. Copy/dispose helpers keep the context live for late callbacks.
let SP_REFS:u64=0;
let SP_OPEN:u64=8;
let SP_WRITERS:u64=16;
let SP_AUTH:u64=24;
let SP_RESULT:u64=32;
let SP_ERROR:u64=40;
let SP_LEVEL:u64=48;
let SP_MSG:u64=56;
let SP_RETAIN:u64=64;
let SP_RELEASE:u64=72;
let SP_REQUEST:u64=80;
let SP_APPEND:u64=88;
let SP_FRAMES:u64=96;
let SP_DATA:u64=104;
let SP_STRIDE:u64=112;
let SP_SIZE:u64=120;

fn speech_context() -> u64 {
    let p=ffi::alloc(SP_SIZE as i64);
    if p==0 { return 0; }
    for i in 0..15 { ffi::store_i64(p+8*(i as u64),0); }
    ffi::atomic_store_i64(p+SP_REFS,1);
    ffi::atomic_store_i64(p+SP_LEVEL,-1);
    ffi::store_u64(p+SP_MSG,macos::system.msg);
    ffi::store_u64(p+SP_RETAIN,macos::selector("retain"));
    ffi::store_u64(p+SP_RELEASE,macos::selector("release"));
    ffi::store_u64(p+SP_APPEND,macos::selector("appendAudioPCMBuffer:"));
    ffi::store_u64(p+SP_FRAMES,macos::selector("frameLength"));
    ffi::store_u64(p+SP_DATA,macos::selector("floatChannelData"));
    ffi::store_u64(p+SP_STRIDE,macos::selector("stride"));
    p
}
fn speech_swap(addr:u64,value:i64) -> i64 {
    loop {
        let old=ffi::atomic_load_i64(addr);
        if ffi::atomic_cas_i64(addr,old,value) { return old; }
    }
}
fn speech_release_obj(p:u64,obj:u64) {
    if obj!=0 { macos::notify0(ffi::load_u64(p+SP_MSG),obj,ffi::load_u64(p+SP_RELEASE)); }
}
fn speech_drop_context(p:u64) {
    if p==0 || ffi::atomic_add_i64(p+SP_REFS,-1)!=1 { return; }
    speech_release_obj(p,ffi::load_u64(p+SP_RESULT));
    speech_release_obj(p,ffi::load_u64(p+SP_ERROR));
    speech_release_obj(p,ffi::load_u64(p+SP_REQUEST));
    ffi::free(p);
}
export raw "kgame_speech_keep" fn speech_keep(dst:u64,src:u64) {
    let ctx=ffi::load_u64(src+32);
    let _=ffi::atomic_add_i64(ctx+SP_REFS,1);
    ffi::store_u64(dst+32,ctx);
}
export raw "kgame_speech_drop" fn speech_drop(handler:u64) {
    speech_drop_context(ffi::load_u64(handler+32));
}
export raw "kgame_speech_auth" fn speech_auth(handler:u64,status:i64) {
    let p=ffi::load_u64(handler+32);
    ffi::atomic_store_i64(p+SP_AUTH,if status==3 { 1 } else { SPEECH_DENIED });
}
export raw "kgame_speech_microphone" fn speech_microphone(handler:u64,allowed:u8) {
    let p=ffi::load_u64(handler+32);
    ffi::atomic_store_i64(p+SP_AUTH,if allowed!=0 { 1 } else { SPEECH_MIC_DENIED });
}
export raw "kgame_speech_result" fn speech_result(handler:u64,result:u64,error:u64) {
    let p=ffi::load_u64(handler+32);
    // An error is terminal, even if the same callback carries text. Do
    // not expose that result to a poll between the two publications.
    if error!=0 {
        // Keep the first error. Inspect its domain and code on the UI thread.
        let retained=macos::send0(ffi::load_u64(p+SP_MSG),error,ffi::load_u64(p+SP_RETAIN));
        if !ffi::atomic_cas_i64(p+SP_ERROR,0,retained as! i64) { speech_release_obj(p,retained); }
        return;
    }
    if result!=0 && ffi::atomic_load_i64(p+SP_ERROR)==0 {
        let retained=macos::send0(ffi::load_u64(p+SP_MSG),result,ffi::load_u64(p+SP_RETAIN));
        let previous=speech_swap(p+SP_RESULT,retained as! i64);
        speech_release_obj(p,previous as! u64);
    }
}

// One bounded meter sample per buffer. No arrays, copies or selector lookup
// on the capture thread. The request is retained until the last block dies.
fn speech_peak(data:u64,frames:u32,stride:u64) -> i64 {
    if data==0 || stride==0 || stride>4096 || frames==0 { return 0; }
    let step=max(1,(frames as i64)/128);
    var i=0;
    var peak:f32=0;
    while i<frames {
        let sample=abs(ffi::load_f32(data+4*stride*(i as u64)));
        if is_finite(sample) { peak=max(peak,min(1.0,sample)); }
        i+=step;
    }
    (sqrt(peak)*1000.0) as! i64
}
export raw "kgame_speech_tap" fn speech_tap(handler:u64,buffer:u64,when:u64) {
    let p=ffi::load_u64(handler+32);
    let _=ffi::atomic_add_i64(p+SP_WRITERS,1);
    if ffi::atomic_load_i64(p+SP_OPEN)==1 && buffer!=0 {
        let msg=ffi::load_u64(p+SP_MSG);
        let request=ffi::load_u64(p+SP_REQUEST);
        let channels=macos::send0(msg,buffer,ffi::load_u64(p+SP_DATA));
        if channels!=0 {
            let frames=speech_frames(msg,buffer,ffi::load_u64(p+SP_FRAMES));
            let stride=macos::send0(msg,buffer,ffi::load_u64(p+SP_STRIDE));
            ffi::atomic_store_i64(p+SP_LEVEL,speech_peak(ffi::load_u64(channels),frames,stride));
        }
        macos::notify1(msg,request,ffi::load_u64(p+SP_APPEND),buffer);
    }
    let _=ffi::atomic_add_i64(p+SP_WRITERS,-1);
}
fn speech_block(p:u64,handler:u64) -> u64 {
    // LP64 Block literal with one pointer capture and copy/dispose helpers.
    var storage:u8[40]=[0;40];
    let s=ffi::slice_ptr(storage);
    ffi::store_u64(s,speech_api.stack);
    ffi::store_u32(s+8,1<<25);
    ffi::store_u64(s+16,handler);
    ffi::store_u64(s+24,speech_api.descriptor);
    ffi::store_u64(s+32,p);
    speech_block_clone(speech_api.copy,s)
}
fn speech_supported() -> bool {
    if speech_api.loaded { return speech_api.supported; }
    speech_api.loaded=true;
    if !macos::load_appkit() { return false; }
    let lib=ffi::dlopen("/usr/lib/libSystem.B.dylib");
    let objc=ffi::dlopen("/usr/lib/libobjc.A.dylib");
    let av=ffi::dlopen("/System/Library/Frameworks/AVFoundation.framework/AVFoundation");
    if lib==0 || objc==0 || av==0 || ffi::dlopen("/System/Library/Frameworks/Speech.framework/Speech")==0 ||
       ffi::dlopen("/System/Library/Frameworks/AVFAudio.framework/AVFAudio")==0 { return false; }
    let instance=ffi::dlsym(objc,"class_getInstanceMethod");
    let meta=ffi::dlsym(objc,"class_getClassMethod");
    let media=ffi::dlsym(av,"AVMediaTypeAudio");
    if instance==0 || meta==0 || media==0 { return false; }
    speech_api.media=ffi::load_u64(media);
    speech_api.recognizer=macos::cls("SFSpeechRecognizer");
    speech_api.request=macos::cls("SFSpeechAudioBufferRecognitionRequest");
    speech_api.engine=macos::cls("AVAudioEngine");
    speech_api.capture=macos::cls("AVCaptureDevice");
    let node=macos::cls("AVAudioInputNode");
    if speech_api.media==0 || speech_api.recognizer==0 || speech_api.request==0 ||
       speech_api.engine==0 || speech_api.capture==0 || node==0 { return false; }
    for name in ["initWithLocale:","supportsOnDeviceRecognition","isAvailable","recognitionTaskWithRequest:resultHandler:"] {
        if speech_find_method(instance,speech_api.recognizer,macos::selector(name))==0 { return false; }
    }
    for name in ["setRequiresOnDeviceRecognition:","requiresOnDeviceRecognition","setShouldReportPartialResults:","appendAudioPCMBuffer:","endAudio"] {
        if speech_find_method(instance,speech_api.request,macos::selector(name))==0 { return false; }
    }
    for name in ["inputNode","prepare","startAndReturnError:","stop"] {
        if speech_find_method(instance,speech_api.engine,macos::selector(name))==0 { return false; }
    }
    for name in ["authorizationStatus","requestAuthorization:"] {
        if speech_find_method(meta,speech_api.recognizer,macos::selector(name))==0 { return false; }
    }
    for name in ["authorizationStatusForMediaType:","requestAccessForMediaType:completionHandler:"] {
        if speech_find_method(meta,speech_api.capture,macos::selector(name))==0 { return false; }
    }
    // The older tap selector can raise NSException on an invalid device
    // format. Require the checked NSError-returning API on macOS 27+.
    for name in ["installTapOnBus:bufferSize:format:error:block:","removeTapOnBus:","outputFormatForBus:"] {
        if speech_find_method(instance,node,macos::selector(name))==0 { return false; }
    }
    speech_api.stack=ffi::dlsym(lib,"_NSConcreteStackBlock");
    speech_api.copy=ffi::dlsym(lib,"_Block_copy");
    speech_api.release=ffi::dlsym(lib,"_Block_release");
    if speech_api.stack==0 || speech_api.copy==0 || speech_api.release==0 { return false; }
    // Process lifetime. Asynchronous callbacks may outlive the main window.
    let desc=ffi::alloc(32);
    if desc==0 { return false; }
    ffi::store_u64(desc,0);
    ffi::store_u64(desc+8,40);
    ffi::store_u64(desc+16,c_fn_ptr(speech_keep));
    ffi::store_u64(desc+24,c_fn_ptr(speech_drop));
    speech_api.descriptor=desc;
    speech_api.supported=true;
    true
}

fn speech_detach() {
    let p=speech_session.ctx;
    if p==0 { return; }
    ffi::atomic_store_i64(p+SP_OPEN,0);
    if speech_session.tapped {
        speech_session.tapped=false;
        macos::notify1(macos::system.msg,speech_session.node,macos::selector("removeTapOnBus:"),0);
        macos::notify0(macos::system.msg,speech_session.engine,macos::selector("stop"));
    }
}
fn speech_close(cancel:bool) {
    let s=speech_session;
    if s.ctx==0 { return; }
    speech_detach();
    if cancel && s.task!=0 { macos::notify0(macos::system.msg,s.task,macos::selector("cancel")); }
    if cancel && s.analyzer!=0 { macos::notify0(macos::system.msg,s.analyzer,macos::selector("cancel")); }
    speech_session=SpeechSession {..};
    speech_text.clear();
    speech_release_obj(s.ctx,s.task);
    speech_release_obj(s.ctx,s.analyzer);
    speech_release_obj(s.ctx,s.engine);
    speech_release_obj(s.ctx,s.recognizer);
    speech_release_obj(s.ctx,s.locale);
    speech_drop_context(s.ctx);
}
fn speech_cancel() {
    if speech_session.ctx==0 { return; }
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    speech_close(true);
}
fn speech_finish() {
    if speech_session.phase==SPEECH_PENDING { speech_cancel(); return; }
    if speech_session.phase!=SPEECH_LISTENING { return; }
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    speech_detach();
    speech_session.phase=SPEECH_FINISHING;
    speech_session.started=clock_ns();
}
fn speech_offline_ok(recognizer:u64,request:u64) -> bool {
    let msg=macos::system.msg;
    recognizer!=0 && request!=0 &&
        macos::flag0(msg,recognizer,macos::selector("supportsOnDeviceRecognition"))!=0 &&
        macos::flag0(msg,request,macos::selector("requiresOnDeviceRecognition"))!=0
}
// Swift-only SpeechAnalyzer lives in the signed app bundle. Its request
// accepts the same PCM buffers as SFSpeechAudioBufferRecognitionRequest.
// Load only after an explicit start, never from PATH or a project directory.
fn speech_local_analyzer(bundle:u64,locale:u64) -> u64 {
    if speech_api.analyzer_class==0 {
        let dir=macos::get(bundle,"privateFrameworksPath");
        if dir==0 { return 0; }
        let path=macos::call(dir,"stringByAppendingPathComponent:",macos::string("KgameSpeech.dylib"));
        let name=macos::get(path,"fileSystemRepresentation");
        if name==0 || ffi::dlopen(ffi::cstr(name))==0 { return 0; }
        speech_api.analyzer_class=macos::cls("KgameSpeechAnalyzer");
    }
    macos::call(macos::get(speech_api.analyzer_class,"alloc"),"initWithLocale:",locale)
}
fn speech_begin_capture() -> i64 {
    let msg=macos::system.msg;
    let p=speech_session.ctx;
    let recognizer=speech_session.recognizer;
    let local=speech_session.analyzer!=0;
    let request=if local { macos::get(speech_session.analyzer,"retain") } else { macos::get(speech_api.request,"new") };
    if request==0 { return SPEECH_UNAVAILABLE; }
    ffi::store_u64(p+SP_REQUEST,request);
    if !local {
        speech_bool_set(msg,request,macos::selector("setRequiresOnDeviceRecognition:"),1);
        speech_bool_set(msg,request,macos::selector("setShouldReportPartialResults:"),1);
        if !speech_offline_ok(recognizer,request) { return SPEECH_OFFLINE_UNAVAILABLE; }
        if macos::flag0(msg,recognizer,macos::selector("isAvailable"))==0 { return SPEECH_UNAVAILABLE; }
    }
    let engine=macos::get(speech_api.engine,"new");
    speech_session.engine=engine;
    if engine==0 { return SPEECH_AUDIO_ERROR; }
    let node=macos::get(engine,"inputNode");
    speech_session.node=node;
    if node==0 { return SPEECH_AUDIO_ERROR; }
    let format=macos::call(node,"outputFormatForBus:",0);
    if format==0 || speech_frames(msg,format,macos::selector("channelCount"))==0 { return SPEECH_AUDIO_ERROR; }
    let rate=speech_rate(msg,format,macos::selector("sampleRate"));
    if !is_finite(rate) || rate<=0 { return SPEECH_AUDIO_ERROR; }
    // AVAudioNode's checked tap accepts 100–400 ms, expressed in frames.
    // 1024 frames on a 48 kHz input is only 21 ms.
    if rate>768000 { return SPEECH_AUDIO_ERROR; }
    let buffer_frames=(rate*0.16) as! u32;
    let tap=speech_block(p,c_fn_ptr(speech_tap));
    if tap==0 { return SPEECH_UNAVAILABLE; }
    defer speech_block_drop(speech_api.release,tap);
    var error:u64=0;
    let selector=macos::selector("installTapOnBus:bufferSize:format:error:block:");
    if speech_install(msg,node,selector,0,buffer_frames,format,error,tap)==0 { return SPEECH_AUDIO_ERROR; }
    speech_session.tapped=true;
    if !local {
        let result=speech_block(p,c_fn_ptr(speech_result));
        if result==0 { return SPEECH_UNAVAILABLE; }
        defer speech_block_drop(speech_api.release,result);
        if !speech_offline_ok(recognizer,request) { return SPEECH_OFFLINE_UNAVAILABLE; }
        let task=macos::pair(recognizer,"recognitionTaskWithRequest:resultHandler:",request,result);
        if task==0 { return SPEECH_FAILED; }
        speech_session.task=macos::get(task,"retain");
    }
    ffi::atomic_store_i64(p+SP_OPEN,1);
    macos::notify0(msg,engine,macos::selector("prepare"));
    if speech_engine_start(msg,engine,macos::selector("startAndReturnError:"),error)==0 { return SPEECH_AUDIO_ERROR; }
    speech_session.started=clock_ns();
    speech_session.phase=SPEECH_LISTENING;
    SPEECH_LISTENING
}
fn speech_access() -> i64 {
    let p=speech_session.ctx;
    if speech_session.awaiting!=0 {
        let decision=ffi::atomic_load_i64(p+SP_AUTH);
        if decision==0 { return SPEECH_PENDING; }
        if decision<0 { return decision; }
    }
    let auth=macos::get(speech_api.recognizer,"authorizationStatus");
    let mic=macos::call(speech_api.capture,"authorizationStatusForMediaType:",speech_api.media);
    if auth!=0 && auth!=3 { return SPEECH_DENIED; }
    if mic!=0 && mic!=3 { return SPEECH_MIC_DENIED; }
    // A grant callback can arrive before the corresponding status changes.
    // Recheck it on the next poll without making a second permission request.
    if speech_session.awaiting!=0 {
        if (speech_session.awaiting==1 && auth==0) || (speech_session.awaiting==2 && mic==0) { return SPEECH_PENDING; }
        ffi::atomic_store_i64(p+SP_AUTH,0);
        speech_session.awaiting=0;
    }
    // SpeechAnalyzer runs entirely on device and needs only microphone
    // permission. Honor an existing denial for either permission above.
    if speech_session.analyzer!=0 {
        let state=macos::get(speech_session.analyzer,"state");
        if state==0 { return SPEECH_PENDING; }
        if state!=1 {
            speech_release_obj(p,speech_session.analyzer);
            speech_session.analyzer=0;
        }
    }
    if speech_session.analyzer==0 && auth==0 {
        let reply=speech_block(p,c_fn_ptr(speech_auth));
        if reply==0 { return SPEECH_UNAVAILABLE; }
        defer speech_block_drop(speech_api.release,reply);
        speech_session.awaiting=1;
        macos::notify1(macos::system.msg,speech_api.recognizer,macos::selector("requestAuthorization:"),reply);
        return SPEECH_PENDING;
    }
    if speech_session.analyzer==0 && speech_session.recognizer==0 {
        let recognizer=macos::call(macos::get(speech_api.recognizer,"alloc"),"initWithLocale:",speech_session.locale);
        speech_session.recognizer=recognizer;
        if recognizer==0 || macos::flag0(macos::system.msg,recognizer,macos::selector("supportsOnDeviceRecognition"))==0 {
            return SPEECH_OFFLINE_UNAVAILABLE;
        }
    }
    if mic==0 {
        let reply=speech_block(p,c_fn_ptr(speech_microphone));
        if reply==0 { return SPEECH_UNAVAILABLE; }
        defer speech_block_drop(speech_api.release,reply);
        speech_session.awaiting=2;
        speech_ask_mic(macos::system.msg,speech_api.capture,macos::selector("requestAccessForMediaType:completionHandler:"),speech_api.media,reply);
        return SPEECH_PENDING;
    }
    speech_begin_capture()
}
fn speech_start(locale:const u8[:]) -> i64 {
    if speech_session.ctx!=0 { return speech_session.phase; }
    if locale.len==0 || !kgpui::valid_utf8(locale) || !speech_supported() { return SPEECH_UNAVAILABLE; }
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    // A command-line build may lack usage descriptions. Cocoa terminates
    // the process if an app without these keys tries to request access.
    let bundle=macos::get(macos::cls("NSBundle"),"mainBundle");
    for key in ["NSSpeechRecognitionUsageDescription","NSMicrophoneUsageDescription"] {
        let value=macos::call(bundle,"objectForInfoDictionaryKey:",macos::string(key));
        if value==0 || macos::flag1(macos::system.msg,value,macos::selector("isKindOfClass:"),macos::cls("NSString"))==0 ||
           macos::get(value,"length")==0 { return SPEECH_UNAVAILABLE; }
    }
    let language=macos::call(macos::get(macos::cls("NSLocale"),"alloc"),"initWithLocaleIdentifier:",macos::string(locale));
    if language==0 { return SPEECH_OFFLINE_UNAVAILABLE; }
    let p=speech_context();
    if p==0 { macos::notify0(macos::system.msg,language,macos::selector("release")); return SPEECH_UNAVAILABLE; }
    speech_text.clear();
    speech_session=SpeechSession {phase:SPEECH_PENDING,started:clock_ns(),ctx:p,locale:language,..};
    speech_session.analyzer=speech_local_analyzer(bundle,language);
    let state=speech_access();
    if state<0 { speech_close(true); }
    state
}
fn speech_error(error:u64) -> i64 {
    if macos::flag1(macos::system.msg,error,macos::selector("isKindOfClass:"),macos::cls("NSError"))==0 { return SPEECH_FAILED; }
    let code=macos::get(error,"code");
    let domain=ffi::cstr(macos::get(macos::get(error,"domain"),"UTF8String"));
    if domain=="kLSRErrorDomain" {
        if code==102 { return SPEECH_OFFLINE_UNAVAILABLE; }
        if code==201 { return SPEECH_DICTATION_DISABLED; }
    }
    if domain=="kAFAssistantErrorDomain" {
        if code==1110 { return SPEECH_FAILED; }
        if code==1700 { return SPEECH_DENIED; }
    }
    SPEECH_SERVICE_ERROR
}
fn speech_tick(out:u8[>..]&,levels:f32[>..]&,now:i64) -> i64 {
    let p=speech_session.ctx;
    let elapsed=now-speech_session.started;
    if speech_session.phase==SPEECH_PENDING {
        if elapsed>120000000000 { return SPEECH_TIMEOUT; }
        return speech_access();
    }
    let level=speech_swap(p+SP_LEVEL,-1);
    if level>=0 { levels.push(clamp(level/1000.0,0.0,1.0) as f32); }
    let analyzer=speech_session.analyzer;
    if analyzer!=0 && macos::get(analyzer,"state")!=1 { return SPEECH_SERVICE_ERROR; }
    let result=if analyzer!=0 { macos::get(macos::get(analyzer,"takeResult"),"retain") }
        else { speech_swap(p+SP_RESULT,0) as! u64 };
    var final=false;
    if result!=0 {
        // Each result is a complete transcript. An invalid final response
        // must never promote a previously displayed partial to success.
        speech_text.clear();
        let transcript=macos::get(result,"bestTranscription");
        let text=macos::get(transcript,"formattedString");
        let utf8=macos::get(text,"UTF8String");
        if utf8!=0 {
            let bytes=ffi::cstr(utf8);
            if kgpui::valid_utf8(bytes) { speech_text.append(bytes); }
        }
        final=macos::flag0(macos::system.msg,result,macos::selector("isFinal"))!=0;
        speech_release_obj(p,result);
    }
    // A separate failure can also arrive after the result and before the
    // next UI frame. The retained result above still needs to be released.
    let error=ffi::atomic_load_i64(p+SP_ERROR) as! u64;
    if error!=0 { return speech_error(error); }
    out.append(speech_text);
    if final && out.len>0 { return SPEECH_DONE; }
    if final { return SPEECH_FAILED; }
    if speech_session.phase==SPEECH_LISTENING && elapsed>=55000000000 { speech_finish(); }
    if speech_session.phase==SPEECH_FINISHING {
        // Allow the last append to finish without blocking the UI thread.
        if !speech_session.ended && ffi::atomic_load_i64(p+SP_WRITERS)==0 {
            let request=ffi::load_u64(p+SP_REQUEST);
            macos::notify0(macos::system.msg,request,macos::selector("endAudio"));
            speech_session.ended=true;
        }
        if now-speech_session.started>=8000000000 { return SPEECH_TIMEOUT; }
    }
    speech_session.phase
}
fn speech_poll(out:u8[>..]&,levels:f32[>..]&) -> i64 {
    out.clear();
    levels.clear();
    if speech_session.ctx==0 { return SPEECH_IDLE; }
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    let state=speech_tick(out,levels,clock_ns());
    if state<0 || state==SPEECH_DONE { speech_close(state<0); }
    state
}
