namespace windows;
import std;

// A menu action is local to the parent. The child sees a one-based item
// index, which is meaningful only for this window and installation.
let INSTALL_MENU: u8 = 18;
let REMOVE_MENU:  u8 = 19;
let PERFORM_MENU: u8 = 20;
let POLL_MENU:    u8 = 21;
let MAX_MENU_EVENTS = 65536;
fn encode_menu(bar: kgpui::MenuBar&, out: u8[>..]&) -> bool {
    if bar.dock || !bar.valid_menu() || out.len + 4 + 16 * bar.items.len + bar.bytes.len > MAX_PACKET { return false; }
    put(out, bar.items.len);
    for e in bar.items {
        put(out, e.parent + 1);
        out.push(match e.kind { Submenu => 0, Action => 1, Separator => 2, Services => 3 });
        out.push(match e.options.role { Custom => 0, Cut => 1, Copy => 2, Paste => 3, SelectAll => 4, Undo => 5, Redo => 6 });
        out.push(e.options.modifiers as u8);
        out.push((if e.options.checked { 1 } else { 0 }) + (if e.options.disabled { 2 } else { 0 }));
        put(out, e.end - e.start);
        put(out, e.key_end - e.end);
        out.append(bar.bytes[e.start..e.key_end]);
    }
    true
}
fn decode_menu(data: const u8[:], out: kgpui::MenuBar&) -> bool {
    if data.len > MAX_PACKET { return false; }
    var c = Cursor { bytes: data, .. };
    let count = c.number();
    if count == 0 || count > kgpui::MENU_LIMIT { return false; }
    var draft = kgpui::MenuBar { .. };
    let kinds = [kgpui::MenuKind.Submenu, kgpui::MenuKind.Action, kgpui::MenuKind.Separator, kgpui::MenuKind.Services];
    let roles = [kgpui::MenuRole.Custom, kgpui::MenuRole.Cut, kgpui::MenuRole.Copy, kgpui::MenuRole.Paste, kgpui::MenuRole.SelectAll, kgpui::MenuRole.Undo, kgpui::MenuRole.Redo];
    for i in count {
        let parent = c.number() - 1;
        let kind = c.byte();
        let role = c.byte();
        let mods = c.byte();
        let flags = c.byte();
        let name_size = c.number();
        let key_size = c.number();
        if c.failed || kind >= kinds.len || role >= roles.len || flags > 3 { return false; }
        let name = c.take(name_size);
        let key = c.take(key_size);
        if c.failed { return false; }
        let options = kgpui::MenuOptions { (flags & 1) != 0, (flags & 2) != 0, roles[role], mods };
        if draft.append_menu_item(parent, kinds[kind], name, if kind == 1 { i + 1 } else { 0 }, key, options) != i { return false; }
    }
    if !c.done() { return false; }
    out.items.clear();
    out.bytes.clear();
    out.items.append(draft.items);
    out.bytes.append(draft.bytes);
    true
}
fn set_menus<G>(s: Surface&, app: kgpui::App<G>&, bar: kgpui::MenuBar&) -> bool {
    if s.process <= 0 || app.stopped || !kgpui::valid(app.entries, s.owner) { return false; }
    var packet: u8[>..] = [];
    packet.push(INSTALL_MENU);
    if !encode_menu(bar, packet) || !s.acknowledge(packet) { return false; }
    s.menu_map.clear();
    var enabled: bool[>..<] = [];
    for item in bar.items {
        let on = !item.options.disabled && (item.parent < 0 || enabled[item.parent]);
        enabled.push(on);
        s.menu_map.push(if on { item.action } else { 0 });
    }
    s.menu_route = kgpui::MenuRoute { s.owner, s.menu_route.generation + 1 };
    s.menu_opened = false;
    true
}
fn remove_menus<G>(s: Surface&, app: kgpui::App<G>&) -> bool {
    if s.process <= 0 || !kgpui::valid(app.entries, s.owner) || s.menu_map.len == 0 || !s.acknowledge([REMOVE_MENU]) { return false; }
    s.menu_route.generation++;
    s.menu_map.clear();
    s.menu_opened = false;
    true
}
fn inject_menu(s: Surface&, index: i64) -> bool {
    if !s.hidden || s.process <= 0 || index < 0 || index >= s.menu_map.len || s.menu_map[index] <= 0 { return false; }
    var packet: u8[>..] = [];
    packet.push(PERFORM_MENU);
    put(packet, index);
    s.acknowledge(packet)
}
fn resolve_menus<G>(s: Surface&, app: kgpui::App<G>&) {
    if !s.focused || !kgpui::same_window(s.owner, s.menu_route.owner) || !app.accepts_menu(s.menu_route, s.menu_version) {
        s.menu_opened = false;
        s.menu_events.clear();
        return;
    }
    for i in s.menu_events.len {
        let slot = s.menu_events[i].id;
        s.menu_events[i].id = if slot > 0 && slot <= s.menu_map.len { s.menu_map[slot - 1] } else { 0 };
    }
}
