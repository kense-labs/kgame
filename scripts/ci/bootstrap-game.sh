#!/usr/bin/env bash
# Use a fresh directory, optionally populated with the two original archives.
set -euo pipefail
tools="${1:?usage: bash scripts/ci/bootstrap-game.sh <tool directory>}"
[[ "$(uname -s)-$(uname -m)" == Darwin-arm64 ]] || { echo "macOS arm64 required" >&2; exit 1; }
mkdir -p "$tools"
cd "$tools"

krun=krun-v2.2.0-darwin-arm64
zig=zig-aarch64-macos-0.16.0
for dir in "$krun" "$zig"; do
  [[ ! -e "$dir" && ! -L "$dir" ]] || { echo "Choose a fresh tool directory. Found $dir" >&2; exit 1; }
done

fetch() {
  local url="$1" archive="${1##*/}" digest="$2"
  if [[ ! -f "$archive" ]]; then
    curl -fsSL --retry 3 "$url" -o "$archive"
  fi
  printf '%s  %s\n' "$digest" "$archive" | shasum -a 256 -c -
}

fetch "https://github.com/kense-labs/krun/releases/download/v2.2.0/$krun.tar.gz" \
  2206ea58cbdac04b4b5b707a6631f036fa79b03a183507205609e43158a109bc
fetch "https://ziglang.org/download/0.16.0/$zig.tar.xz" \
  b23d70deaa879b5c2d486ed3316f7eaa53e84acf6fc9cc747de152450d401489
tar -xzf "$krun.tar.gz"
tar -xf "$zig.tar.xz"
for tool in "$krun/bin/"{krun,krun-vm,knix} "$zig/zig"; do
  test -x "$tool"
  lipo "$tool" -verify_arch arm64
done
test -s "$krun/LICENSE"
test "$("$zig/zig" version)" = 0.16.0
