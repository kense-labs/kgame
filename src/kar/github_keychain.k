namespace kgame;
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
    var missing = false;
    github_secret_result(op, account, token, missing)
}

fn github_secret_result(op: GitHubSecretOp, account: const u8[:], token: u8[>..]&, missing: bool&) -> bool {
    missing = false;
    if !kar_valid_id(account) || !github_load_security() { return false; }
    let pool = macos::pool_push(macos::system.push);
    defer macos::pool_pop(macos::system.pop, pool);
    // A v2 account keeps the service under which its item was originally
    // saved. Never copy a Keychain secret into a second item during upgrade.
    let service=if str_starts_with(account,str(v3_storage_slug(),"-")) { str(v3_storage_title()," GitHub") } else { str("Kgame GitHub") };
    let query = macos::get(macos::cls("NSMutableDictionary"), "dictionary");
    if query == 0 || !github_sec_set(query, "kSecClass", github_sec_symbol("kSecClassGenericPassword")) ||
        !github_sec_set(query, "kSecAttrService", macos::string(service)) ||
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
    let status = github_sec_read(github_security.read, query, data);
    missing = status == -25300; // errSecItemNotFound, distinct from a locked Keychain or denied access
    if status != 0 || data == 0 { return false; }
    defer macos::notify0(macos::system.msg, data, macos::selector("release"));
    let n = macos::get(data, "length");
    n > 0 && n <= 512 && ffi::bytes(macos::get(data, "bytes"), n as i64, token)
}

fn github_auth_path() -> u8[>..] {
    if github_auth_path_override.len > 0 { return str(github_auth_path_override); }
    kgame_projects_path_sibling("github_auth.json")
}

// Read again under a directory lock. The JSON itself is atomically replaced,
// so locking its old inode cannot protect a concurrent sign-in or refresh.
enum GitHubRecord { Missing, Owned, Other, Unreadable }
fn github_record(app: AppState&, path: const u8[:]) -> GitHubRecord {
    let kind = stat_kind(path, false);
    if kind == 0 { return GitHubRecord.Missing; }
    if kind != 1 || stat_size(path, false) > 65536 || (stat_mode(path, false) & 63) != 0 { return GitHubRecord.Unreadable; }
    var raw: u8[>..] = [];
    defer github_wipe(raw);
    if !read_file(path, raw) || !kgpui::valid_utf8(raw) { return GitHubRecord.Unreadable; }
    var nodes: json::Node[>..] = [];
    var decoded: u8[>..] = [];
    let root, err = json::parse(raw, nodes, decoded);
    if err.len > 0 || !root { return GitHubRecord.Unreadable; }
    let version, ok = json::as_i64(json::member(root, "version"));
    if !ok { return GitHubRecord.Unreadable; }
    if version == 2 {
        let key = kar_json_field(root, "keychain_id");
        if !kar_valid_id(key) { return GitHubRecord.Unreadable; }
        if str_eq(key, app.txt(app.github_account.keychain_id)) { return GitHubRecord.Owned; }
    } else if version == 1 && app.github_account.legacy {
        // Only an account actually loaded from v1 may migrate or remove it.
        let token = kar_json_field(root, "token");
        if github_token_syntax_ok(token) && str_eq(token, app.txt(app.github_account.token)) &&
           str_eq(kar_json_field(root, "login"), app.txt(app.github_account.login)) { return GitHubRecord.Owned; }
    }
    GitHubRecord.Other
}

fn github_remove_auth(app: AppState&) -> bool {
    let key = app.txt(app.github_account.keychain_id);
    if key.len == 0 && !app.github_account.legacy { return true; }
    let path = github_auth_path();
    let lock = kar_lock_reserved_turn(path_dirname(path));
    if lock < 0 { return false; }
    defer kar_unlock_fd(lock);
    let record = github_record(app, path);
    var empty: u8[>..] = [];
    let removed = key.len == 0 || github_secret(GitHubSecretOp.Delete, key, empty);
    let deleted = record != GitHubRecord.Owned || delete_file(path);
    removed && deleted && record != GitHubRecord.Unreadable
}

// The metadata file never contains a token. Commit it only after the
// Keychain write succeeds and roll back a new item on a failed commit.
fn save_github_auth(app: AppState&) -> bool {
    if !app.github_account.signed_in { return github_remove_auth(app); }
    let path = github_auth_path();
    let fresh = app.github_account.keychain_id.len == 0;
    let lock = kar_lock_reserved_turn(path_dirname(path));
    if lock < 0 { return false; }
    defer kar_unlock_fd(lock);
    let record = github_record(app, path);
    if fresh && !app.github_account.legacy {
        if record != GitHubRecord.Missing { return false; }
    } else if record != GitHubRecord.Owned { return false; }
    let key = if fresh { str("kgame-", random_seed(), "-", random_seed()) }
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
    if fresh {
        app.github_account.keychain_id = app.put_txt(key);
        app.github_account.legacy = false;
    }
    true
}

// A Keychain prompt can outlive a sign-in in a second window. Compare the
// complete v2 record under the same directory lock used for saving sessions.
fn github_drop_missing_reference(path: const u8[:], original: const u8[:]) {
    let lock = kar_lock_reserved_turn(path_dirname(path));
    if lock < 0 { return; }
    defer kar_unlock_fd(lock);
    if stat_kind(path, false) != 1 || stat_size(path, false) != original.len || (stat_mode(path, false) & 63) != 0 { return; }
    var current: u8[>..] = [];
    defer github_wipe(current);
    if read_file(path, current) && str_eq(current, original) { let _ = delete_file(path); }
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
    defer github_wipe(tok);
    if version == 2 {
        var missing = false;
        if !github_secret_result(GitHubSecretOp.Read, key, tok, missing) {
            if missing { github_drop_missing_reference(path, raw); }
            return;
        }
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
        legacy: version == 1,
        ..
    };
    app.forge_cfg.github_token = app.github_account.token;
    if github_expired(app) {
        let _ = github_clear_account(app);
    } else if version == 1 && !save_github_auth(app) {
        show_toast(app, tr(app.zh_locale, "未能迁移 GitHub 凭据，已保留原文件。请解锁钥匙串后重试。",
            "GitHub migration failed. The original file was preserved. Unlock Keychain and retry."), true, 0);
    }
}
