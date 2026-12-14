namespace kgpui;

// FNV-1a 64-bit tag for named style groups (nonzero for any nonempty name).
fn group_tag(name: const u8[:]) -> u64 {
    if name.len == 0 { return 0; }
    var h: u64 = 14695981039346656037;
    for b in name {
        h ^= b;
        h *= 1099511628211;
    }
    if h == 0 { 1 } else { h }
}

fn group(e: Element, name: const u8[:]) -> Element {
    var v = e.track_pointer();
    v.group_id = group_tag(name);
    if name.len == 0 { v.id = 0; }
    v
}

fn group_id(e: Element, tag: u64) -> Element {
    var v = e.track_pointer();
    v.group_id = tag;
    if tag == 0 { v.id = 0; }
    v
}

fn group_hover(e: Element, name: const u8[:], fill: Rgba) -> Element {
    var v = e;
    v.has_group_hover = true;
    v.group_hover_target = group_tag(name);
    v.group_hover_fill = fill;
    if name.len == 0 { v.id = 0; }
    v
}
fn group_hover(e: Element, name: const u8[:], fill: Hsla) -> Element { e.group_hover(name, fill.to_rgb()) }

fn group_active(e: Element, name: const u8[:], fill: Rgba) -> Element {
    var v = e;
    v.has_group_active = true;
    v.group_active_target = group_tag(name);
    v.group_active_fill = fill;
    if name.len == 0 { v.id = 0; }
    v
}
fn group_active(e: Element, name: const u8[:], fill: Hsla) -> Element { e.group_active(name, fill.to_rgb()) }

fn group_focus(e: Element, name: const u8[:], fill: Rgba) -> Element {
    var v = e;
    v.has_group_focus = true;
    v.group_focus_target = group_tag(name);
    v.group_focus_fill = fill;
    if name.len == 0 { v.id = 0; }
    v
}
fn group_focus(e: Element, name: const u8[:], fill: Hsla) -> Element { e.group_focus(name, fill.to_rgb()) }

fn group_drag_over(e: Element, name: const u8[:], fill: Rgba, kind: i64 = 0) -> Element {
    var v = e;
    v.has_group_drag = true;
    v.group_drag_target = group_tag(name);
    v.group_drag_kind = if kind >= 0 { kind } else { -1 };
    v.group_drag_fill = fill;
    if name.len == 0 { v.id = 0; }
    v
}
fn group_drag_over(e: Element, name: const u8[:], fill: Hsla, kind: i64 = 0) -> Element { e.group_drag_over(name, fill.to_rgb(), kind) }

// Visibility keeps layout geometry intact while omitting paint and hit targets.
fn invisible(e: Element) -> Element {
    var v = e;
    v.is_invisible = true;
    v.visibility_explicit = true;
    v
}
fn visible(e: Element) -> Element {
    var v = e;
    v.is_invisible = false;
    v.visibility_explicit = true;
    v
}

// Text decorations inherit down unless explicitly cleared.
fn underline(e: Element) -> Element {
    var v = e;
    v.has_underline = true;
    v.decoration_explicit = true;
    v
}
fn line_through(e: Element) -> Element {
    var v = e;
    v.has_line_through = true;
    v.decoration_explicit = true;
    v
}
fn text_decoration_none(e: Element) -> Element {
    var v = e;
    v.has_underline = false;
    v.has_line_through = false;
    v.decoration_explicit = true;
    v
}

// Declarative CSS Grid builders over domain/layout/grid.k.
fn grid(e: Element, columns: i64, row_height: f32 = 24) -> Element {
    var v = e;
    v.direction_set = true;
    v.style.flow = Flow.Grid { columns, row_height };
    v
}
fn grid_cols(e: Element, columns: i64) -> Element { e.grid(columns) }
fn grid_dense(e: Element) -> Element { var v = e; v.style.dense = true; v }
fn col_span(e: Element, span: i64) -> Element { var v = e; v.style.col_span = span; v }
fn row_span(e: Element, span: i64) -> Element { var v = e; v.style.row_span = span; v }
fn col_start(e: Element, line: i64) -> Element { var v = e; v.style.col_start = line; v }
fn row_start(e: Element, line: i64) -> Element { var v = e; v.style.row_start = line; v }

// Declarative custom-paint canvas element.
fn canvas(id: i64, tag: i64 = 0) -> Element {
    var v = div(id);
    v.canvas_tag = if tag >= 0 { tag } else { -1 };
    v
}
fn canvas_tag(e: Element, tag: i64) -> Element {
    var v = e;
    v.canvas_tag = if tag >= 0 { tag } else { -1 };
    v
}
fn element_canvas_tag(ui: Elements&, index: i64) -> i64 {
    if index < 0 || index >= ui.records.len { return 0; }
    ui.records[index].element.canvas_tag
}
