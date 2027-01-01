#!/bin/bash
# Installs or updates SportMinutes: builds the app and starts it. Run it again at any time to update.
set -euo pipefail

REPO="https://github.com/tamling/SportMinutes.git"
APP_PATH="/Applications/SportMinutes.app"
SRC_DIR="$HOME/Library/Application Support/SportMinutes/source"

fail() { echo "Error: $*" >&2; exit 1; }

build_app() { # source folder, output folder
  local app="$2/SportMinutes.app"
  mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
  cp "$1/App/Info.plist" "$app/Contents/Info.plist"
  cp "$1/App/AppIcon.icns" "$app/Contents/Resources/AppIcon.icns"
  xcrun --sdk macosx swiftc -O -swift-version 5 -module-name SportMinutes \
    -target "$(uname -m)-apple-macos14.0" "$1"/App/*.swift -o "$app/Contents/MacOS/SportMinutes"
  codesign --force --sign - "$app"
}

# Used by the workflows: build the app only, install nothing.
if [ "${1:-}" = "--build-only" ]; then
  build_app "$(cd "$(dirname "$0")" && pwd)" "${2:?Usage: install.sh --build-only <folder>}"
  exit 0
fi

[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 14 ] || fail "macOS 14 or newer is required."
xcrun --find swiftc >/dev/null 2>&1 || fail "Xcode Command Line Tools are missing. Install them with: xcode-select --install"

SRC="$(cd "$(dirname "$0")" && pwd)"
if [ ! -f "$SRC/App/main.swift" ]; then
  # Started on its own: fetch the newest source and continue with its script, never with an outdated copy.
  SRC="$SRC_DIR"
  mkdir -p "$(dirname "$SRC")"
  if [ -d "$SRC/.git" ]; then git -C "$SRC" pull -q --ff-only; else git clone -q "$REPO" "$SRC"; fi
  exec bash "$SRC/install.sh"
fi

echo "Building SportMinutes $(sed -n '/CFBundleShortVersionString/{n;s/.*<string>\(.*\)<.*/\1/p;}' "$SRC/App/Info.plist") ..."
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
build_app "$SRC" "$OUT"
pkill -x SportMinutes 2>/dev/null && sleep 1 || true
rm -rf "$APP_PATH"
cp -R "$OUT/SportMinutes.app" "$APP_PATH"
open "$APP_PATH"
echo "Done. SportMinutes is running in the menu bar."
