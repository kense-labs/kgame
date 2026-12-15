namespace kgpui;
import math;

// Replace a single horizontal label without disturbing z-order or semantic bytes.
// The caller owns the image key and must change version when label inputs change.
fn rasterize_label(scene: Scene&, index: i64, face: TrueTypeFace, key: i64, version: i64, scale: i64 = 1, default_size: f32 = 14) -> bool {
    let faces = [face];
    scene.rasterize_label_fonts(index, faces, key, version, scale, default_size)
}
fn rasterize_label_fonts(scene: Scene&, index: i64, faces: const TrueTypeFace[:], key: i64, version: i64, scale: i64 = 1, default_size: f32 = 14) -> bool {
    if index < 0 || index >= scene.commands.len || scale < 1 || scale > 8 { return false; }
    let cmd = scene.commands[index];
    let r = cmd.rect;
    if !(r.w > 0 && r.h > 0 && r.w * scale <= 4096 && r.h * scale <= 4096 && cmd.clip.w > 0 && cmd.clip.h > 0) { return false; }
    var bitmap = StrokeMask { .. };
    match cmd.paint {
        Text t => {
            if t.start < 0 || t.length < 1 || t.length > 4096 || t.start > scene.bytes.len - t.length { return false; }
            let text = scene.bytes[t.start..t.start + t.length];
            let size = (if t.size > 0 { t.size } else { default_size }) * scale;
            if !(size > 0 && size <= 4096) { return false; }
            var layout = LabelLayout { .. };
            let limit: f32 = if t.ellipsis { r.w * scale } else { -1.0 };
            if !layout.layout_weighted(faces, text, size, t.weight, limit, if t.rtl { Direction.Rtl } else { Direction.Ltr }, t.spacing * scale) { return false; }
            if !bitmap.label_mask(layout, faces, size, r, scale, t.left, t.right) { return false; }
        },
        _ => { return false; },
    }
    bitmap.tint(cmd.ink);
    if !scene.image_rgba(cmd.clip, r, key, version, bitmap.width, bitmap.height, bitmap.rgba) { return false; }
    let image = scene.commands.pop();
    scene.commands[index] = image;
    scene.commands[index].opacity = cmd.opacity;
    true
}

fn label_mask(bitmap: StrokeMask&, layout: LabelLayout&, faces: const TrueTypeFace[:], size: f32, r: Rect, scale: i64, left: bool, right: bool = false) -> bool {
    if scale < 1 || scale > 8 || !(r.w > 0 && r.h > 0 && r.w * scale <= 4096 && r.h * scale <= 4096) { return false; }
    if !bitmap.reset(ceil(r.w * scale) as i64, ceil(r.h * scale) as i64) { return false; }
    let x: f32 = label_offset(bitmap.width - layout.width, left, right);
    let baseline = (bitmap.height + layout.ascent + layout.descent) / 2;
    var path = SvgPath { .. };
    for glyph in layout.glyphs {
        if glyph.face < 0 || glyph.face >= faces.len { return false; }
        let origin = Point { x + glyph.x, baseline + glyph.y };
        if !faces[glyph.face].glyph_path(glyph.id, origin, size, path) { return false; }
        if path.starts.len > 0 && !bitmap.fill_svg(path) { return false; }
    }
    true
}
