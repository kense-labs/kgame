namespace background;
import channel;
import os;
import std;

struct ImageJob { ticket: kgpui::ImageTicket, options: kgpui::ImageOptions, bytes: channel::ByteChannel }
struct ImageReply { ticket: kgpui::ImageTicket, info: kgpui::ImageInfo, error: kgpui::ImageError = kgpui::ImageError.None }
struct ImagePorts { jobs: channel::Channel<ImageJob>, done: channel::Channel<ImageReply> }
root struct ImageLoader { ports: ImagePorts, threads: i64[>..<], pending: ImageJob[>..<], capacity: i64 }

fn read_image(path: const u8[:], out: u8[>..]&) -> kgpui::ImageError {
    var error = kgpui::ImageError.None;
    let opened = with_read_file(path) { read =>
        loop {
            let n = read(out, 65536);
            if n < 0 { error = kgpui::ImageError.Read; break; }
            if n == 0 { break; }
            if out.len > 67108864 { error = kgpui::ImageError.Limit; break; }
        }
    };
    if !opened { return kgpui::ImageError.NotFound; }
    error
}
fn process_image(job: ImageJob) -> ImageReply {
    var data: u8[>..] = [];
    if channel::try_recv(job.bytes, data) != 1 { return ImageReply { ticket: job.ticket, error: kgpui::ImageError.Read, .. }; }
    var image = kgpui::RenderImage { .. };
    var decoded = false;
    if job.options.source == kgpui::ImageSource.File {
        var file: u8[>..] = [];
        let error = read_image(data, file);
        if error != kgpui::ImageError.None { return ImageReply { ticket: job.ticket, error: error, .. }; }
        decoded = image.decode_resource(file, job.options);
    } else { decoded = image.decode_resource(data, job.options); }
    if !decoded { return ImageReply { ticket: job.ticket, error: kgpui::ImageError.Decode, .. }; }
    if channel::try_send(job.bytes, to_bytes(image.frames)) != 1 || channel::try_send(job.bytes, image.pixels) != 1 { return ImageReply { ticket: job.ticket, error: kgpui::ImageError.Limit, .. }; }
    ImageReply { job.ticket, image.image_info(), .. }
}
thread_fn image_worker(ports: ImagePorts) {
    loop {
        let job, ok = channel::recv_async(ports.jobs).join();
        if !ok || channel::is_closed(ports.jobs) { break; }
        let reply = process_image(job);
        // One reserved reply slot for each outstanding job.
        let sent = channel::try_send(ports.done, reply); assert(sent == 1);
    }
}
fn join_images(loader: ImageLoader&) {
    channel::close(loader.ports.jobs);
    for id in loader.threads { let joined = thread_wait(id); assert(joined); }
    loader.threads.clear();
    channel::release(loader.ports.jobs);
    channel::release(loader.ports.done);
    loader.capacity = 0;
}
fn start_images(loader: ImageLoader&, workers: i64 = 2, capacity: i64 = 4) -> bool {
    if loader.capacity != 0 || workers < 1 || workers > capacity || capacity > 16 { return false; }
    loader.ports = ImagePorts { channel::open<ImageJob>(capacity), channel::open<ImageReply>(capacity) };
    if loader.ports.jobs.id == 0 || loader.ports.done.id == 0 { loader.join_images(); return false; }
    for i in workers {
        let id = thread_spawn(image_worker, loader.ports);
        if id < 0 { loader.join_images(); return false; }
        loader.threads.push(id);
    }
    loader.capacity = capacity;
    true
}
fn submit_image(loader: ImageLoader&, cache: kgpui::ImageCache&, ticket: kgpui::ImageTicket, data: const u8[:]) -> bool {
    if loader.pending.len >= loader.capacity || data.len > 67108864 || cache.image_state(ticket) != kgpui::ImageState.Pending { return false; }
    for j in loader.pending { if j.ticket == ticket { return false; } }
    let e = cache.entries[ticket.slot];
    let bytes = channel::open_bytes(2, 134217728);
    if bytes.id == 0 { return false; }
    let job = ImageJob { ticket, e.options, bytes };
    let sent = if e.options.source == kgpui::ImageSource.File { channel::try_send(bytes, cache.names[e.name..e.name + e.length]) } else { channel::try_send(bytes, data) };
    if sent != 1 || channel::try_send(loader.ports.jobs, job) != 1 { channel::release(bytes); return false; }
    loader.pending.push(job);
    true
}
fn apply_image<G>(app: kgpui::App<G>&, cache: kgpui::ImageCache&, reply: ImageReply, bytes: channel::ByteChannel) -> bool {
    if cache.image_state(reply.ticket) != kgpui::ImageState.Pending { return false; }
    if reply.error != kgpui::ImageError.None { return app.fail_image(cache, reply.ticket, reply.error); }
    var raw:    u8[>..] = [];
    var pixels: u8[>..] = [];
    if channel::try_recv(bytes, raw) != 1 || channel::try_recv(bytes, pixels) != 1 { return app.fail_image(cache, reply.ticket, kgpui::ImageError.Read); }
    let frames, ok = from_bytes<kgpui::ImageFrame[>..<]>(raw);
    if !ok { return app.fail_image(cache, reply.ticket, kgpui::ImageError.Read); }
    app.finish_image(cache, reply.ticket, reply.info, frames, pixels)
}
fn drain_images<G>(loader: ImageLoader&, app: kgpui::App<G>&, cache: kgpui::ImageCache&, budget: i64) -> i64 {
    var received = 0;
    while received < budget && loader.pending.len > 0 {
        let reply, status = channel::try_recv(loader.ports.done);
        if status != 1 { break; }
        for i in loader.pending.len {
            let job = loader.pending[i];
            if job.ticket != reply.ticket { continue; }
            let applied = app.apply_image(cache, reply, job.bytes);
            channel::release(job.bytes);
            let last = loader.pending.pop();
            if i < loader.pending.len { loader.pending[i] = last; }
            break;
        }
        received++;
    }
    received
}
fn stop_images<G>(loader: ImageLoader&, app: kgpui::App<G>&, cache: kgpui::ImageCache&) {
    if loader.capacity == 0 { return; }
    loader.join_images();
    for job in loader.pending {
        channel::release(job.bytes);
        let failed = app.fail_image(cache, job.ticket, kgpui::ImageError.Cancelled);
    }
    loader.pending.clear();
}
