import kgpui from "../vendor/kgpui";
import kgpui.desktop;
import kgpui.macos;
import kgpui.macos_ime;
import gfx;
import ui from "../vendor/ui";
import std;
import os;
import kwrok from "..";

fn check(ok: bool, msg: const u8[:]) {
    if !ok { abort(msg); }
}

fn observe(app: kwrok::AppState&, now: i64) {
    for i in 0..40 {
        if kwrok::poll_workspace(app,now+i*160) { return; }
        sleep_ms(10);
    }
    abort("no workspace event");
}

fn check_docx_tree(app:kwrok::AppState&,root:const u8[:]) {
    let dir=str(root,"/office");
    let name="工作 计划.DOCX";
    let doc=str(dir,"/",name);
    let personal=str(dir,"/\xe6\x9c\xb1-private.docx");
    let folder=str(dir,"/subfolder.docx");
    let alias=str(dir,"/linked.docx");
    let backup=str(doc,".bak");
    check(make_dir(dir) && write_file(doc,"fixture") && write_file(personal,"private") &&
        make_dir(folder) && symlink(doc,alias) && write_file(backup,"backup"),"DOCX tree fixtures");
    kwrok::scan_workspace_files(app,dir);
    check(app.files.len==1 && !app.files[0].is_dir && kwrok::tree_text(app,app.files[0].path)==name,
        "Files should expose only the regular, non-personal Word document");
    check(!kwrok::index_name_ok(name) && kwrok::is_hidden_personal_file(name),"DOCX leaked into automatic indexing");
    check(delete_file(alias) && delete_file(backup) && delete_file(personal) && delete_file(doc) &&
        delete_dir(folder) && delete_dir(dir),"DOCX tree cleanup");
    kwrok::scan_workspace_files(app,root);
}

fn check_native_preview(app:kwrok::AppState&,root:const u8[:]) {
    check_docx_tree(app,root);
    for ext in [".PDF",".doc",".docx",".xls",".XLSX",".ppt",".pptx",".rtf",".odt",".ods",".odp",".pages",".numbers"] {
        check(kwrok::native_preview_format(str("docs/预览 文件",ext)),"document extension");
    }
    for path in ["notes.md","sample.pdf.txt","folder.docx/hello.k","image.jpeg","index.html","secret.key"] {
        check(!kwrok::native_preview_format(path),"text, HTML or picture incorrectly sent to Quick Look");
    }
    let rel="预览 文件 #1.PDF";
    let path=str(root,"/",rel);
    let escape=str(root,"-other");
    let outside=str(escape,"/outside.docx");
    let link=str(root,"/linked.pdf");
    let alias=str(root,"/alias");
    check(write_file(path,"%PDF-1.4\n%%EOF") && make_dir(escape) && write_file(outside,"binary\0") &&
        symlink(path,link) && symlink(escape,alias),"preview fixtures");
    let current=app.editor_doc;
    let before=str(kwrok::ed_code.text);
    let dirty=app.editor_file_dirty;
    let count=app.documents.len;
    check(!kwrok::load_file_into_code_editor(app,root,rel),"ASCII PDF entered the editor during restore");
    var canonical:u8[>..]=[];
    check(realpath(path,canonical),"canonical path");
    var calls=0;
    let _=kwrok::preview_local_document(app,rel,300) { full,owner =>
        calls++;
        check(full==canonical && owner==1,"preview did not use the exact local file");
        true
    };
    for bad in ["missing.pdf","../outside.docx","alias/outside.docx","linked.pdf","/outside.pdf","a.k"] {
        let _=kwrok::preview_local_document(app,bad,301) { full,owner =>
            calls++;
            false
        };
    }
    check(calls==1 && app.toast_is_warning && kwrok::preview_window==0,"unsafe file reached native preview");
    check(app.editor_doc==current && app.documents.len==count && app.editor_file_dirty==dirty &&
        kwrok::ed_code.text==before,"preview replaced previous editor or its draft");
    check(delete_file(link) && delete_file(alias) && delete_file(path) &&
        delete_file(outside) && delete_dir(escape),"preview cleanup");
    kwrok::out_line("PASS native document preview routing, traversal protection and draft isolation");
}

fn check_syntax() {
    var styles: u8[>..<] = [];
    let text = "fn example(x: i64) { /*\n\"*/ return \"//中文\"; }";
    kwrok::token_styles(text,kwrok::grammar_for("app.k"),styles);
    check(styles.len == text.len && styles[0]==kwrok::SYN_KEYWORD && styles[3]==kwrok::SYN_CALL && styles[14]==kwrok::SYN_TYPE,"K grammar");
    check(styles[24]==kwrok::SYN_COMMENT && styles[text.len-6]==kwrok::SYN_STRING,"multiline comment and UTF-8 string");
    kwrok::token_styles("{\"test\": true}",kwrok::grammar_for("data.json"),styles);
    check(styles[1]==kwrok::SYN_PROPERTY && styles[9]==kwrok::SYN_NUMBER,"json highlighting");
    kwrok::token_styles("# hi\ns = '''a\nb'''",kwrok::grammar_for("x.py"),styles);
    check(styles[1]==kwrok::SYN_COMMENT && styles[14]==kwrok::SYN_STRING,"Python triple string");
    kwrok::token_styles("hello",kwrok::grammar_for("doc.txt"),styles);
    check(styles.len==0,"plain text");
}

fn render_input(scene:kgpui::Scene&,box:kgpui::Rect,blink:bool,focused:bool=true) {
    scene.reset();
    let ink=kwrok::c_rgb(0xffffff).ink;
    // No window, system keyboard or font dependencies. Fallback advances
    // are 9 logical pixels per grapheme with this 15 px text size.
    kwrok::paint_one_editor(kwrok::ed_composer,kwrok::tl_composer,[],scene,box,box,
        15,24,ink,ink,ink,"Placeholder",focused,blink,kwrok::ED_COMPOSER);
}
fn check_composer_blink() {
    var app=kwrok::AppState {..};
    var scene=kgpui::Scene {..};
    let box=kgpui::Rect {40,82,126,48};
    app.active_editor_id=kwrok::ED_COMPOSER;
    kwrok::editor_set(kwrok::ED_COMPOSER,"");
    // Simulate repeated stream-driven repaints after sending a prompt.
    let old_scale=kwrok::render_pixel_scale;
    kwrok::render_pixel_scale=2;
    defer { kwrok::render_pixel_scale=old_scale; }
    for ms in [660,770,1159,1160,1500,1659,1660] {
        app.motion.now_ms=ms;
        kwrok::composer_blink_sync(app,ms);
        render_input(scene,box,kwrok::composer_caret_on(app),kwrok::composer_keyboard_focus(app));
        let expected=if ms>=1160 && ms<1660 { 1 } else { 2 };
        check(scene.commands.len==expected && kwrok::composer_ime_rect.h==22,"placeholder caret stuck or IME anchor lost");
        if expected==2 {
            let caret=scene.commands[1].rect;
            check(caret.w*2==2 && caret.h*2==35 && caret.y==box.y+3.5,"2x caret paint did not match reference");
        }
    }
    kwrok::editor_set(kwrok::ED_COMPOSER,"输入");
    app.motion.now_ms=2280;
    kwrok::composer_blink_sync(app,2280);
    check(kwrok::composer_caret_on(app),"edit did not restart visible phase");
    app.motion.now_ms=2850;
    kwrok::composer_blink_sync(app,2850);
    check(!kwrok::composer_caret_on(app),"post-edit caret did not blink");
    app.window_focused=false;
    kwrok::composer_blink_sync(app,2860);
    app.reduced_motion=true;
    check(!kwrok::composer_caret_on(app),"unfocused caret still painted");
    app.window_focused=true;
    kwrok::composer_blink_sync(app,3000);
    app.motion.now_ms=3580;
    check(!kwrok::composer_caret_on(app),"reduced motion froze the insertion point");
    kwrok::editor_set(kwrok::ED_COMPOSER,"");
    for ms in [3600,4099,4100,4599,4600] {
        app.motion.now_ms=ms;
        kwrok::composer_blink_sync(app,ms);
        render_input(scene,box,kwrok::composer_caret_on(app));
        check(scene.commands.len==(if ms>=4100 && ms<4600 { 1 } else { 2 }) && kwrok::composer_ime_rect.h==22,
            "empty follow-up field lost its blink or IME anchor in reduced motion");
    }
    check(kwrok::ed_composer.compose_scalars("ni",2,0),"begin preedit");
    kwrok::composer_blink_sync(app,4700);
    app.motion.now_ms=5300;
    check(kwrok::composer_caret_on(app),"caret vanished while choosing an IME candidate");
    kwrok::ed_composer.cancel_composition();
    app.web_edit_target=true;
    check(!kwrok::composer_caret_on(app),"browser and composer both owned caret");
    kwrok::out_line("PASS 2x composer caret, 500 ms cycle edges, editor activity, focus and reduced motion");
    kwrok::editor_set(kwrok::ED_COMPOSER,"");
}
fn check_composer_ime() {
    var scene=kgpui::Scene { .. };
    let box=kgpui::Rect {40,82,126,48};
    kwrok::editor_set(kwrok::ED_COMPOSER,"A👩‍💻B");
    check(kwrok::ed_composer.select_range(1,2),"select one emoji cluster");
    render_input(scene,box,true);
    let rev=kwrok::ed_composer.revision;
    check(kwrok::ed_composer.compose_scalars("𠮷中",1,0),"mark non-BMP replacement");
    render_input(scene,box,false);
    let r=kwrok::composer_ime_rect;
    check(kwrok::str_eq(scene.bytes,"A𠮷中B") && kwrok::composer_ime_lines==1 &&
        r.x==box.x+18 && r.y==box.y+1 && r.h==22,"preedit glyphs or candidate anchor during blink");
    check(scene.commands.len==2 && scene.commands[1].rect==(kgpui::Rect {box.x+9,box.y+23,18,1}),
        "underline must span both UTF-16 marked characters");
    check(kwrok::ed_composer.compose_scalars("nihao",1,3),"update selection in preedit");
    render_input(scene,box,true);
    check(kwrok::str_eq(scene.bytes,"AnihaoB") && kwrok::composer_ime_rect.x==box.x+45 &&
        scene.commands.len==3 && scene.commands[0].rect.w==27 && scene.commands[2].rect.w==45,
        "new mark, selection and underline reused stale layout");
    check(kwrok::ed_composer.revision==rev && kwrok::tl_composer.revision==rev &&
        kwrok::tl_composer.lines[0].width==27 && kwrok::ed_composer.history.len==0 &&
        kwrok::str_eq(kwrok::ed_composer.text,"A👩‍💻B"),"preedit mutated committed state");
    kwrok::ed_composer.cancel_composition();
    render_input(scene,box,false);
    check(kwrok::str_eq(scene.bytes,"A👩‍💻B") && kwrok::composer_ime_lines==0 &&
        kwrok::ed_composer.selection==(kgpui::Selection {1,2}),"cancel lost the replaced selection");
    check(kwrok::ed_composer.compose_scalars("zhong",5,0) && kwrok::ed_composer.commit_composition("中") &&
        kwrok::str_eq(kwrok::ed_composer.text,"A中B") && kwrok::ed_composer.history.len==1 &&
        kwrok::ed_composer.undo() && kwrok::str_eq(kwrok::ed_composer.text,"A👩‍💻B"),"IME commit should undo as one edit");
    kwrok::editor_set(kwrok::ED_COMPOSER,"");
    render_input(scene,box,false);
    check(kwrok::composer_ime_rect.x==box.x && kwrok::composer_ime_rect.y==box.y+1,"empty field anchor");
    check(kwrok::ed_composer.compose_scalars("甲\n乙\n丙\n丁",-1,0),"start multiline preedit");
    render_input(scene,box,true);
    check(kwrok::composer_ime_lines==4 && kwrok::str_eq(scene.bytes,"丙丁") && scene.commands.len==5 &&
        scene.commands[2].rect==kwrok::composer_ime_rect && kwrok::composer_ime_rect.y==box.y+25 &&
        scene.commands[3].rect.y==box.y+23 && scene.commands[4].rect.y==box.y+47,"scrolled preedit anchor or clipping");
    render_input(scene,box,false,false);
    check(kwrok::composer_ime_rect.h==0 && kwrok::composer_ime_lines==0,"stale candidate target after blur");
    kwrok::ed_composer.cancel_composition();
    kwrok::out_line("PASS IME preview, UTF-16 marks, scroll, candidate placement, cancellation and undo");
}

fn check_address_ime() {
    var scene=kgpui::Scene { .. };
    let ink=kwrok::c_rgb(0xffffff).ink;
    kwrok::editor_set(kwrok::ED_ADDRESS,"");
    let first=kgpui::Rect {640,48,150,22};
    kwrok::paint_one_editor(kwrok::ed_address,kwrok::tl_address,[],scene,first,first,14,20,ink,ink,ink,"",true,false,kwrok::ED_ADDRESS);
    check(kwrok::editor_ime_anchor(kwrok::ED_ADDRESS).x==640 && kwrok::editor_ime_anchor(kwrok::ED_COMPOSER).h==0,"address cannot reuse composer candidate area");
    check(kwrok::ed_address.compose_scalars("zhe y",5,0),"mark address preedit");
    for width in [150,35,130] {
        let box=kgpui::Rect {840-width,48,width,22};
        kwrok::paint_one_editor(kwrok::ed_address,kwrok::tl_address,[],scene,box,box,14,20,ink,ink,ink,"",true,false,kwrok::ED_ADDRESS);
        let caret=kwrok::editor_ime_anchor(kwrok::ED_ADDRESS);
        check(caret.h==18 && caret.y==49 && caret.x>box.x && caret.x+caret.w<=840 &&
            (kwrok::field_offsets[kwrok::ED_ADDRESS]>0)==(width==35),"address IME follows marked caret through scroll and resize");
        check(kwrok::ed_address.text.len==0,"address preedit committed prematurely");
    }
    kwrok::ed_address.cancel_composition();
    kwrok::field_ime_id=0;
    check(kwrok::editor_ime_anchor(kwrok::ED_ADDRESS).h==0,"hidden address retained candidate position");
    kwrok::out_line("PASS address bar IME focus, marked text, blink, horizontal scroll and resize");
}
fn main() {
    check_syntax();
    var app = kwrok::AppState { .. };
    defer kwrok::release_documents(app);
    kwrok::init_editors();
    check_composer_blink();
    check_composer_ime();
    check_address_ime();
    kwrok::align_review(app,"a\nb\nc\nd\n","a\ninsert\nb\nc\nd\n");
    check(app.review_rows.len==5 && app.review_rows[1].disk<0 && !app.review_rows[2].changed && app.review_rows[2].local==2,"insertion alignment");
    kwrok::align_review(app,"a\nb\nc\nd\n","a\nc\nchanged\n");
    check(app.review_rows.len==4 && app.review_rows[1].local<0 && !app.review_rows[2].changed && app.review_rows[3].changed,"deletion alignment");
    let root = str("/tmp/kw-editor-",getpid(),"-",time_ns());
    check(make_dir(root),"temp root");
    let path = str(root,"/a.k");
    let b = str(root,"/b.k");
    check(write_file(path,"hello") && write_file(b,"world"),"fixture");
    app.worktrees.push(kwrok::WorktreeInfo { id: 1, path: app.put_txt(root), .. });
    app.active_worktree_id = 1;
    app.viewport_w = 1800;
    app.split_layout = kwrok::SplitLayout.SplitHorizontal;
    kwrok::scan_workspace_files(app,root);
    let _ = kwrok::open_document(app,"a.k",1,3,0);
    let a = app.editor_doc;
    let _ = kwrok::poll_workspace(app,0);
    check(app.watch_queue>=0 && app.watch_fds.len == 2 && !app.watch_fallback,"missing vnode watches");
    check(write_file(path,"alpha"),"same length rewrite");
    observe(app,1000);
    check(kwrok::str_eq(kwrok::ed_code.text,"alpha") && kwrok::ed_code.selection.cursor==2,"reload or caret");
    check(write_file_atomic(path,"atomic"),"replace");
    observe(app,10000);
    check(kwrok::str_eq(kwrok::ed_code.text,"atomic"),"atomic replacement");
    let _ = kwrok::poll_workspace(app,20000);
    check(write_file(path,"second"),"rewrite replaced inode");
    observe(app,21000);
    check(kwrok::str_eq(kwrok::ed_code.text,"second"),"watch was not rearmed");
    app.focused_group = 1;
    let _ = kwrok::open_document(app,"b.k",1,1,0);
    let _ = kwrok::poll_workspace(app,30000);
    check(write_file(path,"parked"),"write parked");
    observe(app,31000);
    check(kwrok::str_eq(app.documents[a].draft,"parked") && kwrok::str_eq(kwrok::ed_code.text,"world"),"parked preview did not reload");
    check(kwrok::ed_code.insert_text("mine "),"type");
    kwrok::code_changed(app);
    check(write_file(b,"theirs"),"change disk");
    observe(app,40000);
    check(app.documents[app.editor_doc].state==kwrok::DiskState.Conflict && kwrok::str_eq(kwrok::ed_code.text,"mine world"),"conflict discarded edit");
    check(!kwrok::save_active_code_file(app,root,99),"conflict write");
    kwrok::out_line("PASS syntax, native file events, atomic replacement, parked editor and conflict protection");
    let di = app.editor_doc;
    check(kwrok::disk_action(app,kwrok::ACT_COMPARE_DISK,100),"compare");
    check(kwrok::disk_action(app,kwrok::ACT_KEEP_EDITS,101) && app.documents[di].kept && !kwrok::autosave_documents(app,90000,true),"keep edits did not pause autosave");
    check(kwrok::disk_action(app,kwrok::ACT_OVERWRITE_DISK,110),"overwrite pending");
    check(write_file(b,"newer"),"third writer");
    let _ = kwrok::disk_action(app,kwrok::ACT_DISK_ACCEPT,111);
    var check_bytes: u8[>..] = [];
    check(read_file(b,check_bytes) && kwrok::str_eq(check_bytes,"newer") && app.editor_file_dirty,"overwrite of a newer edit");
    let _ = kwrok::disk_action(app,kwrok::ACT_OVERWRITE_DISK,112);
    let _ = kwrok::disk_action(app,kwrok::ACT_DISK_ACCEPT,113);
    check_bytes.clear();
    check(read_file(b,check_bytes) && kwrok::str_eq(check_bytes,"mine world") && !app.editor_file_dirty,"explicit overwrite failed");
    check(kwrok::ed_code.insert_text("local"),"second local edit");
    kwrok::code_changed(app);
    check(write_file(b,"v2\r\nline"),"second conflict");
    let _ = kwrok::inspect_document(app,di);
    let _ = kwrok::disk_action(app,kwrok::ACT_RELOAD_DISK,120);
    let _ = kwrok::disk_action(app,kwrok::ACT_DISK_ACCEPT,121);
    check(!app.editor_file_dirty && kwrok::str_eq(kwrok::ed_code.text,"v2\r\nline") && app.documents[di].crlf,"reload CRLF");
    app.motion.now_ms = 150;
    app.final_newline = true;
    let _ = kwrok::ed_code.select_range(0,0);
    check(kwrok::ed_code.insert_text("v"),"add prefix");
    kwrok::code_changed(app);
    check(!kwrok::autosave_documents(app,950,false) && app.editor_file_dirty,"idle deadline ignored");
    check(kwrok::autosave_documents(app,1400,false) && !app.editor_file_dirty && kwrok::ed_code.selection.cursor==1,"idle save or caret");
    check_bytes.clear();
    check(read_file(b,check_bytes) && kwrok::str_eq(check_bytes,"vv2\r\nline\r\n") && kwrok::str_eq(check_bytes,kwrok::ed_code.text),"saved wrong bytes");
    app.final_newline = false;
    check(kwrok::ed_code.insert_text("BLUR"),"blur edit");
    kwrok::code_changed(app);
    let _ = kwrok::open_document(app,"a.k",1,1,151);
    check(kwrok::autosave_documents(app,151,false) && !app.documents[di].dirty && kwrok::str_eq(kwrok::ed_code.text,"parked"),"blur after switching panes");
    check_bytes.clear();
    check(read_file(b,check_bytes) && kwrok::str_eq(check_bytes,"vBLURv2\r\nline\r\n"),"blur saved wrong tab");
    app.auto_save = false;
    let _ = kwrok::ed_code.insert_text("local");
    kwrok::code_changed(app);
    check(!kwrok::autosave_documents(app,90000,true),"disabled autosave");
    check(delete_file(path),"delete file");
    let _ = kwrok::inspect_document(app,a);
    check(app.documents[a].state == kwrok::DiskState.Unavailable && !kwrok::save_active_code_file(app,root,240) && !file_exists(path),"recreated missing file");
    check(write_file(path,"recreated"),"restore file");
    let _ = kwrok::inspect_document(app,a);
    check(app.documents[a].state == kwrok::DiskState.Conflict,"missing file should conflict on return");
    let _ = kwrok::poll_workspace(app,100000);
    for name in ["100.k","2.k","10.k","9.k"] { check(write_file(str(root,"/",name),"a"),"numbered fixture"); }
    observe(app,110000);
    check(app.files.len==6 && kwrok::str_eq(kwrok::tree_text(app,app.files[0].name),"2.k") && kwrok::str_eq(kwrok::tree_text(app,app.files[3].name),"100.k"),"live natural order");
    for name in ["100.k","2.k","10.k","9.k"] { let _ = delete_file(str(root,"/",name)); }
    kwrok::out_line("PASS autosave on idle and blur, conflict actions, CRLF, deleted file, natural ordering");
    let _ = kwrok::open_document(app,"b.k",1,1,222);
    let utf = "猫 Abc é abc 👩‍💻 abc";
    kwrok::editor_set(kwrok::ED_CODE,utf);
    kwrok::code_changed(app);
    let _ = kwrok::ed_code.select_range(2,5);
    check(kwrok::handle_action(app,kwrok::ACT_FIND_REPLACE,223) && app.matches.len==3 && kwrok::str_eq(kwrok::ed_find.text,"Abc"),"selection did not seed search");
    let _ = kwrok::handle_action(app,kwrok::ACT_FIND_PREV,224);
    check(app.find_index==2 && kwrok::ed_code.selection.cursor==kwrok::ed_code.boundaries.len-1,"backward wrap");
    let _ = kwrok::handle_action(app,kwrok::ACT_FIND_CASE,225);
    check(app.matches.len==1 && app.matches[0].start==2,"case sensitive search");
    kwrok::editor_set(kwrok::ED_FIND,"e");
    kwrok::refresh_find(app,0);
    check(app.matches.len==0,"combining cluster split");
    kwrok::editor_set(kwrok::ED_FIND,"👩");
    kwrok::refresh_find(app,0);
    check(app.matches.len==0,"emoji cluster split");
    kwrok::editor_set(kwrok::ED_FIND,"abc");
    kwrok::editor_set(kwrok::ED_REPLACE,"处理");
    let _ = kwrok::handle_action(app,kwrok::ACT_REPLACE_ALL,226);
    check(kwrok::str_eq(kwrok::ed_code.text,"猫 Abc é 处理 👩‍💻 处理") && app.matches.len==0,"replace all");
    check(kwrok::ed_code.undo() && kwrok::str_eq(kwrok::ed_code.text,utf),"replace all was not one undo");
    kwrok::refresh_find(app,0);
    let _ = kwrok::handle_action(app,kwrok::ACT_REPLACE_ONE,227);
    check(kwrok::str_eq(kwrok::ed_code.text,"猫 Abc é 处理 👩‍💻 abc") && app.matches.len==1,"replace one");
    app.active_editor_id=kwrok::ED_CODE;
    let _=kwrok::ed_code.select_range(1,1);
    check(kwrok::ed_code.insert_text("a"),"edit with search active");
    kwrok::code_changed(app);
    kwrok::sync_matches(app);
    check(kwrok::ed_code.selection.anchor==2 && kwrok::ed_code.selection.cursor==2 && app.find_index<0,"find stole insertion point");
    check(kwrok::ed_code.insert_text("b"),"continue typing");
    let _=kwrok::handle_action(app,kwrok::ACT_FIND_NEXT,228);
    check(app.find_index==0 && kwrok::str_eq(kwrok::ed_code.text,"猫ab Abc é 处理 👩‍💻 abc"),"next after editing");
    let _=kwrok::ed_code.select_range(0,0);
    let _=kwrok::handle_action(app,kwrok::ACT_FIND_PREV,228);
    check(app.find_index==0 && kwrok::ed_code.selection.cursor==kwrok::ed_code.boundaries.len-1,"reverse after manual click");
    let _ = kwrok::handle_action(app,kwrok::ACT_FIND_CLOSE,228);
    check(app.active_editor_id==kwrok::ED_CODE && app.matches.len==0,"return focus");
    kwrok::out_line("PASS find, reverse wrap, selection, case, emoji clusters, replace and undo");
    check_native_preview(app,root);
    let _ = delete_file(path);
    let _ = delete_file(b);
    let _ = delete_dir(root);
}
