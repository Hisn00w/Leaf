#!/bin/bash
set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
assets_directory="$project_root/Assets"
iconset_directory="$(mktemp -d)"
trap 'rm -rf "$iconset_directory"' EXIT

mkdir -p "$assets_directory"
/usr/bin/swift "$project_root/scripts/generate-app-icon.swift" "$iconset_directory/icon-base.png"
mkdir -p "$iconset_directory/AppIcon.iconset"

make_icon() {
    local pixels="$1"
    local filename="$2"
    /usr/bin/sips -z "$pixels" "$pixels" "$iconset_directory/icon-base.png" --out "$iconset_directory/AppIcon.iconset/$filename" >/dev/null
}

make_icon 16 icon_16x16.png
make_icon 32 icon_16x16@2x.png
make_icon 32 icon_32x32.png
make_icon 64 icon_32x32@2x.png
make_icon 128 icon_128x128.png
make_icon 256 icon_128x128@2x.png
make_icon 256 icon_256x256.png
make_icon 512 icon_256x256@2x.png
make_icon 512 icon_512x512.png
make_icon 1024 icon_512x512@2x.png

/usr/bin/iconutil -c icns "$iconset_directory/AppIcon.iconset" -o "$assets_directory/AppIcon.icns"
printf 'Icon: %s\n' "$assets_directory/AppIcon.icns"
