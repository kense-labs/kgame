namespace browser;
import base64;
import std;

// Each record occupies one line. Encode arbitrary UTF-8 fields separately.
fn encode(text: const u8[:]) -> u8[>..] {
    var data: u8[>..] = [];
    base64::encode(data, text);
    data
}

fn present(scene: kgpui::Scene&) {
    for button in scene.buttons {
        print("button ", button.id, " ", if button.focusable { 1 } else { 0 }, " ", if button.enabled { 1 } else { 0 }, " ",
            if button.busy { 1 } else { 0 }, " ", button.checked, " ", encode(scene.bytes[button.start..button.start + button.length]));
    }
    for cmd in scene.commands {
        let c = cmd.clip;
        let r = cmd.rect;
        let ink = cmd.ink;
        let alpha: u8[>..] = if cmd.opacity == 1 { "" } else { str("opacity ", cmd.opacity, " ") };
        let prefix = str(alpha, c.x, " ", c.y, " ", c.w, " ", c.h, " ", r.x, " ", r.y, " ", r.w, " ", r.h, " ", ink.r, " ", ink.g, " ", ink.b, " ");
        match cmd.paint {
            Fill f => print(prefix, "fill ", f.radius),
            Stroke s => print(prefix, "stroke ", s.radius, " ", s.width),
            Ellipse => print(prefix, "ellipse"),
            Line l => print(prefix, "line ", l.width),
            Gradient g => print(prefix, "gradient ", g.end.r, " ", g.end.g, " ", g.end.b, " ", if g.vertical { 1 } else { 0 }),
            Path p => {
                var line = str(prefix, "path ", p.width, " ", p.period);
                for q in scene.points[p.start..p.start + p.length] {
                    line.append(str(" ", q.x, " ", q.y));
                }
                print(line);
            },
            Asset a => print(prefix, "asset ", a.key, " ", a.version),
            Image im => {
                let pixels = scene.bytes[im.start..im.start + im.width * im.height * 4];
                print(prefix, "image ", im.key, " ", im.version, " ", im.width, " ", im.height, " ", encode(pixels));
            },
            Text t => {
                let text = scene.bytes[t.start..t.start + t.length];
                if t.weight > 0 {
                    print(prefix, "text ", encode(text), " ", t.size, " ", if t.left { 1 } else if t.right { 2 } else { 0 }, " ", if t.ellipsis { 1 } else { 0 }, " ", if t.rtl { 1 } else { 0 }, " ", t.weight);
                } else { print(prefix, "text ", encode(text), " ", t.size, " ", if t.left { 1 } else if t.right { 2 } else { 0 }, if t.rtl { if t.ellipsis { " 1 1" } else { " 0 1" } } else if t.ellipsis { " 1" } else { "" }); }
            },
        }
    }
}
