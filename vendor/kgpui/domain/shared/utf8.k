// Decoding adapted from ktui/unicode.k. See UNICODE-LICENSE.txt.
namespace kgpui;
fn utf8_decode(s: const u8[:], at: i64) -> u32, i64 {
    let b0 = s[at];
    if b0 < 0x80 { return b0, 1; }
    if b0 >= 0xC2 && b0 <= 0xDF && at + 1 < s.len {
        let b1 = s[at + 1];
        if b1 >= 0x80 && b1 <= 0xBF {
            return (((b0 as u32) & 0x1F) << 6) | ((b1 as u32) & 0x3F), 2;
        }
    }
    if b0 >= 0xE0 && b0 <= 0xEF && at + 2 < s.len {
        let b1 = s[at + 1];
        let b2 = s[at + 2];
        let valid_second = b1 >= 0x80 && b1 <= 0xBF &&
            (b0 != 0xE0 || b1 >= 0xA0) && (b0 != 0xED || b1 <= 0x9F);
        if valid_second && b2 >= 0x80 && b2 <= 0xBF {
            return (((b0 as u32) & 0x0F) << 12) | (((b1 as u32) & 0x3F) << 6) | ((b2 as u32) & 0x3F), 3;
        }
    }
    if b0 >= 0xF0 && b0 <= 0xF4 && at + 3 < s.len {
        let b1 = s[at + 1];
        let b2 = s[at + 2];
        let b3 = s[at + 3];
        let valid_second = b1 >= 0x80 && b1 <= 0xBF &&
            (b0 != 0xF0 || b1 >= 0x90) && (b0 != 0xF4 || b1 <= 0x8F);
        if valid_second && b2 >= 0x80 && b2 <= 0xBF && b3 >= 0x80 && b3 <= 0xBF {
            return (((b0 as u32) & 7) << 18) | (((b1 as u32) & 0x3F) << 12) |
                (((b2 as u32) & 0x3F) << 6) | ((b3 as u32) & 0x3F), 4;
        }
    }
    return 0xFFFD, 1;
}
fn valid_utf8(text: const u8[:]) -> bool {
    var i = 0;
    while i < text.len {
        let cp, n = utf8_decode(text, i);
        if cp == 0xFFFD && n != 3 { return false; }
        i += n;
    }
    true
}
