namespace kgpui;

fn scene_buttons(s: Semantics&, scene: Scene&, parent: i64) -> bool {
    for b in scene.buttons {
        if b.bounds.w <= 0 || b.bounds.h <= 0 { continue; }
        let role = if b.checked < 0 { Role.Button } else { Role.Switch };
        let n = SemanticNode { id: b.id, parent: parent, role: role, bounds: b.bounds, enabled: b.enabled, focusable: b.focusable, busy: b.busy, checked: b.checked, .. };
        if s.add_semantic(n, scene.bytes[b.start..b.start + b.length]) < 0 { return false; }
    }
    true
}
