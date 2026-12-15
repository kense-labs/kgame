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
APP_DIR="${ROOT_DIR}/target/${APP_NAME}.app"
BIN_SRC="${ROOT_DIR}/target/kwrok"
ICON_SRC="${ROOT_DIR}/assets/icons/Kwork.icns"
VERSION="0.3.0"

if [ ! -x "${BIN_SRC}" ]; then
  echo "error: ${BIN_SRC} not found. Run 'make build' first." >&2
  exit 1
fi

rm -rf "${APP_DIR}"
mkdir -p "${APP_DIR}/Contents/MacOS" "${APP_DIR}/Contents/Resources"

cp "${BIN_SRC}" "${APP_DIR}/Contents/MacOS/Kwrok"
chmod +x "${APP_DIR}/Contents/MacOS/Kwrok"

if [ -f "${ICON_SRC}" ]; then
  cp "${ICON_SRC}" "${APP_DIR}/Contents/Resources/Kwork.icns"
fi
for f in LICENSE LICENSE-MIT NOTICE; do
  if [ -f "${ROOT_DIR}/${f}" ]; then
    cp "${ROOT_DIR}/${f}" "${APP_DIR}/Contents/Resources/${f}"
  fi
done
# The inherited privacy file describes the upstream office suite.
cp "${ROOT_DIR}/PRIVACY.md" "${APP_DIR}/Contents/Resources/Kantor-PRIVACY.md"
cp "${ROOT_DIR}/KWORK_DATA.md" "${APP_DIR}/Contents/Resources/PRIVACY.md"
cp "${ROOT_DIR}/GITHUB_LOGIN.zh.md" "${APP_DIR}/Contents/Resources/GITHUB_LOGIN.zh.md"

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

codesign --force --deep --sign - "${APP_DIR}"
codesign --verify --deep --strict "${APP_DIR}"
echo "Built and signed pure-K Apple Silicon bundle: ${APP_DIR} (v${VERSION})"
