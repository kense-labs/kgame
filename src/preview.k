namespace kwrok;
import kgpui;
import slice_pool;
import std;
import math;

// KGPUI owns the editable buffer. Parked documents only need immutable
// row and glyph positions. Cache those per pane and recycle them on reflow.
struct PreviewRow {
    start: i64, end: i64, width: f32, number: i64, plain: bool,
}
var preview_rows=slice_pool<PreviewRow> { .. };
var preview_bounds=slice_pool<i64> { .. };
var preview_offsets=slice_pool<f32> { .. };
var preview_styles=slice_pool<u8> { .. };
struct Preview {
    serial: i64 = -1,
    wrap: f32 = 0,
    mode: Grammar = Grammar.Plain,
    rows: PreviewRow[:] = preview_rows.items[..0],
    edges: i64[:] = preview_bounds.items[..0],
    positions: f32[:] = preview_offsets.items[..0],
    colors: u8[:] = preview_styles.items[..0],
}
var previews: Preview[PANE_LIMIT] = [Preview { .. };PANE_LIMIT];

fn release_preview(cache: Preview&) {
    preview_rows.free_slice(cache.rows);
    preview_bounds.free_slice(cache.edges);
    preview_offsets.free_slice(cache.positions);
    preview_styles.free_slice(cache.colors);
    cache=Preview { .. };
}

fn snapshot_layout(cache: Preview&, doc: Document, mode: Grammar, faces: const kgpui::TrueTypeFace[:], wrap: f32, size: f32, height: f32) {
    if cache.serial==doc.draft_serial && cache.wrap==wrap && cache.mode==mode { return; }
    release_preview(cache);
    var ed=kgpui::Editor { .. };
    var tl=kgpui::TextLayout { .. };
    if !ed.load_text(doc.draft) { return; }
    var widths: f32[128]=[0;128];
    let ok=tl.typeset(ed,wrap,height) { cluster =>
        cluster_advance(faces,cluster,size,widths)
    };
    if !ok { return; }
    var colors: u8[>..<]=[];
    token_styles(doc.draft,mode,colors);
    cache.rows=preview_rows.alloc_slice(tl.lines.len);
    cache.edges=preview_bounds.alloc_copy(ed.boundaries);
    cache.positions=preview_offsets.alloc_copy(tl.advances);
    cache.colors=preview_styles.alloc_copy(colors);
    var number=0;
    for i in tl.lines.len {
        let ln=tl.lines[i];
        let start=ln.start==0 || ed.hard_break(ln.start-1);
        if start { number++; }
        cache.rows[i]=PreviewRow { ln.start,ln.end,ln.width,if start { number } else { 0 },tl.measured_cells || tl.rtl[i] || colors.len==0 };
    }
    cache.serial=doc.draft_serial;
    cache.wrap=wrap;
    cache.mode=mode;
}

fn paint_preview(app: AppState&, group: i64, faces: const kgpui::TrueTypeFace[:],
                 scene: kgpui::Scene&, mask: kgpui::Rect, box: kgpui::Rect, size: f32,
                 height: f32, ink: kgpui::Color, muted: kgpui::Color) {
    let ti=find_tab_idx(app,active_tab_id_for_group(app,group));
    if ti<0 || app.tabs[ti].kind!=PaneKind.Editor { return; }
    let di=app.tabs[ti].file_idx;
    if di<0 || di>=app.documents.len { return; }
    let doc=app.documents[di];
    let mode=grammar_for(app.txt(doc.path));
    let previous=previews[group].rows.len;
    snapshot_layout(previews[group],doc,mode,faces,max(40.0,box.w),size,height);
    let cache=previews[group];
    if cache.rows.len!=previous { app.preview_relayout=true; }
    let first=clamp(((mask.y-box.y)/height) as! i64,0,cache.rows.len);
    for i in first..cache.rows.len {
        let y=box.y+i*height;
        if y>=mask.y+mask.h { break; }
        let ln=cache.rows[i];
        if ln.number>0 {
            let label=str(ln.number);
            scene.label(mask,kgpui::Rect {box.x-12-label.len*6,y,44,height},muted,label,10,true,false);
        }
        if ln.start==ln.end { continue; }
        if ln.plain {
            let text=doc.draft[cache.edges[ln.start]..cache.edges[ln.end]];
            scene.label(mask,kgpui::Rect {box.x,y,max(box.w,ln.width+4),height},ink,text,size,true,false);
        } else {
            paint_token_runs(doc.draft,cache.edges,cache.positions,kgpui::TextLine {ln.start,ln.end,ln.width},
                cache.colors,scene,mask,kgpui::Rect {box.x,y,box.w,height},size,ink,app.dark_mode);
        }
    }
}
