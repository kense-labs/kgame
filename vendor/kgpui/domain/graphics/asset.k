namespace kgpui;
import math;

enum Fit { Contain, Cover, Fill, Native, ScaleDown, None }
struct Asset { key: i64, version: i64, width: i64, height: i64 }
fn fit_rect(asset: Asset, box: Rect, fit: Fit) -> Rect {
    if asset.width <= 0 || asset.height <= 0 || box.w <= 0 || box.h <= 0 { return Rect { .. }; }
    let sx = box.w / asset.width;
    let sy = box.h / asset.height;
    let scale = match fit {
        Contain => min(sx, sy),
        Cover => max(sx, sy),
        Fill => { return box; },
        Native => 1.0,
        ScaleDown => min(1.0, min(sx, sy)),
        None => { return Rect { box.x, box.y, asset.width, asset.height }; },
    };
    let w = asset.width * scale;
    let h = asset.height * scale;
    Rect { box.x + (box.w - w) / 2, box.y + (box.h - h) / 2, w, h }
}
