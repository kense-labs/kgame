namespace kwrok;
import gfx;
import kgpui;
import kgpui.macos;
import std;

let TERM_MENU_NODE:i64=84000000;
struct TerminalMenu {
    key:i64=0, x:f32=0, y:f32=0, context:bool=false,
    url:u8[:]=terminal_bytes.items[..0],
}
var term_menu=TerminalMenu {..};
fn close_terminal_menu() {
    terminal_bytes.free_slice(term_menu.url);
    term_menu=TerminalMenu {..};
}

// Only explicitly printed HTTP(S) destinations are available after the
// PTY parser consumes OSC. Never treat arbitrary terminal text as a path
// or a command. Use the same validation and punctuation rules as chat.
fn terminal_next_url(line:const u8[:],at:i64) -> Span {
    for a in at..line.len {
        if line[a]!='h' || !web_http(line[a..]) { continue; }
        if a>0 && (syntax_word(line[a-1]) || digit_byte(line[a-1]) || line[a-1]=='/' || line[a-1]=='@') { continue; }
        let b=chat_url_end(line,a,line.len);
        if b>a { return Span {a,b-a}; }
    }
    Span {line.len,0}
}
fn terminal_url_at(t:LivePty&,visual:i64,col:i64) -> u8[>..] {
    let total=terminal_reflow(t);
    if visual<0 || visual>=total || col<0 { return str(""); }
    var y=0;
    for row in 0..t.count+1 {
        if row<t.count {
            let rows=pty_row(t,row).wrap_count;
            if y+rows<=visual { y+=rows; continue; }
        }
        let line=terminal_line(t,row);
        var start=0;
        while y<visual {
            let next,width=terminal_segment(line,start,t.cols);
            start=next;
            y++;
        }
        let end,cells=terminal_segment(line,start,t.cols);
        if col>=cells || !kgpui::valid_utf8(line) { return str(""); }
        var x=0;
        var hit=start;
        while hit<end {
            let next,width=terminal_cluster(line,hit);
            if x+width>col { break; }
            x+=width;
            hit=next;
        }
        var link=terminal_next_url(line,0);
        while link.len>0 && link.start<=hit {
            let end=link.start+link.len;
            if end>hit { return str(line[link.start..end]); }
            link=terminal_next_url(line,end);
        }
        break;
    }
    str("")
}

fn terminal_system_url(dest:const u8[:]) -> bool {
    if !web_http(dest) || chat_link_kind(dest)!=1 || !macos::load_appkit() { return false; }
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    let url=macos::call(macos::cls("NSURL"),"URLWithString:",macos::string(dest));
    let ws=macos::get(macos::cls("NSWorkspace"),"sharedWorkspace");
    url!=0 && ws!=0 && macos::flag1(macos::system.msg,ws,macos::selector("openURL:"),url)!=0
}
fn terminal_open_link(app:AppState&,group:i64,system:bool,now:i64) -> bool {
    let url=str(term_menu.url);
    close_terminal_menu();
    if !web_http(url) || chat_link_kind(url)!=1 || !app.window_focused { return false; }
    if !system { return web_new(app,if group==PANE_LIMIT { app.focused_group } else { group },url,now); }
    if !terminal_system_url(url) {
        show_toast(app,tr(app.zh_locale,"无法打开链接","Could not open link"),true,now);
    }
    true
}
fn terminal_tool_pointer(app:AppState&,tree:kgpui::Tree&,e:gfx::Event,now:i64) -> bool {
    if e.button!=gfx::MOUSE_LEFT && e.button!=gfx::MOUSE_RIGHT { return false; }
    let id=tree.hit_target(kgpui::Point {e.x,e.y});
    let key=id-terminal_scroll_id(0);
    let i=terminal_index(app,key);
    if i<0 { return false; }
    let g=terminal_tool_group(app,key);
    let h=kgpui::scroll_handle(id);
    let screen=h.scroll_node(tree);
    if g<0 || screen<0 || tree.nodes[screen].parent<0 { return false; }
    let context=e.button==gfx::MOUSE_RIGHT || (e.mods & gfx::MOD_CTRL)!=0;
    let box=h.bounds(tree);
    var url:u8[>..]=[];
    if !context && kgpui::inside(box,e.x,e.y) {
        let visual=((e.y-box.y-h.offset(tree).y)/TERM_ROW_H) as! i64;
        let col=((e.x-box.x)/TERM_COL_W) as! i64;
        url=terminal_url_at(app.terminals[i],visual,col);
    }
    if !context && url.len==0 { return false; }
    close_terminal_menu();
    let pane=tree.nodes[tree.nodes[screen].parent].bounds;
    let x=clamp(e.x-pane.x,4.0,max(4.0,pane.w-212.0));
    let y=clamp(e.y-pane.y+3.0,4.0,max(4.0,pane.h-(if context { 110.0 } else { 134.0 })));
    term_menu=TerminalMenu {key:key,x:x,y:y,context:context,url:terminal_bytes.alloc_copy(url)};
    if !context && (e.mods & gfx::MOD_GUI)!=0 {
        return terminal_open_link(app,g,(e.mods & gfx::MOD_SHIFT)!=0,now);
    }
    // Keep a snapshot of the URL, not a borrowed view into a mutable ring.
    true
}
