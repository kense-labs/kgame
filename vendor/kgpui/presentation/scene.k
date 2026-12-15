namespace kgpui;
import dictionary;

struct Face {
    fill:    Color, ink: Color, border: Color, radius: f32,
    outline: bool, transparent: bool,
}

enum Paint {
    Fill { radius: f32 },
    Stroke { radius: f32, width: f32 },
    Ellipse,
    Line { width: f32 },
    Path { start: i64, length: i64, width: f32, period: f32 },
    Gradient { end: Color, vertical: bool },
    Asset { key: i64, version: i64 },
    Image { key: i64, version: i64, width: i64, height: i64, start: i64 },
    Text { start: i64, length: i64, size: f32, left: bool, ellipsis: bool, rtl: bool, weight: i64 = 0, right: bool = false, spacing: f32 = 0 },
}
struct Command { clip: Rect, rect: Rect, ink: Color, paint: Paint, opacity: f32 = 1, monospace: bool = false }
struct ButtonInfo {
    id: i64, focusable: bool, enabled: bool, busy: bool, checked: i64, start: i64, length: i64, bounds: Rect,
}
struct ImageRef { version: i64, width: i64, height: i64, start: i64 }
root struct Scene {
    images:       dictionary<i64, ImageRef>,
    shadow_tiles: dictionary<i64, i64>, shadow_pixels: u8[>..<],
    points: Point[>..<], buttons: ButtonInfo[>..<], commands: Command[>..<], bytes: u8[>..<] }

fn reset(scene: Scene&) {
    scene.images.clear();
    scene.points.clear();
    scene.buttons.clear();
    scene.commands.clear();
    scene.bytes.clear();
}
fn draw(scene: Scene&, mask: Rect, r: Rect, ink: Color, paint: Paint) {
    if mask.w > 0 && mask.h > 0 { scene.commands.push(Command { mask, r, ink, paint }); }
}
fn label(scene: Scene&, mask: Rect, r: Rect, ink: Color, text: const u8[:], size: f32 = 0, left: bool = false, ellipsis: bool = false, rtl: bool = false, weight: i64 = 0, right: bool = false, spacing: f32 = 0) {
    let start = scene.bytes.len;
    scene.bytes.append(text);
    scene.draw(mask, r, ink, Paint.Text { start, text.len, if size > 0 && size <= 512 { size } else { 0 }, left, ellipsis, rtl, weight, right && !left, spacing });
}
fn surface(scene: Scene&, n: Node, face: Face, text: const u8[:], ring: Color) {
    let r = n.bounds;
    let mask = n.mask;
    let visible = intersection(mask, r);
    if visible.w <= 0 || visible.h <= 0 { return; }
    if face.outline {
        scene.draw(mask, Rect { r.x - 2, r.y - 2, r.w + 4, r.h + 4 }, ring, Paint.Stroke { face.radius + 2, 2 });
    }
    if !face.transparent {
        scene.draw(mask, r, face.fill, Paint.Fill { face.radius });
        scene.draw(mask, r, face.border, Paint.Stroke { face.radius, 1 });
    }
    if text.len > 0 { scene.label(visible, r, face.ink, text); }
}

fn describe_button(scene: Scene&, node: Node, name: const u8[:], busy: bool, checked: i64 = -1) {
    if !node.active { return; }
    let start = scene.bytes.len;
    scene.bytes.append(name);
    scene.buttons.push(ButtonInfo { node.id, node.focusable, node.enabled, busy, checked, start, name.len, intersection(node.bounds, node.mask) });
}

// Points are relative to the center of the destination. Width zero fills
// a convex polygon. Positive period rotates the path once per cycle.
fn path(scene: Scene&, mask: Rect, r: Rect, ink: Color, points: const Point[:], width: f32, period: f32 = 0) {
    if points.len < 2 || width < 0 || (width == 0 && points.len < 3) { return; }
    let start = scene.points.len;
    scene.points.append(points);
    scene.draw(mask, r, ink, Paint.Path { start, points.len, width, period });
}

// Each key and version identifies immutable, tightly packed RGBA8 pixels.
// Increment the version when replacing the pixels for a key.
fn image_rgba(scene: Scene&, mask: Rect, r: Rect, key: i64, version: i64, width: i64, height: i64, pixels: const u8[:]) -> bool {
    if key <= 0 || version < 0 || width <= 0 || height <= 0 || width > pixels.len / 4 / height ||
        width * height * 4 != pixels.len { return false; }
    if mask.w <= 0 || mask.h <= 0 { return true; }
    var start = scene.bytes.len;
    block {
        let image = scene.images.get(key);
        if image {
            if image.version != version || image.width != width || image.height != height { return false; }
            start = image.start;
        }
    }
    if start == scene.bytes.len {
        let added = scene.images.insert(key, ImageRef { version, width, height, start });
        scene.bytes.append(pixels);
    }
    scene.draw(mask, r, gray(255), Paint.Image { key, version, width, height, start });
    true
}
