namespace macos;
import ffi;
import std;

struct Runtime { app: u64, get: u64, sel: u64, msg: u64, push: u64, pop: u64 }
var system = Runtime { .. };
fn load_appkit() -> bool {
    if system.app != 0 { return true; }
    let app = ffi::dlopen("/System/Library/Frameworks/AppKit.framework/AppKit");
    if app == 0 { return false; }
    let lib = ffi::dlopen("/usr/lib/libobjc.A.dylib");
    if lib == 0 { return false; }
    let r = Runtime { app, ffi::dlsym(lib, "objc_getClass"), ffi::dlsym(lib, "sel_registerName"), ffi::dlsym(lib, "objc_msgSend"), ffi::dlsym(lib, "objc_autoreleasePoolPush"), ffi::dlsym(lib, "objc_autoreleasePoolPop") };
    if r.get == 0 || r.sel == 0 || r.msg == 0 || r.push == 0 || r.pop == 0 { return false; }
    system = r;
    true
}
fn named(fp: u64, name: const u8[:]) -> u64 {
    let bytes = str(name, "\0");
    lookup(fp, ffi::slice_ptr(bytes))
}
fn cls(name: const u8[:]) -> u64 { named(system.get, name) }
fn selector(name: const u8[:]) -> u64 { named(system.sel, name) }
fn get(obj: u64, name: const u8[:]) -> u64 { send0(system.msg, obj, selector(name)) }
fn call(obj: u64, name: const u8[:], a: u64) -> u64 { send1(system.msg, obj, selector(name), a) }
fn pair(obj: u64, name: const u8[:], a: u64, b: u64) -> u64 { send2(system.msg, obj, selector(name), a, b) }
fn string(value: const u8[:]) -> u64 {
    let bytes = str(value, "\0");
    call(cls("NSString"), "stringWithUTF8String:", ffi::slice_ptr(bytes))
}
fn data(value: const u8[:]) -> u64 {
    pair(cls("NSData"), "dataWithBytes:length:", ffi::slice_ptr(value), value.len as u64)
}
