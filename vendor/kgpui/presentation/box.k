namespace kgpui;
import std;
import math;

// Resolve padding and border exactly once per mount. Legacy outlines paint
// inside the element without changing the content area.
fn element_style(e: Element, parent: Flow, reverse_wrap: bool = false) -> Style, bool {
    let resolved, valid = e.sizing.resolve_box(e.style, parent);
    var s = resolved;
    // Logical Start/End follow writing direction. The layout engine uses
    // flex-relative edges, so convert after the final axis choices are known.
    if s.reverse && e.logical_justify {
        match s.justify {
            Start => { s.justify = Justify.End; },
            End => { s.justify = Justify.Start; },
            _ => {},
        }
    }
    if reverse_wrap && e.logical_self {
        match s.align_self {
            Start => { s.align_self = Align.End; },
            End => { s.align_self = Align.Start; },
            _ => {},
        }
    }
    if !valid || !(abs(s.bias_x) <= s.inset_x && abs(s.bias_y) <= s.inset_y) { return s, false; }
    if e.layout_border {
        let b = e.widths;
        // GPUI reserves transparent borders in layout but clips only painted edges.
        s.frame = if e.border.is_transparent() { Sides { .. } } else { Sides { b.left, b.right, b.top, b.bottom } };
        s.inset_x += (b.left + b.right) / 2;
        s.inset_y += (b.top + b.bottom) / 2;
        s.bias_x += (b.left - b.right) / 2;
        s.bias_y += (b.top - b.bottom) / 2;
    }
    if !valid_style(s) { return s, false; }
    let row = match parent { Row => true, _ => false };
    let main = s.inset_span(row);
    let cross = s.inset_span(!row);
    s.minimum = max(main, s.minimum);
    s.cross_min = max(cross, s.cross_min);
    if (s.maximum > 0 || s.zero_max) && main > s.maximum { s.maximum = main; s.zero_max = false; }
    if (s.cross_max > 0 || s.zero_cross_max) && cross > s.cross_max { s.cross_max = cross; s.zero_cross_max = false; }
    return s, true;
}

fn flex(e: Element) -> Element {
    var v = e;
    if !e.direction_set { v.style.flow = Flow.Row; }
    v
}
fn direction(e: Element, flow: Flow, reverse: bool) -> Element {
    var v = e; v.direction_set = true; v.style.flow = flow; v.style.reverse = reverse; v
}
fn flex_row(e: Element) -> Element { e.direction(Flow.Row, false) }
fn flex_col(e: Element) -> Element { e.direction(Flow.Column, false) }
fn flex_row_reverse(e: Element) -> Element { e.direction(Flow.Row, true) }
fn flex_col_reverse(e: Element) -> Element { e.direction(Flow.Column, true) }
fn flex_wrap(e: Element) -> Element { var v = e; v.style.wrap = true; v.style.wrap_reverse = false; v }
fn flex_wrap_reverse(e: Element) -> Element { var v = e; v.style.wrap = true; v.style.wrap_reverse = true; v }
fn flex_nowrap(e: Element) -> Element { var v = e; v.style.wrap = false; v.style.wrap_reverse = false; v }
fn flex_grow(e: Element, factor: f32 = 1) -> Element { var v = e; v.style.grow = factor; v }
fn flex_shrink(e: Element, factor: f32 = 1) -> Element { var v = e; v.style.shrink = factor; v }
fn flex_grow_0(e: Element) -> Element { e.flex_grow(0) }
fn flex_grow_1(e: Element) -> Element { e.flex_grow(1) }
fn flex_shrink_0(e: Element) -> Element { e.flex_shrink(0) }
fn flex_shrink_1(e: Element) -> Element { e.flex_shrink(1) }
fn flex_basis(e: Element, size: Length) -> Element { var v = e; v.sizing.basis = size; v }
fn flex_basis(e: Element, size: f32) -> Element { e.flex_basis(px(size)) }
fn flex_1(e: Element) -> Element { e.flex_grow(1).flex_shrink(1).flex_basis(percent(0)) }
fn flex_auto(e: Element) -> Element { e.flex_grow(1).flex_shrink(1).flex_basis(Length.Auto) }
fn flex_initial(e: Element) -> Element { e.flex_grow(0).flex_shrink(1).flex_basis(Length.Auto) }
fn flex_none(e: Element) -> Element { e.flex_grow(0).flex_shrink(0).flex_basis(Length.Auto) }
fn w(e: Element, size: Length) -> Element { var v = e; v.sizing.width = size; v }
fn h(e: Element, size: Length) -> Element { var v = e; v.sizing.height = size; v }
fn w(e: Element, size: f32) -> Element { e.w(px(size)) }
fn h(e: Element, size: f32) -> Element { e.h(px(size)) }
fn w_full(e: Element) -> Element { e.w(percent(1)) }
fn h_full(e: Element) -> Element { e.h(percent(1)) }
fn w_auto(e: Element) -> Element { e.w(Length.Auto) }
fn h_auto(e: Element) -> Element { e.h(Length.Auto) }
fn size(e: Element, value: Length) -> Element { e.w(value).h(value) }
fn size(e: Element, value: f32) -> Element { e.size(px(value)) }
fn size_auto(e: Element) -> Element { e.size(Length.Auto) }
fn size_full(e: Element) -> Element { e.size(percent(1)) }
fn square(e: Element, size: f32) -> Element { e.size(size) }
fn gap(e: Element, amount: f32) -> Element {
    var v = e; v.style.gap = amount; v.style.gap_x = Length.Auto; v.style.gap_y = Length.Auto; v
}
fn gap_x(e: Element, amount: f32) -> Element { var v = e; v.style.gap_x = px(amount); v }
fn gap_y(e: Element, amount: f32) -> Element { var v = e; v.style.gap_y = px(amount); v }
fn overflow_hidden(e: Element) -> Element { var v = e; v.style.clip = true; v.style.clip_padding = true; v }
fn overflow_visible(e: Element) -> Element { var v = e; v.style.clip = false; v.style.clip_padding = false; v }
fn border_color(e: Element, ink: Rgba) -> Element { var v = e; v.border = ink; v }
fn border_color(e: Element, ink: Hsla) -> Element { e.border_color(ink.to_rgb()) }
fn border_color(e: Element, ink: Color) -> Element { e.border_color(rgba(ink)) }
fn border_dashed(e: Element) -> Element { var v = e; v.stroke = BorderStyle.Dashed; v }
fn border_width(e: Element, width: f32) -> Element { var v = e; v.widths = uniform_border(width); v.layout_border = true; v }
fn p(e: Element, value: f32) -> Element { e.padding(value, value) }
fn px(e: Element, value: f32) -> Element { var v = e; v.style.inset_x = value; v.style.bias_x = 0; v }
fn py(e: Element, value: f32) -> Element { var v = e; v.style.inset_y = value; v.style.bias_y = 0; v }
fn min_w(e: Element, value: f32) -> Element { var v = e; v.sizing.min_w = if value >= 0 { value } else { -2 }; v }
fn min_h(e: Element, value: f32) -> Element { var v = e; v.sizing.min_h = if value >= 0 { value } else { -2 }; v }
fn max_w(e: Element, value: f32) -> Element { var v = e; v.sizing.max_w = if value >= 0 { value } else { -2 }; v }
fn max_h(e: Element, value: f32) -> Element { var v = e; v.sizing.max_h = if value >= 0 { value } else { -2 }; v }
fn pl(e: Element, value: f32) -> Element {
    var v = e;
    let other = e.style.inset_x - e.style.bias_x;
    v.style.inset_x = (value + other) / 2;
    v.style.bias_x = (value - other) / 2;
    v
}
fn pr(e: Element, value: f32) -> Element {
    var v = e;
    let other = e.style.inset_x + e.style.bias_x;
    v.style.inset_x = (value + other) / 2;
    v.style.bias_x = (other - value) / 2;
    v
}
fn pt(e: Element, value: f32) -> Element {
    var v = e;
    let other = e.style.inset_y - e.style.bias_y;
    v.style.inset_y = (value + other) / 2;
    v.style.bias_y = (value - other) / 2;
    v
}
fn pb(e: Element, value: f32) -> Element {
    var v = e;
    let other = e.style.inset_y + e.style.bias_y;
    v.style.inset_y = (value + other) / 2;
    v.style.bias_y = (other - value) / 2;
    v
}
fn border_0(e: Element) -> Element { e.border_width(0) }
fn border_l_0(e: Element) -> Element { var v = e; v.layout_border = true; v.widths.left = 0; v }
fn border_r_0(e: Element) -> Element { var v = e; v.layout_border = true; v.widths.right = 0; v }
fn border_t_0(e: Element) -> Element { var v = e; v.layout_border = true; v.widths.top = 0; v }
fn border_b_0(e: Element) -> Element { var v = e; v.layout_border = true; v.widths.bottom = 0; v }
fn border_1(e: Element) -> Element { e.border_width(1) }
fn border_l_1(e: Element) -> Element { var v = e; v.layout_border = true; v.widths.left = 1; v }
fn border_r_1(e: Element) -> Element { var v = e; v.layout_border = true; v.widths.right = 1; v }
fn border_t_1(e: Element) -> Element { var v = e; v.layout_border = true; v.widths.top = 1; v }
fn border_b_1(e: Element) -> Element { var v = e; v.layout_border = true; v.widths.bottom = 1; v }
fn border_2(e: Element) -> Element { e.border_width(2) }
fn border_l_2(e: Element) -> Element { var v = e; v.layout_border = true; v.widths.left = 2; v }
fn border_r_2(e: Element) -> Element { var v = e; v.layout_border = true; v.widths.right = 2; v }
fn border_t_2(e: Element) -> Element { var v = e; v.layout_border = true; v.widths.top = 2; v }
fn border_b_2(e: Element) -> Element { var v = e; v.layout_border = true; v.widths.bottom = 2; v }
fn items_start(e: Element) -> Element { var v = e; v.style.align = Align.Start; v }
fn items_center(e: Element) -> Element { var v = e; v.style.align = Align.Center; v }
fn items_end(e: Element) -> Element { var v = e; v.style.align = Align.End; v }
fn items_stretch(e: Element) -> Element { var v = e; v.style.align = Align.Stretch; v }
fn items_baseline(e: Element) -> Element { var v = e; v.style.align = Align.Baseline; v }
fn justify_start(e: Element) -> Element { var v = e; v.logical_justify = true; v.style.justify = Justify.Start; v }
fn justify_center(e: Element) -> Element { var v = e; v.style.justify = Justify.Center; v }
fn justify_end(e: Element) -> Element { var v = e; v.logical_justify = true; v.style.justify = Justify.End; v }
fn justify_between(e: Element) -> Element { var v = e; v.style.justify = Justify.Between; v }
fn justify_around(e: Element) -> Element { var v = e; v.style.justify = Justify.Around; v }
fn justify_evenly(e: Element) -> Element { var v = e; v.style.justify = Justify.Evenly; v }

fn self_start(e: Element) -> Element { var v = e; v.logical_self = true; v.style.align_self = Align.Start; v }
fn self_end(e: Element) -> Element { var v = e; v.logical_self = true; v.style.align_self = Align.End; v }
fn self_flex_start(e: Element) -> Element { var v = e; v.logical_self = false; v.style.align_self = Align.Start; v }
fn self_flex_end(e: Element) -> Element { var v = e; v.logical_self = false; v.style.align_self = Align.End; v }
fn self_center(e: Element) -> Element { var v = e; v.logical_self = false; v.style.align_self = Align.Center; v }
fn self_baseline(e: Element) -> Element { var v = e; v.logical_self = false; v.style.align_self = Align.Baseline; v }
fn self_stretch(e: Element) -> Element { var v = e; v.logical_self = false; v.style.align_self = Align.Stretch; v }
fn self_auto(e: Element) -> Element { var v = e; v.logical_self = false; v.style.align_self = Align.Inherit; v }
fn content_normal(e: Element) -> Element { var v = e; v.style.align_content = Justify.Stretch; v }
fn content_start(e: Element) -> Element { var v = e; v.style.align_content = Justify.Start; v }
fn content_end(e: Element) -> Element { var v = e; v.style.align_content = Justify.End; v }
fn content_center(e: Element) -> Element { var v = e; v.style.align_content = Justify.Center; v }
fn content_between(e: Element) -> Element { var v = e; v.style.align_content = Justify.Between; v }
fn content_around(e: Element) -> Element { var v = e; v.style.align_content = Justify.Around; v }
fn content_evenly(e: Element) -> Element { var v = e; v.style.align_content = Justify.Evenly; v }
fn content_stretch(e: Element) -> Element { var v = e; v.style.align_content = Justify.Stretch; v }

// Physical offsets retain their meaning under RTL and reversed flex axes.
fn absolute(e: Element) -> Element { var v = e; v.style.position = absolute(); v }
fn relative(e: Element) -> Element { var v = e; v.style.position = Position.Relative; v }
fn inset(e: Element, value: Length) -> Element {
    var v = e;
    v.style.offsets = Insets { left: value, right: value, top: value, bottom: value };
    v
}
fn inset(e: Element, value: f32) -> Element { e.inset(px(value)) }
fn inset_left(e: Element, value: Length) -> Element { var v = e; v.style.offsets.left = value; v }
fn inset_left(e: Element, value: f32) -> Element { e.inset_left(px(value)) }
fn right(e: Element, value: Length) -> Element { var v = e; v.style.offsets.right = value; v }
fn right(e: Element, value: f32) -> Element { e.right(px(value)) }
fn top(e: Element, value: Length) -> Element { var v = e; v.style.offsets.top = value; v }
fn top(e: Element, value: f32) -> Element { e.top(px(value)) }
fn bottom(e: Element, value: Length) -> Element { var v = e; v.style.offsets.bottom = value; v }
fn bottom(e: Element, value: f32) -> Element { e.bottom(px(value)) }
fn left(e: Element, value: Length) -> Element { e.inset_left(value) }
fn left(e: Element, value: f32) -> Element { e.inset_left(value) }
fn inset_x(e: Element, value: Length) -> Element { e.left(value).right(value) }
fn inset_x(e: Element, value: f32) -> Element { e.inset_x(px(value)) }
fn inset_y(e: Element, value: Length) -> Element { e.top(value).bottom(value) }
fn inset_y(e: Element, value: f32) -> Element { e.inset_y(px(value)) }

// Physical margins are resolved by layout after the containing width is known.
// Auto and explicit zero are distinct, including when a later edge overrides a pair.
fn margin(e: Element, value: Margin) -> Element { var v = e; v.style.margin = value; v }
fn ml(e: Element, value: Length) -> Element { var v = e; v.style.margin.left = value; v }
fn ml(e: Element, value: f32) -> Element { e.ml(px(value)) }
fn ml_auto(e: Element) -> Element { e.ml(Length.Auto) }
fn mr(e: Element, value: Length) -> Element { var v = e; v.style.margin.right = value; v }
fn mr(e: Element, value: f32) -> Element { e.mr(px(value)) }
fn mr_auto(e: Element) -> Element { e.mr(Length.Auto) }
fn mt(e: Element, value: Length) -> Element { var v = e; v.style.margin.top = value; v }
fn mt(e: Element, value: f32) -> Element { e.mt(px(value)) }
fn mt_auto(e: Element) -> Element { e.mt(Length.Auto) }
fn mb(e: Element, value: Length) -> Element { var v = e; v.style.margin.bottom = value; v }
fn mb(e: Element, value: f32) -> Element { e.mb(px(value)) }
fn mb_auto(e: Element) -> Element { e.mb(Length.Auto) }
fn mx(e: Element, value: Length) -> Element { e.ml(value).mr(value) }
fn mx(e: Element, value: f32) -> Element { e.mx(px(value)) }
fn mx_auto(e: Element) -> Element { e.mx(Length.Auto) }
fn my(e: Element, value: Length) -> Element { e.mt(value).mb(value) }
fn my(e: Element, value: f32) -> Element { e.my(px(value)) }
fn my_auto(e: Element) -> Element { e.my(Length.Auto) }
fn m(e: Element, value: Length) -> Element { e.margin(Margin { value, value, value, value }) }
fn m(e: Element, value: f32) -> Element { e.m(px(value)) }
fn m_auto(e: Element) -> Element { e.m(Length.Auto) }
