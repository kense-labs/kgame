namespace kgpui;
import math;

// Cache white coverage separately from tint and destination. Rasterize at
// quarter-device-pixel phases relative to an integral logical destination.
struct GlyphStamp {
    key: i64, x: i64, y: i64, phase: Point, size: f32,
}
fn glyph_stamp(g: LabelGlyph, origin: Point, size: f32, scale: i64) -> GlyphStamp {
    let invalid = GlyphStamp { key: -1, .. };
    if g.face < 0 || g.face >= 64 || g.id <= 0 || g.id >= 65536 || scale < 1 || scale > 8 ||
        !(size > 0 && size <= 4096) || !finite_point(origin) || abs(origin.x) > 10000000 || abs(origin.y) > 10000000 { return invalid; }
    let em = floor(size * 64 + 0.5) as i64;
    if em < 1 { return invalid; }
    let x = floor(origin.x / scale) as i64;
    let y = floor(origin.y / scale) as i64;
    let fx = floor((origin.x - x * scale) * 4 + 0.5) as i64;
    let fy = floor((origin.y - y * scale) * 4 + 0.5) as i64;
    if fx < 0 || fx > 32 || fy < 0 || fy > 32 { return invalid; }
    let key = ((((g.face * 65536 + g.id) * 262145 + em) * 8 + scale - 1) * 33 + fx) * 33 + fy;
    GlyphStamp { key, x, y, Point { fx / 4.0, fy / 4.0 }, em / 64.0 }
}
// Each tile has at least one transparent texel on all edges so filtering
// cannot bleed neighboring glyphs. Empty outlines need no texture upload.
fn glyph_mask(face: TrueTypeFace, id: i64, stamp: GlyphStamp, scale: i64, side: i64, mask: StrokeMask&) -> Rect, bool {
    let empty = Rect { .. };
    if stamp.key < 0 || scale < 1 || scale > 8 || side < 1 || side > 4096 { return empty, false; }
    var path = SvgPath { .. };
    if !face.glyph_path(id, stamp.phase, stamp.size, path) { return empty, false; }
    if path.points.len == 0 { return empty, true; }
    let bounds = path.bounds_of();
    let x = floor((bounds.x - 1) / scale);
    let y = floor((bounds.y - 1) / scale);
    let w = ceil((bounds.x + bounds.w + 1) / scale) - x;
    let h = ceil((bounds.y + bounds.h + 1) / scale) - y;
    if !(w > 0 && h > 0 && w * scale <= side && h * scale <= side) { return empty, false; }
    if !mask.reset((w * scale) as i64, (h * scale) as i64) { return empty, false; }
    for i in path.points.len {
        path.points[i].x -= x * scale;
        path.points[i].y -= y * scale;
    }
    if !mask.fill_svg(path) { return empty, false; }
    mask.tint(gray(255));
    return Rect { x, y, w, h }, true;
}
