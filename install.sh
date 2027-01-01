#!/bin/bash
# Installs or updates SportMinutes: builds the app and starts it. Run it again at any time to update.
set -euo pipefail

RELEASE="https://github.com/tamling/SportMinutes/releases/latest/download/SportMinutes.zip"
APP_PATH="/Applications/SportMinutes.app"

fail() { echo "Error: $*" >&2; exit 1; }

build_app() { # source folder, output folder
  local app="$2/SportMinutes.app"
  mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
  cp "$1/App/Info.plist" "$app/Contents/Info.plist"
  cp "$1/App/AppIcon.icns" "$app/Contents/Resources/AppIcon.icns"
  xcrun --sdk macosx swiftc -O -swift-version 5 -module-name SportMinutes \
    -target "$(uname -m)-apple-macos14.0" "$1"/App/*.swift -o "$app/Contents/MacOS/SportMinutes"
  # The hardened runtime keeps other programs from loading code into the app.
  codesign --force --options runtime --sign - "$app"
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
  # Started on its own: build the source of the newest release, which has passed all checks.
  NEW="$(mktemp -d)"
  trap 'rm -rf "$NEW"' EXIT
  curl -fsSL --proto '=https' --proto-redir '=https' -o "$NEW/source.zip" "$RELEASE" || fail "The release could not be downloaded."
  ditto -x -k "$NEW/source.zip" "$NEW"
  rm -rf "$HOME/Library/Application Support/SportMinutes/source" # Used up to v1.1.
  bash "$NEW/SportMinutes/install.sh"
  exit 0
fi

echo "Building SportMinutes $(sed -n '/CFBundleShortVersionString/{n;s/.*<string>\(.*\)<.*/\1/p;}' "$SRC/App/Info.plist") ..."
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
build_app "$SRC" "$OUT"
# -a: without it, pkill spares the app if the app itself started this update.
if pkill -a -x SportMinutes 2>/dev/null; then
  for _ in $(seq 1 50); do pgrep -a -x SportMinutes >/dev/null || break; sleep 0.2; done
  pkill -a -9 -x SportMinutes 2>/dev/null || true
fi
rm -rf "$APP_PATH"
cp -R "$OUT/SportMinutes.app" "$APP_PATH"
open "$APP_PATH"
echo "Done. SportMinutes is running in the menu bar."
