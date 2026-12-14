namespace kgpui;

// Masks are local to a dev2 run. The first glyph of a ligature carries
// the input mask into the next lookup stage.
let DEV_HALF = 32;
let DEV_REPH = 64;
let DEV_MODIFIER = 128;
let DEV_LEFT = 256;
let DEV_BASE = 512;
fn devanagari(cp: i64) -> bool {
    (cp >= 0x900 && cp <= 0x97f) || (cp >= 0xa8e0 && cp <= 0xa8ff)
}
fn dev_consonant(cp: i64) -> bool {
    (cp >= 0x915 && cp <= 0x939) || (cp >= 0x958 && cp <= 0x95f) || (cp >= 0x978 && cp <= 0x97f)
}
fn dev_stage(tag: const u8[:]) -> i64 {
    if tag == "locl" || tag == "ccmp" { return 0; }
    if tag == "nukt" { return 1; }
    if tag == "akhn" { return 2; }
    if tag == "rphf" { return 3; }
    if tag == "rkrf" { return 4; }
    if tag == "pref" { return 5; }
    if tag == "blwf" { return 6; }
    if tag == "abvf" { return 7; }
    if tag == "half" { return 8; }
    if tag == "pstf" { return 9; }
    if tag == "vatu" { return 10; }
    if tag == "cjct" { return 11; }
    if tag == "pres" || tag == "abvs" || tag == "blws" || tag == "psts" || tag == "haln" ||
        tag == "calt" || tag == "clig" || tag == "rclt" || tag == "rlig" { return 12; }
    -2
}
fn dev_script(face: TrueTypeFace) -> bool {
    ot_find(ot_child(face.substitutions, 4), "dev2").len > 0
}
fn dev_covers(face: TrueTypeFace, units: const NormalScalar[:]) -> bool {
    for u in units {
        if u.cp != 0x200c && u.cp != 0x200d && face.glyph_id(u.cp) == 0 { return false; }
    }
    true
}
fn dev_cluster(face: TrueTypeFace, run: GlyphRun&, cluster: const u8[:], start: i64, units: NormalScalar[>..<]&) -> bool {
    if !normalized_scalars(cluster, units, Normalization.NFD) { return false; }
    var base = -1;
    for i in units.len {
        if dev_consonant(units[i].cp) { base = i; }
    }
    let reph = base >= 2 && units[0].cp == 0x930 && units[1].cp == 0x94d && dev_consonant(units[2].cp);
    // A trailing rakar belongs to the base. Never turn that base into
    // a half form merely because the syllable has a final visible halant.
    if base >= 2 && units[base].cp == 0x930 && units[base - 1].cp == 0x94d && dev_consonant(units[base - 2].cp) &&
        base + 1 < units.len && units[base + 1].cp == 0x94d { base -= 2; }
    var origin = start;
    for i in units.len {
        let cp = units[i].cp;
        if dev_consonant(cp) { origin = start + units[i].start; }
        let control = cp == 0x200c || cp == 0x200d;
        let id = if control { face.count } else { face.glyph_id(cp) };
        if id == 0 { return false; }
        var form = 0;
        if i == 0 && reph { form = DEV_REPH; }
        else if cp == 0x93f { form = DEV_LEFT; }
        else if cp <= 0x903 || (cp >= 0x951 && cp <= 0x954) { form = DEV_MODIFIER; }
        else if dev_consonant(cp) {
            form = DEV_BASE;
            var j = i + 1;
            if j < units.len && units[j].cp == 0x93c { j++; }
            if j + 1 < units.len && units[j].cp == 0x94d && units[j + 1].cp != 0x200c &&
                (i < base || units[j + 1].cp == 0x200d) { form = DEV_HALF | DEV_BASE; }
        }
        run.glyphs.push(PositionedGlyph { id: id, start: origin, end: start + cluster.len, form: form, .. });
    }
    true
}
fn dev_input(face: TrueTypeFace, run: GlyphRun&, text: const u8[:]) -> bool {
    var at = 0;
    var units: NormalScalar[>..<] = [];
    while at < text.len {
        let end = next_grapheme(text, at);
        if !face.dev_cluster(run, text[at..end], at, units) { return false; }
        at = end;
    }
    true
}
// Move only a substituted reph. A visible Ra and halant stay in place.
// Keep syllable modifiers after the reph and pre-base vowels before half forms.
fn dev_reorder(face: TrueTypeFace, run: GlyphRun&) {
    var at = 0;
    var ordered: PositionedGlyph[>..<] = [];
    let ra = face.glyph_id(0x930);
    let halant = face.glyph_id(0x94d);
    while at < run.glyphs.len {
        let begin = at;
        while at < run.glyphs.len && run.glyphs[at].end == run.glyphs[begin].end { at++; }
        let first = run.glyphs[begin];
        let reph = first.form == DEV_REPH && first.id != ra;
        var origin = first.start;
        var left = begin;
        var split = at;
        for i in begin..at {
            if (run.glyphs[i].form & DEV_BASE) != 0 { origin = run.glyphs[i].start; }
            else { run.glyphs[i].start = origin; }
            if run.glyphs[i].id == halant && i + 1 < at && run.glyphs[i + 1].form != DEV_LEFT {
                left = i + 1;
                split = min(split, left);
            }
        }
        // Merge only the byte intervals crossed by a reordered glyph.
        if reph {
            for i in begin..split { run.glyphs[i].start = first.start; }
        }
        if !reph || split < at {
            for i in left..at {
                if run.glyphs[i].form == DEV_LEFT {
                    origin = run.glyphs[left].start;
                    for j in left..at { run.glyphs[j].start = origin; }
                    break;
                }
            }
        }
        var end = first.end;
        var j = at;
        while j > begin {
            j--;
            if j + 1 < at && run.glyphs[j].start < run.glyphs[j + 1].start { end = run.glyphs[j + 1].start; }
            run.glyphs[j].end = end;
        }
        for i in begin..left {
            if !(reph && i == begin) { ordered.push(run.glyphs[i]); }
            if reph && i + 1 == split { ordered.push(run.glyphs[begin]); }
        }
        for i in left..at { if run.glyphs[i].form == DEV_LEFT { ordered.push(run.glyphs[i]); } }
        var pending = reph && split == at;
        for i in left..at {
            let g = run.glyphs[i];
            if (reph && i == begin) || g.form == DEV_LEFT { continue; }
            if pending && g.form == DEV_MODIFIER { ordered.push(first); pending = false; }
            ordered.push(g);
        }
        if pending { ordered.push(first); }
    }
    run.glyphs.clear();
    run.glyphs.append(ordered);
}
