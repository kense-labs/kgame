namespace windows;
import binary;

let CONFIGURE:     u8 = 34;
let DISPLAYS:      u8 = 35;
let POLL_GEOMETRY: u8 = 36;

fn write_geometry(g: kgpui::WindowGeometry, out: u8[>..]&) {
    put(out, g.display);
    put_rect(out, g.bounds);
    binary::write_f32le(out, g.pixels.x);
    binary::write_f32le(out, g.pixels.y);
    var flags: u8 = if g.minimized { 1 } else { 0 };
    if g.maximized { flags = flags | 2; }
    if g.fullscreen { flags = flags | 4; }
    out.push(flags);
}
fn read_geometry(c: Cursor&) -> kgpui::WindowGeometry {
    let display = c.number();
    let rect = c.read_rect();
    let x = c.scalar();
    let y = c.scalar();
    let flags = c.byte();
    let g = kgpui::WindowGeometry { display, rect, kgpui::Point { x, y }, (flags & 1) != 0, (flags & 2) != 0, (flags & 4) != 0 };
    if flags > 7 || !g.valid_geometry() { c.failed = true; }
    g
}
fn encode_displays(values: const kgpui::DisplayInfo[:], out: u8[>..]&) -> bool {
    if values.len == 0 || values.len > 256 { return false; }
    put(out, values.len);
    for d in values {
        if !d.valid_display() { return false; }
        put(out, d.id);
        put_rect(out, d.bounds);
        put_rect(out, d.usable);
        binary::write_f32le(out, d.content_scale);
        out.push(if d.primary { 1 } else { 0 });
    }
    true
}
fn decode_displays(data: const u8[:], out: kgpui::DisplayInfo[>..<]&) -> bool {
    var c = Cursor { bytes: data, .. };
    let count = c.number();
    if count < 1 || count > 256 || data.len != 4 + count * 41 { return false; }
    var draft: kgpui::DisplayInfo[>..<] = [];
    var found = false;
    for i in count {
        let id = c.number();
        let bounds = c.read_rect();
        let usable = c.read_rect();
        let scale = c.scalar();
        let primary = c.byte();
        let d = kgpui::DisplayInfo { id, bounds, usable, scale, primary == 1 };
        if c.failed || !d.valid_display() || primary > 1 || (found && d.primary) { return false; }
        for previous in draft { if previous.id == id { return false; } }
        found = found || d.primary;
        draft.push(d);
    }
    if !found || !c.done() { return false; }
    out.clear();
    out.append(draft);
    true
}
fn list_displays<G>(s: Surface&, app: kgpui::App<G>&, out: kgpui::DisplayInfo[>..<]&) -> bool {
    if s.process <= 0 || app.stopped || !kgpui::valid(app.entries, s.owner) { return false; }
    var data: u8[>..] = [];
    send_packet(s.fd, [DISPLAYS]) && receive(s.fd, data) && decode_displays(data, out)
}
fn write_window_request(r: kgpui::WindowRequest, out: u8[>..]&) -> bool {
    if !r.valid_request() { return false; }
    let op: u8 = match r.op {
        Resize => 0, Move => 1, Minimize => 2, Maximize => 3, Restore => 4,
        EnterFullscreen => 5, ExitFullscreen => 6, Raise => 7,
    };
    out.push(CONFIGURE);
    out.push(op);
    binary::write_i64le(out, r.x);
    binary::write_i64le(out, r.y);
    true
}
fn read_window_request(data: const u8[:]) -> kgpui::WindowRequest {
    let ops = [kgpui::WindowOp.Resize, kgpui::WindowOp.Move, kgpui::WindowOp.Minimize,
        kgpui::WindowOp.Maximize, kgpui::WindowOp.Restore, kgpui::WindowOp.EnterFullscreen,
        kgpui::WindowOp.ExitFullscreen, kgpui::WindowOp.Raise];
    if data.len != 18 || data[0] != CONFIGURE || data[1] >= ops.len {
        return kgpui::WindowRequest { op: kgpui::WindowOp.Resize, .. };
    }
    var c = Cursor { bytes: data, pos: 2, .. };
    let x = c.long();
    let y = c.long();
    kgpui::WindowRequest { ops[data[1]], x, y }
}
fn request_window<G>(s: Surface&, app: kgpui::App<G>&, r: kgpui::WindowRequest) -> bool {
    if s.process <= 0 || app.stopped || !kgpui::valid(app.entries, s.owner) { return false; }
    var data: u8[>..] = [];
    if !write_window_request(r, data) || !s.acknowledge(data) { return false; }
    app.request_frame(s.owner)
}
