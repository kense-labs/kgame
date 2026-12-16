#!/bin/bash
# One explicit selection per process. No global npm, package hooks or login.
set -euo pipefail
umask 077
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
fail() { printf 'kgame CLI: %s\n' "$1" >&2; exit 1; }
usage() { echo 'expected one of gemini, opencode, copilot, qwen, pi, kilo' >&2; exit 2; }
[[ $# == 1 ]] || usage
id=$1
native=''
case "$id" in
  gemini)   pkg=@google/gemini-cli; version=0.74.0; entry=bundle/gemini.js ;;
  opencode) pkg=opencode-ai; version=1.19.6; entry=bin/opencode.exe; native=opencode-darwin-arm64 ;;
  copilot)  pkg=@github/copilot; version=1.0.127; entry=npm-loader.js; native=@github/copilot-darwin-arm64 ;;
  qwen)     pkg=@qwen-code/qwen-code; version=0.30.3; entry=cli-entry.js ;;
  pi)       pkg=@earendil-works/pi-coding-agent; version=1.10.0; entry=dist/bundle/cli.js ;;
  kilo)     pkg=@kilocode/cli; version=7.9.0; entry=bin/kilo; native=@kilocode/cli-darwin-arm64 ;;
  *) usage ;;
esac
[[ $EUID != 0 && "$(/usr/bin/uname -s)" == Darwin && "$(/usr/sbin/sysctl -n hw.optional.arm64)" == 1 ]] ||
  fail 'requires Apple Silicon and a non-root user'
[[ "${HOME:-}" == /* && "$HOME" != / && -d "$HOME" && "$HOME" != *:* ]] || fail 'invalid home'
base="$HOME/.kwrok/cli"
for dir in "$HOME/.kwrok" "$base"; do
  [[ ! -L "$dir" ]] || fail 'refusing linked install directory'
  /bin/mkdir -p "$dir"
  [[ -d "$dir" && -O "$dir" ]] || fail 'invalid install directory'
done
cd "$base"
node=node-v24.24.0-darwin-arm64
sha=a729e07b7a04780eaf657544ab0a6d6c25a64a06f835cbc4caf50d9fe4126e14
runtime="$base/$node"
dest="$base/$id"
lock="$base/.install.lock"
[[ ! -L "$lock" && ( ! -e "$lock" || ( -f "$lock" && -O "$lock" ) ) ]] || fail 'invalid lock'
exec 9>>"$lock"
/usr/bin/lockf -s -t 5 9 || fail 'another installer is busy'
tmp=''
child=''
cleanup() {
  local status=$?
  trap '' HUP INT TERM
  if [[ -n "$child" ]]; then
    kill -TERM "$child" 2>/dev/null || true
    wait "$child" 2>/dev/null || true
  fi
  if [[ -n "$tmp" && -d "$tmp" && ! -L "$tmp" ]]; then /bin/rm -rf "$tmp"; fi
  case "$status" in 0|129|130|143) exit "$status" ;; *) exit 1 ;; esac
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
run() {
  "$@" 9>&- &
  child=$!
  local status=0
  wait "$child" || status=$?
  child=''
  return "$status"
}
publish() {
  [[ ! -e "$2" && ! -L "$2" ]] || fail 'destination already exists'
  /bin/mv -hn "$1" "$2"
  [[ ! -e "$1" && -d "$2" && ! -L "$2" ]] || fail 'activation failed'
}
npm=lib/node_modules/npm/bin/npm-cli.js
verify_node() {
  [[ -d "$1" && -O "$1" && ! -L "$1" && -f "$1/bin/node" && -x "$1/bin/node" &&
     ! -L "$1/bin/node" && -s "$1/$npm" && ! -L "$1/$npm" && -f "$1/.verified" ]] &&
    (cd "$1" && /usr/bin/shasum -a 256 bin/node "$npm") | /usr/bin/cmp -s - "$1/.verified"
}
launcher() {
  cat <<EOF
#!/bin/bash
set -eu
base="\${0%/*}/../.."
export PATH="\$base/$node/bin:\${PATH:-/usr/bin:/bin:/usr/sbin:/sbin}"
exec "\$base/$id/node_modules/.bin/$id" "\$@"
EOF
}
verify_tool() {
  local root="$1" modules="$1/node_modules"
  [[ -d "$root" && ! -L "$root" && -O "$root" && -f "$root/bin/$id" &&
     -x "$root/bin/$id" && ! -L "$root/bin/$id" ]] || return 1
  launcher | /usr/bin/cmp -s - "$root/bin/$id" || return 1
  [[ -x "$modules/.bin/$id" && -s "$modules/$pkg/$entry" &&
     "$(/usr/bin/readlink -f "$modules/.bin/$id")" == "$(/usr/bin/readlink -f "$root")/node_modules/$pkg/$entry" &&
     "$(/usr/bin/plutil -extract name raw "$modules/$pkg/package.json")" == "$pkg" &&
     "$(/usr/bin/plutil -extract version raw "$modules/$pkg/package.json")" == "$version" ]] || return 1
  # npm can report success when an optional platform package was skipped.
  [[ -z "$native" || ( -d "$modules/$native" &&
     "$(/usr/bin/plutil -extract version raw "$modules/$native/package.json")" == "$version" ) ]]
}
if [[ -e "$dest" || -L "$dest" ]]; then
  verify_tool "$dest" || fail "existing $id installation differs, left untouched"
fi
tmp="$(/usr/bin/mktemp -d "$base/.install-$id.XXXXXXXXXXXX")"
if [[ ! -e "$runtime" && ! -L "$runtime" ]]; then
  run /usr/bin/curl -q --fail --silent --show-error --proto '=https' --connect-timeout 15 --max-time 240 \
    --max-filesize 100000000 --output "$tmp/node.tgz" "https://nodejs.org/dist/v24.24.0/$node.tar.gz" ||
    fail 'Node download failed'
  digest="$(/usr/bin/shasum -a 256 < "$tmp/node.tgz")"
  [[ "${digest%% *}" == "$sha" ]] || fail 'Node archive checksum mismatch'
  run /usr/bin/tar -xzf "$tmp/node.tgz" -C "$tmp" || fail 'Node extraction failed'
  (cd "$tmp/$node" && /usr/bin/shasum -a 256 bin/node "$npm" > .verified)
  verify_node "$tmp/$node" || fail 'incomplete Node runtime'
  publish "$tmp/$node" "$runtime"
else
  verify_node "$runtime" || fail 'existing Node runtime differs, left untouched'
fi
if [[ ! -e "$dest" && ! -L "$dest" ]]; then
  out="$tmp/tool"
  /bin/mkdir -p "$out/bin" "$tmp/home" "$tmp/cache"
  cd "$out"
  run /usr/bin/env -i HOME="$tmp/home" TMPDIR="$tmp" PATH="$runtime/bin:$PATH" \
    NODE_OPTIONS=--max-old-space-size=512 npm_config_userconfig=/dev/null npm_config_globalconfig="$tmp/globalrc" \
    "$runtime/bin/node" "$runtime/$npm" install --prefix "$out" --cache "$tmp/cache" \
    --registry=https://registry.npmjs.org/ --no-fund --no-audit --no-save --no-package-lock \
    --no-update-notifier --ignore-scripts --include=optional --omit=dev --maxsockets=4 \
    --fetch-retries=1 --fetch-timeout=60000 "$pkg@$version" >&2 || fail "$id installation failed"
  launcher > "$out/bin/$id"
  /bin/chmod 700 "$out/bin/$id"
  cd "$base"
  verify_tool "$out" || fail "$id entry or platform package missing"
  publish "$out" "$dest"
fi
verify_tool "$dest" || fail "$id activation failed"
printf '%s %s\n' "$id" "$version"
