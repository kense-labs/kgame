namespace kgpui;
import dictionary;
import math;

// A snapshot owns its UTF-8 bytes. An action is addressed to one snapshot,
// so recycling an ID cannot accidentally route an old action to a new view.
enum Role { Window, Group, Button, Switch, CheckBox, TextField, TextArea, Label, List, ListItem, Link, Dialog, Alert, Article, Cell, ColumnHeader, ComboBox, Feed, Figure, Form, Grid, GridCell, Heading, Image, ListBox, ListBoxOption, Menu, MenuItem, MenuItemRadio, Meter, MultilineTextInput, Navigation, Paragraph, ProgressIndicator, RadioButton, RadioGroup, Region, Row, RowGroup, RowHeader, Slider, SpinButton, Splitter, Status, Tab, TabList, TabPanel, Table, Timer, Toolbar, Tree, TreeGrid, TreeItem, MenuItemCheckBox, TextInput, SearchInput }
fn pressable(role: Role) -> bool {
    match role {
        Button => true, Switch => true, CheckBox => true, Link => true, RadioButton => true,
        Tab => true, MenuItem => true, MenuItemRadio => true, MenuItemCheckBox => true,
        ListBoxOption => true, TreeItem => true, ComboBox => true, _ => false,
    }
}
fn editable(role: Role) -> bool {
    role == Role.TextField || role == Role.TextArea || role == Role.TextInput || role == Role.MultilineTextInput || role == Role.SearchInput
}
// Tri-state flags distinguish an explicit false from an absent attribute.
struct Aria {
    selected:   i64 = -1, expanded: i64 = -1, active_descendant: bool,
    level:      i64, position: i64, set_size: i64,
    has_number: bool, has_min: bool, has_max: bool, has_step: bool,
    number:     f64, minimum: f64, maximum: f64, step: f64,
}
fn valid_aria(a: Aria) -> bool {
    if a.selected < -1 || a.selected > 1 || a.expanded < -1 || a.expanded > 1 ||
        a.level < 0 || a.level > 0x7fffffff || a.position < 0 || a.position > 0x7fffffff ||
        a.set_size < 0 || a.set_size > 0x7fffffff || (a.set_size > 0 && a.position > a.set_size) { return false; }
    if !is_finite(a.number) || !is_finite(a.minimum) || !is_finite(a.maximum) || !is_finite(a.step) ||
        (!a.has_number && a.number != 0) || (!a.has_min && a.minimum != 0) || (!a.has_max && a.maximum != 0) { return false; }
    if a.has_step && a.step <= 0 || !a.has_step && a.step != 0 { return false; }
    if a.has_min && a.has_max && a.minimum > a.maximum { return false; }
    !a.has_number || ((!a.has_min || a.number >= a.minimum) && (!a.has_max || a.number <= a.maximum))
}
struct SemanticNode {
    id:   i64, parent: i64, first: i64                                                 = -1, last: i64 = -1, next: i64 = -1,
    role: Role, bounds: Rect, enabled: bool, focusable: bool, busy: bool, checked: i64 = -1,
    name: i64, value: i64, end: i64, revision: i64, anchor: i64, cursor: i64,
    aria: Aria, help_end: i64, keys_end: i64,
}
struct SemanticTarget { generation: i64, id: i64 }
root struct Semantics {
    generation: i64, focus: i64, nodes: SemanticNode[>..<], bytes: u8[>..<],
    ids:        dictionary<i64, i64>,
}
fn begin_semantics(s: Semantics&, focus: i64 = 0) {
    s.generation++;
    s.nodes.clear();
    s.bytes.clear();
    s.ids.clear();
    s.focus = focus;
}
fn add_semantic(s: Semantics&, node: SemanticNode, label: const u8[:], value: const u8[:] = "", description: const u8[:] = "", shortcuts: const u8[:] = "") -> i64 {
    let i = s.nodes.len;
    if s.generation == 0 || node.id <= 0 || s.ids.contains(node.id) || node.parent >= i || node.parent < -1 ||
        (i == 0) != (node.parent == -1) || !valid_utf8(label) || !valid_utf8(value) || node.checked < -1 || node.checked > 2 ||
        !node.aria.valid_aria() || !valid_utf8(description) || !valid_utf8(shortcuts) { return -1; }
    var n = node;
    let r = n.bounds;
    if r.w <= 0 || r.h <= 0 || !is_finite(r.x + r.w) || !is_finite(r.y + r.h) { return -1; }
    n.first = -1; n.last = -1; n.next = -1;
    if n.parent >= 0 {
        let parent = s.nodes[n.parent];
        n.bounds = intersection(parent.bounds, r);
        if n.bounds.w <= 0 || n.bounds.h <= 0 { return -1; }
        n.enabled = n.enabled && parent.enabled && !parent.busy;
        if parent.last >= 0 { s.nodes[parent.last].next = i; }
        else { s.nodes[n.parent].first = i; }
        s.nodes[n.parent].last = i;
    }
    n.name = s.bytes.len;
    s.bytes.append(label);
    n.value = s.bytes.len;
    s.bytes.append(value);
    n.end = s.bytes.len;
    s.bytes.append(description);
    n.help_end = s.bytes.len;
    s.bytes.append(shortcuts);
    n.keys_end = s.bytes.len;
    let added = s.ids.insert(n.id, i);
    s.nodes.push(n);
    i
}
fn describe_field(s: Semantics&, parent: i64, id: i64, bounds: Rect, label: const u8[:], e: Editor&, multiline: bool = false, enabled: bool = true) -> i64 {
    if e.units.len == 0 { return -1; }
    let n = SemanticNode { id: id, parent: parent, role: if multiline { Role.TextArea } else { Role.TextField }, bounds: bounds,
           enabled: enabled, focusable: true, revision: e.revision, anchor: e.utf16_offset(e.selection.anchor), cursor: e.utf16_offset(e.selection.cursor), .. };
    s.add_semantic(n, label, e.text)
}
fn semantic_hit(s: Semantics&, x: f32, y: f32) -> SemanticTarget {
    var i = s.nodes.len;
    while i > 0 {
        i--;
        if s.nodes[i].bounds.inside(x, y) { return SemanticTarget { s.generation, s.nodes[i].id }; }
    }
    SemanticTarget { .. }
}
fn actionable(s: Semantics&, target: SemanticTarget) -> i64 {
    if target.generation != s.generation { return -1; }
    let found = s.ids.get(target.id);
    guard found else { return -1; }
    let i: i64 = found;
    let n = s.nodes[i];
    if n.enabled && !n.busy { i } else { -1 }
}

// An active item receives reported focus only inside the keyboard owner's
// subtree. The item need not itself be a tab stop.
fn reported_focus(s: Semantics&) -> i64 {
    if s.focus <= 0 { return 0; }
    let owner = s.ids.get(s.focus);
    guard owner else { return 0; }
    let index: i64 = owner;
    if index < 0 || index >= s.nodes.len { return 0; }
    let root = s.nodes[index];
    if !root.enabled || root.busy || !root.focusable { return 0; }
    if root.first < 0 { return root.id; }
    // Parents precede children, even if siblings were inserted before
    // their descendants. First eligible claim in snapshot order wins.
    var scope: bool[>..<] = [];
    scope.push(true);
    for i in index + 1..s.nodes.len {
        let n = s.nodes[i];
        let eligible = n.parent >= index && n.parent < i && scope[n.parent - index] && n.enabled && !n.busy;
        if eligible && n.aria.active_descendant { return n.id; }
        scope.push(eligible);
    }
    root.id
}

// A range remains read-only unless the role can be adjusted. Numeric
// metadata on meters and progress indicators is for reporting only.
fn adjustable(n: SemanticNode) -> bool {
    let a = n.aria;
    (n.role == Role.Slider || n.role == Role.SpinButton || n.role == Role.Splitter) &&
        a.has_number && a.valid_aria() && !(a.has_min && a.has_max && a.minimum == a.maximum)
}
fn bounded_number(a: Aria, current: f64, proposed: f64) -> f64 {
    if a.has_max && proposed > a.maximum { return a.maximum; }
    if a.has_min && proposed < a.minimum { return a.minimum; }
    if !is_finite(proposed) { return current; }
    proposed
}
fn step_number(a: Aria, current: f64, increment: bool) -> f64 {
    let step: f64 = if a.has_step { a.step } else { 1 };
    a.bounded_number(current, if increment { current + step } else { current - step })
}
