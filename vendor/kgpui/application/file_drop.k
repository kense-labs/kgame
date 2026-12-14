namespace kgpui;

let DROP_EVENT_LIMIT = 4096;
let DROP_BYTE_LIMIT = 16777216;
struct DroppedPath { start: i64, end: i64 }
root struct FileDrops {
    events: FileDropEvent[>..<], paths: DroppedPath[>..<], bytes: u8[>..<],
}
fn clear_drops(batch: FileDrops&) {
    batch.events.clear();
    batch.paths.clear();
    batch.bytes.clear();
}
fn record_drop(batch: FileDrops&, drag: FileDrag, phase: FileDropPhase, paths: ClipboardItem&) -> bool {
    if !drag.active || batch.events.len >= DROP_EVENT_LIMIT { return false; }
    if phase == FileDropPhase.Ended || (phase == FileDropPhase.Submit && !drag.submitted) ||
        (drag.submitted && phase != FileDropPhase.Submit && phase != FileDropPhase.Exited) { return false; }
    let first = batch.paths.len;
    if phase == FileDropPhase.Entered || phase == FileDropPhase.Submit {
        if paths.bytes.len > DROP_BYTE_LIMIT - batch.bytes.len || paths.entries.len > DROP_EVENT_LIMIT - first || !paths.valid_item() { return false; }
        for e in paths.entries {
            if e.kind != ClipboardKind.Path || paths.bytes[e.start] != '/' { return false; }
        }
        let base = batch.bytes.len;
        batch.bytes.append(paths.bytes);
        for e in paths.entries { batch.paths.push(DroppedPath { base + e.start, base + e.end }); }
    }
    let event = FileDropEvent { phase, drag.serial, drag.position, drag.over, first, batch.paths.len - first, false, FileDropResult.None };
    // Keep the most recent position between transitions in the same target.
    if phase == FileDropPhase.Pending && batch.events.len > 0 {
        let last = batch.events.len - 1;
        let previous = batch.events[last];
        if previous.phase == phase && previous.session == drag.serial && previous.target == drag.over {
            batch.events[last] = event;
            return true;
        }
    }
    batch.events.push(event);
    true
}
fn copy_drop_paths(batch: FileDrops&, index: i64, out: ClipboardItem&) -> bool {
    if index < 0 || index >= batch.events.len { return false; }
    let event = batch.events[index];
    if event.first < 0 || event.count <= 0 || event.count > batch.paths.len - event.first { return false; }
    var draft = ClipboardItem { .. };
    for i in event.first..event.first + event.count {
        let path = batch.paths[i];
        if path.start < 0 || path.end <= path.start || path.end > batch.bytes.len || batch.bytes[path.start] != '/' ||
            !draft.add_entry(ClipboardKind.Path, batch.bytes[path.start..path.end]) { return false; }
    }
    out.reset_clipboard();
    out.entries.append(draft.entries);
    out.bytes.append(draft.bytes);
    true
}
// Consume a submission even when the layout has changed since AppKit
// accepted it. An old event cannot be retried against a replacement view.
fn take_drop(batch: FileDrops&, index: i64, targets: const Target[:], out: ClipboardItem&) -> i64 {
    if index < 0 || index >= batch.events.len { return 0; }
    let event = batch.events[index];
    if event.consumed || event.phase != FileDropPhase.Submit { return 0; }
    batch.events[index].consumed = true;
    if event.target <= 0 || drop_target(targets, event.position.x, event.position.y) != event.target ||
        !batch.copy_drop_paths(index, out) { return 0; }
    event.target
}
