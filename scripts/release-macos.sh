#!/bin/bash
# Package the public arm64 build. Publication is a separate CI step.
set +x
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
export LC_ALL=C
umask 022
fail() { printf 'kgame packaging failed: %s\n' "$1" >&2; exit 1; }
[[ $# -le 1 ]] || fail 'unexpected arguments'
preview=0
case "${1:-}" in
  '') ;;
  --prepare) preview=1 ;;
  --help|-h)
    cat <<'HELP'
Usage: bash scripts/release-macos.sh [--prepare]
Input: target/Kgame.app built by scripts/macos-kgame-app.sh.
Default: Developer ID signing and Apple notarization. See scripts/release-macos.md.
--prepare: local preview ZIP, DMG, inventory and checksums only. No credentials needed.
HELP
    exit 0 ;;
  *) fail 'expected --prepare or no arguments' ;;
esac
[[ "$(uname -s)" == Darwin ]] || fail 'macOS required'
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
source_app="$root/target/Kgame.app"
entitlements="$root/scripts/kgame.entitlements"
[[ -d "$source_app" && ! -L "$source_app" ]] || fail 'build target/Kgame.app first'
contents="$source_app/Contents"
for private in claude grok codex codex-code-mode-host; do
  for file in "$contents/Helpers/$private" "$contents/Resources/$private-build.txt"; do
    [[ ! -e "$file" && ! -L "$file" ]] || fail 'rebuild without bundled CLI helpers'
  done
done
field() { plutil -extract "$2" raw -o - "$1"; }
version="$(field "$contents/Info.plist" CFBundleShortVersionString)"
[[ "$version" =~ ^(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})$ ]] || fail 'invalid app version'
[[ "$version" == "$(awk -F'"' '/^[[:space:]]*version[[:space:]]*=/ {print $2; exit}' k.kcl)" ]] || fail 'stale app version'
tag="v$version"
[[ "${TAG:-$tag}" == "$tag" ]] || fail 'TAG and app version differ'
commit="$(git rev-parse --verify HEAD)"
target="$root/target/release-$tag"
suffix="$version-darwin-arm64"
volume=kgame
checksums=SHA256SUMS-darwin-arm64.txt
developer_id='anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists'
if (( preview )); then
  target="$root/target/preview-$tag"
  suffix="local-preview-$suffix"
  volume="kgame Local Preview"
  checksums=SHA256SUMS-local-preview-darwin-arm64.txt
else
  [[ -n "${APPLE_SIGNING_IDENTITY:-}" && "$APPLE_SIGNING_IDENTITY" != - ]] || fail 'set APPLE_SIGNING_IDENTITY to a Developer ID Application identity'
  signing=(--force --timestamp --sign "$APPLE_SIGNING_IDENTITY")
  if [[ -n "${APPLE_SIGNING_KEYCHAIN:-}" ]]; then signing+=(--keychain "$APPLE_SIGNING_KEYCHAIN"); fi
  if [[ -n "${APPLE_NOTARY_PROFILE:-}" ]]; then
    auth=(--keychain-profile "$APPLE_NOTARY_PROFILE")
  else
    [[ -n "${APPLE_API_KEY_ID:-}" && -n "${APPLE_API_ISSUER_ID:-}" && -f "${APPLE_API_KEY_PATH:-}" ]] ||
      fail 'set APPLE_NOTARY_PROFILE or APPLE_API_KEY_PATH, APPLE_API_KEY_ID and APPLE_API_ISSUER_ID'
    auth=(--key "$APPLE_API_KEY_PATH" --key-id "$APPLE_API_KEY_ID" --issuer "$APPLE_API_ISSUER_ID")
  fi
  xcrun --find notarytool >/dev/null
  xcrun --find stapler >/dev/null
  [[ "$(spctl --status)" == 'assessments enabled' ]] || fail 'Gatekeeper assessment unavailable'
fi
[[ ! -e "$target" && ! -L "$target" ]] || fail "destination already exists: $target"
zip="Kgame-$suffix.zip"
dmg="Kgame-Installer-$suffix.dmg"
tmp="$(mktemp -d "$root/target/.kgame-package.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
out="$tmp/result"
assets="$out/assets"
app="$out/Kgame.app"
mkdir -p "$assets"
ditto "$source_app" "$app"

# KStudio retains its own Developer ID seal.
verify_bundle() {
  local c="$1/Contents" info="$1/Contents/Info.plist" studio="$1/Contents/Helpers/KStudio.app"
  [[ "$(field "$info" CFBundleIdentifier)" == ai.kense.kgame &&
     "$(field "$info" CFBundleDisplayName)" == kgame &&
     "$(field "$info" CFBundleName)" == kgame &&
     "$(field "$info" CFBundleExecutable)" == Kgame &&
     "$(field "$info" CFBundleVersion)" == "$version" &&
     "$(field "$info" CFBundleShortVersionString)" == "$version" &&
     -n "$(field "$info" NSMicrophoneUsageDescription)" &&
     -n "$(field "$info" NSSpeechRecognitionUsageDescription)" ]] || fail 'invalid Kgame Info.plist'
  [[ -x "$c/MacOS/Kgame" && -x "$c/Resources/kgame-update.sh" ]] || fail 'missing Kgame executable or updater'
  [[ -x "$c/Resources/kgame-app-update.sh" ]] || fail "missing Kgame installer"
  for item in "$1" "$c" "$c/MacOS" "$c/Resources" "$c/MacOS/Kgame" "$c/Resources/kgame-app-update.sh"; do
    [[ "$(stat -f '%Lp' "$item")" == 755 ]] || fail "unexpected distribution permissions on $item"
  done
  cmp scripts/kgame-app-update.sh "$c/Resources/kgame-app-update.sh"
  cmp scripts/kgame-update.sh "$c/Resources/kgame-update.sh"
  for document in LICENSE NOTICE README.md README.zh.md GITHUB_LOGIN.zh.md; do
    cmp "$document" "$c/Resources/$document"
  done
  cmp KGAME_DATA.md "$c/Resources/PRIVACY.md"
  cmp assets/icons/Kgame.icns "$c/Resources/Kgame.icns"
  lipo "$c/MacOS/Kgame" -verify_arch arm64
  lipo "$c/Frameworks/KgameSpeech.dylib" -verify_arch arm64
  for executable in kgame-player krun krun-vm knix; do
    lipo "$c/Helpers/$executable" -verify_arch arm64
    codesign --verify --strict "$c/Helpers/$executable"
  done
  codesign --verify --deep --strict "$1"
  cmp scripts/kgame-adapter-install.sh "$c/Resources/kgame-adapter-install.sh"
  cmp scripts/kgame-cli-install.sh "$c/Resources/kgame-cli-install.sh"
  codesign --verify --deep --strict -R="$developer_id and identifier \"com.kense.kstudio\" and certificate leaf[subject.OU] = \"5L9P7TS6DM\"" "$studio"
  KSTUDIO_VERSION=2.0.0 /bin/bash scripts/verify-kstudio.sh "$studio" | cmp - "$c/Resources/KStudio-build.txt"
}
# Enforce the public staging layout, including hidden files. The signed
# helper has its own bundle layout and is validated by verify-kstudio.sh.
/usr/bin/python3 -I - "$app" <<'PY'
from pathlib import Path
import sys
app = Path(sys.argv[1])
c = app / 'Contents'
for path in app.rglob('*'):
    if path.is_symlink() or not (path.is_file() or path.is_dir()):
        raise SystemExit('unexpected link or special file in Kgame.app')
for directory, allowed in (
    (app, ['Contents']),
    (c, ['Info.plist', '_CodeSignature', 'MacOS', 'Resources', 'Helpers', 'Frameworks']),
    (c / 'Frameworks', ['KgameSpeech.dylib']),
    (c / 'MacOS', ['Kgame']),
    (c / 'Helpers', ['KStudio.app', 'krun', 'krun-vm', 'knix', 'kgame-player']),
    (c / 'Resources' / 'prebuilt', ['game-aarch64', 'game-x86_64', 'manifest.json']),
    (c / 'Resources', ['KStudio-build.txt', 'Kgame.icns', 'prebuilt', 'KRun-LICENSE', 'KX-LICENSE',
                       'kgame-cli-install.sh', 'kgame-adapter-install.sh', 'kgame-update.sh', 'kgame-app-update.sh', 'GITHUB_LOGIN.zh.md',
                       'PRIVACY.md', 'README.md', 'README.zh.md',
                       'LICENSE', 'NOTICE']),
):
    delta = set(path.name for path in directory.iterdir()) ^ set(allowed)
    if delta:
        raise SystemExit('unexpected or missing public bundle entries: ' + ', '.join(sorted(delta)))
PY
verify_bundle "$app"
codesign -d --verbose=2 "$app" 2>&1 | grep -x 'Signature=adhoc' >/dev/null || fail 'expected a fresh ad-hoc build'
notarize() {
  local report="$tmp/submission.json"
  xcrun notarytool submit "$1" "${auth[@]}" --wait --no-progress --output-format json >"$report" ||
    fail "notarytool failed for ${1##*/}"
  [[ "$(field "$report" status)" == Accepted ]] || fail "submission $(field "$report" id) was not accepted"
  xcrun stapler staple "$2"
  xcrun stapler validate "$2"
}
verify_distribution() {
  codesign --verify --deep --strict -R="$developer_id and identifier \"ai.kense.kgame\"" "$1"
  xcrun stapler validate "$1"
  spctl --assess --type execute --verbose=2 "$1"
}
if (( !preview )); then
  plutil -lint "$entitlements"
  plutil -lint scripts/knix.entitlements
  # Only the Linux guest loader maps executable ELF segments.
  codesign "${signing[@]}" --options runtime --entitlements scripts/knix.entitlements "$app/Contents/Helpers/knix"
  for executable in kgame-player krun krun-vm; do
    codesign "${signing[@]}" --options runtime "$app/Contents/Helpers/$executable"
  done
  codesign "${signing[@]}" --options runtime "$app/Contents/Frameworks/KgameSpeech.dylib"
  codesign "${signing[@]}" --options runtime --entitlements "$entitlements" "$app"
  verify_bundle "$app"
  codesign --verify --strict -R="$developer_id and identifier \"ai.kense.kgame\"" "$app"
fi

# A valid signature alone does not exercise the guest loader. Start each
# template with the exact signed helpers before submitting anything.
mkdir "$tmp/starters"
for mode in tide orbit sprout duel frontier; do
  "$app/Contents/MacOS/Kgame" --cli game new "$mode" "$tmp/starters"
  "$app/Contents/Helpers/kgame-player" --check "$tmp/starters/$mode"
  KRUN="$app/Contents/Helpers/krun" KRUN_KNIX_BIN="$app/Contents/Helpers/knix" /usr/bin/python3 -I "$tmp/starters/$mode/run.py" --check
done

if (( !preview )); then
  ditto -c -k --keepParent "$app" "$tmp/submission.zip"
  notarize "$tmp/submission.zip" "$app"
  rm "$tmp/submission.zip"
  verify_distribution "$app"
fi

# Build both artifacts from the exact app that ships, after stapling.
ditto -c -k --keepParent "$app" "$assets/$zip"
ditto -x -k "$assets/$zip" "$tmp/disk"
restored="$tmp/disk/Kgame.app"
verify_bundle "$restored"
if (( !preview )); then verify_distribution "$restored"; fi
# v0.4.2 verifies the archive root literally. Finder can use the new
# spelling in the DMG without changing a byte of the signed app.
mv "$restored" "$tmp/disk/rename.app"
restored="$tmp/disk/kgame.app"
mv "$tmp/disk/rename.app" "$restored"
ln -s /Applications "$tmp/disk/Applications"
hdiutil create -quiet -format UDZO -fs HFS+ -volname "$volume" -srcfolder "$tmp/disk" "$assets/$dmg"
if (( !preview )); then
  codesign "${signing[@]}" --identifier ai.kense.kgame.installer "$assets/$dmg"
  notarize "$assets/$dmg" "$assets/$dmg"
  codesign --verify --strict -R="$developer_id" "$assets/$dmg"
  spctl --assess --type open --context context:primary-signature --verbose=2 "$assets/$dmg"
fi
hdiutil verify -quiet "$assets/$dmg"

# Hash the actual files from the extracted ZIP in bounded chunks. Keep
# credentials, local paths and extra build artifacts out of release assets.
/usr/bin/python3 -I - "$restored" "$assets/$zip" "$version" "$commit" "$preview" <<'PY'
from pathlib import Path
import hashlib
import json
import sys
import time
app, archive = map(Path, sys.argv[1:3])
version, commit, preview = sys.argv[3:]
def digest(path):
    value = hashlib.sha256()
    with path.open('rb') as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b''):
            value.update(chunk)
    return value.hexdigest()

def receipt(name):
    data = (app / 'Contents/Resources' / (name + '-build.txt')).read_text()
    return dict(line.split('=', 1) for line in data.splitlines())['version']

def write(name, obj):
    (archive.parent / name).write_text(json.dumps(obj, indent=2) + '\n', encoding='utf-8')

apps = {'Contents/MacOS/Kgame': ('kgame', version),
        'Contents/Helpers/kgame-player': ('kgame-player', version),
        'Contents/Helpers/KStudio.app/Contents/MacOS/KStudio': ('KStudio', receipt('KStudio'))}
components = []
for path in sorted(app.rglob('*')):
    if not path.is_file():
        continue
    ref = path.relative_to(app).as_posix()
    item = {'type': 'file', 'name': ref, 'bom-ref': ref,
            'hashes': [{'alg': 'SHA-256', 'content': digest(path)}]}
    if ref in apps:
        item.update(type='application', name=apps[ref][0], version=apps[ref][1])
    components.append(item)
if not set(apps).issubset(c['bom-ref'] for c in components):
    raise SystemExit('incomplete packaged application inventory')
sha = digest(archive)
product = {'type': 'application', 'name': 'kgame', 'version': version,
           'hashes': [{'alg': 'SHA-256', 'content': sha}],
           'properties': [{'name': 'kgame:commit', 'value': commit},
                          {'name': 'kgame:coverage', 'value': 'Files shipped in the macOS ZIP'}]}
write(archive.name + '.cdx.json', {'bomFormat': 'CycloneDX', 'specVersion': '1.5', 'version': 1,
                                   'metadata': {'component': product}, 'components': components})
if preview == '0':
    feed = {'version': commit, 'productVersion': version, 'release': 0, 'timestamp': int(time.time() * 1000),
            'url': f'https://github.com/kense-labs/Kgame/releases/download/v{version}/{archive.name}',
            'sha256hash': sha, 'prerelease': False}
    write('darwin-arm64.json', feed)
    write('darwin-arm64-prerelease.json', feed)
PY
games="Kgame-$version-starters.zip"
(cd "$tmp/starters" && /usr/bin/zip -q -r "$assets/$games" tide orbit sprout duel frontier)
(
  cd "$assets"
  shasum -a 256 "$zip" "$zip.cdx.json" "$dmg" "$games" > "$checksums"
  if (( !preview )); then
    shasum -a 256 darwin-arm64.json darwin-arm64-prerelease.json >> "$checksums"
  fi
  shasum -a 256 -c "$checksums"
)
mv "$out" "$target"
if (( preview )); then
  printf 'Local preview only (ad-hoc, no notarization or update feed): %s\n' "$target"
else
  printf 'kgame %s (macOS arm64, Developer ID signed & Apple notarized).\nAssets: %s/assets\n' "$tag" "$target"
fi
