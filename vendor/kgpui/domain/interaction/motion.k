namespace kgpui;
import math;

struct Spring { stiffness: f64, damping: f64, mass: f64 }
struct Motion { position: f64, velocity: f64 }

// The matrix maps displacement and velocity over a fixed interval.
// Reuse only for the same configuration and duration.
struct SpringStep { xx: f64, xv: f64, vx: f64, vv: f64, valid: bool }
fn canonical(config: Spring) -> f64, f64 {
    if !is_finite(config.stiffness) || !is_finite(config.mass) || !is_finite(config.damping) || config.stiffness <= 0 || config.mass <= 0 || config.damping < 0 { return 0.0, 0.0; }
    let omega = sqrt(config.stiffness / config.mass);
    if omega == 0 || !is_finite(omega) { return 0.0, 0.0; }
    return omega, (config.damping / config.mass) / (2 * omega);
}
fn propagator(config: Spring, dt: f64) -> SpringStep {
    let omega, ratio = config.canonical();
    if omega <= 0 || !is_finite(ratio) || dt < 0 || !is_finite(dt) { return SpringStep { .. }; }
    if dt == 0 { return SpringStep { 1, 0, 0, 1, true }; }
    let omega2 = config.stiffness / config.mass;
    let decay = (config.damping / config.mass) * 0.5;
    let diff = decay * decay - omega2;
    var c = 0.0;
    var s = 0.0;
    if diff == 0 {
        c = exp(-decay * dt);
        s = dt * c;
    } else if diff < 0 {
        let w = sqrt(-diff);
        let envelope = exp(-decay * dt);
        c = envelope * cos(w * dt);
        s = envelope * sin(w * dt) / w;
    } else {
        let w = sqrt(diff);
        let slow = exp(-omega2 / (decay + w) * dt);
        let fast = exp(-(decay + w) * dt);
        c = (slow + fast) / 2;
        s = slow * (-expm1(-2 * w * dt)) / (2 * w);
    }
    let step = SpringStep { c + decay * s, s, -omega2 * s, c - decay * s, true };
    if !is_finite(step.xx) || !is_finite(step.xv) || !is_finite(step.vx) || !is_finite(step.vv) { return SpringStep { .. }; }
    step
}
fn apply_spring(step: SpringStep, state: Motion&, target: f64) -> bool {
    if !step.valid { return false; }
    let dx = state.position - target;
    let next = Motion { target + step.xx * dx + step.xv * state.velocity, step.vx * dx + step.vv * state.velocity };
    if !is_finite(next.position) || !is_finite(next.velocity) { return false; }
    state = next;
    true
}
fn advance(config: Spring, state: Motion&, target: f64, dt: f64, reduced: bool = false) -> bool {
    if !is_finite(target) || !is_finite(state.position) || !is_finite(state.velocity) { return false; }
    let step = config.propagator(dt);
    if !step.valid { return false; }
    if reduced { state = Motion { target, 0 }; return true; }
    if dt == 0 { return true; }
    step.apply_spring(state, target)
}
// Solve in the moving frame, offset by the steady viscous drag.
fn track(config: Spring, state: Motion&, target: Motion, dt: f64, reduced: bool = false) -> bool {
    if !is_finite(target.position) || !is_finite(target.velocity) || !is_finite(state.position) || !is_finite(state.velocity) { return false; }
    let step = config.propagator(dt);
    if !step.valid { return false; }
    let end = target.position + dt * target.velocity;
    if !is_finite(end) { return false; }
    if reduced { state = Motion { end, 0 }; return true; }
    if dt == 0 { return true; }
    let offset = config.damping / config.stiffness * target.velocity;
    var rel = Motion { state.position - target.position + offset, state.velocity - target.velocity };
    if !step.apply_spring(rel, 0) { return false; }
    let next = Motion { end - offset + rel.position, target.velocity + rel.velocity };
    if !is_finite(next.position) || !is_finite(next.velocity) { return false; }
    state = next;
    true
}
fn is_settled(config: Spring, state: Motion, target: f64, epsilon: f64 = 0.001) -> bool {
    let omega, ratio = config.canonical();
    omega > 0 && is_finite(epsilon) && epsilon >= 0 && is_finite(state.velocity) && abs(state.position - target) <= epsilon && abs(state.velocity) <= omega * epsilon
}
// E = x² + (v / omega)² cannot increase at a fixed target. The first
// entry into this disk bounds both future position and future speed.
fn inside_energy(state: Motion, omega: f64, epsilon: f64) -> bool {
    let x = state.position / epsilon;
    let v = (state.velocity / omega) / epsilon;
    x * x + v * v <= 1
}
fn settle_time(config: Spring, state: Motion, target: f64, epsilon: f64 = 0.001) -> f64 {
    let omega, ratio = config.canonical();
    if omega <= 0 || !is_finite(target) || !is_finite(state.position) || !is_finite(state.velocity) || !is_finite(epsilon) || epsilon < 0 { return -1.0; }
    if state.position == target && state.velocity == 0 { return 0.0; }
    if ratio <= 0 || epsilon == 0 { return -1.0; }
    let initial = Motion { state.position - target, state.velocity };
    if initial.inside_energy(omega, epsilon) { return 0.0; }
    var lo = 0.0;
    var hi = 1.0 / omega;
    for i in 1024 {
        var trial = initial;
        if !config.advance(trial, 0, hi) { return -1.0; }
        if trial.inside_energy(omega, epsilon) {
            for j in 50 {
                let mid = lo + (hi - lo) * 0.5;
                trial = initial;
                if !config.advance(trial, 0, mid) { return -1.0; }
                if trial.inside_energy(omega, epsilon) { hi = mid; } else { lo = mid; }
            }
            return hi;
        }
        lo = hi; hi *= 2;
    }
    -1.0
}
enum SpringPlayback { Running, Paused, Stopped, Completed, Cancelled }
struct SpringAnimation {
    config: Spring, initial: f64, state: Motion, epsilon: f64 = 0.001, playback: SpringPlayback = SpringPlayback.Running,
}
fn animate_spring(config: Spring, initial: f64, epsilon: f64 = 0.001) -> SpringAnimation {
    SpringAnimation { config, initial, Motion { initial, 0 }, epsilon, .. }
}
fn tick(animation: SpringAnimation&, target: f64, dt: f64, reduced: bool = false) -> bool {
    var next = animation.state;
    let config = animation.config;
    if !is_finite(target) || !is_finite(animation.initial) || animation.epsilon < 0 || !is_finite(animation.epsilon) || !is_finite(dt) || dt < 0 { return false; }
    match animation.playback {
        Paused => { return true; },
        Stopped => { next.velocity = 0; },
        Completed => { next = Motion { target, 0 }; },
        Cancelled => { next = Motion { animation.initial, 0 }; },
        Running => {
            if !config.advance(next, target, dt, reduced) { return false; }
            if config.is_settled(next, target, animation.epsilon) { next = Motion { target, 0 }; }
        },
    }
    animation.state = next;
    true
}

// KUI's Slide parameters are specified as angular frequency, not stiffness.
struct Slide { from: f32, velocity: f32, at: i64 = -2000 }
struct Sample { value: f32, speed: f32, active: bool }
fn sample(s: Slide, target: f32, omega: f32, now: i64, reduced: bool = false) -> Sample {
    let t: f32 = max(0, now - s.at) / 1000.0;
    if reduced || t > 1.6 { return Sample { target, 0, false }; }
    let d = s.from - target;
    let k = s.velocity + omega * d;
    let e = exp(-omega * t);
    let offset = (d + k * t) * e;
    let speed = (s.velocity - omega * k * t) * e;
    if abs(offset) < 0.0008 && abs(speed) < 0.012 { return Sample { target, 0, false }; }
    Sample { target + offset, speed, true }
}
fn cubic_out(x: f32, x1: f32, x2: f32) -> f32 {
    if x <= 0 || x >= 1 { return clamp(x, 0.0, 1.0); }
    var lo: f32 = 0;
    var hi: f32 = 1;
    for i in 14 {
        let t: f32 = (lo + hi) * 0.5;
        let v = 1 - t;
        let at = 3 * x1 * v * v * t + 3 * x2 * v * t * t + t * t * t;
        if at < x { lo = t; } else { hi = t; }
    }
    let u: f32 = 1 - (lo + hi) * 0.5;
    1 - u * u * u
}

struct Transition { slide: Slide = Slide { .. }, target: bool }
fn transition_sample(s: Transition, omega: f32, now: i64, reduced: bool) -> Sample {
    s.slide.sample(if s.target { 1.0 } else { 0.0 }, omega, now, reduced)
}
fn retarget(s: Transition&, target: bool, omega: f32, now: i64, reduced: bool) {
    if reduced {
        s.target = target;
        s.slide = Slide { if target { 1.0 } else { 0.0 }, 0, now - 2000 };
        return;
    }
    if s.target == target { return; }
    let v = s.transition_sample(omega, now, false);
    s.slide = Slide { v.value, v.speed, now };
    s.target = target;
}

// Retarget a scalar without discontinuities. A drag or reduced motion
// commits the endpoint, so enabling motion again cannot replay an old slide.
struct AnimatedValue { slide: Slide = Slide { .. }, target: f32, ready: bool }
fn follow(v: AnimatedValue&, target: f32, seconds: f32, now: i64, immediate: bool = false) -> Sample {
    if !v.ready || immediate || seconds <= 0 {
        v = AnimatedValue { Slide { target, 0, now - 2000 }, target, true };
        return Sample { target, 0, false };
    }
    let omega: f32 = 5.236 / seconds;
    let current = v.slide.sample(v.target, omega, now);
    if target != v.target {
        v.slide = Slide { current.value, current.speed, now };
        v.target = target;
        return Sample { current.value, current.speed, true };
    }
    current
}

struct Tween { start: f32, end: f32, at: f64, duration: f64 }
fn sample(t: Tween, now: f64, reduced: bool) -> f32 {
    if reduced || t.duration <= 0 || now >= t.at + t.duration { return t.end; }
    if now <= t.at { return t.start; }
    let x = ((now - t.at) / t.duration) as f32;
    t.start + (t.end - t.start) * x * x * (3 - 2 * x)
}

struct SpringEasing { config: Spring, seconds: f64 }
fn sampled_easing(config: Spring, epsilon: f64 = 0.001) -> SpringEasing {
    SpringEasing { config, config.settle_time(Motion { .. }, 1, epsilon) }
}
fn ease(curve: SpringEasing, progress: f64) -> f64 {
    if progress <= 0 { return 0.0; }
    if progress >= 1 || curve.seconds == 0 { return 1.0; }
    var state = Motion { .. };
    if curve.seconds < 0 || !curve.config.advance(state, 1, curve.seconds * progress) { return progress; }
    state.position
}
