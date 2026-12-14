namespace kgpui;
import math;

struct AnimationPlayer { owner: Entity<Window>, timeline: Timeline, timer: i64, deadline: i64, action: i64 }
fn stop_animation<G>(app: App<G>&, player: AnimationPlayer&) {
    if player.timer != 0 { let cancelled = app.cancel_timer(player.timer); }
    player = AnimationPlayer { .. };
}
fn play_animation<G>(app: App<G>&, owner: Entity<Window>, player: AnimationPlayer&, chain: const Animation[:], now_ms: i64, action: i64, reduced: bool = false, interval_ms: i64 = 16) -> AnimationFrame {
    app.play_animation_with(owner, player, chain, now_ms, action, reduced, interval_ms) { index, phase, value => value }
}
fn play_animation_with<G, F>(app: App<G>&, owner: Entity<Window>, player: AnimationPlayer&, chain: const Animation[:], now_ms: i64, action: i64, reduced: bool = false, interval_ms: i64 = 16) -> AnimationFrame {
    if app.stopped || !valid(app.entries, owner) || action <= 0 { return AnimationFrame { .. }; }
    var next = if player.owner == owner { player.timeline } else { Timeline { .. } };
    var frame = next.sample_animation(chain, now_ms, app.animation_epoch_ms, reduced, interval_ms);
    if frame.index < 0 { return frame; }
    frame.value = F(frame.index, frame.phase, frame.value);
    if !is_finite(frame.value) { return AnimationFrame { .. }; }
    var due = 0;
    if frame.wait_ms > 0 && app.drawable_window(owner) {
        if now_ms == 9223372036854775807 { return AnimationFrame { .. }; }
        due = now_ms + min(frame.wait_ms, 9223372036854775807 - now_ms);
    }
    // A paint requested by another element must not defer the pending wake.
    if due > 0 && player.timer > 0 && player.owner == owner && player.action == action && player.deadline > now_ms && player.deadline <= due && next.index == frame.index {
        player.timeline = next;
        frame.wait_ms = player.deadline - now_ms;
        return frame;
    }
    if player.timer != 0 { let cancelled = app.cancel_timer(player.timer); }
    var timer = 0;
    if due > 0 { timer = app.schedule(owner, due, action); frame.wait_ms = due - now_ms; } else { frame.wait_ms = -1; }
    player = AnimationPlayer { owner, next, timer, due, action };
    frame
}
