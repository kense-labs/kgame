namespace kwrok;
import std;
import os;
import kgpui;
import json;

// Only publish counts obtained from the individual operation. The working
// tree's total diff can include unrelated edits that preceded this turn.
struct ToolChange {
    created:bool=false, add:i64=0, del:i64=0,
}

fn tool_change_title(title:const u8[:]) -> bool {
    title=="edit_file" || title=="create_file"
}

fn tool_line_ends(bytes:const u8[:],ends:i64[>..]&) -> bool {
    ends.push(0);
    for i in bytes.len {
        if bytes[i]==0 || ends.len>32768 { return false; }
        if bytes[i]=='\n' { ends.push(i+1); }
    }
    if ends[ends.len-1]<bytes.len { ends.push(bytes.len); }
    true
}

fn tool_created_lines(bytes:const u8[:]) -> i64 {
    if bytes.len==0 || bytes.len>2097152 || !kgpui::valid_utf8(bytes) { return 0; }
    var lines=0;
    for c in bytes {
        if c==0 { return 0; }
        if c=='\n' { lines++; }
    }
    if bytes[bytes.len-1]!='\n' { lines++; }
    lines
}

// Trim unchanged edges, then compute an exact line LCS with one row of
// storage. Skip expensive comparisons instead of estimating a change.
fn tool_delta(before:const u8[:],after:const u8[:]) -> ToolChange {
    if before.len==0 { return ToolChange {add:tool_created_lines(after),..}; }
    if after.len==0 { return ToolChange {del:tool_created_lines(before),..}; }
    if before.len>2097152 || after.len>2097152 || !kgpui::valid_utf8(before) ||
       !kgpui::valid_utf8(after) { return ToolChange {..}; }
    var a:i64[>..]=[];
    var b:i64[>..]=[];
    if !tool_line_ends(before,a) || !tool_line_ends(after,b) { return ToolChange {..}; }
    var lo=0;
    var n=a.len-1;
    var m=b.len-1;
    while lo<n && lo<m && before[a[lo]..a[lo+1]]==after[b[lo]..b[lo+1]] { lo++; }
    while n>lo && m>lo && before[a[n-1]..a[n]]==after[b[m-1]..b[m]] { n--; m--; }
    if (n-lo)*(m-lo)>262144 { return ToolChange {..}; }
    var common:i64[>..]=[];
    for _ in 0..m-lo+1 { common.push(0); }
    var budget=8388608;
    for i in lo..n {
        var prev=0;
        for j in lo..m {
            let slot=j-lo+1;
            let old=common[slot];
            let same_size=a[i+1]-a[i]==b[j+1]-b[j];
            if same_size { budget-=a[i+1]-a[i]; }
            if budget<0 { return ToolChange {..}; }
            if same_size && before[a[i]..a[i+1]]==after[b[j]..b[j+1]] { common[slot]=prev+1; }
            else { common[slot]=max(old,common[slot-1]); }
            prev=old;
        }
    }
    let keep=common[m-lo];
    ToolChange {add:m-lo-keep,del:n-lo-keep,..}
}

// The candidate for a future write may be absent. Never retain the raw
// absolute path or publish a link until success and a fresh document check.
fn tool_candidate(app:AppState&,sid:i64,cwd:const u8[:],path:const u8[:]) -> u8[>..] {
    let si=find_session_idx(app,sid);
    if si<0 || cwd.len==0 || path.len==0 || path.len>2048 || trim_slice(path)!=path || tool_filename(path).len==0 { return str(""); }
    let wi=find_worktree_idx(app,app.sessions[si].worktree_id);
    if wi<0 || !same_directory(app.txt(app.worktrees[wi].path),cwd) { return str(""); }
    for c in path { if c<32 || c==127 { return str(""); } }
    var base:u8[>..]=[];
    var file:u8[>..]=[];
    // macOS exposes /tmp as an alias of /private/tmp. A future file
    // cannot yet be canonicalized, so strip the exact owning cwd first.
    let relative=if str_starts_with(path,str(cwd,"/")) { path[cwd.len+1..] } else { path };
    if !realpath(cwd,base) || !agent_safe_path(cwd,relative,true,file) || !str_starts_with(file,str(base,"/")) { return str(""); }
    let rel=file[base.len+1..];
    if rel.len==0 || rel[0]=='/' || path_basename(rel)!=path_basename(path) || str_contains_ci(rel,"//") { return str(""); }
    var normalized:u8[>..]=[];
    var start=0;
    for i in 0..rel.len+1 {
        if i==rel.len || rel[i]=='/' {
            if rel[start..i]!="." {
                if normalized.len>0 { normalized.push('/'); }
                normalized.append(rel[start..i]);
            }
            start=i+1;
        }
    }
    normalized
}

fn tool_created_count(dir:const u8[:],rel:const u8[:]) -> i64 {
    if rel.len==0 || activity_target(dir,rel)!=rel { return 0; }
    let path=str(dir,"/",rel);
    let size=stat_size(path,false);
    var raw:u8[>..]=[];
    if size<=0 || size>2097152 || !read_file(path,raw) || raw.len!=size { return 0; }
    tool_created_lines(raw)
}

fn tool_patch_delta(patch:const u8[:]) -> ToolChange {
    var result=ToolChange {..};
    if patch.len>2097152 { return result; }
    var hunk=false;
    var start=0;
    for i in 0..patch.len+1 {
        if i!=patch.len && patch[i]!='\n' { continue; }
        let line=patch[start..i];
        start=i+1;
        if str_starts_with(line,"@@ ") { hunk=true; }
        else if hunk && line.len>0 {
            if line[0]=='+' { result.add++; }
            else if line[0]=='-' { result.del++; }
            else if line[0]!=' ' && line[0]!='\\' { return ToolChange {..}; }
        }
    }
    result
}

fn tool_message_delta(result:json::Node?) -> ToolChange {
    var counts=ToolChange {..};
    let patch=json::member(result,"structuredPatch");
    if patch {
        var hunk=patch.first;
        while hunk {
            let lines=json::member(hunk,"lines");
            guard lines else { return ToolChange {..}; }
            var line=lines.first;
            while line {
                let value,ok=json::as_string(line);
                if !ok || value.len==0 { return ToolChange {..}; }
                if value[0]=='+' { counts.add++; }
                else if value[0]=='-' { counts.del++; }
                line .= line.next;
            }
            hunk .= hunk.next;
        }
    }
    if counts.add+counts.del>0 { return counts; }
    let before,has_before=json::as_string(json::member(result,"originalFile"));
    let after,has_after=json::as_string(json::member(result,"content"));
    if has_after && kar_json_field(result,"type")=="create" {
        return ToolChange {add:tool_created_lines(after),..};
    }
    if has_before && has_after { return tool_delta(before,after); }
    counts
}
