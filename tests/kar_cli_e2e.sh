#!/usr/bin/env bash
# Exercise the packaged CLI across separate processes using only a temporary
# local Git repository and a two-turn Kar fixture. No model or remote access.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd -P)"
bin="${1:-$root/target/kwrok}"
[[ -x "$bin" ]] || { echo "Build Kwork before running the CLI tests" >&2; exit 1; }
bin="$(cd "$(dirname "$bin")" && pwd -P)/$(basename "$bin")"
unset GITHUB_TOKEN GH_TOKEN KWORK_GITHUB_CLIENT_ID LINEAR_API_KEY
unset ANTHROPIC_API_KEY OPENAI_API_KEY OPENROUTER_API_KEY DEEPSEEK_API_KEY GEMINI_API_KEY
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES
unset GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS
ulimit -c 0
sandbox=$(mktemp -d /private/tmp/kwork-cli.XXXXXXXX)
trap 'rm -rf -- "$sandbox"' EXIT
export HOME="$sandbox/home" KAR_CHAT_DIR="$sandbox/Kar" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
project="$sandbox/work tree"
id=chat-101-202
store="$KAR_CHAT_DIR/k-v1"
history="$store/$id"
mkdir -p "$HOME/.kwrok" "$history" "$project"
printf '["%s"]\n' "$project" > "$HOME/.kwrok/projects.json"
cd "$project"
git init -q -b main
git config --local user.email e2e@kwork.invalid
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
run_kar_cli() { "$bin" --cli "$@"; }
check_status() {
    run_kar_cli status --json > "$sandbox/status.json"
    python3 - "$sandbox/status.json" "$@" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as f:
    state = json.load(f)
assert state["app"] == "Kwork" and state["approvals"] == []
assert state["inbox_count"] == len(state["inbox"])
active = state["active_worktree"]
assert any(w["id"] == active and w["branch"] == "main" for w in state["worktrees"])
turns = [s["turns"] for s in state["sessions"] if s["worktree_id"] == active and s["turns"]]
assert sorted(turns) == sorted(map(int, sys.argv[2:])), turns
PY
}
check_status 2
run_kar_cli worktree list | grep -F "path=$project" >/dev/null
run_kar_cli chat list | grep -F "$id turns=2" >/dev/null
run_kar_cli chat search 'fixture-answer-2' | grep -F "$id #2" >/dev/null
echo 'PASS packaged Kar CLI status, paths with spaces, history and search'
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

# A clean primary is insufficient for --cleanup. Refuse to discard either
# staged or untracked edits in the secondary worktree before changing HEAD.
git checkout -q -- notes.txt
run_kar_cli worktree create cli-safety > "$sandbox/new-tree"
secondary=$(git worktree list --porcelain | sed -n 's/^worktree //p' | tail -1)
[[ "$secondary" == "$sandbox"/.kwrok-worktrees/* && -d "$secondary" ]]
branch=$(git -C "$secondary" branch --show-current)
[[ -n "$branch" && "$branch" != main ]]
printf 'feature\n' > "$secondary/feature.txt"
git -C "$secondary" add feature.txt
git -C "$secondary" commit -qm feature
printf 'keep this work\n' > "$secondary/local edit.txt"
for state in untracked staged; do
    if [[ "$state" == staged ]]; then git -C "$secondary" add 'local edit.txt'; fi
    if run_kar_cli worktree merge "$branch" --cleanup > "$sandbox/cleanup" 2>&1; then
        echo "FAIL cleanup accepted $state source edits" >&2
        exit 1
    fi
    grep -F 'cannot safely clean up source worktree' "$sandbox/cleanup" >/dev/null
    [[ $(cat "$secondary/local edit.txt") == 'keep this work' && $(git rev-parse HEAD) == "$head_before" ]]
    [[ ! -e feature.txt ]]
done
git -C "$secondary" commit -qm 'save work'
run_kar_cli worktree merge "$branch" --cleanup > "$sandbox/merged"
[[ ! -d "$secondary" && $(cat feature.txt) == feature && $(cat 'local edit.txt') == 'keep this work' ]]
if git show-ref --verify --quiet "refs/heads/$branch"; then exit 1; fi
[[ -z $(git status --porcelain) ]]
echo 'PASS worktree creation, dirty source preservation, clean merge and cleanup'
