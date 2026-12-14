namespace kgpui;

enum ClipboardAction { Copy, Cut, Paste }
// The port exchanges owned bytes synchronously. Only an acknowledged write
// permits a destructive edit. A failed read must preserve the selection.
fn clipboard_action<F>(editor: Editor&, action: ClipboardAction, single_line: bool) -> bool {
    if editor.composing { return false; }
    var text: u8[>..] = [];
    match action {
        Paste => { return F(false, text) && editor.paste_text(text, single_line); },
        _ => {
            if !editor.copy_selection(text) || !F(true, text) { return false; }
            match action { Cut => { return editor.erase(true); }, _ => { return true; } }
        },
    }
}

fn clipboard_image(item: ClipboardItem&, index: i64, image: RenderImage&, options: ImageOptions = ImageOptions { .. }) -> bool {
    if index < 0 || index >= item.entries.len || !item.valid_item() { return false; }
    let entry = item.entries[index];
    let data = item.bytes[entry.start..entry.end];
    match entry.kind {
        Png => image.decode_render_png(data),
        Jpeg => image.decode_render_jpeg(data),
        Webp => image.decode_render_webp(data),
        Gif => image.decode_render_gif(data),
        Bmp => image.decode_render_bmp(data),
        Tiff => image.decode_render_tiff(data),
        Pnm => image.decode_render_pnm(data),

        Ico => image.decode_render_ico(data, options.icon_size),
        Svg => options.svg_width > 0 && options.svg_height > 0 && image.decode_resource(data, options),
        _ => false,
    }
}
