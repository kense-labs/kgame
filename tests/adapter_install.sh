#!/bin/bash
# Fake transport and fake Node tarball. Never run a package or access npm.
set -euo pipefail
src="$(cd "$(dirname "$0")/.." && pwd)/scripts/kwork-adapter-install.sh"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/kwork-adapter.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
export HOME="$PWD/home with spaces"
base="$HOME/.kwrok/cli"
node=node-v24.24.0-darwin-arm64
mkdir -p "$HOME" "$node/bin" "$node/lib/node_modules/npm/bin"
echo mock > "$node/lib/node_modules/npm/bin/npm-cli.js"
cat > "$node/bin/node" <<'MOCK'
#!/bin/bash
set -euo pipefail
[[ "$1" == */npm/bin/npm-cli.js && "$2" == install && "$3" == --prefix && "$4" == "$PWD" ]]
[[ "$PATH" == */node-v24.24.0-darwin-arm64/bin:/usr/bin:/bin:/usr/sbin:/sbin ]]
[[ "$NODE_OPTIONS" == --max-old-space-size=512 && "$npm_config_userconfig" == /dev/null ]]
[[ "$*" == *--ignore-scripts* && "$*" == *--registry=https://registry.npmjs.org/* && "$*" == *--include=optional* ]]
test ! -e "$HOME/.npmrc"
base="$(dirname "$TMPDIR")"
spec="${!#}"
echo "$spec" >> "$base/requests"
if [[ -f "$base/fail" ]]; then exit 17; fi
if [[ -f "$base/cancel" ]]; then touch "$base/started"; exec /bin/sleep 12; fi
native=''
case "$spec" in
  @google/gemini-cli@0.74.0) id=gemini; entry=bundle/gemini.js ;;
  opencode-ai@1.19.6) id=opencode; entry=bin/opencode.exe; native=opencode-darwin-arm64 ;;
  @github/copilot@1.0.127) id=copilot; entry=npm-loader.js; native=@github/copilot-darwin-arm64 ;;
  @qwen-code/qwen-code@0.30.3) id=qwen; entry=cli-entry.js ;;
  @earendil-works/pi-coding-agent@1.10.0) id=pi; entry=dist/bundle/cli.js ;;
  @kilocode/cli@7.9.0) id=kilo; entry=bin/kilo; native=@kilocode/cli-darwin-arm64 ;;
  *) exit 19 ;;
esac
pkg="${spec%@*}"
mkdir -p "node_modules/$pkg/$(dirname "$entry")" node_modules/.bin
printf '{"name":"%s","version":"%s"}' "$pkg" "${spec##*@}" > "node_modules/$pkg/package.json"
if [[ -n "$native" && ! -e "$base/partial" ]]; then
  mkdir -p "node_modules/$native"
  printf '{"name":"%s","version":"%s"}' "$native" "${spec##*@}" > "node_modules/$native/package.json"
fi
printf '#!/bin/bash\ntouch "%s/ran"\nexit 30\n' "$base" > "node_modules/$pkg/$entry"
chmod +x "node_modules/$pkg/$entry"
ln -s "../$pkg/$entry" "node_modules/.bin/$id"
MOCK
cat > fetch <<'MOCK'
#!/bin/bash
set -eu
while [[ "$1" != --output ]]; do shift; done
[[ "$3" == https://nodejs.org/dist/v24.24.0/node-v24.24.0-darwin-arm64.tar.gz ]]
echo get >> "$HOME/downloads"
cp "$HOME/archive" "$2"
MOCK
chmod +x fetch "$node/bin/node"
tar -czf node.tar.gz "$node"
sha="$(shasum -a 256 < node.tar.gz)"
sed -e 's|/usr/bin/curl -q|"$HOME/../fetch" -q|' -e "s/^sha=.*/sha=${sha%% *}/" "$src" > install
! grep -q /usr/bin/curl install || exit 1
grep -q '^sha=a729e07b7a04780eaf657544ab0a6d6c25a64a06f835cbc4caf50d9fe4126e14$' "$src"
expect() {
  local code="$1" result=0
  shift
  /bin/bash install "$@" > log 2> err || result=$?
  [[ $result == "$code" ]] || { cat err; echo "unexpected status $result for $*"; exit 1; }
}
expect 2
expect 2 ../pi
expect 2 gemini kilo
test ! -e "$base"
echo corrupt > "$HOME/archive"
expect 1 pi
test ! -e "$base/$node"
cp node.tar.gz "$HOME/archive"
touch "$base/fail"
expect 1 pi
test ! -e "$base/pi"
rm "$base/fail"
touch "$base/partial"
expect 1 copilot
test ! -e "$base/copilot"
touch "$base/cancel"
/bin/bash install qwen > log 2> err &
pid=$!
for ((n=0;n<100;n++)); do [[ ! -f "$base/started" ]] || break; sleep 0.03; done
test -f "$base/started"
kill -TERM "$pid"
status=0
wait "$pid" || status=$?
[[ $status == 143 && ! -e "$base/qwen" ]]
rm "$base/partial" "$base/cancel"
: > "$base/requests"
for id in gemini opencode copilot qwen pi kilo; do
  expect 0 "$id"
  grep -q "^$id " log
  file="$base/$id/bin/$id"
  test -x "$file"
  /bin/bash -n "$file"
  grep -Fq "$node/bin" "$file"
  expect 0 "$id"
done
[[ $(wc -l < "$base/requests") -eq 6 && $(wc -l < "$HOME/downloads") -eq 2 ]]
echo untouched > "$base/pi/bin/pi"
expect 1 pi
[[ "$(cat "$base/pi/bin/pi")" == untouched ]]
echo wrong >> "$base/$node/bin/node"
expect 1 gemini
test ! -e "$base/ran"
test -z "$(find "$base" -name '.install-*' -print)"
echo 'PASS six isolated adapters, pinned runtime, cancellation, platform checks, idempotence and no overwrite'
