namespace kwrok;
import os;
import std;

// Headless Pure-K Kar + Kwrok CLI:
//   kwrok --cli status
//   kwrok --cli providers
//   kwrok --cli worktree list
//   kwrok --cli worktree create <name> [prompt]
//   kwrok --cli serve [port]

fn out_line(s: const u8[:]) {
    write_stdout(s);
    write_stdout("\n");
}

fn run_cli(start_idx: i64) -> i32 {
    let argv = args();
    if start_idx >= argv.len {
        out_line("Kwork v0.3.0 (Pure K Kar Engine + KGPUI v1.0.0)");
        out_line("Usage:");
        out_line("  kwrok --cli status");
        out_line("  kwrok --cli providers");
        out_line("  kwrok --cli worktree list");
        out_line("  kwrok --cli worktree create <name> [prompt]");
        out_line("  kwrok --cli serve [port]");
        out_line("  kwrok --smoke");
        out_line("  kwrok --screenshot <scene> <out.png> [width height]");
        return 0;
    }

    let cmd = str(argv[start_idx]);
    let arg1: u8[>..] = if start_idx + 1 < argv.len { str(argv[start_idx + 1]) } else { str("") };
    let arg2: u8[>..] = if start_idx + 2 < argv.len { str(argv[start_idx + 2]) } else { str("") };
    let arg3: u8[>..] = if start_idx + 3 < argv.len { str(argv[start_idx + 3]) } else { str("") };
    var app = AppState { .. };
    init_editors();
    hydrate_real_workspace(app, 0, false);

    if str_eq(cmd, "status") {
        out_line("Kwork v0.3.0 — Pure K Kar Engine + KGPUI Native Metal");
        out_line(str("  Kar Store: ", app.txt(app.kar_store_dir), " (", app.kar_total_chats, " chats)"));
        out_line(str("  Projects:  ", app.projects.len));
        out_line(str("  Worktrees: ", app.worktrees.len));
        out_line(str("  Sessions:  ", app.sessions.len));
        out_line(str("  Changes:   ", app.diff_files.len));
        out_line(str("  Ports:     ", app.ports.len));
        return 0;
    }

    if str_eq(cmd, "providers") || str_eq(cmd, "agents") {
        out_line("Detected Real AI Providers & Local CLIs:");
        for rt in app.runtimes {
            out_line(str("  [", if rt.available { "READY" } else { "  -  " }, "] ", app.txt(rt.name), " — ", app.txt(rt.detail)));
        }
        return 0;
    }

    if str_eq(cmd, "worktree") {
        let sub = if arg1.len > 0 { arg1 } else { "list" };
        if str_eq(sub, "list") {
            for w in app.worktrees {
                out_line(str("  [", w.id, "] ", app.txt(w.name), " (", app.txt(w.branch), ") primary=", w.is_primary, " changed=", w.changed_files, " path=", app.txt(w.path)));
            }
            return 0;
        }
        if str_eq(sub, "create") {
            let name = if arg2.len > 0 { arg2 } else { "cli-task" };
            let id = git_create_worktree_real(app, 0, name, arg3, app.provider_cfg.active_backend, 0);
            out_line(str("Created worktree id=", id, " name=", name));
            return if id > 0 { 0 } else { 1 };
        }
        out_line(str("Unknown worktree subcommand: ", sub));
        return 1;
    }

    if str_eq(cmd, "serve") {
        if arg1.len > 0 {
            let port = parse_i64_prefix(arg1);
            if port > 0 && port < 65536 { app.companion_port = port; }
        }
        companion_toggle(app, 0);
        if !app.companion_running {
            out_line(str("Failed to start companion server on port ", app.companion_port));
            return 1;
        }
        out_line(str("Kwork Mobile Companion listening on ", app.txt(app.companion_url)));
        for _ in 0..200 {
            companion_poll_once(app);
            sleep_ms(25);
        }
        companion_toggle(app, 0);
        return 0;
    }

    out_line(str("Unknown --cli command: ", cmd));
    1
}
