namespace kwrok;
import kgpui;
import std;

fn settings_intelligence(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let zh=app.zh_locale;
    let wi=find_worktree_idx(app,app.active_worktree_id);
    let ready=wi>=0 && app.worktrees[wi].path.len>0;
    let current=ready && app.index_owner==app.active_worktree_id && app.index_dirs.len>0;
    let compact=width<390;
    // New directories enter the queue during a scan, so the total isn't known up front.
    let progress=if !ready { str(tr(zh,"打开工作树后即可索引本地文件路径。","Open a worktree to index local file paths.")) }
        else if !current { str(tr(zh,"当前工作树尚未建立文件索引。","This worktree has no file index yet.")) }
        else {
            let pending=max(0,app.index_dirs.len-app.index_next);
            if zh { str("文件 ",app.index_files.len," · 已扫描目录 ",app.index_next," · 待扫描目录 ",pending) }
            else { str("Files ",app.index_files.len," · Folders scanned ",app.index_next," · Pending ",pending) }
        };
    let _=ui.container(parent,settings_card(th).accessible(kgpui::Role.Group),"Worktree file index") { u,card =>
        let _=u.aria_description(card,progress);
        let _=u.container(card,setting_row(uid(),th,compact)) { v,row =>
            setting_text(v,row,tr(zh,"本地文件索引","Local file index"),progress,th,compact);
            if ready {
                settings_link(v,row,th,tr(zh,"刷新索引","Refresh index"),SET_REINDEX,"Refresh file index",ICON_REFRESH);
            }
        };
    };
}

// A restored counter may already be close to the largest representable value.
fn settings_add_tokens(total:i64,tokens:i64) -> i64 {
    total+min(max(0,tokens),9223372036854775807-total)
}

fn settings_usage(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let zh=app.zh_locale;
    let compact=width<390;
    let ready=find_worktree_idx(app,app.active_worktree_id)>=0;
    var chats=0;
    var received=0;
    var generated=0;
    if ready {
        for s in app.sessions {
            if s.worktree_id!=app.active_worktree_id { continue; }
            chats++;
            received=settings_add_tokens(received,s.tokens_in);
            generated=settings_add_tokens(generated,s.tokens_out);
        }
    }
    let total=settings_add_tokens(received,generated);
    let summary=if !ready { str(tr(zh,"打开工作树后即可查看本地用量。","Open a worktree to see local usage.")) }
        else if zh { str("已加载会话 ",chats,"（含归档） · 累计 ",total," tokens") }
        else { str("Loaded chats ",chats," (including archived) · Total tokens ",total) };
    let _=ui.container(parent,settings_card(th).accessible(kgpui::Role.Group),"Worktree token usage") { u,card =>
        let _=u.aria_description(card,summary);
        let _=u.container(card,setting_row(uid(),th)) { v,row =>
            setting_text(v,row,tr(zh,"当前工作树","Current worktree"),summary,th);
        };
        if ready {
            settings_divider(u,card,th);
            let _=u.container(card,setting_row(uid(),th)) { v,row =>
                let split=if zh { str("输入 ",received," · 输出 ",generated) }
                    else { str("Input ",received," · Output ",generated) };
                setting_text(v,row,split,tr(zh,"服务商未返回用量时，Kwork 会估算 token 数。",
                    "Kwork estimates token counts when the provider omits usage data."),th);
            };
        }
        settings_divider(u,card,th);
        let _=u.container(card,setting_row(uid(),th,compact)) { v,row =>
            setting_text(v,row,tr(zh,"套餐与账单","Plans and billing"),tr(zh,
                "套餐、剩余额度和账单由各模型服务商管理。",
                "Each model provider manages your plan, remaining quota and billing."),th,compact);
            settings_link(v,row,th,tr(zh,"模型设置","Model settings"),SET_MODELS,"Usage model settings");
        };
    };
}

fn settings_beta(ui:kgpui::Elements&,parent:i64,app:AppState&,th:Theme,width:f32) {
    let zh=app.zh_locale;
    let compact=width<410;
    let _=ui.container(parent,settings_card(th).accessible(kgpui::Role.Group),"Beta features") { u,card =>
        if find_worktree_idx(app,app.active_worktree_id)>=0 {
            let _=u.container(card,setting_row(uid(),th,compact)) { v,row =>
                setting_text(v,row,tr(zh,"浏览器批注","Browser annotations"),tr(zh,
                    "在内置浏览器中选取网页元素，添加批注并发送到对话。",
                    "Select a page element in the built-in browser and send an annotated snapshot to chat."),th,compact);
                settings_link(v,row,th,tr(zh,"打开浏览器","Open browser"),ACT_APPS_SELECT_BASE+4,"Beta browser annotations");
            };
            settings_divider(u,card,th);
        }
        let _=u.container(card,setting_row(uid(),th,compact)) { v,row =>
            setting_text(v,row,tr(zh,"命令行工具接入","CLI integrations"),tr(zh,
                "在模型设置中连接本机安装的 Claude Code、Codex 或 Grok Build。",
                "Connect an installed Claude Code, Codex or Grok Build CLI in model settings."),th,compact);
            settings_link(v,row,th,tr(zh,"模型设置","Model settings"),SET_MODELS,"Beta CLI settings");
        };
        settings_divider(u,card,th);
        let _=u.container(card,setting_row(uid(),th,compact)) { v,row =>
            let status=if !app.companion_running { tr(zh,"已停止","Stopped") }
                else if app.companion_lan_mode { tr(zh,"运行中 · 局域网可访问","Running · LAN access") }
                else { tr(zh,"运行中 · 仅限本机","Running · Local access only") };
            setting_text(v,row,tr(zh,"移动端 Web 伴侣","Mobile Web Companion"),status,th,compact);
            settings_link(v,row,th,tr(zh,"远程控制","Remote control"),SET_REMOTE,"Beta remote settings");
        };
    };
}
