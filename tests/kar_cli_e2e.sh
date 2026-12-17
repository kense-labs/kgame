#!/usr/bin/env bash
# Exercise the packaged CLI across separate processes using only a temporary
# local Git repository and a two-turn Kar fixture. No model or remote access.
set -euo pipefail
umask 077
root="$(cd "$(dirname "$0")/.." && pwd -P)"
bin="${1:-$root/target/kgame}"
[[ -x "$bin" ]] || { echo "Build Kgame before running the CLI tests" >&2; exit 1; }
bin="$(cd "$(dirname "$bin")" && pwd -P)/$(basename "$bin")"
# A test launched from a Git hook can inherit an index, object store or
# template path pointing outside the fixture. Do not pass these to Git.
for key in "${!GIT_@}"; do unset "$key"; done
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
ulimit -c 0
sandbox=$(mktemp -d /private/tmp/kgame-cli.XXXXXXXX)
trap 'rm -rf -- "$sandbox"' EXIT
export HOME="$sandbox/home" KAR_CHAT_DIR="$sandbox/Kar" TMPDIR="$sandbox/tmp"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0
fixture_exec() {
    /usr/bin/env -i PATH="$PATH" HOME="$HOME" KAR_CHAT_DIR="$KAR_CHAT_DIR" TMPDIR="$TMPDIR" \
        LC_ALL=en_US.UTF-8 GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0 "$@"
}
project="$sandbox/work tree"
id=chat-101-202
store="$KAR_CHAT_DIR/k-v1"
history="$store/$id"
mkdir -p "$HOME/.kwrok" "$history" "$project" "$TMPDIR"
printf '["%s"]\n' "$project" > "$HOME/.kwrok/projects.json"
# Keep provider discovery off the network, including the default Ollama port.
printf '{"active_backend":1,"active_model":"fixture","ollama_url":"file://%s/no-model"}\n' \
    "$sandbox" > "$HOME/.kwrok/providers.json"
cd "$project"
git init -q -b main
git config --local user.email e2e@kgame.invalid
git config --local user.name Fixture
git config --local core.hooksPath /dev/null
printf 'zero\n' > notes.txt
git add notes.txt
git commit -qm initial
head_before=$(git rev-parse HEAD)
before=$(git write-tree)
printf '{"chat":"%s","runtime":"openai","bin":"","cwd":"%s","model":"fixture","thread":"","turn":0,"status":"ready"}\n' "$id" "$project" > "$history/0"
for turn in 1 2; do
    printf 'version %s\n' "$turn" > notes.txt
    git add notes.txt
    after=$(git write-tree)
    printf '{"chat":"%s","runtime":"openai","bin":"","cwd":"%s","model":"fixture","thread":"","turn":%d,"prompt":"检查记录 %d","answer":"fixture-answer-%d","tree_before":"%s","tree_after":"%s","status":"completed","tools":""}\n' \
        "$id" "$project" "$turn" "$turn" "$turn" "$before" "$after" > "$history/$turn"
    before=$after
done
git reset -q HEAD -- notes.txt
index_before=$(git write-tree)
run_kar_cli() { fixture_exec "$bin" --cli "$@"; }
check_status() {
    run_kar_cli status --json > "$sandbox/status.json"
    fixture_exec python3 -I - "$sandbox/status.json" "$@" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as f:
    state = json.load(f)
assert state["app"] == "Kgame" and state["approvals"] == []
assert state["inbox_count"] == len(state["inbox"])
active = state["active_worktree"]
assert any(w["id"] == active and w["branch"] == "main" for w in state["worktrees"])
sessions = [s for s in state["sessions"] if s["worktree_id"] == active and s["turns"]]
turns = [s["turns"] for s in sessions]
assert sorted(turns) == sorted(map(int, sys.argv[2:])), turns
assert len({s["id"] for s in sessions}) == len(sessions)
for session in sessions:
    actual = [(m["kind"], m["body"]) for m in state["recent_messages"] if m["session_id"] == session["id"]]
    expected = []
    for turn in range(1, session["turns"] + 1):
        expected.extend([("user", f"检查记录 {turn}"), ("assistant", f"fixture-answer-{turn}")])
    assert actual == expected, (session, actual)
PY
}
check_status 2
run_kar_cli worktree list | grep -F "path=$project" >/dev/null
run_kar_cli chat list | grep -F "$id turns=2" >/dev/null
run_kar_cli chat search 'fixture-answer-2' | grep -F "$id #2" >/dev/null
echo 'PASS packaged Kar CLI status, paths with spaces, history and search'

# A different process may still own a pending request or the directory lock.
# Invalid operations must leave both the original and any staged copies alone.
fixture_exec python3 -I - "$bin" "$history" <<'PY'
import fcntl, json, os, subprocess, sys
from pathlib import Path

binary, directory = sys.argv[1:]
history = Path(directory)
store = history.parent
last = history / "2"
good = last.read_bytes()

def rejected(action, target):
    before = {p: p.read_bytes() for p in history.iterdir() if p.is_file()}
    result = subprocess.run([binary, "--cli", "chat", action, history.name, str(target)],
                            capture_output=True, text=True, timeout=15)
    assert result.returncode == 1 and result.stdout.strip() == action.capitalize() + " failed", result
    assert "runtime error" not in result.stderr, result
    assert {p: p.read_bytes() for p in history.iterdir() if p.is_file()} == before
    assert list(store.glob("chat-*")) == [history] and not list(store.glob(".fork-*"))
    assert Path("notes.txt").read_text() == "version 2\n"

for op in ("rollback", "fork"):
    rejected(op, 3)
lock = os.open(history, os.O_RDONLY)
try:
    fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    rejected("fork", 1)
    rejected("rollback", 1)
finally:
    os.close(lock)
for damaged in (b'{', json.dumps(dict(json.loads(good), status="pending")).encode()):
    last.write_bytes(damaged)
    rejected("fork", 2)
    rejected("rollback", 1)
last.write_bytes(good)
PY
check_status 2
echo 'PASS locked, pending, damaged and out-of-range histories refuse mutations without orphan chats'
for bad in -1 2x 9223372036854775808; do
    if run_kar_cli chat rollback "$id" "$bad" > "$sandbox/rejected" 2>&1; then exit 1; fi
    grep -F 'Rollback failed' "$sandbox/rejected" >/dev/null
    [[ -s "$history/2" && $(cat notes.txt) == 'version 2' ]]
done
if run_kar_cli chat fork "$id" '1x' > "$sandbox/rejected" 2>&1; then exit 1; fi
grep -F 'Fork failed' "$sandbox/rejected" >/dev/null
fork=$(run_kar_cli chat fork "$id" 1)
child=${fork##* -> }
[[ $child == chat-* && $child != "$id" && -s "$store/$child/1" && ! -e "$store/$child/2" ]]
grep -F 'fixture-answer-1' "$store/$child/1" >/dev/null
grep -F 'forked_from' "$store/$child/0" >/dev/null
check_status 2 1
echo 'PASS invalid and overflowing turn numbers rejected, exact fork boundary'
printf 'keep me\n' > later.txt
if run_kar_cli chat rollback "$id" 1 > "$sandbox/rejected" 2>&1; then exit 1; fi
grep -F 'Rollback failed' "$sandbox/rejected" >/dev/null
[[ -s "$history/2" && $(cat later.txt) == 'keep me' && $(cat notes.txt) == 'version 2' ]]
rm later.txt
run_kar_cli chat rollback "$id" 1 | grep -F "Rolled back $id to turn 1" >/dev/null
[[ ! -e "$history/2" && $(cat notes.txt) == 'version 1' ]]
[[ $(git rev-parse HEAD) == "$head_before" && $(git write-tree) == "$index_before" ]]
run_kar_cli chat list | grep -F "$id turns=1" >/dev/null
run_kar_cli chat list | grep -F "$child turns=1" >/dev/null
check_status 1 1
run_kar_cli chat search 'fixture-answer-2' | grep -F 'Matched 0 Kar turn(s)' >/dev/null
run_kar_cli chat search 'fixture-answer-1' | grep -F 'Matched 2 Kar turn(s)' >/dev/null
echo 'PASS independent CLI restart, local edit guard, checkpoint files, HEAD and index'
echo 'PASS active workspace, session counts and search after fork and rollback'

# Fork an existing fork, then delete only the middle generation's first
# turn. Restoring the pre-edit tree must leave new ignored files alone.
fork=$(run_kar_cli chat fork "$child" 1)
grandchild=${fork##* -> }
[[ $grandchild == chat-* && $grandchild != "$child" && $grandchild != "$id" ]]
grep -F "\"forked_from\":{\"chat\":\"$child\",\"turn\":1}" "$store/$grandchild/0" >/dev/null
check_status 1 1 1
cp "$history/1" "$sandbox/original"
cp "$store/$grandchild/1" "$sandbox/grandchild"
printf '/private-state\n' >> .git/info/exclude
printf 'preserve me\n' > private-state
run_kar_cli chat rollback "$child" 0 | grep -F "Rolled back $child to turn 0 (files -> " >/dev/null
[[ ! -e "$store/$child/1" && -s "$store/$child/0" && $(cat notes.txt) == zero ]]
[[ $(cat private-state) == 'preserve me' && -z $(git status --porcelain) ]]
cmp "$history/1" "$sandbox/original"
cmp "$store/$grandchild/1" "$sandbox/grandchild"
check_status 1 1
run_kar_cli chat search '检查记录 FIXTURE-ANSWER-1' > "$sandbox/hits"
grep -F 'Matched 2 Kar turn(s)' "$sandbox/hits" >/dev/null
grep -F "$id #1" "$sandbox/hits" >/dev/null
grep -F "$grandchild #1" "$sandbox/hits" >/dev/null
echo 'PASS three-generation forks, exact transcript ownership, turn zero, ignored files and multilingual search'

create_secondary() {
    run_kar_cli worktree create "$1" > "$sandbox/new-tree"
    [[ $(git worktree list --porcelain | grep -c '^worktree ') == 2 ]]
    secondary=$(git worktree list --porcelain | sed -n 's/^worktree //p' | tail -1)
    [[ "$secondary" == "$sandbox"/.kwrok-worktrees/* && -d "$secondary" ]]
    branch=$(git -C "$secondary" branch --show-current)
    [[ -n "$branch" && "$branch" != main ]]
    run_kar_cli worktree list | grep -F "path=$secondary" >/dev/null
}
expect_merge_failure() {
    local reason="$1"
    shift
    if run_kar_cli worktree merge "$@" > "$sandbox/rejected" 2>&1; then
        echo "FAIL unexpected merge success for $*" >&2
        exit 1
    else
        [[ $? == 1 ]]
    fi
    grep -F "$reason" "$sandbox/rejected" >/dev/null
}

# A clean primary is insufficient for --cleanup. Refuse to discard either
# staged or untracked edits in the secondary worktree before changing HEAD.
create_secondary cli-safety
expect_merge_failure 'worktree not found' missing-tree --cleanup
expect_merge_failure 'cannot merge primary worktree into itself' main --cleanup
expect_merge_failure 'has no commits ahead' "$branch" --cleanup
printf 'feature\n' > "$secondary/feature.txt"
git -C "$secondary" add feature.txt
git -C "$secondary" commit -qm feature
# Attach a distinct completed turn to the secondary's actual Kar chat.
# The primary CLI must not restore that worktree's snapshot over itself.
secondary_id=$(fixture_exec python3 -I - "$store" "$secondary" <<'PY'
import json, sys
from pathlib import Path
root, secondary = sys.argv[1:]
matches = [p.parent.name for p in Path(root).glob("chat-*/0")
           if json.loads(p.read_bytes())["cwd"] == secondary]
assert len(matches) == 1, matches
print(matches[0])
PY
)
printf '{"chat":"%s","cwd":"%s","turn":1,"status":"completed","runtime":"openai","model":"fixture","prompt":"独立工作树","answer":"secondary-only","tree_before":"%s","tree_after":"%s"}\n' \
    "$secondary_id" "$secondary" "$index_before" "$(git -C "$secondary" write-tree)" > "$store/$secondary_id/1"
cp "$store/$secondary_id/1" "$sandbox/secondary-record"
check_status 1 1
fixture_exec python3 -I - "$sandbox/status.json" "$branch" <<'PY'
import json, sys
with open(sys.argv[1]) as stream:
    state = json.load(stream)
tree, = [w["id"] for w in state["worktrees"] if w["branch"] == sys.argv[2]]
session, = [s for s in state["sessions"] if s["worktree_id"] == tree]
assert tree != state["active_worktree"] and session["turns"] == 1
assert [m["body"] for m in state["recent_messages"] if m["session_id"] == session["id"]] == ["独立工作树", "secondary-only"]
PY
if run_kar_cli chat rollback "$secondary_id" 0 > "$sandbox/rejected" 2>&1; then exit 1; fi
grep -F 'Rollback failed' "$sandbox/rejected" >/dev/null
cmp "$store/$secondary_id/1" "$sandbox/secondary-record"
[[ $(cat "$secondary/feature.txt") == feature && ! -e feature.txt ]]
printf 'primary draft\n' > notes.txt
git add notes.txt
expect_merge_failure 'primary worktree has uncommitted changes' "$branch" --cleanup
[[ $(git show :notes.txt) == 'primary draft' && $(cat notes.txt) == 'primary draft' ]]
[[ $(git rev-parse HEAD) == "$head_before" && -d "$secondary" && ! -e feature.txt ]]
git restore --staged --worktree -- notes.txt
printf 'keep this work\n' > "$secondary/local edit.txt"
for state in untracked staged; do
    if [[ "$state" == staged ]]; then git -C "$secondary" add 'local edit.txt'; fi
    expect_merge_failure 'cannot safely clean up source worktree' "$branch" --cleanup
    [[ $(cat "$secondary/local edit.txt") == 'keep this work' && $(git rev-parse HEAD) == "$head_before" ]]
    [[ ! -e feature.txt ]]
done
git -C "$secondary" commit -qm 'save work'
run_kar_cli worktree merge "$branch" --cleanup > "$sandbox/merged"
[[ ! -d "$secondary" && $(cat feature.txt) == feature && $(cat 'local edit.txt') == 'keep this work' ]]
if git show-ref --verify --quiet "refs/heads/$branch"; then exit 1; fi
[[ -z $(git status --porcelain) ]]
echo 'PASS worktree creation, dirty primary and source preservation, clean merge and cleanup'
cmp "$store/$secondary_id/1" "$sandbox/secondary-record"
run_kar_cli chat list > "$sandbox/current-chats"
if grep -F "$secondary_id" "$sandbox/current-chats" >/dev/null; then exit 1; fi
run_kar_cli chat search secondary-only | grep -F "$secondary_id #1" >/dev/null
echo 'PASS worktree session mapping, cross-tree rollback refusal and searchable history after cleanup'

# A squash must leave one commit, a cherry-pick must preserve both commits.
for mode in squash cherry-pick; do
    create_secondary "cli-$mode"
    base=$(git rev-parse HEAD)
    for part in one two; do
        printf '%s\n' "$part" >> "$secondary/$mode.txt"
        git -C "$secondary" add "$mode.txt"
        git -C "$secondary" commit -qm "$mode $part"
    done
    run_kar_cli worktree merge "$branch" --cleanup "--$mode" > "$sandbox/merged"
    expected=1
    if [[ "$mode" == cherry-pick ]]; then expected=2; fi
    [[ $(git rev-list --count "$base..HEAD") == "$expected" && $(cat "$mode.txt") == $'one\ntwo' ]]
    [[ ! -d "$secondary" && -z $(git status --porcelain) ]]
    if git show-ref --verify --quiet "refs/heads/$branch"; then exit 1; fi
done
check_status 1 1
echo 'PASS squash and cherry-pick commit boundaries, branch removal and session recovery'

# A conflict in the second commit must undo the earlier cherry-pick too.
create_secondary cli-conflict
printf 'incoming\n' > "$secondary/first.txt"
git -C "$secondary" add first.txt
git -C "$secondary" commit -qm first
printf 'secondary\n' > "$secondary/notes.txt"
git -C "$secondary" commit -qam secondary
printf 'primary\n' > notes.txt
git commit -qam primary
base=$(git rev-parse HEAD)
tip=$(git -C "$secondary" rev-parse HEAD)
for mode in standard squash cherry-pick; do
    if [[ "$mode" == standard ]]; then
        expect_merge_failure 'merge conflict' "$branch" --cleanup
    else
        expect_merge_failure 'conflict' "$branch" "--$mode" --cleanup
    fi
    [[ $(git rev-parse HEAD) == "$base" && $(git -C "$secondary" rev-parse HEAD) == "$tip" ]]
    [[ -z $(git status --porcelain) && -z $(git -C "$secondary" status --porcelain) ]]
    [[ $(cat notes.txt) == primary && $(cat "$secondary/notes.txt") == secondary ]]
    [[ ! -e first.txt && $(cat "$secondary/first.txt") == incoming && $(cat private-state) == 'preserve me' ]]
    [[ ! -e .git/MERGE_HEAD && ! -e .git/CHERRY_PICK_HEAD && ! -d .git/sequencer ]]
done
run_kar_cli worktree list | grep -F "path=$secondary" >/dev/null
echo 'PASS standard, squash and cherry-pick conflicts preserve both trees, source branch and index'

# Run the configured Codex adapter from an isolated CLI process. Its status
# and final answer must survive process exit without a desktop event loop.
mkdir -p "$HOME/.local/bin"
cat > "$HOME/.local/bin/codex" <<'STUB'
#!/bin/sh
set -eu
if [ "$1 $2" = 'login status' ]; then test ! -f "$HOME/.signed-out";exit;fi
test "$1" = exec
case "$*" in *KW_ORCH_ONLY*) ;; *) exit 21;; esac
case "$*" in *PAIRED*) "$HOME/meet" codex grok;; esac
printf '%s\n' '{"type":"thread.started","thread_id":"test-worker"}'
sleep 0.1
printf '%s\n' '{"type":"item.completed","item":{"type":"agent_message","text":"KW_ORCH_DONE"}}'
STUB
chmod 700 "$HOME/.local/bin/codex"
printf '{"active_backend":7,"active_model":"fixture","ollama_url":"file://%s/no-model"}\n' \
    "$sandbox" > "$HOME/.kwrok/providers.json"
run_kar_cli providers --json > "$sandbox/providers.json"
rid=$(run_kar_cli orch create 'isolated workers' | fixture_exec python3 -I -c 'import sys,json;print(json.load(sys.stdin)["run_id"])')
run_kar_cli orch spawn "$rid" writer KW_ORCH_ONLY > "$sandbox/spawn.json"
run_kar_cli orch status "$rid" > "$sandbox/result.json"
fixture_exec python3 -I - "$sandbox" <<'PY'
import json, sys
from pathlib import Path
root=Path(sys.argv[1])
providers=json.loads((root/'providers.json').read_text())['providers']
result=json.loads((root/'result.json').read_text())['runs'][0]
worker=result['workers'][0]
assert result['completed'] and worker['phase']=='completed',worker['phase']
assert worker['summary']=='KW_ORCH_DONE' and worker['role']=='writer'
assert (worker['backend'],worker['provider'],worker['model'])==(7,'Codex CLI','fixture')
assert any(p['id']==7 and p['available'] for p in providers)
turn=json.loads((root/'Kar/k-v1'/worker['kar_chat_id']/'1').read_text())
assert turn['thread']=='test-worker' and turn['status']=='completed' and turn['answer']==worker['summary']
PY
run_kar_cli orch collect "$rid" | grep -F KW_ORCH_DONE >/dev/null
echo 'PASS configured CLI worker completes and reports to a fresh process'

# A second installed CLI is not enabled until explicitly configured. Its
# read-only worker can then use a different listed model on the same run.
cat > "$HOME/.local/bin/grok" <<'STUB'
#!/bin/sh
set -eu
if [ "$1" = models ]; then
    printf '%s\n' 'You are logged in with fixture.' 'Default model: first' '  * first (default)' '  * second'
    exit 0
fi
test "$1" = --model && test "$2" = second || exit 22
case "$*" in *"--permission-mode plan"*) ;; *) exit 23;; esac
while [ "$1" != --prompt-file ]; do shift; done
grep -F KW_REVIEW_ONLY "$2" >/dev/null
if grep -F PAIRED "$2" >/dev/null; then "$HOME/meet" grok codex; fi
echo '{"type":"assistant","session_id":"test-reviewer","message":{"content":[{"type":"text","text":"KW_VERIFIED"}]}}'
echo '{"type":"result","result":"KW_VERIFIED","is_error":false}'
STUB
chmod 700 "$HOME/.local/bin/grok"
before_count=$(git worktree list --porcelain | grep -c '^worktree ')
reject_worker() {
    if run_kar_cli orch spawn "$rid" explore KW_REVIEW_ONLY "$@" > "$sandbox/rejected.json"; then
        echo "Unexpected success with worker options $*" >&2
        exit 1
    else
        [[ $? -eq 1 ]]
    fi
    grep -F '"worker_id":-1' "$sandbox/rejected.json" >/dev/null
    [[ $(git worktree list --porcelain | grep -c '^worktree ') = "$before_count" ]]
}
reject_worker --backend grok --model second
printf '{"active_backend":7,"active_model":"fixture","model_8":"first","ollama_url":"file://%s/no-model"}\n' \
    "$sandbox" > "$HOME/.kwrok/providers.json"
reject_worker --backend 7x
reject_worker --backend codex --model second
reject_worker --backend grok --model missing
reject_worker --backend grok --backend codex
reject_worker --model
reject_worker --unknown value
printf '%s\n' '{"model_preferences":{"choices":[{"kind":"hidden","backend":8,"id":"second"}]}}' > "$HOME/.kwrok/state.json"
reject_worker --backend 8 --model second
printf '{}\n' > "$HOME/.kwrok/state.json"
cp "$HOME/.kwrok/providers.json" "$sandbox/providers-before.json"
run_kar_cli orch spawn "$rid" explore KW_REVIEW_ONLY --model second --backend grok > "$sandbox/reviewer.json"
cmp "$sandbox/providers-before.json" "$HOME/.kwrok/providers.json"
run_kar_cli orch status "$rid" > "$sandbox/result.json"
run_kar_cli orch collect "$rid" > "$sandbox/report.txt"
fixture_exec python3 -I - "$sandbox" <<'PY'
import json, sys
from pathlib import Path
root=Path(sys.argv[1])
run,=json.loads((root/'result.json').read_text())['runs']
writer,reviewer=run['workers']
assert run['completed'] and reviewer['phase']=='completed'
assert writer['backend']==7 and writer['model']=='fixture' and writer['summary']=='KW_ORCH_DONE'
assert (reviewer['backend'],reviewer['provider'],reviewer['model'])==(8,'Grok CLI','second')
assert writer['worktree_path']!=reviewer['worktree_path']
turn=json.loads((root/'Kar/k-v1'/reviewer['kar_chat_id']/'1').read_text())
assert turn['runtime']==reviewer['provider'] and turn['model']=='second' and turn['answer']=='KW_VERIFIED'
assert turn['thread']=='test-reviewer' and turn['answer']==reviewer['summary']
report=(root/'report.txt').read_text()
for worker in run['workers']:
    assert all(worker[key] in report for key in ('provider','model','summary'))
PY
echo 'PASS separate worker providers and models, unchanged defaults, disabled and invalid selections refused'

# Both child processes must rendezvous before either can return. Two
# sequential spawns or a dropped peer must fail this offline regression.
cat > "$HOME/meet" <<'STUB'
#!/bin/sh
set -eu
touch "$HOME/$1.ready"
for n in $(seq 1 100); do
    test ! -f "$HOME/$2.ready" || exit 0
    sleep 0.05
done
exit 23
STUB
chmod 700 "$HOME/meet"
pair=$(run_kar_cli orch create 'parallel workers' | fixture_exec python3 -I -c 'import sys,json;print(json.load(sys.stdin)["run_id"])')
before_count=$(git worktree list --porcelain | grep -c '^worktree ')
pair_args=(orch parallel "$pair" writer 'KW_ORCH_ONLY PAIRED' --backend codex --model fixture --and explore 'KW_REVIEW_ONLY PAIRED' --backend grok)
if run_kar_cli "${pair_args[@]}" --model missing > "$sandbox/rejected.json"; then exit 1; else [[ $? -eq 1 ]]; fi
grep -F '"worker_ids":[]' "$sandbox/rejected.json" >/dev/null
[[ ! -e "$HOME/codex.ready" && ! -e "$HOME/grok.ready" ]]
[[ $(git worktree list --porcelain | grep -c '^worktree ') = "$before_count" ]]
run_kar_cli "${pair_args[@]}" --model second > "$sandbox/spawn.json"
run_kar_cli orch status "$pair" > "$sandbox/result.json"
fixture_exec python3 -I - "$sandbox" <<'PY'
import json, sys
from pathlib import Path
root = Path(sys.argv[1])
reply = json.loads((root/"spawn.json").read_text())
run, = json.loads((root/"result.json").read_text())["runs"]
workers = run["workers"]
assert reply["ok"] and run["completed"] and len(workers) == 2
assert [w["id"] for w in workers] == reply["worker_ids"]
assert all(w["phase"] == "completed" for w in workers)
assert [(w["model"], w["summary"]) for w in workers] == [("fixture", "KW_ORCH_DONE"), ("second", "KW_VERIFIED")]
assert all(len({w[k] for w in workers}) == 2 for k in ["id", "backend", "kar_chat_id", "branch", "worktree_path"])
PY
echo 'PASS parallel pair crosses a two-way barrier and invalid second requests never launch the first'

touch "$HOME/.signed-out"
before_count=$(git worktree list --porcelain | grep -c '^worktree ')
if run_kar_cli orch spawn "$rid" writer KW_ORCH_ONLY > "$sandbox/rejected.json" 2> "$sandbox/rejected.err"; then
    echo "Unexpected success for signed-out worker" >&2
    exit 1
else
    [[ $? -eq 1 ]]
fi
fixture_exec python3 -I - "$sandbox/rejected.json" "$sandbox/rejected.err" <<'PY'
import json, sys
from pathlib import Path
reply = json.loads(Path(sys.argv[1]).read_text())
assert reply["ok"] is False and reply["worker_id"] == -1 and reply["error"], reply
assert "runtime error" not in Path(sys.argv[2]).read_text()
PY
[[ $(git worktree list --porcelain | grep -c '^worktree ') = "$before_count" ]]
echo 'PASS signed-out CLI cannot create an orphaned checkout'

# Integration preferences survive across processes. The fixture only touches a
# marker file if the CLI actually launches the local server.
config="$HOME/.kwrok"
mkdir -p "$config/skills/local"
printf '%s\n' '---' 'name: fixture-skill' 'description: Local fixture' '---' 'Local only' > "$config/skills/local/SKILL.md"
printf '{"mcpServers":{"local":{"command":"/usr/bin/touch","args":["%s/probed"]}}}\n' "$sandbox" > "$config/mcp.json"
printf '{"disabled_integrations":["mcp:5:local:%s/mcp.json","%s/skills/local/SKILL.md"]}\n' "$config" "$config" > "$config/state.json"
run_kar_cli mcp list > "$sandbox/disabled.list"
[[ ! -e "$sandbox/probed" ]]
grep -F 'local [stdio] disabled' "$sandbox/disabled.list" >/dev/null
if run_kar_cli mcp call local sample '{}' > "$sandbox/disabled.call"; then exit 1; else [[ $? -eq 1 ]]; fi
[[ ! -e "$sandbox/probed" ]]
grep -F 'MCP server not found or disabled: local' "$sandbox/disabled.call" >/dev/null
run_kar_cli skills | grep -F 'fixture-skill [disabled]' >/dev/null
printf '{"disabled_integrations":[]}\n' > "$config/state.json"
run_kar_cli mcp list > "$sandbox/enabled.list"
[[ -f "$sandbox/probed" ]]
run_kar_cli skills | grep -F 'fixture-skill — Local fixture' >/dev/null
echo 'PASS desktop integration preferences prevent CLI probes and calls until re-enabled'
