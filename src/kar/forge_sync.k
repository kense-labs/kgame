namespace kwrok;
import os;
import json;
import std;
import kgpui;

// Pure-K GitHub & Linear External Engineering Workflow Integration:
// - Stores optional tokens in `~/.kwrok/integrations.json` (0600) or imports GITHUB_TOKEN / LINEAR_API_KEY
// - Parses GitHub owner/repo from `git remote get-url origin`
// - Fetches GitHub Issues & PRs (via `gh` CLI or direct REST API via curl `-K`) and Linear Issues (GraphQL)
// - One-click creates an isolated Git worktree + seeds a Kar chat with the issue/PR spec
// - Creates/updates GitHub PRs and imports PR inline review comments directly into Kwork's DiffNote threads!

enum ForgeSource { GitHubIssue, GitHubPr, LinearIssue }

struct ForgeItem {
    source: ForgeSource = ForgeSource.GitHubIssue,
    number: i64 = 0,
    key: Span,      // e.g. "#42" or "ENG-123"
    title: Span,
    body: Span,
    state: Span,
    branch: Span,   // suggested branch or PR head ref
    url: Span,
    author: Span,
}

struct ForgeConfig {
    github_token: Span,
    linear_key: Span,
    github_repo: Span, // optional override "owner/name"
}

fn forge_config_path() -> u8[>..] {
    kwrok_projects_path_sibling("integrations.json")
}

fn load_forge_config(app: AppState&) {
    var tmp: u8[>..] = [];
    if env("GITHUB_TOKEN", tmp) && tmp.len > 0 { app.forge_cfg.github_token = app.put_txt(trim_slice(tmp)); }
    tmp.clear();
    if env("LINEAR_API_KEY", tmp) && tmp.len > 0 { app.forge_cfg.linear_key = app.put_txt(trim_slice(tmp)); }

    let path = forge_config_path();
    if stat_kind(path, false) != 1 || stat_size(path, false) > 65536 { return; }
    var raw: u8[>..] = [];
    if !read_file(path, raw) || !kgpui::valid_utf8(raw) { return; }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(raw, nodes, decoded);
    if err.len > 0 { return; }
    let gt = kar_json_field(root, "github_token");
    if gt.len > 0 { app.forge_cfg.github_token = app.put_txt(gt); }
    let lk = kar_json_field(root, "linear_key");
    if lk.len > 0 { app.forge_cfg.linear_key = app.put_txt(lk); }
    let gr = kar_json_field(root, "github_repo");
    if gr.len > 0 { app.forge_cfg.github_repo = app.put_txt(gr); }
}

fn save_forge_config(app: AppState&) -> bool {
    var out: u8[>..] = [];
    // A signed-in session belongs in Keychain, never in integrations.json.
    let token = if app.github_account.signed_in { "" } else { app.txt(app.forge_cfg.github_token) };
    out.append("{\n  \"github_token\": "); json::format_string(out, token);
    out.append(",\n  \"linear_key\": "); json::format_string(out, app.txt(app.forge_cfg.linear_key));
    out.append(",\n  \"github_repo\": "); json::format_string(out, app.txt(app.forge_cfg.github_repo));
    out.append("\n}\n");
    let path = forge_config_path();
    write_file_atomic(path, out) && chmod(path, 384)
}

fn forge_github_slug(slug: const u8[:]) -> bool {
    var slash = -1;
    for i in slug.len {
        let c = slug[i];
        if c == '/' {
            if slash >= 0 { return false; }
            slash = i;
        } else if !(c >= 'a' && c <= 'z') && !(c >= 'A' && c <= 'Z') &&
                  !(c >= '0' && c <= '9') && c != '-' && c != '_' && c != '.' { return false; }
    }
    slash > 0 && slash + 1 < slug.len && kar_valid_id(slug[..slash]) &&
        !str_eq(slug[slash+1..], ".") && !str_eq(slug[slash+1..], "..")
}

// Match the actual host before deriving the authenticated repository path.
fn forge_parse_github_remote(raw_url: const u8[:], out_slug: u8[>..]&) -> bool {
    out_slug.clear();
    let u = trim_slice(raw_url);
    var pos = -1;
    for prefix in ["git@github.com:", "ssh://git@github.com/", "ssh://github.com/", "https://github.com/", "git://github.com/"] {
        if str_starts_with(u, prefix) { pos = prefix.len; break; }
    }
    if pos < 0 { return false; }
    var slug = u[pos..];
    while slug.len > 0 && slug[slug.len - 1] == '/' { slug = slug[..slug.len - 1]; }
    if slug.len >= 4 && str_eq(slug[slug.len - 4..], ".git") { slug = slug[..slug.len - 4]; }
    if !forge_github_slug(slug) { return false; }
    out_slug.append(slug);
    true
}

fn forge_detect_github_repo(app: AppState&, dir: const u8[:], out_slug: u8[>..]&) -> bool {
    out_slug.clear();
    let ov = trim_slice(app.txt(app.forge_cfg.github_repo));
    if ov.len > 0 {
        if !forge_github_slug(ov) { return false; }
        out_slug.append(ov);
        return true;
    }
    if !is_dir(dir) { return false; }
    var o: u8[>..] = [];
    var e: u8[>..] = [];
    if run_cmd_sync(["/usr/bin/git", "remote", "get-url", "origin"], dir, o, e, 2000) != 0 { return false; }
    forge_parse_github_remote(o, out_slug)
}

fn forge_https_request(url: const u8[:], method: const u8[:], auth_header: const u8[:],
                       extra_header: const u8[:], body: const u8[:], out: u8[>..]&, err_out: u8[>..]&) -> bool {
    out.clear();
    err_out.clear();
    var tmp: u8[>..] = [];
    if !temp_dir(tmp) || tmp.len == 0 { tmp.append("/tmp"); }
    let stamp = time_ns();
    let body_path = str(tmp, "/kwork-forge-body-", getpid(), "-", stamp, ".json");
    defer {
        let _ = delete_file(body_path);
    }

    var cfg: u8[>..] = [];
    defer github_wipe(cfg);
    cfg.append("url = "); json::format_string(cfg, url); cfg.push('\n');
    cfg.append("request = "); json::format_string(cfg, method); cfg.push('\n');
    cfg.append("header = \"User-Agent: Kwork-Kar/0.3.0\"\n");
    cfg.append("header = \"Accept: application/vnd.github+json\"\n");
    if auth_header.len > 0 {
        cfg.append("header = "); json::format_string(cfg, auth_header); cfg.push('\n');
    }
    if extra_header.len > 0 {
        cfg.append("header = "); json::format_string(cfg, extra_header); cfg.push('\n');
    }
    if body.len > 0 {
        if !write_file_atomic(body_path, body) || !chmod(body_path, 384) {
            err_out.append("failed to write request body");
            return false;
        }
        cfg.append("header = \"Content-Type: application/json\"\n");
        cfg.append("data-binary = "); json::format_string(cfg, str("@", body_path)); cfg.push('\n');
    }
    // The auth header goes through stdin. Never materialize an authenticated
    // curl configuration in the temp directory or use the user's curlrc.
    let code = run_cmd_sync(["/usr/bin/curl", "-q", "-sS", "-f", "--max-time", "12", "-K", "-"], "", out, err_out, 14000, cfg);
    code == 0
}

// Parse GitHub issues or PRs JSON array into `app.forge_items` (also used directly in offline tests!)
fn forge_parse_github_items(app: AppState&, raw_json: const u8[:], is_pr: bool) -> i64 {
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(raw_json, nodes, decoded);
    if err.len > 0 || !root { return 0; }
    var added: i64 = 0;
    var c = root.first;
    while c && added < 40 {
        let num, ok_num = json::as_i64(json::member(c, "number"));
        if ok_num && num > 0 {
            let has_pr_field = json::member(c, "pull_request");
            if !is_pr && has_pr_field { c .= c.next; continue; }
            let title = kar_json_field(c, "title");
            let body = kar_json_field(c, "body");
            let state = kar_json_field(c, "state");
            let url = kar_json_field(c, "html_url");
            let url2 = if url.len > 0 { str(url) } else { str(kar_json_field(c, "url")) };
            let head = json::member(c, "head");
            var branch = if head { kar_json_field(head, "ref") } else { kar_json_field(c, "headRefName") };
            if branch.len == 0 {
                var slug: u8[>..] = [];
                sanitize_branch_slug(title, slug);
                branch = str(if is_pr { "gh/pr-" } else { "gh/issue-" }, num, if slug.len > 0 { str("-", slug[..min(slug.len, 28)]) } else { str("") });
            }
            let user = json::member(c, "user");
            let author = if user { kar_json_field(user, "login") } else { kar_json_field(json::member(c, "author"), "login") };
            app.forge_items.push(ForgeItem {
                source: if is_pr { ForgeSource.GitHubPr } else { ForgeSource.GitHubIssue },
                number: num,
                key: app.put_txt(str("#", num)),
                title: app.put_txt(title),
                body: app.put_txt(body[..min(body.len, 4096)]),
                state: app.put_txt(state),
                branch: app.put_txt(branch),
                url: app.put_txt(url2),
                author: app.put_txt(author),
            });
            added++;
        }
        c .= c.next;
    }
    added
}

// Parse Linear GraphQL response JSON into `app.forge_items`
fn forge_parse_linear_items(app: AppState&, raw_json: const u8[:]) -> i64 {
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(raw_json, nodes, decoded);
    if err.len > 0 || !root { return 0; }
    let issues = json::member(json::member(json::member(root, "data"), "issues"), "nodes");
    guard issues else { return 0; }
    var added: i64 = 0;
    var c = issues.first;
    while c && added < 40 {
        let ident = kar_json_field(c, "identifier");
        let title = kar_json_field(c, "title");
        if ident.len > 0 && title.len > 0 {
            let desc = kar_json_field(c, "description");
            let branch = kar_json_field(c, "branchName");
            let url = kar_json_field(c, "url");
            let st = kar_json_field(json::member(c, "state"), "name");
            let assignee = kar_json_field(json::member(c, "assignee"), "name");
            var eff_branch = str(branch);
            if eff_branch.len == 0 {
                var slug: u8[>..] = [];
                sanitize_branch_slug(ident, slug);
                eff_branch = str("linear/", slug);
            }
            app.forge_items.push(ForgeItem {
                source: ForgeSource.LinearIssue,
                number: added + 1,
                key: app.put_txt(ident),
                title: app.put_txt(title),
                body: app.put_txt(desc[..min(desc.len, 4096)]),
                state: app.put_txt(st),
                branch: app.put_txt(eff_branch),
                url: app.put_txt(url),
                author: app.put_txt(assignee),
            });
            added++;
        }
        c .= c.next;
    }
    added
}

fn forge_fetch_github(app: AppState&, dir: const u8[:], fetch_prs: bool, out_err: u8[>..]&) -> i64 {
    out_err.clear();
    var gh_bin: u8[>..] = [];
    if !app.github_account.signed_in && find_tool_in_path("gh", gh_bin) {
        let gh: const u8[:] = gh_bin[..];
        var o: u8[>..] = [];
        var e: u8[>..] = [];
        let code = if fetch_prs {
            run_cmd_sync([gh, "pr", "list", "--limit", "25", "--json", "number,title,body,state,headRefName,url,author"], dir, o, e, 10000)
        } else {
            run_cmd_sync([gh, "issue", "list", "--limit", "25", "--json", "number,title,body,state,url,author"], dir, o, e, 10000)
        };
        if code == 0 && o.len > 1 {
            return forge_parse_github_items(app, o, fetch_prs);
        }
    }
    var repo_slug: u8[>..] = [];
    if !forge_detect_github_repo(app, dir, repo_slug) {
        out_err.append("Could not detect GitHub repository from origin remote");
        return -1;
    }
    let endpoint = if fetch_prs {
        str("https://api.github.com/repos/", repo_slug, "/pulls?state=open&per_page=25")
    } else {
        str("https://api.github.com/repos/", repo_slug, "/issues?state=open&per_page=25")
    };
    let tok = app.txt(app.forge_cfg.github_token);
    let auth = if tok.len > 0 { str("Authorization: Bearer ", tok) } else { str("") };
    var body_out: u8[>..] = [];
    if !forge_https_request(endpoint, "GET", auth, "", "", body_out, out_err) { return -1; }
    forge_parse_github_items(app, body_out, fetch_prs)
}

fn forge_fetch_linear(app: AppState&, out_err: u8[>..]&) -> i64 {
    out_err.clear();
    let key = trim_slice(app.txt(app.forge_cfg.linear_key));
    if key.len == 0 {
        out_err.append("LINEAR_API_KEY not configured");
        return -1;
    }
    let query = "{\"query\":\"{ issues(first: 25, filter: { state: { type: { nin: [\\\"completed\\\", \\\"canceled\\\"] } } }) { nodes { identifier title description branchName url state { name } assignee { name } } } }\"}";
    var out: u8[>..] = [];
    if !forge_https_request("https://api.linear.app/graphql", "POST", str("Authorization: ", key), "", query, out, out_err) {
        return -1;
    }
    forge_parse_linear_items(app, out)
}

// One-click start a Forge Issue/PR: create isolated Git worktree + seed Kar chat with full issue spec!
fn forge_start_item(app: AppState&, item_idx: i64, now_ms: i64, out_wt_id: i64&) -> bool {
    out_wt_id = -1;
    if item_idx < 0 || item_idx >= app.forge_items.len { return false; }
    let item = app.forge_items[item_idx];
    let pi = find_project_idx(app, app.active_project_id);
    if pi < 0 { return false; }

    let branch = str(app.txt(item.branch));
    var prompt: u8[>..] = [];
    let kind_label = match item.source {
        GitHubIssue => "GitHub Issue",
        GitHubPr => "GitHub Pull Request",
        LinearIssue => "Linear Issue",
    };
    prompt.append(str("Work on ", kind_label, " ", app.txt(item.key), ": ", app.txt(item.title), "\n"));
    if item.url.len > 0 { prompt.append(str("URL: ", app.txt(item.url), "\n")); }
    if item.body.len > 0 { prompt.append("\nSpecification:\n"); prompt.append(app.txt(item.body)); prompt.push('\n'); }

    var tmp_sid: i64 = -1;
    var tmp_dir: u8[>..] = [];
    var tmp_br: u8[>..] = [];
    let wt_id = git_create_worktree_core(app, pi, branch, "", app.provider_cfg.active_backend, CreateFromTab.Name, now_ms, tmp_sid, tmp_dir, tmp_br);
    if wt_id <= 0 { return false; }
    out_wt_id = wt_id;
    // Populate draft in the new worktree's active chat so user can review & hit Enter (or auto-launch via CLI)
    let sid = active_session_id(app);
    let si = find_session_idx(app, sid);
    if si >= 0 {
        app.sessions[si].title = app.put_txt(str(app.txt(item.key), " ", app.txt(item.title)));
        app.sessions[si].custom_title = true;
        app.sessions[si].draft = app.put_txt(prompt);
        if sid == app.composer_session { editor_set(ED_COMPOSER, prompt); }
    }
    show_toast(app, tr(app.zh_locale, "已从外部工单创建工作树并注入上下文", "Created worktree and seeded ticket context"), false, now_ms);
    true
}

// Import GitHub PR inline review comments JSON directly into Kwork's DiffNote threads!
fn forge_import_pr_comments_json(app: AppState&, raw_json: const u8[:]) -> i64 {
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(raw_json, nodes, decoded);
    if err.len > 0 || !root { return 0; }
    var added: i64 = 0;
    var c = root.first;
    while c && added < 64 {
        let path = kar_json_field(c, "path");
        let body = kar_json_field(c, "body");
        let ln, has_ln = json::as_i64(json::member(c, "line"));
        let orig_ln, has_oln = json::as_i64(json::member(c, "original_line"));
        let line_num = if has_ln && ln > 0 { ln } else if has_oln && orig_ln > 0 { orig_ln } else { 1 };
        let side = kar_json_field(c, "side");
        let removed = str_eq(side, "LEFT");
        let author = kar_json_field(json::member(c, "user"), "login");
        if path.len > 0 && body.len > 0 {
            var file_idx: i64 = -1;
            for i in app.diff_files.len {
                if app.diff_files[i].worktree_id == app.active_worktree_id &&
                   str_eq(app.txt(app.diff_files[i].path), path) {
                    file_idx = i;
                    break;
                }
            }
            let note_text = if author.len > 0 { str("[PR @", author, "] ", body) } else { str("[PR] ", body) };
            let nid = alloc_id(app);
            app.diff_notes.push(DiffNote {
                removed: removed,
                owner: app.active_worktree_id,
                path: app.put_txt(path),
                parent_id: -1,
                end_line: line_num,
                id: nid,
                file_idx: file_idx,
                line_num: line_num,
                body: app.put_txt(note_text),
                sent: false,
                ..
            });
            added++;
        }
        c .= c.next;
    }
    if added > 0 { let _ = persist_review_notes(app); }
    added
}

fn forge_fetch_pr_comments(app: AppState&, dir: const u8[:], pr_number: i64, out_err: u8[>..]&) -> i64 {
    out_err.clear();
    if pr_number <= 0 { out_err.append("invalid PR number"); return -1; }
    var repo_slug: u8[>..] = [];
    if !forge_detect_github_repo(app, dir, repo_slug) {
        out_err.append("could not detect GitHub repository");
        return -1;
    }
    var gh_bin: u8[>..] = [];
    if !app.github_account.signed_in && find_tool_in_path("gh", gh_bin) {
        let gh: const u8[:] = gh_bin[..];
        var o: u8[>..] = [];
        var e: u8[>..] = [];
        let ep = str("repos/", repo_slug, "/pulls/", pr_number, "/comments");
        if run_cmd_sync([gh, "api", ep], dir, o, e, 10000) == 0 && o.len > 1 {
            return forge_import_pr_comments_json(app, o);
        }
    }
    let url = str("https://api.github.com/repos/", repo_slug, "/pulls/", pr_number, "/comments");
    let tok = app.txt(app.forge_cfg.github_token);
    let auth = if tok.len > 0 { str("Authorization: Bearer ", tok) } else { str("") };
    var out: u8[>..] = [];
    if !forge_https_request(url, "GET", auth, "", "", out, out_err) { return -1; }
    forge_import_pr_comments_json(app, out)
}

// Create or update a GitHub PR for the active worktree branch (explicit user/CLI invocation only).
fn forge_create_pr(app: AppState&, dir: const u8[:], title: const u8[:], body: const u8[:],
                   base_branch: const u8[:], out_url: u8[>..]&, out_err: u8[>..]&) -> bool {
    out_url.clear();
    out_err.clear();
    var head: u8[>..] = [];
    if !git_branch_for_dir(dir, head) || head.len == 0 {
        out_err.append("cannot create PR from detached HEAD");
        return false;
    }
    let eff_base = if base_branch.len > 0 { base_branch } else { "main" };
    let eff_title = if title.len > 0 { title } else { head[..] };

    var gh_bin: u8[>..] = [];
    if !app.github_account.signed_in && find_tool_in_path("gh", gh_bin) {
        let gh: const u8[:] = gh_bin[..];
        let hd: const u8[:] = head[..];
        var o: u8[>..] = [];
        var e: u8[>..] = [];
        let code = run_cmd_sync([gh, "pr", "create", "--base", eff_base, "--head", hd, "--title", eff_title, "--body", body], dir, o, e, 15000);
        if code == 0 {
            out_url.append(trim_slice(o));
            return true;
        }
        out_err.append(trim_slice(e));
        return false;
    }

    var repo_slug: u8[>..] = [];
    let tok = trim_slice(app.txt(app.forge_cfg.github_token));
    if tok.len == 0 || !forge_detect_github_repo(app, dir, repo_slug) {
        out_err.append("install `gh` CLI or configure GITHUB_TOKEN to create PRs");
        return false;
    }
    var payload: u8[>..] = [];
    payload.append("{\"title\":"); json::format_string(payload, eff_title);
    payload.append(",\"body\":"); json::format_string(payload, body);
    payload.append(",\"head\":"); json::format_string(payload, head);
    payload.append(",\"base\":"); json::format_string(payload, eff_base);
    payload.push('}');
    var resp: u8[>..] = [];
    if !forge_https_request(str("https://api.github.com/repos/", repo_slug, "/pulls"), "POST",
                            str("Authorization: Bearer ", tok), "", payload, resp, out_err) {
        return false;
    }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(resp, nodes, decoded);
    if err.len == 0 { out_url.append(kar_json_field(root, "html_url")); }
    out_url.len > 0
}
