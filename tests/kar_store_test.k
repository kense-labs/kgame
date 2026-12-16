import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import os;
import kgame from "..";

fn assert_true(cond: bool, msg: const u8[:]) {
    if !cond { abort(msg); }
}

fn main() {
    let base = str("/tmp/kgame_kar_store_test_", getpid());
    let _ = make_dir(base);

    // 1. Create real Kar chat on disk
    var cid: u8[>..] = [];
    assert_true(kgame::kar_create_chat(base, "Anthropic", "https://api.anthropic.com", "/tmp", "claude-sonnet-4-5", cid), "kar_create_chat failed");
    assert_true(cid.len > 5 && kgame::kar_valid_id(cid), "invalid chat id");
    let cdir = str(base, "/", cid);
    assert_true(kgame::kar_last_turn(cdir) == 0, "initial turn must be 0");

    // 2. POSIX flock exclusive write lock check
    let fd1 = kgame::kar_lock_dir(cdir);
    assert_true(fd1 >= 0, "first flock must succeed");
    let fd2 = kgame::kar_lock_dir(cdir);
    assert_true(fd2 < 0, "second concurrent non-blocking flock must fail");
    kgame::kar_unlock_fd(fd1);
    let fd3 = kgame::kar_lock_dir(cdir);
    assert_true(fd3 >= 0, "flock after unlock must succeed");
    kgame::kar_unlock_fd(fd3);

    // 3. Atomic turn reservation (`pending` blocks double reserve!) -> `completed`
    for t in 1..13 {
        let reserved = kgame::kar_reserve_turn(base, cid, str("prompt ", t), "Anthropic", "curl", "/tmp", "claude-sonnet-4-5", "th-1");
        assert_true(reserved == t, "reserved turn number mismatch");
        let double_res = kgame::kar_reserve_turn(base, cid, "dup", "Anthropic", "curl", "/tmp", "claude-sonnet-4-5", "th-1");
        assert_true(double_res < 0, "pending turn must reject concurrent reserve");
        assert_true(kgame::kar_complete_turn(base, cid, t, "Anthropic", "curl", "/tmp", "claude-sonnet-4-5", "th-1", str("prompt ", t), str("answer ", t), "ok"), "kar_complete_turn failed");
    }
    assert_true(kgame::kar_last_turn(cdir) == 12, "exponential+binary last_turn must find 12");

    // 4. Uncertain pending turn -> acknowledge recovery
    let t13 = kgame::kar_reserve_turn(base, cid, "crashed prompt", "Anthropic", "curl", "/tmp", "claude-sonnet-4-5", "th-1");
    assert_true(t13 == 13, "turn 13 reserve failed");
    let busy = kgame::kar_lock_dir(cdir);
    assert_true(busy >= 0, "hold the chat lock while finalizing a reserved turn");
    let start = clock_ns();
    assert_true(!kgame::kar_complete_turn(base,cid,t13,"Anthropic","curl","/tmp","","","crashed prompt","blocked","") &&
        clock_ns()-start >= 10000000, "completion retries briefly and respects the writer lock");
    let stopping = clock_ns();
    assert_true(!kgame::kar_acknowledge_uncertain(base,cid,t13) &&
        clock_ns()-stopping >= 10000000, "acknowledgment retries briefly and respects the writer lock");
    kgame::kar_unlock_fd(busy);
    assert_true(!kgame::kar_complete_turn(base,cid,t13,"Anthropic","curl","/tmp","","","different","bad",""),
        "retry still validates the pending prompt");
    assert_true(!kgame::kar_rollback_to_turn(base,cid,3),"cannot remove active pending turn");
    assert_true(kgame::kar_acknowledge_uncertain(base, cid, 13), "acknowledge failed");
    assert_true(!kgame::kar_complete_turn(base,cid,13,"Anthropic","curl","/tmp","","","crashed prompt","late",""),"late writer must not replace acknowledged turn");
    var p13: u8[>..] = []; var a13: u8[>..] = []; var st13: u8[>..] = []; var th13: u8[>..] = [];
    var m13: u8[>..] = []; var rt13: u8[>..] = []; var cwd13: u8[>..] = []; var tl13: u8[>..] = [];
    assert_true(kgame::kar_read_turn(cdir, 13, p13, a13, st13, th13, m13, rt13, cwd13, tl13), "read turn 13 failed");
    assert_true(kgame::str_eq(st13, "acknowledged"), "status must be acknowledged");

    // 5. Turn checkpoint rollback (13 -> 3)
    assert_true(kgame::kar_rollback_to_turn(base, cid, 3), "rollback to turn 3 failed");
    assert_true(kgame::kar_last_turn(cdir) == 3, "last_turn after rollback must be 3");
    assert_true(!file_exists(str(cdir, "/4")), "turn 4 file must be deleted");
    assert_true(file_exists(str(cdir, "/3")), "turn 3 file must remain");

    // 6. State JSON roundtrip
    var app = kgame::AppState { .. };
    app.dark_mode = false;
    app.zh_locale = true;
    app.sidebar_width = 272.0;
    app.auto_save = false;
    app.final_newline = true;
    let raw = kgame::serialize_state_json(app);
    var app2 = kgame::AppState { .. };
    assert_true(kgame::apply_state_json(app2, raw), "apply_state_json failed");
    assert_true(!app2.dark_mode && app2.zh_locale && app2.sidebar_width == 272.0, "state roundtrip mismatch");

    assert_true(!app2.auto_save && app2.final_newline,"autosave and newline preferences");
    var o: u8[>..] = []; var e: u8[>..] = [];
    let _ = kgame::run_cmd_sync(["/bin/rm", "-rf", base], "", o, e, 2000);
    kgame::out_line("PASS kar_store_test: flock + exponential last_turn + pending/complete/ack + rollback + JSON roundtrip!");
}
