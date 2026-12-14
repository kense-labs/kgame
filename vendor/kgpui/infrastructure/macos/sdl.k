namespace sdl;
import ffi;
fn symbol(name: const u8[:]) -> u64 {
    // Darwin RTLD_DEFAULT. Use the same SDL instance as the open window.
    ffi::dlsym(0xfffffffffffffffe, name)
}
fn single_window() -> u64 {
    let check = symbol("SDL_IsMainThread");
    let list = symbol("SDL_GetWindows");
    let release = symbol("SDL_free");
    if check == 0 || list == 0 || release == 0 || main_thread(check) == 0 { return 0; }
    let count = ffi::alloc(4);
    if count == 0 { return 0; }
    defer ffi::free(count);
    let windows = windows_list(list, count);
    if windows == 0 { return 0; }
    defer free_list(release, windows);
    if ffi::load_i32(count) != 1 { return 0; }
    ffi::load_u64(windows)
}
fn cocoa_window() -> u64 {
    let window = single_window();
    let props = symbol("SDL_GetWindowProperties");
    let read = symbol("SDL_GetPointerProperty");
    if window == 0 || props == 0 || read == 0 { return 0; }
    property(read, properties(props, window), ffi::slice_ptr("SDL.window.cocoa.window\0"), 0)
}
