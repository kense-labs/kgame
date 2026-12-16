#!/bin/bash
# Regenerate the checked-in Dock icon from the vector master with macOS tools.
set -euo pipefail
cd "$(dirname "$0")/../assets/icons"
stage=$(mktemp -d "${TMPDIR:-/tmp}/kwork-icon.XXXXXX")
trap 'rm -rf "$stage"' EXIT
icons="$stage/Kwork.iconset"
mkdir "$icons"
for points in 16 32 128 256 512; do
  for scale in 1 2; do
    pixels=$((points * scale))
    suffix=""
    if [[ $scale -eq 2 ]]; then suffix="@2x"; fi
    # Match KStudio's pixel-aligned tile and mark at each Finder/Dock size.
    case "$pixels" in
      16)   tile=12;  width=7;   height=8 ;;
      32)   tile=24;  width=15;  height=16 ;;
      64)   tile=50;  width=30;  height=32 ;;
      128)  tile=102; width=62;  height=64 ;;
      256)  tile=206; width=124; height=128 ;;
      512)  tile=412; width=250; height=258 ;;
      1024) tile=824; width=498; height=514 ;;
    esac
    LC_ALL=C awk -v p="$pixels" -v t="$tile" -v w="$width" -v h="$height" '
      /<path / {
        sx=($0 ~ /fill="#fff"/ ? t/412 : w/248)*512/p
        sy=($0 ~ /fill="#fff"/ ? t/412 : h/256)*512/p
        sub(/<path /, sprintf("<path transform=\"translate(256 256) scale(%.8f %.8f) translate(-256 -256)\" ", sx, sy))
      }
      {print}
    ' Kwork.svg > "$stage/master.svg"
    sips -s format png -z "$pixels" "$pixels" "$stage/master.svg" \
      --out "$icons/icon_${points}x${points}${suffix}.png" >/dev/null
  done
done
iconutil -c icns "$icons" -o "$stage/Kwork.icns"
mv "$stage/Kwork.icns" Kwork.icns
