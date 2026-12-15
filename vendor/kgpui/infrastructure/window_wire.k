namespace windows;
import binary;
import std;
import math;

let MAX_PACKET = 67108864;
struct Cursor { bytes: const u8[:], pos: i64, failed: bool }
fn take(c: Cursor&, n: i64) -> const u8[:] {
    if c.failed || n < 0 || n > c.bytes.len - c.pos { c.failed = true; return c.bytes[..0]; }
    c.pos += n;
    c.bytes[c.pos - n..c.pos]
}
fn byte(c: Cursor&) -> u8 {
    let data = c.take(1);
    if c.failed { return 0; }
    data[0]
}
fn number(c: Cursor&) -> i64 {
    let data = c.take(4);
    if c.failed { return 0; }
    binary::u32le(data, 0)
}
fn long(c: Cursor&) -> i64 {
    let data = c.take(8);
    if c.failed { return 0; }
    binary::u64le(data, 0) as! i64
}
fn scalar(c: Cursor&) -> f32 {
    let n, valid = binary::read_f32le(c.take(4), 0);
    if !valid || !is_finite(n) { c.failed = true; return 0; }
    n
}
fn done(c: Cursor) -> bool { !c.failed && c.pos == c.bytes.len }
fn read_rect(c: Cursor&) -> kgpui::Rect {
    let x = c.scalar();
    let y = c.scalar();
    let w = c.scalar();
    let h = c.scalar();
    kgpui::Rect { x, y, w, h }
}
fn read_ink(c: Cursor&) -> kgpui::Color {
    let r = c.byte();
    let g = c.byte();
    let b = c.byte();
    kgpui::Color { r, g, b }
}
fn put(out: u8[>..]&, n: i64) { binary::write_u32le(out, n as u32); }
fn put_rect(out: u8[>..]&, r: kgpui::Rect) {
    binary::write_f32le(out, r.x);
    binary::write_f32le(out, r.y);
    binary::write_f32le(out, r.w);
    binary::write_f32le(out, r.h);
}
fn put_ink(out: u8[>..]&, color: kgpui::Color) {
    out.push(color.r);
    out.push(color.g);
    out.push(color.b);
}
// Send drawing data only. The parent owns the interaction and semantic trees.
fn encode_scene(scene: kgpui::Scene&, out: u8[>..]&) -> bool {
    if scene.points.len > 1048576 || scene.commands.len > 131072 || scene.bytes.len > MAX_PACKET - 16 { return false; }
    put(out, scene.bytes.len);
    out.append(scene.bytes);
    put(out, scene.points.len);
    for point in scene.points {
        binary::write_f32le(out, point.x);
        binary::write_f32le(out, point.y);
    }
    put(out, scene.commands.len);
    for cmd in scene.commands {
        put_rect(out, cmd.clip);
        put_rect(out, cmd.rect);
        put_ink(out, cmd.ink);
        if cmd.opacity != 1 {
            if !(cmd.opacity >= 0 && cmd.opacity < 1) { return false; }
            out.push(255);
            binary::write_f32le(out, cmd.opacity);
        }
        match cmd.paint {
            Fill f => { out.push(1); binary::write_f32le(out, f.radius); },
            Stroke s => { out.push(2); binary::write_f32le(out, s.radius); binary::write_f32le(out, s.width); },
            Ellipse => { out.push(3); },
            Line l => { out.push(4); binary::write_f32le(out, l.width); },
            Gradient g => { out.push(5); put_ink(out, g.end); out.push(if g.vertical { 1 } else { 0 }); },
            Path p => {
                out.push(6);
                put(out, p.start);
                put(out, p.length);
                binary::write_f32le(out, p.width);
                binary::write_f32le(out, p.period);
            },
            Text t => {
                out.push(7);
                put(out, t.start);
                put(out, t.length);
                binary::write_f32le(out, t.size);
                var flags: u8 = 0;
                if t.left && t.right { return false; }
                if t.left { flags |= 1; }
                if t.right { flags |= 16; }
                if t.ellipsis { flags |= 2; }
                if t.rtl { flags |= 4; }
                if t.weight < 0 || t.weight > 1000 { return false; }
                if t.weight > 0 { flags |= 8; }
                if !is_finite(t.spacing) { return false; }
                if t.spacing != 0 { flags |= 32; }
                out.push(flags);
                if t.weight > 0 { put(out, t.weight); }
                if t.spacing != 0 { binary::write_f32le(out, t.spacing); }
            },
            Image im => {
                out.push(8);
                binary::write_i64le(out, im.key);
                binary::write_i64le(out, im.version);
                put(out, im.width);
                put(out, im.height);
                put(out, im.start);
            },
            Asset a => {
                out.push(9);
                binary::write_i64le(out, a.key);
                binary::write_i64le(out, a.version);
            },
        }
    }
    out.len <= MAX_PACKET
}
fn decode_scene(data: const u8[:], scene: kgpui::Scene&) -> bool {
    if data.len > MAX_PACKET { return false; }
    var c = Cursor { bytes: data, .. };
    let length = c.number();
    let bytes = c.take(length);
    let count = c.number();
    if c.failed || count > 1048576 || count * 8 > data.len - c.pos { return false; }
    var points: kgpui::Point[>..] = [];
    for i in count {
        let x = c.scalar();
        let y = c.scalar();
        if c.failed { return false; }
        points.push(kgpui::Point { x, y });
    }
    let n = c.number();
    if n > 131072 || n * 36 > data.len - c.pos { return false; }
    var commands: kgpui::Command[>..] = [];
    for i in n {
        let clip = c.read_rect();
        let rect = c.read_rect();
        let color = c.read_ink();
        var kind = c.byte();
        var opacity: f32 = 1;
        if kind == 255 {
            opacity = c.scalar();
            if c.failed || opacity < 0 || opacity >= 1 { return false; }
            kind = c.byte();
        }
        var paint = kgpui::Paint.Ellipse;
        if kind == 1 { paint = kgpui::Paint.Fill { c.scalar() }; }
        else if kind == 2 {
            let radius = c.scalar();
            paint = kgpui::Paint.Stroke { radius, c.scalar() };
        } else if kind == 4 { paint = kgpui::Paint.Line { c.scalar() }; }
        else if kind == 5 {
            let end = c.read_ink();
            paint = kgpui::Paint.Gradient { end, c.byte() != 0 };
        } else if kind == 6 {
            let start = c.number();
            let len = c.number();
            let width = c.scalar();
            if start + len > count { return false; }
            paint = kgpui::Paint.Path { start, len, width, c.scalar() };
        } else if kind == 7 {
            let start = c.number();
            let len = c.number();
            let size = c.scalar();
            let flags = c.byte();
            if start + len > length || flags > 63 || (flags & 17) == 17 { return false; }
            let weight = if (flags & 8) != 0 { c.number() } else { 0 };
            if weight > 1000 || ((flags & 8) != 0 && weight == 0) { return false; }
            paint = kgpui::Paint.Text { start, len, size, (flags & 1) != 0, (flags & 2) != 0, (flags & 4) != 0, weight, (flags & 16) != 0, if (flags & 32) != 0 { c.scalar() } else { 0.0 } };
        } else if kind == 8 {
            let key = c.long();
            let version = c.long();
            let w = c.number();
            let h = c.number();
            let start = c.number();
            if key <= 0 || version < 0 || w < 1 || h < 1 || start > length || w > (length - start) / 4 / h { return false; }
            paint = kgpui::Paint.Image { key, version, w, h, start };
        } else if kind == 9 {
            let key = c.long();
            let version = c.long();
            if key <= 0 || version < 0 { return false; }
            paint = kgpui::Paint.Asset { key, version };
        } else if kind != 3 { return false; }
        if c.failed { return false; }
        commands.push(kgpui::Command { clip, rect, color, paint, opacity });
    }
    if !c.done() { return false; }
    scene.reset();
    scene.commands.append(commands);
    scene.points.append(points);
    scene.bytes.append(bytes);
    true
}
