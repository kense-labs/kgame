namespace win32;
import ffi;

let MONITOR_DEFAULTTOPRIMARY: u64 = 1;
let MONITOR_DEFAULTTONEAREST: u64 = 2;
let SW_MAXIMIZE:              u64 = 3;
let SW_MINIMIZE:              u64 = 6;
let SW_RESTORE:               u64 = 9;

fn win_rect(p: u64) -> kgpui::Rect {
    let l = ffi::load_i32(p);
    let t = ffi::load_i32(p + 4);
    let r = ffi::load_i32(p + 8);
    let b = ffi::load_i32(p + 12);
    kgpui::Rect { l, t, r - l, b - t }
}

fn dpi_scale(hwnd: u64) -> f32 {
    if system.dpi_for_window == 0 || hwnd == 0 { return 1.0; }
    let dpi = win_u32_1(system.dpi_for_window, hwnd);
    if dpi == 0 { 1.0 } else { dpi / 96.0 }
}

fn primary_display_info() -> kgpui::DisplayInfo {
    let empty = kgpui::DisplayInfo { .. };
    if !load_win32() || system.desktop_window == 0 || system.monitor_from_win == 0 || system.monitor_info == 0 { return empty; }
    let desk = win_u64_0(system.desktop_window);
    let hmon = win_u64_2(system.monitor_from_win, desk, MONITOR_DEFAULTTOPRIMARY);
    if hmon == 0 { return empty; }
    let buf = ffi::alloc(40);
    if buf == 0 { return empty; }
    defer ffi::free(buf);
    ffi::store_u32(buf, 40);
    if win_i32_2(system.monitor_info, hmon, buf) == 0 { return empty; }
    let bounds = win_rect(buf + 4);
    let usable = win_rect(buf + 20);
    let flags = ffi::load_u32(buf + 36);
    let info = kgpui::DisplayInfo { 1, bounds, usable, dpi_scale(desk), (flags & 1) != 0 };
    if info.valid_display() { info } else { empty }
}

fn window_geometry_hwnd(hwnd: u64) -> kgpui::WindowGeometry {
    let empty = kgpui::WindowGeometry { .. };
    if !load_win32() || hwnd == 0 || win_i32_1(system.is_window, hwnd) == 0 { return empty; }
    let buf = ffi::alloc(32);
    if buf == 0 { return empty; }
    defer ffi::free(buf);
    if win_i32_2(system.window_rect, hwnd, buf) == 0 || win_i32_2(system.client_rect, hwnd, buf + 16) == 0 { return empty; }
    let bounds = win_rect(buf);
    let client = win_rect(buf + 16);
    let pw = if client.w > 0 { client.w } else { bounds.w };
    let ph = if client.h > 0 { client.h } else { bounds.h };
    let minimized = win_i32_1(system.is_iconic, hwnd) != 0;
    let maximized = system.is_zoomed != 0 && win_i32_1(system.is_zoomed, hwnd) != 0;
    let g = kgpui::WindowGeometry { 1, bounds, kgpui::Point { pw, ph }, minimized, maximized, false };
    if g.valid_geometry() { g } else { empty }
}

fn apply_window_request_hwnd(hwnd: u64, req: kgpui::WindowRequest) -> bool {
    if !load_win32() || hwnd == 0 || !req.valid_request() || win_i32_1(system.is_window, hwnd) == 0 { return false; }
    match req.op {
        Resize => {
            if system.move_window == 0 { return false; }
            let g = window_geometry_hwnd(hwnd);
            win_i32_6(system.move_window, hwnd, (g.bounds.x as i64) as u64, (g.bounds.y as i64) as u64, req.x as u64, req.y as u64, 1) != 0
        },
        Move => {
            if system.move_window == 0 { return false; }
            let g = window_geometry_hwnd(hwnd);
            win_i32_6(system.move_window, hwnd, req.x as u64, req.y as u64, (g.bounds.w as i64) as u64, (g.bounds.h as i64) as u64, 1) != 0
        },
        Minimize => system.show_window != 0 && win_i32_2(system.show_window, hwnd, SW_MINIMIZE) >= 0,
        Maximize => system.show_window != 0 && win_i32_2(system.show_window, hwnd, SW_MAXIMIZE) >= 0,
        Restore => system.show_window != 0 && win_i32_2(system.show_window, hwnd, SW_RESTORE) >= 0,
        Raise => system.set_foreground != 0 && win_i32_1(system.set_foreground, hwnd) != 0,
        _ => false,
    }
}
