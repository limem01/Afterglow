#!/bin/bash
# Usage: ./build.sh [--install]
set -euo pipefail
cd "$(dirname "$0")"
app="$PWD/build/Afterglow.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/"; cp Assets/AppIcon.icns "$app/Contents/Resources/"
swiftc -swift-version 5 -target arm64-apple-macos15 Sources/Shaders.swift Tests/Shader/main.swift -o build/shader && build/shader
swiftc -O -swift-version 5 -target arm64-apple-macos15 -parse-as-library Sources/*.swift -o "$app/Contents/MacOS/Afterglow"
# macOS shows a malware warning for programs signed with a revoked certificate, so never try certificates out.
# The one known to work is kept in .signing (its fingerprint only).
identity="$(cat .signing 2>/dev/null || true)"
[[ -n "$identity" ]] || echo "No working certificate: signing ad hoc, macOS will ask for permissions after each build"
codesign --force --timestamp=none --sign "${identity:--}" "$app"
codesign --verify --strict "$app"
if [[ "${1:-}" == "--install" ]]; then mkdir -p ~/Applications; ditto "$app" ~/Applications/Afterglow.app; fi
echo "Built $app"
