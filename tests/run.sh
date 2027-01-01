#!/bin/bash
# Tests logic, sync and storage without a real server. macOS only.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
xcrun --sdk macosx swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.0" App/Logic.swift App/Sparky.swift App/Updater.swift App/Model.swift tests/main.swift -o build/tests
python3 tests/server.py &
trap 'kill %1' EXIT
sleep 2
build/tests
