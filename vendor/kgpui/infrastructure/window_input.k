namespace windows;
import gfx;
import std;
import binary;

let INPUT_AREA:  u8 = 22;
let INJECT_MARK: u8 = 23;
let POLL_INPUT:  u8 = 24;
let MAX_MARKS = 4096;
let MAX_MARK_BYTES = 1048576;

// One report can span multiple polls. Indices into each poll's native
// storage must be rebased when the child takes ownership of its bytes.
root struct InputBatch {
    geometry:      kgpui::WindowGeometry, request: kgpui::WindowRequest, displays: kgpui::DisplayInfo[>..<],
    offscreen:     bool, visibility: kgpui::WindowVisibility, resume_pending: bool,
    accepts_files: bool, file_packet: u8[>..],
    accessible:    bool, ax_version: i64, ax_packet: u8[>..], ax_events: kgpui::AccessibleRequest[>..<], ax_bytes: u8[>..<],
    events:        gfx::Event[>..<], marks: desktop::Mark[>..<], bytes: u8[>..<],
    caret:         kgpui::Rect, synthetic: u8[>..<], cursor: i32, length: i32,
}
fn observe_visibility(batch: InputBatch&, sample: kgpui::WindowVisibility) {
    if !sample.known { return; }
    batch.visibility = sample;
    if sample.suspended() { batch.resume_pending = true; }
}
fn reset_batch(batch: InputBatch&) {
    batch.ax_events.clear();
    batch.ax_bytes.clear();
    batch.events.clear();
    batch.bytes.clear();
    batch.marks.clear();
}
fn capture_plain(batch: InputBatch&) -> bool {
    let events = gfx::events();
    if batch.events.len + events.len > 65536 { return false; }
    batch.events.append(events);
    true
}
fn append_mark(batch: InputBatch&, text: const u8[:], cursor: i32, length: i32) -> bool {
    if batch.events.len >= 65536 || batch.marks.len >= MAX_MARKS || batch.bytes.len + text.len > MAX_MARK_BYTES { return false; }
    batch.events.push(gfx::Event { kind: desktop::PREEDIT, codepoint: batch.marks.len as u32, .. });
    let start = batch.bytes.len;
    batch.bytes.append(text);
    batch.marks.push(desktop::Mark { batch.events.len - 1, start, batch.bytes.len, cursor, length });
    true
}
fn capture_marks(batch: InputBatch&, events: const gfx::Event[:], marks: const desktop::Mark[:], bytes: const u8[:], synced: bool) -> bool {
    if !synced && !batch.append_mark("", 0, 0) { return false; }
    if batch.events.len + events.len > 65536 { return false; }
    if marks.len == 0 {
        batch.events.append(events);
        return true;
    }
    for e in events {
        if e.kind == desktop::PREEDIT {
            if e.codepoint >= marks.len { return false; }
            let m = marks[e.codepoint];
            if m.start < 0 || m.end < m.start || m.end > bytes.len { return false; }
            let text = bytes[m.start..m.end];
            if !valid_mark(text, m.cursor, m.length) { continue; }
            if !batch.append_mark(text, m.cursor, m.length) { return false; }
        } else { batch.events.push(e); }
    }
    true
}
fn write_marks(batch: InputBatch&, out: u8[>..]&) {
    for m in batch.marks {
        binary::write_i32le(out, m.cursor);
        binary::write_i32le(out, m.length);
        put(out, m.end - m.start);
        out.append(batch.bytes[m.start..m.end]);
    }
}
fn valid_mark(text: const u8[:], cursor: i32, length: i32) -> bool {
    if cursor < -1 || length < -1 || !kgpui::valid_utf8(text) { return false; }
    if cursor == -1 { return length <= 0; }
    var count = 0;
    for b in text { if (b & 192) != 128 { count++; } }
    cursor <= count && length <= count - cursor
}
// Exactly one payload per PREEDIT event, in event order. Empty text
// cancels the mark. Only scalar offsets cross the process boundary.
fn read_marks(s: Surface&, c: Cursor&) -> bool {
    s.marks.clear();
    s.mark_bytes.clear();
    for i in s.events.len {
        let e = s.events[i];
        if e.kind != desktop::PREEDIT { continue; }
        if e.codepoint != s.marks.len || s.marks.len >= MAX_MARKS { return false; }
        let cursor = c.number() as! i32;
        let length = c.number() as! i32;
        let size = c.number();
        if c.failed || size > MAX_MARK_BYTES - s.mark_bytes.len { return false; }
        let text = c.take(size);
        if c.failed || !valid_mark(text, cursor, length) { return false; }
        let start = s.mark_bytes.len;
        s.mark_bytes.append(text);
        s.marks.push(desktop::Mark { i, start, s.mark_bytes.len, cursor, length });
    }
    !c.failed
}
fn candidate_area<G>(s: Surface&, app: kgpui::App<G>&, target: i64, caret: kgpui::Rect) -> bool {
    if app.stopped || !s.drawing || !s.focused || target <= 0 || !app.drawable_window(s.owner) || !kgpui::same_window(s.owner, app.active) ||
        app.entries[s.owner.slot].value.input.focus != target || caret.w < 0 || caret.h <= 0 { return false; }
    var data: u8[>..] = [];
    data.push(INPUT_AREA);
    put_rect(data, caret);
    s.acknowledge(data)
}
fn inject_preedit(s: Surface&, text: const u8[:], cursor: i32 = -1, length: i32 = -1) -> bool {
    if !s.hidden || text.len > 65536 || !valid_mark(text, cursor, length) { return false; }
    for b in text { if b == 0 { return false; } }
    var data: u8[>..] = [];
    data.push(INJECT_MARK);
    binary::write_i32le(data, cursor);
    binary::write_i32le(data, length);
    data.append(text);
    s.acknowledge(data)
}
