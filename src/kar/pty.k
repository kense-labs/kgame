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
    utf8: u8[4] = [0;4],
    utf8_len: i64 = 0,
    csi: u8[48] = [0;48],
    csi_len: i64 = 0,
    osc: u8[256] = [0;256],
    osc_len: i64 = 0,
    title_bytes: u8[:] = terminal_bytes.items[..0],
    cur_tone: i64 = 0,
    row_tone: i64 = 0,
    alt_screen: bool = false,
    bracketed_paste: bool = false,
    cur_row: i64 = 0,
    saved_row: i64 = 0,
    saved_col: i64 = 0,
    scroll_top: i64 = 0,
    scroll_bot: i64 = 27,
    saved_main_history: PtyRow[:] = terminal_rows.items[..0],
    saved_main_first: i64 = 0,
    saved_main_count: i64 = 0,
    saved_main_line: u8[:] = terminal_bytes.items[..0],
    saved_main_used: i64 = 0,
    saved_main_col: i64 = 0,
    history: PtyRow[:] = terminal_rows.items[..0],
    first: i64 = 0,
    count: i64 = 0,
    cur_line: u8[:] = terminal_bytes.items[..0],
    // The row is UTF-8. VT cursor motion, including save/restore, uses cells.
    used: i64 = 0,
    cur_col: i64 = 0,
    line_cells: i64 = 0,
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
    if pty.alt_screen { pty_alt_leave(pty); }
    for i in pty.count {
        let idx = (pty.first+i)%PTY_ROWS;
        terminal_bytes.free_slice(pty.history[idx].text);
        pty.history[idx] = PtyRow { .. };
    }
    pty.count = 0;
    pty.first = 0;
    pty.used = 0;
    pty.cur_col = 0;
    pty.line_cells = 0;
    pty.utf8_len = 0;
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
    pty.bracketed_paste = false;
    terminal_bytes.free_slice(pty.pending);
    pty.pending = terminal_bytes.items[..0];
    pty.written = 0;
}

fn pty_release_saved_main(pty: LivePty&) {
    if pty.saved_main_history.len > 0 {
        for i in pty.saved_main_count {
            let idx = (pty.saved_main_first + i) % PTY_ROWS;
            terminal_bytes.free_slice(pty.saved_main_history[idx].text);
        }
        terminal_rows.free_slice(pty.saved_main_history);
        pty.saved_main_history = terminal_rows.items[..0];
    }
    if pty.saved_main_line.len > 0 {
        terminal_bytes.free_slice(pty.saved_main_line);
        pty.saved_main_line = terminal_bytes.items[..0];
    }
    pty.saved_main_first = 0;
    pty.saved_main_count = 0;
    pty.saved_main_used = 0;
    pty.saved_main_col = 0;
}

fn pty_release(pty: LivePty&) {
    pty_close_live(pty);
    pty_clear(pty);
    pty_release_saved_main(pty);
    terminal_bytes.free_slice(pty.cur_line);
    terminal_bytes.free_slice(pty.draft);
    terminal_bytes.free_slice(pty.cwd_bytes);
    terminal_bytes.free_slice(pty.title_bytes);
    terminal_rows.free_slice(pty.history);
    pty.cur_line = terminal_bytes.items[..0];
    pty.history = terminal_rows.items[..0];
    pty.cwd_bytes = terminal_bytes.items[..0];
    pty.title_bytes = terminal_bytes.items[..0];
    pty.draft = terminal_bytes.items[..0];
    pty.alt_screen = false;
    pty.key = 0;
    pty.attempted = false;
}

// Finder may launch without a locale. In the C locale zsh escapes individual
// bytes of a Chinese directory name in the prompt. Set only the child locale.
fn pty_locale() -> u8[>..] {
    for key in ["LC_ALL","LC_CTYPE","LANG"] {
        var value:u8[>..]=[];
        if !env(key,value) || value.len==0 { continue; }
        if str_contains_ci(value,"utf-8") || str_contains_ci(value,"utf8") { return str(key,"=",value,"\0"); }
        return str(key,"=en_US.UTF-8\0");
    }
    str("LANG=en_US.UTF-8\0")
}

fn pty_spawn_zsh(pty: LivePty&, dir: const u8[:], rows: i32 = 28, cols: i32 = 100, program:const u8[:] = "") -> bool {
    let folder = str(if dir.len > 0 { dir } else { "." });
    pty_close_live(pty);
    pty.attempted = true;
    if !is_dir(folder) || !prepare_ioctl() { return false; }
    pty_clear(pty);
    pty_release_saved_main(pty);
    pty.alt_screen = false;
    pty.esc_state = 0;
    pty.csi_len = 0;
    pty.osc_len = 0;
    pty.cur_tone = 0;
    pty.cur_row = 0;
    pty.rows = clamp(rows,2,512);
    pty.cols = clamp(cols,8,1024);
    pty.scroll_top = 0;
    pty.scroll_bot = pty.rows - 1;
    terminal_bytes.free_slice(pty.cwd_bytes);
    pty.cwd_bytes = terminal_bytes.alloc_copy(folder);

    var size: u8[8] = [0;8];
    ffi::store_u32(ffi::slice_ptr(size),(pty.rows as u32) | ((pty.cols as u32)<<16));
    // Prepare argv before forking. forkpty calls login_tty to make the slave
    // the controlling terminal, which is required for job control and ^C.
    let shell_c = str("/usr/bin/env\0");
    let dir_c = str(folder,"\0");
    let locale = pty_locale();
    let argv = ["env\0","TERM=xterm-256color\0","COLORTERM=truecolor\0",locale[..],"PROMPT=%n@%m %1~ %# \0","/bin/zsh\0","-i\0"];
    var storage: u8[64] = [0;64];
    let args_ptr = ffi::slice_ptr(storage);
    for i in argv.len { ffi::store_u64(args_ptr+(i as u64)*8,ffi::slice_ptr(argv[i])); }
    // A CLI terminal gets its own process. No shell input is sent to an
    // existing tab, and spaces in the executable path need no quoting.
    let program_c=str(program,"\0");
    let path_c=str("PATH=",expanded_macos_path(),"\0");
    if program.len>0 {
        if !provider_cli_executable(program) { return false; }
        ffi::store_u64(args_ptr+32,ffi::slice_ptr(path_c));
        ffi::store_u64(args_ptr+40,ffi::slice_ptr(program_c));
        ffi::store_u64(args_ptr+48,0);
    }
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
    pty.line_cells = 0;
    pty.cur_col = 0;
    pty.row_tone = 0;
}

fn pty_csi_param(seq: const u8[:], which: i64, def_val: i64) -> i64 {
    var start: i64 = 0;
    if seq.len > 0 && (seq[0] == '?' || seq[0] == '>' || seq[0] == '!') { start = 1; }
    var idx: i64 = 0;
    var cur = start;
    for i in start..seq.len + 1 {
        if i == seq.len || seq[i] == ';' {
            if idx == which {
                if i == cur { return def_val; }
                return parse_i64_prefix(seq[cur..i]);
            }
            idx++;
            cur = i + 1;
        }
    }
    def_val
}

fn pty_alt_row_slot(pty: LivePty&, row: i64) -> i64 {
    let r = clamp(row, 0, max(0, pty.rows - 1));
    (pty.first + r) % PTY_ROWS
}

// Keep `cur_line` synchronized with the final row of the alt screen so `terminal_view.k`
// paints rows `0..rows-2` from `history` and row `rows-1` from `cur_line`.
fn pty_alt_sync_last(pty: LivePty&) {
    if !pty.alt_screen || pty.rows <= 1 { return; }
    let last_slot = pty_alt_row_slot(pty, pty.rows - 1);
    let src = pty.history[last_slot].text;
    if pty.cur_line.len == 0 { pty.cur_line = terminal_bytes.alloc_slice(PTY_LINE_BYTES); }
    let take = min(src.len, PTY_LINE_BYTES);
    for i in 0..take { pty.cur_line[i] = src[i]; }
    pty.used = take;
    pty.row_tone = pty.history[last_slot].tone;
}

fn pty_alt_enter(pty: LivePty&) {
    if pty.alt_screen { return; }
    pty_release_saved_main(pty);
    pty.saved_main_history = pty.history;
    pty.saved_main_first = pty.first;
    pty.saved_main_count = pty.count;
    pty.saved_main_line = pty.cur_line;
    pty.saved_main_used = pty.used;
    pty.saved_main_col = pty.cur_col;

    let r = clamp(pty.rows, 2, 256);
    pty.history = terminal_rows.alloc_slice(PTY_ROWS);
    pty.cur_line = terminal_bytes.alloc_slice(PTY_LINE_BYTES);
    pty.first = 0;
    pty.count = r - 1;
    pty.used = 0;
    pty.cur_col = 0;
    pty.cur_row = 0;
    pty.scroll_top = 0;
    pty.scroll_bot = r - 1;
    pty.alt_screen = true;
}

fn pty_alt_leave(pty: LivePty&) {
    if !pty.alt_screen { return; }
    let r = clamp(pty.rows, 2, 256);
    for i in 0..r {
        let slot = (pty.first + i) % PTY_ROWS;
        terminal_bytes.free_slice(pty.history[slot].text);
    }
    terminal_rows.free_slice(pty.history);
    terminal_bytes.free_slice(pty.cur_line);

    pty.history = pty.saved_main_history;
    pty.first = pty.saved_main_first;
    pty.count = pty.saved_main_count;
    pty.cur_line = pty.saved_main_line;
    pty.used = pty.saved_main_used;
    pty.cur_col = pty.saved_main_col;
    let end,cells=terminal_segment(pty.cur_line[..pty.used],0,PTY_LINE_BYTES);
    pty.line_cells=cells;
    pty.saved_main_history = terminal_rows.items[..0];
    pty.saved_main_line = terminal_bytes.items[..0];
    pty.saved_main_first = 0;
    pty.saved_main_count = 0;
    pty.saved_main_used = 0;
    pty.saved_main_col = 0;
    pty.alt_screen = false;
    pty.cur_row = 0;
    pty.scroll_top = 0;
    pty.scroll_bot = max(1, pty.rows - 1);
}

fn pty_alt_clear_row(pty: LivePty&, row: i64) {
    let slot = pty_alt_row_slot(pty, row);
    terminal_bytes.free_slice(pty.history[slot].text);
    pty.history[slot] = PtyRow { .. };
    if row == pty.rows - 1 { pty_alt_sync_last(pty); }
}

fn pty_alt_move_row(pty: LivePty&, dst: i64, src: i64) {
    let tone = pty.history[src].tone;
    let copied = terminal_bytes.alloc_copy(pty.history[src].text);
    terminal_bytes.free_slice(pty.history[src].text);
    pty.history[src] = PtyRow { .. };
    terminal_bytes.free_slice(pty.history[dst].text);
    pty.history[dst] = PtyRow { text: copied, tone: tone, .. };
}

fn pty_alt_scroll_up(pty: LivePty&, top: i64, bot: i64, lines: i64) {
    let max_r = max(0, (pty.rows as i64) - 1);
    let t = clamp(top, 0, max_r);
    let b = clamp(bot, t, max_r);
    let n = clamp(lines, 1, b - t + 1);
    for _ in 0..n {
        pty_alt_clear_row(pty, t);
        for r in t..b {
            let dst = pty_alt_row_slot(pty, r);
            let src = pty_alt_row_slot(pty, r + 1);
            pty_alt_move_row(pty, dst, src);
        }
        pty_alt_clear_row(pty, b);
    }
    pty_alt_sync_last(pty);
}

fn pty_alt_scroll_down(pty: LivePty&, top: i64, bot: i64, lines: i64) {
    let max_r = max(0, (pty.rows as i64) - 1);
    let t = clamp(top, 0, max_r);
    let b = clamp(bot, t, max_r);
    let n = clamp(lines, 1, b - t + 1);
    for _ in 0..n {
        pty_alt_clear_row(pty, b);
        var r = b;
        while r > t {
            let dst = pty_alt_row_slot(pty, r);
            let src = pty_alt_row_slot(pty, r - 1);
            pty_alt_move_row(pty, dst, src);
            r--;
        }
        pty_alt_clear_row(pty, t);
    }
    pty_alt_sync_last(pty);
}

fn pty_active_line(pty:LivePty&) -> u8[:] {
    if pty.alt_screen { return pty.history[pty_alt_row_slot(pty,pty.cur_row)].text; }
    pty.cur_line[..pty.used]
}

// Replace [from,to) in display cells. Overwriting either half of a wide
// character blanks the other half. Slices always end at grapheme boundaries.
fn pty_replace_cells(pty:LivePty&,from:i64,to:i64,text:const u8[:],spaces:i64=0) {
    let line=pty_active_line(pty);
    let left,col=terminal_fit(line,0,from,PTY_LINE_BYTES);
    var right=left;
    var end_col=col;
    while end_col<to && right<line.len {
        let next,width=terminal_cluster(line,right);
        right=next;
        end_col+=width;
    }
    var out:u8[>..]=[];
    out.append(line[..left]);
    out.resize(out.len+from-col,' ');
    out.append(text);
    out.resize(out.len+spaces+max(0,end_col-to),' ');
    out.append(line[right..]);
    let end,cells=terminal_fit(out,0,if pty.alt_screen { pty.cols as i64 } else { PTY_LINE_BYTES },PTY_LINE_BYTES);
    if pty.alt_screen {
        let slot=pty_alt_row_slot(pty,pty.cur_row);
        let tone=if text.len>0 && pty.cur_tone!=0 { pty.cur_tone } else { pty.history[slot].tone };
        terminal_bytes.free_slice(pty.history[slot].text);
        pty.history[slot]=PtyRow {text:terminal_bytes.alloc_copy(out[..end]),tone:tone,..};
        if pty.cur_row==pty.rows-1 { pty_alt_sync_last(pty); }
    } else {
        if pty.cur_line.len==0 { pty.cur_line=terminal_bytes.alloc_slice(PTY_LINE_BYTES); }
        pty.cur_line[..end].move_from(out[..end]);
        pty.used=end;
        pty.line_cells=cells;
    }
}

fn pty_edit_cells(pty:LivePty&,ch:u8,n:i64) {
    let line=pty_active_line(pty);
    let end,cells=terminal_segment(line,0,PTY_LINE_BYTES);
    let at=min(pty.cur_col,cells);
    let count=min(max(1,n),cells-at);
    if ch=='K' {
        if n==2 { pty_replace_cells(pty,0,cells,""); }
        else if n==1 {
            let stop=min(cells,at+1);
            pty_replace_cells(pty,0,stop,"",stop);
        } else if n==0 && at<cells { pty_replace_cells(pty,at,cells,""); }
    } else if at<cells {
        if ch=='@' { pty_replace_cells(pty,at,at,"",min(max(1,n),PTY_LINE_BYTES)); }
        else { pty_replace_cells(pty,at,at+count,"",if ch=='X' { count } else { 0 }); }
    }
}

fn pty_alt_next_row(pty:LivePty&) {
    if pty.cur_row>=pty.scroll_bot { pty_alt_scroll_up(pty,pty.scroll_top,pty.scroll_bot,1); }
    else { pty.cur_row=min((pty.rows as i64)-1,pty.cur_row+1); }
}

// Batch adjacent printable text so a full-screen redraw does not allocate
// and copy an entire row for every byte. Wrap before the next whole glyph.
fn pty_write_run(pty:LivePty&,text:const u8[:]) {
    var start=0;
    while start<text.len {
        let append=!pty.alt_screen && pty.cur_col==pty.line_cells;
        var prefix=pty.used;
        if !append {
            let bytes,cells=terminal_fit(pty_active_line(pty),0,pty.cur_col,PTY_LINE_BYTES);
            prefix=bytes+pty.cur_col-cells;
        }
        let cols=if pty.alt_screen { pty.cols-pty.cur_col } else { PTY_LINE_BYTES };
        let end,width=terminal_fit(text,start,cols,PTY_LINE_BYTES-prefix);
        if end==start {
            if pty.cur_col==0 {
                // One oversized cluster cannot fit even an empty row.
                start=kgpui::next_grapheme(text,start);
                pty_replace_cells(pty,0,1,"�");
                pty.cur_col=1;
            } else if pty.alt_screen {
                pty.cur_col=0;
                pty_alt_next_row(pty);
            } else { pty_commit_line(pty); }
            continue;
        }
        if pty.cur_col==0 || pty.cur_tone!=0 { pty.row_tone=pty.cur_tone; }
        if append {
            if pty.cur_line.len==0 { pty.cur_line=terminal_bytes.alloc_slice(PTY_LINE_BYTES); }
            pty.cur_line[pty.used..pty.used+end-start].move_from(text[start..end]);
            pty.used+=end-start;
            pty.line_cells+=width;
        } else { pty_replace_cells(pty,pty.cur_col,pty.cur_col+width,text[start..end]); }
        pty.cur_col+=width;
        start=end;
    }
}

// A read can end between a base and a combining mark, emoji joiner or flag
// pair. Reconsider the preceding cluster before counting a new display cell.
fn pty_write_text(pty:LivePty&,text:const u8[:]) {
    if text.len==0 { return; }
    if text[0]>=128 && pty.cur_col>0 {
        let line=pty_active_line(pty);
        var i=0;
        var col=0;
        while i<line.len && col<pty.cur_col {
            let next,width=terminal_cluster(line,i);
            if col+width==pty.cur_col {
                let joined=str(line[i..next],text);
                if kgpui::next_grapheme(joined,0)>next-i {
                    pty.cur_col=col;
                    pty_write_run(pty,joined);
                    return;
                }
            }
            col+=width;
            i=next;
        }
    }
    pty_write_run(pty,text);
}

fn pty_apply_osc(pty: LivePty&) {
    let raw = pty.osc[..pty.osc_len];
    if raw.len < 2 { return; }
    var sep: i64 = -1;
    for i in raw.len { if raw[i] == ';' { sep = i; break; } }
    if sep <= 0 || sep + 1 >= raw.len { return; }
    let code = parse_i64_prefix(raw[..sep]);
    let val = raw[sep + 1..];
    if (code == 0 || code == 2) && kgpui::valid_utf8(val) {
        terminal_bytes.free_slice(pty.title_bytes);
        pty.title_bytes = terminal_bytes.alloc_copy(val);
    } else if code == 7 && str_starts_with(val, "file://") {
        // OSC 7: file://hostname/path/to/dir
        var slash: i64 = -1;
        for i in 7..val.len { if val[i] == '/' { slash = i; break; } }
        if slash >= 7 && kgpui::valid_utf8(val[slash..]) {
            terminal_bytes.free_slice(pty.cwd_bytes);
            pty.cwd_bytes = terminal_bytes.alloc_copy(val[slash..]);
        }
    }
}

fn pty_apply_sgr(pty: LivePty&, seq: const u8[:]) {
    if seq.len == 0 { pty.cur_tone = 0; return; }
    let p0 = pty_csi_param(seq, 0, 0);
    let p1 = pty_csi_param(seq, 1, -1);
    let p2 = pty_csi_param(seq, 2, -1);
    if p0 == 0 && p1 < 0 { pty.cur_tone = 0; return; }
    // 256-color (`38;5;N`) & truecolor (`38;2;R;G;B`) approximate tone mapping
    if p0 == 38 && p1 == 5 && p2 >= 0 {
        let c = p2;
        if c == 1 || c == 9 || (c >= 160 && c <= 203) { pty.cur_tone = 3; }
        else if c == 2 || c == 10 || (c >= 34 && c <= 84) { pty.cur_tone = 2; }
        else if c == 3 || c == 11 || (c >= 178 && c <= 229) { pty.cur_tone = 4; }
        else if c == 4 || c == 12 || (c >= 24 && c <= 39) { pty.cur_tone = 5; }
        else if c == 6 || c == 14 || (c >= 44 && c <= 51) { pty.cur_tone = 6; }
        else if c >= 232 && c <= 245 { pty.cur_tone = 1; }
        else { pty.cur_tone = 7; }
        return;
    }
    if p0 == 38 && p1 == 2 && p2 >= 0 {
        let r = p2;
        let g = pty_csi_param(seq, 3, 0);
        let b = pty_csi_param(seq, 4, 0);
        if r > g + 40 && r > b + 40 { pty.cur_tone = 3; }
        else if g > r + 35 && g > b + 35 { pty.cur_tone = 2; }
        else if r > 150 && g > 130 && b < 110 { pty.cur_tone = 4; }
        else if b > r + 40 && g > 120 { pty.cur_tone = 6; }
        else if b > r + 40 { pty.cur_tone = 5; }
        else { pty.cur_tone = 7; }
        return;
    }
    if str_eq(seq, "0") { pty.cur_tone = 0; }
    else if str_contains_ci(seq, "31") || str_contains_ci(seq, "91") { pty.cur_tone = 3; }
    else if str_contains_ci(seq, "32") || str_contains_ci(seq, "92") { pty.cur_tone = 2; }
    else if str_contains_ci(seq, "33") || str_contains_ci(seq, "93") { pty.cur_tone = 4; }
    else if str_contains_ci(seq, "34") || str_contains_ci(seq, "94") { pty.cur_tone = 5; }
    else if str_contains_ci(seq, "36") || str_contains_ci(seq, "96") { pty.cur_tone = 6; }
    else if p0 == 2 { pty.cur_tone = 1; }
    else if p0 == 1 { pty.cur_tone = 7; }
}

fn pty_apply_csi(pty: LivePty&, ch: u8) {
    let seq = pty.csi[..pty.csi_len];
    let priv = seq.len > 0 && seq[0] == '?';
    let n = pty_csi_param(seq, 0, 0);

    // DEC private modes: alternate screen buffer (`?1049h`/`l`, `?1047h`/`l`, `?47h`/`l`)
    if priv && (ch == 'h' || ch == 'l') {
        if n==2004 { pty.bracketed_paste=ch=='h'; }
        if n == 1049 || n == 1047 || n == 47 {
            if ch == 'h' { pty_alt_enter(pty); }
            else { pty_alt_leave(pty); }
        }
        return;
    }

    if ch == 'm' { pty_apply_sgr(pty, seq); return; }
    if ch == 's' { pty.saved_row = pty.cur_row; pty.saved_col = pty.cur_col; return; }
    if ch == 'u' { pty.cur_row = clamp(pty.saved_row, 0, max(0, pty.rows - 1)); pty.cur_col = max(0, pty.saved_col); return; }

    if ch=='K' || ch=='P' || ch=='X' || ch=='@' {
        pty_edit_cells(pty,ch,n);
        return;
    }
    if pty.alt_screen {
        if ch == 'H' || ch == 'f' {
            let row = max(1, pty_csi_param(seq, 0, 1)) - 1;
            let col = max(1, pty_csi_param(seq, 1, 1)) - 1;
            pty.cur_row = clamp(row, 0, max(0, pty.rows - 1));
            pty.cur_col = clamp(col, 0, max(0, pty.cols - 1));
        } else if ch == 'A' { pty.cur_row = max(pty.scroll_top, pty.cur_row - max(1, n)); }
        else if ch == 'B' { pty.cur_row = min(pty.scroll_bot, pty.cur_row + max(1, n)); }
        else if ch == 'C' { pty.cur_col = min(max(0, (pty.cols as i64) - 1), pty.cur_col + max(1, n)); }
        else if ch == 'D' { pty.cur_col = max(0, pty.cur_col - max(1, n)); }
        else if ch == 'E' { pty.cur_row = min(pty.scroll_bot, pty.cur_row + max(1, n)); pty.cur_col = 0; }
        else if ch == 'F' { pty.cur_row = max(pty.scroll_top, pty.cur_row - max(1, n)); pty.cur_col = 0; }
        else if ch == 'G' { pty.cur_col = clamp(max(1, n) - 1, 0, max(0, (pty.cols as i64) - 1)); }
        else if ch == 'd' { pty.cur_row = clamp(max(1, n) - 1, 0, max(0, (pty.rows as i64) - 1)); }
        else if ch == 'r' {
            let top = max(1, pty_csi_param(seq, 0, 1)) - 1;
            let bot = max(1, pty_csi_param(seq, 1, pty.rows)) - 1;
            pty.scroll_top = clamp(top, 0, max(0, pty.rows - 1));
            pty.scroll_bot = clamp(bot, pty.scroll_top, max(0, pty.rows - 1));
            pty.cur_row = 0; pty.cur_col = 0;
        } else if ch == 'S' { pty_alt_scroll_up(pty, pty.scroll_top, pty.scroll_bot, max(1, n)); }
        else if ch == 'T' { pty_alt_scroll_down(pty, pty.scroll_top, pty.scroll_bot, max(1, n)); }
        else if ch == 'L' { pty_alt_scroll_down(pty, pty.cur_row, pty.scroll_bot, max(1, n)); }
        else if ch == 'M' { pty_alt_scroll_up(pty, pty.cur_row, pty.scroll_bot, max(1, n)); }
        else if ch == 'J' {
            if n==2 || n==3 {
                for r in 0..pty.rows { pty_alt_clear_row(pty,r); }
            } else if n==1 {
                for r in 0..pty.cur_row { pty_alt_clear_row(pty,r); }
                pty_edit_cells(pty,'K',1);
            } else {
                pty_edit_cells(pty,'K',0);
                for r in pty.cur_row+1..pty.rows { pty_alt_clear_row(pty,r); }
            }
        }
        return;
    }

    // Normal scrollback retains logical lines for reflow on resize.
    if ch == 'J' && (n == 2 || n == 3) { pty_clear(pty); }
    else if ch=='J' { pty_edit_cells(pty,'K',n); }
    else if ch == 'G' { pty.cur_col = clamp(max(1, n) - 1, 0, PTY_LINE_BYTES - 1); }
    else if ch == 'C' { pty.cur_col = min(PTY_LINE_BYTES - 1, pty.cur_col + max(1, n)); }
    else if ch == 'D' { pty.cur_col = max(0, pty.cur_col - max(1, n)); }
    else if ch == 'H' || ch == 'f' {
        let col = max(1, pty_csi_param(seq, 1, 1)) - 1;
        pty.cur_col = clamp(col, 0, PTY_LINE_BYTES - 1);
    }
}

fn pty_feed_bytes(pty: LivePty&, data: const u8[:]) {
    var run:u8[>..<]=[];
    for b in data {
        if pty.esc_state == 0 {
            // Wait for a complete scalar across PTY reads. Preserve the rest
            // of the line and any following control when a sequence is bad.
            if pty.utf8_len>0 {
                if (b & 0xc0)==0x80 {
                    pty.utf8[pty.utf8_len]=b;
                    pty.utf8_len++;
                    let need=if pty.utf8[0]<0xe0 { 2 } else if pty.utf8[0]<0xf0 { 3 } else { 4 };
                    if pty.utf8_len==need {
                        if kgpui::valid_utf8(pty.utf8[..need]) { run.append(pty.utf8[..need]); }
                        else { run.append("�"); }
                        pty.utf8_len=0;
                    }
                    continue;
                }
                run.append("�");
                pty.utf8_len=0;
            }
            if b>=32 && b!=127 {
                if b<128 { run.push(b); }
                else if b>=0xc2 && b<=0xf4 { pty.utf8[0]=b; pty.utf8_len=1; }
                else { run.append("�"); }
                continue;
            }
            pty_write_text(pty,run);
            run.clear();
            if b == 27 { pty.esc_state = 1; }
            else if b == '\n' {
                if pty.alt_screen { pty_alt_next_row(pty); }
                else { pty_commit_line(pty); }
            } else if b == '\r' { pty.cur_col = 0; }
            else if b == 8 || b == 127 { pty.cur_col=max(0,pty.cur_col-1); }
            else if b == '\t' { pty_write_text(pty,"        "[..8-pty.cur_col%8]); }
        } else if pty.esc_state == 1 {
            if b == '[' { pty.esc_state = 2; pty.csi_len = 0; }
            else if b == ']' { pty.esc_state = 3; pty.osc_len = 0; }
            else if b == '7' { pty.saved_row = pty.cur_row; pty.saved_col = pty.cur_col; pty.esc_state = 0; }
            else if b == '8' { pty.cur_row = clamp(pty.saved_row, 0, max(0, pty.rows - 1)); pty.cur_col = max(0, pty.saved_col); pty.esc_state = 0; }
            else if b == 'M' && pty.alt_screen {
                if pty.cur_row <= pty.scroll_top { pty_alt_scroll_down(pty, pty.scroll_top, pty.scroll_bot, 1); }
                else { pty.cur_row--; }
                pty.esc_state = 0;
            } else { pty.esc_state = 0; }
        } else if pty.esc_state == 2 {
            if b >= 64 && b <= 126 { pty_apply_csi(pty, b); pty.esc_state = 0; }
            else if pty.csi_len < pty.csi.len { pty.csi[pty.csi_len] = b; pty.csi_len++; }
        } else if b == 7 || (pty.esc_state == 4 && b == 92) {
            pty_apply_osc(pty);
            pty.osc_len = 0;
            pty.esc_state = 0;
        } else if b == 27 {
            pty.esc_state = 4;
        } else {
            pty.esc_state = 3;
            if pty.osc_len < pty.osc.len { pty.osc[pty.osc_len] = b; pty.osc_len++; }
        }
    }
    pty_write_text(pty,run);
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
