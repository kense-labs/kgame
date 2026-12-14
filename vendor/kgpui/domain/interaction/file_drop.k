namespace kgpui;
import math;

enum FileDropPhase { Entered, Pending, Submit, Exited, Ended }
enum FileDropResult { None, Copy, Move }
struct FileDropEvent {
    phase: FileDropPhase, session: i64, position: Point, target: i64,
    first: i64, count: i64, consumed: bool, result: FileDropResult = FileDropResult.None,
}
struct FileDrag {
    serial: i64, active: bool, submitted: bool, over: i64, position: Point,
}
fn enter_files(d: FileDrag&, position: Point, target: i64) -> bool {
    if d.active || d.serial == 0x7fffffffffffffff || !finite_drop(position) || target < 0 { return false; }
    d = FileDrag { d.serial + 1, true, false, target, position };
    true
}
fn finite_drop(position: Point) -> bool {
    is_finite(position.x) && is_finite(position.y)
}
fn track_files(d: FileDrag&, session: i64, position: Point, target: i64) -> bool {
    if !d.active || d.submitted || d.serial != session || target < 0 || !finite_drop(position) { return false; }
    d.position = position;
    d.over = target;
    true
}
fn submit_files(d: FileDrag&, session: i64, position: Point, target: i64) -> bool {
    if !d.active || d.submitted || d.serial != session || target <= 0 || target != d.over || !finite_drop(position) { return false; }
    d.position = position;
    d.submitted = true;
    true
}
fn exit_files(d: FileDrag&, session: i64) -> bool {
    if !d.active || d.serial != session { return false; }
    d = FileDrag { serial: d.serial, .. };
    true
}
