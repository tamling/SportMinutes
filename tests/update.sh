#!/bin/bash
# An old version has to replace itself with this commit and start again. Uses local copies of the release files.
# Installs the app, so it is meant for the workflow. macOS only.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="$(mktemp -d)"
LOCAL="http://127.0.0.1:8797"
WANTED="$(plutil -extract CFBundleShortVersionString raw App/Info.plist)"

mkdir -p "$OUT/release" "$OUT/old"
git archive --format=zip --prefix=SportMinutes/ -o "$OUT/release/SportMinutes.zip" HEAD
sed -e "s|https://github.com/tamling/SportMinutes/releases/latest/download|$LOCAL|" -e "s/--proto '=https' --proto-redir '=https'//" install.sh > "$OUT/release/install.sh"
git archive HEAD | tar -x -C "$OUT/old"
sed -i '' "s|https://github.com/tamling/SportMinutes/releases/latest/download|$LOCAL|" "$OUT/old/App/Updater.swift"
plutil -replace CFBundleShortVersionString -string 0.1 "$OUT/old/App/Info.plist"

python3 -m http.server 8797 --bind 127.0.0.1 --directory "$OUT/release" >/dev/null 2>&1 &
trap 'kill %1; rm -rf "$OUT"' EXIT

pid() { pgrep -x SportMinutes || true; }
bash "$OUT/old/install.sh"
sleep 5; pkill -x SportMinutes; sleep 2
open /Applications/SportMinutes.app --args --update
sleep 3; BEFORE="$(pid)"; AFTER="$BEFORE"
for _ in $(seq 1 60); do
  sleep 3; AFTER="$(pid)"
  [ -n "$AFTER" ] && [ "$AFTER" != "$BEFORE" ] && break
done
sleep 5; AFTER="$(pid)"
NOW="$(plutil -extract CFBundleShortVersionString raw /Applications/SportMinutes.app/Contents/Info.plist)"
cat "$HOME/Library/Application Support/SportMinutes/update.log"
echo "Update test: version $NOW (wanted $WANTED), process before $BEFORE, after $AFTER"
[ "$NOW" = "$WANTED" ] && [ -n "$BEFORE" ] && [ -n "$AFTER" ] && [ "$BEFORE" != "$AFTER" ]
pkill -x SportMinutes
