namespace kgpui;
import math;
import std;

// Repeated edits reuse the node's metric storage until a rebuild replaces it.
fn clear_paragraph(tree: Tree&, index: i64) -> bool {
    if index < 0 || index >= tree.nodes.len || tree.nodes[index].paragraph.height == 0 { return false; }
    tree.nodes[index].paragraph.height = 0;
    tree.nodes[index].paragraph.count = 0;
    tree.nodes[index].content = Size { .. };
    true
}

fn measure_paragraph(tree: Tree&, index: i64, e: Editor&, edges: const f32[:], height: f32) -> bool {
    let n = e.boundaries.len - 1;
    if index < 0 || index >= tree.nodes.len || tree.nodes[index].tail >= 0 ||
        n < 0 || edges.len != 2 * n || height <= 0 || !is_finite(height * (n + 1)) { return false; }
    for v in edges { if !is_finite(v) || v < 0 { return false; } }
    if e.breaks.len == 0 { line_breaks(e.text, e.breaks); }
    var maximum: f32 = 0;
    var minimum: f32 = 0;
    var line:    f32 = 0;
    var word:    f32 = 0;
    var lines = 1;
    for i in n {
        let m = e.cluster_metric(edges, i);
        if m.hard { lines++; line = 0; word = 0; continue; }
        line += m.width;
        if !is_finite(line) { return false; }
        word += m.width;
        maximum = max(maximum, line);
        minimum = max(minimum, word);
        if m.soft { word = 0; }
    }
    var p = tree.nodes[index].paragraph;
    if n > p.capacity {
        p.start = tree.clusters.len;
        p.capacity = max(n, p.capacity * 2);
        tree.clusters.resize(p.start + p.capacity, ClusterMetric { .. });
    }
    for i in n { tree.clusters[p.start + i] = e.cluster_metric(edges, i); }
    p.count = n;
    p.revision = e.revision;
    p.fitted_lines = 0;
    p.height = height;
    p.minimum = minimum;
    tree.nodes[index].paragraph = p;
    tree.nodes[index].content = Size { maximum, lines * height };
    true
}

// Commit host measurements only for the width used by this layout pass.
// Return one if the caller must lay out again, zero if already correct.
fn fit_paragraph(tree: Tree&, index: i64, e: Editor&, text: TextLayout&) -> i64 {
    if index < 0 || index >= tree.nodes.len { return -1; }
    let node = tree.nodes[index];
    let p = node.paragraph;
    if p.height <= 0 || p.height != text.height || p.revision != e.revision || text.revision != e.revision ||
       p.count + 1 != e.boundaries.len || text.advances.len != e.boundaries.len ||
       text.wrap <= 0 || text.wrap != node.measured_width || text.lines.len == 0 { return -1; }
    for row in text.lines { if row.end - row.start > 1 && row.width > text.wrap { return -1; } }
    tree.nodes[index].paragraph.fitted_width = text.wrap;
    tree.nodes[index].paragraph.fitted_lines = text.lines.len;
    if node.intrinsic.height == text.lines.len * p.height + 2 * node.style.inset_y { 0 } else { 1 }
}
