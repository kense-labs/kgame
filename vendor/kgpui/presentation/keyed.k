namespace kgpui;

// State can own a path without mounting a record. A child may still bind it.
let state_only_record = -2;
fn use_keyed_state<T, F>(ui: Elements&, table: KeyedState<T>&, store: Store<T>&, parent: i64, parts: const ElementId[:]) -> Entity<T> {
    let slot = ui.keyed_slot(parent, parts);
    if slot < 0 { return Entity<T> { .. }; }
    let token = table.retain_state(store, ui.paths[slot].id, F);
    if token.generation == 0 { ui.failed = true; return token; }
    if ui.paths[slot].record == -1 { ui.paths[slot].record = state_only_record; }
    token
}
fn use_keyed_state<T, F>(ui: Elements&, table: KeyedState<T>&, store: Store<T>&, parent: i64, key: ElementId) -> Entity<T> {
    ui.use_keyed_state(table, store, parent, [key], F)
}
fn use_keyed_state<T, F>(ui: Elements&, table: KeyedState<T>&, store: Store<T>&, parent: i64, name: const u8[:]) -> Entity<T> {
    ui.use_keyed_state(table, store, parent, name_id(name), F)
}

// K resolves these defaults at the call site. Repeated rows on the same
// line need distinct parent keys or an explicit use_keyed_state call.
fn use_state<T, F>(ui: Elements&, table: KeyedState<T>&, store: Store<T>&, parent: i64, file: const u8[:] = src_file(), line: i64 = src_line(), column: i64 = 0) -> Entity<T> {
    ui.use_keyed_state(table, store, parent, location_id(file, line, column), F)
}
