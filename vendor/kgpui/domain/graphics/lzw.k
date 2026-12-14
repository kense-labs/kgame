namespace kgpui;
import std;

// GIF89a Appendix F and TIFF 6.0 section 13 differ in bit order and
// when the next width takes effect. Each entry extends an older string by
// one index. Prefix links therefore terminate without recursion.
fn decode_lzw(out: u8[>..<]&, data: const u8[:], minimum: i64, limit: i64, tiff: bool) -> bool {
    if minimum < 2 || minimum > 8 || limit <= 0 || limit > 268435456 { return false; }
    out.clear();
    let clear = 1 << minimum;
    var width = minimum + 1;
    var next = clear + 2;
    var previous = -1;
    var first = 0;
    var prefix = [0; 4096];
    var suffix = [0 as u8; 4096];
    var stack = [0 as u8; 4096];
    var bits = 0;
    var count = 0;
    var pos = 0;
    loop {
        while count < width {
            if pos >= data.len { return false; }
            if tiff { bits = bits * 256 + data[pos]; }
            else { bits |= (data[pos] as i64) << count; }
            count += 8;
            pos++;
        }
        count -= width;
        var code = 0;
        if tiff {
            code = bits >> count;
            bits &= (1 << count) - 1;
        } else {
            code = bits & ((1 << width) - 1);
            bits >>= width;
        }
        if code == clear {
            width = minimum + 1;
            next = clear + 2;
            previous = -1;
            continue;
        }
        if code == clear + 1 { return out.len == limit; }
        if code > next || (code == next && previous < 0) { return false; }
        var id = code;
        var used = 0;
        // A reference to the entry currently being defined expands to
        // the previous string followed by its own first character.
        if id == next {
            stack[used] = first as u8;
            used++;
            id = previous;
        }
        while id >= clear {
            stack[used] = suffix[id];
            used++;
            id = prefix[id];
        }
        first = id;
        if out.len + used + 1 > limit { return false; }
        out.push(first as u8);
        while used > 0 { used--; out.push(stack[used]); }
        // A full dictionary stays readable until an explicit clear.
        if previous >= 0 && next < 4096 {
            prefix[next] = previous;
            suffix[next] = first as u8;
            next++;
            if width < 12 && next + (if tiff { 1 } else { 0 }) == 1 << width { width++; }
        }
        previous = code;
    }
}
