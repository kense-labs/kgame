#!/usr/bin/env bash
# Verify only. The output is a reproducible receipt for the signed input,
# independent of the checkout path, git HEAD and packaging date.
set -euo pipefail

APP="${1:?usage: bash scripts/verify-kstudio.sh /path/to/KStudio.app}"
INFO="$APP/Contents/Info.plist"
EXE="$APP/Contents/MacOS/KStudio"
RES="$APP/Contents/Resources"

fail() {
  printf 'error: invalid KStudio bundle %s (%s)\n' "$APP" "$1" >&2
  exit 1
}

field() {
  /usr/bin/plutil -extract "$1" raw -o - "$INFO"
}

[[ -f "$INFO" ]] || fail 'missing Info.plist'
[[ "$(field CFBundlePackageType)" == APPL ]] || fail 'expected an application bundle'
[[ "$(field CFBundleIdentifier)" == com.kense.kstudio ]] || fail 'wrong bundle identifier'
[[ "$(field CFBundleExecutable)" == KStudio && -f "$EXE" && -x "$EXE" && ! -L "$EXE" ]] ||
  fail 'missing or invalid executable'
/usr/bin/lipo "$EXE" -verify_arch arm64 || fail 'missing arm64 architecture'
/usr/bin/codesign --verify --deep --strict -R='identifier "com.kense.kstudio"' "$APP" ||
  fail 'signature check failed'

for file in KStudio.icns fira-code/FiraCode-{Regular,Bold}.ttf \
            settings-catalog.json keybindings-catalog.json LICENSE.txt LICENSE-APACHE.txt NOTICE.txt; do
  [[ -f "$RES/$file" && -s "$RES/$file" && ! -L "$RES/$file" ]] || fail "missing resource $file"
done

VERSION="$(field CFBundleShortVersionString)"
BUILD="$(field CFBundleVersion)"
[[ "$VERSION" =~ ^[0-9]+(\.[0-9]+){0,2}$ && "$BUILD" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]] ||
  fail 'invalid version or build number'
[[ -z "${KSTUDIO_VERSION:-}" || "$VERSION" == "$KSTUDIO_VERSION" ]] || fail "unexpected version $VERSION"
SHA256="$(/usr/bin/shasum -a 256 < "$EXE")"
SHA256="${SHA256%% *}"
[[ -z "${KSTUDIO_SHA256:-}" || "$SHA256" == "$KSTUDIO_SHA256" ]] || fail 'executable SHA-256 mismatch'

printf 'bundle_id=com.kense.kstudio\nversion=%s\nbuild=%s\nexecutable_sha256=%s\n' "$VERSION" "$BUILD" "$SHA256"
