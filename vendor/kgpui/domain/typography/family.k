namespace kgpui;

fn same_family(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len {
        if a[i] == b[i] { continue; }
        let upper = min(a[i], b[i]);
        if upper < 65 || upper > 90 || max(a[i], b[i]) != upper + 32 { return false; }
    }
    true
}
// CSS weight search has a special interval from 400 through 500.
fn weight_rank(want: i64, have: i64) -> i64 {
    if want < 400 { return if have <= want { want - have } else { have }; }
    if want > 500 { return if have >= want { have - want } else { 1001 - have }; }
    if have >= want && have <= 500 { return have - want; }
    if have < want { return 500 - have; }
    have
}
// Width, slant and weight are compared lexicographically. Equal matches
// retain caller order so the returned index is also a stable face key.
fn match_font(faces: const TrueTypeFace[:], family: const u8[:], weight: i64 = 400, italic: bool = false, width: i64 = 5, language: i64 = 0x409) -> i64 {
    if family.len == 0 || weight < 1 || weight > 1000 || width < 1 || width > 9 { return -1; }
    var name: u8[>..<] = [];
    var best = -1;
    var score = 0;
    for i in faces.len {
        let f = faces[i];
        if !f.font_name(name, 16, language) || !same_family(name, family) {
            if !f.font_name(name, 1, language) || !same_family(name, family) { continue; }
        }
        let w = f.width_class;
        let distance = if width <= 5 {
            if w <= width { width - w } else { w }
        } else {
            if w >= width { w - width } else { 10 - w }
        };
        let rank = distance * 2048 + (if italic == f.italic { 0 } else { 1024 }) + weight_rank(weight, f.weight);
        if best < 0 || rank < score {
            best = i;
            score = rank;
            if rank == 0 { break; }
        }
    }
    best
}

// Keep the caller's family fallback order. Sort only sibling weights,
// then map glyphs back to stable face ids before atlas lookup.
fn layout_weighted(layout: LabelLayout&, faces: const TrueTypeFace[:], text: const u8[:], size: f32, weight: i64, limit: f32 = -1, direction: Direction = Direction.Auto, spacing: f32 = 0) -> bool {
    if weight < 0 || weight > 1000 || faces.len > 64 { return false; }
    if weight == 0 || faces.len < 2 { return layout.layout_label(faces, text, size, limit, direction, spacing); }
    var order:  i64[>..<] = [];
    var family: u8[>..<]  = [];
    var name:   u8[>..<]  = [];
    for i in faces.len {
        let face = faces[i];
        order.push(i);
        if !face.font_name(family, 16) && !face.font_name(family, 1) { continue; }
        let rank = weight_rank(weight, face.weight);
        var slot = i;
        for step in i {
            let j = i - step - 1;
            let prior = faces[order[j]];
            if prior.italic != face.italic || prior.width_class != face.width_class { continue; }
            if !prior.font_name(name, 16) && !prior.font_name(name, 1) { continue; }
            if !same_family(name, family) { continue; }
            if weight_rank(weight, prior.weight) <= rank { break; }
            order[slot] = order[j];
            slot = j;
        }
        order[slot] = i;
    }
    var changed = false;
    for i in order.len { if order[i] != i { changed = true; break; } }
    if !changed { return layout.layout_label(faces, text, size, limit, direction, spacing); }
    var selected: TrueTypeFace[>..] = [];
    for id in order { selected.push(faces[id]); }
    if !layout.layout_label(selected, text, size, limit, direction, spacing) { return false; }
    for i in layout.glyphs.len { layout.glyphs[i].face = order[layout.glyphs[i].face]; }
    true
}
