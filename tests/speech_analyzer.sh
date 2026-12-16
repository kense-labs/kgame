#!/bin/bash
# Opt-in local audio test. The two fixed phrases are never played.
set -euo pipefail
cd "$(dirname "$0")/.."
bundle="${1:-target/Kgame.app}"
lib="$bundle/Contents/Frameworks/KgameSpeech.dylib"
[[ -f "$lib" ]] || { echo "Missing $lib. Build the macOS app with SDK 26 or newer." >&2; exit 1; }
codesign --verify --strict "$lib"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
xcrun clang -fobjc-arc -Os -framework Foundation -framework AVFoundation tests/speech_analyzer.m -o "$work/roundtrip"
say -v Tingting -o "$work/zh-CN.caf" '请回答，天空是什么颜色？'
say -v Samantha -o "$work/en-US.caf" 'Hello, this is a test of voice chat.'
"$work/roundtrip" "$lib" "$work"
