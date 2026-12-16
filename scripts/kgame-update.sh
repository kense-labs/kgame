#!/bin/bash
# Runs out of process with an explicit environment. Never modify an app
# bundle, a shell installation or the binaries used by a running turn.
set -euo pipefail
umask 077
fail() { printf '%s\n' "$1" >&2; exit 1; }
valid_version() { [[ "$1" =~ ^(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})$ ]]; }
newer() {
  local IFS=. a b i
  read -ra a <<< "$1"
  read -ra b <<< "$2"
  for i in 0 1 2; do
    if (( a[i] != b[i] )); then (( a[i] > b[i] )); return; fi
  done
  return 1
}
fetch() {
  http_status="$(/usr/bin/curl -q --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
    --connect-timeout 10 --max-time "${4:-25}" --max-filesize "${3:-2097152}" --write-out '%{http_code}' --output "$2" "$1")"
}
field() { /usr/bin/plutil -extract "$2" raw -o - "$1"; }
verify() {
  local req
  req="anchor apple generic and identifier \"$2\" and certificate leaf[subject.OU] = \"$3\" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"
  /bin/chmod 700 "$1"
  /usr/bin/lipo "$1" -verify_arch arm64
  /usr/bin/codesign --verify --strict -R="$req" "$1" || fail "invalid vendor signature"
}
install=0
if [[ "$#" == 2 && "$1" == codex && "$2" == --install ]]; then
  install=1
  set -- codex
fi
[[ "$#" == 1 && "$EUID" != 0 && "$HOME" == /* && "$HOME" != / && -d "$HOME" ]] || fail 'invalid update context'
provider="$1"
case "$provider" in
  app) ;;
  claude) floor=2.1.348 ;;
  codex) floor=0.178.0 ;;
  grok) floor=2.0.21 ;;
  *) fail 'unknown component' ;;
esac
base="$HOME/.kwrok/updates/$provider"
for dir in "$HOME/.kwrok" "$HOME/.kwrok/updates" "$base"; do
  [[ ! -L "$dir" ]] || fail 'invalid directory'
  /bin/mkdir -p "$dir"
  [[ -d "$dir" && -O "$dir" ]] || fail 'directory ownership'
done
stage="$(/usr/bin/mktemp -d "$base/.stage.XXXXXXXXXXXX")"
trap '/bin/rm -rf "$stage"' EXIT
trap 'exit 1' HUP INT TERM
meta="$stage/metadata"
if [[ "$provider" == app ]]; then
  # The desktop client reads only stdout. Keep these error codes distinct
  # from the version string and never send arbitrary server text to the UI.
  check_failed() { printf '%s\n' "$1"; exit 1; }
  if fetch https://github.com/kense-labs/Kgame/releases/latest/download/darwin-arm64.json "$meta"; then
    version="$(field "$meta" productVersion)" || check_failed invalid
    [[ "$(field "$meta" prerelease)" == false ]] || check_failed invalid
  else
    fetch https://api.github.com/repos/kense-labs/Kgame/releases/latest "$meta" || {
      rc=$?
      case "$http_status" in 404|410) check_failed missing ;; esac
      case "$rc" in
        23) check_failed readonly ;;
        28) check_failed timeout ;;
        *) check_failed network ;;
      esac
    }
    [[ "$(field "$meta" prerelease)" == false && "$(field "$meta" draft)" == false ]] || check_failed invalid
    tag="$(field "$meta" tag_name)" || check_failed invalid
    [[ "$tag" == v* ]] || check_failed invalid
    version="${tag#v}"
    # A tag alone is not installable. The release API can remain available
    # while an asset is missing or the release is still being assembled.
    valid_version "$version" || check_failed invalid
    count="$(/usr/bin/plutil -extract assets raw -expect array -o - "$meta")" || check_failed invalid
    manifest=0 archive=0
    for ((i=0; i<count; i++)); do
      name="$(field "$meta" "assets.$i.name")" || check_failed invalid
      case "$name" in
        darwin-arm64.json) manifest=1 ;;
        "Kgame-$version-darwin-arm64.zip") archive=1 ;;
      esac
      if (( manifest && archive )); then break; fi
    done
    (( manifest && archive )) || check_failed missing
  fi
  valid_version "$version" || check_failed invalid
  printf '%s\n' "$version"
  exit 0
fi

# Each vendor uses a different release manifest. Only stable Apple Silicon
# builds from that vendor can be activated. Never evaluate a remote script.
case "$provider" in
  claude) root=https://downloads.claude.ai/claude-code-releases; fetch "$root/latest" "$meta"; version="$(cat "$meta")" ;;
  grok) root=https://x.ai/cli/unified; fetch "$root/latest" "$meta"; version="$(cat "$meta")" ;;
  codex) root=https://registry.npmjs.org/@openai/codex; fetch "$root/latest" "$meta"; version="$(field "$meta" version)" ;;
esac
valid_version "$version" || fail 'unsupported CLI version'
if ! newer "$version" "$floor"; then
  [[ "$install" == 1 ]] || exit 0
  [[ "$version" == "$floor" ]] || fail 'unsupported CLI version'
fi
if [[ -f "$base/current" && ! -L "$base/current" ]]; then
  previous="$(head -c 32 "$base/current")"
  if valid_version "$previous" && [[ -x "$base/$previous/$provider" ]]; then
    newer "$version" "$previous" || exit 0
  fi
fi
out="$stage/release"
mkdir "$out"
case "$provider" in
  codex)
    fetch "$root/$version-darwin-arm64" "$meta"
    expected="$(field "$meta" dist.integrity)"
    fetch "$root/-/codex-$version-darwin-arm64.tgz" "$stage/dist.tgz" 150000000 300
    digest="$(/usr/bin/openssl dgst -sha512 -binary "$stage/dist.tgz" | /usr/bin/openssl base64 -A)"
    [[ "$expected" == "sha512-$digest" ]] || fail 'Codex package integrity'
    for tool in codex codex-code-mode-host; do
      /usr/bin/tar -xOf "$stage/dist.tgz" "package/vendor/aarch64-apple-darwin/bin/$tool" > "$out/$tool"
      verify "$out/$tool" "$tool" 2DC432GLL2
    done
    ;;
  claude|grok)
    if [[ "$provider" == claude ]]; then
      fetch "$root/$version/manifest.json" "$meta"
      sha="$(field "$meta" platforms.darwin-arm64.checksum)"
      url="$root/$version/darwin-arm64/claude"
      team=Q6L2SF6YDW
      identifier=com.anthropic.claude-code
    else
      identifier="agent-host-$version-macos-aarch64"
      url="$root/$identifier"
      fetch "$url.sha256" "$meta" 2048
      sha="$(awk 'NR==1 { print $1 }' "$meta")"
      team=5Y6N3AJ54S
    fi
    [[ "$sha" =~ ^[0-9a-f]{64}$ ]] || fail 'invalid checksum'
    fetch "$url" "$out/$provider" 536870912 300
    digest="$(/usr/bin/shasum -a 256 < "$out/$provider")"
    [[ "${digest%% *}" == "$sha" ]] || fail 'CLI integrity'
    verify "$out/$provider" "$identifier" "$team"
    ;;
esac

# Serialize activation across windows, then re-check the installed version.
# A descriptor lock is released by the kernel even if Kgame is killed.
lock="$base/.activation.lock"
[[ ! -L "$lock" && ( ! -e "$lock" || -f "$lock" ) ]] || fail 'invalid lock file'
exec 9>>"$lock"
/usr/bin/lockf -s -t 5 9 || fail 'activation in progress'
if [[ -f "$base/current" && ! -L "$base/current" ]]; then
  previous="$(head -c 32 "$base/current")"
  if valid_version "$previous" && [[ -x "$base/$previous/$provider" ]]; then
    newer "$version" "$previous" || exit 0
  fi
fi
if [[ -e "$base/$version" || -L "$base/$version" ]]; then
  [[ ! -L "$base/$version" && -d "$base/$version" ]] || fail 'invalid release path'
  for binary in "$out"/*; do
    existing="$base/$version/${binary##*/}"
    [[ ! -L "$existing" && -x "$existing" ]] && cmp -s "$binary" "$existing" || fail 'existing install differs'
  done
else
  mv "$out" "$base/$version"
fi
printf '%s\n' "$version" > "$stage/current"
[[ ! -d "$base/current" && ! -L "$base/current" ]] || fail 'invalid version path'
mv -f "$stage/current" "$base/current"
printf '%s\n' "$version"
