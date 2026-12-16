#!/bin/bash
# bash tests/app_update.sh [older/Kgame.app target/release-vX.Y.Z/assets [--live]]
# Signed fixtures opt in to a real bundle replacement in a disposable HOME.
# --live downloads the final release from GitHub. Never launch a GUI.
set -euo pipefail
umask 077
[[ $# == 0 || $# == 2 || ( $# == 3 && $3 == --live ) ]] || {
  echo "Usage: $0 [older/Kgame.app release-assets [--live]]" >&2; exit 2
}
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
root="$(cd "$(dirname "$0")/.." && pwd -P)"
temp="$(mktemp -d /private/tmp/kgame-update.XXXXXXXX)"
trap 'rm -rf "$temp"' EXIT
export HOME="$temp/home" TMPDIR="$temp/tmp"
app="$HOME/Test Applications/Kgame.app"
bin="$app/Contents/MacOS/Kgame"
helper="$temp/Test.app/Contents/Resources/kgame-app-update.sh"
mkdir -p "${helper%/*}" "${bin%/*}" "$TMPDIR"
fixture() {
  env -i PATH="$PATH" HOME="$HOME" TMPDIR="$TMPDIR" LANG=en_US.UTF-8 \
    KAR_CHAT_DIR="${custom_chats:-}" \
    GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_TERMINAL_PROMPT=0 "$@"
}
field() { plutil -extract "$2" raw -o - "$1"; }
identity() { stat -f '%d-%i' "$app"; }

# The old signed release predates this helper. Point the test copy at the
# unmodified bundle. Model the GUI parent and Launch Services at the boundary.
sed -e 's|^app=.*|app="$HOME/Test Applications/Kgame.app"|' \
    -e "s|/bin/ps|$temp/parent|g" -e "s|/usr/bin/open |$temp/launch |g" \
    -e "s|/usr/bin/curl|$temp/fetch|g" "$root/scripts/kgame-app-update.sh" > "$helper"
grep -qF "$temp/launch" "$helper"
cat > "$temp/parent" <<'MOCK'
#!/bin/bash
echo "$HOME/Test Applications/Kgame.app/Contents/MacOS/Kgame"
MOCK
cat > "$temp/fetch" <<'MOCK'
#!/bin/bash
set -euo pipefail
url="${!#}"
echo "$url" >> "$HOME/requests"
if [[ -f "$HOME/response" ]]; then
  case "$(cat "$HOME/response")" in
    gone) printf 404; exit 22 ;;
    timeout) printf 000; exit 28 ;;
  esac
fi
case "$url" in
  "$(head -1 "$HOME/expected")") file=feed ;;
  "$(tail -1 "$HOME/expected")") file=archive ;;
  *) exit 22 ;;
esac
[[ ! -e "$HOME/live" ]] || exec /usr/bin/curl "$@"
while [[ $1 != --output ]]; do shift; done
cp "$HOME/$file" "$2"
MOCK
cat > "$temp/launch" <<'MOCK'
#!/bin/bash
set -euo pipefail
echo "$*" >> "$HOME/launches"
unset KAR_CHAT_DIR
if [[ $# == 4 ]]; then
  [[ $2 == --env && $3 == "KAR_CHAT_DIR=$HOME/Chat Store" ]]
  export "$3"
  set -- "$1" "$4"
fi
[[ $# == 2 && $1 == -n && $2 == "$HOME/Test Applications/Kgame.app" ]]
bin="$2/Contents/MacOS/Kgame"
"$bin" --version >> "$HOME/versions"
if [[ -e "$HOME/fail-once" ]]; then rm "$HOME/fail-once"; exit 1; fi
cd "$HOME/My Project"
"$bin" --cli status --json > "$HOME/status"
MOCK
chmod +x "$helper" "$temp/parent" "$temp/fetch" "$temp/launch"

reject() {
  local expected=$1 before
  shift
  before="$(identity)"
  if fixture bash "$helper" "$@" > "$temp/out" 2> "$temp/err"; then
    echo "Unexpected success for $*" >&2; exit 1
  fi
  grep -qx "$expected" "$temp/out" || { cat "$temp/out" "$temp/err" >&2; exit 1; }
  [[ "$(identity)" == "$before" && ! -e "$HOME/launches" ]]
}
# A matching Info.plist alone cannot authorize replacement.
echo '{"CFBundleIdentifier":"ai.kense.kgame","CFBundleExecutable":"Kgame","CFBundleShortVersionString":"0.1.0","CFBundleVersion":"0.1.0","LSMinimumSystemVersion":"13.0"}' > "$app/Contents/Info.plist"
cp /usr/bin/true "$bin"
reject invalid prepare 1.0.0
test ! -e "$HOME/requests"
echo 'PASS untrusted application rejected before download'
if [[ $# == 0 ]]; then
  echo 'SKIP signed upgrade (pass an older signed app and a newer release assets directory)'
  exit 0
fi

rm -rf "$app"
ditto "$1" "$app"
codesign --verify --deep --strict -R='anchor apple generic and identifier "ai.kense.kgame" and certificate leaf[subject.OU] = "5L9P7TS6DM" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists' "$app"
old="$(field "$app/Contents/Info.plist" CFBundleShortVersionString)"
cp "$2/darwin-arm64.json" "$temp/manifest"
new="$(field "$temp/manifest" productVersion)"
[[ "$new" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
zip="Kgame-$new-darwin-arm64.zip"
cp "$2/$zip" "$temp/release.zip"
url="https://github.com/kense-labs/Kgame/releases/download/v$new"
printf '%s\n' "$url/darwin-arm64.json" "$url/$zip" > "$HOME/expected"
previous="$(identity)"
cache="${app%/*}/.kgame-update-$UID-$previous-$new/Kgame.app"

project="$HOME/My Project"
chat="$HOME/.kar-k/k-v1/chat-101-202"
mkdir -p "$project" "$chat" "$HOME/.kwrok"
cd "$project"
fixture git init -q -b main
printf '["%s"]\n' "$project" > "$HOME/.kwrok/projects.json"
echo '{"version":7,"dark_mode":true,"zh_locale":true,"enabled_clis":0}' > "$HOME/.kwrok/state.json"
echo '{"active_backend":1,"active_model":"fixture","ollama_url":"file:///no-model"}' > "$HOME/.kwrok/providers.json"
printf '{"chat":"chat-101-202","runtime":"openai","cwd":"%s","model":"fixture","turn":0,"status":"ready"}\n' "$project" > "$chat/0"
printf '{"chat":"chat-101-202","runtime":"openai","cwd":"%s","model":"fixture","turn":1,"prompt":"旧版的对话","answer":"saved reply","status":"completed"}\n' "$project" > "$chat/1"
profile_hashes() {
  (cd "$HOME/.kwrok" && shasum -a 256 state.json projects.json providers.json)
  (cd "$chat" && shasum -a 256 0 1)
}
profile_hashes > "$temp/sums"
check_profile() {
  [[ "$(field "$HOME/status" version)" == "$1" ]]
  [[ "$(field "$HOME/status" recent_messages.0.body)" == '旧版的对话' ]]
  [[ "$(field "$HOME/status" recent_messages.1.body)" == 'saved reply' ]]
  profile_hashes | cmp "$temp/sums" -
}
fixture "$bin" --cli status --json > "$HOME/status"
check_profile "$old"

for v in "$old" 0.0.0 1.0.0-beta '1.2.3/../file'; do reject invalid prepare "$v"; done
test ! -e "$HOME/requests"
reject network prepare "$new"
echo gone > "$HOME/response"
reject missing prepare "$new"
echo timeout > "$HOME/response"
reject timeout prepare "$new"
rm "$HOME/response"
cp "$temp/manifest" "$HOME/feed"
plutil -replace prerelease -bool true "$HOME/feed"
reject invalid prepare "$new"
cp "$temp/manifest" "$HOME/feed"
plutil -replace url -string https://example.invalid/Kgame.zip "$HOME/feed"
reject invalid prepare "$new"
cp "$temp/manifest" "$HOME/feed"
echo 'corrupt archive' > "$HOME/archive"
: > "$HOME/requests"
reject invalid prepare "$new"
cmp "$HOME/expected" "$HOME/requests"
test ! -d "$cache"
echo 'PASS no downgrade, network failure, invalid feed and corrupt ZIP preserve the old app'

prepare() {
  : > "$HOME/requests"
  fixture bash "$helper" prepare "$new" > "$temp/out" || {
    echo 'Download or validation failed' >&2
    cat "$temp/out" >&2
    return 1
  }
  [[ "$(cat "$temp/out")" == $'verifying\nready' ]]
  cmp "$HOME/expected" "$HOME/requests"
  [[ "$(identity)" == "$previous" && ! -e "$HOME/launches" && -d "$cache" ]]
}
cp "$temp/release.zip" "$HOME/archive"
prepare
# macOS may protect individual files once the helper has run --version.
ditto -x -k "$temp/release.zip" "$temp/changed"
echo 'modified after verification' >> "$temp/changed/Kgame.app/Contents/Resources/NOTICE"
mv "$cache" "$temp/verified.app"
mv "$temp/changed/Kgame.app" "$cache"
reject invalid install "$new"
echo 'PASS install revalidates the staged signature before quitting'

# Keep a short-lived parent alive through the armed acknowledgement. Check
# that the running copy stays in place until this parent actually exits.
install_and_wait() {
  rm -f "$HOME/status" "$HOME/versions" "$HOME/ack"
  fixture bash -eu -c '
    bash "$1" install "$2" > "$HOME/ack" &
    echo "$!" > "$HOME/worker"
    for ((i=0; i<200; i++)); do
      if grep -qx armed "$HOME/ack" 2>/dev/null; then
        [[ "$(stat -f "%d-%i" "$3")" == "$4" && ! -e "$HOME/launches" ]]
        if [[ "$5" == cancel ]]; then
          # Kgame can still refuse the handoff if saving a draft failed.
          kill -TERM "$!"
          if wait "$!"; then exit 1; fi
        fi
        exit 0
      fi
      kill -0 "$!" 2>/dev/null || break
      sleep .05
    done
    cat "$HOME/ack" >&2
    exit 1
  ' -- "$helper" "$new" "$app" "$previous" "${1:-install}"
  local worker i
  worker="$(cat "$HOME/worker")"
  for ((i=0; i<300; i++)); do
    if ! kill -0 "$worker" 2>/dev/null; then return; fi
    sleep .05
  done
  echo "Timed out waiting for installer" >&2; exit 1
}
prepare
install_and_wait cancel
[[ "$(identity)" == "$previous" && ! -e "$HOME/launches" && -d "$cache" ]]
profile_hashes | cmp "$temp/sums" -
echo 'PASS cancelled restart leaves the running application and staged update intact'
touch "$HOME/fail-once"
install_and_wait
[[ "$(identity)" == "$previous" ]]
[[ "$(awk '{print $2}' "$HOME/versions")" == "$new"$'\n'"$old" ]]
check_profile "$old"
echo 'PASS failed relaunch restores and reopens the old version'

rm -f "$HOME/launches"
custom_chats="$HOME/Chat Store"
mv "$HOME/.kar-k" "$custom_chats"
chat="$custom_chats/k-v1/chat-101-202"
if [[ ${3:-} == --live ]]; then touch "$HOME/live"; fi
prepare
install_and_wait
[[ "$(cat "$HOME/launches")" == "-n --env KAR_CHAT_DIR=$custom_chats $app" ]]
[[ "$(awk '{print $2}' "$HOME/versions")" == "$new" ]]
[[ ! -e "${cache%/*}" ]]
codesign --verify --deep --strict "$app"
check_profile "$new"
echo "PASS $old to $new download, install and headless relaunch with chat and settings intact"
