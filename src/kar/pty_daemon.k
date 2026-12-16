namespace kgame;
import os;
import net;
import json;
import std;
import ffi;
import kgpui;

// Pure-K Persistent PTY Scrollback Store & Detachable Background PTY Session Daemon:
// 1. Saves and restores per-shell scrollback snapshots under `~/.kwrok/pty-sessions/<key>.log`
//    so terminal output survives normal kgame restarts (closing Orca's persistent scrollback gap).
// 2. Runs a lightweight pure-K local TCP PTY host daemon (`kgame --cli pty daemon <id> <cwd>`)
//    that keeps a real `forkpty` shell alive independently of the GUI window and supports
//    attaching, replaying buffered output, sending input, resizing, and detaching cleanly!

fn pty_sessions_dir() -> u8[>..] {
    let dir = str(config_dir_path(), "/pty-sessions");
    let _ = make_dir(config_dir_path());
    let _ = make_dir(dir);
    dir
}

fn pty_safe_session_name(raw: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    if raw.len == 0 || raw.len > 96 { return false; }
    for c in raw {
        let ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
                 (c >= '0' && c <= '9') || c == '-' || c == '_';
        if !ok { return false; }
        out.push(c);
    }
    true
}

// Persist a LivePty's scrollback history + active line to `~/.kwrok/pty-sessions/tab-<key>.log`.
fn pty_save_scrollback(pty: LivePty&, tag: const u8[:]) -> bool {
    var safe: u8[>..] = [];
    if !pty_safe_session_name(tag, safe) { return false; }
    let dir = pty_sessions_dir();
    let path = str(dir, "/", safe, ".log");
    var buf: u8[>..] = [];
    let keep = min(pty.count, 512);
    let start_idx = pty.count - keep;
    for i in start_idx..pty.count {
        let row = pty_row(pty, i);
        if row.text.len > 0 { buf.append(row.text); }
        buf.push('\n');
    }
    if pty.used > 0 && pty.cur_line.len >= pty.used {
        buf.append(pty.cur_line[..pty.used]);
    }
    write_file_atomic(path, buf) && chmod(path, 384)
}

// Restore previously saved scrollback lines into a LivePty before or after spawning zsh.
fn pty_restore_scrollback(pty: LivePty&, tag: const u8[:]) -> bool {
    var safe: u8[>..] = [];
    if !pty_safe_session_name(tag, safe) { return false; }
    let path = str(pty_sessions_dir(), "/", safe, ".log");
    if stat_kind(path, false) != 1 || stat_size(path, false) > 2097152 { return false; }
    var raw: u8[>..] = [];
    if !read_file(path, raw) || raw.len == 0 { return false; }
    pty_feed_bytes(pty, raw);
    true
}

// --- Detachable Background PTY Session Host Daemon ---
// Protocol over loopback TCP (one-line JSON commands, authenticated by per-session token in `.meta`):
//   {"token":"...","op":"attach"}              -> returns {"ok":true,"alive":bool,"pid":N,"cwd":"...","replay":"..."}
//   {"token":"...","op":"send","data":"..."}   -> writes raw bytes into live PTY master fd
//   {"token":"...","op":"resize","rows":R,"cols":C}
//   {"token":"...","op":"kill"}                -> cleanly terminates shell and daemon

fn pty_daemon_meta_path(session_id: const u8[:]) -> u8[>..] {
    str(pty_sessions_dir(), "/", session_id, ".meta.json")
}

fn pty_daemon_serve(session_id: const u8[:], cwd_path: const u8[:], max_idle_ms: i64 = 0) -> i32 {
    var safe: u8[>..] = [];
    if !pty_safe_session_name(session_id, safe) { return 1; }
    let dir = if cwd_path.len > 0 && is_dir(cwd_path) { str(cwd_path) } else { str(".") };

    var pty = LivePty { .. };
    if !pty_spawn_zsh(pty, dir, 28, 100) { return 1; }
    defer pty_release(pty);

    let listener = net::listen_tcp("127.0.0.1", 0);
    if listener <= 0 { return 1; }
    defer net::close(listener);
    let port = net::local_port(listener);
    if port <= 0 { return 1; }

    var token: u8[>..] = [];
    companion_generate_token(token);

    let meta_path = pty_daemon_meta_path(safe);
    var meta: u8[>..] = [];
    meta.append("{\"id\":"); json::format_string(meta, safe);
    meta.append(",\"port\":"); format(meta, port);
    meta.append(",\"pid\":"); format(meta, getpid());
    meta.append(",\"child_pid\":"); format(meta, pty.child_pid);
    meta.append(",\"cwd\":"); json::format_string(meta, dir);
    meta.append(",\"token\":"); json::format_string(meta, token);
    meta.append("}\n");
    if !write_file_atomic(meta_path, meta) || !chmod(meta_path, 384) { return 1; }
    defer { let _ = delete_file(meta_path); }

    var replay: u8[>..] = [];
    let start_ns = clock_ns();
    var last_activity_ns = start_ns;
    var stop = false;

    while !stop {
        // 1. Drain live PTY output into bounded 64 KiB replay ring + LivePty state
        if pty.running {
            pty_flush(pty);
            var buf: u8[4096] = [0; 4096];
            let n = pty_read(pty.master_fd, ffi::slice_ptr(buf), 4096);
            if n > 0 {
                pty_feed_bytes(pty, buf[..n]);
                replay.append(buf[..n]);
                if replay.len > 65536 {
                    let drop = replay.len - 65536;
                    var trimmed: u8[>..] = [];
                    trimmed.append(replay[drop..]);
                    replay.clear();
                    replay.append(trimmed);
                }
                last_activity_ns = clock_ns();
            } else {
                var st: i32 = 0;
                if pty.child_pid > 0 && pty_waitpid(pty.child_pid, st, 1) == pty.child_pid {
                    pty.child_pid = -1;
                    pty_close_live(pty);
                    let _ = pty_save_scrollback(pty, safe);
                }
            }
        }

        // 2. Accept control client (short 20ms timeout)
        let client = net::accept(listener, 20);
        if client > 0 {
            last_activity_ns = clock_ns();
            var req: u8[>..] = [];
            let _ = net::poll_read(client, 300);
            let _ = net::read_some(client, req, 16384);
            var nodes: json::Node[>..] = [];
            var decoded: u8[>..] = [];
            let root, err = json::parse(trim_slice(req), nodes, decoded);
            var resp: u8[>..] = [];
            if err.len > 0 || !companion_const_time_eq(kar_json_field(root, "token"), token) {
                resp.append("{\"ok\":false,\"error\":\"unauthorized\"}\n");
            } else {
                let op = kar_json_field(root, "op");
                if str_eq(op, "attach") || str_eq(op, "read") {
                    resp.append("{\"ok\":true,\"alive\":"); json::format_bool(resp, pty.running);
                    resp.append(",\"pid\":"); format(resp, pty.child_pid);
                    resp.append(",\"cwd\":"); json::format_string(resp, pty.cwd_bytes);
                    resp.append(",\"replay\":"); json::format_string(resp, replay);
                    resp.append("}\n");
                } else if str_eq(op, "send") {
                    let data = kar_json_field(root, "data");
                    let sent = pty_send_bytes(pty, data);
                    resp.append("{\"ok\":"); json::format_bool(resp, sent); resp.append("}\n");
                } else if str_eq(op, "resize") {
                    let r, okr = json::as_i64(json::member(root, "rows"));
                    let c, okc = json::as_i64(json::member(root, "cols"));
                    if okr && okc && pty.running {
                        let _ = pty_set_winsize(pty.master_fd, r as! i32, c as! i32);
                    }
                    resp.append("{\"ok\":true}\n");
                } else if str_eq(op, "kill") {
                    let _ = pty_save_scrollback(pty, safe);
                    stop = true;
                    resp.append("{\"ok\":true,\"stopped\":true}\n");
                } else {
                    resp.append("{\"ok\":false,\"error\":\"unknown op\"}\n");
                }
            }
            let _ = net::write_all(client, resp);
            net::close(client);
        }

        if max_idle_ms > 0 && (clock_ns() - last_activity_ns) > max_idle_ms * 1000000 {
            let _ = pty_save_scrollback(pty, safe);
            break;
        }
        if !pty.running && (clock_ns() - last_activity_ns) > 5000000000 {
            break;
        }
    }
    0
}

fn pty_daemon_request(session_id: const u8[:], op: const u8[:], data: const u8[:],
                      out_resp: u8[>..]&) -> bool {
    out_resp.clear();
    var safe: u8[>..] = [];
    if !pty_safe_session_name(session_id, safe) { return false; }
    let meta_path = pty_daemon_meta_path(safe);
    var raw: u8[>..] = [];
    if stat_kind(meta_path, false) != 1 || !read_file(meta_path, raw) { return false; }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(raw, nodes, decoded);
    if err.len > 0 { return false; }
    let port, okp = json::as_i64(json::member(root, "port"));
    let tok = kar_json_field(root, "token");
    if !okp || port <= 0 || tok.len == 0 { return false; }

    let sock = net::connect_tcp("127.0.0.1", port as! i32, 1500);
    if sock <= 0 { return false; }
    defer net::close(sock);

    var req: u8[>..] = [];
    req.append("{\"token\":"); json::format_string(req, tok);
    req.append(",\"op\":"); json::format_string(req, op);
    if data.len > 0 {
        req.append(",\"data\":"); json::format_string(req, data);
    }
    req.append("}\n");
    if !net::write_all(sock, req) { return false; }
    let _ = net::shutdown_write(sock);
    let _ = net::poll_read(sock, 2000);
    var got: i64 = 1;
    while got > 0 && out_resp.len < 131072 {
        got = net::read_some(sock, out_resp, 16384);
        if got == -2 {
            if net::poll_read(sock, 250) <= 0 { break; }
            got = 1;
        }
    }
    out_resp.len > 0
}

fn pty_daemon_list(out: u8[>..]&) -> i64 {
    out.clear();
    let dir = pty_sessions_dir();
    var entries: u8[>..] = [];
    if !list_dir(dir, entries) { return 0; }
    var count: i64 = 0;
    var start: i64 = 0;
    for i in 0..entries.len + 1 {
        if i == entries.len || entries[i] == '\n' {
            let name = trim_slice(entries[start..i]);
            start = i + 1;
            if name.len > 10 && str_eq(name[name.len - 10..], ".meta.json") {
                var raw: u8[>..] = [];
                if read_file(str(dir, "/", name), raw) {
                    out.append(trim_slice(raw));
                    out.push('\n');
                    count++;
                }
            }
        }
    }
    count
}
