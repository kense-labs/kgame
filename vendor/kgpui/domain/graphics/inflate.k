namespace kgpui;
import std;
import binary;

// Decode a single zlib stream into an exact-size buffer. No allocation
// follows a length or distance from the compressed stream.
struct BitInput { data: const u8[:], bit: i64, failed: bool }
fn read_bits(input: BitInput&, n: i64) -> i64 {
    if n < 0 || n > 16 || input.bit + n > input.data.len * 8 { input.failed = true; return 0; }
    var value = 0;
    var shift = 0;
    while shift < n {
        let offset = input.bit % 8;
        let amount = min(8 - offset, n - shift);
        let byte: i64 = input.data[input.bit / 8];
        value |= ((byte >> offset) & ((1 << amount) - 1)) << shift;
        input.bit += amount;
        shift += amount;
    }
    value
}
struct Huffman { count: i64[16], symbols: i64[288], longest: i64 }
fn build_codes(h: Huffman&, lengths: const i64[:], complete: bool) -> bool {
    h.longest = 0;
    for i in 16 { h.count[i] = 0; }
    if lengths.len > 288 { return false; }
    for n in lengths {
        if n < 0 || n > 15 { return false; }
        h.count[n]++;
        h.longest = max(h.longest, n);
    }
    var available = 1;
    var offset = [0; 16];
    for i in 1..16 {
        available = available * 2 - h.count[i];
        if available < 0 { return false; }
        if i > 1 { offset[i] = offset[i - 1] + h.count[i - 1]; }
    }
    if available != 0 && (complete || h.longest > 1) { return false; }
    for i in lengths.len {
        let n = lengths[i];
        if n > 0 { h.symbols[offset[n]] = i; offset[n]++; }
    }
    true
}
fn symbol(input: BitInput&, h: Huffman&) -> i64 {
    var code = 0;
    var start = 0;
    for n in 1..h.longest + 1 {
        code = code * 2 + input.read_bits(1);
        if input.failed { return -1; }
        if code < h.count[n] { return h.symbols[start + code]; }
        code -= h.count[n];
        start += h.count[n];
    }
    -1
}
fn block_codes(input: BitInput&, literal: Huffman&, distance: Huffman&, fixed: bool) -> bool {
    var lengths = [0; 320];
    if fixed {
        for i in 288 { lengths[i] = if i < 144 { 8 } else if i < 256 { 9 } else if i < 280 { 7 } else { 8 }; }
        for i in 288..320 { lengths[i] = 5; }
        return literal.build_codes(lengths[..288], true) && distance.build_codes(lengths[288..], true);
    }
    let n = input.read_bits(5) + 257;
    let d = input.read_bits(5) + 1;
    let c = input.read_bits(4) + 4;
    if n > 286 || d > 30 || input.failed { return false; }
    let order = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15];
    var codes = [0; 19];
    for i in c { codes[order[i]] = input.read_bits(3); }
    var alphabet = Huffman { .. };
    if input.failed || !alphabet.build_codes(codes, true) { return false; }
    var pos = 0;
    while pos < n + d {
        let token = input.symbol(alphabet);
        if token < 0 { return false; }
        var count = 1;
        var value = token;
        if token == 16 {
            if pos == 0 { return false; }
            value = lengths[pos - 1];
            count = 3 + input.read_bits(2);
        } else if token == 17 { value = 0; count = 3 + input.read_bits(3); }
        else if token == 18 { value = 0; count = 11 + input.read_bits(7); }
        if input.failed || count > n + d - pos { return false; }
        for j in count { lengths[pos + j] = value; }
        pos += count;
    }
    lengths[256] != 0 && literal.build_codes(lengths[..n], false) && distance.build_codes(lengths[n..n + d], false)
}
fn inflate_block(input: BitInput&, out: u8[:], pos: i64&, window: i64, kind: i64) -> bool {
    if kind == 0 {
        input.bit = (input.bit + 7) / 8 * 8;
        let len = input.read_bits(16);
        let inverse = input.read_bits(16);
        if input.failed || len + inverse != 65535 || len > out.len - pos || len > input.data.len - input.bit / 8 { return false; }
        for i in len { out[pos + i] = input.data[input.bit / 8 + i]; }
        input.bit += 8 * len;
        pos += len;
        return true;
    }
    var literal = Huffman { .. };
    var distance = Huffman { .. };
    if kind == 3 || !input.block_codes(literal, distance, kind == 1) { return false; }
    let sizes = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258];
    let bases = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577];
    loop {
        let token = input.symbol(literal);
        if token == 256 { return true; }
        if token < 0 || token > 285 || pos >= out.len { return false; }
        if token < 256 { out[pos] = token as u8; pos++; continue; }
        let index = token - 257;
        let length = sizes[index] + input.read_bits(if index == 28 { 0 } else { max(0, index / 4 - 1) });
        let code = input.symbol(distance);
        if code < 0 || code >= bases.len { return false; }
        let back = bases[code] + input.read_bits(max(0, code / 2 - 1));
        if input.failed || length > out.len - pos || back > pos || back > window { return false; }
        // Forward copying is required when a run overlaps its own prefix.
        for i in length { out[pos + i] = out[pos + i - back]; }
        pos += length;
    }
}
fn inflate_zlib(data: const u8[:], out: u8[:]) -> bool {
    if data.len < 6 || data.len > 67108864 { return false; }
    let cmf:   i64 = data[0];
    let flags: i64 = data[1];
    if cmf % 16 != 8 || cmf / 16 > 7 || (flags & 32) != 0 || (cmf * 256 + flags) % 31 != 0 { return false; }
    let window = 1 << (cmf / 16 + 8);
    var input = BitInput { data[2..data.len - 4], 0, false };
    var pos = 0;
    loop {
        let last = input.read_bits(1);
        let kind = input.read_bits(2);
        if input.failed || !input.inflate_block(out, pos, window, kind) { return false; }
        if last == 1 { break; }
    }
    if pos != out.len || (input.bit + 7) / 8 != input.data.len { return false; }
    var a = 1;
    var b = 0;
    for v in out { a = (a + v) % 65521; b = (b + a) % 65521; }
    b * 65536 + a == binary::u32be(data, data.len - 4)
}
