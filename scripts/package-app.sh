#!/bin/bash
set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
configuration="${1:-release}"
output_directory="$project_root/dist"
app_path="$output_directory/Leaf.app"
zip_path="$output_directory/Leaf.app.zip"

cd "$project_root"
"$project_root/scripts/generate-app-icon.sh"
# SwiftPM must receive an explicit SDK: otherwise the Mach-O can record the
# deployment target as its SDK and AppKit selects legacy compatibility visuals.
macos_sdk_path="$(xcrun --sdk macosx --show-sdk-path)"
macos_sdk_version="$(xcrun --sdk macosx --show-sdk-version)"
build_arguments=(-c "$configuration" --sdk "$macos_sdk_path")
# Xcode 26 universal builds pass SwiftPM's -Xlinker arguments to clang
# directly. Let Xcode derive its platform version from the selected SDK.
if [[ "${macos_sdk_version%%.*}" -ge 27 ]]; then
    build_arguments+=(-Xlinker -platform_version -Xlinker macos -Xlinker 14.0 -Xlinker "$macos_sdk_version")
fi
if [[ "${LEAF_UNIVERSAL:-0}" == 1 ]]; then
    build_arguments+=(--arch arm64 --arch x86_64)
fi
swift build "${build_arguments[@]}"
binary_directory="$(swift build "${build_arguments[@]}" --show-bin-path)"

# An SDK search path alone did not fix the Xcode-backed SwiftPM link command.
# Check the shipped load command, rather than assuming the build used that SDK.
/usr/bin/python3 - "$binary_directory/Leaf" "$macos_sdk_version" <<'PY'
import re, subprocess, sys
output = subprocess.check_output(['xcrun', 'vtool', '-show-build', sys.argv[1]], text=True)
match = re.search(r'^\s+sdk\s+([0-9.]+)', output, re.M)
def version(value):
    return tuple((list(map(int, value.split('.'))) + [0, 0, 0])[:3])
if not match or version(match[1]) != version(sys.argv[2]):
    raise SystemExit('Packaging stopped: linked SDK does not match the selected macOS SDK.')
print('Linked macOS SDK: ' + match[1] + ' (minimum macOS 14 retained)')
PY

rm -rf "$app_path"
mkdir -p "$app_path/Contents/MacOS" "$app_path/Contents/Resources"
framework="$app_path/Contents/Frameworks/Sparkle.framework"
ditto "$binary_directory/Sparkle.framework" "$framework"
cp .build/artifacts/sparkle/Sparkle/LICENSE "$app_path/Contents/Resources/Sparkle-LICENSE.txt"
cp "$binary_directory/Leaf" "$app_path/Contents/MacOS/Leaf"
cp "$project_root/Assets/AppIcon.icns" "$app_path/Contents/Resources/AppIcon.icns"
if [[ -d "$project_root/Assets/Adapters" ]]; then
    cp -R "$project_root/Assets/Adapters" "$app_path/Contents/Resources/Adapters"
fi
if [[ -d "$project_root/Assets/Accessories" ]]; then
    cp -R "$project_root/Assets/Accessories" "$app_path/Contents/Resources/Accessories"
fi
if [[ -d "$project_root/Assets/ThirdPartyLicenses" ]]; then
    cp -R "$project_root/Assets/ThirdPartyLicenses" "$app_path/Contents/Resources/ThirdPartyLicenses"
fi

cat > "$app_path/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>Leaf</string>
    <key>CFBundleExecutable</key>
    <string>Leaf</string>
    <key>CFBundleIdentifier</key>
    <string>com.leaf.mac</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>en</string>
        <string>zh-Hans</string>
        <string>zh-Hant</string>
        <string>de</string>
        <string>fr</string>
        <string>ja</string>
        <string>ko</string>
    </array>
    <key>CFBundleName</key>
    <string>Leaf</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>SUFeedURL</key>
    <string>https://github.com/Hisn00w/Leaf/releases/latest/download/appcast.xml</string>
    <key>SUPublicEDKey</key>
    <string>FCgTaplhcnBlmEbB9QLrdNu7wznoxa8dQmXIXgieF4A=</string>
    <key>SUEnableAutomaticChecks</key>
    <true/>
    <key>SUScheduledCheckInterval</key>
    <integer>86400</integer>
    <key>SUAutomaticallyUpdate</key>
    <false/>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
PLIST
if [[ -n "${LEAF_VERSION:-}" ]]; then
    plutil -replace CFBundleShortVersionString -string "$LEAF_VERSION" "$app_path/Contents/Info.plist"
    plutil -replace CFBundleVersion -string "${LEAF_BUILD:?Missing build number}" "$app_path/Contents/Info.plist"
fi

# Export copies can carry Finder metadata; it must not end up inside a signed
# bundle or notarization rejects the archive.
/usr/bin/xattr -cr "$app_path"

# A persistent Apple Development / Developer ID identity can be supplied by the
# project owner. Never create a weakened identifier-only designated requirement
# to make ad-hoc builds inherit old TCC grants.
signing_identity="${LEAF_CODESIGN_IDENTITY:--}"
if [[ "$signing_identity" == "-" ]]; then
    /usr/bin/codesign --force --sign - "$app_path"
else
    app_flags=(--options runtime)
    timestamp=--timestamp
    if [[ "$signing_identity" == self-signed ]]; then
        signing_identity=DEC8C3D80D65A5DF034838FEE08B34D812AE3661
        timestamp=--timestamp=none
        # Self-signed binaries lack the Team ID required for loading Sparkle.
        app_flags+=(--entitlements "$project_root/scripts/self-signed.entitlements")
    fi
    for item in XPCServices/Downloader.xpc XPCServices/Installer.xpc Updater.app Autoupdate .; do
        codesign --force --options runtime "$timestamp" --sign "$signing_identity" "$framework/Versions/B/$item"
    done
    # Keep the default certificate-bound designated requirement.
    /usr/bin/codesign --force "${app_flags[@]}" "$timestamp" \
        --identifier "com.leaf.mac" --sign "$signing_identity" "$app_path"
fi
/usr/bin/codesign --verify --deep --strict "$app_path"
if [[ "${LEAF_CODESIGN_IDENTITY:-}" == self-signed ]]; then
    codesign --verify --strict -R="identifier \"com.leaf.mac\" and certificate leaf = H\"$signing_identity\"" "$app_path"
fi
# Static verification cannot catch dyld refusing to load the embedded framework.
"$app_path/Contents/MacOS/Leaf" --verify-launch
if [[ "$signing_identity" == "-" ]]; then
    printf 'Signed ad-hoc: Gatekeeper warns on other Macs until the build is\n'
    printf 'signed with a Developer ID and notarized. See README "Signing".\n'
fi
if [[ "${LEAF_SKIP_APP_ZIP:-0}" == 1 ]]; then
    rm -f "$zip_path"
    printf 'App: %s\n' "$app_path"
else
    /usr/bin/ditto -c -k --keepParent "$app_path" "$zip_path"
    printf 'App: %s\nZIP: %s\n' "$app_path" "$zip_path"
fi
