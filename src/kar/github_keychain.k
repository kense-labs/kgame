namespace kwrok;
import ffi;
import os;
import std;
import json;
import kgpui;
import kgpui.macos;

// Security.framework is loaded lazily. A cold launch with no local session
// must not query the user's Keychain, network or GitHub CLI.
struct GitHubSecurity {
    lib: u64,
    add: u64,
    read: u64,
    remove: u64,
}
var github_security = GitHubSecurity { .. };
extern ptr fn github_sec_add(fp: u64, query: u64, result: u64) -> i32;
extern ptr fn github_sec_read(fp: u64, query: u64, result: u64&) -> i32;
extern ptr fn github_sec_delete(fp: u64, query: u64) -> i32;

fn github_load_security() -> bool {
    if !macos::load_appkit() { return false; }
    if github_security.lib == 0 {
        let lib = ffi::dlopen("/System/Library/Frameworks/Security.framework/Security");
        if lib == 0 { return false; }
        github_security = GitHubSecurity { lib, ffi::dlsym(lib, "SecItemAdd"),
            ffi::dlsym(lib, "SecItemCopyMatching"), ffi::dlsym(lib, "SecItemDelete") };
    }
    github_security.add != 0 && github_security.read != 0 && github_security.remove != 0
}

fn github_sec_symbol(name: const u8[:]) -> u64 {
    let addr = ffi::dlsym(github_security.lib, name);
    if addr == 0 { return 0; }
    ffi::load_u64(addr)
}

fn github_sec_set(query: u64, name: const u8[:], value: u64) -> bool {
    let key = github_sec_symbol(name);
    if key == 0 || value == 0 { return false; }
    let _ = macos::pair(query, "setObject:forKey:", value, key);
    true
}

enum GitHubSecretOp { Add, Read, Delete }
fn github_secret(op: GitHubSecretOp, account: const u8[:], token: u8[>..]&) -> bool {
    if !kar_valid_id(account) || !github_load_security() { return false; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);
    let query = macos::get(macos::cls("NSMutableDictionary"), "dictionary");
    if query == 0 || !github_sec_set(query, "kSecClass", github_sec_symbol("kSecClassGenericPassword")) ||
        !github_sec_set(query, "kSecAttrService", macos::string("Kwork GitHub")) ||
        !github_sec_set(query, "kSecAttrAccount", macos::string(account)) { return false; }

    if op == GitHubSecretOp.Delete {
        let rc = github_sec_delete(github_security.remove, query);
        return rc == 0 || rc == -25300; // errSecItemNotFound
    }
    if op == GitHubSecretOp.Add {
        return github_token_syntax_ok(token) && github_sec_set(query, "kSecValueData", macos::data(token)) &&
            github_sec_add(github_security.add, query, 0) == 0;
    }
    token.clear();
    if !github_sec_set(query, "kSecReturnData", macos::call(macos::cls("NSNumber"), "numberWithBool:", 1)) { return false; }
    var data: u64 = 0;
    if github_sec_read(github_security.read, query, data) != 0 || data == 0 { return false; }
    defer macos::notify0(macos::system.msg, data, macos::selector("release"));
    let n = macos::get(data, "length");
    n > 0 && n <= 512 && ffi::bytes(macos::get(data, "bytes"), n as i64, token)
}

fn github_auth_path() -> u8[>..] {
    if github_auth_path_override.len > 0 { return str(github_auth_path_override); }
    kwrok_projects_path_sibling("github_auth.json")
}

fn github_remove_auth(app: AppState&) -> bool {
    let key = app.txt(app.github_account.keychain_id);
    var empty: u8[>..] = [];
    let removed = key.len == 0 || github_secret(GitHubSecretOp.Delete, key, empty);
    let path = github_auth_path();
    let kind = stat_kind(path, false);
    let deleted = kind == 0 || (kind == 1 && delete_file(path));
    removed && deleted
}

// The metadata file never contains a token. Commit it only after the
// Keychain write succeeds and roll back a new item on a failed commit.
fn save_github_auth(app: AppState&) -> bool {
    if !app.github_account.signed_in { return github_remove_auth(app); }
    let path = github_auth_path();
    let fresh = app.github_account.keychain_id.len == 0;
    let key = if fresh { str("kwork-", random_seed(), "-", random_seed()) }
        else { str(app.txt(app.github_account.keychain_id)) };
    if fresh {
        var token = str(app.txt(app.github_account.token));
        if !github_secret(GitHubSecretOp.Add, key, token) { return false; }
    }
    var out: u8[>..] = [];
    out.append("{\n  \"version\": 2");
    out.append(",\n  \"keychain_id\": "); json::format_string(out, key);
    out.append(",\n  \"login\": "); json::format_string(out, app.txt(app.github_account.login));
    out.append(",\n  \"name\": "); json::format_string(out, app.txt(app.github_account.name));
    out.append(",\n  \"email\": "); json::format_string(out, app.txt(app.github_account.email));
    out.append(",\n  \"avatar_url\": "); json::format_string(out, app.txt(app.github_account.avatar_url));
    out.append(",\n  \"plan\": "); json::format_string(out, app.txt(app.github_account.plan));
    out.append(",\n  \"source\": "); json::format_string(out, app.txt(app.github_account.source));
    out.append(",\n  \"public_repos\": "); json::format_int(out, app.github_account.public_repos);
    out.append(",\n  \"verified_at\": "); json::format_int(out, app.github_account.verified_at);
    out.append(",\n  \"expires_at\": "); json::format_int(out, app.github_account.expires_at);
    out.append("\n}\n");
    let tmp = str(path, ".", random_seed());
    defer { let _ = delete_file(tmp); }
    if !write_file_atomic(tmp, out) || !chmod(tmp, 384) || !rename_file(tmp, path) {
        if fresh {
            var empty: u8[>..] = [];
            let _ = github_secret(GitHubSecretOp.Delete, key, empty);
        }
        return false;
    }
    if fresh { app.github_account.keychain_id = app.put_txt(key); }
    true
}

fn load_github_auth(app: AppState&) {
    let path = github_auth_path();
    if stat_kind(path, false) != 1 || stat_size(path, false) > 65536 || (stat_mode(path, false) & 63) != 0 { return; }
    var raw: u8[>..] = [];
    if !read_file(path, raw) || !kgpui::valid_utf8(raw) { return; }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(raw, nodes, decoded);
    if err.len > 0 || !root { return; }
    let version, ok = json::as_i64(json::member(root, "version"));
    let login = kar_json_field(root, "login");
    if !ok || (version != 1 && version != 2) || !kar_valid_id(login) { return; }
    let key = if version == 2 { kar_json_field(root, "keychain_id") } else { str("") };
    let expires, has_expiry = json::as_i64(json::member(root, "expires_at"));
    var tok: u8[>..] = [];
    if version == 2 {
        if !github_secret(GitHubSecretOp.Read, key, tok) { return; }
    } else {
        // Migrate only the prior, owner-only format. Never fall back to
        // a plaintext token on a failed read of the current format.
        tok.append(kar_json_field(root, "token"));
    }
    if !github_token_syntax_ok(tok) { return; }
    let repos, ok_repos = json::as_i64(json::member(root, "public_repos"));
    let verified, ok_ver = json::as_i64(json::member(root, "verified_at"));
    app.github_account = GitHubAccount {
        signed_in: true, login: app.put_txt(login),
        name: app.put_txt(kar_json_field(root, "name")),
        email: app.put_txt(kar_json_field(root, "email")),
        avatar_url: app.put_txt(kar_json_field(root, "avatar_url")),
        html_url: app.put_txt(str("https://github.com/", login)),
        plan: app.put_txt(kar_json_field(root, "plan")),
        source: app.put_txt(kar_json_field(root, "source")),
        token: app.put_txt(tok),
        public_repos: if ok_repos && repos >= 0 { repos } else { 0 },
        verified_at: if ok_ver { verified } else { 0 },
        expires_at: if has_expiry { expires } else { 0 },
        keychain_id: app.put_txt(key),
        ..
    };
    app.forge_cfg.github_token = app.github_account.token;
    if github_expired(app) {
        let _ = github_clear_account(app);
    } else if version == 1 && !save_github_auth(app) {
        let deleted = delete_file(path);
        show_toast(app, if deleted { tr(app.zh_locale, "钥匙串不可用，仅本次登录", "Keychain unavailable. Signed in for this session only.") }
            else { tr(app.zh_locale, "无法迁移旧版 GitHub 凭据", "Could not migrate the previous GitHub credential.") }, true, 0);
    }
}
