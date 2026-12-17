#!/bin/bash
# Two separate processes and two separately generated projects, connected
# via loopback TCP. Optionally exercise the Mac's LAN interface for one
# additional game with a local client. Only one pair runs at a time.
set -euo pipefail
umask 077

if [[ $# != 1 || ! -x "$1/Contents/Helpers/kgame-player" ]]; then
    echo "Usage: bash tests/play_network.sh /path/to/Kgame.app" >&2
    exit 2
fi
contents="$(cd "$1/Contents" && pwd -P)"
cd "$(dirname "$0")/.."
work="$(mktemp -d "${TMPDIR:-/tmp}/kgame-network.XXXXXXXX")"
host_pid=
cleanup() {
    if [[ -n "$host_pid" ]]; then
        kill "$host_pid" 2>/dev/null || true
        wait "$host_pid" 2>/dev/null || true
    fi
    rm -r "$work"
}
trap cleanup EXIT
mkdir "$work"/{Helpers,Resources,host,guest,tmp}
cp "$contents"/Helpers/{krun,knix,krun-vm} "$work/Helpers/"
cp -R "$contents/Resources/prebuilt" "$work/Resources/"
testbin="$work/Helpers/PlayNetworkTests"
xcrun --sdk macosx swiftc -j 1 -target arm64-apple-macosx13.0 -parse-as-library \
    -strict-concurrency=complete -warnings-as-errors src/macos/Play{Runtime,NetworkPeer}.swift \
    tests/PlayNetworkTests.swift -o "$testbin"

unset KX_HOME
export TMPDIR="$work/tmp" K="$work/no-compiler" ZIG="$work/no-zig" KGAME_MARKET_OFFLINE=1
room() {
    local mode="$1" visitor="$2" kind="$3" code="$work/invite"
    if [[ -f "$code" ]]; then unlink "$code"; fi
    HOME="$work/host" "$testbin" host "$work/host/$mode" "$code" "$kind" >"$work/host.log" &
    host_pid=$!
    for ((i=0;i<200;i++)); do
        if [[ -s "$code" ]]; then break; fi
        if ! kill -0 "$host_pid" 2>/dev/null; then break; fi
        sleep 0.05
    done
    test -s "$code"
    HOME="$work/guest" "$testbin" guest "$work/guest/$visitor" "$code" "$kind" >"$work/guest.log"
    wait "$host_pid"
    host_pid=
    if [[ "$kind" != invalid && "$kind" != mismatch ]]; then
        cmp "$work/host.log" "$work/guest.log"
        local transport=loopback
        if [[ "$kind" == interface ]]; then transport=LAN; fi
        echo "PASS $transport $mode $kind | $(wc -l < "$work/host.log" | tr -d ' ') matching snapshots | $(tail -1 "$work/host.log")"
    else
        echo "PASS rejected $kind before gameplay"
    fi
}
for mode in {2d,3d}-{massively-multiplayer,board-game,party,sports,battle-arena,battle-royale,co-op,team-challenge}; do
    for role in host guest; do
        HOME="$work/$role" "$contents/MacOS/Kgame" --cli game new "$mode" "$work/$role" >/dev/null
    done
    room "$mode" "$mode" play
done
room 3d-board-game 3d-board-game visitor-wins
room 2d-battle-royale 2d-battle-royale visitor-wins
room 3d-battle-royale 3d-battle-royale tie
room 2d-party 3d-party mismatch
room 2d-party 2d-party invalid
if [[ "${KGAME_TEST_LAN:-0}" == 1 ]]; then
    room 3d-co-op 3d-co-op interface
fi
