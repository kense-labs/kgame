namespace kgame;
import kgpui;
import std;
import math;

// Syntax is an overlay on KGPUI's grapheme layout. Cache one style byte
// per source byte so wraps, horizontal positions and hit testing stay in sync.
enum Grammar { Plain, K, Braces, Script, Python, Shell, Json, Data, Markdown }
let SYN_COMMENT: u8 = 1;
let SYN_STRING: u8 = 2;
let SYN_NUMBER: u8 = 3;
let SYN_KEYWORD: u8 = 4;
let SYN_TYPE: u8 = 5;
let SYN_CALL: u8 = 6;
let SYN_PROPERTY: u8 = 7;

fn grammar_for(path: const u8[:]) -> Grammar {
    let name = path_basename(path);
    var ext = name.len;
    while ext > 0 && name[ext-1] != '.' { ext--; }
    let suffix = name[ext..];
    if suffix == "k" || suffix == "kcl" { return Grammar.K; }
    if suffix == "py" || suffix == "pyi" { return Grammar.Python; }
    if suffix == "json" || suffix == "jsonl" || suffix == "jsonc" { return Grammar.Json; }
    if suffix == "yaml" || suffix == "yml" || suffix == "toml" || suffix == "ini" { return Grammar.Data; }
    if suffix == "md" || suffix == "markdown" || suffix == "mdx" { return Grammar.Markdown; }
    if suffix == "sh" || suffix == "bash" || suffix == "zsh" || name == "Makefile" || name == "Dockerfile" { return Grammar.Shell; }
    for ext_name in ["js","ts","mjs","cjs","tsx","jsx","mts","cts"] {
        if str_eq(suffix,ext_name) { return Grammar.Script; }
    }
    for ext_name in ["c","h","cpp","cc","hpp","rs","swift","java","kt","go","m","mm","cs","zig","css","scss"] {
        if str_eq(suffix,ext_name) { return Grammar.Braces; }
    }
    Grammar.Plain
}

fn syntax_word(c: u8) -> bool {
    (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_' || c >= 128
}
fn digit_byte(c: u8) -> bool { c >= '0' && c <= '9' }

fn word_ink(word: const u8[:], mode: Grammar, next: u8) -> u8 {
    if word == "true" || word == "false" || word == "null" || word == "True" || word == "False" ||
       word == "None" || word == "nil" || word == "undefined" { return SYN_NUMBER; }
    if mode == Grammar.Json { return 0; }
    if mode == Grammar.Data { return if next == ':' || next == '=' { SYN_PROPERTY } else { 0 }; }
    if word == "fn" || word == "if" || word == "else" || word == "for" || word == "in" || word == "as" ||
       word == "import" || word == "return" || word == "const" || word == "let" || word == "var" ||
       word == "while" || word == "match" || word == "case" || word == "switch" || word == "break" ||
       word == "continue" || word == "try" || word == "catch" || word == "enum" || word == "struct" ||
       word == "namespace" || word == "from" || word == "async" || word == "await" || word == "defer" ||
       word == "export" || word == "class" || word == "type" || word == "guard" || word == "extern" ||
       word == "root" || word == "static" || word == "private" || word == "public" || word == "default" ||
       word == "func" || word == "function" || word == "def" || word == "new" || word == "throw" ||
       word == "pub" || word == "use" || word == "impl" || word == "mut" || word == "interface" ||
       word == "extends" || word == "package" || word == "yield" || word == "do" { return SYN_KEYWORD; }
    if mode == Grammar.Python && (word == "or" || word == "and" || word == "not" || word == "with" ||
        word == "elif" || word == "is" || word == "pass" || word == "lambda" || word == "raise" || word == "except") { return SYN_KEYWORD; }
    if mode == Grammar.Shell && (word == "then" || word == "fi" || word == "done" || word == "esac" ||
        word == "echo" || word == "local" || word == "exit") { return SYN_KEYWORD; }
    if word == "bool" || word == "int" || word == "float" || word == "double" || word == "void" ||
       word == "char" || word == "string" || word == "number" || word == "boolean" ||
       word == "u8" || word == "u16" || word == "u32" || word == "u64" || word == "i8" ||
       word == "i16" || word == "i32" || word == "i64" || word == "f32" || word == "f64" ||
       (word[0] >= 'A' && word[0] <= 'Z') { return SYN_TYPE; }
    if next == '(' { return SYN_CALL; }
    if mode == Grammar.Script && next == ':' { return SYN_PROPERTY; }
    0
}

fn syntax_after(s: const u8[:], pos: i64) -> u8 {
    var i = pos;
    while i < s.len && (s[i]==' ' || s[i]=='\t') { i++; }
    if i >= s.len { return 0; }
    s[i]
}
fn token_styles(s: const u8[:], mode: Grammar, styles: u8[>..<]&) {
    styles.clear();
    if mode == Grammar.Plain { return; }
    styles.resize(s.len,0);
    let hash = mode == Grammar.Python || mode == Grammar.Shell || mode == Grammar.Data;
    let md = mode == Grammar.Markdown;
    var i = 0;
    var fence = false;
    while i < s.len {
        let start = i;
        let c = s[i];
        let next: u8 = if i+1 < s.len { s[i+1] } else { 0 };
        var tone: u8 = 0;
        if md {
            let first = i == 0 || s[i-1]=='\n';
            if first && str_starts_with(s[i..],"```") {
                fence = !fence; tone = SYN_CALL;
            } else if fence { tone = SYN_STRING; }
            else if first && c == '#' { tone = SYN_KEYWORD; }
            else if first && c == '>' { tone = SYN_COMMENT; }
            if tone != 0 { while i < s.len && s[i]!='\n' { i++; } }
            else if c == '`' {
                i++;
                while i < s.len && s[i]!='\n' && s[i]!='`' { i++; }
                if i < s.len && s[i]=='`' { i++; }
                tone = SYN_STRING;
            }
        } else if (hash && c == '#') || (!hash && c == '/' && next == '/') {
            while i < s.len && s[i]!='\n' { i++; }
            tone = SYN_COMMENT;
        } else if !hash && c == '/' && next == '*' {
            i += 2;
            while i < s.len {
                if s[i]=='*' && i+1<s.len && s[i+1]=='/' { i += 2; break; }
                i++;
            }
            tone = SYN_COMMENT;
        } else if c == '"' || c == 39 || c == '`' {
            let triple = (mode == Grammar.Python || mode == Grammar.Data) && c==next && i+2<s.len && s[i+2]==c;
            i += if triple { 3 } else { 1 };
            while i < s.len {
                if s[i]=='\\' { i = min(s.len,i+2); continue; }
                if s[i]=='\n' && !triple && c!='`' && mode!=Grammar.Shell { break; }
                if s[i]==c {
                    if !triple { i++; break; }
                    if i+2<s.len && s[i+1]==c && s[i+2]==c { i += 3; break; }
                }
                i++;
            }
            tone = if syntax_after(s,i)==':' && (mode==Grammar.Json || mode==Grammar.Script) { SYN_PROPERTY } else { SYN_STRING };
        } else if digit_byte(c) {
            i++;
            while i<s.len {
                let b = s[i];
                if !digit_byte(b) && !syntax_word(b) && !(b=='.' && i+1<s.len && digit_byte(s[i+1])) &&
                    !((b=='-' || b=='+') && (s[i-1]=='e' || s[i-1]=='E')) { break; }
                i++;
            }
            tone = SYN_NUMBER;
        } else if syntax_word(c) {
            i++;
            while i<s.len && (syntax_word(s[i]) || digit_byte(s[i])) { i++; }
            tone = word_ink(s[start..i],mode,syntax_after(s,i));
        }
        if start == i { i++; }
        if tone != 0 { for j in start..i { styles[j] = tone; } }
    }
}

root struct TokenCache {
    revision: i64 = -1,
    mode: Grammar = Grammar.Plain,
    styles: u8[>..<],
}
var active_tokens = TokenCache { .. };

fn prepare_tokens(cache: TokenCache&, ed: kgpui::Editor&, mode: Grammar) {
    if cache.revision == ed.revision && cache.mode == mode { return; }
    token_styles(ed.text,mode,cache.styles);
    cache.revision = ed.revision;
    cache.mode = mode;
}

fn token_color(tone: u8, dark: bool, base: kgpui::Color) -> kgpui::Color {
    if tone == SYN_COMMENT { return c_rgb(if dark { 0x88929D } else { 0x657182 }).ink; }
    if tone == SYN_STRING { return c_rgb(if dark { 0x9DCEAC } else { 0x166946 }).ink; }
    if tone == SYN_NUMBER { return c_rgb(if dark { 0xEBB585 } else { 0x99522A }).ink; }
    if tone == SYN_KEYWORD { return c_rgb(if dark { 0xCCAEF5 } else { 0x8040AC }).ink; }
    if tone == SYN_TYPE { return c_rgb(if dark { 0x77CECA } else { 0x006F75 }).ink; }
    if tone == SYN_CALL { return c_rgb(if dark { 0x95C1FA } else { 0x1C5BB2 }).ink; }
    if tone == SYN_PROPERTY { return c_rgb(if dark { 0xA6C6E7 } else { 0x2C619A }).ink; }
    base
}

fn paint_token_runs(text: const u8[:], edges: const i64[:], positions: const f32[:], ln: kgpui::TextLine, styles: const u8[:],
                   scene: kgpui::Scene&, mask: kgpui::Rect, box: kgpui::Rect, size: f32, ink: kgpui::Color, dark: bool) {
    var i = ln.start;
    while i < ln.end {
        let start = i;
        let a = edges[i];
        let tone = styles[a];
        i++;
        while i<ln.end && styles[edges[i]]==tone { i++; }
        let b = edges[i];
        let x = positions[start];
        let width = (if i>=ln.end { ln.width } else { positions[i] })-x;
        if width <= 0 || x >= box.w { continue; }
        let bytes = text[a..b];
        if trim_slice(bytes).len > 0 {
            scene.label(mask,kgpui::Rect {box.x+x,box.y,width+3,box.h},token_color(tone,dark,ink),bytes,size,true);
        }
    }
}
