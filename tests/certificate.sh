#!/bin/bash
# An untrusted certificate must be refused, and accepted only when allowed. Needs "127.0.0.1 sparky.lan" in /etc/hosts.
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$(mktemp -d)"
APP="$OUT/Certificate.app/Contents"
mkdir -p "$APP/MacOS" "$OUT/src"
cp "$HERE/App/Logic.swift" "$HERE/App/Sparky.swift" "$OUT/src/"
(echo "import Foundation"; cat "$HERE/tests/certificate.swift") > "$OUT/src/main.swift"
sed -e 's/no.timoamling.sportminutes/no.timoamling.certificate/' -e 's/<string>SportMinutes</<string>Certificate</' "$HERE/App/Info.plist" > "$APP/Info.plist"
xcrun --sdk macosx swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.0" "$OUT"/src/*.swift -o "$APP/MacOS/Certificate"
codesign --force --sign - "$OUT/Certificate.app"
openssl req -x509 -newkey rsa:2048 -nodes -days 30 -subj /CN=sparky.lan -addext "subjectAltName=DNS:sparky.lan" -keyout "$OUT/key.pem" -out "$OUT/cert.pem" 2>/dev/null
python3 "$HERE/tests/server.py" "$OUT/cert.pem" "$OUT/key.pem" 2>/dev/null &
trap 'kill %1; rm -rf "$OUT"' EXIT
sleep 2
"$APP/MacOS/Certificate"
