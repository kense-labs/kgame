#!/bin/bash
# One off-screen SceneKit view for the entire sweep, never 60 windows.
set -euo pipefail
umask 077
contents="$(cd "$1/Contents" && pwd -P)"
cd "$(dirname "$0")/.."
work="$(mktemp -d "${TMPDIR:-/tmp}/kgame-3d.XXXXXXXX")"
trap 'rm -r "$work"' EXIT
mkdir "$work"/{Helpers,Resources,home,projects,tmp}
cp "$contents"/Helpers/{krun,knix,krun-vm} "$work/Helpers/"
cp -R "$contents/Resources/prebuilt" "$work/Resources/"
xcrun --sdk macosx swiftc -j 1 -target arm64-apple-macosx13.0 -parse-as-library \
    src/macos/Play{World,WorldHUD,Runtime,GenreCanvas,First,Middle,Last,NetworkPeer}.swift \
    tests/PlayWorldTests.swift -o "$work/Helpers/World"

unset KX_HOME
export HOME="$work/home" TMPDIR="$work/tmp" KGAME_MARKET_OFFLINE=1 K="$work/no-compiler" ZIG="$work/no-zig"
"$contents/MacOS/Kgame" --cli game genres > "$work/genres"
while read -r slug rest; do
    "$contents/MacOS/Kgame" --cli game new "3d-$slug" "$work/projects" >/dev/null
done < "$work/genres"
"$work/Helpers/World" "$work/projects"
