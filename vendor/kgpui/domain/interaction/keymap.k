namespace kgpui;
import std;
import dictionary;

struct KeyTag { start: i64, end: i64, value: i64, stop: i64 }
struct KeyLayer { start: i64, offset: i64 }
root struct KeyContexts {
    layers: KeyLayer[>..<], tags: KeyTag[>..<], bytes: u8[>..<], version: i64,
}
fn key_space(s: const u8[:], at: i64&) {
    while at < s.len && (s[at] == 32 || (s[at] >= 9 && s[at] <= 13)) { at++; }
}
fn key_name(s: const u8[:], at: i64&, operator: bool = false) -> bool {
    let start = at;
    while at < s.len {
        let c = s[at];
        if c >= 128 || c == 95 || c == 45 || (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) { at++; } else { break; }
    }
    if at == start && operator && at < s.len {
        let c = s[at];
        if c == 60 || c == 62 || c == 126 || c == 34 || c == 63 { at++; }
    }
    at > start
}
fn pop_context(stack: KeyContexts&) -> bool {
    if stack.layers.len == 0 { return false; }
    let prior = stack.layers.pop();
    stack.tags.resize(prior.start, KeyTag { .. });
    stack.bytes.resize(prior.offset, 0);
    stack.version++;
    true
}
fn push_context(stack: KeyContexts&, text: const u8[:]) -> bool {
    if text.len > 65536 || !valid_utf8(text) { return false; }
    let base = stack.bytes.len;
    var at = 0;
    let start = stack.tags.len;
    key_space(text, at);
    while at < text.len {
        let name = at;
        if !key_name(text, at) { stack.tags.resize(start, KeyTag { .. }); return false; }
        let end = at;
        key_space(text, at);
        var value = at;
        if at < text.len && text[at] == 61 {
            at++; key_space(text, at);
            value = at;
            if !key_name(text, at, true) { stack.tags.resize(start, KeyTag { .. }); return false; }
        }
        stack.tags.push(KeyTag { base + name, base + end, base + value, base + at });
        key_space(text, at);
    }
    stack.layers.push(KeyLayer { start, base });
    stack.bytes.append(text);
    stack.version++;
    true
}
enum KeyTest { Name, Equal, Different, Not, And, Or, Descendant }
struct KeyExpr { op: KeyTest = KeyTest.Name, left: i64, right: i64 }
enum BindingMode { Run, Disable, Unbind }
struct KeyRule { first: i64, count: i64, action: i64, predicate: i64, mode: BindingMode = BindingMode.Run, source: i64, next: i64 }
root struct Keymap {
    buckets: dictionary<i64, i64>, keys: Key[>..<], rules: KeyRule[>..<], source: u8[>..<], nodes: KeyExpr[>..<], version: i64,
}

recursive fn key_expr(map: Keymap&, s: const u8[:], at: i64&, minimum: i64, depth: i64) -> i64 {
    key_space(s, at);
    if at >= s.len || depth > 48 { return -1; }
    var lhs = 0;
    if s[at] == 40 {
        at++;
        lhs = map.key_expr(s, at, 0, depth + 1);
        if lhs < 0 || at >= s.len || s[at] != 41 { return -1; }
        at++;
    } else if s[at] == 33 {
        at++;
        let inner = map.key_expr(s, at, 5, depth + 1);
        if inner < 0 { return -1; }
        lhs = map.nodes.len;
        map.nodes.push(KeyExpr { KeyTest.Not, inner, 0 });
    } else {
        let begin = at;
        if !key_name(s, at, true) { return -1; }
        lhs = map.nodes.len;
        map.nodes.push(KeyExpr { KeyTest.Name, map.source.len + begin, map.source.len + at });
    }
    loop {
        key_space(s, at);
        if at >= s.len || s[at] == 41 { break; }
        var precedence = 0;
        var op = KeyTest.Name;
        if s[at] == 62 { precedence = 1; op = KeyTest.Descendant; }
        else if at + 1 < s.len {
            let symbol = s[at..at + 2];
            if symbol == "||" { precedence = 2; op = KeyTest.Or; }
            if symbol == "&&" { precedence = 3; op = KeyTest.And; }
            if symbol == "==" { precedence = 4; op = KeyTest.Equal; }
            if symbol == "!=" { precedence = 4; op = KeyTest.Different; }
        }
        if precedence == 0 { return -1; }
        if precedence < minimum { break; }
        at += if precedence == 1 { 1 } else { 2 };
        let rhs = map.key_expr(s, at, precedence + 1, depth + 1);
        if rhs < 0 { return -1; }
        if precedence == 4 && (map.nodes[lhs].op != KeyTest.Name || map.nodes[rhs].op != KeyTest.Name) { return -1; }
        map.nodes.push(KeyExpr { op, lhs, rhs });
        lhs = map.nodes.len - 1;
    }
    lhs
}
fn bind_keys(map: Keymap&, keys: const Key[:], action: i64, context: const u8[:] = "", mode: BindingMode = BindingMode.Run, source: i64 = 0) -> bool {
    if keys.len == 0 || keys.len > 64 || source < 0 || (action <= 0 && mode != BindingMode.Disable) || context.len > 4096 || !valid_utf8(context) { return false; }
    var predicate = -1;
    if context.len > 0 {
        let mark = map.nodes.len;
        var pos = 0;
        predicate = map.key_expr(context, pos, 0, 0);
        if predicate < 0 || pos != context.len || map.nodes.len - mark > 128 { map.nodes.resize(mark, KeyExpr { .. }); return false; }
        map.source.append(context);
    }
    let head = map.first_rule(keys[0].code);
    map.rules.push(KeyRule { map.keys.len, keys.len, action, predicate, mode, source, head });
    let inserted = map.buckets.insert(keys[0].code, map.rules.len);
    map.keys.append(keys);
    map.version++;
    true
}
recursive fn key_matches(map: Keymap&, stack: KeyContexts&, node: i64, start: i64, end: i64, limit: i64, budget: i64&) -> bool {
    if end <= start || budget <= 0 { return false; }
    budget--;
    let expr = map.nodes[node];
    match expr.op {
        Not => {
            var i = start;
            while i < limit {
                i++;
                if map.key_matches(stack, expr.left, start, i, limit, budget) { return false; }
                if budget <= 0 { return false; }
            }
            return true;
        },
        Descendant => {
            var i = start + 1;
            while i < end && budget > 0 {
                if map.key_matches(stack, expr.left, start, i, limit, budget) { return map.key_matches(stack, expr.right, i, end, end, budget); }
                i++;
            }
            return false;
        },
        And => { return map.key_matches(stack, expr.left, start, end, limit, budget) && map.key_matches(stack, expr.right, start, end, limit, budget); },
        Or => { return map.key_matches(stack, expr.left, start, end, limit, budget) || map.key_matches(stack, expr.right, start, end, limit, budget); },
        _ => {},
    }
    let name = if expr.op == KeyTest.Name { expr } else { map.nodes[expr.left] };
    var i = stack.layers[end - 1].start;
    let stop = if end == stack.layers.len { stack.tags.len } else { stack.layers[end].start };
    while i < stop {
        let tag = stack.tags[i];
        if stack.bytes[tag.start..tag.end] == map.source[name.left..name.right] {
            if expr.op == KeyTest.Name { return true; }
            let value = map.nodes[expr.right];
            let equal = stack.bytes[tag.value..tag.stop] == map.source[value.left..value.right];
            return equal == (expr.op == KeyTest.Equal);
        }
        i++;
    }
    expr.op == KeyTest.Different
}
fn key_depth(map: Keymap&, stack: KeyContexts&, index: i64) -> i64 {
    if index < 0 || index >= map.rules.len { return -1; }
    let predicate = map.rules[index].predicate;
    var end = stack.layers.len;
    if predicate < 0 { return end; }
    var budget = 131072;
    while end > 0 && budget > 0 {
        let matched = map.key_matches(stack, predicate, 0, end, stack.layers.len, budget);
        if matched && budget > 0 { return end; }
        end--;
    }
    -1
}

fn first_rule(map: Keymap&, code: i64) -> i64 {
    let first = map.buckets.get(code);
    if first { return first; }
    0
}
fn clear_keymap(map: Keymap&) {
    map.buckets.clear();
    map.rules.clear();
    map.keys.clear();
    map.nodes.clear();
    map.source.clear();
    map.version++;
}
struct KeyCandidate { index: i64, depth: i64 }
struct KeyMatches { pending: bool, exact: KeyCandidate[>..<] }
fn insert_candidate(out: KeyCandidate[>..<]&, candidate: KeyCandidate) {
    // Rules are visited in reverse declaration order. Preserve ties.
    var i = out.len;
    out.push(candidate);
    while i > 0 && out[i - 1].depth < candidate.depth {
        out[i] = out[i - 1];
        i--;
    }
    out[i] = candidate;
}
fn matches_for(map: Keymap&, contexts: KeyContexts&, input: const Key[:], out: KeyMatches&) {
    out.exact.clear();
    out.pending = false;
    if input.len == 0 { return; }
    var extensions: i64[>..<] = [];
    var link = map.first_rule(input[0].code);
    while link != 0 {
        let index = link - 1;
        let rule = map.rules[index];
        link = rule.next;
        if !begins(map.keys[rule.first..rule.first + rule.count], input) { continue; }
        let depth = map.key_depth(contexts, index);
        if depth < 0 { continue; }
        if rule.count == input.len { out.exact.insert_candidate(KeyCandidate { index, depth }); }
        else { extensions.push(index); }
    }
    var disabled = -1;
    var unbound: i64[>..<] = [];
    var keep = 0;
    for i in out.exact.len {
        let candidate = out.exact[i];
        let rule = map.rules[candidate.index];
        if rule.mode == BindingMode.Disable {
            if disabled < 0 || rule.source < disabled { disabled = rule.source; }
            continue;
        }
        if disabled >= 0 && rule.source >= disabled { continue; }
        if rule.mode == BindingMode.Unbind { unbound.push(rule.action); continue; }
        var hidden = false;
        for action in unbound { if rule.action == action { hidden = true; break; } }
        if !hidden { out.exact[keep] = candidate; keep++; }
    }
    out.exact.resize(keep, KeyCandidate { .. });
    // Only a later declaration can extend an exact match. For a given
    // sequence the last declaration decides whether the prefix is live.
    for i in extensions.len {
        let index = extensions[i];
        if keep > 0 && out.exact[0].index > index { break; }
        let rule = map.rules[index];
        if rule.mode != BindingMode.Run { continue; }
        var suppressed = false;
        for j in i {
            let other = map.rules[extensions[j]];
            if other.count == rule.count && map.keys[other.first..other.first + other.count] == map.keys[rule.first..rule.first + rule.count] { suppressed = true; break; }
        }
        if !suppressed { out.pending = true; break; }
    }
}
fn possible_next(map: Keymap&, contexts: KeyContexts&, input: const Key[:], out: KeyCandidate[>..<]&) {
    out.clear();
    var full = KeyMatches { .. };
    var index = map.rules.len;
    while index > 0 {
        index--;
        let r = map.rules[index];
        if r.count <= input.len || r.mode != BindingMode.Run { continue; }
        let keys = map.keys[r.first..r.first + r.count];
        if !begins(keys, input) { continue; }
        map.matches_for(contexts, keys, full);
        for candidate in full.exact { if candidate.index == index { out.insert_candidate(candidate); break; } }
    }
}
