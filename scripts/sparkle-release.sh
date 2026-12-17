#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
plist=dist/Leaf.app/Contents/Info.plist
version=$(plutil -extract CFBundleShortVersionString raw "$plist")
build=$(plutil -extract CFBundleVersion raw "$plist")
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$build" =~ ^[0-9]+$ ]]
archs="$(lipo -archs dist/Leaf.app/Contents/MacOS/Leaf)"
[[ "$archs" == *arm64* && "$archs" == *x86_64* ]]
sign=.build/artifacts/sparkle/Sparkle/bin/sign_update
archive="Leaf-$version.zip"
mkdir -p dist/updates
ditto -c -k --keepParent dist/Leaf.app "dist/updates/$archive"
cd dist/updates
if [[ -n "${SPARKLE_PRIVATE_KEY:-}" ]]; then
    signature=$(printf '%s' "$SPARKLE_PRIVATE_KEY" | "../../$sign" --ed-key-file - -p "$archive")
else
    signature=$("../../$sign" --account com.leaf.mac -p "$archive")
fi
public=$(plutil -extract SUPublicEDKey raw ../Leaf.app/Contents/Info.plist)
swift - "$public" "$signature" "$archive" <<'SW'
import Foundation
import CryptoKit
let args = CommandLine.arguments
let key = try Curve25519.Signing.PublicKey(rawRepresentation: Data(base64Encoded: args[1])!)
let bytes = try Data(contentsOf: URL(fileURLWithPath: args[3]))
guard key.isValidSignature(Data(base64Encoded: args[2])!, for: bytes) else {
    fatalError("Signature does not match Leaf's embedded public key")
}
SW
base="https://github.com/Hisn00w/Leaf/releases"
notes="../../docs/releases/v$version.md"
summary=""
if [[ -s "$notes" ]]; then
    summary=$(python3 - "$notes" <<'PYTHON'
from html import escape
from pathlib import Path
import sys
for line in Path(sys.argv[1]).read_text().splitlines():
    if line.startswith(("## ", "- ")):
        tag = "h3" if line.startswith("## ") else "p"
        text = escape(line.split(" ", 1)[1].replace("**", ""))
        print(f"<{tag}>{text}</{tag}>")
PYTHON
)
fi
cat > appcast.xml <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Leaf</title>
    <link>$base</link>
    <description>Leaf for macOS</description>
    <item>
      <title>Leaf $version</title>
      <pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %T GMT')</pubDate>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <description><![CDATA[$summary<a href="$base/tag/v$version">Leaf $version · 更新说明 / Release notes</a>]]></description>
      <enclosure url="$base/download/v$version/$archive" sparkle:edSignature="$signature" length="$(stat -f %z "$archive")" type="application/octet-stream"/>
    </item>
  </channel>
</rss>
XML
xmllint --noout appcast.xml
