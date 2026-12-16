#!/bin/bash
# Kgame invokes this helper directly, once to prepare and once to install.
# Keep the download next to the running .app so installation is a single
# filesystem exchange. No preferences, chats or CLI installations are moved.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin LC_ALL=C
umask 077
shopt -s dotglob nullglob
pid=$PPID
exec 3>&1 >/dev/null
problem=failed
temp=
fail() { problem=$1; exit 1; }
identity() { /usr/bin/stat -f '%d-%i' "$1"; }
cleanup() {
  local status=$?
  if [[ -n "$temp" && -d "$temp" && ! -L "$temp" && -O "$temp" && "$(identity "$temp")" == "${temp_id:-}" ]]; then
    /usr/bin/find -x "$temp" -depth -delete || :
  fi
  if (( status )); then printf '%s\n' "$problem" >&3; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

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
field() { /usr/bin/plutil -extract "$2" raw -expect "${3:-string}" -o - "$1"; }
fetch() {
  local status rc
  # Keep diagnostics off the progress pipe. Retry only transient errors and
  # leave enough time for signature checks within the parent's deadline.
  if status="$(/usr/bin/curl -q --fail --silent --location --proto '=https' --proto-redir '=https' \
      --retry 2 --retry-delay 1 --retry-max-time 35 --write-out '%{http_code}' \
      --max-redirs 5 --connect-timeout 10 --max-time "$4" --max-filesize "$3" \
      --output "$2" "$1")"; then return 0; else rc=$?; fi
  case "$status" in 404|410) fail missing ;; esac
  case "$rc" in
    23) fail readonly ;;
    28) fail timeout ;;
    63) fail invalid ;;
    *) fail network ;;
  esac
}

# Both the installed and incoming app must satisfy Kgame's Developer ID
# requirement. file(1) works on Macs without Xcode command line tools.
requirement='anchor apple generic and identifier "ai.kense.kgame" and certificate leaf[subject.OU] = "5L9P7TS6DM" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists'
verify_bundle() {
  local info="$1/Contents/Info.plist" exe="$1/Contents/MacOS/Kgame" other minimum
  [[ -d "$1" && ! -L "$1" ]] || return 1
  other="$(/usr/bin/find -x "$1" ! -type d ! -type f -print -quit)" || return 1
  [[ -z "$other" && -f "$exe" && -x "$exe" &&
     "$(field "$info" CFBundleIdentifier)" == ai.kense.kgame &&
     "$(field "$info" CFBundleExecutable)" == Kgame &&
     "$(field "$info" CFBundleVersion)" == "$2" &&
     "$(field "$info" CFBundleShortVersionString)" == "$2" &&
     "$(/usr/bin/file -b "$exe")" == *'Mach-O 64-bit executable arm64'* ]] || return 1
  minimum="$(field "$info" LSMinimumSystemVersion)" || return 1
  [[ "$minimum" == *.*.* ]] || minimum+=.0
  valid_version "$minimum" && ! newer "$minimum" "$system" || return 1
  /usr/bin/codesign --verify --deep --strict -R="$requirement" "$1" &&
    /usr/sbin/spctl --assess --type execute "$1"
}
private_stage() {
  [[ -d "$1" && ! -L "$1" && -O "$1" && "$(/usr/bin/stat -f '%Lp' "$1")" == 700 ]] || return 1
  local entries=("$1"/*)
  [[ ${#entries[@]} == 1 && "${entries[0]}" == "$1/Kgame.app" &&
     -d "$1/Kgame.app" && ! -L "$1/Kgame.app" && -O "$1/Kgame.app" ]]
}
verify_stage() {
  local reported
  private_stage "$1" && verify_bundle "$1/Kgame.app" "$version" || return 1
  # Check that dyld can actually load the signed candidate on this Mac.
  # --version exits before GUI or profile initialization.
  reported="$(/usr/bin/env -i PATH="$PATH" LANG=en_US.UTF-8 HOME="$1" \
    "$1/Kgame.app/Contents/MacOS/Kgame" --version)" || return 1
  [[ "$reported" == "Kgame $version" || "$reported" == "Kgame $version "* ]]
}

# Validate with the same libarchive reader used for extraction. Public ZIPs
# contain only ordinary files and directories (including AppleDouble data).
verify_archive() {
  local magic
  IFS= read -rn 4 magic < "$1" && [[ "$magic" == $'PK\003\004' ]] || return 1
  /usr/bin/tar -tvf "$1" | /usr/bin/awk '
    NF != 9 || $1 !~ /^[-d][r-][w-][x-][r-]-[x-][r-]-[x-]$/ || $5 !~ /^[0-9]+$/ { exit 1 }
    $9 !~ /^Kgame[.]app\/([a-zA-Z0-9._-]+\/)*[a-zA-Z0-9._-]*$/ || $9 ~ /\/[.][.]?(\/|$)/ { exit 1 }
    { name=tolower($9); sub(/\/$/, "", name); bytes+=$5 }
    seen[name]++ || NR > 8192 || bytes > 1073741824 { exit 1 }
    END { if (!NR) exit 1 }
  '
}

# macOS mv cannot exchange two directories. Call renamex_np directly via
# the system JavaScript bridge, passing paths as arguments, never as code.
rename_bundle() {
  /usr/bin/osascript -l JavaScript - "$1" "$2" "$3" <<'JS'
function run(args) {
    ObjC.bindFunction("renamex_np", ["int", ["char *", "char *", "unsigned int"]])
    const RENAME_SWAP = 2, RENAME_EXCL = 4, RENAME_NOFOLLOW_ANY = 16
    const mode = args[2] === "swap" ? RENAME_SWAP : RENAME_EXCL
    if ($.renamex_np(args[0], args[1], mode | RENAME_NOFOLLOW_ANY) !== 0) throw Error("rename failed")
}
JS
}

[[ $# == 2 && ( "$1" == prepare || "$1" == install ) && "$EUID" != 0 &&
   "$0" == /*.app/Contents/Resources/kgame-app-update.sh && ! -L "$0" ]] || fail invalid
version=$2
valid_version "$version" || fail invalid
app="${0%/Contents/Resources/kgame-app-update.sh}"
cd -P "${app%/*}" || fail readonly
parent=$PWD
app="$parent/${app##*/}"
[[ -d "$app" && ! -L "$app" ]] || fail invalid
# macOS can deny in-place writes to a launched bundle even when its owner
# can exchange the whole directory. Respect the owner's read-only mode and
# require actual write access to the parent where the exchange takes place.
[[ "$app" != */AppTranslocation/* && -w "$parent" &&
   ( -w "$app" || ( -O "$app" && "$(/usr/bin/stat -f '%Sp' "$app")" == d?w* ) ) ]] || fail readonly
system="$(/usr/bin/sw_vers -productVersion)"
[[ "$system" == *.*.* ]] || system+=.0
valid_version "$system" || fail invalid

# Lock the installed directory itself, with no persistent lock file. Stages
# are specific to the user, installation (device/inode) and expected version.
original="$(identity "$app")"
exec 9<"$app"
/usr/bin/lockf -s -t 0 9 || fail busy
current="$(field "$app/Contents/Info.plist" CFBundleShortVersionString)" || fail invalid
valid_version "$current" && newer "$version" "$current" || fail invalid
[[ "$(identity "$app")" == "$original" ]] && verify_bundle "$app" "$current" || fail invalid
stage="$parent/.kgame-update-$UID-$original-$version"
incoming="$stage/Kgame.app"

if [[ "$1" == prepare ]]; then
  temp="$(/usr/bin/mktemp -d "$parent/.kgame-download.XXXXXXXXXXXX")" || fail readonly
  temp_id="$(identity "$temp")"
  base="https://github.com/kense-labs/Kgame/releases/download/v$version"
  url="$base/Kgame-$version-darwin-arm64.zip"
  meta="$temp/feed.json"
  zip="$temp/update.zip"
  fetch "$base/darwin-arm64.json" "$meta" 2097152 25
  [[ "$(field "$meta" prerelease bool)" == false && "$(field "$meta" productVersion)" == "$version" &&
     "$(field "$meta" url)" == "$url" ]] || fail invalid
  sha="$(field "$meta" sha256hash)" || fail invalid
  [[ "$sha" =~ ^[0-9a-f]{64}$ ]] || fail invalid
  fetch "$url" "$zip" 536870912 300
  printf 'verifying\n' >&3
  digest="$(/usr/bin/shasum -a 256 < "$zip")"
  [[ "${digest%% *}" == "$sha" ]] && verify_archive "$zip" || fail invalid
  /bin/mkdir "$temp/unpacked"
  ( umask 022; /usr/bin/tar -xf "$zip" --no-same-owner -C "$temp/unpacked" ) || fail invalid
  verify_stage "$temp/unpacked" || fail invalid

  # Replace an interrupted or damaged download only inside our private
  # staging directory. An unexpected entry or link is never followed.
  mode=publish
  if [[ -e "$stage" || -L "$stage" ]]; then
    private_stage "$stage" || fail invalid
    mode=swap
  fi
  [[ "$(identity "$app")" == "$original" ]] || fail invalid
  rename_bundle "$temp/unpacked" "$stage" "$mode" || fail failed
  printf 'ready\n' >&3
  exit 0
fi

# The requester must still be running this particular installed app. Retain
# its lock and close the pipes before Kgame performs normal shutdown.
verify_stage "$stage" || fail invalid
candidate="$(identity "$incoming")"
# ps escapes non-ASCII filenames in the C locale.
requester="$(LC_ALL=en_US.UTF-8 /bin/ps -ww -p "$pid" -o comm=)" || fail invalid
[[ "$pid" -gt 1 && "$requester" -ef "$app/Contents/MacOS/Kgame" ]] || fail invalid
[[ -z "${KAR_CHAT_DIR:-}" || "$KAR_CHAT_DIR" == /* ]] || fail invalid
trap '' HUP
printf 'armed\n' >&3
trap - EXIT
exec 3>&- 2>/dev/null </dev/null
SECONDS=0
while kill -0 "$pid" 2>/dev/null; do
  (( SECONDS < 300 )) || exit 1
  /bin/sleep 0.2
done

relaunch() {
  if [[ -n "${KAR_CHAT_DIR:-}" ]]; then
    /usr/bin/open -n --env "KAR_CHAT_DIR=$KAR_CHAT_DIR" "$app"
  else
    /usr/bin/open -n "$app"
  fi
}
swapped() {
  [[ ! -L "$stage" && "$(identity "$app")" == "$candidate" && "$(identity "$incoming")" == "$original" ]]
}

# Revalidate after the wait. If another installer has taken over, leave
# its app alone. If the candidate has changed, reopen the verified original.
[[ "$(identity "$app")" == "$original" ]] && verify_bundle "$app" "$current" || exit 1
if ! verify_stage "$stage" || [[ "$(identity "$incoming")" != "$candidate" ]] ||
   [[ "$(identity "$app")" != "$original" ]] || ! rename_bundle "$app" "$incoming" swap; then
  [[ "$(identity "$app")" == "$original" ]] && relaunch
  exit 1
fi
swapped || exit 1
if ! relaunch; then
  # Launch Services can take time to report an error. Never roll back over
  # a different installation or reopen a modified backup.
  swapped && verify_bundle "$incoming" "$current" && swapped || exit 1
  rename_bundle "$app" "$incoming" swap || exit 1
  relaunch
  exit 1
fi
# Only discard the old app once Launch Services accepted the new one.
if swapped; then
  /usr/bin/find -x "$incoming" -depth -delete
  /bin/rmdir "$stage"
fi
