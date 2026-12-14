namespace kgpui;
import math;

struct Rect { x: f32, y: f32, w: f32, h: f32 }
struct Point { x: f32, y: f32 }
fn inside(r: Rect, x: f32, y: f32) -> bool {
    x >= r.x && x < r.x + r.w && y >= r.y && y < r.y + r.h
}

fn intersection(a: Rect, b: Rect) -> Rect {
    let x = max(a.x, b.x);
    let y = max(a.y, b.y);
    Rect { x, y, max(0.0, min(a.x + a.w, b.x + b.w) - x), max(0.0, min(a.y + a.h, b.y + b.h) - y) }
}

// RGB values are independent of the native canvas format.
struct Color { r: u8, g: u8, b: u8 }
fn gray(v: u8) -> Color { Color { v, v, v } }
