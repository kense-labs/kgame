namespace kgpui;
import std;
import dictionary;
import math;

// A value describes one element. Its ID survives reordering. Layout indices
// and offsets into the associated text arena are local to one render.
struct Element {
    key_slot:          i64 = -1,
    keyboard_border:   FocusBorder,
    aria:              Aria, explicit_role: bool,
    shadows:           ElementShadows,
    handlers:          ElementHandlers,
    action_hooks:      ElementActions,
    drag_source:       DragSource, drop_target: DropTarget,
    has_drag_over:     bool, drag_over_kind: i64, drag_over_fill: Rgba,
    group_id:          u64,
    has_group_hover:   bool, group_hover_target: u64, group_hover_fill: Rgba,
    has_group_active:  bool, group_active_target: u64, group_active_fill: Rgba,
    has_group_focus:   bool, group_focus_target: u64, group_focus_fill: Rgba,
    has_group_drag:    bool, group_drag_target: u64, group_drag_kind: i64, group_drag_fill: Rgba,
    is_invisible:      bool, visibility_explicit: bool,
    has_underline:     bool, has_line_through: bool, decoration_explicit: bool,
    canvas_tag:        i64,
    sizing:            BoxSizing, direction_set: bool, layout_border: bool, logical_justify: bool, logical_self: bool,
    alignment:         TextAlign = TextAlign.Inherit, space: WhiteSpace = WhiteSpace.Inherit, max_lines: i64,
    tab:               TabPolicy,
    defer_paint:       bool, defer_priority: i64, anchor: AnchorSpec,
    prepaint_listener: i64,
    id:                i64, style: Style, content: Size,
    background:        QuadBackground, hover_fill: Rgba, pressed_fill: Rgba, disabled_fill: Rgba,
    pointer_target:    bool, has_within: bool, within_fill: Rgba,
    has_hover:         bool, has_pressed: bool, has_disabled: bool,
    corners:           CornerRadii, border: Rgba, widths: BorderWidths, stroke: BorderStyle = BorderStyle.Solid,
    ink:               Color, own_ink: bool, font_size: f32, ellipsis: bool,
    action:            i64, focusable: bool, disabled: bool, busy: bool, hidden: bool,
    cursor:            CursorStyle = CursorStyle.Inherit, semantic_role: Role = Role.Group, checked: i64 = -1,
    ring:              Color, ring_width: f32,
    alpha:             f32 = 1,
    visual_scale:      f32 = 1,
    paint_only:        bool,
    ink_alpha:         f32 = 1, weight: i64, leading: f32, spacing: f32,
}
fn div(id: i64, style: Style = Style { align_content: Justify.Stretch, .. }) -> Element { Element { id: id, style: style, .. } }
// A paint-only transform around the centre of a transient surface. Layout,
 // text wrapping, pointer targets and accessibility frames remain stable.
fn centered_scale(e:Element,factor:f32) -> Element {
    var out=e;
    out.visual_scale=clamp(factor,0.01,1.0);
    out
}
fn opacity(e: Element, factor: f32) -> Element { var out = e; out.alpha = factor; out }
fn row(e: Element, gap: f32 = 0) -> Element { var out = e; out.direction_set = true; out.style.flow = Flow.Row; out.style.gap = gap; out }
fn column(e: Element, gap: f32 = 0) -> Element { var out = e; out.direction_set = true; out.style.flow = Flow.Column; out.style.gap = gap; out }
fn padding(e: Element, x: f32, y: f32) -> Element { e.px(x).py(y) }
fn bg(e: Element, fill: QuadBackground) -> Element { var out = e; out.background = fill; out }
fn bg(e: Element, fill: Rgba) -> Element { e.bg(solid_background(fill)) }
fn bg(e: Element, fill: Hsla) -> Element { e.bg(solid_background(fill)) }
fn rounded(e: Element, radius: f32) -> Element { var out = e; out.corners = uniform_corners(radius); out }
fn outline(e: Element, ink: Rgba, width: f32, style: BorderStyle = BorderStyle.Solid) -> Element {
    var out = e; out.border = ink; out.layout_border = false; out.widths = uniform_border(width); out.stroke = style; out
}
fn font_weight(e: Element, weight: i64) -> Element { var out = e; out.weight = if weight > 0 { weight } else { -1 }; out }
fn letter_spacing(e: Element, pixels: f32) -> Element { var out = e; out.spacing = pixels; out }
fn line_height(e: Element, pixels: f32) -> Element { var out = e; out.leading = if pixels > 0 { pixels } else { -1 }; out }
fn text_size(e: Element, pixels: f32) -> Element { var out = e; out.font_size = if pixels > 0 { pixels } else { -1 }; out }
fn text_color(e: Element, ink: Rgba) -> Element { var out = e; out.ink = ink.ink; out.ink_alpha = ink.alpha; out.own_ink = true; out }
fn text_color(e: Element, ink: Color) -> Element { e.text_color(rgba(ink)) }
fn text_color(e: Element, ink: Hsla) -> Element { e.text_color(ink.to_rgb()) }
fn foreground(e: Element, ink: Color, size: f32 = 0) -> Element { var out = e; out.ink = ink; out.ink_alpha = 1; out.own_ink = true; out.font_size = size; out }
fn hover(e: Element, fill: Rgba) -> Element { var out = e; out.hover_fill = fill; out.has_hover = true; out }
fn pressed(e: Element, fill: Rgba) -> Element { var out = e; out.pressed_fill = fill; out.has_pressed = true; out }
fn when_disabled(e: Element, fill: Rgba) -> Element { var out = e; out.disabled_fill = fill; out.has_disabled = true; out }
fn focus_ring(e: Element, ink: Color, width: f32 = 2) -> Element { var out = e; out.ring = ink; out.ring_width = width; out }
fn track_focus(e: Element) -> Element { var out = e; out.focusable = true; out }
fn track_focus(e: Element, h: FocusHandle) -> Element {
    var out = e.track_focus();
    if h.id != e.id { out.id = 0; }
    out
}
fn tab_index(e: Element, index: i64) -> Element {
    var out = e.track_focus();
    out.tab.index = index;
    out.tab.stop = true;
    out
}
fn tab_stop(e: Element, enabled: bool) -> Element {
    var out = e;
    out.tab.stop = enabled;
    out
}
fn tab_group(e: Element) -> Element {
    var out = e;
    out.tab.group = true;
    out
}
fn track_pointer(e: Element) -> Element { var out = e; out.pointer_target = true; out }
fn focus_within(e: Element, fill: Rgba) -> Element { var out = e; out.has_within = true; out.within_fill = fill; out }
fn track_scroll(e: Element) -> Element { e.track_scroll(scroll_handle(e.id)) }
fn track_scroll(e: Element, h: ScrollHandle) -> Element {
    var out = e;
    if h.id != e.id { out.id = 0; }
    out.style.scroll = true;
    return out;
}
fn on_children_prepainted(e: Element, listener: i64) -> Element {
    var out = e; out.prepaint_listener = if listener > 0 { listener } else { -1 }; out
}
fn on_click(e: Element, action: i64, focusable: bool = true) -> Element {
    var out = e; out.action = if action > 0 { action } else { -1 }; out.focusable = focusable;
    if !out.explicit_role && out.semantic_role == Role.Group { out.semantic_role = Role.Button; }
    if out.cursor == CursorStyle.Inherit { out.cursor = CursorStyle.PointingHand; }
    out
}
fn accessible(e: Element, role: Role, checked: i64 = -1) -> Element { var out = e; out.semantic_role = role; out.explicit_role = true; out.checked = checked; out }
struct ElementRecord { element: Element, parent: i64, text: i64, name: i64, end: i64, context_start: i64 = 0, context_end: i64 = 0, highlight_start: i64 = 0, highlight_count: i64 = 0, paragraph: ParagraphMeasure = ParagraphMeasure { .. }, shadow_start: i64 = 0, shadow_count: i64 = 0, strings: AriaStrings = AriaStrings { .. } }
root struct Elements {
    issued:           i64, paths: PathEntry[>..<], key_bytes: u8[>..<], scratch: u8[>..],
    buckets:          dictionary<u64, i64>, high_ids: i64[>..<], explicit_high: dictionary<i64, bool>,
    scope:            ChildScope,
    shadows:          BoxShadow[>..<],
    highlights:       TextHighlight[>..<],
    listeners:        EventListener[>..<],
    action_listeners: ActionListener[>..<],
    metrics:          ClusterMetric[>..<], offsets: i64[>..<],
    failed:           bool, records: ElementRecord[>..<], bytes: u8[>..<],
}
fn child(ui: Elements&, parent: i64, element: Element, text: const u8[:] = "", name: const u8[:] = "") -> i64 {
    let i = ui.records.len;
    var e = element;
    if ui.failed || !ui.scope.accepts_child(parent) || parent < -1 || parent >= i || (parent == -1) != (i == 0) || e.id <= 0 || e.id > 9007199254740991 || e.prepaint_listener < 0 || e.action < 0 ||
        e.defer_priority < 0 || !valid_anchor(e.anchor) || (parent < 0 && (e.defer_paint || e.anchor.active)) ||
        !valid_drag_source(e.drag_source) || !valid_drop_target(e.drop_target) || e.drag_over_kind < 0 || e.group_drag_kind < 0 || e.canvas_tag < 0 ||
        e.checked < -1 || e.checked > 2 || !e.aria.valid_aria() || !valid_utf8(text) || !valid_utf8(name) {
        ui.failed = true; return -1;
    }
    for n in [e.keyboard_border.width, e.leading, e.font_size, e.content.width, e.content.height, e.ring_width, e.corners.top_left, e.corners.top_right, e.corners.bottom_left, e.corners.bottom_right, e.widths.top, e.widths.right, e.widths.bottom, e.widths.left] {
        if n < 0 || n > 1000000 || !is_finite(n) { ui.failed = true; return -1; }
    }
    for alpha in [e.keyboard_border.ink.alpha, e.ink_alpha, e.alpha, e.border.alpha, e.hover_fill.alpha, e.pressed_fill.alpha, e.disabled_fill.alpha, e.within_fill.alpha, e.drag_over_fill.alpha, e.group_hover_fill.alpha, e.group_active_fill.alpha, e.group_focus_fill.alpha, e.group_drag_fill.alpha] {
        if !(alpha >= 0 && alpha <= 1) { ui.failed = true; return -1; }
    }
    let brush, valid = prepare_quad_brush(e.background, Rect { 0, 0, 1, 1 }, 1, 1);
    if !valid || e.max_lines < 0 || e.font_size > 512 || e.weight < 0 || e.weight > 1000 || !is_finite(e.spacing) { ui.failed = true; return -1; }
    if !ui.bind_id(parent, e) { ui.failed = true; return -1; }
    if parent >= 0 {
        let p = ui.records[parent].element;
        if e.alignment == TextAlign.Inherit { e.alignment = p.alignment; }
        if e.space == WhiteSpace.Inherit { e.space = p.space; }
        if e.max_lines == 0 { e.max_lines = p.max_lines; }
        e.ellipsis = e.ellipsis || p.ellipsis;
        e.alpha *= p.alpha;
        e.paint_only = e.paint_only || p.paint_only;
        if !e.own_ink { e.ink = p.ink; e.ink_alpha = p.ink_alpha; }
        if e.weight == 0 { e.weight = p.weight; }
        if e.leading == 0 { e.leading = p.leading; }
        if e.font_size == 0 { e.font_size = p.font_size; }
        e.disabled = e.disabled || p.disabled || p.busy;
        if !e.visibility_explicit { e.is_invisible = p.is_invisible; }
        if !e.decoration_explicit {
            e.has_underline = p.has_underline;
            e.has_line_through = p.has_line_through;
        }
    } else if !e.explicit_role && e.semantic_role == Role.Group { e.semantic_role = Role.Window; }
    // An exiting overlay keeps its layout for painting. Immediately retire
    // its actions, pointer targets, focus stops and accessibility subtree.
    if e.paint_only {
        e.action=0;
        e.focusable=false;
        e.has_hover=false;
        e.has_pressed=false;
        e.pointer_target=false;
        e.cursor=CursorStyle.Inherit;
        e.disabled=true;
    }
    if e.max_lines > 0 && e.space == WhiteSpace.Inherit { e.space = WhiteSpace.Normal; }
    if !e.explicit_role && e.semantic_role == Role.Group && text.len > 0 { e.semantic_role = Role.Label; }
    let start = ui.bytes.len;
    ui.bytes.append(text);
    let split = ui.bytes.len;
    ui.bytes.append(name);
    ui.records.push(ElementRecord { element: e, parent: parent, text: start, name: split, end: ui.bytes.len, .. });
    if !ui.install_shadows(i, e.shadows) || !ui.register_handlers(i, e.handlers) || !ui.register_action_hooks(i, e.action_hooks) { return -1; }
    i
}
fn container<F>(ui: Elements&, parent: i64, element: Element, name: const u8[:] = "") -> i64 {
    let index = ui.child(parent, element, "", name);
    if index >= 0 { F(&ui, index); }
    index
}
// CRLF is one separator. A trailing break leaves a final empty row.
fn label_row(text: const u8[:], start: i64) -> i64, i64 {
    var i = start;
    while i < text.len {
        if text[i] == 13 && i + 1 < text.len && text[i + 1] == 10 { return i, i + 2; }
        if text[i] == 0xc2 && i + 1 < text.len && text[i + 1] == 0x85 { return i, i + 2; }
        if text[i] >= 10 && text[i] <= 13 { return i, i + 1; }
        if text[i] == 0xe2 && i + 2 < text.len && text[i + 1] == 0x80 && (text[i + 2] == 0xa8 || text[i + 2] == 0xa9) { return i, i + 3; }
        i++;
    }
    return i, i + 1;
}
fn label_rows(text: const u8[:]) -> i64 {
    var start = 0;
    var rows = 0;
    while start <= text.len {
        let end, next = label_row(text, start);
        rows++;
        start = next;
    }
    rows
}
fn measure_elements<F>(ui: Elements&) -> bool {
    ui.measure_styled() { text, e => F(text, e.font_size) }
}
fn measure_fonts(ui: Elements&, faces: const TrueTypeFace[:], default_size: f32 = 14, scale: i64 = 1) -> bool {
    ui.measure_runs() { text, e, widths =>
        let size = if e.font_size > 0 { e.font_size } else { default_size };
        var layout = LabelLayout { .. };
        if scale < 1 || scale > 8 || !(size > 0 && size <= 512) { Size { -1, -1 } }
        else if text.len == 0 { Size { 0, size } }
        else if !layout.layout_weighted(faces, text, size * scale, e.weight, -1, if e.style.rtl { Direction.Rtl } else { Direction.Ltr }, e.spacing * scale) { Size { -1, -1 } }
        else if e.space == WhiteSpace.Normal && !layout.cluster_advances(text, scale, widths) { Size { -1, -1 } }
        else { Size { ceil(layout.width / scale) + (if e.space == WhiteSpace.Normal { 0.0 } else { 2.5 }), ceil((layout.ascent - layout.descent) / scale) + (if e.space == WhiteSpace.Normal { 0.0 } else { 2.0 }) } }
    }
}
fn measure_styled<F>(ui: Elements&) -> bool {
    ui.measure_runs() { text, e, widths =>
        let size = F(text, e);
        if e.space == WhiteSpace.Normal {
            var at = 0;
            while at < text.len {
                let end = next_grapheme(text, at);
                widths.push(F(text[at..end], e).width);
                at = end;
            }
        }
        size
    }
}
fn measure_runs<F>(ui: Elements&) -> bool {
    var widths: f32[>..<] = [];
    var flags:  u8[>..<]  = [];
    ui.metrics.clear();
    ui.offsets.clear();
    if ui.failed { return false; }
    for i in ui.records.len {
        let record = ui.records[i];
        let e = record.element;
        let content = e.content;
        let wrap = e.space == WhiteSpace.Normal;
        if record.name == record.text || (!wrap && content.width > 0 && content.height > 0) { continue; }
        let text = ui.bytes[record.text..record.name];
        let first = ui.metrics.len;
        if wrap { line_breaks(text, flags); }
        var minimum: f32 = 0;
        var width:   f32 = 0;
        var height:  f32 = 0;
        var start = 0;
        var rows = 0;
        while start <= text.len {
            let end, next = label_row(text, start);
            widths.clear();
            let size = F(text[start..end], e, &widths);
            if wrap {
                var pos = start;
                var word: f32 = 0;
                for w in widths {
                    if pos >= end || !(w >= 0 && w <= 1000000) { ui.failed = true; return false; }
                    ui.offsets.push(pos);
                    pos = next_grapheme(text, pos);
                    let soft = flags[pos] != 0;
                    ui.metrics.push(ClusterMetric { w, false, soft });
                    word += w;
                    minimum = max(minimum, word);
                    if soft { word = 0; }
                }
                if pos != end { ui.failed = true; return false; }
                if end < text.len {
                    ui.offsets.push(end);
                    ui.metrics.push(ClusterMetric { 0, true, false });
                }
            }
            if !(size.width >= 0 && size.width <= 1000000 && size.height >= 0 && size.height <= 1000000) { ui.failed = true; return false; }
            width = max(width, size.width);
            height = max(height, size.height);
            rows++;
            start = next;
        }
        if e.leading > 0 { height = e.leading; }
        if e.max_lines > 0 { rows = min(rows, e.max_lines); }
        if wrap {
            if height <= 0 { ui.failed = true; return false; }
            ui.records[i].paragraph = ParagraphMeasure { start: first, count: ui.metrics.len - first, minimum: minimum, height: height, limit: e.max_lines, .. };
        }
        if height * rows > 1000000 { ui.failed = true; return false; }
        if content.width == 0 { ui.records[i].element.content.width = width; }
        if content.height == 0 { ui.records[i].element.content.height = height * rows; }
    }
    true
}
fn mount_elements(ui: Elements&, tree: Tree&, state: State&, viewport: Rect) -> bool {
    ui.mount_elements_with(tree, state, viewport) { draft => true }
}
fn mount_elements_with<F>(ui: Elements&, tree: Tree&, state: State&, viewport: Rect) -> bool {
    if ui.failed || ui.records.len == 0 || viewport.w <= 0 || viewport.h <= 0 || !is_finite(viewport.x + viewport.w) || !is_finite(viewport.y + viewport.h) { return false; }
    let prior_hover = state.hover;
    let committed = tree.rebuild(state, viewport) { draft =>
        var valid = true;
        for record in ui.records {
            let e = record.element;
            let flow = if record.parent < 0 { Flow.Column } else { draft.nodes[record.parent].style.flow };
            let reverse_wrap = record.parent >= 0 && draft.nodes[record.parent].style.wrap && draft.nodes[record.parent].style.wrap_reverse;
            let style, resolved = e.element_style(flow, reverse_wrap);
            if !resolved { valid = false; break; }
            let index = draft.add(record.parent, e.id, style);
            if index < 0 { valid = false; break; }
            // A decoration that observes pointer events keeps the enclosing
            // control's default action and focus without adding a Tab stop.
            if e.action > 0 || e.focusable { draft.nodes[index].control = index; }
            else if record.parent >= 0 { draft.nodes[index].control = draft.nodes[record.parent].control; }
            draft.nodes[index].tab = e.tab;
            draft.nodes[index].hidden = e.hidden;
            if e.defer_paint && !draft.set_deferred(index, e.defer_priority) { valid = false; break; }
            if e.anchor.active && !draft.set_anchor(index, e.anchor) { valid = false; break; }
            if record.context_end > record.context_start && !draft.set_key_context(index, ui.bytes[record.context_start..record.context_end]) { valid = false; break; }
            draft.nodes[index].drag_source = e.drag_source;
            draft.nodes[index].drop_target = e.drop_target;
            draft.nodes[index].group_id = e.group_id;
            draft.nodes[index].invisible = e.is_invisible;
            draft.nodes[index].paint_only = e.paint_only;
            draft.nodes[index].content = e.content;
            if record.name > record.text && e.content.height == 0 && e.leading > 0 {
                let count = label_rows(ui.bytes[record.text..record.name]);
                draft.nodes[index].content.height = e.leading * (if e.max_lines > 0 { min(count, e.max_lines) } else { count });
            }
            draft.nodes[index].cursor_style = e.cursor;
            if e.action > 0 || e.focusable || e.has_hover || e.pointer_target || e.has_pressed {
                let enabled = !e.disabled && !e.busy;
                draft.interact(index, e.focusable && !e.disabled, enabled);
            }
        }
        if valid {
            for h in ui.listeners { if !draft.attach_listener(h) { valid = false; break; } }
        }
        if valid {
            for h in ui.action_listeners { if !draft.attach_action_listener(h) { valid = false; break; } }
        }
        if valid && ui.metrics.len > 0 {
            draft.clusters.append(ui.metrics);
            for i in ui.records.len {
                if draft.nodes[i].tail < 0 { draft.nodes[i].paragraph = ui.records[i].paragraph; }
            }
        }
        if valid { valid = F(&draft) && ui.matches_tree(draft); }
        valid
    };
    if committed && prior_hover != 0 {
        for t in tree.targets { if t.id == prior_hover && t.enabled { state.hover = prior_hover; break; } }
    }
    committed
}
// Build a complete draft before publishing either side of the mapping.
fn render_elements<F>(ui: Elements&, tree: Tree&, state: State&, viewport: Rect) -> bool {
    var draft = Elements { .. };
    draft.prepare_ids(ui);
    defer ui.retain_allocations(draft);
    F(&draft);
    if !draft.mount_elements(tree, state, viewport) { return false; }
    ui.failed = false;
    ui.records.clear();
    ui.records.append(draft.records);
    ui.publish_ids(draft);
    ui.shadows.clear();
    ui.shadows.append(draft.shadows);
    ui.highlights.clear();
    ui.highlights.append(draft.highlights);
    ui.listeners.clear();
    ui.listeners.append(draft.listeners);
    ui.action_listeners.clear();
    ui.action_listeners.append(draft.action_listeners);
    ui.bytes.clear();
    ui.bytes.append(draft.bytes);
    ui.metrics.clear();
    ui.metrics.append(draft.metrics);
    ui.offsets.clear();
    ui.offsets.append(draft.offsets);
    true
}
fn element_action(ui: Elements&, tree: Tree&, id: i64) -> i64 {
    let found = tree.ids.get(id);
    guard found else { return 0; }
    let i: i64 = found;
    if i >= ui.records.len || !tree.nodes[i].active || !tree.nodes[i].enabled { return 0; }
    let owner = tree.nodes[i].control;
    if ui.records[i].element.id != id || owner < 0 || owner > i || !tree.nodes[owner].active || !tree.nodes[owner].enabled { return 0; }
    let e = ui.records[owner].element;
    if e.id == tree.nodes[owner].id { e.action } else { 0 }
}
fn element_fill(e: Element, state: State, within: bool = false, dragging_over: bool = false, grp_hover: bool = false, grp_active: bool = false, grp_focus: bool = false, grp_drag: bool = false) -> QuadBackground {
    if e.disabled || e.busy {
        if e.has_disabled { return solid_background(e.disabled_fill); }
    } else if e.has_drag_over && dragging_over { return solid_background(e.drag_over_fill); }
    else if e.has_group_drag && grp_drag { return solid_background(e.group_drag_fill); }
    else if e.has_pressed && state.capture == e.id && state.hover == e.id { return solid_background(e.pressed_fill); }
    else if e.has_group_active && grp_active { return solid_background(e.group_active_fill); }
    else if e.has_hover && state.hover == e.id { return solid_background(e.hover_fill); }
    else if e.has_group_hover && grp_hover { return solid_background(e.group_hover_fill); }
    else if e.has_within && within { return solid_background(e.within_fill); }
    else if e.has_group_focus && grp_focus { return solid_background(e.group_focus_fill); }
    e.background
}
fn matches_tree(ui: Elements&, tree: Tree&) -> bool {
    if ui.failed || ui.records.len == 0 || tree.nodes.len != ui.records.len { return false; }
    for i in ui.records.len {
        if ui.records[i].element.id != tree.nodes[i].id || ui.records[i].parent != tree.nodes[i].parent { return false; }
    }
    true
}
fn describe_elements(ui: Elements&, tree: Tree&, state: State, snapshot: Semantics&) -> bool {
    if !ui.matches_tree(tree) { return false; }
    snapshot.begin_semantics();
    var parents: i64[>..<] = [];
    parents.resize(ui.records.len, -1);
    for i in tree.order {
        let node = tree.nodes[i];
        let record = ui.records[i];
        let e = record.element;
        var parent = if i == 0 { -1 } else if node.defer_paint && parents[0] >= 0 { parents[0] } else { parents[node.parent] };
        parents[i] = parent;
        if e.paint_only || (i != 0 && (!node.active || node.invisible)) { continue; }
        var bounds = intersection(node.mask, node.bounds);
        if parent >= 0 { bounds = intersection(snapshot.nodes[parent].bounds, bounds); }
        if bounds.w <= 0 || bounds.h <= 0 { continue; }
        if i > 0 && parent < 0 { continue; }
        if !e.explicit_role && e.semantic_role == Role.Group && record.text == record.end && !e.focusable && record.strings == (AriaStrings { .. }) && e.aria == (Aria { .. }) && e.checked < 0 { continue; }
        let fields = record.strings;
        let start = if record.name == record.end { record.text } else { record.name };
        let label = if fields.named { fields.label } else { AriaText { start, record.end } };
        let semantic = SemanticNode { id: e.id, parent: parent, role: e.semantic_role, bounds: bounds, enabled: !e.disabled, focusable: node.focusable, busy: e.busy, checked: e.checked, aria: e.aria, .. };
        let index = snapshot.add_semantic(semantic, ui.bytes[label.start..label.end], ui.bytes[fields.value.start..fields.value.end],
            ui.bytes[fields.description.start..fields.description.end], ui.bytes[fields.shortcuts.start..fields.shortcuts.end]);
        if index < 0 { return false; }
        parents[i] = index;
        if e.id == state.focus && node.focusable { snapshot.focus = e.id; }
    }
    true
}
fn paint_elements(ui: Elements&, tree: Tree&, state: State, scene: Scene&, scale: f32 = 1, drag: DragSession = DragSession { .. }) -> bool {
    ui.paint_elements_with(tree, state, scene, scale, drag) { canvas, index, node => true }
}
fn paint_elements_with<F>(ui: Elements&, tree: Tree&, state: State, scene: Scene&, scale: f32 = 1, drag: DragSession = DragSession { .. }) -> bool {
    if !ui.matches_tree(tree) || !is_finite(scale) || scale <= 0 || scale > 8 { return false; }
    scene.reset();
    var pending: BorderPass[>..<] = [];
    var keys = DecorationKeys { .. };
    for i in tree.order {
        let n = tree.nodes[i];
        if !close_borders(pending, n.begin, ui, tree, scene, keys, scale) { return false; }
        if n.invisible { continue; }
        let box = n.bounds;
        let visible = intersection(n.mask, box);
        let record = ui.records[i];
        let e = record.element;
        let corners = e.corners.fitted_corners(box);
        let start = scene.commands.len;
        let layers = ui.shadows[record.shadow_start..record.shadow_start + record.shadow_count];
        var first_key = 0;
        if layers.len > 0 {
            first_key = keys.reserve_decorations(tree, scene, layers.len);
            if !scene.paint_drop_shadows(n.mask, box, corners, layers, first_key, scale) { return false; }
        }
        if visible.w <= 0 || visible.h <= 0 {
            for j in start..scene.commands.len { scene.commands[j].opacity *= e.alpha; }
            continue;
        }
        var visual = state;
        if (e.has_hover || e.has_pressed) && state.hover != 0 && tree.contains_target(e.id, state.hover) { visual.hover = e.id; }
        if e.has_pressed && state.capture != 0 && tree.contains_target(e.id, state.capture) { visual.capture = e.id; }
        let within = e.has_within && state.focus != 0 && tree.contains_target(e.id, state.focus);
        let dragging_over = e.has_drag_over && drag.is_drag_over(tree, e.id, e.drag_over_kind);
        var grp_hover = false;
        if e.has_group_hover && state.hover != 0 {
            let g = tree.group_ancestor(i, e.group_hover_target);
            if g >= 0 && tree.contains_target(tree.nodes[g].id, state.hover) { grp_hover = true; }
        }
        var grp_active = false;
        if e.has_group_active && state.capture != 0 && state.hover != 0 {
            let g = tree.group_ancestor(i, e.group_active_target);
            if g >= 0 && tree.contains_target(tree.nodes[g].id, state.capture) && tree.contains_target(tree.nodes[g].id, state.hover) { grp_active = true; }
        }
        var grp_focus = false;
        if e.has_group_focus && state.focus != 0 {
            let g = tree.group_ancestor(i, e.group_focus_target);
            if g >= 0 && tree.contains_target(tree.nodes[g].id, state.focus) { grp_focus = true; }
        }
        var grp_drag = false;
        if e.has_group_drag && drag.phase == DragPhase.Active {
            let g = tree.group_ancestor(i, e.group_drag_target);
            if g >= 0 && drag.is_drag_over(tree, tree.nodes[g].id, e.group_drag_kind) { grp_drag = true; }
        }
        let fill = e.element_fill(visual, within, dragging_over, grp_hover, grp_active, grp_focus, grp_drag);
        if !fill.is_transparent() {
            let q = PaintQuad { bounds: box, corners: corners, background: fill, .. };
            if !scene.paint_quad(n.mask, q, e.id, scale) { return false; }
        }
        if layers.len > 0 && !scene.paint_inset_shadows(n.mask, box, corners, layers, first_key, scale) { return false; }
        let keyboard_focus = n.active && state.keyboard && e.id == state.focus;
        queue_border(pending, i, e, keyboard_focus, start);
        if record.name > record.text {
            let text_box = n.style.content_box(box);
            if text_box.w > 0 && text_box.h > 0 {
                if record.highlight_count > 0 {
                    ui.paint_styled_text(record, scene, visible, text_box, n.style.rtl);
                } else {
                    ui.paint_label_rows(record, scene, visible, text_box, n.style.rtl);
                }
            }
        }
        if !F(&scene, i, n) { return false; }
        if keyboard_focus && e.ring_width > 0 {
            let w = e.ring_width;
            scene.draw(n.mask, Rect { box.x - w, box.y - w, box.w + 2 * w, box.h + 2 * w }, e.ring, Paint.Stroke { corners.top_left + w, w });
        }
        // Include custom paint and focus rings. Never mutate cached image pixels.
        if e.alpha != 1 {
            for j in start..scene.commands.len { scene.commands[j].opacity *= e.alpha; }
        }
    }
    close_borders(pending, tree.order.len, ui, tree, scene, keys, scale)
}
