#!/bin/bash
set -euo pipefail

image_url="https://github.com/Hisn00w/Leaf/releases/latest/download/Leaf.dmg"
target_app="${LEAF_INSTALL_TARGET:-/Applications/Leaf.app}"
target_parent="$(dirname "$target_app")"

if /usr/bin/pgrep -x Leaf >/dev/null 2>&1; then
    printf 'Leaf is running. Quit it, then run this installer again.\n' >&2
    exit 1
fi
if [[ -e "$target_app" ]]; then
    printf 'Leaf is already installed at %s. Use Settings → About Leaf to update it.\n' "$target_app" >&2
    exit 1
fi
if [[ ! -d "$target_parent" ]]; then
    printf 'Install directory does not exist: %s\n' "$target_parent" >&2
    exit 1
fi

work_directory="$(mktemp -d "${TMPDIR:-/tmp}/leaf-install.XXXXXX")"
mount_point="$work_directory/volume"
mkdir -p "$mount_point"
mounted_device=""

cleanup() {
    if [[ -n "$mounted_device" ]]; then
        /usr/bin/hdiutil detach "$mounted_device" >/dev/null 2>&1 || true
    fi
    rm -rf "$work_directory"
}
trap cleanup EXIT

dmg_path="$work_directory/Leaf.dmg"
curl --fail --location --retry 2 --proto '=https' --tlsv1.2 "$image_url" --output "$dmg_path"
/usr/bin/hdiutil verify "$dmg_path" >/dev/null
attach_output="$(/usr/bin/hdiutil attach "$dmg_path" -readonly -nobrowse -mountpoint "$mount_point")"
mounted_device="$(printf '%s\n' "$attach_output" | awk '$1 ~ /^\/dev\/disk/ { print $1; exit }')"
if [[ -z "$mounted_device" || ! -d "$mount_point/Leaf.app" ]]; then
    printf 'The Leaf disk image could not be mounted.\n' >&2
    exit 1
fi

source_app="$mount_point/Leaf.app"
bundle_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$source_app/Contents/Info.plist")"
if [[ "$bundle_id" != "com.leaf.mac" ]]; then
    printf 'The downloaded app has an unexpected bundle identifier: %s\n' "$bundle_id" >&2
    exit 1
fi
/usr/bin/codesign --verify --deep --strict "$source_app"

if [[ -w "$target_parent" ]]; then
    /usr/bin/ditto "$source_app" "$target_app"
else
    /usr/bin/sudo /usr/bin/ditto "$source_app" "$target_app"
fi
/usr/bin/codesign --verify --deep --strict "$target_app"
printf 'Installed Leaf to %s\n' "$target_app"
printf 'This build is self-signed and has not been notarized by Apple. If macOS blocks the first launch, Control-click Leaf and choose Open.\n'
