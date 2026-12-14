namespace kgpui;

enum Toggled { False, True, Mixed }
fn role(e: Element, role: Role) -> Element { var v = e; v.semantic_role = role; v.explicit_role = true; v }
fn aria_toggled(e: Element, value: bool) -> Element { var v = e; v.checked = if value { 1 } else { 0 }; v }
fn aria_toggled(e: Element, value: Toggled) -> Element {
    var v = e;
    v.checked = match value { False => 0, True => 1, Mixed => 2 };
    v
}
fn aria_expanded(e: Element, value: bool) -> Element { var v = e; v.aria.expanded = if value { 1 } else { 0 }; v }
fn aria_selected(e: Element, value: bool) -> Element { var v = e; v.aria.selected = if value { 1 } else { 0 }; v }
fn aria_active_descendant(e: Element) -> Element { var v = e; v.aria.active_descendant = true; v }
fn aria_level(e: Element, n: i64) -> Element { var v = e; v.aria.level = if n > 0 { n } else { -1 }; v }
fn aria_size_of_set(e: Element, n: i64) -> Element { var v = e; v.aria.set_size = if n > 0 { n } else { -1 }; v }
fn aria_position_in_set(e: Element, n: i64) -> Element { var v = e; v.aria.position = if n > 0 { n } else { -1 }; v }
fn aria_numeric_value(e: Element, n: f64) -> Element { var v = e; v.aria.number = n; v.aria.has_number = true; v }
fn aria_min_numeric_value(e: Element, n: f64) -> Element { var v = e; v.aria.minimum = n; v.aria.has_min = true; v }
fn aria_max_numeric_value(e: Element, n: f64) -> Element { var v = e; v.aria.maximum = n; v.aria.has_max = true; v }
fn aria_numeric_value_step(e: Element, n: f64) -> Element { var v = e; v.aria.step = n; v.aria.has_step = true; v }

// Text is owned by the render draft. An explicit empty label overrides
// the default taken from the element's visible text.
struct AriaText { start: i64, end: i64 }
struct AriaStrings { label: AriaText, value: AriaText, description: AriaText, shortcuts: AriaText, named: bool }
enum AriaField { Label, Value, Description, Shortcuts }
fn aria_text(ui: Elements&, index: i64, field: AriaField, text: const u8[:]) -> bool {
    if !ui.writable_record(index) || !valid_utf8(text) { ui.failed = true; return false; }
    let start = ui.bytes.len;
    ui.bytes.append(text);
    let range = AriaText { start, ui.bytes.len };
    var fields = ui.records[index].strings;
    match field {
        Label => { fields.label = range; fields.named = true; },
        Value => { fields.value = range; },
        Description => { fields.description = range; },
        Shortcuts => { fields.shortcuts = range; },
    }
    ui.records[index].strings = fields;
    true
}
fn aria_label(ui: Elements&, index: i64, text: const u8[:]) -> bool { ui.aria_text(index, AriaField.Label, text) }
fn aria_value(ui: Elements&, index: i64, text: const u8[:]) -> bool { ui.aria_text(index, AriaField.Value, text) }
fn aria_description(ui: Elements&, index: i64, text: const u8[:]) -> bool { ui.aria_text(index, AriaField.Description, text) }
fn aria_keyshortcuts(ui: Elements&, index: i64, text: const u8[:]) -> bool { ui.aria_text(index, AriaField.Shortcuts, text) }
