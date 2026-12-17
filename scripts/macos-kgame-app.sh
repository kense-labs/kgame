#!/usr/bin/env bash
set -euo pipefail
# Public bundles can be installed by one user and run by another. Keep
# mktemp's private staging directory, but normalize distribution modes.
umask 022

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
# Existing installers verify the ZIP root and executable name literally.
APP_NAME=Kgame
DISPLAY_NAME=kgame
APP_ID=ai.kense.kgame
if [[ "${1:-}" == --review ]]; then
  # The AX driver never attaches to the user's Kgame process.
  APP_NAME=KgameReview
  DISPLAY_NAME=$APP_NAME
  APP_ID=ai.kense.kgame.review
fi
OUTPUT="${ROOT_DIR}/target/${APP_NAME}.app"
BIN_SRC="${ROOT_DIR}/target/kgame"
ICON_SRC="${ROOT_DIR}/assets/icons/Kgame.icns"
VERSION="0.4.4"

if [ ! -x "${BIN_SRC}" ]; then
  echo "error: ${BIN_SRC} not found. Run 'make build' first." >&2
  exit 1
fi

# KSTUDIO_REQUIRED=1 makes a missing helper fatal. Pin KSTUDIO_VERSION and
# KSTUDIO_SHA256 to the values in Contents/Resources/KStudio-build.txt.
case "${KSTUDIO_REQUIRED:-0}" in
  0|1) ;;
  *) echo 'error: KSTUDIO_REQUIRED must be 0 or 1' >&2; exit 1 ;;
esac
STUDIO_ROOT="${ROOT_DIR}/../Kstudio"
KSTUDIO_SRC="${KSTUDIO_APP:-$STUDIO_ROOT/target/KStudio.app}"
STUDIO_VERSION=''
if [[ -z "${KSTUDIO_APP:-}" && -f "$STUDIO_ROOT/k.kcl" ]]; then
  # Prefer the current Developer ID release, never a stale release directory.
  STUDIO_VERSION="$(awk -F'"' '/^[[:space:]]*version[[:space:]]*=/ { print $2; exit }' "$STUDIO_ROOT/k.kcl")"
  if [[ "$STUDIO_VERSION" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]]; then
    RELEASE="$STUDIO_ROOT/target/release-v$STUDIO_VERSION/KStudio.app"
    if [[ -d "$RELEASE" ]]; then
      codesign --verify --strict -R='anchor apple generic and identifier "com.kense.kstudio" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists' "$RELEASE"
      KSTUDIO_SRC="$RELEASE"
    fi
  fi
fi
VERIFY="${ROOT_DIR}/scripts/verify-kstudio.sh"
if [[ -e "$KSTUDIO_SRC" || -L "$KSTUDIO_SRC" ]]; then
  RECEIPT="$(KSTUDIO_VERSION="${KSTUDIO_VERSION:-$STUDIO_VERSION}" bash "$VERIFY" "$KSTUDIO_SRC")"
  echo "Using KStudio from $KSTUDIO_SRC"
elif [[ "${KSTUDIO_REQUIRED:-0}" == 1 || -n "${KSTUDIO_APP:-}${KSTUDIO_VERSION:-}${KSTUDIO_SHA256:-}" ]]; then
  echo "error: KStudio.app not found at $KSTUDIO_SRC. Build Kstudio with 'make app' or set KSTUDIO_APP." >&2
  exit 1
else
  echo "warning: building $APP_NAME without KStudio. Set KSTUDIO_APP or build $KSTUDIO_SRC first." >&2
  RECEIPT=''
fi

# Leave the previous app intact if copying or either signature check fails.
STAGE="$(mktemp -d "${ROOT_DIR}/target/.${APP_NAME}.XXXXXXXX")"
trap 'rm -rf "$STAGE"' EXIT
APP_DIR="$STAGE/${APP_NAME}.app"
mkdir -p "${APP_DIR}/Contents/MacOS" "${APP_DIR}/Contents/Resources"

/usr/bin/install -m 755 "${BIN_SRC}" "${APP_DIR}/Contents/MacOS/Kgame"

# SpeechAnalyzer is Swift-only. Keep older SDKs and pre-26 systems on
# the existing runtime-resolved Speech.framework path.
SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
if (( ${SDK_VERSION%%.*} >= 26 )); then
  SPEECH_LIB="$APP_DIR/Contents/Frameworks/KgameSpeech.dylib"
  mkdir -p "$APP_DIR/Contents/Frameworks"
  xcrun --sdk macosx swiftc -j 1 -target arm64-apple-macosx26.0 -Osize -parse-as-library \
    -emit-library -module-name KgameSpeech -Xlinker -install_name -Xlinker @rpath/KgameSpeech.dylib \
    "$ROOT_DIR/src/macos/KgameSpeech.swift" -o "$SPEECH_LIB"
  codesign --force --sign - "$SPEECH_LIB"
fi

if [ -f "${ICON_SRC}" ]; then
  cp "${ICON_SRC}" "${APP_DIR}/Contents/Resources/Kgame.icns"
fi
for f in LICENSE NOTICE README.md README.zh.md; do
  if [ -f "${ROOT_DIR}/${f}" ]; then
    cp "${ROOT_DIR}/${f}" "${APP_DIR}/Contents/Resources/${f}"
  fi
done
cp "${ROOT_DIR}/KGAME_DATA.md" "${APP_DIR}/Contents/Resources/PRIVACY.md"
cp "${ROOT_DIR}/GITHUB_LOGIN.zh.md" "${APP_DIR}/Contents/Resources/GITHUB_LOGIN.zh.md"

# Package installers only. Selecting a CLI is a per-user setup action.
if [[ "$APP_NAME" == Kgame ]]; then
  for script in kgame-update.sh kgame-app-update.sh kgame-cli-install.sh kgame-adapter-install.sh; do
    /usr/bin/install -m 755 "$ROOT_DIR/scripts/$script" "$APP_DIR/Contents/Resources/$script"
  done
fi

if [[ -n "$RECEIPT" ]]; then
  HELPER="$APP_DIR/Contents/Helpers/KStudio.app"
  mkdir -p "$APP_DIR/Contents/Helpers"
  /usr/bin/ditto "$KSTUDIO_SRC" "$HELPER"
  printf '%s\n' "$RECEIPT" > "$APP_DIR/Contents/Resources/KStudio-build.txt"
fi

# Standalone macOS player. Keep its host outside the user game directory.
mkdir -p "$APP_DIR/Contents/Helpers"
player="$APP_DIR/Contents/Helpers/kgame-player"
xcrun --sdk macosx swiftc -j 1 -target arm64-apple-macosx13.0 -Osize -parse-as-library \
    "$ROOT_DIR"/src/macos/Play*.swift -o "$player"
codesign --force --sign - "$player"

# Source builds may use the tools on PATH. Release builds require the
# verified runtime and both matching game guests.
if [[ -n "${KGAME_KRUN_DIST:-}" || -d "$ROOT_DIR/target/krun-v2.2.0-darwin-arm64" ]]; then
  /usr/bin/python3 -IB "$ROOT_DIR/scripts/package-games.py" "$APP_DIR/Contents"
fi

cat > "${APP_DIR}/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleDisplayName</key>
  <string>${DISPLAY_NAME}</string>
  <key>CFBundleExecutable</key>
  <string>Kgame</string>
  <key>CFBundleIconFile</key>
  <string>Kgame</string>
  <key>CFBundleIdentifier</key>
  <string>${APP_ID}</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>${DISPLAY_NAME}</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>${VERSION}</string>
  <key>CFBundleVersion</key>
  <string>${VERSION}</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>NSLocalNetworkUsageDescription</key>
  <string>你选择创建或加入房间时，用于在局域网内同步双方的游戏操作。</string>
  <key>NSMicrophoneUsageDescription</key>
  <string>kgame uses the microphone for dictation and voice chat when you start them. Audio is processed on this Mac.</string>
  <key>NSSpeechRecognitionUsageDescription</key>
  <string>kgame uses on-device speech recognition to turn your speech into text. Voice chat sends the transcript to your selected model.</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSSupportsAutomaticGraphicsSwitching</key>
  <true/>
</dict>
</plist>
EOF

# Sign inside out. If changing the helper identity, supply a signed
# KSTUDIO_APP first. Recursive signing would replace its original seal.
codesign --force --sign - "${APP_DIR}"
codesign --verify --deep --strict "${APP_DIR}"
if [[ -n "$RECEIPT" ]]; then
  bash "$VERIFY" "$HELPER" | cmp - "$APP_DIR/Contents/Resources/KStudio-build.txt"
  printf 'Embedded KStudio\n%s\n' "$RECEIPT"
fi
rm -rf "$OUTPUT"
mv "$APP_DIR" "$OUTPUT"
echo "Built and signed kgame Apple Silicon bundle: ${OUTPUT} (v${VERSION})"
