import kgpui from "./vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "./vendor/ui";
import std;
import os;
import kgame;

fn main() {
    let argv = args();
    var init_w: i64 = 1440;
    var init_h: i64 = 900;
    var init_preset: u8[>..] = [];

    if argv.len >= 2 {
        let flag = argv[1];
        if kgame::str_eq(flag, "--cli") {
            let code = kgame::run_cli(2);
            if code != 0 { exit(code); }
            return;
        }
        if kgame::str_eq(flag, "--smoke") {
            let code = kgame::run_headless_smoke();
            if code != 0 { abort("smoke verification failed"); }
            return;
        }
        if kgame::str_eq(flag, "--screenshot") && argv.len >= 4 {
            let sw = if argv.len >= 6 { kgame::parse_i64_prefix(argv[4]) } else { 1440 };
            let sh = if argv.len >= 6 { kgame::parse_i64_prefix(argv[5]) } else { 900 };
            let code = kgame::run_headless_screenshot(argv[2], argv[3], if sw > 0 { sw } else { 1440 }, if sh > 0 { sh } else { 900 });
            if code != 0 { abort("screenshot failed"); }
            return;
        }
        if kgame::str_eq(flag, "--version") || kgame::str_eq(flag, "-v") {
            // Shipped 0.4.x installers compare the exact --version prefix.
            let product = if kgame::str_eq(flag, "--version") { "Kgame" } else { "kgame" };
            kgame::out_line(str(product, " 0.4.4 (Pure K Kar Engine + KGPUI v1.0.0 Native Metal)"));
            return;
        }
    }

    var i: i64 = 1;
    while i < argv.len {
        if kgame::str_eq(argv[i], "--size") && i + 2 < argv.len {
            let w = kgame::parse_i64_prefix(argv[i + 1]);
            let h = kgame::parse_i64_prefix(argv[i + 2]);
            if w >= 640 && h >= 480 { init_w = w; init_h = h; }
            i += 3;
        } else if kgame::str_eq(argv[i], "--preset") && i + 1 < argv.len {
            init_preset.clear();
            init_preset.append(argv[i + 1]);
            i += 2;
        } else {
            i++;
        }
    }

    let code = kgame::run_desktop_app(init_w, init_h, init_preset);
    if code != 0 { abort("kgame desktop exited with error"); }
}
