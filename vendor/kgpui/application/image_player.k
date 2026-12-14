namespace kgpui;

// Keep one player per view in its owning app. Timer serials belong to
// that app. A delayed wake samples the timeline directly without replay.
struct ImagePlayer { timer: i64, origin_ms: i64, started: bool, revision: i64, owner: Entity<Window> }
fn stop_image<G>(app: App<G>&, player: ImagePlayer&) {
    if player.timer > 0 { let removed = app.cancel_timer(player.timer); }
    player = ImagePlayer { .. };
}
fn play_image<G>(app: App<G>&, owner: Entity<Window>, player: ImagePlayer&, image: RenderImage&, now_ms: i64, action: i64, reduced: bool = false) -> i64 {
    app.play_frames(owner, player, image.image_info(), image.frames, now_ms, action, reduced)
}
fn play_frames<G>(app: App<G>&, owner: Entity<Window>, player: ImagePlayer&, image: ImageInfo, frames: const ImageFrame[:], now_ms: i64, action: i64, reduced: bool = false) -> i64 {
    if !valid(app.entries, owner) || action <= 0 || now_ms < 0 || now_ms > 9223372036854775 || frames.len == 0 { return -1; }
    if player.timer > 0 { let removed = app.cancel_timer(player.timer); player.timer = 0; }
    if !player.started || player.origin_ms > now_ms || reduced || player.revision != image.revision || player.owner != owner {
        player.revision = image.revision;
        player.owner = owner;
        player.origin_ms = now_ms;
        player.started = !reduced;
    }
    let sample = image.sample_frames(frames, (now_ms - player.origin_ms) * 1000, reduced);
    if sample.wait_us > 0 && app.drawable_window(owner) {
        let delay = (sample.wait_us + 999) / 1000;
        player.timer = app.schedule(owner, now_ms + delay, action);
    }
    sample.index
}
