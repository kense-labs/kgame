namespace kgpui;

enum WindowAppearance { Light, Dark, VibrantLight, VibrantDark }
fn is_dark(a: WindowAppearance) -> bool { a == WindowAppearance.Dark || a == WindowAppearance.VibrantDark }

// A platform surface owns one logical window. Closing a window invalidates
// outstanding handles before the slot can be reused by a new surface.
struct Window {
    root:                i64, input: State, repaint: bool, minimized: bool, occluded: bool,
    appearance:          WindowAppearance = WindowAppearance.Light,
    appearance_revision: i64,
}
// Minimized and occluded are independent. An expose can arrive before the
// restore, and a restore may leave a window behind another one.
enum WindowChange { Minimize, Restore, Occlude, Expose }
fn drawable(w: Window) -> bool { !w.minimized && !w.occluded }
fn changed_visibility(previous: Window, change: WindowChange) -> Window {
    var w = previous;
    match change {
        Minimize => { w.minimized = true; },
        Restore => { w.minimized = false; },
        Occlude => { w.occluded = true; },
        Expose => { w.occluded = false; },
    }
    if !w.drawable() { w.input.capture = 0; w.input.hover = 0; }
    w.repaint = true;
    w
}

// A missing native sample leaves visibility under application control.
struct WindowVisibility { known: bool, minimized: bool, occluded: bool }
fn suspended(v: WindowVisibility) -> bool { v.known && (v.minimized || v.occluded) }
fn sample_visibility(previous: Window, sample: WindowVisibility, empty: bool) -> Window {
    if !sample.known { return previous; }
    var w = previous;
    let minimized = sample.minimized || empty;
    if minimized != w.minimized {
        w = w.changed_visibility(if minimized { WindowChange.Minimize } else { WindowChange.Restore });
    }
    if sample.occluded != w.occluded {
        w = w.changed_visibility(if sample.occluded { WindowChange.Occlude } else { WindowChange.Expose });
    }
    w
}
