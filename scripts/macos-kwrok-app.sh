#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME=Kwork
APP_ID=ai.kense.kwork
if [[ "${1:-}" == --review ]]; then
  # The AX driver never attaches to the user's Kwork process.
  APP_NAME=KworkReview
  APP_ID=ai.kense.kwork.review
fi
OUTPUT="${ROOT_DIR}/target/${APP_NAME}.app"
BIN_SRC="${ROOT_DIR}/target/kwrok"
ICON_SRC="${ROOT_DIR}/assets/icons/Kwork.icns"
VERSION="0.3.1"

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

cp "${BIN_SRC}" "${APP_DIR}/Contents/MacOS/Kwrok"
chmod +x "${APP_DIR}/Contents/MacOS/Kwrok"

if [ -f "${ICON_SRC}" ]; then
  cp "${ICON_SRC}" "${APP_DIR}/Contents/Resources/Kwork.icns"
fi
for f in LICENSE LICENSE-MIT NOTICE README.md README.zh.md; do
  if [ -f "${ROOT_DIR}/${f}" ]; then
    cp "${ROOT_DIR}/${f}" "${APP_DIR}/Contents/Resources/${f}"
  fi
done
# The inherited privacy file describes the upstream office suite.
cp "${ROOT_DIR}/PRIVACY.md" "${APP_DIR}/Contents/Resources/Kantor-PRIVACY.md"
cp "${ROOT_DIR}/KWORK_DATA.md" "${APP_DIR}/Contents/Resources/PRIVACY.md"
cp "${ROOT_DIR}/GITHUB_LOGIN.zh.md" "${APP_DIR}/Contents/Resources/GITHUB_LOGIN.zh.md"

# Preserve each vendor's signature. Public builds keep Claude and Grok
# on demand. For a private local build, stage the pinned native CLIs too.
if [[ "$APP_NAME" == Kwork ]]; then
  /usr/bin/install -m 755 "$ROOT_DIR/scripts/kwork-update.sh" "$APP_DIR/Contents/Resources/kwork-update.sh"
fi
CLI_STAGE="$ROOT_DIR/scripts/kwork-cli-codex.sh"
/bin/bash "$CLI_STAGE" --stage "$APP_DIR/Contents"
case "${KWORK_PRIVATE_CLI:-0}" in
  0) ;;
  1)
    CACHE_HOME="$ROOT_DIR/target/cache/kwork-cli/private"
    mkdir -p "$CACHE_HOME"
    for vendor in grok claude; do
      # Use a build-only home. Never package a developer's existing install,
      # settings, plugins, sessions or account credentials.
      HOME="$CACHE_HOME" /bin/bash "$ROOT_DIR/scripts/kwork-cli-install.sh" "$vendor" \
        > "$APP_DIR/Contents/Resources/$vendor-build.txt"
      /usr/bin/install -m 755 "$CACHE_HOME/.kwrok/bin/$vendor" "$APP_DIR/Contents/Helpers/$vendor"
    done
    ;;
  *) echo 'KWORK_PRIVATE_CLI must be 0 or 1' >&2; exit 1 ;;
esac

if [[ -n "$RECEIPT" ]]; then
  HELPER="$APP_DIR/Contents/Helpers/KStudio.app"
  mkdir -p "$APP_DIR/Contents/Helpers"
  /usr/bin/ditto "$KSTUDIO_SRC" "$HELPER"
  printf '%s\n' "$RECEIPT" > "$APP_DIR/Contents/Resources/KStudio-build.txt"
fi

cat > "${APP_DIR}/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleDisplayName</key>
  <string>${APP_NAME}</string>
  <key>CFBundleExecutable</key>
  <string>Kwrok</string>
  <key>CFBundleIconFile</key>
  <string>Kwork</string>
  <key>CFBundleIdentifier</key>
  <string>${APP_ID}</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>${APP_NAME}</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>${VERSION}</string>
  <key>CFBundleVersion</key>
  <string>${VERSION}</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>NSMicrophoneUsageDescription</key>
  <string>Kwork uses the microphone for dictation and voice chat when you start them. Audio is processed on this Mac.</string>
  <key>NSSpeechRecognitionUsageDescription</key>
  <string>Kwork uses on-device speech recognition to turn your speech into text. Voice chat sends the transcript to your selected model.</string>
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
/bin/bash "$CLI_STAGE" --verify "$APP_DIR/Contents"
if [[ "${KWORK_PRIVATE_CLI:-0}" == 1 ]]; then
  for vendor in grok claude; do
    cmp "$CACHE_HOME/.kwrok/bin/$vendor" "$APP_DIR/Contents/Helpers/$vendor"
    codesign --verify --strict "$APP_DIR/Contents/Helpers/$vendor"
  done
fi
if [[ -n "$RECEIPT" ]]; then
  bash "$VERIFY" "$HELPER" | cmp - "$APP_DIR/Contents/Resources/KStudio-build.txt"
  printf 'Embedded KStudio\n%s\n' "$RECEIPT"
fi
rm -rf "$OUTPUT"
mv "$APP_DIR" "$OUTPUT"
echo "Built and signed Kwork Apple Silicon bundle: ${OUTPUT} (v${VERSION})"
