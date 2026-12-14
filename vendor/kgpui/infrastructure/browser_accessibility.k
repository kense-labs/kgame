namespace browser;
import dictionary;
import base64;
import math;
import std;

// A publication owns its DOM identity, even when an element ID is reused.
root struct Accessibility {
    window: i64, published_window: i64, epoch: i64, generation: i64,
    events: kgpui::AccessibleRequest[>..<], edits: kgpui::AccessibleRequest[>..<], pending: u8[>..<], bytes: u8[>..<],
}
fn web_role(role: kgpui::Role) -> const u8[:] {
    match role {
        Window => "group", Group => "group", Button => "button", Switch => "switch",
        CheckBox => "checkbox", TextField => "textbox", TextArea => "textbox", Label => "generic",
        List => "list", ListItem => "listitem", Link => "link", Dialog => "dialog",
        Alert => "alert", Article => "article", Cell => "cell", ColumnHeader => "columnheader",
        ComboBox => "combobox", Feed => "feed", Figure => "figure", Form => "form",
        Grid => "grid", GridCell => "gridcell", Heading => "heading", Image => "img",
        ListBox => "listbox", ListBoxOption => "option", Menu => "menu", MenuItem => "menuitem",
        MenuItemRadio => "menuitemradio", Meter => "meter", MultilineTextInput => "textbox", Navigation => "navigation",
        Paragraph => "paragraph", ProgressIndicator => "progressbar", RadioButton => "radio", RadioGroup => "radiogroup",
        Region => "region", Row => "row", RowGroup => "rowgroup", RowHeader => "rowheader",
        Slider => "slider", SpinButton => "spinbutton", Splitter => "separator", Status => "status",
        Tab => "tab", TabList => "tablist", TabPanel => "tabpanel", Table => "table",
        Timer => "timer", Toolbar => "toolbar", Tree => "tree", TreeGrid => "treegrid",
        TreeItem => "treeitem", MenuItemCheckBox => "menuitemcheckbox", TextInput => "textbox", SearchInput => "searchbox",
    }
}
fn html_text(out: u8[>..<]&, text: const u8[:]) {
    for c in text {
        if c == 38 { out.append("&amp;"); }
        else if c == 60 { out.append("&lt;"); }
        else if c == 62 { out.append("&gt;"); }
        else if c == 34 { out.append("&quot;"); }
        else if c == 39 { out.append("&#39;"); }
        else if c == 13 { out.append("&#13;"); }
        else if c == 0 { out.append("�"); }
        else { out.push(c); }
    }
}
fn attribute(out: u8[>..<]&, key: const u8[:], text: const u8[:]) {
    out.push(32); out.append(key); out.append("='");
    html_text(out, text);
    out.push(39);
}
fn flag_attribute(out: u8[>..<]&, key: const u8[:], flag: i64) {
    if flag >= 0 { attribute(out, key, if flag == 2 { "mixed" } else if flag == 1 { "true" } else { "false" }); }
}
enum Tag { Group, Button, Field, Area, Range, Spin }
fn tag(n: kgpui::SemanticNode) -> Tag {
    if n.first >= 0 { return Tag.Group; }
    match n.role {
        Button => Tag.Button, Switch => Tag.Button, CheckBox => Tag.Button, RadioButton => Tag.Button, Tab => Tag.Button,
        TextField => Tag.Field, TextInput => Tag.Field, SearchInput => Tag.Field,
        MultilineTextInput => Tag.Area, TextArea => Tag.Area,
        Slider => if n.adjustable() && n.aria.has_min && n.aria.has_max { Tag.Range } else { Tag.Group },
        SpinButton => if n.adjustable() { Tag.Spin } else { Tag.Group },
        _ => Tag.Group,
    }
}
fn open_node(s: kgpui::Semantics&, n: kgpui::SemanticNode, window: i64, epoch: i64, reported: i64, out: u8[>..<]&) {
    let kind = tag(n);
    let a = n.aria;
    let value = s.bytes[n.value..n.end];
    let label = s.bytes[n.name..n.value];
    match kind {
        Group => out.append("<div"),
        Button => out.append("<button type='button'"),
        Field => out.append(if n.role == kgpui::Role.SearchInput { "<input type='search'" } else { "<input type='text'" }),
        Area => out.append("<textarea"),
        Range => out.append("<input type='range'"),
        Spin => out.append("<input type='number'"),
    }
    let prefix = str("kgpui-", window, "-");
    attribute(out, "id", str(prefix, n.id));
    attribute(out, "data-window", str(window));
    attribute(out, "data-epoch", str(epoch));
    attribute(out, "data-node", str(n.id));
    attribute(out, "role", web_role(n.role));
    let enabled = n.enabled && !n.busy;
    if n.focusable && enabled { attribute(out, "tabindex", "0"); }
    else if kind != Tag.Group { attribute(out, "tabindex", "-1"); }
    if !enabled {
        attribute(out, "aria-disabled", "true");
        if kind != Tag.Group { out.append(" disabled"); }
    }
    if n.busy { attribute(out, "aria-busy", "true"); }
    if n.id == s.focus && reported != 0 {
        attribute(out, "data-focused", "true");
        if reported != n.id { attribute(out, "aria-activedescendant", str(prefix, reported)); }
    }
    if label.len > 0 { attribute(out, "aria-label", label); }
    if n.help_end > n.end { attribute(out, "aria-description", s.bytes[n.end..n.help_end]); }
    if n.keys_end > n.help_end { attribute(out, "aria-keyshortcuts", s.bytes[n.help_end..n.keys_end]); }
    flag_attribute(out, if n.role == kgpui::Role.Button { "aria-pressed" } else { "aria-checked" }, n.checked);
    flag_attribute(out, "aria-selected", a.selected);
    flag_attribute(out, "aria-expanded", a.expanded);
    if a.level > 0 { attribute(out, "aria-level", str(a.level)); }
    if a.position > 0 { attribute(out, "aria-posinset", str(a.position)); }
    if a.set_size > 0 { attribute(out, "aria-setsize", str(a.set_size)); }
    if a.has_number { attribute(out, "aria-valuenow", str(a.number)); }
    if a.has_min { attribute(out, "aria-valuemin", str(a.minimum)); }
    if a.has_max { attribute(out, "aria-valuemax", str(a.maximum)); }
    if !kgpui::editable(n.role) && value.len > 0 { attribute(out, "aria-valuetext", value); }
    if kind == Tag.Range || kind == Tag.Spin {
        if a.has_min { attribute(out, "min", str(a.minimum)); }
        if a.has_max { attribute(out, "max", str(a.maximum)); }
        if a.has_step { attribute(out, "step", str(a.step)); }
        attribute(out, "value", str(a.number));
    }
    if kind == Tag.Field { attribute(out, "value", value); }
    if kgpui::editable(n.role) {
        attribute(out, "data-anchor", str(n.anchor));
        attribute(out, "data-cursor", str(n.cursor));
    }
    let b = n.bounds;
    let parent = if n.parent < 0 { kgpui::Rect { .. } } else { s.nodes[n.parent].bounds };
    attribute(out, "style", str("position:absolute;box-sizing:border-box;margin:0;padding:0;border:0;left:", b.x - parent.x, "px;top:", b.y - parent.y, "px;width:", b.w, "px;height:", b.h, "px"));
    out.push(62);
    if kind == Tag.Area {
        // HTML strips one leading LF immediately after the opening tag.
        out.push(10); html_text(out, value);
    } else if n.role == kgpui::Role.Label || n.role == kgpui::Role.Paragraph || n.role == kgpui::Role.Heading {
        html_text(out, label);
    }
}
fn close_node(n: kgpui::SemanticNode, out: u8[>..<]&) {
    match tag(n) {
        Group => out.append("</div>"), Button => out.append("</button>"), Area => out.append("</textarea>"), _ => {},
    }
}

// Validate the ordered parent and sibling links before traversing. The
// output and any pending events survive a rejected publication.
fn valid_snapshot(s: kgpui::Semantics&) -> bool {
    if s.generation <= 0 || s.nodes.len == 0 || s.nodes.len > 16384 || s.bytes.len > 16777216 { return false; }
    var last:   i64[>..<] = [];
    var depths: i64[>..<] = [];
    var offset = 0;
    for i in s.nodes.len {
        let n = s.nodes[i];
        let index = s.ids.get(n.id);
        if !index || index != i || n.id <= 0 || n.parent < -1 || n.parent >= i || (i == 0) != (n.parent == -1) ||
            n.name != offset || n.value < n.name || n.end < n.value || n.help_end < n.end || n.keys_end < n.help_end ||
            n.keys_end > s.bytes.len || n.checked < -1 || n.checked > 2 || !n.aria.valid_aria() { return false; }
        let b = n.bounds;
        if b.w <= 0 || b.h <= 0 || !is_finite(b.x + b.w) || !is_finite(b.y + b.h) { return false; }
        if !kgpui::valid_utf8(s.bytes[n.name..n.value]) || !kgpui::valid_utf8(s.bytes[n.value..n.end]) ||
            !kgpui::valid_utf8(s.bytes[n.end..n.help_end]) || !kgpui::valid_utf8(s.bytes[n.help_end..n.keys_end]) { return false; }
        if min(n.anchor, n.cursor) < 0 || max(n.anchor, n.cursor) > kgpui::utf16_length(s.bytes[n.value..n.end]) { return false; }
        offset = n.keys_end;
        let depth = if i == 0 { 1 } else { depths[n.parent] + 1 };
        if depth > 128 { return false; }
        depths.push(depth);
        if i > 0 {
            let prior = last[n.parent];
            let link = if prior < 0 { s.nodes[n.parent].first } else { s.nodes[prior].next };
            if link != i { return false; }
            last[n.parent] = i;
        } else if n.next != -1 { return false; }
        last.push(-1);
    }
    for i in last.len {
        if s.nodes[i].last != last[i] { return false; }
        if last[i] < 0 {
            if s.nodes[i].first != -1 { return false; }
        } else if s.nodes[last[i]].next != -1 { return false; }
    }
    offset == s.bytes.len
}
fn publish(host: Accessibility&, s: kgpui::Semantics&, out: u8[>..<]&) -> bool {
    if host.window <= 0 || host.epoch < 0 || host.epoch == 9223372036854775807 || !valid_snapshot(s) { return false; }
    let reported = s.reported_focus();
    host.published_window = host.window;
    host.epoch++;
    host.generation = s.generation;
    host.events.clear();
    host.edits.clear();
    host.pending.clear();
    host.bytes.clear();
    out.clear();
    var i = 0;
    loop {
        let n = s.nodes[i];
        open_node(s, n, host.window, host.epoch, reported, out);
        if n.first >= 0 { i = n.first; continue; }
        loop {
            close_node(s.nodes[i], out);
            if s.nodes[i].next >= 0 { i = s.nodes[i].next; break; }
            i = s.nodes[i].parent;
            if i < 0 { return true; }
        }
    }
}
struct DomAction {
    window: i64, epoch: i64, node: i64, kind: kgpui::AccessibleAction,
    number: f64, selection: kgpui::Utf16Range,
}
fn current_publication(host: Accessibility&, s: kgpui::Semantics&) -> bool {
    host.epoch > 0 && host.window == host.published_window && host.generation == s.generation
}
fn enqueue(host: Accessibility&, s: kgpui::Semantics&, event: DomAction, text: const u8[:] = "") -> bool {
    if !host.current_publication(s) || event.window != host.window || event.epoch != host.epoch ||
        host.events.len >= 4096 { return false; }
    let target = kgpui::SemanticTarget { s.generation, event.node };
    let i = s.actionable(target);
    if i < 0 || !s.nodes[i].accepts_accessible(event.kind) { return false; }
    let start = host.pending.len;
    if event.kind == kgpui::AccessibleAction.Value {
        if text.len > 1048576 - start || !kgpui::valid_utf8(text) { return false; }
        host.pending.append(text);
    } else if event.kind == kgpui::AccessibleAction.Select {
        let r = event.selection;
        if min(r.anchor, r.cursor) < 0 || max(r.anchor, r.cursor) > 0x7fffffff { return false; }
    } else if event.kind == kgpui::AccessibleAction.Number && !is_finite(event.number) { return false; }
    host.events.push(kgpui::AccessibleRequest { target, event.kind, start, host.pending.len, event.selection, event.number });
    true
}
fn drain(host: Accessibility&, s: kgpui::Semantics&, state: kgpui::State&, actions: i64[>..<]&) -> i64 {
    host.edits.clear();
    defer host.events.clear();
    defer host.pending.clear();
    host.bytes.clear();
    if !host.current_publication(s) { return 0; }
    host.bytes.append(host.pending);
    s.dispatch_accessible(state, actions, host.events, host.edits)
}
fn edit_field(host: Accessibility&, s: kgpui::Semantics&, id: i64, editor: kgpui::Editor&) -> bool {
    host.current_publication(s) && s.apply_accessible_edits(id, editor, host.edits, host.bytes)
}
fn adjust_number(host: Accessibility&, s: kgpui::Semantics&, id: i64, current: f64) -> f64, bool {
    if !host.current_publication(s) { return current, false; }
    return s.apply_accessible_number(id, current, host.edits);
}

fn decimal_token(field: const u8[:], limit: i64) -> i64 {
    if field.len == 0 || field.len > 19 { return -1; }
    var value = 0;
    for c in field {
        let digit = (c as i64) - 48;
        if digit < 0 || digit > 9 || value > (limit - digit) / 10 { return -1; }
        value = value * 10 + digit;
    }
    value
}
// One UTF-8 line, without the line ending. Keep IDs as decimal strings
// through the JS host so 64-bit IDs never pass through a Number.
fn receive(host: Accessibility&, s: kgpui::Semantics&, line: const u8[:]) -> bool {
    if line.len < 7 || line.len > 1398200 { return false; }
    var cuts = [0; 7];
    var count = 1;
    for i in line.len {
        if line[i] == 32 {
            if count >= 6 || cuts[count - 1] == i { return false; }
            cuts[count] = i + 1;
            count++;
        }
    }
    if count < 4 || cuts[count - 1] == line.len { return false; }
    cuts[count] = line.len + 1;
    var ids = [0; 3];
    for i in 3 {
        ids[i] = decimal_token(line[cuts[i]..cuts[i + 1] - 1], 9223372036854775807);
        if ids[i] <= 0 { return false; }
    }
    let op = line[cuts[3]..cuts[4] - 1];
    var event = DomAction { window: ids[0], epoch: ids[1], node: ids[2], .. };
    if count == 4 {
        if op == "press" { event.kind = kgpui::AccessibleAction.Press; }
        else if op == "focus" { event.kind = kgpui::AccessibleAction.Focus; }
        else if op == "increment" { event.kind = kgpui::AccessibleAction.Increment; }
        else if op == "decrement" { event.kind = kgpui::AccessibleAction.Decrement; }
        else { return false; }
    } else if count == 5 && op == "value" {
        event.kind = kgpui::AccessibleAction.Value;
        var text: u8[>..] = [];
        if line[cuts[4]..] != "-" && !base64::decode(text, line[cuts[4]..]) { return false; }
        return host.enqueue(s, event, text);
    } else if count == 5 && op == "number" && line.len - cuts[4] <= 64 {
        var token: u8[>..] = [];
        token.append(line[cuts[4]..]);
        let v, ok = parse_flt(token);
        if !ok || !is_finite(v) { return false; }
        event.kind = kgpui::AccessibleAction.Number;
        event.number = v;
    } else if count == 6 && op == "select" && line.len - cuts[4] <= 21 {
        var offsets = [0; 2];
        for i in 2 {
            offsets[i] = decimal_token(line[cuts[i + 4]..cuts[i + 5] - 1], 2147483647);
        }
        event.kind = kgpui::AccessibleAction.Select;
        event.selection = kgpui::Utf16Range { offsets[0], offsets[1] };
    } else { return false; }
    host.enqueue(s, event)
}
