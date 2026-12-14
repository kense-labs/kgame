namespace kgpui;
import math;

enum Playback { Once, Repeat, Synced }
enum Easing { Linear, Quadratic, InOut, OutQuint, Heartbeat, Pulse, Spring }
struct Animation {
    duration_ms: i64, playback: Playback = Playback.Once, steps: i64, max_fps: f64,
    easing:      Easing                  = Easing.Linear, bounce: bool, low: f64, high: f64 = 1, spring: SpringEasing,
}
struct Timeline { index: i64, start_ms: i64, last_ms: i64, started: bool }
struct AnimationFrame { index: i64 = -1, phase: f64, value: f64, wait_ms: i64 = -1, done: bool }

fn animate_value(a: Animation, phase: f64) -> f64 {
    var t = phase;
    if a.bounce { t = 2 * min(phase, 1.0 - phase); }
    match a.easing {
        Linear => t,
        Quadratic => t * t,
        InOut => if t < 0.5 { 2 * t * t } else { 1 - 2 * (1 - t) * (1 - t) },
        OutQuint => { let x = 1 - t; 1 - x * x * x * x * x },
        Heartbeat => {
            let x = (t - 0.2) / 0.06;
            let y = (t - 0.4) / 0.05;
            exp(-x * x) + 0.58 * exp(-y * y)
        },
        Pulse => {
            let x = sin(2 * PI * t);
            a.low + (a.high - a.low) * (0.5 + (x * x * x + x) * 0.25)
        },
        Spring => a.spring.ease(t),
    }
}

// Return quotient and remainder of a*b/d for 0 <= a <= d, b >= 0.
// On overflow, extend the product one bit at a time. Subtract before
// adding so even a denominator close to the signed limit is safe.
fn phase_ratio(a: i64, b: i64, d: i64) -> i64, i64 {
    if d <= 0 || a < 0 || a > d || b < 0 { return -1, -1; }
    if a == 0 || b == 0 { return 0, 0; }
    if a == d { return b, 0; }
    if a <= 9223372036854775807 / b { return a * b / d, a * b % d; }
    var q = 0;
    var r = 0;
    for i in 63 {
        q *= 2;
        if r >= d - r { r -= d - r; q++; } else { r += r; }
        if ((b >> (62 - i)) & 1) == 1 {
            if r >= d - a { r -= d - a; q++; } else { r += a; }
        }
    }
    return q, r;
}
fn frame_interval(a: Animation, interval_ms: i64) -> i64 {
    if !is_finite(a.max_fps) || a.max_fps <= 0 { return interval_ms; }
    let period = ceil(1000.0 / a.max_fps);
    if period >= 9223372036854775808.0 { return 9223372036854775807; }
    max(1, period as i64)
}
fn sample_animation(timeline: Timeline&, chain: const Animation[:], now_ms: i64, epoch_ms: i64 = 0, reduced: bool = false, interval_ms: i64 = 16) -> AnimationFrame {
    if chain.len == 0 || epoch_ms < 0 || now_ms < epoch_ms || interval_ms <= 0 || (timeline.started && now_ms < timeline.last_ms) { return AnimationFrame { .. }; }
    var next = timeline;
    if !next.started { next = Timeline { 0, now_ms, now_ms, true }; }
    if next.start_ms < 0 || next.start_ms > now_ms || next.index < 0 { return AnimationFrame { .. }; }
    next.last_ms = now_ms;
    next.index = min(next.index, chain.len - 1);
    let index = if reduced { chain.len - 1 } else { next.index };
    let a = chain[index];
    let duration = a.duration_ms;
    if duration < 0 || a.steps < 0 { return AnimationFrame { .. }; }
    let once = a.playback == Playback.Once;
    var frame = AnimationFrame { index: index, .. };
    let elapsed = if a.playback == Playback.Synced { now_ms - epoch_ms } else { now_ms - next.start_ms };
    let finished = duration == 0 || (once && (elapsed > duration || (a.steps > 0 && elapsed == duration)));
    if reduced || finished {
        frame.phase = if once { 1.0 } else { 0.0 };
        frame.done = true;
        if !reduced && once && index + 1 < chain.len {
            next.index++;
            next.start_ms = now_ms;
            frame.wait_ms = interval_ms;
            frame.done = false;
        }
    } else {
        // Reduce before conversion to preserve phase on a long-running clock.
        var offset = elapsed % duration;
        if a.steps > 0 {
            let step, residue = phase_ratio(offset, a.steps, duration);
            let boundary, rem = phase_ratio(step + 1, duration, a.steps);
            frame.wait_ms = boundary - offset;
            if rem != 0 { frame.wait_ms++; }
            frame.phase = (step as! f64) / a.steps;
        } else {
            if elapsed == duration && a.playback != Playback.Synced { offset = duration; }
            frame.phase = (offset as! f64) / duration;
            frame.wait_ms = a.frame_interval(interval_ms);
        }
    }
    frame.value = a.animate_value(frame.phase);
    if !is_finite(frame.value) { return AnimationFrame { .. }; }
    timeline = next;
    frame
}
