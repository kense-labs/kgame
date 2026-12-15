namespace kwrok;
import ffi;
import kgpui;
import kgpui.desktop;
import kgpui.macos;
import std;

// Only the nonpersistent store created for this worktree may be cleared.
// Never substitute the system default or another worktree's profile.
fn web_option_store(app:AppState&,owner:i64) -> u64 {
    if owner<=0 || owner!=app.active_worktree_id { return 0; }
    var store:u64=0;
    for p in app.web_profiles { if p.owner==owner { store=p.store; break; } }
    for p in app.web_profiles { if p.owner!=owner && p.store==store { return 0; } }
    store
}

extern ptr fn web_remove_data(fp:u64,obj:u64,sel:u64,types:u64,since:u64,handler:u64);
struct WebCleared { owner:i64, cmd:i64 }
var web_cleared:WebCleared[>..<]=[];

export raw "kwork_web_data_cleared" fn web_data_cleared(callback:u64) {
    web_cleared.push(WebCleared {ffi::load_u64(callback+32) as! i64,ffi::load_u64(callback+40) as! i64});
}

fn web_data_type(types:u64,name:const u8[:]) -> bool {
    let symbol=ffi::dlsym(web_library,name);
    if symbol==0 || ffi::load_u64(symbol)==0 { return false; }
    macos::set_value(types,"addObject:",ffi::load_u64(symbol));
    true
}

fn web_clear_data(app:AppState&,cmd:i64) -> bool {
    let store=web_option_store(app,app.active_worktree_id);
    if store==0 || web_library==0 || web_flag(store,"isPersistent") { return false; }
    let types=macos::get(macos::cls("NSMutableSet"),"set");
    let since=macos::get(macos::cls("NSDate"),"distantPast");
    if types==0 || since==0 { return false; }
    if cmd==WEB_CLEAR_COOKIES {
        if !web_data_type(types,"WKWebsiteDataTypeCookies") { return false; }
    } else if cmd==WEB_CLEAR_CACHE {
        if !web_data_type(types,"WKWebsiteDataTypeDiskCache") || !web_data_type(types,"WKWebsiteDataTypeMemoryCache") ||
           !web_data_type(types,"WKWebsiteDataTypeFetchCache") { return false; }
    } else { return false; }
    var storage:u8[48]=[0;48];
    let handler=web_handler(storage,c_fn_ptr(web_data_cleared),app.active_worktree_id,cmd);
    if handler==0 { return false; }
    web_remove_data(macos::system.msg,store,macos::selector("removeDataOfTypes:modifiedSince:completionHandler:"),types,since,handler);
    true
}

// Snapshot completion runs on the main thread. Preserve the native NSImage
// for NSPasteboard without a TIFF/PNG round trip on the render path.
struct WebClipboardShot {
    serial:i64, owner:i64, tab:i64, view:u64, navigation:u64, changes:u64, deadline:i64,
    url:Span, submitted:bool=false, done:bool=false, image:u64=0,
}
var web_clipboard_shot=WebClipboardShot {..};

export raw "kwork_web_clipboard_image" fn web_clipboard_image(callback:u64,image:u64,error:u64) {
    let serial=ffi::load_u64(callback+40) as! i64;
    if web_clipboard_shot.serial!=serial || web_clipboard_shot.done { return; }
    if error==0 && image!=0 { web_clipboard_shot.image=macos::get(image,"retain"); }
    web_clipboard_shot.done=true;
}

fn web_start_clipboard_shot(page:WebTab,now:i64) -> bool {
    if web_clipboard_shot.serial!=0 || page.design.active { return false; }
    let board=macos::get(macos::cls("NSPasteboard"),"generalPasteboard");
    if board==0 { return false; }
    web_serial++;
    web_clipboard_shot=WebClipboardShot {serial:web_serial,owner:page.owner,tab:page.tab,view:page.view,
        navigation:page.navigation,changes:macos::get(board,"changeCount"),deadline:now+10000,url:page.url,..};
    true
}

fn web_cancel_clipboard_shot() -> bool {
    let shot=web_clipboard_shot;
    if shot.serial==0 { return false; }
    web_clipboard_shot=WebClipboardShot {..};
    if shot.image!=0 { macos::notify0(macos::system.msg,shot.image,macos::selector("release")); }
    true
}

fn web_shot_current(app:AppState&,shot:WebClipboardShot,changes:u64) -> bool {
    let i=current_web(app);
    if i<0 || shot.owner!=app.active_worktree_id || changes!=shot.changes { return false; }
    let page=app.web_tabs[i];
    page.tab==shot.tab && page.owner==shot.owner && page.view==shot.view && page.navigation==shot.navigation &&
        page.url==shot.url && !page.more && !page.pending && !page.loading && !page.failed && !page.design.active
}

// The More menu temporarily hides WKWebView. Submit only after the next
// visible layout, then validate both the live document and pasteboard again.
fn web_poll_clipboard_shot(app:AppState&,now:i64) -> bool {
    let shot=web_clipboard_shot;
    if shot.serial==0 { return false; }
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    let board=macos::get(macos::cls("NSPasteboard"),"generalPasteboard");
    if !web_shot_current(app,shot,macos::get(board,"changeCount")) {
        let _=web_cancel_clipboard_shot();
        return false;
    }
    let page=app.web_tabs[current_web(app)];
    var copied=false;
    if now<shot.deadline && board!=0 && web_same_document(app,page) {
        if !shot.submitted {
            if !page.visible || web_blocked(app) { return false; }
            var storage:u8[48]=[0;48];
            let handler=web_handler(storage,c_fn_ptr(web_clipboard_image),page.tab,shot.serial);
            if handler!=0 {
                web_clipboard_shot.submitted=true;
                let _=macos::pair(page.view,"takeSnapshotWithConfiguration:completionHandler:",0,handler);
                return false;
            }
        } else if page.visible && !web_blocked(app) {
            if !shot.done { return false; }
            if shot.image!=0 {
                let images=macos::call(macos::cls("NSArray"),"arrayWithObject:",shot.image);
                if images!=0 {
                    let _=macos::get(board,"clearContents");
                    copied=macos::flag1(macos::system.msg,board,macos::selector("writeObjects:"),images)!=0;
                }
            }
        }
    }
    let _=web_cancel_clipboard_shot();
    show_toast(app,if copied { tr(app.zh_locale,"截图已复制到剪贴板","Screenshot copied to clipboard") }
        else { tr(app.zh_locale,"未能复制截图，请重试","Could not copy screenshot. Try again.") },!copied,now);
    true
}

fn web_option_poll(app:AppState&,now:i64) -> bool {
    var changed=false;
    let zh=app.zh_locale;
    for result in web_cleared {
        if result.owner!=app.active_worktree_id { continue; }
        show_toast(app,if result.cmd==WEB_CLEAR_COOKIES { tr(zh,"已清除 Cookie","Cookies cleared") }
            else { tr(zh,"已清除缓存","Cache cleared") },false,now);
        changed=true;
    }
    web_cleared.clear();
    web_poll_clipboard_shot(app,now) || changed
}

fn web_option_action(app:AppState&,i:i64,cmd:i64,now:i64) -> bool {
    if i<0 || i>=app.web_tabs.len || i!=current_web(app) || app.active_worktree_id<=0 ||
       app.web_tabs[i].owner!=app.active_worktree_id || find_worktree_idx(app,app.active_worktree_id)<0 { return false; }
    let page=app.web_tabs[i];
    let zh=app.zh_locale;
    if cmd==WEB_CLEAR_HISTORY {
        web_forget(app.web_history,page.owner);
        web_forget(app.web_closed,page.owner);
        show_toast(app,tr(zh,"已清除浏览历史记录","Browsing history cleared"),false,now);
        return true;
    }
    let clear=cmd==WEB_CLEAR_COOKIES || cmd==WEB_CLEAR_CACHE;
    if !clear && cmd!=WEB_CAPTURE && cmd!=WEB_COPY_URL { return false; }
    if !app.web_enabled || (!clear && (page.view==0 || page.url.len==0)) || !macos::load_appkit() {
        show_toast(app,tr(zh,"当前没有可用的浏览器页面","No browser page is available"),true,now);
        return true;
    }
    let pool=macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop,pool);
    if clear {
        if !web_clear_data(app,cmd) {
            show_toast(app,tr(zh,"无法清除此工作树的网站数据","Could not clear site data for this worktree"),true,now);
        }
    } else if !web_same_document(app,page) {
        show_toast(app,tr(zh,"请等待页面加载完成","Wait for the page to finish loading"),true,now);
    } else if cmd==WEB_CAPTURE {
        if !web_start_clipboard_shot(page,now) {
            show_toast(app,tr(zh,"暂时无法截图，请重试","Could not capture the page. Try again."),true,now);
        }
    } else {
        let url=macos::get(page.view,"URL");
        var text=web_string(macos::get(url,"absoluteString"));
        let copied=text.len>0 && text.len<=desktop::CLIPBOARD_LIMIT && kgpui::clipboard_text_valid(text) &&
            desktop::exchange_clipboard(true,text);
        show_toast(app,if copied { tr(zh,"URL 已复制","URL copied") } else { tr(zh,"复制 URL 失败","Could not copy URL") },!copied,now);
    }
    true
}
