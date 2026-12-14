namespace macos_windows;
import gfx;

fn handle_files(host: macos::FileDropHost&, kind: u8, batch: windows::InputBatch&) -> bool {
    if kind == windows::INSTALL_FILES {
        let size = gfx::screen_size();
        var targets: kgpui::Target[>..<] = [];
        return windows::decode_zones(batch.file_packet, targets) && host.install(kgpui::Rect { 0, 0, size.x, size.y }, targets);
    }
    if kind == windows::REMOVE_FILES { host.close(); return true; }
    if kind == windows::START_FILES {
        var paths = kgpui::ClipboardItem { .. };
        var c = windows::Cursor { bytes: batch.file_packet, .. };
        let local = c.byte();
        return local <= 1 && c.read_files(paths) && c.done() && host.start_external_drag(paths, local == 1);
    }
    if kind != windows::POLL_FILES { return false; }
    var events = kgpui::FileDrops { .. };
    let count = host.drain(events);
    windows::write_drops(events, batch.file_packet)
}

// A native menu belongs to the application in the child process. Only
// one-based item indices leave that process, never Objective-C handles.
fn serve(fonts: desktop::Fonts = desktop::Fonts { faces: [], .. }) -> bool {
    if !windows::is_child() { return false; }
    var files = macos::FileDropHost { .. };
    var accessibility = macos::AccessibilityHost { .. };
    var menus = macos::MenuHost { .. };
    var input = macos_ime::Input { .. };
    windows::run_child(fonts) { kind, bar, index, commands, batch =>
        if kind == windows::CONFIGURE { macos::request_window(batch.request) }
        else if kind == windows::DISPLAYS { macos::list_displays(batch.displays) }
        else if kind == windows::POLL_GEOMETRY {
            batch.geometry = macos::window_geometry();
            batch.geometry.valid_geometry()
        }
        else if kind >= windows::INSTALL_FILES && kind <= windows::POLL_FILES { handle_files(files, kind, batch) }
        else if kind == windows::PUBLISH_AX {
            let size = gfx::screen_size();
            var draft = kgpui::Semantics { .. };
            windows::decode_accessibility(batch.ax_packet, batch.ax_version + 1, draft) &&
                accessibility.install(draft, kgpui::Rect { 0, 0, size.x, size.y })
        } else if kind == windows::REMOVE_AX {
            accessibility.close();
            true
        } else if kind == windows::POLL_AX {
            accessibility.take_requests(batch.ax_events, batch.ax_bytes);
            true
        } else if kind == windows::PERFORM_AX {
            var c = windows::Cursor { bytes: batch.ax_packet, .. };
            var text: u8[>..<] = [];
            let event = c.read_request(batch.ax_version, text);
            c.done() && accessibility.perform_accessible(event, text)
        } else if kind == windows::INPUT {
            if index == 1 { input.open_window_input() }
            else { input.close(); true }
        } else if kind == windows::POLL_INPUT {
            if !batch.offscreen { batch.observe_visibility(macos::window_visibility()); }
            if input.window == 0 { batch.capture_plain() }
            else {
                let synced = input.collect(gfx::events());
                batch.capture_marks(input.events, input.marks, input.bytes, synced)
            }
        } else if kind == windows::INPUT_AREA {
            let size = gfx::screen_size();
            input.position_area(kgpui::Rect { 0, 0, size.x, size.y }, batch.caret)
        } else if kind == windows::INJECT_MARK {
            input.queue_mark(batch.synthetic, batch.cursor, batch.length)
        } else if kind == windows::INSTALL_MENU { menus.install(bar) }
        else if kind == windows::REMOVE_MENU { menus.close(); true }
        else if kind == windows::PERFORM_MENU { menus.perform(index) }
        else {
            let count = menus.drain(commands);
            menus.take_will_open()
        }
    }
    true
}
