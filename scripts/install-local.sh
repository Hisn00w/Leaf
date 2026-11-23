#!/bin/bash
set -euo pipefail

# Builds Leaf and installs it into /Applications without ever taking the copy
# through a download, so no Gatekeeper quarantine flag exists in the first
# place. The installed bundle is replaced directly without retaining a copy.
#
# Usage:
#   ./scripts/install-local.sh              # release build, then install
#   ./scripts/install-local.sh --no-build   # install the existing dist/Leaf.app
#   ./scripts/install-local.sh --launch     # also open the installed app
#
# Environment:
#   LEAF_INSTALL_PATH  target bundle path (default /Applications/Leaf.app)

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
output_directory="$project_root/dist"
source_app="$output_directory/Leaf.app"
target_app="${LEAF_INSTALL_PATH:-/Applications/Leaf.app}"
install_record="$output_directory/installation.json"

configuration="release"
build_app=1
launch=0
for argument in "$@"; do
    case "$argument" in
        --no-build) build_app=0 ;;
        --launch) launch=1 ;;
        -h|--help)
            sed -n '4,15p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *) configuration="$argument" ;;
    esac
done

if [[ "$build_app" == "1" ]]; then
    "$project_root/scripts/package-app.sh" "$configuration"
fi

if [[ ! -d "$source_app" ]]; then
    printf 'error: %s is missing; run without --no-build first\n' "$source_app" >&2
    exit 1
fi

# A mixed-up source would silently replace the wrong bundle.
source_bundle_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$source_app/Contents/Info.plist" 2>/dev/null || true)"
if [[ "$source_bundle_id" != "com.leaf.mac" ]]; then
    printf 'error: %s is not the Leaf bundle (identifier %s)\n' "$source_app" "${source_bundle_id:-none}" >&2
    exit 1
fi

/usr/bin/codesign --verify --strict "$source_app"

# Replace the installed copy directly, as requested.
running_pid="$(pgrep -f "$target_app/Contents/MacOS/" || true)"
if [[ -n "$running_pid" ]]; then
	printf 'Stopping the running copy (pid %s)\n' "${running_pid//$'\n'/ }"
	pkill -f "$target_app/Contents/MacOS/" || true
    for _ in $(seq 1 20); do
        pgrep -f "$target_app/Contents/MacOS/" >/dev/null 2>&1 || break
        sleep 0.25
    done
    if pgrep -f "$target_app/Contents/MacOS/" >/dev/null 2>&1; then
		printf 'error: the running copy did not exit; close it and retry\n' >&2
        exit 1
    fi
fi

rm -rf "$target_app"
/usr/bin/ditto "$source_app" "$target_app"

# Belt and braces: a locally built copy normally has no quarantine flag, but
# clear it anyway so a repaired install can never inherit one.
/usr/bin/xattr -dr com.apple.quarantine "$target_app" 2>/dev/null || true

/usr/bin/codesign --verify --strict "$target_app"
php_flags="$(/usr/bin/xattr -p com.apple.quarantine "$target_app" 2>/dev/null || true)"
if [[ -n "$php_flags" ]]; then
    printf 'warning: quarantine flag still present (%s)\n' "$php_flags" >&2
fi

binary_sha="$(shasum -a 256 "$target_app/Contents/MacOS/Leaf" | awk '{print $1}')"
sdk_version="$(/usr/bin/python3 - "$target_app/Contents/MacOS/Leaf" <<'PY'
import re, subprocess, sys
out = subprocess.check_output(['xcrun', 'vtool', '-show-build', sys.argv[1]], text=True)
m = re.search(r'^\s+sdk\s+([0-9.]+)', out, re.M)
print(m[1] if m else 'unknown')
PY
)"
min_os="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$target_app/Contents/Info.plist")"

/usr/bin/python3 - "$install_record" "$target_app" "$source_app" "$binary_sha" "$sdk_version" "$min_os" <<'PY'
import json, sys
from datetime import datetime, timezone
path, installed, source, sha, sdk, minimum = sys.argv[1:7]
record = {
    "installedApp": installed,
    "sourceApp": source,
    "binarySHA256": sha,
    "installedAt": datetime.now(timezone.utc).isoformat(),
    "linkedSDK": sdk,
    "minimumOS": minimum,
}
with open(path, 'w') as handle:
    json.dump(record, handle, indent=2, ensure_ascii=False)
    handle.write('\n')
PY

printf 'Installed: %s\n' "$target_app"
printf 'Binary SHA-256: %s\n' "$binary_sha"
printf 'No quarantine flag: a normal double-click launch works.\n'

if [[ "$launch" == "1" ]]; then
    /usr/bin/open "$target_app"
fi
