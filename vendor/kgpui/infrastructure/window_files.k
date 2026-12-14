namespace windows;
import binary;
import math;
import std;

let INSTALL_FILES: u8 = 29;
let REMOVE_FILES:  u8 = 30;
let START_FILES:   u8 = 31;
let POLL_FILES:    u8 = 32;
let MAX_DROP_TARGETS = 16384;

fn valid_zone(id: i64, r: kgpui::Rect) -> bool {
    id > 0 && r.w >= 0 && r.h >= 0 && is_finite(r.x + r.w) && is_finite(r.y + r.h)
}
fn decode_zones(data: const u8[:], targets: kgpui::Target[>..<]&) -> bool {
    targets.clear();
    var c = Cursor { bytes: data, .. };
    let count = c.number();
    if count > MAX_DROP_TARGETS || data.len != 4 + count * 25 { return false; }
    for i in count {
        let id = c.long();
        let bounds = c.read_rect();
        let enabled = c.byte();
        if c.failed || enabled > 1 || !valid_zone(id, bounds) { targets.clear(); return false; }
        targets.push(kgpui::Target { id, bounds, false, enabled == 1 });
    }
    c.done()
}
fn install_file_drops<G>(s: Surface&, app: kgpui::App<G>&, targets: const kgpui::Target[:]) -> bool {
    if app.stopped || s.process <= 0 || !kgpui::valid(app.entries, s.owner) || targets.len > MAX_DROP_TARGETS { return false; }
    var data: u8[>..] = [];
    data.push(INSTALL_FILES);
    put(data, targets.len);
    for t in targets {
        if !valid_zone(t.id, t.bounds) { return false; }
        binary::write_i64le(data, t.id);
        put_rect(data, t.bounds);
        data.push(if t.enabled { 1 } else { 0 });
    }
    if !s.acknowledge(data) { return false; }
    s.accepts_files = true;
    true
}
fn discard_files(s: Surface&) {
    s.drop_events.clear();
    s.drop_paths.clear();
    s.drop_bytes.clear();
}
fn remove_file_drops<G>(s: Surface&, app: kgpui::App<G>&) -> bool {
    if s.process <= 0 || !s.accepts_files || !kgpui::valid(app.entries, s.owner) || !s.acknowledge([REMOVE_FILES]) { return false; }
    s.accepts_files = false;
    s.discard_files();
    true
}
fn drain_file_drops<G>(s: Surface&, app: kgpui::App<G>&, out: kgpui::FileDrops&) -> i64 {
    out.clear_drops();
    if s.accepts_files && s.process > 0 && !app.stopped && kgpui::valid(app.entries, s.owner) {
        out.events.append(s.drop_events);
        out.paths.append(s.drop_paths);
        out.bytes.append(s.drop_bytes);
    }
    s.discard_files();
    out.events.len
}
fn write_files(paths: kgpui::ClipboardItem&, data: u8[>..]&) -> bool {
    if !paths.valid_item() || paths.bytes.len > kgpui::DROP_BYTE_LIMIT / 2 { return false; }
    put(data, paths.entries.len);
    for e in paths.entries {
        if e.kind != kgpui::ClipboardKind.Path || paths.bytes[e.start] != '/' { return false; }
        put(data, e.end - e.start);
        data.append(paths.bytes[e.start..e.end]);
    }
    true
}
fn read_files(c: Cursor&, paths: kgpui::ClipboardItem&) -> bool {
    paths.reset_clipboard();
    let count = c.number();
    if count == 0 || count > kgpui::MAX_CLIPBOARD_ENTRIES { return false; }
    for i in count {
        let size = c.number();
        if size == 0 || size > kgpui::DROP_BYTE_LIMIT / 2 - paths.bytes.len { return false; }
        let path = c.take(size);
        if c.failed || path[0] != '/' || !paths.add_entry(kgpui::ClipboardKind.Path, path) { return false; }
    }
    true
}
fn start_external_drag<G>(s: Surface&, app: kgpui::App<G>&, paths: kgpui::ClipboardItem&, allow_local_move: bool = false) -> bool {
    if app.stopped || !s.accepts_files || s.process <= 0 || !kgpui::valid(app.entries, s.owner) { return false; }
    var data: u8[>..] = [];
    data.push(START_FILES);
    data.push(if allow_local_move { 1 } else { 0 });
    write_files(paths, data) && s.acknowledge(data)
}
fn write_drops(events: kgpui::FileDrops&, data: u8[>..]&) -> bool {
    if events.events.len > kgpui::DROP_EVENT_LIMIT { return false; }
    put(data, events.events.len);
    var paths = kgpui::ClipboardItem { .. };
    for i in events.events.len {
        let e = events.events[i];
        let phase:  u8 = match e.phase { Entered => 0, Pending => 1, Submit => 2, Exited => 3, Ended => 4 };
        let result: u8 = match e.result { None => 0, Copy => 1, Move => 2 };
        data.push(phase);
        data.push(result);
        binary::write_i64le(data, e.session);
        binary::write_i64le(data, e.target);
        binary::write_f32le(data, e.position.x);
        binary::write_f32le(data, e.position.y);
        if phase == 0 || phase == 2 {
            if !events.copy_drop_paths(i, paths) || !write_files(paths, data) { return false; }
        }
    }
    true
}
fn read_drops(s: Surface&, c: Cursor&) -> bool {
    if !s.accepts_files { return true; }
    let count = c.number();
    if c.failed || count > kgpui::DROP_EVENT_LIMIT { return false; }
    var draft = kgpui::FileDrops { .. };
    var paths = kgpui::ClipboardItem { .. };
    let phases = [kgpui::FileDropPhase.Entered, kgpui::FileDropPhase.Pending, kgpui::FileDropPhase.Submit, kgpui::FileDropPhase.Exited, kgpui::FileDropPhase.Ended];
    let results = [kgpui::FileDropResult.None, kgpui::FileDropResult.Copy, kgpui::FileDropResult.Move];
    for i in count {
        let phase = c.byte();
        let result = c.byte();
        let serial = c.long();
        let target = c.long();
        let x = c.scalar();
        let y = c.scalar();
        if c.failed || phase >= phases.len || result >= results.len || serial <= 0 || target < 0 ||
            (phase == 2 && target == 0) || (phase == 4 && target != 0) || (phase != 2 && phase != 4 && result != 0) { return false; }
        let p = kgpui::Point { x, y };
        if phase == 4 {
            draft.events.push(kgpui::FileDropEvent { phase: phases[phase], session: serial, position: p, result: results[result], .. });
        } else {
            if (phase == 0 || phase == 2) && !c.read_files(paths) { return false; }
            let drag = kgpui::FileDrag { serial, true, phase == 2, target, p };
            if !draft.record_drop(drag, phases[phase], paths) { return false; }
            draft.events[draft.events.len - 1].result = results[result];
        }
    }
    s.drop_events.append(draft.events);
    s.drop_paths.append(draft.paths);
    s.drop_bytes.append(draft.bytes);
    true
}
