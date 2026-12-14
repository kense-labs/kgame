namespace kgpui;
import math;

// Horizontal AAT track zero. Sizes are 16.16 point sizes, corrections
// are signed design units. Font size in pixels is independent of ptem.
fn font_tracking(face: TrueTypeFace) -> i64 {
    let s = face.tracking;
    let size = face.point_size;
    if s.len < 12 || tt32(s, 0) != 65536 || tt16(s, 4) != 0 || !(size > 0) || !is_finite(size) { return 0; }
    let h = tt16(s, 6);
    if h < 12 || h + 8 > s.len { return 0; }
    let tracks = tt16(s, h);
    let n = tt16(s, h + 2);
    let sizes = tt32(s, h + 4);
    if n == 0 || sizes + 4 * n > s.len || h + 8 + tracks * 8 > s.len { return 0; }
    for i in tracks {
        let p = h + 8 + i * 8;
        if tt32(s, p) != 0 { continue; }
        let values = tt16(s, p + 6);
        if values + 2 * n > s.len { return 0; }
        var lo = 0;
        var hi = n;
        while lo < hi {
            let mid = (lo + hi) / 2;
            if axis_fixed(s, sizes + 4 * mid) < size { lo = mid + 1; } else { hi = mid; }
        }
        if lo == 0 || lo == n { return tt_signed(tt16(s, values + min(lo, n - 1) * 2), 65536); }
        let a = axis_fixed(s, sizes + (lo - 1) * 4);
        let b = axis_fixed(s, sizes + lo * 4);
        if b <= a { return 0; }
        let left = tt_signed(tt16(s, values + (lo - 1) * 2), 65536);
        let right = tt_signed(tt16(s, values + lo * 2), 65536);
        return floor(left + (right - left) * ((size - a) / (b - a)) + 0.5) as i64;
    }
    0
}
