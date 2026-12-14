namespace kgpui;
import math;

struct SpringPlayer {
    owner: Entity<Window>, animation: SpringAnimation, target: f64, at: i64, timer: i64, started: bool,
}
fn stop_spring<G>(app: App<G>&, player: SpringPlayer&) {
    if player.timer > 0 { let cancelled = app.cancel_timer(player.timer); }
    player = SpringPlayer { .. };
}
// Integrate elapsed time against the previous target and settings before
// applying the new request. A paused interval never becomes catch-up time.
fn play_spring<G>(app: App<G>&, owner: Entity<Window>, player: SpringPlayer&, request: SpringAnimation, target: f64, now_ms: i64, action: i64, reduced: bool = false, interval_ms: i64 = 16) -> bool {
    if !valid(app.entries, owner) || action <= 0 || now_ms < 0 || interval_ms <= 0 || now_ms > 9223372036854775807 - interval_ms || !is_finite(target) { return false; }
    var next = request;
    if player.started && player.owner == owner {
        if now_ms < player.at { return false; }
        next.state = player.animation.state;
        if player.animation.playback == SpringPlayback.Running {
            let dt = (now_ms - player.at) / 1000.0;
            if !player.animation.config.advance(next.state, player.target, dt) { return false; }
        }
    }
    if !next.tick(target, 0, reduced) { return false; }
    if player.timer > 0 { let cancelled = app.cancel_timer(player.timer); }
    var timer = 0;
    if next.playback == SpringPlayback.Running && (next.state.position != target || next.state.velocity != 0) && app.drawable_window(owner) {
        timer = app.schedule(owner, now_ms + interval_ms, action);
    }
    player = SpringPlayer { owner, next, target, now_ms, timer, true };
    true
}
