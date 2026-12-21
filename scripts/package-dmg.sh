#!/bin/bash
set -euo pipefail

# Builds dist/Leaf.app (unless --no-build), then wraps it into a distributable
# installer image at dist/Leaf-<version>.dmg.
#
# Usage:
#   ./scripts/package-dmg.sh                # release build + dmg
#   ./scripts/package-dmg.sh debug          # debug build + dmg
#   ./scripts/package-dmg.sh --no-build     # reuse the existing dist/Leaf.app
#
# Environment:
#   LEAF_DMG_NO_LAYOUT=1     skip the Finder window layout step (no automation prompt)
#   LEAF_DMG_NO_SIGN=1       skip the ad-hoc signature on the finished image
#   LEAF_CODESIGN_IDENTITY   "Developer ID Application: Name (TEAMID)"; omit for ad-hoc
#   LEAF_NOTARY_PROFILE      notarytool keychain profile; notarizes and staples the image

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
output_directory="$project_root/dist"
app_name="Leaf"
volume_name="Leaf"

configuration="release"
build_app=1
for argument in "$@"; do
    case "$argument" in
        --no-build) build_app=0 ;;
        -h|--help)
            sed -n '4,16p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *) configuration="$argument" ;;
    esac
done

app_path="$output_directory/$app_name.app"

if [[ "$build_app" == "1" ]]; then
    "$project_root/scripts/package-app.sh" "$configuration"
elif [[ ! -d "$app_path" ]]; then
    printf 'error: %s is missing; run without --no-build first\n' "$app_path" >&2
    exit 1
fi

version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app_path/Contents/Info.plist")"
dmg_path="$output_directory/$app_name-$version.dmg"

staging_directory="$(mktemp -d)"
readwrite_image="$staging_directory/$app_name-rw.dmg"
mount_point=""

cleanup() {
    if [[ -n "$mount_point" && -d "$mount_point" ]]; then
        hdiutil detach "$mount_point" -force >/dev/null 2>&1 || true
    fi
    rm -rf "$staging_directory"
}
trap cleanup EXIT

printf 'Staging %s\n' "$app_name.app"
mkdir -p "$staging_directory/root"
/usr/bin/ditto "$app_path" "$staging_directory/root/$app_name.app"
ln -s /Applications "$staging_directory/root/Applications"

# An unsigned build is stopped by Gatekeeper on any Mac that did not compile it.
# The note ships inside the image so the recipient does not need instructions.
note_name="如何打开 HOW-TO-OPEN.txt"
cat > "$staging_directory/root/$note_name" <<'NOTE'
Leaf 是本地构建，没有 Apple 开发者证书，所以 macOS 会提示“无法验证”。

第一次打开只需要做一次，二选一：

A. 右键打开（最简单）
   1. 把 Leaf.app 拖进右边的 Applications 文件夹
   2. 在“应用程序”里按住 Control 点 Leaf，选“打开”
   3. 弹窗里再点一次“打开”
   macOS 15 及更新版本如果没有“打开”按钮：
   系统设置 → 隐私与安全性 → 滚到底部 → “仍要打开”

B. 清除隔离标记（一条命令，结果一样）
   xattr -dr com.apple.quarantine /Applications/Leaf.app

之后就能正常双击启动了。这个标记只在文件被下载、聊天软件或隔空投送
传输过之后才存在；自己编译出来的副本不会有。

------------------------------------------------------------

Leaf is a local build without an Apple Developer certificate, so macOS
cannot verify it.

First launch only (pick one):

A. Right-click to open
   1. Drag Leaf.app into the Applications folder on the right
   2. In Applications, Control-click Leaf and choose "Open"
   3. Click "Open" again in the dialog
   On macOS 15 or later, if there is no "Open" button:
   System Settings > Privacy & Security > scroll down > "Open Anyway"

B. Clear the quarantine flag
   xattr -dr com.apple.quarantine /Applications/Leaf.app

After that, a normal double-click works. The flag only exists on copies
that travelled through a download, a chat app, or AirDrop; a copy you
compiled yourself never has it.
NOTE

# Writable image sized to the payload plus room for the Finder layout metadata.
payload_kb="$(du -sk "$staging_directory/root" | awk '{print $1}')"
image_kb=$((payload_kb + 20480))

printf 'Creating writable image (%s MB)\n' "$((image_kb / 1024))"
rm -f "$readwrite_image"
hdiutil create \
    -srcfolder "$staging_directory/root" \
    -volname "$volume_name" \
    -fs HFS+ \
    -format UDRW \
    -size "${image_kb}k" \
    -ov \
    "$readwrite_image" >/dev/null

# Finder can only address a volume it has registered, so the image mounts at
# the standard /Volumes location; -noautoopen keeps it from popping a window
# until the layout step asks for one.
attach_output="$(hdiutil attach "$readwrite_image" -readwrite -noverify -noautoopen)"
mount_point="$(printf '%s\n' "$attach_output" | sed -n 's|.*\(/Volumes/.*\)|\1|p' | tail -1)"
if [[ -z "$mount_point" || ! -d "$mount_point" ]]; then
    printf 'error: could not mount the writable image\n' >&2
    exit 1
fi
volume_name="$(basename "$mount_point")"

if [[ "${LEAF_DMG_NO_LAYOUT:-0}" != "1" ]]; then
    printf 'Arranging Finder window\n'
    layout_script="$staging_directory/layout.applescript"
    cat > "$layout_script" <<APPLESCRIPT
tell application "Finder"
    tell disk "$volume_name"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {220, 180, 780, 540}
        set view_options to the icon view options of container window
        set arrangement of view_options to not arranged
        set icon size of view_options to 128
        set text size of view_options to 13
        set position of item "$app_name.app" of container window to {150, 170}
        set position of item "Applications" of container window to {410, 170}
        set position of item "$note_name" of container window to {280, 300}
        update without registering applications
        delay 1
        close
    end tell
end tell
APPLESCRIPT
    # Finder automation can prompt for permission; never let it block packaging.
    /usr/bin/osascript "$layout_script" >"$staging_directory/layout.log" 2>&1 &
    layout_pid=$!
    for _ in $(seq 1 20); do
        kill -0 "$layout_pid" 2>/dev/null || break
        sleep 1
    done
    if kill -0 "$layout_pid" 2>/dev/null; then
        printf 'warning: Finder layout timed out; the image is still usable\n' >&2
        kill -9 "$layout_pid" 2>/dev/null || true
    fi
    if ! wait "$layout_pid" 2>/dev/null; then
        reason="$(head -1 "$staging_directory/layout.log" 2>/dev/null || true)"
        printf 'warning: Finder layout skipped'; [ -n "$reason" ] && printf ' (%s)' "$reason"; printf '\n' >&2
        printf '         Set LEAF_DMG_NO_LAYOUT=1 to silence this step.\n' >&2
    fi
fi

# Volume icon is written after the Finder pass: Finder rewrites the volume
# metadata, and a custom icon flag set on a volume it is still holding can be
# dropped along with the icon file.
if [[ -f "$project_root/Assets/AppIcon.icns" ]]; then
    /bin/cp "$project_root/Assets/AppIcon.icns" "$mount_point/.VolumeIcon.icns"
    /usr/bin/SetFile -a V "$mount_point/.VolumeIcon.icns" >/dev/null 2>&1 || true
    /usr/bin/SetFile -a C "$mount_point" >/dev/null 2>&1 || true
fi

sync
hdiutil detach "$mount_point" >/dev/null
mount_point=""

printf 'Compressing image\n'
rm -f "$dmg_path"
hdiutil convert "$readwrite_image" \
    -format UDZO \
    -imagekey zlib-level=9 \
    -o "$dmg_path" >/dev/null

signing_identity="${LEAF_CODESIGN_IDENTITY:--}"
# The enclosed app keeps its fixed signature. Only Developer ID images use timestamps.
if [[ "$signing_identity" == self-signed ]]; then signing_identity=-; fi
if [[ "${LEAF_DMG_NO_SIGN:-0}" == "1" ]]; then
    printf 'Skipping image signature (LEAF_DMG_NO_SIGN=1)\n'
elif [[ "$signing_identity" == "-" ]]; then
    /usr/bin/codesign --force --sign - --timestamp=none "$dmg_path" >/dev/null 2>&1 \
        || printf 'warning: ad-hoc signing of the image failed\n' >&2
    printf 'Signed ad-hoc: opening this image on another Mac shows the\n'
    printf 'unidentified-developer warning until it is Developer ID signed.\n'
else
    /usr/bin/codesign --force --timestamp --sign "$signing_identity" "$dmg_path"
fi

hdiutil verify "$dmg_path" >/dev/null

# Notarization is what actually removes the Gatekeeper prompt on other Macs.
# LEAF_NOTARY_PROFILE names a `xcrun notarytool store-credentials` profile.
notary_profile="${LEAF_NOTARY_PROFILE:-}"
if [[ -n "$notary_profile" && "$signing_identity" != "-" ]]; then
    printf 'Submitting for notarization (profile %s)\n' "$notary_profile"
    /usr/bin/xcrun notarytool submit "$dmg_path" \
        --keychain-profile "$notary_profile" \
        --wait
    /usr/bin/xcrun stapler staple "$dmg_path"
    /usr/bin/xcrun stapler validate "$dmg_path"
    /usr/sbin/spctl --assess --type open --context context:primary-signature -vv "$dmg_path" || true
elif [[ -n "$notary_profile" ]]; then
    printf 'warning: LEAF_NOTARY_PROFILE is set but the build is ad-hoc; skipping notarization\n' >&2
fi

printf 'DMG: %s (%s)\n' "$dmg_path" "$(du -h "$dmg_path" | awk '{print $1}')"
printf 'SHA-256: %s\n' "$(shasum -a 256 "$dmg_path" | awk '{print $1}')"
