namespace macos_ime;

// SDL3 on 64-bit macOS, resolved from the executable that owns gfx.
extern ptr fn push_event(fp: u64, event: u64) -> u8;
extern ptr fn window_id(fp: u64, window: u64) -> u32;
extern ptr fn watch(fp: u64, callback: u64, data: u64) -> u8;
extern ptr fn unwatch(fp: u64, callback: u64, data: u64);
extern ptr fn window_size(fp: u64, window: u64, width: u64, height: u64) -> u8;
extern ptr fn set_area(fp: u64, window: u64, rect: u64, cursor: i32) -> u8;

export raw "kgpui_text_watch" fn text_watch(check: u64, event: u64) -> u8 {
    if sdl::main_thread(check) != 0 { observe(event); }
    return 1;
}
