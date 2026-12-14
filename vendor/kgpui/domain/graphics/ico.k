namespace kgpui;
import binary;
import math;
import std;

struct IconEntry { width: i64, height: i64, depth: i64, start: i64, size: i64 }
fn icon_score(entry: IconEntry, target: i64) -> i64 {
    let area = entry.width * entry.height;
    if target == 0 { return entry.depth * 65537 + area; }
    // Prefer a representation that can be scaled down, then the closest
    // dimensions. Depth breaks ties between otherwise equal candidates.
    let enough = entry.width >= target && entry.height >= target;
    let distance = abs(entry.width - target) + abs(entry.height - target);
    (if enough { 1000000000 } else { 0 }) - distance * 65536 + entry.depth
}
fn decode_render_ico(image: RenderImage&, data: const u8[:], target: i64 = 0) -> bool {
    if data.len < 22 || data.len > 67108864 || target < 0 || target > 4096 || binary::u32le(data, 0) != 65536 { return false; }
    let count: i64 = binary::u16le(data, 4);
    let directory = 6 + 16 * count;
    if count == 0 || directory > data.len { return false; }
    var best = IconEntry { .. };
    for i in count {
        let at = 6 + 16 * i;
        let entry = IconEntry {
            width:  if data[at] == 0 { 256 } else { data[at] },
            height: if data[at + 1] == 0 { 256 } else { data[at + 1] },
            depth:  binary::u16le(data, at + 6),
            start:  binary::u32le(data, at + 12), size: binary::u32le(data, at + 8),
        };
        if entry.start < directory || entry.size < 12 || entry.start + entry.size > data.len { return false; }
        if i == 0 || entry.icon_score(target) >= best.icon_score(target) { best = entry; }
    }
    let s = data[best.start..best.start + best.size];
    var pixels: u8[>..<] = [];
    if s[0] == 137 {
        if s.len < 24 || binary::u32be(s, 16) != best.width || binary::u32be(s, 20) != best.height { return false; }
        let w, h, ok = decode_png(pixels, s);
        if !ok || w != best.width || h != best.height { return false; }
    } else {
        var layout = Dib { .. };
        if !layout.dib_layout(s, 0, true) || layout.width != best.width || layout.height != best.height ||
            !layout.dib_pixels(s, pixels, true) { return false; }
    }
    image.set_rgba(best.width, best.height, pixels)
}
