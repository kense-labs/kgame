#!/bin/bash
# Build-time helper. No npm install, postinstall scripts or local Codex copies.
# --prepare primes the cache. --stage and --verify take a staged Contents path.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cache="$root/target/cache/kwork-cli"
version=0.178.0
name="codex-$version-darwin-arm64"
dist="https://registry.npmjs.org/@openai/codex/-/$name.tgz"
upstream="https://raw.githubusercontent.com/openai/codex/rust-v$version"
# Archive SHA-256 verified against the npm dist.integrity SHA-512 before pinning.
archive_sha=e373d2a57b44c972dc8083d9d722e53a0276528c7e0291f3b44de6ca019dbcf9
binary_sha=0c74a23811249746933bfb63fa345d14486cd88f199701b600ea503466e27532
host_sha=80f713bb5e37e794bc2bc9cb3cc33c0919925d76cd745f8911de59d99582d6ff
license_sha=d17f227e4df5da1600391338865ce0f3055211760a36688f816941d58232d8dc
notice_sha=9d71575ecfd9a843fc1677b0efb08053c6ba9fd686a0de1a6f5382fd3c220915
# The Codex NOTICE credits Ratatui. Its tarball digest comes from the same
# release's codex-rs/Cargo.lock. Only the MIT license is extracted.
ratatui_sha=3274ba0a2c5e1bcad2a2005d20f4dc59dad26b2eb0940fb094500dba4099d57d
mit_sha=50eb43e8d742c9c61a9391e42b2184fce54dbd1893a1bb1c85b8c9ee217ab1f5
mode="${1:---prepare}"
contents="${2:-}"

fail() { printf 'Codex CLI: %s\n' "$1" >&2; exit 1; }
matches() {
  local sum
  [[ -f "$1" && ! -L "$1" ]] || return 1
  sum="$(/usr/bin/shasum -a 256 < "$1")" || return 1
  [[ "${sum%% *}" == "$2" ]]
}
verify_binary() {
  local digest="$binary_sha" identifier=codex
  if [[ "${1##*/}" == codex-code-mode-host ]]; then
    digest="$host_sha"
    identifier=codex-code-mode-host
  fi
  [[ -x "$1" ]] && matches "$1" "$digest" || fail "invalid executable at $1"
  /usr/bin/lipo -verify_arch arm64 "$1"
  /usr/bin/codesign --verify --strict \
    -R='anchor apple generic and identifier "'"$identifier"'" and certificate leaf[subject.OU] = "2DC432GLL2" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists' "$1"
}
fetch() {
  local dest="$1" sha="$2" url="$3"
  if matches "$dest" "$sha"; then return; fi
  printf 'Downloading %s\n' "${url##*/}" >&2
  /usr/bin/curl -q --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
    --connect-timeout 15 --max-time 300 --retry 1 --max-filesize 150000000 -o "$tmp/download" "$url"
  matches "$tmp/download" "$sha" || fail "SHA-256 mismatch for $url"
  /bin/mv -f "$tmp/download" "$dest"
}
receipt() {
  printf 'source=%s\nversion=%s\narchive_sha256=%s\nexecutable_sha256=%s\nteam_id=2DC432GLL2\n' \
    "$dist" "$version" "$archive_sha" "$binary_sha"
  printf 'code_mode_host_sha256=%s\n' "$host_sha"
}
verify_stage() {
  verify_binary "$contents/Helpers/codex"
  verify_binary "$contents/Helpers/codex-code-mode-host"
  matches "$contents/Resources/Codex-LICENSE.txt" "$license_sha" || fail 'invalid Codex LICENSE'
  matches "$contents/Resources/Codex-NOTICE.txt" "$notice_sha" || fail 'invalid Codex NOTICE'
  matches "$contents/Resources/Ratatui-LICENSE.txt" "$mit_sha" || fail 'invalid Ratatui LICENSE'
  receipt | /usr/bin/cmp - "$contents/Resources/Codex-build.txt"
  [[ -x "$contents/Resources/kwork-cli-install.sh" ]] || fail 'missing on-demand installer'
  /usr/bin/cmp "$root/scripts/kwork-cli-install.sh" "$contents/Resources/kwork-cli-install.sh"
}
case "$mode" in
  --prepare) [[ $# -le 1 ]] || fail 'unexpected --prepare argument' ;;
  --stage|--verify)
    [[ $# -eq 2 && "$contents" == */Contents && -d "$contents/Resources" ]] || fail 'expected a staged app Contents directory'
    if [[ "$mode" == --verify ]]; then verify_stage; exit 0; fi ;;
  *) fail 'expected --prepare or --stage/--verify /path/to/Kwork.app/Contents' ;;
esac

mkdir -p "$cache"
tmp="$(mktemp -d "$cache/.prepare.XXXXXXXX")"
trap '/bin/rm -rf "$tmp"' EXIT
bin="$cache/$name/codex"
mkdir -p "$cache/$name"
# File patches are performed by this sibling host even when the main
# executable can sign in, list models and run text-only chats by itself.
host="$cache/$name/codex-code-mode-host"
if ! matches "$bin" "$binary_sha" || ! matches "$host" "$host_sha"; then
  fetch "$cache/$name.tgz" "$archive_sha" "$dist"
  /usr/bin/tar -xOf "$cache/$name.tgz" package/vendor/aarch64-apple-darwin/bin/codex > "$tmp/codex"
  /usr/bin/tar -xOf "$cache/$name.tgz" package/vendor/aarch64-apple-darwin/bin/codex-code-mode-host > "$tmp/codex-code-mode-host"
  /bin/chmod 755 "$tmp/codex" "$tmp/codex-code-mode-host"
  verify_binary "$tmp/codex"
  verify_binary "$tmp/codex-code-mode-host"
  /bin/mv -f "$tmp/codex" "$bin"
  /bin/mv -f "$tmp/codex-code-mode-host" "$host"
fi
verify_binary "$bin"
verify_binary "$host"
fetch "$cache/$name/LICENSE" "$license_sha" "$upstream/LICENSE"
fetch "$cache/$name/NOTICE" "$notice_sha" "$upstream/NOTICE"
if ! matches "$cache/$name/Ratatui-LICENSE" "$mit_sha"; then
  fetch "$cache/ratatui-0.30.2.crate" "$ratatui_sha" https://static.crates.io/crates/ratatui/ratatui-0.30.2.crate
  /usr/bin/tar -xOf "$cache/ratatui-0.30.2.crate" ratatui-0.30.2/LICENSE > "$tmp/MIT"
  matches "$tmp/MIT" "$mit_sha" || fail 'Ratatui license mismatch'
  /bin/mv -f "$tmp/MIT" "$cache/$name/Ratatui-LICENSE"
fi
if [[ "$mode" == --stage ]]; then
  mkdir -p "$contents/Helpers"
  /usr/bin/install -m 755 "$bin" "$contents/Helpers/codex"
  /usr/bin/install -m 755 "$host" "$contents/Helpers/codex-code-mode-host"
  /usr/bin/install -m 644 "$cache/$name/LICENSE" "$contents/Resources/Codex-LICENSE.txt"
  /usr/bin/install -m 644 "$cache/$name/NOTICE" "$contents/Resources/Codex-NOTICE.txt"
  /usr/bin/install -m 644 "$cache/$name/Ratatui-LICENSE" "$contents/Resources/Ratatui-LICENSE.txt"
  /usr/bin/install -m 755 "$root/scripts/kwork-cli-install.sh" "$contents/Resources/kwork-cli-install.sh"
  receipt > "$contents/Resources/Codex-build.txt"
  verify_stage
fi
receipt
