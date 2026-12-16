namespace kgame;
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

// A CLI may report only a completed command for a redirected file. Keep
// one literal candidate, never the command, its arguments, or its output.
// Ambiguous targets, descriptors, expansions and appends stay commands.
fn literal_output_target(command:const u8[:]) -> const u8[:] {
    if command.len>8192 { return ""; }
    var source=trim_slice(command);
    for prefix in ["/bin/zsh -lc '","/bin/bash -lc '","/bin/sh -c '"] {
        if str_starts_with(source,prefix) && source.len>prefix.len && source[source.len-1]==39 {
            source=source[prefix.len..source.len-1];
            break;
        }
    }
    var quote=0;
    var pos= -1;
    for i in source.len {
        let c=source[i];
        if c==39 || c==34 {
            if quote==0 { quote=c; }
            else if c==quote { quote=0; }
            continue;
        }
        if quote!=0 { continue; }
        if c=='\\' || c=='#' || c==96 || c=='|' || c=='&' || c==';' || c==10 || c=='$' { return ""; }
        if c!='>' { continue; }
        if pos>=0 || i==0 || source[i-1]>32 { return ""; }
        pos=i+1;
    }
    if pos<0 || quote!=0 { return ""; }
    let rest=trim_slice(source[pos..]);
    var end=0;
    while end<rest.len {
        let c=rest[end];
        if !(c>=128 || (c>='a' && c<='z') || (c>='A' && c<='Z') ||
             (c>='0' && c<='9') || c=='.' || c=='/' || c=='_' || c=='-') { return ""; }
        end++;
    }
    let name=rest[..end];
    let path=if str_starts_with(name,"./") { name[2..] } else { name };
    if path.len==0 || path.len>2048 || path[0]=='/' || path[0]=='-' || path[0]=='.' ||
       str_contains_ci(path,"/.") || str_contains_ci(path,"//") || !kgpui::valid_utf8(path) { return ""; }
    path
}

fn command_creation_confirmed(cwd:const u8[:],before:const u8[:],after:const u8[:],path:const u8[:],reply:const u8[:]) -> i64 {
    if !ckpt_valid_sha(before) || !ckpt_valid_sha(after) || before==after || path.len==0 { return 0; }
    let mention=str("`",path,"`");
    let link=str("](",path,")");
    var exact=false;
    for i in reply.len {
        if (reply[i]==96 && str_starts_with(reply[i..],mention)) ||
           (reply[i]==']' && str_starts_with(reply[i..],link)) { exact=true; break; }
    }
    if !exact { return 0; }
    var out:u8[>..]=[];
    var err:u8[>..]=[];
    if run_cmd_sync(["/usr/bin/git","--literal-pathspecs","diff","--no-renames","--no-ext-diff",
        "--no-textconv","--diff-filter=A","--numstat","-z",before,after,"--",path],cwd,out,err,1500)!=0 { return 0; }
    var counts=dictionary<const u8[:],ChangeStats> {..};
    change_counts(out,counts);
    let found=counts.get(path);
    if found && found.added>0 && found.added<=2097152 && found.deleted==0 { return found.added; }
    0
}

fn reconcile_command_creation(app:AppState&,job:LiveAiStream,answer:const u8[:],after:const u8[:],now:i64) {
    let path=str(app.txt(job.codex.redirected));
    let cwd=str(app.txt(job.cwd_path));
    if job.tool_rows>=128 || job.tool_boundary<0 || job.tool_boundary>=answer.len ||
       tool_document(app,job.session_id,cwd,path)!=path { return; }
    for other in app.streams {
        if other.session_id!=job.session_id && same_directory(cwd,app.txt(other.cwd_path)) { return; }
    }
    for m in app.messages {
        if m.session_id==job.session_id && m.kar_turn==job.kar_turn && m.kind==MsgKind.ToolRow &&
           tool_change_title(app.txt(m.title)) { return; }
    }
    let count=command_creation_confirmed(cwd,app.txt(job.start_tree),after,path,answer[job.tool_boundary..]);
    if count<=0 { return; }
    var inferred=job;
    let id=str(app.txt(job.codex.redirect_item));
    if cli_activity(app,inferred,id,"create_file",path,"done",now,0,0,job.tool_boundary,1,
                    ToolChange {created:true,add:count,..}) && same_directory(cwd,active_worktree_dir(app)) {
        schedule_git_refresh(app,now);
    }
}
