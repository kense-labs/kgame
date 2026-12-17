#!/bin/bash
set -euo pipefail
umask 077

if [[ $# != 1 || ! -x "$1/Contents/Helpers/kgame-player" ]]; then
    echo "Usage: bash tests/play_studio.sh /path/to/Kgame.app" >&2
    exit 2
fi
contents="$(cd "$1/Contents" && pwd -P)"
cd "$(dirname "$0")/.."
work="$(mktemp -d "${TMPDIR:-/tmp}/kgame-studio.XXXXXXXX")"
trap 'rm -r "$work"' EXIT
mkdir "$work"/{Helpers,Resources,home,tmp}
cp "$contents"/Helpers/{krun,knix,krun-vm} "$work/Helpers/"
cp -R "$contents/Resources/prebuilt" "$work/Resources/"

# Exercise the shipped guests without picking up a developer's KX or compiler.
unset KX_HOME
export HOME="$work/home" TMPDIR="$work/tmp" K="$work/no-compiler" ZIG="$work/no-zig"
for suite in PlayHistory PlayAudit; do
    testbin="$work/Helpers/${suite}Tests"
    xcrun --sdk macosx swiftc -j 1 -target arm64-apple-macosx13.0 -parse-as-library \
        -strict-concurrency=complete -warnings-as-errors src/macos/PlayRuntime.swift \
        "src/macos/$suite.swift" "tests/${suite}Tests.swift" -o "$testbin"
    "$testbin"
done
/usr/bin/python3 -IB tests/play_mcp.py "$contents/Helpers/kgame-player"

# Replace only the entry point in a temporary copy. The test never activates a
# window or posts global events, and needs no desktop automation privileges.
sed '/^@main$/,$d' src/macos/PlayWindow.swift > "$work/CardPlayer.swift"
cat tests/PlayCardTests.swift >> "$work/CardPlayer.swift"
# Access the connection entry point without putting test switches in the app.
cat src/macos/PlayNetwork.swift > "$work/Network.swift"
cat >> "$work/Network.swift" <<'SWIFT'
extension PlayNetwork {
    func joinForTest(_ invitation: String) { connect(.guest, invitation) }
}
SWIFT
xcrun --sdk macosx swiftc -j 1 -target arm64-apple-macosx13.0 -parse-as-library \
    src/macos/Play{World,WorldHUD,NetworkPeer,GenreCanvas,History,Audit,First,Middle,Last,Frontier,Runtime,2D}.swift \
    "$work/Network.swift" "$work/CardPlayer.swift" -o "$work/Helpers/PlayCardTests"
for view in 2d 3d; do
    "$contents/MacOS/Kgame" --cli game new "$view-card-game" "$work" >/dev/null
done
"$contents/MacOS/Kgame" --cli game new 3d-co-op "$work" >/dev/null
"$work/Helpers/PlayCardTests" "$work/2d-card-game" "$work/3d-card-game" "$work/3d-co-op"
