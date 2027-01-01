#!/bin/bash
# Renders the views with sample data to PNG files. macOS only. Usage: bash tests/preview.sh <folder>
set -euo pipefail
OUT="${1:?Usage: preview.sh <folder>}"
HERE="$(cd "$(dirname "$0")/.." && pwd)"
APP="$OUT/Preview.app/Contents"
mkdir -p "$APP/MacOS" "$OUT/src"
cp "$HERE"/App/*.swift "$OUT/src/"
# Keep the icon, leave out the start of the app.
sed -e '/^MainActor.assumeIsolated {/,$d' "$HERE/App/main.swift" > "$OUT/src/main.swift"
cat "$HERE/tests/preview.swift" >> "$OUT/src/main.swift"
sed -e 's/no.timoamling.sportminutes/no.timoamling.preview/' -e 's/<string>SportMinutes</<string>Preview</' "$HERE/App/Info.plist" > "$APP/Info.plist"
xcrun --sdk macosx swiftc -swift-version 5 -module-name Preview -target "$(uname -m)-apple-macos14.0" "$OUT"/src/*.swift -o "$APP/MacOS/Preview"
codesign --force --sign - "$OUT/Preview.app"
"$APP/MacOS/Preview" "$OUT"
