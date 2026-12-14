namespace windows;
import std;
import binary;
import math;

let PUBLISH_AX: u8 = 25;
let REMOVE_AX:  u8 = 26;
let PERFORM_AX: u8 = 27;
let POLL_AX:    u8 = 28;
let MAX_AX_NODES = 16384;
let MAX_AX_TEXT = 16777216;
let MAX_AX_EVENTS = 4096;
let MAX_AX_EDITS = 1048576;
let AX_NODE_SIZE = 102;
fn role_code(role: kgpui::Role) -> u8 {
    match role {
        Window => 0, Group => 1, Button => 2, Switch => 3, CheckBox => 4,
        TextField => 5, TextArea => 6, Label => 7, List => 8, ListItem => 9,
        Link => 10, Dialog => 11, Alert => 12, Article => 13, Cell => 14,
        ColumnHeader => 15, ComboBox => 16, Feed => 17, Figure => 18, Form => 19,
        Grid => 20, GridCell => 21, Heading => 22, Image => 23, ListBox => 24,
        ListBoxOption => 25, Menu => 26, MenuItem => 27, MenuItemRadio => 28, Meter => 29,
        MultilineTextInput => 30, Navigation => 31, Paragraph => 32, ProgressIndicator => 33, RadioButton => 34,
        RadioGroup => 35, Region => 36, Row => 37, RowGroup => 38, RowHeader => 39,
        Slider => 40, SpinButton => 41, Splitter => 42, Status => 43, Tab => 44,
        TabList => 45, TabPanel => 46, Table => 47, Timer => 48, Toolbar => 49,
        Tree => 50, TreeGrid => 51, TreeItem => 52, MenuItemCheckBox => 53, TextInput => 54,
        SearchInput => 55,
    }
}
fn put_aria(out: u8[>..]&, a: kgpui::Aria) {
    out.push((a.selected + 1) as u8);
    out.push((a.expanded + 1) as u8);
    out.push((if a.active_descendant { 1 } else { 0 }) + (if a.has_number { 2 } else { 0 }) +
        (if a.has_min { 4 } else { 0 }) + (if a.has_max { 8 } else { 0 }) + (if a.has_step { 16 } else { 0 }));
    put(out, a.level);
    put(out, a.position);
    put(out, a.set_size);
    for v in [a.number, a.minimum, a.maximum, a.step] { binary::write_f64le(out, v); }
}
fn ax_double(c: Cursor&) -> f64 {
    let n, ok = binary::read_f64le(c.take(8), 0);
    if !ok || !is_finite(n) { c.failed = true; return 0; }
    n
}
fn read_aria(c: Cursor&) -> kgpui::Aria {
    let selected = (c.byte() as i64) - 1;
    let expanded = (c.byte() as i64) - 1;
    let flags = c.byte();
    if flags > 31 { c.failed = true; }
    kgpui::Aria { selected, expanded, (flags & 1) != 0, c.number(), c.number(), c.number(),
        (flags & 2) != 0, (flags & 4) != 0, (flags & 8) != 0, (flags & 16) != 0,
        c.ax_double(), c.ax_double(), c.ax_double(), c.ax_double() }
}
fn action_code(kind: kgpui::AccessibleAction) -> u8 {
    match kind { Press => 0, Focus => 1, Value => 2, Select => 3, Increment => 4, Decrement => 5, Number => 6 }
}
// Keep editor revisions and semantic generations in the parent. The
// child only needs an installation number and presentation data.
fn encode_accessibility(s: kgpui::Semantics&, out: u8[>..]&) -> bool {
    if s.generation <= 0 || s.nodes.len == 0 || s.nodes.len > MAX_AX_NODES || s.bytes.len > MAX_AX_TEXT || s.focus < 0 { return false; }
    binary::write_i64le(out, s.focus);
    put(out, s.nodes.len);
    var offset = 0;
    for i in s.nodes.len {
        let n = s.nodes[i];
        if n.name != offset || n.value < n.name || n.end < n.value || n.help_end < n.end || n.keys_end < n.help_end || n.keys_end > s.bytes.len ||
            !n.aria.valid_aria() ||
            n.parent < -1 || n.parent >= i || n.checked < -1 || n.checked > 2 || n.id <= 0 ||
            min(n.anchor, n.cursor) < 0 || max(n.anchor, n.cursor) > MAX_AX_TEXT { return false; }
        binary::write_i64le(out, n.id);
        put(out, n.parent + 1);
        out.push(role_code(n.role));
        out.push((if n.enabled { 1 } else { 0 }) + (if n.focusable { 2 } else { 0 }) + (if n.busy { 4 } else { 0 }));
        out.push((n.checked + 1) as u8);
        put_rect(out, n.bounds);
        put(out, n.anchor);
        put(out, n.cursor);
        put(out, n.value - n.name);
        put(out, n.end - n.value);
        put_aria(out, n.aria);
        put(out, n.help_end - n.end);
        put(out, n.keys_end - n.help_end);
        out.append(s.bytes[n.name..n.keys_end]);
        offset = n.keys_end;
    }
    offset == s.bytes.len
}
// Decode into a fresh snapshot, then publish it atomically through AppKit.
fn decode_accessibility(data: const u8[:], version: i64, draft: kgpui::Semantics&) -> bool {
    var c = Cursor { bytes: data, .. };
    let focus = c.long();
    let count = c.number();
    if c.failed || focus < 0 || version <= 0 || count == 0 || count > MAX_AX_NODES || data.len < 12 + AX_NODE_SIZE * count ||
        data.len > 12 + AX_NODE_SIZE * count + MAX_AX_TEXT { return false; }
    let roles = [
        kgpui::Role.Window, kgpui::Role.Group, kgpui::Role.Button, kgpui::Role.Switch, kgpui::Role.CheckBox,
        kgpui::Role.TextField, kgpui::Role.TextArea, kgpui::Role.Label, kgpui::Role.List, kgpui::Role.ListItem,
        kgpui::Role.Link, kgpui::Role.Dialog, kgpui::Role.Alert, kgpui::Role.Article, kgpui::Role.Cell,
        kgpui::Role.ColumnHeader, kgpui::Role.ComboBox, kgpui::Role.Feed, kgpui::Role.Figure, kgpui::Role.Form,
        kgpui::Role.Grid, kgpui::Role.GridCell, kgpui::Role.Heading, kgpui::Role.Image, kgpui::Role.ListBox,
        kgpui::Role.ListBoxOption, kgpui::Role.Menu, kgpui::Role.MenuItem, kgpui::Role.MenuItemRadio, kgpui::Role.Meter,
        kgpui::Role.MultilineTextInput, kgpui::Role.Navigation, kgpui::Role.Paragraph, kgpui::Role.ProgressIndicator, kgpui::Role.RadioButton,
        kgpui::Role.RadioGroup, kgpui::Role.Region, kgpui::Role.Row, kgpui::Role.RowGroup, kgpui::Role.RowHeader,
        kgpui::Role.Slider, kgpui::Role.SpinButton, kgpui::Role.Splitter, kgpui::Role.Status, kgpui::Role.Tab,
        kgpui::Role.TabList, kgpui::Role.TabPanel, kgpui::Role.Table, kgpui::Role.Timer, kgpui::Role.Toolbar,
        kgpui::Role.Tree, kgpui::Role.TreeGrid, kgpui::Role.TreeItem, kgpui::Role.MenuItemCheckBox, kgpui::Role.TextInput,
        kgpui::Role.SearchInput,
    ];
    draft.begin_semantics(focus);
    draft.generation = version;
    var depths: i64[>..] = [];
    for i in count {
        let id = c.long();
        let parent = c.number() - 1;
        let role = c.byte();
        let flags = c.byte();
        let checked = c.byte();
        let bounds = c.read_rect();
        let anchor = c.number();
        let cursor = c.number();
        let label_size = c.number();
        let value_size = c.number();
        let aria = c.read_aria();
        let help_size = c.number();
        let keys_size = c.number();
        let label = c.take(label_size);
        let value = c.take(value_size);
        let description = c.take(help_size);
        let shortcuts = c.take(keys_size);
        if c.failed || parent >= i || role >= roles.len || flags > 7 || checked > 3 ||
            max(anchor, cursor) > kgpui::utf16_length(value) { return false; }
        let depth = if parent < 0 { 1 } else { depths[parent] + 1 };
        if depth > 128 { return false; }
        depths.push(depth);
        let node = kgpui::SemanticNode { id: id, parent: parent, role: roles[role], bounds: bounds,
            enabled: (flags & 1) != 0, focusable: (flags & 2) != 0, busy: (flags & 4) != 0,
            checked: (checked as i64) - 1, anchor: anchor, cursor: cursor, aria: aria, .. };
        if draft.add_semantic(node, label, value, description, shortcuts) != i { return false; }
    }
    c.done()
}
fn write_request(event: kgpui::AccessibleRequest, bytes: const u8[:], out: u8[>..]&) -> bool {
    if event.target.id <= 0 || event.start < 0 || event.end < event.start || event.end > bytes.len { return false; }
    binary::write_i64le(out, event.target.id);
    out.push(action_code(event.kind));
    if event.kind == kgpui::AccessibleAction.Number {
        if !is_finite(event.number) { return false; }
        binary::write_f64le(out, event.number);
    } else if event.kind == kgpui::AccessibleAction.Select {
        if event.range.anchor < 0 || event.range.cursor < event.range.anchor || event.range.cursor > 0x7fffffff { return false; }
        put(out, event.range.anchor);
        put(out, event.range.cursor);
    } else if event.kind == kgpui::AccessibleAction.Value {
        if event.end - event.start > MAX_AX_EDITS { return false; }
        put(out, event.end - event.start);
        out.append(bytes[event.start..event.end]);
    }
    true
}
fn read_request(c: Cursor&, generation: i64, bytes: u8[>..<]&) -> kgpui::AccessibleRequest {
    let id = c.long();
    let code = c.byte();
    let kinds = [kgpui::AccessibleAction.Press, kgpui::AccessibleAction.Focus, kgpui::AccessibleAction.Value, kgpui::AccessibleAction.Select, kgpui::AccessibleAction.Increment, kgpui::AccessibleAction.Decrement, kgpui::AccessibleAction.Number];
    if c.failed || id <= 0 || code >= kinds.len { c.failed = true; return kgpui::AccessibleRequest { .. }; }
    let start = bytes.len;
    var range = kgpui::Utf16Range { .. };
    var number: f64 = 0;
    if code == 6 { number = c.ax_double(); }
    else if code == 3 {
        range.anchor = c.number();
        range.cursor = c.number();
        if range.cursor < range.anchor || range.cursor > 0x7fffffff { c.failed = true; }
    } else if code == 2 {
        let size = c.number();
        let text = c.take(size);
        if c.failed || size > MAX_AX_EDITS - start || !kgpui::valid_utf8(text) { c.failed = true; }
        else { bytes.append(text); }
    }
    kgpui::AccessibleRequest { kgpui::SemanticTarget { generation, id }, kinds[code], start, bytes.len, range, number }
}
fn write_accessibility(batch: InputBatch&, reply: u8[>..]&) -> bool {
    if !batch.accessible { return batch.ax_events.len == 0; }
    if batch.ax_events.len > MAX_AX_EVENTS || batch.ax_bytes.len > MAX_AX_EDITS { return false; }
    binary::write_i64le(reply, batch.ax_version);
    put(reply, batch.ax_events.len);
    for event in batch.ax_events {
        if event.target.generation != batch.ax_version || !write_request(event, batch.ax_bytes, reply) { return false; }
    }
    true
}
fn discard_requests(s: Surface&) {
    s.ax_events.clear();
    s.ax_edits.clear();
    s.ax_bytes.clear();
}
fn read_accessibility(s: Surface&, c: Cursor&) -> bool {
    s.discard_requests();
    if s.ax_generation <= 0 { return c.done(); }
    let version = c.long();
    let count = c.number();
    if c.failed || version <= 0 || count > MAX_AX_EVENTS { return false; }
    for i in count {
        let event = c.read_request(s.ax_generation, s.ax_bytes);
        if c.failed { s.discard_requests(); return false; }
        s.ax_events.push(event);
    }
    if version != s.ax_version || s.ax_generation <= 0 || !c.done() { s.discard_requests(); }
    c.done()
}
fn publish_accessibility<G>(s: Surface&, app: kgpui::App<G>&, snapshot: kgpui::Semantics&) -> bool {
    if s.process <= 0 || app.stopped || !kgpui::valid(app.entries, s.owner) || s.ax_version >= 0x7fffffffffffffff { return false; }
    var data: u8[>..] = [];
    data.push(PUBLISH_AX);
    if !encode_accessibility(snapshot, data) || !s.acknowledge(data) { return false; }
    s.discard_requests();
    s.ax_version++;
    s.ax_generation = snapshot.generation;
    true
}
fn remove_accessibility<G>(s: Surface&, app: kgpui::App<G>&) -> bool {
    if s.process <= 0 || s.ax_generation == 0 || !kgpui::valid(app.entries, s.owner) || !s.acknowledge([REMOVE_AX]) { return false; }
    s.ax_generation = 0;
    s.discard_requests();
    true
}
fn active_accessibility<G>(s: Surface&, app: kgpui::App<G>&, snapshot: kgpui::Semantics&) -> bool {
    s.drawing && s.focused && !app.stopped && app.drawable_window(s.owner) && kgpui::same_window(app.active, s.owner) &&
        s.ax_generation > 0 && s.ax_generation == snapshot.generation
}
fn drain_accessibility<G>(s: Surface&, app: kgpui::App<G>&, snapshot: kgpui::Semantics&) -> i64 {
    if !s.active_accessibility(app, snapshot) { s.discard_requests(); return 0; }
    let count = snapshot.dispatch_accessible(app.entries[s.owner.slot].value.input, s.actions, s.ax_events, s.ax_edits);
    s.ax_events.clear();
    if count > 0 { let redraw = app.request_frame(s.owner); }
    count
}
fn edit_accessible_field<G>(s: Surface&, app: kgpui::App<G>&, snapshot: kgpui::Semantics&, id: i64, editor: kgpui::Editor&) -> bool {
    if !s.active_accessibility(app, snapshot) { s.discard_requests(); return false; }
    snapshot.apply_accessible_edits(id, editor, s.ax_edits, s.ax_bytes)
}
fn adjust_accessible_number<G>(s: Surface&, app: kgpui::App<G>&, snapshot: kgpui::Semantics&, id: i64, current: f64) -> f64, bool {
    if !s.active_accessibility(app, snapshot) { s.discard_requests(); return current, false; }
    return snapshot.apply_accessible_number(id, current, s.ax_edits);
}
fn inject_accessibility(s: Surface&, id: i64, kind: kgpui::AccessibleAction, value: const u8[:] = "", range: kgpui::Utf16Range = kgpui::Utf16Range { .. }, number: f64 = 0) -> bool {
    if !s.hidden || s.process <= 0 || s.ax_generation <= 0 || !kgpui::valid_utf8(value) { return false; }
    var data: u8[>..] = [];
    data.push(PERFORM_AX);
    let event = kgpui::AccessibleRequest { kgpui::SemanticTarget { s.ax_version, id }, kind, 0, value.len, range, number };
    write_request(event, value, data) && s.acknowledge(data)
}
