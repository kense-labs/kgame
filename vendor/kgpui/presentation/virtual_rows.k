namespace kgpui;

// Materialize only the visible rows and the configured overscan. The builder
// adds one direct child per row and may build an arbitrary subtree beneath it.
fn virtual_rows<F>(ui: Elements&, parent: i64, list: ListState, h: Heights&) -> bool {
    if !ui.writable_record(parent) || !list.ready { ui.failed = true; return false; }
    let e = ui.records[parent].element;
    if e.style.scroll || e.style.inset_x != 0 || e.style.inset_y != 0 { ui.failed = true; return false; }
    ui.records[parent].element.style.clip = true;
    ui.records[parent].element.pointer_target = true;
    list.each_row(h) { index, r, mask =>
        if !ui.failed {
            let first = ui.records.len;
            let valid = ui.child_group(parent) { draft, p => F(&draft, p, index); };
            if !valid || first == ui.records.len || ui.records[first].parent != parent { ui.failed = true; }
            else {
                for i in first + 1..ui.records.len { if ui.records[i].parent < first { ui.failed = true; } }
                ui.records[first].element.style.offsets = Insets { left: px(0), top: px(r.y - list.view.viewport.y), .. };
                ui.records[first].element.style.position = absolute(percent(1), px(r.h));
            }
        }
    };
    !ui.failed
}
