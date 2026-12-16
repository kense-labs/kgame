#!/bin/bash
# Network-free update tests. The only substitution in the disposable
# harness is the download transport. Keep Apple's real signature checks.
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD"
temp="$(mktemp -d "${TMPDIR:-/tmp}/kgame-updates.XXXXXXXX")"
trap 'rm -rf "$temp"' EXIT
export HOME="$temp/home"
mkdir "$HOME"
base="$HOME/.kwrok/updates"
cat > "$temp/fetch" <<'MOCK'
#!/bin/bash
set -euo pipefail
while [[ "$1" != --output ]]; do shift; done
dest="$2"
case "$(cat "$HOME/response" 2>/dev/null || true)" in
  gone) printf 404; exit 22 ;;
  timeout) printf 000; exit 28 ;;
esac
case "$3" in
  https://github.com/kense-labs/Kgame/releases/latest/download/darwin-arm64.json) cp "$HOME/feed" "$dest" ;;
  https://api.github.com/repos/kense-labs/Kgame/releases/latest) cp "$HOME/release" "$dest" ;;
  https://registry.npmjs.org/@openai/codex/latest) cp "$HOME/codex" "$dest" ;;
  https://registry.npmjs.org/@openai/codex/*-darwin-arm64) cp "$HOME/integrity" "$dest" ;;
  https://registry.npmjs.org/@openai/codex/-/*.tgz) cp "$HOME/archive" "$dest" ;;
  https://x.ai/cli/unified/latest|https://downloads.claude.ai/claude-code-releases/latest) cp "$HOME/latest" "$dest" ;;
  https://x.ai/cli/unified/*.sha256) shasum -a 256 "$HOME/payload" > "$dest" ;;
  https://downloads.claude.ai/claude-code-releases/*/manifest.json)
    printf '{"platforms":{"darwin-arm64":{"checksum":"%s"}}}' "$(shasum -a 256 "$HOME/payload"|cut -d' ' -f1)" > "$dest" ;;
  https://x.ai/cli/unified/*|https://downloads.claude.ai/claude-code-releases/*/darwin-arm64/claude) cp "$HOME/payload" "$dest" ;;
  *) exit 5 ;;
esac
MOCK
chmod +x "$temp/fetch"
sed 's|/usr/bin/curl -q|"$HOME/../fetch" -q|' scripts/kgame-update.sh > "$temp/updater"
run_update() { bash "$temp/updater" "$1"; }
reject() {
  if run_update "$1" > "$temp/stdout" 2>"$temp/stderr"; then echo "accepted invalid $1 update" >&2; exit 1; fi
}
printf '{"productVersion":"0.10.2","prerelease":false}' > "$HOME/feed"
test "$(run_update app)" = '0.10.2'
echo gone > "$HOME/response"
reject app
grep -qx missing "$temp/stdout"
echo timeout > "$HOME/response"
reject app
grep -qx timeout "$temp/stdout"
rm "$HOME/response"
for v in '0.1.2/../file' '0.3' '0.4.3.0' '1.2.3-beta.2' '01.2.3' '12.45.+6'; do
  printf '{"productVersion":"%s","prerelease":false}' "$v" > "$HOME/feed"
  reject app
  grep -qx invalid "$temp/stdout"
done
printf '{"productVersion":"1.2.3","prerelease":true}' > "$HOME/feed"
reject app
rm "$HOME/feed"
for assets in '[]' '[{"name":"Kgame-1.2.3-darwin-arm64.zip"}]' '[{"name":"darwin-arm64.json"},{"name":"Kgame-1.2.2-darwin-arm64.zip"}]'; do
  printf '{"tag_name":"v1.2.3","draft":false,"prerelease":false,"assets":%s}' "$assets" > "$HOME/release"
  reject app
  grep -qx missing "$temp/stdout"
done
printf '{"tag_name":"v1.2.3","draft":false,"prerelease":false,"assets":[{"name":"Kgame-1.2.3-darwin-arm64.zip"},{"name":"darwin-arm64.json"}]}' > "$HOME/release"
test "$(run_update app 2>/dev/null)" = '1.2.3'
printf '{"tag_name":"v3.0.0","draft":true,"prerelease":false}' > "$HOME/release"
reject app
echo 'PASS stable feed, GitHub fallback and malformed version rejection'

echo '1.0.0' > "$HOME/latest"
test -z "$(run_update grok)"
test -z "$(run_update claude)"
echo '99.1.0' > "$HOME/latest"
printf "int main(void){return 0;}" | /usr/bin/clang -arch arm64 -x c - -o "$HOME/payload"
for name in claude grok; do
  reject "$name"
  grep -Eq 'requirement|satisfy|signature|signed' "$temp/stderr" || { cat "$temp/stderr"; exit 1; }
  test ! -e "$base/$name/current"
done
printf '{"version":"0.178.1"}' > "$HOME/codex"
printf '{"dist":{"integrity":"sha512-incorrect"}}' > "$HOME/integrity"
printf 'bad archive' > "$HOME/archive"
reject codex
grep -q 'Codex package integrity' "$temp/stderr"
test ! -e "$base/codex/current"
echo 'PASS vendor signatures, package integrity and no downgrade'

# An existing signed archive can exercise an isolated first install
# without fetching a CLI during a build or a test.
cache="$root/target/cache/kgame-cli/codex-0.178.0-darwin-arm64.tgz"
if [[ -s "$cache" ]]; then
  cp "$temp/updater" "$temp/kgame-update.sh"
  cp scripts/kgame-cli-install.sh "$temp/"
  cp "$cache" "$HOME/archive"
  printf '{"version":"0.178.0"}' > "$HOME/codex"
  hash="$(openssl dgst -sha512 -binary "$HOME/archive" | openssl base64 -A)"
  printf '{"dist":{"integrity":"sha512-%s"}}' "$hash" > "$HOME/integrity"
  # An empty lock file left by a prior process must not block activation.
  touch "$base/codex/.activation.lock"
  test -z "$(run_update codex)"
  test ! -e "$base/codex/current"
  test "$(bash "$temp/kgame-cli-install.sh" codex)" = '0.178.0'
  for f in codex codex-code-mode-host; do
    cmp "$base/codex/0.178.0/$f" "$root/target/cache/kgame-cli/codex-0.178.0-darwin-arm64/$f"
  done
  test -z "$(run_update codex)"
  printf '{"version":"0.179.0"}' > "$HOME/codex"
  echo broken > "$HOME/archive"
  reject codex
  test "$(cat "$base/codex/current")" = '0.178.0'
  test ! -e "$base/codex/0.179.0"
  echo 'PASS signed Codex and host activated together, broken update preserves installed version'
fi
test -z "$(find "$base" -name '.stage.*' -print)"
