namespace kgpui;
import math;

// Positions and bounds use desktop coordinates. Pixel sizes refer to
// the drawable and may differ from logical sizes on high-density screens.
struct DisplayInfo { id: i64, bounds: Rect, usable: Rect, content_scale: f32, primary: bool }
struct WindowGeometry {
    display: i64, bounds: Rect, pixels: Point, minimized: bool, maximized: bool, fullscreen: bool,
}
enum WindowOp { Resize, Move, Minimize, Maximize, Restore, EnterFullscreen, ExitFullscreen, Raise }
struct WindowRequest { op: WindowOp, x: i64, y: i64 }

fn valid_request(r: WindowRequest) -> bool {
    match r.op {
        Resize => r.x > 0 && r.x <= 16384 && r.y > 0 && r.y <= 16384,
        Move => r.x >= -16777216 && r.x <= 16777216 && r.y >= -16777216 && r.y <= 16777216,
        _ => r.x == 0 && r.y == 0,
    }
}
fn valid_desktop_rect(r: Rect) -> bool {
    r.w > 0 && r.h > 0 && is_finite(r.x + r.w) && is_finite(r.y + r.h)
}
fn valid_geometry(g: WindowGeometry) -> bool {
    g.display > 0 && g.display <= 0xffffffff && valid_desktop_rect(g.bounds) &&
        g.pixels.x > 0 && g.pixels.y > 0 && is_finite(g.pixels.x) && is_finite(g.pixels.y)
}
fn valid_display(d: DisplayInfo) -> bool {
    d.id > 0 && d.id <= 0xffffffff && d.content_scale > 0 && is_finite(d.content_scale) &&
        valid_desktop_rect(d.bounds) && valid_desktop_rect(d.usable)
}
