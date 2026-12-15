namespace desktop;
import gfx;
import ui;
import math;
import dictionary;

// Increment revision whenever the font bytes, variation coordinates or face order change.
struct Fonts { faces: const kgpui::TrueTypeFace[:], revision: i64, scale: i64 = 1, default_size: f32 = 14, monospace: const kgpui::TrueTypeFace[:] = [] }
struct Tile { page: i64, region: kgpui::Rect, offset: kgpui::Rect }
struct GlyphDraw { tile: Tile, x: i64, y: i64 }
struct GlyphStats { hits: i64, uploads: i64, bytes: i64, fallbacks: i64, recycled: i64, spills: i64, spill_bytes: i64 }
let ATLAS_SIDE = 1024;

fn clear_page(images: Images&, page: i64) {
    var keys: i64[>..] = [];
    images.tiles.each() { key, value => if value.page == page { keys.push(key); } };
    for key in keys { let removed = images.tiles.remove(key); }
    let handle = images.sheets[page];
    if handle.id != 0 { gfx::release(handle); }
    images.sheets[page] = gfx::Texture { 0 };
    images.pages[page] = kgpui::AtlasPage { .. };
}
fn clear_fonts(images: Images&) {
    for i in images.pages.len { images.clear_page(i); }
    images.tiles.clear();
}
fn cache_glyph(images: Images&, face: kgpui::TrueTypeFace, id: i64, stamp: kgpui::GlyphStamp, scale: i64) -> Tile, bool {
    let empty = Tile { page: -1, .. };
    if stamp.key < 0 { return empty, false; }
    let hit = images.tiles.get(stamp.key);
    if hit {
        images.pages[hit.page].used = images.frame;
        images.glyphs.hits++;
        return hit, true;
    }
    var bitmap = kgpui::StrokeMask { .. };
    let offset, valid = face.glyph_mask(id, stamp, scale, ATLAS_SIDE, bitmap);
    if !valid { return empty, false; }
    // Reserve a slot even for spaces so the metadata cache stays bounded.
    let slot = kgpui::atlas_placement(images.pages, ATLAS_SIDE, max(1, bitmap.width), max(1, bitmap.height), images.frame);
    if slot.page < 0 { return empty, false; }
    if slot.recycle {
        images.clear_page(slot.page);
        images.glyphs.recycled++;
    }
    if bitmap.width > 0 {
        var handle = images.sheets[slot.page];
        if handle.id == 0 {
            handle = gfx::texture2d(ATLAS_SIDE, ATLAS_SIDE);
            if handle.id == 0 { return empty, false; }
            images.sheets[slot.page] = handle;
        }
        let region = gfx::Region { x: slot.x as i32, y: slot.y as i32, w: bitmap.width as i32, h: bitmap.height as i32, d: 1 };
        if !gfx::update_texture(handle, region, bitmap.rgba) { return empty, false; }
        images.glyphs.uploads++;
        images.glyphs.bytes += bitmap.rgba.len;
    }
    let tile = Tile { slot.page, kgpui::Rect { slot.x, slot.y, bitmap.width, bitmap.height }, offset };
    images.pages[slot.page] = slot.next;
    let added = images.tiles.insert(stamp.key, tile);
    return tile, true;
}

// If every page is pinned, preserve K shaping in a temporary whole-label
// texture. Negative keys cannot collide with public scene image keys.
fn spill_label(images: Images&, ctx: ui::Context, c: kgpui::Command, fonts: Fonts, layout: kgpui::LabelLayout&, size: f32, left: bool, right: bool) -> bool {
    let r = c.rect;
    let pixels = ceil(r.w * fonts.scale) * ceil(r.h * fonts.scale);
    if !(pixels > 0 && images.glyphs.spill_bytes + pixels * 4 <= 16777216) { return false; }
    var mask = kgpui::StrokeMask { .. };
    if !mask.label_mask(layout, fonts.faces, size, r, fonts.scale, left, right) { return false; }
    mask.tint(kgpui::gray(255));
    let handle = images.retain(-1 - images.glyphs.spills, images.frame, mask.width, mask.height, mask.rgba);
    if handle.id == 0 { return false; }
    images.glyphs.spills++;
    images.glyphs.spill_bytes += mask.rgba.len;
    ui::draw_image(ctx, box(r), ui::texture_image(handle), color(c.ink, c.opacity));
    true
}

// Queue only after the entire label has resolved. A missing glyph or full
// atlas leaves no partial draws in the host command stream.
fn draw_label(images: Images&, ctx: ui::Context, c: kgpui::Command, text: const u8[:], fonts: Fonts) -> bool {
    let r = c.rect;
    var family = fonts;
    let mono = c.monospace && fonts.monospace.len > 0;
    if mono { family.faces = fonts.monospace; }
    let scale = fonts.scale;
    if scale < 1 || scale > 8 || !(r.w > 0 && r.h > 0) { return false; }
    let clip = kgpui::intersection(c.clip, r);
    if clip.w <= 0 || clip.h <= 0 { return true; }
    var draws: GlyphDraw[>..] = [];
    match c.paint {
        Text t => {
            let size = (if t.size > 0 { t.size } else { fonts.default_size }) * scale;
            let limit: f32 = if t.ellipsis { r.w * scale } else { -1.0 };
            var layout = kgpui::LabelLayout { .. };
            if !layout.layout_weighted(family.faces, text, size, t.weight, limit, if t.rtl { kgpui::Direction.Rtl } else { kgpui::Direction.Ltr }, t.spacing * scale) { return false; }
            let x = r.x * scale + kgpui::label_offset(r.w * scale - layout.width, t.left, t.right);
            let y = r.y * scale + (r.h * scale + layout.ascent + layout.descent) / 2;
            for glyph in layout.glyphs {
                let origin = kgpui::Point { x + glyph.x, y + glyph.y };
                // The atlas key includes a face index. Keep indices disjoint
                // across font stacks, even for glyphs with the same ID.
                var keyed = glyph;
                if mono { keyed.face += fonts.faces.len; }
                let stamp = kgpui::glyph_stamp(keyed, origin, size, scale);
                let tile, ready = images.cache_glyph(family.faces[glyph.face], glyph.id, stamp, scale);
                if !ready { return images.spill_label(ctx, c, family, layout, size, t.left, t.right); }
                if tile.region.w > 0 { draws.push(GlyphDraw { tile, stamp.x, stamp.y }); }
            }
        },
        _ => { return false; },
    }
    ui::push_scissor(ctx, box(clip));
    for draw in draws {
        let tile = draw.tile;
        let handle = images.sheets[tile.page];
        let image = ui::subimage_id(handle.id, ATLAS_SIDE, ATLAS_SIDE, box(tile.region));
        let p = tile.offset;
        ui::draw_image(ctx, ui::rect(draw.x + p.x, draw.y + p.y, p.w, p.h), image, color(c.ink, c.opacity));
    }
    true
}
