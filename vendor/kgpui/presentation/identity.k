namespace kgpui;
import dictionary;
import std;

fn entity_id<T>(store_name: const u8[:], entity: Entity<T>) -> ElementId {
    if entity.slot < 0 || entity.generation <= 0 { return ElementId { .. }; }
    ElementId { 9, store_name, entity.slot as u64, entity.generation as u64 }
}

// Generated IDs start halfway through the exactly representable positive
// browser range. Remember explicit IDs in that range so they cannot alias.
let first_path_id = 4503599627370496;
fn explicit_id(ui: Elements&, id: i64) -> bool {
    if id < first_path_id { return true; }
    if ui.explicit_high.contains(id) { return true; }
    if id < first_path_id + ui.issued { return false; }
    let added = ui.explicit_high.insert(id, true);
    ui.high_ids.push(id);
    true
}
fn fresh_id(ui: Elements&) -> i64 {
    while ui.issued < first_path_id {
        let id = first_path_id + ui.issued;
        ui.issued++;
        if !ui.explicit_high.contains(id) { return id; }
    }
    0
}
fn path_owner(ui: Elements&, parent: i64) -> i64 {
    if parent == -1 { return 0; }
    if parent < 0 || parent >= ui.records.len { return -1; }
    ui.records[parent].element.id
}
fn index_path(ui: Elements&, owner: i64, id: i64, digest: u64, bytes: const u8[:], record: i64) -> i64 {
    let first: i64& = ui.buckets.get_or_insert(digest, -1);
    let slot = ui.paths.len;
    let start = ui.key_bytes.len;
    ui.key_bytes.append(bytes);
    ui.paths.push(PathEntry { owner, id, start, ui.key_bytes.len, first, record, digest });
    first = slot;
    slot
}
fn resolve_path(ui: Elements&, parent: i64, parts: const ElementId[:], create: bool) -> i64 {
    let owner = ui.path_owner(parent);
    if owner < 0 || !encode_path(ui.scratch, parts) { return -1; }
    let digest = path_digest(owner, ui.scratch);
    let head = ui.buckets.get(digest);
    if head {
        let slot = find_path(ui.paths, ui.key_bytes, head, owner, ui.scratch);
        if slot >= 0 { return slot; }
    }
    if !create { return -1; }
    let id = ui.fresh_id();
    if id == 0 { return -1; }
    ui.index_path(owner, id, digest, ui.scratch, -1)
}
fn keyed_slot(ui: Elements&, parent: i64, parts: const ElementId[:]) -> i64 {
    if ui.failed || !ui.scope.accepts_child(parent) { ui.failed = true; return -1; }
    let slot = ui.resolve_path(parent, parts, true);
    if slot < 0 { ui.failed = true; return -1; }
    slot
}
fn keyed_path(ui: Elements&, parent: i64, parts: const ElementId[:]) -> Element {
    let slot = ui.keyed_slot(parent, parts);
    if slot < 0 { return div(0); }
    var e = div(ui.paths[slot].id);
    e.key_slot = slot;
    e
}
fn keyed(ui: Elements&, parent: i64, key: ElementId) -> Element { ui.keyed_path(parent, [key]) }
fn keyed(ui: Elements&, parent: i64, name: const u8[:]) -> Element { ui.keyed(parent, name_id(name)) }
fn keyed(ui: Elements&, parent: i64, name: const u8[:], index: i64) -> Element { ui.keyed(parent, indexed_id(name, index)) }
fn lookup_path(ui: Elements&, parent: i64, parts: const ElementId[:]) -> i64 {
    let slot = ui.resolve_path(parent, parts, false);
    if slot < 0 || ui.paths[slot].record < 0 { return 0; }
    ui.paths[slot].id
}
fn lookup_id(ui: Elements&, parent: i64, key: ElementId) -> i64 { ui.lookup_path(parent, [key]) }
fn lookup_id(ui: Elements&, parent: i64, name: const u8[:]) -> i64 { ui.lookup_id(parent, name_id(name)) }
fn lookup_id(ui: Elements&, parent: i64, name: const u8[:], index: i64) -> i64 { ui.lookup_id(parent, indexed_id(name, index)) }
fn bind_id(ui: Elements&, parent: i64, e: Element) -> bool {
    if e.key_slot < 0 { return ui.explicit_id(e.id); }
    if e.key_slot >= ui.paths.len { return false; }
    let entry = ui.paths[e.key_slot];
    if entry.record >= 0 || entry.id != e.id || entry.owner != ui.path_owner(parent) { return false; }
    ui.paths[e.key_slot].record = ui.records.len;
    true
}
fn prepare_ids(ui: Elements&, previous: Elements&) {
    ui.issued = previous.issued;
    for id in previous.high_ids {
        let added = ui.explicit_high.insert(id, true);
        ui.high_ids.push(id);
    }
    for k in previous.paths {
        let slot = ui.index_path(k.owner, k.id, k.digest, previous.key_bytes[k.start..k.end], -1);
    }
}
fn publish_ids(ui: Elements&, draft: Elements&) {
    ui.buckets.clear();
    ui.paths.clear();
    ui.key_bytes.clear();
    for k in draft.paths {
        if k.record == -1 { continue; }
        let slot = ui.index_path(k.owner, k.id, k.digest, draft.key_bytes[k.start..k.end], k.record);
        if k.record >= 0 { ui.records[k.record].element.key_slot = slot; }
    }
}
// Even an aborted builder can expose a handle to the caller. Never
// reissue that handle, and retain explicit numbers skipped by the allocator.
fn retain_allocations(ui: Elements&, draft: Elements&) {
    ui.issued = draft.issued;
    for i in ui.high_ids.len..draft.high_ids.len {
        let id = draft.high_ids[i];
        let added = ui.explicit_high.insert(id, true);
        ui.high_ids.push(id);
    }
}
