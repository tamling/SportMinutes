#!/bin/bash
# Tests the logic without a server. macOS only.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
xcrun --sdk macosx swiftc -swift-version 5 App/Logic.swift tests/main.swift -o build/tests
build/tests
