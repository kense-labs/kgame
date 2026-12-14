namespace win32;
import ffi;

// Sample native Win32 window visibility from an HWND.
fn window_visibility_hwnd(hwnd: u64) -> kgpui::WindowVisibility {
    let unknown = kgpui::WindowVisibility { .. };
    if !load_win32() || hwnd == 0 || win_i32_1(system.is_window, hwnd) == 0 { return unknown; }
    let minimized = win_i32_1(system.is_iconic, hwnd) != 0;
    let visible = win_i32_1(system.is_visible, hwnd) != 0;
    kgpui::WindowVisibility { true, minimized, !visible }
}
