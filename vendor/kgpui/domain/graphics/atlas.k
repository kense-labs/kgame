namespace kgpui;

// Shelf packing. Each page is pinned until all its draws have been submitted.
// Planning is side-effect free so a failed upload cannot publish a tile.
struct AtlasPage { x: i64, y: i64, row: i64, used: i64 }
struct AtlasPlacement { page: i64, x: i64, y: i64, next: AtlasPage, recycle: bool }
fn atlas_placement(pages: const AtlasPage[:], side: i64, width: i64, height: i64, frame: i64) -> AtlasPlacement {
    let none = AtlasPlacement { page: -1, .. };
    if frame <= 0 || width <= 0 || height <= 0 || width > side || height > side || side > 4096 { return none; }
    var oldest = -1;
    for i in pages.len {
        var p = pages[i];
        if p.used < frame && (oldest < 0 || p.used < pages[oldest].used) { oldest = i; }
        if p.x + width > side {
            p.x = 0;
            p.y += p.row;
            p.row = 0;
        }
        if p.y + height > side { continue; }
        let next = AtlasPage { p.x + width, p.y, max(p.row, height), frame };
        return AtlasPlacement { i, p.x, p.y, next, false };
    }
    if oldest < 0 { return none; }
    AtlasPlacement { oldest, 0, 0, AtlasPage { width, 0, height, frame }, true }
}
