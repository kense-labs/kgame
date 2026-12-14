namespace kgpui;
import dictionary;
import std;

enum ImageSource { Embedded, File, Uri, Memory }
enum ImageState { Missing, Pending, Ready, Failed }
enum ImageError { None, NotFound, Read, Decode, Limit, Cancelled }
struct ImageOptions {
    source:    ImageSource = ImageSource.Embedded, version: i64,
    icon_size: i64, svg_width: i64, svg_height: i64, ink: Color,
}
struct ImageTicket { slot: i64, serial: i64 }
struct ImageRequest { ticket: ImageTicket, start: bool }
struct ImageListener { ticket: ImageTicket, owner: Entity<Window> }
struct ImageLoad {
    serial: i64, hash: i64, next: i64, name: i64, length: i64, options: ImageOptions,
    state:  ImageState = ImageState.Missing, error: ImageError = ImageError.None,
    info:   ImageInfo, frame: i64, count: i64, pixel: i64, size: i64,
}
// One cache per app. Names and decoded frames are owned here. Neither
// workers nor callers retain offsets into these compactable arrays.
root struct ImageCache {
    max_bytes: i64 = 268435456, max_entries: i64 = 4096,
    serial:    i64, buckets: dictionary<i64, i64>, entries: ImageLoad[>..<], free: i64[>..<],
    names:     u8[>..<], frames: ImageFrame[>..<], pixels: u8[>..<], listeners: ImageListener[>..<],
}
fn image_state(cache: ImageCache&, ticket: ImageTicket) -> ImageState {
    if ticket.serial <= 0 || ticket.slot < 0 || ticket.slot >= cache.entries.len || cache.entries[ticket.slot].serial != ticket.serial { return ImageState.Missing; }
    cache.entries[ticket.slot].state
}
fn image_error(cache: ImageCache&, ticket: ImageTicket) -> ImageError {
    if cache.image_state(ticket) != ImageState.Failed { return ImageError.None; }
    cache.entries[ticket.slot].error
}
fn image_usage(cache: ImageCache&) -> i64 {
    cache.names.len + cache.pixels.len + 16 * cache.frames.len
}
fn image_bucket(cache: ImageCache&, hash: i64) -> i64 {
    let head = cache.buckets.get(hash);
    if head { return head; }
    0
}
fn find_image(cache: ImageCache&, name: const u8[:], options: ImageOptions = ImageOptions { .. }) -> ImageTicket {
    var link = cache.image_bucket(image_revision(name));
    while link != 0 {
        let e = cache.entries[link - 1];
        if e.options == options && cache.names[e.name..e.name + e.length] == name { return ImageTicket { link - 1, e.serial }; }
        link = e.next;
    }
    ImageTicket { .. }
}
fn fetch_image(cache: ImageCache&, name: const u8[:], options: ImageOptions = ImageOptions { .. }) -> ImageRequest {
    if name.len == 0 || name.len > 65536 || options.icon_size < 0 || options.icon_size > 4096 ||
        options.svg_width < 0 || options.svg_width > 4096 || options.svg_height < 0 || options.svg_height > 4096 ||
        (options.icon_size > 0 && options.svg_width > 0) || (options.svg_width == 0) != (options.svg_height == 0) { return ImageRequest { .. }; }
    let hit = cache.find_image(name, options);
    if hit.serial != 0 { return ImageRequest { hit, false }; }
    if cache.entries.len - cache.free.len >= cache.max_entries || cache.image_usage() + name.len > cache.max_bytes { return ImageRequest { .. }; }
    let hash = image_revision(name);
    var slot = cache.entries.len;
    if cache.free.len != 0 { slot = cache.free.pop(); } else { cache.entries.push(ImageLoad { .. }); }
    cache.serial++;
    let head = cache.image_bucket(hash);
    cache.entries[slot] = ImageLoad { cache.serial, hash, head, cache.names.len, name.len, options, ImageState.Pending, .. };
    cache.names.append(name);
    let inserted = cache.buckets.insert(hash, slot + 1);
    ImageRequest { ImageTicket { slot, cache.serial }, true }
}
fn use_image<G>(app: App<G>&, cache: ImageCache&, owner: Entity<Window>, name: const u8[:], options: ImageOptions = ImageOptions { .. }) -> ImageRequest {
    if !valid(app.entries, owner) { return ImageRequest { .. }; }
    let request = cache.fetch_image(name, options);
    if cache.image_state(request.ticket) == ImageState.Pending {
        let watch = ImageListener { request.ticket, owner };
        for existing in cache.listeners { if existing == watch { return request; } }
        cache.listeners.push(watch);
    }
    request
}
fn unwatch_image(cache: ImageCache&, ticket: ImageTicket, owner: Entity<Window>) -> bool {
    for i in cache.listeners.len {
        if cache.listeners[i] == (ImageListener { ticket, owner }) {
            let last = cache.listeners.pop();
            if i < cache.listeners.len { cache.listeners[i] = last; }
            return true;
        }
    }
    false
}
fn notify_image<G>(app: App<G>&, cache: ImageCache&, ticket: ImageTicket) {
    var keep = 0;
    for i in cache.listeners.len {
        let watch = cache.listeners[i];
        if watch.ticket == ticket {
            let updated = app.request_frame(watch.owner);
        } else if valid(app.entries, watch.owner) {
            cache.listeners[keep] = watch;
            keep++;
        }
    }
    cache.listeners.resize(keep, ImageListener { .. });
}
fn fail_image<G>(app: App<G>&, cache: ImageCache&, ticket: ImageTicket, error: ImageError) -> bool {
    if error == ImageError.None || cache.image_state(ticket) != ImageState.Pending { return false; }
    cache.entries[ticket.slot].state = ImageState.Failed;
    cache.entries[ticket.slot].error = error;
    app.notify_image(cache, ticket);
    true
}
fn finish_image<G>(app: App<G>&, cache: ImageCache&, ticket: ImageTicket, info: ImageInfo, frames: const ImageFrame[:], pixels: const u8[:]) -> bool {
    if app.stopped || cache.image_state(ticket) != ImageState.Pending { return false; }
    if info.width <= 0 || info.width > 4096 || info.height <= 0 || info.height > 4096 || info.plays < 0 || info.revision < 0 || info.revision >= 4503599627370496 ||
        frames.len == 0 || frames.len > 4096 || info.width * info.height * 4 * frames.len != pixels.len {
        return app.fail_image(cache, ticket, ImageError.Decode);
    }
    var end = 0;
    for f in frames {
        if f.end_us < 0 || f.end_us > 9000000000000000000 || (frames.len > 1 && f.end_us <= end) || f.revision < 0 || f.revision >= 4503599627370496 {
            return app.fail_image(cache, ticket, ImageError.Decode);
        }
        end = f.end_us;
    }
    if cache.image_usage() + pixels.len + 16 * frames.len > cache.max_bytes { return app.fail_image(cache, ticket, ImageError.Limit); }
    var e = cache.entries[ticket.slot];
    e.info = info;
    e.frame = cache.frames.len;
    e.count = frames.len;
    e.pixel = cache.pixels.len;
    e.size = pixels.len;
    cache.frames.append(frames);
    cache.pixels.append(pixels);
    e.state = ImageState.Ready;
    cache.entries[ticket.slot] = e;
    app.notify_image(cache, ticket);
    true
}
fn decode_resource(image: RenderImage&, data: const u8[:], options: ImageOptions) -> bool {
    if data.len == 0 || data.len > 67108864 { return false; }
    if options.svg_width != 0 {
        var xml: u8[>..] = [];
        xml.append(data);
        var rgba: u8[>..<] = [];
        return raster_svg(rgba, xml, options.svg_width, options.svg_height, options.ink) && image.set_rgba(options.svg_width, options.svg_height, rgba);
    }
    if options.icon_size > 0 { return image.decode_render_ico(data, options.icon_size); }
    image.decode_image(data)
}
fn complete_image<G>(app: App<G>&, cache: ImageCache&, ticket: ImageTicket, data: const u8[:]) -> bool {
    if app.stopped || cache.image_state(ticket) != ImageState.Pending { return false; }
    var image = RenderImage { .. };
    if !image.decode_resource(data, cache.entries[ticket.slot].options) { return app.fail_image(cache, ticket, ImageError.Decode); }
    app.finish_image(cache, ticket, image.image_info(), image.frames, image.pixels)
}
fn with_image<F>(cache: ImageCache&, ticket: ImageTicket) -> bool {
    if cache.image_state(ticket) != ImageState.Ready { return false; }
    let e = cache.entries[ticket.slot];
    let frames: const ImageFrame[:] = cache.frames[e.frame..e.frame + e.count];
    let pixels: const u8[:]         = cache.pixels[e.pixel..e.pixel + e.size];
    F(e.info, frames, pixels);
    true
}
fn remove_image<G>(app: App<G>&, cache: ImageCache&, ticket: ImageTicket) -> bool {
    if cache.image_state(ticket) == ImageState.Missing { return false; }
    let e = cache.entries[ticket.slot];
    app.notify_image(cache, ticket);
    if cache.image_bucket(e.hash) == ticket.slot + 1 {
        if e.next == 0 { let removed = cache.buckets.remove(e.hash); assert(removed); }
        else { let changed = cache.buckets.insert(e.hash, e.next); }
    }
    cache.names[e.name..cache.names.len - e.length].move_from(cache.names[e.name + e.length..]);
    cache.names.resize(cache.names.len - e.length, 0);
    if e.count > 0 {
        cache.frames[e.frame..cache.frames.len - e.count].move_from(cache.frames[e.frame + e.count..]);
        cache.frames.resize(cache.frames.len - e.count, ImageFrame { .. });
        cache.pixels[e.pixel..cache.pixels.len - e.size].move_from(cache.pixels[e.pixel + e.size..]);
        cache.pixels.resize(cache.pixels.len - e.size, 0);
    }
    for i in cache.entries.len {
        var other = cache.entries[i];
        if other.serial == 0 { continue; }
        if other.next == ticket.slot + 1 { other.next = e.next; }
        if other.name > e.name { other.name -= e.length; }
        if other.frame > e.frame { other.frame -= e.count; other.pixel -= e.size; }
        cache.entries[i] = other;
    }
    cache.entries[ticket.slot] = ImageLoad { .. };
    cache.free.push(ticket.slot);
    true
}
fn clear_images<G>(app: App<G>&, cache: ImageCache&) {
    for watch in cache.listeners { let updated = app.request_frame(watch.owner); }
    cache.listeners.clear();
    cache.entries.clear();
    cache.buckets.clear();
    cache.free.clear();
    cache.names.clear();
    cache.frames.clear();
    cache.pixels.clear();
}
