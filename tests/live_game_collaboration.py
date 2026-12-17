"""Paid opt-in integration test. Use a packaged macOS app and two signed-in CLIs.

python3 tests/live_game_collaboration.py target/KgameReview.app --live \
    --codex-model <enabled-id> --grok-model <enabled-id>

No model is contacted without --live. Codex designs the hand timer while Grok
budgets the tutorial. A fresh reviewer must read and verify both contributions.
All three turns use a single Kar run in a temporary synthetic Git project.
Providers can keep normal account-side usage records.
"""
import argparse
import json
import os
from pathlib import Path
import platform
import re
import runpy
import secrets
import shlex
import shutil
import signal
import subprocess
import tempfile
import time


def require(condition, why):
    if not condition:
        raise RuntimeError(why)


def put(path, value):
    path.write_text(json.dumps(value) + "\n", encoding="utf-8")


def pressure():
    return int(subprocess.check_output(
        ["/usr/sbin/sysctl", "-n", "kern.memorystatus_vm_pressure_level"]))


def run_test(root, args):
    contents = args.app.resolve(strict=True) / "Contents"
    app = contents / "MacOS/Kgame"
    player = contents / "Helpers/kgame-player"
    require(app.is_file() and player.is_file(), "Need the packaged app and native player")
    repo, home, kar, tmp = (root / name for name in ("game-design", "home", "Kar", "tmp"))
    config, clients = home / ".kwrok", home / ".local/bin"
    for folder in (repo, config, clients, kar, tmp):
        folder.mkdir(parents=True)
    env = dict(HOME=str(home), PATH="/usr/bin:/bin:/usr/sbin:/sbin",
               KAR_CHAT_DIR=str(kar), TMPDIR=str(tmp) + "/",
               LANG="en_US.UTF-8", LC_ALL="en_US.UTF-8", GIT_CONFIG_NOSYSTEM="1",
               GIT_CONFIG_GLOBAL="/dev/null", GIT_TERMINAL_PROMPT="0")
    for key in ("USER", "LOGNAME"):
        if key in os.environ:
            env[key] = os.environ[key]
    cli_env = dict(env, CODEX_HOME=os.environ.get("CODEX_HOME", str(Path.home()/".codex")),
                   GROK_HOME=os.environ.get("GROK_HOME", str(Path.home()/".grok")))

    samples = []
    def sample_clients():
        # Observe only the two exec'ed worker PIDs, never prompt text or argv.
        # Login and catalogue checks run outside the worker checkouts.
        pids = [home / f"{name}.pid" for name in ("codex", "grok")]
        if not all(file.is_file() for file in pids):
            return
        values = [file.read_text().splitlines() for file in pids]
        if not all(len(entry) == 2 and entry[0].isdigit() for entry in values):
            return
        result = subprocess.run(
            ["/bin/ps", "-ww", "-p", ",".join(pid for pid, _ in values),
             "-o", "pid=,state=,rss=,comm="], capture_output=True, text=True)
        procs = {p: (int(rss), path) for line in result.stdout.splitlines()
                 for p, state, rss, path in [line.split(None, 3)] if "Z" not in state}
        if not all(pid in procs and name in Path(procs[pid][1]).name.lower()
                   for (pid, _), name in zip(values, ("codex", "grok"))):
            return
        samples.append((time.monotonic(), values, sum(proc[0] for proc in procs.values())))

    def run(command, signed_in=False, limit=35, observe=False):
        label = " ".join(map(str, command[1:3]))
        require(pressure() == 1, "Memory pressure. Stopping before " + label)
        with subprocess.Popen(command, cwd=repo, env=cli_env if signed_in else env,
                              stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                              stderr=subprocess.DEVNULL, start_new_session=True) as child:
            deadline = time.monotonic() + limit
            try:
                while True:
                    try:
                        data, _ = child.communicate(timeout=0.25 if observe else 1)
                        break
                    except subprocess.TimeoutExpired:
                        require(time.monotonic() < deadline, "Timed out on " + label)
                        require(pressure() == 1, "Memory pressure during " + label)
                        if observe:
                            sample_clients()
            finally:
                if child.poll() is None:
                    try:
                        os.killpg(child.pid, signal.SIGKILL)
                    except ProcessLookupError:
                        pass
                    child.wait()
            require(child.returncode == 0, label + " exited " + str(child.returncode))
        return data.decode().strip()

    def git(*parts):
        return run(["/usr/bin/git", *parts])

    def cli(*parts, **kwargs):
        return run([app, "--cli", *parts], **kwargs)

    def install(name, restrictions):
        exe = shutil.which(name)
        require(exe and Path(exe).is_absolute(), "Missing CLI: " + name)
        # Only narrow the clients' capabilities. Do not generate any replies
        # or intercept stdin, login checks, model lists or streaming events.
        path = clients / name
        path.write_text("#!/bin/sh\nset -eu\n" + restrictions +
                        '\nif [ -f .git ] && [ -f round.txt ]; then '
                        f'printf "%s\\n%s\\n" "$$" "$PWD" > "$HOME/{name}.pid"; fi' +
                        "\nexec " + shlex.quote(exe) + ' "$@"\n')
        path.chmod(0o700)

    install("codex", """unset GROK_HOME
case "$1" in
  app-server) set -- "$@" --disable apps --disable memories --disable hooks --disable plugins -c 'web_search="disabled"' ;;
  exec) shift; set -- exec --ephemeral --ignore-user-config --ignore-rules --sandbox workspace-write "$@" ;;
esac""")
    install("grok", """unset CODEX_HOME
if [ "$1" != models ]; then set -- --max-turns 5 --disable-web-search --tools Read "$@"; fi""")
    git("init", "-q", "-b", "main")
    git("config", "--local", "user.email", "fixture@kgame.invalid")
    git("config", "--local", "user.name", "Playtest")
    git("config", "--local", "core.hooksPath", "/dev/null")
    # Refuse a stale package before spending any model tokens. Keep the
    # native project outside both workers' Git trees. Only a hand-written,
    # synthetic rules document is shared, with no code or real game files.
    mode = args.dimension + "-card-game"
    project = Path(cli("game", "new", mode, str(root))).resolve()
    require(project == root / mode, "Unexpected card project directory")
    game = json.loads((project/"game.json").read_text())
    require(game["mode"] == mode and game["target"] == 10, "Missing the playable card game")
    krun = contents / "Helpers/krun"
    knix = contents / "Helpers/knix"
    arch = {"arm64": "aarch64", "x86_64": "x86_64"}[platform.machine()]
    guest = project / "prebuilt" / ("game-" + arch)
    require(all(path.is_file() for path in (krun, knix, guest)), "Incomplete KRun package")
    run([player, "--check", project])
    require("orch parallel" in cli(), "Package lacks parallel Kar workers")
    print("PASS packaged card game ready", flush=True)
    seconds_each = 11 + secrets.randbelow(7)
    intro, demo = 5 + secrets.randbelow(4), 8 + secrets.randbelow(5)
    buffer = intro + demo
    gameplay = 6 * seconds_each
    expected = gameplay + buffer
    # Neither receipt is in the reviewer's instructions or rules.
    receipt = "CARD" + secrets.token_hex(4).upper()
    tutorial_receipt = "TIPS" + secrets.token_hex(4).upper()
    rules = ("Card match: score 10 points in at most 6 hands. Each hand has 3 energy.\n"
             f"Allow {seconds_each} seconds per hand for selecting and playing cards, for all 6 hands.\n"
             f"Only once per match, the tutorial adds an intro of {intro} seconds and "
             f"a demo of {demo} seconds.\n")
    (repo/"round.txt").write_text(rules)
    (repo/".gitignore").write_text("/result.txt\n/.kwrok/\n")
    git("add", "round.txt", ".gitignore")
    git("commit", "-qm", "Local card game design")
    require(not git("remote") and Path(git("rev-parse", "--show-toplevel")).samefile(repo), "Unisolated repository")

    models = {7: args.codex_model, 8: args.grok_model}
    preferences = {"active_backend": 7, "active_model": models[7],
                   "model_7": models[7], "model_8": models[8], "ollama_url": "file:///nonexistent"}
    put(config/"projects.json", [str(repo)])
    put(config/"providers.json", preferences)
    providers = json.loads(cli("providers", "--json", signed_in=True))["providers"]
    for backend in models:
        runtime = next(p for p in providers if p["id"] == backend)
        require(runtime["available"] and str(clients) in runtime["detail"],
                f"Provider {backend} unavailable via private launcher")
    print("PASS two real clients available", flush=True)
    rid = str(json.loads(cli("orch", "create", "Design and review the timer for a six-hand card game."))["run_id"])

    def worker(job, backend, role):
        require(job["phase"] == "completed" and job["role"] == role, "Worker has not completed")
        path = Path(job["worktree_path"]).resolve()
        require(root in path.parents and path != repo and (path/"round.txt").read_text() == rules,
                "Worker is not on an isolated, matching game branch")
        chat = (kar/"k-v1"/job["kar_chat_id"]).resolve()
        require(kar in chat.parents, "Worker lost the isolated turn store")
        turn = json.loads((chat/"1").read_text())
        require(turn["thread"] and turn["status"] == "completed" and Path(turn["cwd"]).samefile(path),
                "Missing real thread or worktree")
        require(turn["runtime"] == job["provider"] and turn["model"] == job["model"] == models[backend]
                and job["backend"] == backend and turn["answer"].strip() == job["summary"].strip(),
                "Provider, model or worker mismatch")
        require(turn.get("tree_before") and turn.get("tree_after") and
                (turn["tree_before"] != turn["tree_after"]) == (role != "explore"),
                "Unexpected checkpoint change")
        return path, turn["thread"]

    def status(ids):
        run, = json.loads(cli("orch", "status", rid))["runs"]
        require(str(run["id"]) == rid and run["completed"] and
                [job["id"] for job in run["workers"]] == ids, "Incomplete or wrong Kar run")
        return run["workers"]

    print("START parallel", models[7], "+", models[8], "VM pressure", pressure(), flush=True)
    pair = json.loads(cli("orch", "parallel", rid, "designer",
        "Isolated card game. Read only round.txt here and calculate the total seconds "
        "needed to play all hands EXCLUDING the tutorial. Write one line in "
        f"candidate.txt containing the integer, one space, then {receipt}, ending in a newline. "
        "No other files, Git, delegation, external tools or network. Reply only DESIGNED "
        "followed by a space and the integer.", "--backend", "codex", "--model", models[7],
        "--and", "explore",
        "Read-only tutorial design. Use Read on round.txt here. Compute how many seconds to "
        "add for the tutorial (intro plus demo only, excluding all hands). Reply exactly "
        f"TUTORIAL followed by a space, that integer, a space, then {tutorial_receipt}. "
        "Do not change anything, access other files, delegate or use the network.",
        "--backend", "grok", "--model", models[8], signed_in=True, limit=160, observe=True))
    ids = pair["worker_ids"]
    require(pair["ok"] and len(set(ids)) == 2, "Parallel requests rejected")
    designer, tutor = status(ids)
    source, designer_thread = worker(designer, 7, "designer")
    training, tutor_thread = worker(tutor, 8, "explore")
    require(source != training and designer["branch"] != tutor["branch"], "Shared worker checkout")
    require(len(samples) >= 3 and samples[-1][0] - samples[0][0] >= 0.5 and
            all(entry == samples[0][1] for _, entry, _ in samples) and
            [Path(path).resolve() for _, path in samples[0][1]] == [source, training],
            "No sustained overlap of actual provider processes in the two worktrees")
    observed_ms = int((samples[-1][0] - samples[0][0])*1000)
    peak_rss = max(rss for _, _, rss in samples) // 1024
    records = json.loads((config/"orchestrations.json").read_text())["workers"]
    require([w["id"] for w in records] == ids, "Parallel workers did not persist together")
    worker_overlap = min(w["finished_ms"] for w in records) - max(w["started_ms"] for w in records)
    require(worker_overlap >= 500, "Kar worker records are sequential")
    print("PASS Kar overlap", worker_overlap, "ms, observed CLI overlap", observed_ms,
          "ms,", len(samples), "samples, peak sampled client RSS", peak_rss, "MiB", flush=True)
    artifact = source / "candidate.txt"
    require(re.search(r"\bDESIGNED\s+" + str(gameplay) + r"\b", designer["summary"]) and
            not artifact.is_symlink() and artifact.is_file() and artifact.stat().st_size < 32 and
            artifact.read_bytes() == f"{gameplay} {receipt}\n".encode(), "Incorrect designer artifact")
    tutorial = re.findall(r"\bTUTORIAL\s+(\d+)\s+(TIPS[A-F0-9]{8})\b", tutor["summary"])
    require(tutorial == [(str(buffer), tutorial_receipt)],
            "Incorrect tutorial contribution")
    # Hand off only the two validated outputs. The reviewer must recover
    # both receipts and determine a final duration from the joined artifact.
    seconds_text, token = tutorial[0]
    joined = artifact.read_bytes() + f"{seconds_text} {token}\n".encode()
    (repo/"result.txt").write_bytes(joined)
    (repo/".kwrok").mkdir(exist_ok=True)
    put(repo/".kwrok/worktree.json", {"copy_ignored": ["result.txt"]})
    print("START independent review of both branches", flush=True)
    result = json.loads(cli("orch", "spawn", rid, "explore",
        "Read-only playtest review. Use Read to read only result.txt and round.txt here. "
        "Check that line 1 of result.txt gives the seconds for ALL hands (excluding tutorial) "
        "and line 2 gives the intro plus demo seconds. Verify both against round.txt. "
        "If both are correct, reply on one line: VERIFIED <sum> <CARD receipt> <TIPS receipt>. "
        "Replace <sum> with the integer sum of the two numbers. Copy the two receipts "
        "literally, without angle brackets. Otherwise reply MISMATCH. No other text. "
        "Do not edit, delegate, access other files or use the network.",
        "--backend", "grok", "--model", models[8], signed_in=True, limit=160))
    require(result["ok"], "Review request rejected")
    jobs = status([*ids, result["worker_id"]])
    require(jobs[:2] == [designer, tutor], "Review overwrote an existing worker")
    reviewer = jobs[-1]
    review, reviewer_thread = worker(reviewer, 8, "explore")
    require(len({designer_thread, tutor_thread, reviewer_thread}) == 3 and
            all(len({job[key] for job in jobs}) == 3 for key in ("branch", "worktree_path", "kar_chat_id")),
            "Missing independent reviewer")
    require((review/"result.txt").read_bytes() == joined, "Broken branch handoff")
    answer = reviewer["summary"]
    verified = re.findall(r"\bVERIFIED\s+(\d+)\s+" + receipt + r"\s+" + tutorial_receipt + r"\b", answer)
    require(verified == [str(expected)] and "MISMATCH" not in answer.upper(),
            f"Reviewer failed verification (VERIFIED={'VERIFIED' in answer}, "
            f"MISMATCH={'MISMATCH' in answer}, sum={str(expected) in answer}, "
            f"receipts={receipt in answer}/{tutorial_receipt in answer}, length={len(answer)})")
    report = cli("orch", "collect", rid)
    for job in jobs:
        require(all(job[field] in report for field in ("provider", "model", "branch")) and
                job["summary"][:100] in report, "Missing worker in collected report")
    require(not git("status", "--porcelain") and not git("remote") and
            json.loads((config/"providers.json").read_text()) == preferences,
            "Primary checkout or selection changed")
    print("PASS two-branch handoff, both receipts, independent review and collection", flush=True)
    seconds = int(verified[0])
    game["seconds"] = seconds
    put(project/"game.json", game)
    audit = json.loads(run([player, "--audit", project]))
    require(audit["ok"] and audit["passed"] == audit["total"] > 0 and audit["mode"] == mode,
            "Native KRun playtest rejected the reviewed card timer")

    # Use the five normal inputs, starting at tick zero, without modifying
    # any state. Verify both the terminal outcome and the native replay.
    env["KRUN_KNIX_BIN"] = str(knix)

    def step(previous, mask, ticks):
        payload = ",".join(map(str, [12 if args.dimension == "3d" else 11, seconds*20, mask, ticks, *previous]))
        snapshot = json.loads(run([krun, "run", "--", guest, payload], limit=8))
        if args.dimension == "3d":
            require(sum(1 for body in snapshot["objects"] if body[0] == 11) == 3, "No 3D hand in KX snapshot")
        state = snapshot["state"]
        require(len(state) == 20 and all(type(n) is int for n in state) and
                state[18] == snapshot["end"], "Invalid card state")
        return state

    route = runpy.run_path(str(Path(__file__).with_name("genre_first.py")))["win"](3)
    first = frame = step([], 0, 0)
    require(first[0] == first[5] == first[18] == 0, "Card match did not start cleanly")
    steps = []
    for mask, ticks in route:
        frame = step(frame, mask, ticks)
        steps.append([mask, ticks])
        if frame[18]:
            break
    require(frame[18] == 1 and frame[5] >= game["target"] and 1 < frame[2] <= 6,
            "Could not win the reviewed game by chaining cards across hands")
    recording = root / "card-mark.json"
    put(recording, dict(mode=mode, seconds=seconds, tick=frame[0], mask=steps[-1][0],
                        x=frame[1], y=frame[2], score=frame[5], life=frame[6], trace="",
                        replay=dict(startState=first, endState=frame, steps=steps)))
    replay = json.loads(run([player, "--replay", recording, project]))
    require(replay["ok"] and replay["kind"] == "replay" and replay["mode"] == mode and
            replay["passed"] == replay["total"] > 0, "Card match did not replay identically")
    print(json.dumps(dict(run=rid, branches=[job["branch"] for job in jobs],
                          worker_overlap_ms=worker_overlap, observed_cli_overlap_ms=observed_ms,
                          samples=len(samples), peak_sampled_clients_rss_mib=peak_rss,
                          providers=[job["provider"] for job in jobs],
                          models=[job["model"] for job in jobs], mode=mode, per_hand=seconds_each,
                          tutorial=buffer, hands=frame[2], points=frame[5], target=game["target"],
                          win_tick=frame[0], replay_checks=replay["passed"], receipt_verified=True,
                          seconds=seconds, handoff="copy_ignored", native_checks=audit["passed"],
                          status="passed"), ensure_ascii=False))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    parser.add_argument("--live", action="store_true", required=True,
                        help="Submit synthetic requests to paid, signed-in Codex and Grok clients")
    parser.add_argument("--dimension", choices=("2d", "3d"), default="2d")
    parser.add_argument("--codex-model", required=True)
    parser.add_argument("--grok-model", required=True)
    options = parser.parse_args()
    for value in [options.codex_model, options.grok_model]:
        require(re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9._-]{0,100}", value), "Use an enabled model ID")
    os.umask(0o077)
    with tempfile.TemporaryDirectory(prefix="kgame-live-", dir="/private/tmp") as temp:
        run_test(Path(temp), options)
