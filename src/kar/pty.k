namespace kwrok;
import ffi;
import os;
import std;
import math;
import slice_pool;
import kgpui;

extern fn pty_forkpty(master: i32&, name: u64, term: u64, size: u64) -> i32 = "forkpty";
extern fn pty_close(fd: i32) -> i32 = "close";
extern fn pty_read(fd: i32, buf: u64, n: u64) -> i64 = "read";
extern fn pty_write(fd: i32, buf: u64, n: u64) -> i64 = "write";
extern fn pty_execv(path: u64, argv: u64) -> i32 = "execv";
extern fn pty_chdir(path: u64) -> i32 = "chdir";
extern fn pty_kill(pid: i32, sig: i32) -> i32 = "kill";
extern fn pty_waitpid(pid: i32, status: i32&, opts: i32) -> i32 = "waitpid";
extern fn pty_exit(code: i32) = "_exit";

// Each shell owns disjoint runs in K's slice pools. Slots are returned on
// eviction or tab close, including background tabs and the worktree drawer.
var terminal_bytes = slice_pool<u8> { .. };
struct PtyRow {
    text: u8[:] = terminal_bytes.items[..0],
    tone: i64 = 0,
    wrap_cols: i32 = 0,
    wrap_count: i64 = 1,
}
var terminal_rows = slice_pool<PtyRow> { .. };
let PTY_ROWS: i64 = 2048;
let PTY_LINE_BYTES: i64 = 16384;
let PTY_PENDING: i64 = 1048576;

struct LivePty {
    key: i64 = 0,
    worktree_id: i64 = -1,
    master_fd: i32 = -1,
    child_pid: i32 = -1,
    running: bool = false,
    attempted: bool = false,
    rows: i32 = 28,
    cols: i32 = 100,
    wrap_cols: i32 = 0,
    wrap_total: i64 = 1,
    wrap_revision: i64 = -1,
    cwd_bytes: u8[:] = terminal_bytes.items[..0],
    esc_state: i64 = 0,
    csi: u8[48] = [0;48],
    csi_len: i64 = 0,
    cur_tone: i64 = 0,
    row_tone: i64 = 0,
    history: PtyRow[:] = terminal_rows.items[..0],
    first: i64 = 0,
    count: i64 = 0,
    cur_line: u8[:] = terminal_bytes.items[..0],
    used: i64 = 0,
    cur_col: i64 = 0,
    pending: u8[:] = terminal_bytes.items[..0],
    written: i64 = 0,
    draft: u8[:] = terminal_bytes.items[..0],
    selection: kgpui::Selection = kgpui::Selection { 0,0 },
    revision: i64 = 0,
    follow: bool = true,
    was_visible: bool = false,
    scroll_y: f32 = 0,
}
// On Darwin ioctl is variadic. Use the system ABI adapter so the pointer
// argument lands in the correct location on arm64, including optimized builds.
extern ptr fn prep_varargs(fnptr: u64, cif: u64, abi: u32, fixed: u32, count: u32, result: u64, args: u64) -> i32;
extern ptr fn invoke_varargs(fnptr: u64, cif: u64, target: u64, result: u64, args: u64);

var ioctl_cif: u64 = 0;
var invoke_ffi: u64 = 0;
var native_ioctl: u64 = 0;

fn prepare_ioctl() -> bool {
    if ioctl_cif != 0 { return true; }
    let lib = ffi::dlopen("/usr/lib/libffi.dylib");
    let system = ffi::dlopen("/usr/lib/libSystem.B.dylib");
    if lib == 0 || system == 0 { return false; }
    let prep = ffi::dlsym(lib,"ffi_prep_cif_var");
    invoke_ffi = ffi::dlsym(lib,"ffi_call");
    native_ioctl = ffi::dlsym(system,"ioctl");
    let int_type = ffi::dlsym(lib,"ffi_type_sint32");
    let ulong_type = ffi::dlsym(lib,"ffi_type_uint64");
    let ptr_type = ffi::dlsym(lib,"ffi_type_pointer");
    if prep == 0 || invoke_ffi == 0 || native_ioctl == 0 || int_type == 0 || ulong_type == 0 || ptr_type == 0 { return false; }
    // libffi retains the type list, so keep it alongside the reusable CIF.
    let cif = ffi::alloc(152);
    if cif == 0 { return false; }
    ffi::store_u64(cif+128,int_type);
    ffi::store_u64(cif+136,ulong_type);
    ffi::store_u64(cif+144,ptr_type);
    if prep_varargs(prep,cif,1,2,3,int_type,cif+128) != 0 { ffi::free(cif); return false; }
    ioctl_cif = cif;
    true
}

fn terminal_ioctl(fd: i32, request: u64, data: u64) -> bool {
    if fd < 0 || !prepare_ioctl() { return false; }
    var args: u8[64] = [0;64];
    let p = ffi::slice_ptr(args);
    ffi::store_i32(p,fd);
    ffi::store_u64(p+8,request);
    ffi::store_u64(p+16,data);
    ffi::store_u64(p+24,p);
    ffi::store_u64(p+32,p+8);
    ffi::store_u64(p+40,p+16);
    invoke_varargs(invoke_ffi,ioctl_cif,native_ioctl,p+48,p+24);
    ffi::load_i32(p+48) == 0
}

fn pty_set_winsize(fd: i32, rows: i32, cols: i32) -> bool {
    var size: u8[8] = [0;8];
    let p = ffi::slice_ptr(size);
    ffi::store_u32(p,(clamp(rows,2,512) as u32) | ((clamp(cols,8,1024) as u32) << 16));
    terminal_ioctl(fd,0x80087467,p) // TIOCSWINSZ
}

fn pty_row(pty: LivePty&, index: i64) -> PtyRow {
    if index < 0 || index >= pty.count { return PtyRow { .. }; }
    pty.history[(pty.first+index)%PTY_ROWS]
}

fn pty_clear(pty: LivePty&) {
    for i in pty.count {
        let idx = (pty.first+i)%PTY_ROWS;
        terminal_bytes.free_slice(pty.history[idx].text);
        pty.history[idx] = PtyRow { .. };
    }
    pty.count = 0;
    pty.first = 0;
    pty.used = 0;
    pty.cur_col = 0;
    pty.row_tone = 0;
    pty.follow = true;
    pty.revision++;
}

fn pty_close_live(pty: LivePty&) {
    if pty.master_fd >= 0 {
        let _ = pty_close(pty.master_fd);
        pty.master_fd = -1;
    }
    if pty.child_pid > 0 {
        let pid = pty.child_pid;
        var st: i32 = 0;
        let _ = pty_kill(pid,1);
        var done = false;
        for _ in 0..15 {
            if pty_waitpid(pid,st,1) != 0 { done = true; break; }
            sleep_ms(2);
        }
        if !done {
            let _ = pty_kill(pid,9);
            let _ = pty_waitpid(pid,st,0);
        }
        pty.child_pid = -1;
    }
    pty.running = false;
    terminal_bytes.free_slice(pty.pending);
    pty.pending = terminal_bytes.items[..0];
    pty.written = 0;
}

fn pty_release(pty: LivePty&) {
    pty_close_live(pty);
    pty_clear(pty);
    terminal_bytes.free_slice(pty.cur_line);
    terminal_bytes.free_slice(pty.draft);
    terminal_bytes.free_slice(pty.cwd_bytes);
    terminal_rows.free_slice(pty.history);
    pty.cur_line = terminal_bytes.items[..0];
    pty.history = terminal_rows.items[..0];
    pty.cwd_bytes = terminal_bytes.items[..0];
    pty.draft = terminal_bytes.items[..0];
    pty.key = 0;
    pty.attempted = false;
}

fn pty_spawn_zsh(pty: LivePty&, dir: const u8[:], rows: i32 = 28, cols: i32 = 100) -> bool {
    let folder = str(if dir.len > 0 { dir } else { "." });
    pty_close_live(pty);
    pty.attempted = true;
    if !is_dir(folder) || !prepare_ioctl() { return false; }
    pty_clear(pty);
    pty.esc_state = 0;
    pty.csi_len = 0;
    pty.cur_tone = 0;
    pty.rows = clamp(rows,2,512);
    pty.cols = clamp(cols,8,1024);
    terminal_bytes.free_slice(pty.cwd_bytes);
    pty.cwd_bytes = terminal_bytes.alloc_copy(folder);

    var size: u8[8] = [0;8];
    ffi::store_u32(ffi::slice_ptr(size),(pty.rows as u32) | ((pty.cols as u32)<<16));
    // Prepare argv before forking. forkpty calls login_tty to make the slave
    // the controlling terminal, which is required for job control and ^C.
    let shell_c = str("/usr/bin/env\0");
    let dir_c = str(folder,"\0");
    let argv = ["env\0","TERM=xterm-256color\0","COLORTERM=truecolor\0","PROMPT=%~ %# \0","/bin/zsh\0","-i\0"];
    var storage: u8[56] = [0;56];
    let args_ptr = ffi::slice_ptr(storage);
    for i in argv.len { ffi::store_u64(args_ptr+(i as u64)*8,ffi::slice_ptr(argv[i])); }
    let cwd_ptr = ffi::slice_ptr(dir_c);
    let shell_ptr = ffi::slice_ptr(shell_c);
    var master: i32 = -1;
    let pid = pty_forkpty(master,0,0,ffi::slice_ptr(size));
    if pid == 0 {
        if pty_chdir(cwd_ptr) == 0 { let _ = pty_execv(shell_ptr,args_ptr); }
        pty_exit(127);
    }
    if pid < 0 { return false; }
    pty.master_fd = master;
    pty.child_pid = pid;
    var enabled: u8[4] = [1,0,0,0];
    // FIOCLEX prevents later shells from keeping an earlier master open.
    if !terminal_ioctl(master,0x20006601,0) || !terminal_ioctl(master,0x8004667e,ffi::slice_ptr(enabled)) {
        pty_close_live(pty);
        return false;
    }
    pty.running = true;
    pty.revision++;
    true
}

fn pty_flush(pty: LivePty&) {
    if !pty.running || pty.pending.len == 0 { return; }
    let remaining = pty.pending[pty.written..];
    let n = pty_write(pty.master_fd,ffi::slice_ptr(remaining),remaining.len as u64);
    if n > 0 { pty.written += n; }
    if pty.written == pty.pending.len {
        terminal_bytes.free_slice(pty.pending);
        pty.pending = terminal_bytes.items[..0];
        pty.written = 0;
    }
}

fn pty_send_bytes(pty: LivePty&, data: const u8[:]) -> bool {
    if !pty.running || data.len == 0 { return false; }
    let n = pty.pending.len - pty.written;
    if n+data.len > PTY_PENDING { return false; }
    if pty.written > 0 { pty.pending[..n].move_from(pty.pending[pty.written..]); }
    pty.written = 0;
    pty.pending = terminal_bytes.realloc_slice(pty.pending,n+data.len);
    pty.pending[n..].move_from(data);
    pty_flush(pty);
    pty.follow = true;
    true
}

fn pty_commit_line(pty: LivePty&) {
    if pty.history.len == 0 { pty.history = terminal_rows.alloc_slice(PTY_ROWS); }
    let i = (pty.first+pty.count)%PTY_ROWS;
    if pty.count == PTY_ROWS {
        terminal_bytes.free_slice(pty.history[i].text);
        pty.first = (pty.first+1)%PTY_ROWS;
    } else { pty.count++; }
    let line = pty.cur_line[..pty.used];
    let tone = if pty.row_tone != 0 { pty.row_tone } else { classify_term_tone(line) };
    pty.history[i] = PtyRow { text: terminal_bytes.alloc_copy(line),tone: tone, .. };
    pty.used = 0;
    pty.cur_col = 0;
    pty.row_tone = 0;
}

fn pty_apply_csi(pty: LivePty&, ch: u8) {
    let seq = pty.csi[..pty.csi_len];
    let n = if seq.len < 7 { parse_i64_prefix(seq) } else { 0 };
    if ch == 'm' {
        if seq.len == 0 || str_eq(seq,"0") { pty.cur_tone = 0; }
        else if str_contains_ci(seq,"31") || str_contains_ci(seq,"91") { pty.cur_tone = 3; }
        else if str_contains_ci(seq,"32") || str_contains_ci(seq,"92") { pty.cur_tone = 2; }
        else if str_contains_ci(seq,"33") || str_contains_ci(seq,"93") { pty.cur_tone = 4; }
        else if str_contains_ci(seq,"34") || str_contains_ci(seq,"94") { pty.cur_tone = 5; }
        else if str_contains_ci(seq,"36") || str_contains_ci(seq,"96") { pty.cur_tone = 6; }
        else if n == 1 { pty.cur_tone = 7; }
    } else if ch == 'J' && (n == 2 || n == 3) { pty_clear(pty); }
    else if ch == 'K' {
        if n == 2 { pty.used = 0; pty.cur_col = 0; }
        else if n == 1 { for i in min(pty.used,pty.cur_col+1) { pty.cur_line[i] = ' '; } }
        else { pty.used = min(pty.used,pty.cur_col); }
    } else if ch == 'G' { pty.cur_col = clamp(n-1,0,PTY_LINE_BYTES-1); }
    else if ch == 'C' { pty.cur_col = min(PTY_LINE_BYTES-1,pty.cur_col+max(1,n)); }
    else if ch == 'D' { pty.cur_col = max(0,pty.cur_col-max(1,n)); }
}

fn pty_put(pty: LivePty&, b: u8) {
    if pty.cur_line.len == 0 { pty.cur_line = terminal_bytes.alloc_slice(PTY_LINE_BYTES); }
    if pty.cur_col >= PTY_LINE_BYTES { pty_commit_line(pty); }
    while pty.used < pty.cur_col { pty.cur_line[pty.used] = ' '; pty.used++; }
    if pty.cur_col == 0 || pty.cur_tone != 0 { pty.row_tone = pty.cur_tone; }
    pty.cur_line[pty.cur_col] = b;
    pty.cur_col++;
    pty.used = max(pty.used,pty.cur_col);
}

fn pty_feed_bytes(pty: LivePty&, data: const u8[:]) {
    for b in data {
        if pty.esc_state == 0 {
            if b == 27 { pty.esc_state = 1; }
            else if b == '\n' { pty_commit_line(pty); }
            else if b == '\r' { pty.cur_col = 0; }
            else if b == 8 || b == 127 {
                pty.cur_col = max(0,pty.cur_col-1);
                while pty.cur_col > 0 && pty.cur_col < pty.used && (pty.cur_line[pty.cur_col]&192) == 128 { pty.cur_col--; }
            } else if b == '\t' { for _ in 0..(8-pty.cur_col%8) { pty_put(pty,' '); } }
            else if b >= 32 { pty_put(pty,b); }
        } else if pty.esc_state == 1 {
            pty.esc_state = if b == '[' { 2 } else if b == ']' { 3 } else { 0 };
            pty.csi_len = 0;
        } else if pty.esc_state == 2 {
            if b >= 64 && b <= 126 { pty_apply_csi(pty,b); pty.esc_state = 0; }
            else if pty.csi_len < pty.csi.len { pty.csi[pty.csi_len] = b; pty.csi_len++; }
        } else if b == 7 || (pty.esc_state == 4 && b == 92) { pty.esc_state = 0; }
        else { pty.esc_state = if b == 27 { 4 } else { 3 }; }
    }
    pty.revision++;
}

fn pty_poll_read(pty: LivePty&) -> bool {
    if !pty.running { return false; }
    pty_flush(pty);
    var buf: u8[4096] = [0;4096];
    var got = false;
    for _ in 0..8 {
        let n = pty_read(pty.master_fd,ffi::slice_ptr(buf),4096);
        if n <= 0 {
            var st: i32 = 0;
            if pty_waitpid(pty.child_pid,st,1) == pty.child_pid {
                pty.child_pid = -1;
                pty_close_live(pty);
                pty_feed_bytes(pty,"\n[zsh exited]\n");
                return true;
            }
            break;
        }
        pty_feed_bytes(pty,buf[..n]);
        got = true;
    }
    got
}

// Darwin PROC_PIDVNODEPATHINFO returns two vnode_info_path records. The
// current directory ends the first record in a MAXPATHLEN-byte field.
extern fn shell_info(pid: i32, flavor: i32, argument: u64, buffer: u64, capacity: i32) -> i32 = "proc_pidinfo";

fn refresh_terminal_directory(pty: LivePty&) -> bool {
    if !pty.running || pty.child_pid <= 0 { return false; }
    var info: u8[4096] = [0;4096];
    let n = shell_info(pty.child_pid,9,0,ffi::slice_ptr(info),4096);
    if n < 2048 || n > 4096 { return false; }
    let start = n/2 - 1024;
    var end = start;
    while end < n/2 && info[end] != 0 { end++; }
    let dir = info[start..end];
    if dir.len == 0 || dir[0] != '/' || !kgpui::valid_utf8(dir) || str_eq(dir,pty.cwd_bytes) { return false; }
    terminal_bytes.free_slice(pty.cwd_bytes);
    pty.cwd_bytes = terminal_bytes.alloc_copy(dir);
    true
}
