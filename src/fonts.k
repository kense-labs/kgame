namespace kwrok;
import kgpui;
import kgpui.desktop;
import os;
import kgpui.macos;
import ffi;
import std;

// Owns loaded TrueType/TTC font byte buffers for the lifetime of the desktop process
// so KGPUI's Metal glyph atlas shapes crisp San Francisco UI + Chinese CJK + Symbols + SF Mono.
// Grow-only arrays (`[>..]`) guarantee stable slice backing for `desktop::Fonts`.
root struct FontBook {
    families: u8[>..],
    ui_bytes: u8[>..],
    cjk_bytes: u8[>..],
    sym_bytes: u8[>..],
    uni_bytes: u8[>..],
    mono_bytes: u8[>..],
    ui_faces: kgpui::TrueTypeFace[>..],
    mono_faces: kgpui::TrueTypeFace[>..],
    loaded: bool,
    has_cjk: bool,
    revision: i64 = 1,
}

fn read_first_existing(paths: const u8[:][:], buf: u8[>..]&) -> bool {
    for p in paths {
        if file_exists(p) && read_file(p, buf) && buf.len > 0 {
            return true;
        }
    }
    false
}

// Resolve a system-managed collection without depending on the asset folder
// name or the order of regional faces inside the collection.
extern ptr fn kw_named_font(fp:u64, obj:u64, sel:u64, name:u64, size:f64) -> u64;

fn system_font_path(postscript:const u8[:]) -> u8[>..] {
    var path:u8[>..]=[];
    if !macos::load_appkit() { return path; }
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    let core=ffi::dlopen("/System/Library/Frameworks/CoreText.framework/CoreText");
    if core==0 { return path; }
    defer ffi::dlclose(core);
    let key=ffi::dlsym(core,"kCTFontURLAttribute");
    if key==0 { return path; }
    let font=kw_named_font(macos::system.msg,macos::cls("NSFont"),macos::selector("fontWithName:size:"),macos::string(postscript),14);
    let descriptor=macos::get(font,"fontDescriptor");
    let url=macos::call(descriptor,"objectForKey:",ffi::load_u64(key));
    if url!=0 { copy_cstr_ptr(macos::get(macos::get(url,"path"),"UTF8String"),path); }
    path
}

fn load_ui_font(book:FontBook&) -> bool {
    let paths=["/System/Library/Fonts/SFNS.ttf","/System/Library/Fonts/Helvetica.ttc","/System/Library/Fonts/Supplemental/Arial.ttf"];
    for i in paths.len {
        let start=book.ui_bytes.len;
        if !read_file(paths[i],book.ui_bytes) { continue; }
        let base,ok=kgpui::truetype(book.ui_bytes[start..]);
        if !ok { continue; }
        // Use the text optical size for the controls. The first face is also
        // the unweighted editor face, so keep it at regular weight.
        if base.axis_count()>0 {
            for weight in [400,420,500,550,600,700] {
                let face,valid=base.font_instance([kgpui::AxisSetting { "wght",weight },kgpui::AxisSetting { "opsz",17 }]);
                if !valid { break; }
                book.ui_faces.push(face);
            }
        }
        if book.ui_faces.len==0 {
            book.ui_faces.push(base);
            for j in 1..kgpui::font_count(book.ui_bytes[start..]) {
                let face,valid=kgpui::truetype(book.ui_bytes[start..],j);
                if valid && !face.italic && face.weight>=600 { book.ui_faces.push(face); break; }
            }
        }
        return true;
    }
    false
}

fn add_cjk_family(book:FontBook&, path:const u8[:], family:const u8[:]) -> bool {
    if path.len==0 || !file_exists(path) { return false; }
    let start=book.cjk_bytes.len;
    if !read_file(path,book.cjk_bytes) { return false; }
    var choices:kgpui::TrueTypeFace[>..]=[];
    var name:u8[>..<]=[];
    for i in kgpui::font_count(book.cjk_bytes[start..]) {
        let face,valid=kgpui::truetype(book.cjk_bytes[start..],i);
        if !valid || face.italic || !face.font_name(name) || !str_eq(name,family) || face.glyph_id(0x4e2d)==0 { continue; }
        choices.push(face);
    }
    if choices.len==0 { return false; }
    var previous:i64 = -1;
    for weight in [400,500,600] {
        let idx=kgpui::match_font(choices,family,weight);
        if idx<0 || idx==previous { continue; }
        book.ui_faces.push(choices[idx]);
        previous=idx;
    }
    previous>=0
}

fn load_system_fonts(book: FontBook&) {
    if book.loaded { return; }
    let ui_ok=load_ui_font(book);
    let cjk_start=book.ui_faces.len;
    let cjk_ok=add_cjk_family(book,system_font_path("PingFangSC-Regular"),"PingFang SC") ||
        add_cjk_family(book,"/System/Library/Fonts/Hiragino Sans GB.ttc","Hiragino Sans GB") ||
        add_cjk_family(book,"/System/Library/Fonts/STHeiti Medium.ttc","Heiti SC");

    // Universal symbol fallbacks (`⌘`, `⌥`, `↵`, `↗`, `✦`, `⌖`, technical & math symbols)
    var sym_ok = false;
    var sym_face = kgpui::TrueTypeFace { .. };
    if read_first_existing([
        "/System/Library/Fonts/Apple Symbols.ttf",
    ], book.sym_bytes) {
        let face, ok = kgpui::truetype(book.sym_bytes, 0);
        if ok {
            book.ui_faces.push(face);
            sym_face = face;
            sym_ok = true;
        }
    }
    var uni_ok = false;
    var uni_face = kgpui::TrueTypeFace { .. };
    if read_first_existing([
        "/System/Library/Fonts/Supplemental/Arial Unicode.ttf",
        "/Library/Fonts/Arial Unicode.ttf",
    ], book.uni_bytes) {
        let face, ok = kgpui::truetype(book.uni_bytes, 0);
        if ok {
            book.ui_faces.push(face);
            uni_face = face;
            uni_ok = true;
        }
    }

    // Decode names once. Every weighted label compares fallback families
    // during both measurement and paint.
    var family:u8[>..<]=[];
    for i in book.ui_faces.len {
        if !book.ui_faces[i].font_name(family) { continue; }
        let start=book.families.len;
        book.families.append(family);
        book.ui_faces[i].family_name=book.families[start..];
    }

    var mono_ok = false;
    if read_first_existing([
        "/System/Library/Fonts/SFNSMono.ttf",
        "/System/Library/Fonts/Menlo.ttc",
        "/System/Library/Fonts/Monaco.ttf",
        "/System/Library/Fonts/Courier.ttc",
    ], book.mono_bytes) {
        let face, ok = kgpui::truetype(book.mono_bytes, 0);
        if ok {
            mono_ok = true;
            if face.axis_count() > 0 {
                for weight in [400, 500, 600] {
                    let inst, valid = face.font_instance([kgpui::AxisSetting { "wght", weight }]);
                    if valid { book.mono_faces.push(inst); }
                }
            }
            if book.mono_faces.len == 0 {
                book.mono_faces.push(face);
                for j in 1..kgpui::font_count(book.mono_bytes) {
                    let extra, valid = kgpui::truetype(book.mono_bytes, j);
                    if valid && !extra.italic && extra.weight >= 600 { book.mono_faces.push(extra); break; }
                }
            }
        }
    }
    if !mono_ok && book.ui_faces.len > 0 { book.mono_faces.push(book.ui_faces[0]); }
    if cjk_ok { book.mono_faces.push(book.ui_faces[cjk_start]); }
    if sym_ok { book.mono_faces.push(sym_face); }
    if uni_ok { book.mono_faces.push(uni_face); }

    book.loaded = ui_ok || cjk_ok || mono_ok;
    book.has_cjk = cjk_ok;
    book.revision++;
}

fn ui_fonts(book: FontBook&, scale: i64 = 1) -> desktop::Fonts {
    desktop::Fonts {
        faces: book.ui_faces,
        monospace: book.mono_faces,
        revision: book.revision,
        scale: max(1, scale),
        default_size: FS_BODY,
    }
}
