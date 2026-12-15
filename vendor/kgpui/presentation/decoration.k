namespace kgpui;
import dictionary;
import std;

fn rounded_none(e: Element) -> Element { e.rounded(0) }
fn rounded_full(e: Element) -> Element { e.rounded(1000000) }
fn rounded_tl(e: Element, r: f32) -> Element { var v = e; v.corners.top_left = r; v }
fn rounded_tr(e: Element, r: f32) -> Element { var v = e; v.corners.top_right = r; v }
fn rounded_br(e: Element, r: f32) -> Element { var v = e; v.corners.bottom_right = r; v }
fn rounded_bl(e: Element, r: f32) -> Element { var v = e; v.corners.bottom_left = r; v }
fn rounded_t(e: Element, r: f32) -> Element { e.rounded_tl(r).rounded_tr(r) }
fn rounded_b(e: Element, r: f32) -> Element { e.rounded_bl(r).rounded_br(r) }
fn rounded_l(e: Element, r: f32) -> Element { e.rounded_tl(r).rounded_bl(r) }
fn rounded_r(e: Element, r: f32) -> Element { e.rounded_tr(r).rounded_br(r) }
fn border_widths(e: Element, b: BorderWidths) -> Element { var v = e; v.widths = b; v.layout_border = true; v }
fn border_x_1(e: Element) -> Element { e.border_l_1().border_r_1() }
fn border_y_1(e: Element) -> Element { e.border_t_1().border_b_1() }
fn border_b(e: Element, width: f32) -> Element { var b = e.widths; b.bottom = width; e.border_widths(b) }
fn border_t(e: Element, width: f32) -> Element { var b = e.widths; b.top = width; e.border_widths(b) }
fn border_l(e: Element, width: f32) -> Element { var b = e.widths; b.left = width; e.border_widths(b) }
fn border_r(e: Element, width: f32) -> Element { var b = e.widths; b.right = width; e.border_widths(b) }

fn fitted_corners(c: CornerRadii, box: Rect) -> CornerRadii {
    let r = max(0.0, min(box.w, box.h) / 2);
    CornerRadii { min(c.top_left, r), min(c.top_right, r), min(c.bottom_right, r), min(c.bottom_left, r) }
}
enum ElementShadows { None, One { a: BoxShadow }, Pair { a: BoxShadow, b: BoxShadow } }
fn shadow_none(e: Element) -> Element { var v = e; v.shadows = ElementShadows.None; v }
fn shadow(e: Element, a: BoxShadow) -> Element { var v = e; v.shadows = ElementShadows.One { a }; v }
fn shadow(e: Element, a: BoxShadow, b: BoxShadow) -> Element { var v = e; v.shadows = ElementShadows.Pair { a, b }; v }
fn elevation(y: f32, blur: f32, spread: f32, opacity: f32 = 0.1) -> BoxShadow {
    BoxShadow { Point { 0, y }, blur, spread, gray(0), opacity, false }
}
fn shadow_xs(e: Element) -> Element { e.shadow(elevation(1, 2, 0, 0.05)) }
fn shadow_sm(e: Element) -> Element { e.shadow(elevation(1, 3, 0), elevation(1, 2, -1)) }
fn shadow_md(e: Element) -> Element { e.shadow(elevation(4, 6, -1), elevation(2, 4, -2)) }
fn shadow_lg(e: Element) -> Element { e.shadow(elevation(10, 15, -3), elevation(4, 6, -4)) }
fn shadow_xl(e: Element) -> Element { e.shadow(elevation(20, 25, -5), elevation(8, 10, -6)) }
fn shadow_2xl(e: Element) -> Element { e.shadow(elevation(25, 50, -12, 0.25)) }

// Copy variable-length stacks into the same transaction as labels and listeners.
fn set_shadows(ui: Elements&, index: i64, layers: const BoxShadow[:]) -> bool {
    if !ui.writable_record(index) { return false; }
    for layer in layers {
        if !layer.valid_shadow() { ui.failed = true; return false; }
    }
    ui.records[index].shadow_start = ui.shadows.len;
    ui.records[index].shadow_count = layers.len;
    ui.shadows.append(layers);
    true
}
fn install_shadows(ui: Elements&, index: i64, style: ElementShadows) -> bool {
    match style {
        None => true,
        One s => ui.set_shadows(index, [s.a]),
        Pair s => ui.set_shadows(index, [s.a, s.b]),
    }
}

// Allocate disjoint contiguous keys downward, skipping even unpainted
// element IDs and any images already drawn by custom painters.
struct DecorationKeys { next: i64 = 9007199254740991 }
fn reserve_decorations(keys: DecorationKeys&, tree: Tree&, scene: Scene&, count: i64) -> i64 {
    if count <= 0 { return 0; }
    var free = 0;
    while free < count && keys.next > 0 {
        let key = keys.next;
        keys.next--;
        if tree.ids.get(key) { free = 0; continue; }
        if scene.images.get(key) { free = 0; continue; }
        free++;
    }
    if free < count { return 0; }
    keys.next + 1
}

// Keyboard focus decorates the existing box without changing its layout.
struct FocusBorder { active: bool, ink: Rgba, width: f32 }
fn focus_visible(e: Element, ink: Rgba, width: f32 = 1) -> Element {
    var v = e;
    v.keyboard_border = FocusBorder { true, ink, width };
    v
}
fn focus_visible(e: Element, ink: Color, width: f32 = 1) -> Element { e.focus_visible(rgba(ink), width) }
fn focus_visible(e: Element, ink: Hsla, width: f32 = 1) -> Element { e.focus_visible(ink.to_rgb(), width) }
fn scale_about(r:Rect,cx:f32,cy:f32,k:f32) -> Rect {
    Rect {cx+(r.x-cx)*k,cy+(r.y-cy)*k,r.w*k,r.h*k}
}
fn scale_paint_group(scene:Scene&,first:i64,box:Rect,k:f32) {
    let cx=box.x+box.w*0.5;
    let cy=box.y+box.h*0.5;
    for i in first..scene.commands.len {
        var c=scene.commands[i];
        c.rect=scale_about(c.rect,cx,cy,k);
        c.clip=scale_about(c.clip,cx,cy,k);
        match c.paint {
            Text t => { c.paint=Paint.Text {t.start,t.length,t.size*k,t.left,t.ellipsis,t.rtl,t.weight,t.right,t.spacing*k}; },
            Fill f => { c.paint=Paint.Fill { f.radius*k }; },
            Stroke b => { c.paint=Paint.Stroke { b.radius*k,b.width*k }; },
            Line l => { c.paint=Paint.Line { l.width*k }; },
            Path p => {
                for j in p.start..p.start+p.length {
                    let v=scene.points[j];
                    // Path vertices are offsets from the command centre.
                    scene.points[j]=Point {v.x*k,v.y*k};
                }
                c.paint=Paint.Path {p.start,p.length,p.width*k,p.period};
            },
            _ => {},
        }
        scene.commands[i]=c;
    }
}
struct BorderPass { index: i64, widths: BorderWidths, ink: Rgba, first:i64, border:bool }
fn queue_border(pending: BorderPass[>..<]&, index: i64, e: Element, keyboard_focus: bool, first:i64) {
    let focus = e.keyboard_border;
    let visible = keyboard_focus && !e.busy && !e.disabled && focus.active;
    let ink = if visible { focus.ink } else { e.border };
    let b = if visible { uniform_border(focus.width) } else { e.widths };
    let border=!ink.is_transparent() && b.top+b.bottom+b.left+b.right>0;
    if border || e.visual_scale!=1 { pending.push(BorderPass { index,b,ink,first,border }); }
}

// Layout order is preorder. Close pending borders at the exclusive end of
// each subtree, before beginning the next sibling.
fn close_borders(pending: BorderPass[>..<]&, position: i64, ui: Elements&, tree: Tree&, scene: Scene&, keys: DecorationKeys&, scale: f32) -> bool {
    while pending.len > 0 {
        let index = pending[pending.len - 1].index;
        let node = tree.nodes[index];
        if node.end > position { break; }
        let done = pending.pop();
        let e = ui.records[index].element;
        if done.border {
            let q = PaintQuad { node.bounds, e.corners.fitted_corners(node.bounds), solid_background(done.ink.ink, 0), done.widths, done.ink, e.stroke };
            let start = scene.commands.len;
            let key = keys.reserve_decorations(tree, scene, 1);
            if !scene.paint_quad(node.mask, q, key, scale) { return false; }
            if scene.commands.len > start { scene.commands[start].opacity *= e.alpha; }
        }
        if e.visual_scale!=1 { scale_paint_group(scene,done.first,node.bounds,e.visual_scale); }
    }
    true
}
