namespace kgpui;
import math;
import std;

// Content-box dimensions in logical pixels. Zero upper bounds are open.
// A query container's intrinsic size comes from its own content and insets,
// so a matching descendant cannot change the size it is querying.
struct Condition { min_width: f32, max_width: f32, min_height: f32, max_height: f32 }
struct Rule { target: i64, condition: Condition, base: Style, style: Style, collapse: bool, matched: bool, next: i64 }
fn matches(c: Condition, width: f32, height: f32) -> bool {
    width >= c.min_width && height >= c.min_height && (c.max_width == 0 || width < c.max_width) &&
        (c.max_height == 0 || height < c.max_height)
}
// Each target uses one ancestor. Later matching declarations take precedence.
fn query(tree: Tree&, container: i64, target: i64, c: Condition, style: Style, collapse: bool = false) -> bool {
    if container < 0 || target <= container || target >= tree.nodes.len || !valid_style(style) { return false; }
    for x in [c.min_width, c.max_width, c.min_height, c.max_height] {
        if x < 0 || !is_finite(x) { return false; }
    }
    if (c.max_width > 0 && c.min_width >= c.max_width) || (c.max_height > 0 && c.min_height >= c.max_height) { return false; }
    var ancestor = tree.nodes[target].parent;
    while ancestor > container { ancestor = tree.nodes[ancestor].parent; }
    if ancestor != container { return false; }
    let owner = tree.nodes[target].query_owner;
    if owner >= 0 && owner != container { return false; }
    var base = tree.nodes[target].style;
    let first = tree.nodes[container].first_rule;
    if owner >= 0 {
        var index = first;
        while index >= 0 {
            if tree.rules[index].target == target { base = tree.rules[index].base; break; }
            index = tree.rules[index].next;
        }
    }
    let index = tree.rules.len;
    let last = tree.nodes[container].last_rule;
    tree.rules.push(Rule { target, c, base, style, collapse, false, -1 });
    if last < 0 { tree.nodes[container].first_rule = index; } else { tree.rules[last].next = index; }
    tree.nodes[container].last_rule = index;
    tree.nodes[target].query_owner = container;
    true
}
fn apply_queries(tree: Tree&, container: i64) -> bool {
    let n = tree.nodes[container];
    let width = max(0.0, n.bounds.w - 2 * n.style.inset_x);
    let height = max(0.0, n.bounds.h - 2 * n.style.inset_y);
    var changed = false;
    var i = n.first_rule;
    while i >= 0 {
        let rule = tree.rules[i];
        let enabled = rule.condition.matches(width, height);
        if enabled != rule.matched {
            tree.rules[i].matched = enabled;
            changed = true;
        }
        i = rule.next;
    }
    if !changed { return false; }
    i = n.first_rule;
    while i >= 0 {
        let rule = tree.rules[i];
        tree.nodes[rule.target].style = rule.base;
        tree.nodes[rule.target].collapsed = false;
        i = rule.next;
    }
    i = n.first_rule;
    while i >= 0 {
        let rule = tree.rules[i];
        if rule.matched {
            tree.nodes[rule.target].style = rule.style;
            tree.nodes[rule.target].collapsed = rule.collapse;
        }
        i = rule.next;
    }
    true
}
