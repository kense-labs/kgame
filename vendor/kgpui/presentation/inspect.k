namespace kgpui;
import std;

// Snapshot values remain valid after layout and tree rebuilds.
struct Inspection {
    id:          i64, parent: i64, bounds: Rect, visible: Rect, offset: f32, limit: f32,
    interactive: bool, enabled: bool, focusable: bool,
}
fn inspect_at<F>(tree: Tree&, x: f32, y: f32) -> i64 {
    var index = tree.order.len;
    while index > 0 {
        index--;
        var i = tree.order[index];
        let n = tree.nodes[i];
        if !n.active || !inside(intersection(n.mask, n.bounds), x, y) { continue; }
        while i >= 0 {
            let node = tree.nodes[i];
            let parent = if node.parent < 0 { 0 } else { tree.nodes[node.parent].id };
            F(Inspection { node.id, parent, node.bounds, intersection(node.mask, node.bounds),
                node.offset, node.limit, node.interactive, node.enabled, node.focusable });
            i = node.parent;
        }
        return n.id;
    }
    0
}

struct FrameSample {
    layout_ns: i64, input_ns: i64, paint_ns: i64, submit_ns: i64,
    nodes:     i64, targets: i64, commands: i64, bytes: i64, repainted: bool,
}
struct Profiler {
    history: FrameSample[120] = [FrameSample { .. }; 120], count: i64,
}
struct FrameStats { frames: i64, repaints: i64, mean_ns: i64, p95_ns: i64, max_ns: i64 }
fn record(p: Profiler&, frame: FrameSample) {
    p.history[p.count % p.history.len] = frame;
    p.count++;
}
// Summarize on request, keeping the per-frame write constant time.
fn stats(p: Profiler&) -> FrameStats {
    let n = min(p.count, p.history.len);
    if n == 0 { return FrameStats { .. }; }
    var times = [0; 120];
    var sum = 0;
    var repaints = 0;
    for i in n {
        let sample = p.history[i];
        let elapsed = sample.layout_ns + sample.input_ns + sample.paint_ns + sample.submit_ns;
        sum += elapsed;
        if sample.repainted { repaints++; }
        var at = i;
        while at > 0 && times[at - 1] > elapsed { times[at] = times[at - 1]; at--; }
        times[at] = elapsed;
    }
    FrameStats { n, repaints, sum / n, times[(n * 95 + 99) / 100 - 1], times[n - 1] }
}
